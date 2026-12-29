import Foundation
import CryptoKit
import Security
import Darwin
import Network

// MARK: - Small helpers

private func itellRandomBytes(_ count: Int) -> Data {
    var data = Data(count: count)
    let status = data.withUnsafeMutableBytes { (buf: UnsafeMutableRawBufferPointer) -> Int32 in
        guard let base = buf.baseAddress else { return -1 }
        return SecRandomCopyBytes(kSecRandomDefault, count, base)
    }
    return status == 0 ? data : Data(count: count)
}

private func itellHmac(_ key: Data, _ data: Data) -> Data {
    Data(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key)))
}

private func itellHkdfExpand(prk: Data, info: Data, length: Int) -> Data {
    var out = Data()
    var t = Data()
    var counter: UInt8 = 1
    while out.count < length {
        var input = Data()
        input.append(contentsOf: t)
        input.append(contentsOf: info)
        input.append(counter)
        t = itellHmac(prk, input)
        out.append(contentsOf: t)
        counter = counter &+ 1
    }
    return Data(out.prefix(length))
}

/// HKDF-Expand-Label from RFC 8446.
private func tlsExpandLabel(secret: Data, label: String, context: Data, length: Int) -> Data {
    let full = Array(("tls13 " + label).utf8)
    var info = Data()
    info.append(UInt8((length >> 8) & 0xFF))
    info.append(UInt8(length & 0xFF))
    info.append(UInt8(full.count))
    info.append(contentsOf: full)
    info.append(UInt8(context.count))
    info.append(contentsOf: context)
    return itellHkdfExpand(prk: secret, info: info, length: length)
}

private func appendU24(_ d: inout Data, _ v: Int) {
    d.append(UInt8((v >> 16) & 0xFF))
    d.append(UInt8((v >> 8) & 0xFF))
    d.append(UInt8(v & 0xFF))
}

private func appendLE32(_ d: inout Data, _ v: UInt32) {
    d.append(UInt8(v & 0xFF))
    d.append(UInt8((v >> 8) & 0xFF))
    d.append(UInt8((v >> 16) & 0xFF))
    d.append(UInt8((v >> 24) & 0xFF))
}

private func readLE32(_ b: [UInt8], _ off: Int) -> UInt32 {
    UInt32(b[off]) | (UInt32(b[off + 1]) << 8) | (UInt32(b[off + 2]) << 16) | (UInt32(b[off + 3]) << 24)
}

private func lenPrefixed(_ data: Data) -> Data {
    var out = Data()
    var len = UInt64(data.count).littleEndian
    withUnsafeBytes(of: &len) { out.append(contentsOf: $0) }
    out.append(contentsOf: data)
    return out
}

private func handshakeMessage(type: UInt8, body: Data) -> Data {
    var d = Data([type])
    appendU24(&d, body.count)
    d.append(contentsOf: body)
    return d
}

// MARK: - Blocking TCP socket

final class ItellRawSocket {
    private var fd: Int32 = -1

    deinit { close() }

    func connect(host: String, port: UInt16, timeout: TimeInterval = 8) -> Bool {
        close()
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        var res: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(host, String(port), &hints, &res)
        guard rc == 0, let first = res else { return false }
        defer { freeaddrinfo(res) }
        var cur: UnsafeMutablePointer<addrinfo>? = first
        while let ai = cur {
            let s = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
            if s >= 0 {
                var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
                let tvLen = socklen_t(MemoryLayout<timeval>.size)
                setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, tvLen)
                setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &tv, tvLen)
                var one: Int32 = 1
                setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
                if Darwin.connect(s, ai.pointee.ai_addr, ai.pointee.ai_addrlen) == 0 {
                    fd = s
                    return true
                }
                Darwin.close(s)
            }
            cur = ai.pointee.ai_next
        }
        return false
    }

    func writeAll(_ data: Data) -> Bool {
        guard fd >= 0 else { return false }
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return true }
            let total = raw.count
            var off = 0
            while off < total {
                let n = Darwin.send(fd, base + off, total - off, 0)
                if n <= 0 {
                    if n < 0 && errno == EINTR { continue }
                    return false
                }
                off += n
            }
            return true
        }
    }

    func readExact(_ count: Int) -> Data? {
        guard fd >= 0 else { return nil }
        if count <= 0 { return Data() }
        var out = Data(count: count)
        let ok = out.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            var off = 0
            while off < count {
                let n = Darwin.recv(fd, base + off, count - off, 0)
                if n <= 0 {
                    if n < 0 && errno == EINTR { continue }
                    return false
                }
                off += n
            }
            return true
        }
        return ok ? out : nil
    }

    func close() {
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }
}

// MARK: - Minimal TLS 1.3 client (AES-128-GCM-SHA256, X25519, client certificate)

final class ItellTls13Keys {
    let key: SymmetricKey
    let iv: Data
    var seq: UInt64 = 0
    init(key: SymmetricKey, iv: Data) {
        self.key = key
        self.iv = iv
    }
}

final class ItellTls13Client {
    private let sock: ItellRawSocket
    private var ephKey: Curve25519.KeyAgreement.PrivateKey?
    private var transcript = Data()
    private var recvBuf = Data()
    private var streamBuf = Data()
    private var readKeys: ItellTls13Keys?
    private var writeKeys: ItellTls13Keys?
    private var clientHsSecret = Data()
    private var serverHsSecret = Data()
    private var handshakeSecret = Data()
    private var clientAppSecret = Data()
    private var serverAppSecret = Data()
    private var exporterSecret = Data()
    private(set) var lastError = ""

    init(sock: ItellRawSocket) {
        self.sock = sock
    }

    // MARK: record layer

    private func nonce(iv: Data, seq: UInt64) -> Data {
        var n = [UInt8](iv)
        var s = seq
        var i = 0
        while i < 8 && i < n.count {
            let idx = n.count - 1 - i
            n[idx] ^= UInt8(s & 0xFF)
            s >>= 8
            i += 1
        }
        return Data(n)
    }

    private func readRecord() -> (type: UInt8, payload: Data)? {
        guard let hdr = sock.readExact(5) else { return nil }
        let b = [UInt8](hdr)
        let type = b[0]
        let len = (Int(b[3]) << 8) | Int(b[4])
        if len > 18432 { return nil }
        if len == 0 { return (type, Data()) }
        guard let body = sock.readExact(len) else { return nil }
        return (type, body)
    }

