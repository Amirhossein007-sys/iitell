#ifndef ITELL_SPAKE2_H
#define ITELL_SPAKE2_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Minimal SPAKE2 (edwards25519 group, BoringSSL-compatible) used for the
 * Android "Wireless debugging" pairing protocol (adb pair client role).
 *
 * The password hash (SHA-512 of the SPAKE2 password) and the transcript hash
 * are computed by the caller (Swift/CryptoKit); this module only performs the
 * group arithmetic.
 */
typedef struct itell_spake2_ctx {
    uint8_t role;      /* 1 = client (Alice), 0 = server (Bob) */
    uint8_t a[32];     /* ephemeral scalar, little endian */
    uint8_t ps[32];    /* password scalar (after the multiple-of-8 fixup) */
    uint8_t msg[32];   /* our encoded message */
} itell_spake2_ctx;

/* Starts the exchange. pw_hash is SHA-512(password). rand64 is 64 random bytes. */
int itell_spake2_start(int is_client, const uint8_t pw_hash[64],
                       const uint8_t rand64[64], uint8_t out_msg[32],
                       itell_spake2_ctx *ctx);

/* Consumes the peer message and writes the 32-byte encoded shared point. */
int itell_spake2_finish(const itell_spake2_ctx *ctx, const uint8_t their_msg[32],
                        uint8_t out_shared[32]);

#ifdef __cplusplus
}
#endif

#endif /* ITELL_SPAKE2_H */