    private func decryptRecord(keys: ItellTls13Keys, type: UInt8, payload: Data) -> Data? {
        guard payload.count >= 16 else { return nil }
        let ct = payload.prefix(payload.count - 16)
        let tag = payload.suffix(16)
        let aad = Data([type, 0x03, 0x03, UInt8((payload.count >> 8) & 0xFF), UInt8(payload.count & 0xFF)])
        guard let nonceData = try? AES.GCM.Nonce(data: nonce(iv: keys.iv, seq: keys.seq)) else { return nil }
        keys.seq += 1
        guard let box = try? AES.GCM.SealedBox(nonce: nonceData, ciphertext: ct, tag: tag),
              let plain = try? AES.GCM.open(box, using: keys.key, authenticating: aad) else { return nil }
        return plain
    }

    private func sendPlainRecord(type: UInt8, payload: Data) -> Bool {
        var rec = Data([type, 0x03, 0x01])
        rec.append(UInt8((payload.count >> 8) & 0xFF))
        rec.append(UInt8(payload.count & 0xFF))
        rec.append(contentsOf: payload)
        return sock.writeAll(rec)
    }

    private func sendEncrypted(_ payload: Data, innerType: UInt8) -> Bool {
        guard let keys = writeKeys else { return false }
        var inner = payload
        inner.append(innerType)
        let ctLen = inner.count + 16
        let aad = Data([0x17, 0x03, 0x03, UInt8((ctLen >> 8) & 0xFF), UInt8(ctLen & 0xFF)])
        guard let nonceData = try? AES.GCM.Nonce(data: nonce(iv: keys.iv, seq: keys.seq)),
              let sealed = try? AES.GCM.seal(inner, using: keys.key, nonce: nonceData, authenticating: aad) else {
            return false
        }
        keys.seq += 1
        var rec = Data()
        rec.append(contentsOf: aad)
        rec.append(contentsOf: sealed.ciphertext)
        rec.append(contentsOf: sealed.tag)
        return sock.writeAll(rec)
    }

    private func nextHandshakeMessage() -> (type: UInt8, body: Data)? {
        while true {
            if recvBuf.count >= 4 {
                let b = [UInt8](recvBuf.prefix(4))
                let len = (Int(b[1]) << 16) | (Int(b[2]) << 8) | Int(b[3])
                if recvBuf.count >= 4 + len {
                    let body = recvBuf.subdata(in: 4..<(4 + len))
                    recvBuf.removeFirst(4 + len)
                    return (b[0], body)
                }
            }
            guard let rec = readRecord() else { return nil }
            if rec.type == 0x14 { continue }
            if rec.type == 0x15 { return nil }
            if let keys = readKeys {
                guard let plain = decryptRecord(keys: keys, type: rec.type, payload: rec.payload),
                      let ct = plain.last else { return nil }
                if ct == 0x15 { return nil }
                recvBuf.append(contentsOf: plain.dropLast())
            } else {
                recvBuf.append(contentsOf: rec.payload)
            }
        }
    }

    // MARK: key schedule

    private func makeKeys(secret: Data) -> ItellTls13Keys {
        let key = tlsExpandLabel(secret: secret, label: "key", context: Data(), length: 16)
        let iv = tlsExpandLabel(secret: secret, label: "iv", context: Data(), length: 12)
        return ItellTls13Keys(key: SymmetricKey(data: key), iv: iv)
    }

    private func deriveHandshakeSecrets(shared: Data) {
        let zeros = Data(count: 32)
        let emptyHash = Data(SHA256.hash(data: Data()))
        let earlySecret = itellHmac(zeros, zeros)
        let derived = tlsExpandLabel(secret: earlySecret, label: "derived", context: emptyHash, length: 32)
        let hsSecret = itellHmac(derived, shared)
        handshakeSecret = hsSecret
        let th = Data(SHA256.hash(data: transcript))
        clientHsSecret = tlsExpandLabel(secret: hsSecret, label: "c hs traffic", context: th, length: 32)
        serverHsSecret = tlsExpandLabel(secret: hsSecret, label: "s hs traffic", context: th, length: 32)
        readKeys = makeKeys(secret: serverHsSecret)
        writeKeys = makeKeys(secret: clientHsSecret)
    }

    private func deriveApplicationSecrets() {
        let zeros = Data(count: 32)
        let emptyHash = Data(SHA256.hash(data: Data()))
        let derived = tlsExpandLabel(secret: handshakeSecret, label: "derived", context: emptyHash, length: 32)
        let master = itellHmac(derived, zeros)
        let th = Data(SHA256.hash(data: transcript))
        clientAppSecret = tlsExpandLabel(secret: master, label: "c ap traffic", context: th, length: 32)
        serverAppSecret = tlsExpandLabel(secret: master, label: "s ap traffic", context: th, length: 32)
        exporterSecret = tlsExpandLabel(secret: master, label: "exp master", context: th, length: 32)
    }

    // MARK: handshake

    private func buildClientHello() -> Data? {
        let key = Curve25519.KeyAgreement.PrivateKey()
        ephKey = key
        let pub = key.publicKey.rawRepresentation
        let sid = itellRandomBytes(32)
        var body = Data()
        body.append(contentsOf: [0x03, 0x03])
        body.append(contentsOf: itellRandomBytes(32))
        body.append(UInt8(sid.count))
        body.append(contentsOf: sid)
        body.append(contentsOf: [0x00, 0x02, 0x13, 0x01])
        body.append(contentsOf: [0x01, 0x00])
        var exts = Data()
        // supported_groups: named_group_list = [x25519]
        exts.append(contentsOf: [0x00, 0x0a, 0x00, 0x04, 0x00, 0x02, 0x00, 0x1d])
        // signature_algorithms: ecdsa_secp256r1_sha256, rsa_pss_rsae_sha256, rsa_pkcs1_sha256, ecdsa_secp384r1_sha384
        exts.append(contentsOf: [0x00, 0x0d, 0x00, 0x0a, 0x00, 0x08, 0x04, 0x03, 0x08, 0x04, 0x04, 0x01, 0x05, 0x03])
        // supported_versions: TLS 1.3
        exts.append(contentsOf: [0x00, 0x2b, 0x00, 0x03, 0x02, 0x03, 0x04])
        // key_share: client_shares = [x25519: pub]
        exts.append(contentsOf: [0x00, 0x33, 0x00, 0x26, 0x00, 0x24, 0x00, 0x1d, 0x00, 0x20])
        exts.append(contentsOf: pub)
        body.append(UInt8((exts.count >> 8) & 0xFF))
        body.append(UInt8(exts.count & 0xFF))
        body.append(contentsOf: exts)
        return handshakeMessage(type: 0x01, body: body)
    }

    private func parseServerHello(_ body: Data) -> Data? {
        let b = [UInt8](body)
        guard b.count > 40, b[0] == 0x03, b[1] == 0x03 else { return nil }
        var i = 2 + 32
        let sidLen = Int(b[i])
        i += 1 + sidLen
        guard i + 3 <= b.count else { return nil }
        let cs = (UInt16(b[i]) << 8) | UInt16(b[i + 1])
        guard cs == 0x1301 else {
            lastError = "cipher suite \(cs)"
            return nil
        }
        i += 3
        guard i + 2 <= b.count else { return nil }
        let extLen = (Int(b[i]) << 8) | Int(b[i + 1])
        i += 2
        let end = min(b.count, i + extLen)
        while i + 4 <= end {
            let t = (Int(b[i]) << 8) | Int(b[i + 1])
            let l = (Int(b[i + 2]) << 8) | Int(b[i + 3])
            i += 4
            guard i + l <= end else { break }
            if t == 0x0033, l >= 36, b[i] == 0x00, b[i + 1] == 0x1d {
                let klen = (Int(b[i + 2]) << 8) | Int(b[i + 3])
                if klen == 32 {
                    return Data(b[(i + 4)..<(i + 36)])
                }
            }
            i += l
        }
        lastError = "no x25519 key share"
        return nil
    }

    private func sendClientFlight(needCert: Bool) -> Bool {
        var flight = Data()
        if needCert {
            guard let identity = ItellAdbIdentity.shared else {
                lastError = "ADB identity unavailable"
                return false
            }
            let certDer = identity.certificateDER
            var certBody = Data([0x00])
            var entry = Data()
            appendU24(&entry, certDer.count)
            entry.append(contentsOf: certDer)
            entry.append(contentsOf: [0x00, 0x00])
            appendU24(&certBody, entry.count)
            certBody.append(contentsOf: entry)
            let certMsg = handshakeMessage(type: 0x0b, body: certBody)
            transcript.append(contentsOf: certMsg)
            flight.append(contentsOf: certMsg)

            var content = Data(repeating: 0x20, count: 64)
            content.append(contentsOf: Data("TLS 1.3, client CertificateVerify".utf8))
            content.append(0x00)
            content.append(contentsOf: Data(SHA256.hash(data: transcript)))
            var err: Unmanaged<CFError>?
            guard let sigRef = SecKeyCreateSignature(identity.key, .rsaSignatureMessagePSSSHA256,
                                                     content as CFData, &err) else {
                lastError = "client cert sign failed"
                return false
            }
            // rsa_pss_rsae_sha256 (0x0804) is the only RSA scheme allowed in TLS 1.3.
            let sig = sigRef.takeRetainedValue() as Data
            var cvBody = Data([0x08, 0x04])
            cvBody.append(UInt8((sig.count >> 8) & 0xFF))
            cvBody.append(UInt8(sig.count & 0xFF))
            cvBody.append(contentsOf: sig)
            let cvMsg = handshakeMessage(type: 0x0f, body: cvBody)
            transcript.append(contentsOf: cvMsg)
            flight.append(contentsOf: cvMsg)
        }
        let finishedKey = tlsExpandLabel(secret: clientHsSecret, label: "finished", context: Data(), length: 32)
        let verify = itellHmac(finishedKey, Data(SHA256.hash(data: transcript)))
        let finMsg = handshakeMessage(type: 0x14, body: verify)
        transcript.append(contentsOf: finMsg)
        flight.append(contentsOf: finMsg)
        return sendEncrypted(flight, innerType: 0x16)
    }

    func handshake() -> Bool {
        guard let ch = buildClientHello() else {
            lastError = "client hello build failed"
            return false
        }
        transcript.append(contentsOf: ch)
        if !sendPlainRecord(type: 0x16, payload: ch) {
            lastError = "send client hello failed"
            return false
        }
        guard let sh = nextHandshakeMessage() else {
            lastError = "no ServerHello"
            return false
        }
        guard sh.type == 0x02 else {
            lastError = "unexpected handshake type \(sh.type)"
            return false
        }
        transcript.append(contentsOf: handshakeMessage(type: 0x02, body: sh.body))
        guard let serverPubData = parseServerHello(sh.body) else {
            if lastError.isEmpty { lastError = "bad ServerHello" }
            return false
        }
        guard let pub = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: serverPubData),
              let priv = ephKey,
              let shared = try? priv.sharedSecretFromKeyAgreement(with: pub) else {
            lastError = "x25519 failed"
            return false
        }
        let sharedData = shared.withUnsafeBytes { Data($0) }
        deriveHandshakeSecrets(shared: sharedData)

        var needCert = false
        var gotFinished = false
        while !gotFinished {
            guard let m = nextHandshakeMessage() else {
                lastError = "handshake read failed"
                return false
            }
            switch m.type {
            case 0x08:
                transcript.append(contentsOf: handshakeMessage(type: 0x08, body: m.body))
            case 0x0d:
                needCert = true
                transcript.append(contentsOf: handshakeMessage(type: 0x0d, body: m.body))
            case 0x0b, 0x0f:
                transcript.append(contentsOf: handshakeMessage(type: m.type, body: m.body))
            case 0x14:
                let fk = tlsExpandLabel(secret: serverHsSecret, label: "finished", context: Data(), length: 32)
                let expected = itellHmac(fk, Data(SHA256.hash(data: transcript)))
                if expected != m.body {
                    lastError = "server finished mismatch"
                    return false
                }
                transcript.append(contentsOf: handshakeMessage(type: 0x14, body: m.body))
                gotFinished = true
            default:
                transcript.append(contentsOf: handshakeMessage(type: m.type, body: m.body))
            }
        }
        deriveApplicationSecrets()
        if !sendClientFlight(needCert: needCert) {
            if lastError.isEmpty { lastError = "send client flight failed" }
            return false
        }
        readKeys = makeKeys(secret: serverAppSecret)
        writeKeys = makeKeys(secret: clientAppSecret)
        return true
    }

    // MARK: exporter + application data

    /// TLS exporter (RFC 8446 §7.5). The label is passed verbatim (adb uses "adb-label\0").
    func exportKeyingMaterial(label: String, length: Int) -> Data {
        let emptyHash = Data(SHA256.hash(data: Data()))
        let step1 = tlsExpandLabel(secret: exporterSecret, label: label, context: emptyHash, length: 32)
        return tlsExpandLabel(secret: step1, label: "exporter", context: emptyHash, length: length)
    }

    private func handleKeyUpdate(_ body: Data) {
        guard body.count >= 5 else { return }
        let requested = body[body.startIndex + 4] == 1
        serverAppSecret = tlsExpandLabel(secret: serverAppSecret, label: "traffic upd", context: Data(), length: 32)
        readKeys = makeKeys(secret: serverAppSecret)
        if requested {
            clientAppSecret = tlsExpandLabel(secret: clientAppSecret, label: "traffic upd", context: Data(), length: 32)
            writeKeys = makeKeys(secret: clientAppSecret)
            let msg = handshakeMessage(type: 0x18, body: Data([0x00]))
            _ = sendEncrypted(msg, innerType: 0x16)
        }
    }

    func writeApplicationData(_ data: Data) -> Bool {
        return sendEncrypted(data, innerType: 0x17)
    }

    private func readApplicationChunk() -> Data? {
        while true {
            guard let rec = readRecord() else { return nil }
            if rec.type == 0x14 { continue }
            if rec.type == 0x15 { return nil }
            guard let keys = readKeys,
                  let plain = decryptRecord(keys: keys, type: rec.type, payload: rec.payload),
                  let ct = plain.last else { return nil }
            let body = Data(plain.dropLast())
            if ct == 0x17 { return body }
            if ct == 0x16 {
                if body.count >= 4 && body[body.startIndex] == 0x18 {
                    handleKeyUpdate(body)
                }
                continue
            }
            if ct == 0x15 { return nil }
        }
    }

    func readExact(_ n: Int) -> Data? {
        while streamBuf.count < n {
            guard let chunk = readApplicationChunk(), !chunk.isEmpty else { return nil }
            streamBuf.append(contentsOf: chunk)
        }
        let out = Data(streamBuf.prefix(n))
        streamBuf.removeFirst(n)
        return out
    }
}

// MARK: - Self-signed client certificate (P-256)

private func derLength(_ n: Int) -> Data {
    if n < 0x80 { return Data([UInt8(n)]) }
    if n < 0x100 { return Data([0x81, UInt8(n)]) }
    return Data([0x82, UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)])
}

private func derTLV(_ tag: UInt8, _ content: Data) -> Data {
    var d = Data([tag])
    d.append(contentsOf: derLength(content.count))
    d.append(contentsOf: content)
    return d
}

private func derSeq(_ items: [Data]) -> Data {
    var content = Data()
    for it in items { content.append(contentsOf: it) }
    return derTLV(0x30, content)
}

private func derSet(_ items: [Data]) -> Data {
    var content = Data()
    for it in items { content.append(contentsOf: it) }
    return derTLV(0x31, content)
}

private func derOID(_ bytes: [UInt8]) -> Data {
    derTLV(0x06, Data(bytes))
}

/// Identity used for the TLS client certificate. adbd checks the certificate's public
/// key against its list of authorized ADB keys (see adbd_tls_verify_cert), so the
/// certificate must be built from the same RSA-2048 key that is registered when pairing.
final class ItellAdbIdentity {
    static let shared: ItellAdbIdentity? = ItellAdbIdentity()

    let key: SecKey
    let pubKeyString: String
    let certificateDER: Data

    private init?() {
        guard let loaded = ItellAdbKey.loadOrCreate() else { return nil }
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        var err: Unmanaged<CFError>?
        guard let sk = SecKeyCreateWithData(loaded.der as CFData, attrs as CFDictionary, &err) else {
            return nil
        }
        guard let pubDer = ItellAdbKey.publicKeyDER(fromPrivateDER: loaded.der) else { return nil }
        guard let cert = ItellAdbIdentity.build(publicKeyDER: pubDer, key: sk) else { return nil }
        key = sk
        pubKeyString = loaded.pub
        certificateDER = cert
    }

    /// Self-signed X.509v3 certificate carrying the ADB RSA public key (PKCS#1 RSAPublicKey).
    private static func build(publicKeyDER: Data, key: SecKey) -> Data? {
        // sha256WithRSAEncryption (1.2.840.113549.1.1.11)
        let sigAlg = derSeq([
            derOID([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0b]),
            derTLV(0x05, Data())
        ])
        // rsaEncryption (1.2.840.113549.1.1.1)
        let rsaAlg = derSeq([
            derOID([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01]),
            derTLV(0x05, Data())
        ])
        let cn = derSeq([derOID([0x55, 0x04, 0x03]), derTLV(0x0c, Data("itell-adb".utf8))])
        let name = derSeq([derSet([cn])])
        let validity = derSeq([
            derTLV(0x17, Data("200101000000Z".utf8)),
            derTLV(0x17, Data("491231235959Z".utf8))
        ])
        var spk = Data([0x00])
        spk.append(contentsOf: publicKeyDER)
        let spki = derSeq([rsaAlg, derTLV(0x03, spk)])
        let version = derTLV(0xa0, derTLV(0x02, Data([0x02])))
        let serial = derTLV(0x02, Data([0x01]))
        let tbs = derSeq([version, serial, sigAlg, name, validity, name, spki])
        var err: Unmanaged<CFError>?
        guard let sigRef = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256,
                                                 tbs as CFData, &err) else {
            return nil
        }
        let sig = sigRef.takeRetainedValue() as Data
        var sigBits = Data([0x00])
        sigBits.append(contentsOf: sig)
        return derSeq([tbs, sigAlg, derTLV(0x03, sigBits)])
    }
}

// MARK: - ADB key (RSA-2048 stored in the Keychain, ADB public key blob format)

private enum ItellAdbKeychain {
    static let service = "com.itellios.adb"

    static func save(account: String, value: String) {
        guard let data = value.data(using: .utf8) else { return }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        var attrs = base
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attrs as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum ItellAdbKey {
    static func loadOrCreate() -> (der: Data, pub: String)? {
        if let b64 = ItellAdbKeychain.load(account: "adb_rsa_priv"),
           let der = Data(base64Encoded: b64),
           let pub = publicString(fromPrivateDER: der) {
            return (der, pub)
        }
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048
        ]
        guard let priv = SecKeyCreateRandomKey(attrs as CFDictionary, nil) else { return nil }
        var err: Unmanaged<CFError>?
        guard let derUnm = SecKeyCopyExternalRepresentation(priv, &err) else { return nil }
        let der = derUnm.takeRetainedValue() as Data
        guard let pub = publicString(fromPrivateDER: der) else { return nil }
        ItellAdbKeychain.save(account: "adb_rsa_priv", value: der.base64EncodedString())
        return (der, pub)
    }

    /// PKCS#1 RSAPublicKey DER (SEQUENCE { INTEGER n, INTEGER e }) for the private key.
    static func publicKeyDER(fromPrivateDER der: Data) -> Data? {
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        guard let priv = SecKeyCreateWithData(der as CFData, attrs as CFDictionary, nil),
              let pub = SecKeyCopyPublicKey(priv) else { return nil }
        var err: Unmanaged<CFError>?
        guard let pubDerUnm = SecKeyCopyExternalRepresentation(pub, &err) else { return nil }
        return pubDerUnm.takeRetainedValue() as Data
    }

    static func publicString(fromPrivateDER der: Data) -> String? {
        guard let pubDer = publicKeyDER(fromPrivateDER: der),
              let parsed = parseRSAPublicKeyDER(pubDer) else { return nil }
        return buildAdbKeyString(modulusBE: parsed.modulus, exponent: parsed.exponent, tag: "itell@ios")
    }

    /// Parses a PKCS#1 RSAPublicKey DER: SEQUENCE { INTEGER n, INTEGER e }.
    private static func parseRSAPublicKeyDER(_ der: Data) -> (modulus: Data, exponent: UInt32)? {
        let b = [UInt8](der)
        guard b.count > 12, b[0] == 0x30 else { return nil }
        var i = 1
        if b[i] & 0x80 != 0 {
            i += Int(b[i] & 0x7f) + 1
        } else {
            i += 1
        }
        guard i < b.count, b[i] == 0x02 else { return nil }
        i += 1
        guard i < b.count else { return nil }
        var nLen = Int(b[i])
        i += 1
        if nLen & 0x80 != 0 {
            let k = nLen & 0x7f
            nLen = 0
            for _ in 0..<k {
                nLen = (nLen << 8) | Int(b[i])
                i += 1
            }
        }
        guard i + nLen <= b.count else { return nil }
        var nBytes = [UInt8](b[i..<(i + nLen)])
        i += nLen
        if let first = nBytes.first, first == 0 { nBytes.removeFirst() }
        guard nBytes.count <= 256 else { return nil }
        var mod = Data(repeating: 0, count: 256 - nBytes.count)
        mod.append(contentsOf: nBytes)
        guard i + 2 <= b.count, b[i] == 0x02 else { return nil }
        i += 1
        var eLen = Int(b[i])
        i += 1
        if eLen & 0x80 != 0 {
            let k = eLen & 0x7f
            eLen = 0
            for _ in 0..<k {
                eLen = (eLen << 8) | Int(b[i])
                i += 1
            }
        }
        guard i + eLen <= b.count, eLen <= 4 else { return nil }
        var exp: UInt32 = 0
        for j in 0..<eLen {
            exp = (exp << 8) | UInt32(b[i + j])
        }
        return (mod, exp)
    }

    private static func geq(_ a: [UInt32], _ b: [UInt32]) -> Bool {
        var i = a.count - 1
        while i >= 0 {
            if a[i] != b[i] { return a[i] > b[i] }
            i -= 1
        }
        return true
    }

    /// Builds the Android ADB public key blob: base64(RSAPublicKey struct) + " tag".
    private static func buildAdbKeyString(modulusBE: Data, exponent: UInt32, tag: String) -> String {
        let nLE = [UInt8](modulusBE.reversed())
        guard nLE.count == 256 else { return "" }
        var n = [UInt32](repeating: 0, count: 64)
        for i in 0..<64 {
            n[i] = UInt32(nLE[i * 4]) | (UInt32(nLE[i * 4 + 1]) << 8) |
                (UInt32(nLE[i * 4 + 2]) << 16) | (UInt32(nLE[i * 4 + 3]) << 24)
        }
        // n0inv = -1 / n[0] mod 2^32
        var inv = n[0]
        for _ in 0..<5 {
            inv = inv &* (2 &- n[0] &* inv)
        }
        let n0inv = 0 &- inv
        // rr = R^2 mod n, R = 2^2048, computed by repeated doubling.
        var r = [UInt32](repeating: 0, count: 64)
        r[0] = 1
        for _ in 0..<4096 {
            var carry: UInt32 = 0
            for i in 0..<64 {
                let v = (r[i] << 1) | carry
                carry = r[i] >> 31
                r[i] = v
            }
            if carry != 0 || geq(r, n) {
                var borrow: UInt64 = 0
                for i in 0..<64 {
                    let a = UInt64(r[i])
                    let b = UInt64(n[i]) + borrow
                    if a >= b {
                        r[i] = UInt32(a - b)
                        borrow = 0
                    } else {
                        r[i] = UInt32(a &+ (1 << 32) &- b)
                        borrow = 1
                    }
                }
            }
        }
        var blob = Data()
        appendLE32(&blob, 64)
        appendLE32(&blob, n0inv)
        blob.append(contentsOf: nLE)
        for w in r { appendLE32(&blob, w) }
        appendLE32(&blob, exponent)
        return blob.base64EncodedString() + " " + tag
    }
}

// MARK: - ADB protocol over TLS

final class ItellAdbClient {
    private let sock: ItellRawSocket
    private let tls: ItellTls13Client
    private let keyData: Data
    private let pubKeyString: String
    private var nextLocalId: UInt32 = 1
    private(set) var banner = ""
    private(set) var connected = false

    private static let cmdCNXN = adbCommand("CNXN")
    private static let cmdAUTH = adbCommand("AUTH")
    private static let cmdOPEN = adbCommand("OPEN")
    private static let cmdOKAY = adbCommand("OKAY")
    private static let cmdCLSE = adbCommand("CLSE")
    private static let cmdWRTE = adbCommand("WRTE")
    private static let cmdSTLS = adbCommand("STLS")

    init(sock: ItellRawSocket, tls: ItellTls13Client, keyData: Data, pubKeyString: String) {
        self.sock = sock
        self.tls = tls
        self.keyData = keyData
        self.pubKeyString = pubKeyString
    }

    private static func adbCommand(_ s: String) -> UInt32 {
        var v: UInt32 = 0
        let bytes = Array(s.utf8)
        var i = 0
        while i < 4 && i < bytes.count {
            v |= UInt32(bytes[i]) << (8 * UInt32(i))
            i += 1
        }
        return v
    }

    static func encodePacket(cmd: UInt32, arg0: UInt32, arg1: UInt32, payload: Data) -> Data {
        var pkt = Data()
        appendLE32(&pkt, cmd)
        appendLE32(&pkt, arg0)
        appendLE32(&pkt, arg1)
        appendLE32(&pkt, UInt32(payload.count))
        var sum: UInt32 = 0
        for b in payload { sum = sum &+ UInt32(b) }
        appendLE32(&pkt, sum)
        appendLE32(&pkt, cmd ^ 0xffffffff)
        pkt.append(contentsOf: payload)
        return pkt
    }

    private func sendPacket(cmd: UInt32, arg0: UInt32, arg1: UInt32, payload: Data) -> Bool {
        tls.writeApplicationData(ItellAdbClient.encodePacket(cmd: cmd, arg0: arg0, arg1: arg1, payload: payload))
    }

    private func readPacket() -> (cmd: UInt32, arg0: UInt32, arg1: UInt32, data: Data)? {
        guard let hdr = tls.readExact(24) else { return nil }
        let b = [UInt8](hdr)
        let cmd = readLE32(b, 0)
        let a0 = readLE32(b, 4)
        let a1 = readLE32(b, 8)
        let len = readLE32(b, 12)
        guard len <= 4 * 1024 * 1024 else { return nil }
        var data = Data()
        if len > 0 {
            guard let d = tls.readExact(Int(len)) else { return nil }
            data = d
        }
        return (cmd, a0, a1, data)
    }

    private static func readPlainPacket(sock: ItellRawSocket) -> (cmd: UInt32, arg0: UInt32, arg1: UInt32, data: Data)? {
        guard let hdr = sock.readExact(24) else { return nil }
        let b = [UInt8](hdr)
        let cmd = readLE32(b, 0)
        let a0 = readLE32(b, 4)
        let a1 = readLE32(b, 8)
        let len = readLE32(b, 12)
        guard len <= 4 * 1024 * 1024 else { return nil }
        var data = Data()
        if len > 0 {
            guard let d = sock.readExact(Int(len)) else { return nil }
            data = d
        }
        return (cmd, a0, a1, data)
    }

    /// Wireless-debugging "connect" port handshake before TLS (matches what the adb host does):
    /// client sends a plaintext CNXN, adbd answers with A_STLS, client answers with A_STLS,
    /// and only then both sides start the TLS handshake.
    static func openPreTls(sock: ItellRawSocket) -> (Bool, String) {
        let features = "host::features=shell_v2,cmd"
        let cnxn = encodePacket(cmd: cmdCNXN, arg0: 0x01000001, arg1: 1024 * 1024,
                                payload: Data(features.utf8))
        guard sock.writeAll(cnxn) else { return (false, "ارسال CNXN ناموفق بود") }
        var guardCount = 0
        while guardCount < 8 {
            guardCount += 1
            guard let p = readPlainPacket(sock: sock) else {
                return (false, "پاسخی از گوشی اندروید دریافت نشد")
            }
            if p.cmd == cmdSTLS {
                let stls = encodePacket(cmd: cmdSTLS, arg0: 0x01000000, arg1: 0, payload: Data())
                guard sock.writeAll(stls) else { return (false, "ارسال STLS ناموفق بود") }
                return (true, "")
            }
            if p.cmd == cmdCNXN {
                return (false, "گوشی درخواست TLS را نپذیرفت")
            }
        }
        return (false, "پاسخ STLS از گوشی دریافت نشد")
    }

    private func signToken(_ token: Data) -> Data {
        var err: Unmanaged<CFError>?
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate
        ]
        guard let key = SecKeyCreateWithData(keyData as CFData, attrs as CFDictionary, &err) else { return Data() }
        guard let sig = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA1, token as CFData, &err) else {
            return Data()
        }
        return sig.takeRetainedValue() as Data
    }

    /// Reads adbd's CNXN after the TLS handshake. On a TLS transport adbd marks the
    /// transport online as soon as the handshake succeeds (the certificate is the
    /// authentication), so no CNXN is sent from here and AUTH is normally not used.
    func openTransport() -> Bool {
        var authCount = 0
        var guardCount = 0
        while guardCount < 16 {
            guardCount += 1
            guard let p = readPacket() else { return false }
            if p.cmd == ItellAdbClient.cmdCNXN {
                banner = String(data: p.data, encoding: .utf8) ?? ""
                connected = true
                return true
            }
            if p.cmd == ItellAdbClient.cmdAUTH {
                if p.arg0 == 1 {
                    authCount += 1
                    if authCount == 1 {
                        let sig = signToken(p.data)
                        if sig.isEmpty { return false }
                        if !sendPacket(cmd: ItellAdbClient.cmdAUTH, arg0: 2, arg1: 0, payload: sig) { return false }
                    } else {
                        var key = Data(pubKeyString.utf8)
                        key.append(0)
                        if !sendPacket(cmd: ItellAdbClient.cmdAUTH, arg0: 3, arg1: 0, payload: key) { return false }
                    }
                }
            }
        }
        return false
    }

    /// Runs a shell command through the legacy `shell:` service and returns its output.
    func shell(_ command: String) -> (Int, String) {
        nextLocalId &+= 1
        let local = nextLocalId
        var payload = Data(("shell:" + command).utf8)
        payload.append(0)
        if !sendPacket(cmd: ItellAdbClient.cmdOPEN, arg0: local, arg1: 0, payload: payload) {
            return (-1, "")
        }
        var remote: UInt32 = 0
        var out = Data()
        var guardCount = 0
        while guardCount < 20000 {
            guardCount += 1
            guard let p = readPacket() else { break }
            if p.cmd == ItellAdbClient.cmdOKAY {
                if p.arg1 == local && remote == 0 {
                    remote = p.arg0
                }
                continue
            }
            if p.cmd == ItellAdbClient.cmdWRTE {
                if p.arg1 == local {
                    out.append(contentsOf: p.data)
                    _ = sendPacket(cmd: ItellAdbClient.cmdOKAY, arg0: local, arg1: remote == 0 ? p.arg0 : remote, payload: Data())
                    if remote == 0 { remote = p.arg0 }
                }
                continue
            }
            if p.cmd == ItellAdbClient.cmdCLSE {
                if p.arg1 == local || p.arg0 == local { break }
                continue
            }
        }
        _ = sendPacket(cmd: ItellAdbClient.cmdCLSE, arg0: local, arg1: remote, payload: Data())
        return (0, String(data: out, encoding: .utf8) ?? "")
    }

    func close() {
        connected = false
        sock.close()
    }
}

// MARK: - ADB pairing (SPAKE2 + AES-128-GCM, matches AOSP pairing_connection / pairing_auth)

enum ItellAdbPair {
    private static func sendPairPacket(tls: ItellTls13Client, type: UInt8, payload: Data) -> Bool {
        var pkt = Data([1, type])
        var len = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &len) { pkt.append(contentsOf: $0) }
        pkt.append(contentsOf: payload)
        return tls.writeApplicationData(pkt)
    }

    private static func recvPairPacket(tls: ItellTls13Client) -> (UInt8, Data)? {
        guard let hdr = tls.readExact(6) else { return nil }
        let b = [UInt8](hdr)
        guard b[0] == 1 else { return nil }
        let len = (Int(b[2]) << 24) | (Int(b[3]) << 16) | (Int(b[4]) << 8) | Int(b[5])
        guard len > 0, len <= 32768 else { return nil }
        guard let payload = tls.readExact(len) else { return nil }
        return (b[1], payload)
    }

    static func pair(host: String, port: UInt16, code: String, key: (der: Data, pub: String)) -> (Bool, String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return (false, "کد جفت‌سازی را کامل وارد کنید") }
        let sock = ItellRawSocket()
        guard sock.connect(host: host, port: port, timeout: 8) else {
            return (false, "اتصال به \(host):\(port) برقرار نشد؛ IP و پورت کادر جفت‌سازی را بررسی کنید")
        }
        defer { sock.close() }
        let tls = ItellTls13Client(sock: sock)
        guard tls.handshake() else {
            return (false, "TLS handshake failed: \(tls.lastError)")
        }
        let ekm = tls.exportKeyingMaterial(label: "adb-label\0", length: 64)
        guard ekm.count == 64 else { return (false, "exported key material failed") }

        var pswd = Data(trimmed.utf8)
        pswd.append(ekm)
        let pwHash = Data(SHA512.hash(data: pswd))
        let rand = itellRandomBytes(64)

        var ctx = itell_spake2_ctx()
        var myMsg = [UInt8](repeating: 0, count: 32)
        let started = pwHash.withUnsafeBytes { (phRaw: UnsafeRawBufferPointer) -> Bool in
            rand.withUnsafeBytes { (rRaw: UnsafeRawBufferPointer) -> Bool in
                guard let ph = phRaw.bindMemory(to: UInt8.self).baseAddress,
                      let rr = rRaw.bindMemory(to: UInt8.self).baseAddress else { return false }
                return itell_spake2_start(1, ph, rr, &myMsg, &ctx) != 0
            }
        }
        guard started else { return (false, "SPAKE2 init failed") }

        guard sendPairPacket(tls: tls, type: 0, payload: Data(myMsg)) else {
            return (false, "ارسال پیام جفت‌سازی ناموفق بود")
        }
        guard let (t1, theirMsg) = recvPairPacket(tls: tls), t1 == 0, theirMsg.count == 32 else {
            return (false, "پاسخ جفت‌سازی از گوشی اندروید دریافت نشد")
        }
        var shared = [UInt8](repeating: 0, count: 32)
        let finished = theirMsg.withUnsafeBytes { (tmRaw: UnsafeRawBufferPointer) -> Bool in
            guard let tm = tmRaw.bindMemory(to: UInt8.self).baseAddress else { return false }
            return itell_spake2_finish(&ctx, tm, &shared) != 0
        }
        guard finished else { return (false, "SPAKE2 finish failed") }

        var hasher = SHA512()
        hasher.update(data: lenPrefixed(Data("adb pair client\0".utf8)))
        hasher.update(data: lenPrefixed(Data("adb pair server\0".utf8)))
        hasher.update(data: lenPrefixed(Data(myMsg)))
        hasher.update(data: lenPrefixed(theirMsg))
        hasher.update(data: lenPrefixed(Data(shared)))
        hasher.update(data: lenPrefixed(pwHash))
        let keyMaterial = Data(hasher.finalize())
        let aesKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: keyMaterial),
            salt: Data(),
            info: Data("adb pairing_auth aes-128-gcm key".utf8),
            outputByteCount: 16
        )

        // PeerInfo: 8192 bytes, [0] = ADB_RSA_PUB_KEY, rest = adb public key string.
        var peer = Data(count: 8192)
        peer[0] = 0
        let keyStr = Data(key.pub.utf8)
        guard keyStr.count < 8190 else { return (false, "ADB key too large") }
        peer.replaceSubrange(1..<(1 + keyStr.count), with: keyStr)
        let nonceData = Data(count: 12)
        guard let nonce0 = try? AES.GCM.Nonce(data: nonceData),
              let sealed = try? AES.GCM.seal(peer, using: aesKey, nonce: nonce0) else {
            return (false, "AES encrypt failed")
        }
        guard sendPairPacket(tls: tls, type: 1, payload: sealed.ciphertext + sealed.tag) else {
            return (false, "ارسال کلید ADB ناموفق بود")
        }
        guard let (t2, theirInfo) = recvPairPacket(tls: tls), t2 == 1 else {
            return (false, "تأیید جفت‌سازی دریافت نشد")
        }
        guard theirInfo.count > 16,
              let box = try? AES.GCM.SealedBox(nonce: nonce0,
                                               ciphertext: theirInfo.prefix(theirInfo.count - 16),
                                               tag: theirInfo.suffix(16)),
              (try? AES.GCM.open(box, using: aesKey)) != nil else {
            return (false, "کد جفت‌سازی نادرست است")
        }
        return (true, "جفت‌سازی موفق بود")
    }
}

// MARK: - Bonjour discovery for the adbd TLS connect port

private final class ItellMdnsBox {
    let sem = DispatchSemaphore(value: 0)
    var result: (String, UInt16)?
    var connection: NWConnection?
    var started = false
}

final class ItellMdns {
    static func findPort(serviceType: String, timeout: TimeInterval) -> (String, UInt16)? {
        let box = ItellMdnsBox()
        let queue = DispatchQueue(label: "com.itellios.mdns")
        let browser = NWBrowser(for: .bonjour(type: serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { results, _ in
            if box.started { return }
            guard let r = results.first else { return }
            box.started = true
            let conn = NWConnection(to: r.endpoint, using: .tcp)
            box.connection = conn
            conn.stateUpdateHandler = { state in
                if case .ready = state {
                    if case let .hostPort(host, port)? = conn.currentPath?.remoteEndpoint {
                        var ip: String?
                        switch host {
                        case .ipv4(let a):
                            ip = "\(a)".components(separatedBy: "%").first
                        case .ipv6(let a):
                            ip = "\(a)".components(separatedBy: "%").first
                        case .name(let n, _):
                            ip = n
                        @unknown default:
                            ip = nil
                        }
                        if let ip = ip, !ip.isEmpty, box.result == nil {
                            box.result = (ip, port.rawValue)
                        }
                    }
                    box.sem.signal()
                } else if case .failed = state {
                    box.sem.signal()
                }
            }
            conn.start(queue: queue)
        }
        browser.stateUpdateHandler = { state in
            if case .failed = state {
                box.sem.signal()
            }
        }
        browser.start(queue: queue)
        _ = box.sem.wait(timeout: .now() + timeout)
        browser.cancel()
        box.connection?.cancel()
        return box.result
    }
}

// MARK: - Manager used by AppDelegate

final class ItellAdbManager {
    static let shared = ItellAdbManager()

    private let queue = DispatchQueue(label: "com.itellios.adb", qos: .userInitiated)
    private var client: ItellAdbClient?
    private(set) var connected = false
    private(set) var banner = ""
    private(set) var lastHost = ""
    private(set) var lastPort: UInt16 = 0
    var onLog: ((String) -> Void)?
    var onStateChanged: (() -> Void)?

    private func log(_ msg: String) {
        DispatchQueue.main.async { self.onLog?(msg) }
    }

    private func notifyState() {
        DispatchQueue.main.async { self.onStateChanged?() }
    }

    func status() -> [String: Any] {
        [
            "connected": connected,
            "host": lastHost,
            "port": Int(lastPort),
            "banner": banner
        ]
    }

    func pair(host: String, port: UInt16, code: String, completion: @escaping (Bool, String) -> Void) {
        queue.async {
            guard let key = ItellAdbKey.loadOrCreate() else {
                DispatchQueue.main.async { completion(false, "ساخت کلید ADB ناموفق بود") }
                return
            }
            self.log("در حال جفت‌سازی با \(host):\(port)…")
            let res = ItellAdbPair.pair(host: host, port: port, code: code, key: key)
            self.log(res.1)
            DispatchQueue.main.async { completion(res.0, res.1) }
        }
    }

    func connect(host: String, port: UInt16, completion: @escaping (Bool, String) -> Void) {
        queue.async {
            self.disconnectLocked()
            var targetHost = host
            var targetPort = port
            if targetHost.isEmpty || targetPort == 0 {
                self.log("در حال جستجوی سرویس ADB روی شبکه…")
                if let found = ItellMdns.findPort(serviceType: "_adb-tls-connect._tcp", timeout: 4.0) {
                    targetHost = found.0
                    targetPort = found.1
                }
            }
            guard !targetHost.isEmpty, targetPort != 0 else {
                let msg = "پورت اتصال پیدا نشد؛ IP:پورت صفحهٔ Wireless debugging را وارد کنید"
                self.log(msg)
                DispatchQueue.main.async { completion(false, msg) }
                return
            }
            guard let key = ItellAdbKey.loadOrCreate() else {
                let msg = "ساخت کلید ADB ناموفق بود"
                self.log(msg)
                DispatchQueue.main.async { completion(false, msg) }
                return
            }
            let sock = ItellRawSocket()
            guard sock.connect(host: targetHost, port: targetPort, timeout: 8) else {
                let msg = "اتصال به \(targetHost):\(targetPort) برقرار نشد"
                self.log(msg)
                DispatchQueue.main.async { completion(false, msg) }
                return
            }
            let pre = ItellAdbClient.openPreTls(sock: sock)
            guard pre.0 else {
                sock.close()
                self.log(pre.1)
                DispatchQueue.main.async { completion(false, pre.1) }
                return
            }
            let tls = ItellTls13Client(sock: sock)
            guard tls.handshake() else {
                sock.close()
                let msg = "TLS handshake failed: \(tls.lastError)"
                self.log(msg)
                DispatchQueue.main.async { completion(false, msg) }
                return
            }
            let c = ItellAdbClient(sock: sock, tls: tls, keyData: key.der, pubKeyString: key.pub)
            guard c.openTransport() else {
                c.close()
                let msg = "اتصال ADB برقرار نشد؛ دوباره جفت‌سازی کنید"
                self.log(msg)
                DispatchQueue.main.async { completion(false, msg) }
                return
            }
            self.client = c
            self.connected = true
            self.banner = c.banner
            self.lastHost = targetHost
            self.lastPort = targetPort
            self.log("ADB متصل شد: \(targetHost):\(targetPort)")
            let setup = [
                "pm grant com.itellios.gateway android.permission.RECORD_AUDIO",
                "pm grant com.itellios.gateway android.permission.READ_PHONE_STATE",
                "pm grant com.itellios.gateway android.permission.READ_PHONE_NUMBERS",
                "pm grant com.itellios.gateway android.permission.CALL_PHONE",
                "pm grant com.itellios.gateway android.permission.ANSWER_PHONE_CALLS",
                "pm grant com.itellios.gateway android.permission.READ_SMS",
                "pm grant com.itellios.gateway android.permission.RECEIVE_SMS",
                "pm grant com.itellios.gateway android.permission.SEND_SMS",
                "pm grant com.itellios.gateway android.permission.READ_CONTACTS",
                "pm grant com.itellios.gateway android.permission.READ_CALL_LOG",
                "pm grant com.itellios.gateway android.permission.POST_NOTIFICATIONS",
                "am start -n com.itellios.gateway/.MainActivity"
            ].joined(separator: "; ")
            _ = c.shell(setup)
            self.log("دسترسی‌های گیت‌وی از طریق ADB تنظیم شد")
            self.notifyState()
            DispatchQueue.main.async { completion(true, "ADB متصل شد") }
        }
    }

    func disconnect() {
        queue.async {
            self.disconnectLocked()
            self.log("اتصال ADB قطع شد")
            self.notifyState()
        }
    }

    private func disconnectLocked() {
        client?.close()
        client = nil
        connected = false
        banner = ""
    }

    func runShell(_ command: String, completion: @escaping (Bool, String) -> Void) {
        queue.async {
            guard let c = self.client, self.connected else {
                DispatchQueue.main.async { completion(false, "ADB متصل نیست") }
                return
            }
            let res = c.shell(command)
            DispatchQueue.main.async { completion(res.0 == 0, res.1) }
        }
    }

    /// Starts the ShellAudio helper (as the shell uid, which holds CAPTURE_AUDIO_OUTPUT)
    /// on the gateway-chosen localhost port.
    func launchAudioAgent(port: Int) {
        let cmd = "APK=$(pm path com.itellios.gateway | head -1 | cut -d: -f2); " +
            "cp \"$APK\" /data/local/tmp/itell-gw.apk 2>/dev/null; " +
            "chmod 644 /data/local/tmp/itell-gw.apk; " +
            "(CLASSPATH=/data/local/tmp/itell-gw.apk nohup app_process /system/bin com.itellios.gateway.ShellAudio \(port) >/dev/null 2>&1 &); " +
            "echo started"
        queue.async {
            guard let c = self.client, self.connected else {
                self.log("درخواست اجرای عامل صدا رسید ولی ADB متصل نیست")
                return
            }
            let res = c.shell(cmd)
            self.log("عامل صدا (ADB) اجرا شد: \(res.1.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }
}
