#include "ItellSpake2.h"
#include <string.h>

typedef unsigned __int128 u128;

typedef struct { uint64_t v[4]; } fe;

typedef struct {
    fe X, Y, Z, T;
} ge_p3;

static const fe FE_P = {{0xffffffffffffffedULL, 0xffffffffffffffffULL,
                         0xffffffffffffffffULL, 0x7fffffffffffffffULL}};
static const fe FE_D = {{0x75eb4dca135978a3ULL, 0x00700a4d4141d8abULL,
                         0x8cc740797779e898ULL, 0x52036cee2b6ffe73ULL}};
static const fe FE_D2 = {{0xebd69b9426b2f159ULL, 0x00e0149a8283b156ULL,
                          0x198e80f2eef3d130ULL, 0x2406d9dc56dffce7ULL}};
static const fe FE_SQRTM1 = {{0xc4ee1b274a0ea0b0ULL, 0x2f431806ad2fe478ULL,
                              0x2b4d00993dfbd7a7ULL, 0x2b8324804fc1df0bULL}};
static const fe FE_ONE = {{1ULL, 0ULL, 0ULL, 0ULL}};

static const uint64_t SC_L[4] = {0x5812631a5cf5d3edULL, 0x14def9dea2f79cd6ULL,
                                 0x0000000000000000ULL, 0x1000000000000000ULL};

/* Encoded points (Edwards y with x sign bit), from BoringSSL spake25519.cc */
static const uint8_t PT_M[32] = {
    0x5a, 0xda, 0x7e, 0x4b, 0xf6, 0xdd, 0xd9, 0xad, 0xb6, 0x62, 0x6d, 0x32, 0x13, 0x1c, 0x6b, 0x5c,
    0x51, 0xa1, 0xe3, 0x47, 0xa3, 0x47, 0x8f, 0x53, 0xcf, 0xcf, 0x44, 0x1b, 0x88, 0xee, 0xd1, 0x2e};
static const uint8_t PT_N[32] = {
    0x10, 0xe3, 0xdf, 0x0a, 0xe3, 0x7d, 0x8e, 0x7a, 0x99, 0xb5, 0xfe, 0x74, 0xb4, 0x46, 0x72, 0x10,
    0x3d, 0xbd, 0xdc, 0xbd, 0x06, 0xaf, 0x68, 0x0d, 0x71, 0x32, 0x9a, 0x11, 0x69, 0x3b, 0xc7, 0x78};
static const uint8_t PT_B[32] = {
    0x58, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66,
    0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66, 0x66};

static const uint8_t EXP_P_MINUS_2[32] = {
    0xeb, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x7f};
static const uint8_t EXP_P_PLUS_3_DIV_8[32] = {
    0xfe, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x0f};

/* ---------------- field arithmetic (mod 2^255-19) ---------------- */

static int fe_cmp(const fe *a, const fe *b) {
    int i;
    for (i = 3; i >= 0; i--) {
        if (a->v[i] < b->v[i]) return -1;
        if (a->v[i] > b->v[i]) return 1;
    }
    return 0;
}

static int fe_iszero(const fe *a) {
    return (a->v[0] | a->v[1] | a->v[2] | a->v[3]) == 0;
}

static void fe_add_raw(fe *h, const fe *f, const fe *g) {
    u128 carry = 0;
    int i;
    for (i = 0; i < 4; i++) {
        u128 cur = (u128)f->v[i] + g->v[i] + carry;
        h->v[i] = (uint64_t)cur;
        carry = cur >> 64;
    }
}

static void fe_sub_raw(fe *h, const fe *f, const fe *g) {
    uint64_t borrow = 0;
    int i;
    for (i = 0; i < 4; i++) {
        u128 av = f->v[i];
        u128 bv = (u128)g->v[i] + borrow;
        h->v[i] = (uint64_t)(av - bv);
        borrow = (av < bv) ? 1 : 0;
    }
}

static void fe_add(fe *h, const fe *f, const fe *g) {
    fe_add_raw(h, f, g);
    if (fe_cmp(h, &FE_P) >= 0) fe_sub_raw(h, h, &FE_P);
}

static void fe_sub(fe *h, const fe *f, const fe *g) {
    if (fe_cmp(f, g) >= 0) {
        fe_sub_raw(h, f, g);
    } else {
        fe t;
        fe_add_raw(&t, f, &FE_P);
        fe_sub_raw(h, &t, g);
    }
}

static void fe_neg(fe *h, const fe *f) {
    if (fe_iszero(f)) {
        memset(h, 0, sizeof(*h));
    } else {
        fe_sub_raw(h, &FE_P, f);
    }
}

static void fe_mul(fe *h, const fe *f, const fe *g) {
    uint64_t t[8];
    uint64_t r[4];
    u128 c, cur;
    int i, j, k;

    memset(t, 0, sizeof(t));
    for (i = 0; i < 4; i++) {
        u128 carry = 0;
        for (j = 0; j < 4; j++) {
            u128 cc = (u128)f->v[i] * g->v[j] + t[i + j] + carry;
            t[i + j] = (uint64_t)cc;
            carry = cc >> 64;
        }
        t[i + 4] = (uint64_t)carry;
    }

    c = 0;
    for (i = 0; i < 4; i++) {
        cur = (u128)t[i + 4] * 38 + t[i] + c;
        r[i] = (uint64_t)cur;
        c = cur >> 64;
    }
    cur = (u128)c * 38;
    for (i = 0; i < 4 && cur; i++) {
        cur += r[i];
        r[i] = (uint64_t)cur;
        cur >>= 64;
    }
    if (cur) {
        u128 cur2 = (u128)cur * 38;
        for (i = 0; i < 4 && cur2; i++) {
            cur2 += r[i];
            r[i] = (uint64_t)cur2;
            cur2 >>= 64;
        }
    }
    for (i = 0; i < 4; i++) h->v[i] = r[i];
    for (k = 0; k < 2; k++) {
        if (fe_cmp(h, &FE_P) >= 0) fe_sub_raw(h, h, &FE_P);
    }
}

static void fe_sq(fe *h, const fe *f) {
    fe_mul(h, f, f);
}

static void fe_pow(fe *h, const fe *a, const uint8_t exp[32]) {
    fe r;
    int i;
    memset(&r, 0, sizeof(r));
    r.v[0] = 1;
    for (i = 255; i >= 0; i--) {
        fe_sq(&r, &r);
        if ((exp[i >> 3] >> (i & 7)) & 1) fe_mul(&r, &r, a);
    }
    *h = r;
}

static void fe_inv(fe *h, const fe *a) {
    fe_pow(h, a, EXP_P_MINUS_2);
}

static void fe_frombytes(fe *h, const uint8_t s[32]) {
    int i, j;
    for (i = 0; i < 4; i++) {
        uint64_t w = 0;
        for (j = 0; j < 8; j++) w |= (uint64_t)s[i * 8 + j] << (8 * j);
        h->v[i] = w;
    }
    h->v[3] &= 0x7fffffffffffffffULL;
    if (fe_cmp(h, &FE_P) >= 0) fe_sub_raw(h, h, &FE_P);
}

static void fe_tobytes(uint8_t s[32], const fe *h) {
    int i, j;
    for (i = 0; i < 4; i++) {
        for (j = 0; j < 8; j++) s[i * 8 + j] = (uint8_t)(h->v[i] >> (8 * j));
    }
}

static int fe_isnegative(const fe *a) {
    return (int)(a->v[0] & 1);
}

/* ---------------- edwards25519 group ---------------- */

static void ge_zero(ge_p3 *r) {
    memset(r, 0, sizeof(*r));
    r->Y.v[0] = 1;
    r->Z.v[0] = 1;
}

static void ge_add(ge_p3 *r, const ge_p3 *p, const ge_p3 *q) {
    fe a, b, c, d, e, f, g, h;
    fe_sub(&a, &p->Y, &p->X);
    fe_sub(&b, &q->Y, &q->X);
    fe_mul(&a, &a, &b);
    fe_add(&b, &p->Y, &p->X);
    fe_add(&c, &q->Y, &q->X);
    fe_mul(&b, &b, &c);
    fe_mul(&c, &p->T, &q->T);
    fe_mul(&c, &c, &FE_D2);
    fe_mul(&d, &p->Z, &q->Z);
    fe_add(&d, &d, &d);
    fe_sub(&e, &b, &a);
    fe_sub(&f, &d, &c);
    fe_add(&g, &d, &c);
    fe_add(&h, &b, &a);
    fe_mul(&r->X, &e, &f);
    fe_mul(&r->Y, &g, &h);
    fe_mul(&r->T, &e, &h);
    fe_mul(&r->Z, &f, &g);
}

static void ge_dbl(ge_p3 *r, const ge_p3 *p) {
    fe a, b, c, d, e, g, f, h, t;
    fe_sq(&a, &p->X);
    fe_sq(&b, &p->Y);
    fe_sq(&c, &p->Z);
    fe_add(&c, &c, &c);
    fe_add(&t, &p->X, &p->Y);
    fe_sq(&t, &t);
    fe_sub(&e, &t, &a);
    fe_sub(&e, &e, &b);
    fe_neg(&d, &a);
    fe_add(&g, &d, &b);
    fe_sub(&f, &g, &c);
    fe_sub(&h, &d, &b);
    fe_mul(&r->X, &e, &f);
    fe_mul(&r->Y, &g, &h);
    fe_mul(&r->T, &e, &h);
    fe_mul(&r->Z, &f, &g);
}

static void ge_scalarmult(ge_p3 *r, const uint8_t s[32], const ge_p3 *p) {
    ge_p3 acc;
    int i;
    ge_zero(&acc);
    for (i = 255; i >= 0; i--) {
        ge_dbl(&acc, &acc);
        if ((s[i >> 3] >> (i & 7)) & 1) ge_add(&acc, &acc, p);
    }
    *r = acc;
}

static void ge_tobytes(uint8_t s[32], const ge_p3 *p) {
    fe zi, x, y;
    fe_inv(&zi, &p->Z);
    fe_mul(&x, &p->X, &zi);
    fe_mul(&y, &p->Y, &zi);
    fe_tobytes(s, &y);
    s[31] ^= (uint8_t)(fe_isnegative(&x) << 7);
}

static int ge_frombytes(ge_p3 *r, const uint8_t s[32]) {
    fe y, y2, u, v, x2, x, x2check, t;
    int sign = s[31] >> 7;

    fe_frombytes(&y, s);
    fe_sq(&y2, &y);
    fe_sub(&u, &y2, &FE_ONE);
    fe_mul(&v, &FE_D, &y2);
    fe_add(&v, &v, &FE_ONE);
    fe_inv(&t, &v);
    fe_mul(&x2, &u, &t);
    fe_pow(&x, &x2, EXP_P_PLUS_3_DIV_8);
    fe_sq(&x2check, &x);
    if (fe_cmp(&x2check, &x2) != 0) {
        fe_mul(&x, &x, &FE_SQRTM1);
        fe_sq(&x2check, &x);
        if (fe_cmp(&x2check, &x2) != 0) return 0;
    }
    if (fe_iszero(&x) && sign) return 0;
    if (fe_isnegative(&x) != sign) fe_neg(&x, &x);

    r->X = x;
    r->Y = y;
    memset(&r->Z, 0, sizeof(r->Z));
    r->Z.v[0] = 1;
    fe_mul(&r->T, &x, &y);
    return 1;
}

/* ---------------- scalars ---------------- */

static void sc_reduce(uint8_t out[32], const uint8_t in[64]) {
    uint64_t r[4] = {0, 0, 0, 0};
    int i, j;

    for (i = 511; i >= 0; i--) {
        uint64_t carry = (uint64_t)((in[i >> 3] >> (i & 7)) & 1);
        int ge = 1;
        for (j = 0; j < 4; j++) {
            uint64_t nc = r[j] >> 63;
            r[j] = (r[j] << 1) | carry;
            carry = nc;
        }
        for (j = 3; j >= 0; j--) {
            if (r[j] < SC_L[j]) {
                ge = 0;
                break;
            }
            if (r[j] > SC_L[j]) {
                ge = 1;
                break;
            }
        }
        if (ge) {
            uint64_t borrow = 0;
            for (j = 0; j < 4; j++) {
                u128 av = r[j];
                u128 bv = (u128)SC_L[j] + borrow;
                r[j] = (uint64_t)(av - bv);
                borrow = (av < bv) ? 1 : 0;
            }
        }
    }
    for (i = 0; i < 4; i++) {
        for (j = 0; j < 8; j++) out[i * 8 + j] = (uint8_t)(r[i] >> (8 * j));
    }
}

static void sc_add_small(uint8_t s[32], const uint64_t add[4]) {
    uint64_t w[4];
    u128 carry = 0;
    int i, j;
    for (i = 0; i < 4; i++) {
        w[i] = 0;
        for (j = 0; j < 8; j++) w[i] |= (uint64_t)s[i * 8 + j] << (8 * j);
    }
    for (i = 0; i < 4; i++) {
        u128 cur = (u128)w[i] + add[i] + carry;
        w[i] = (uint64_t)cur;
        carry = cur >> 64;
    }
    for (i = 0; i < 4; i++) {
        for (j = 0; j < 8; j++) s[i * 8 + j] = (uint8_t)(w[i] >> (8 * j));
    }
}

/* ---------------- SPAKE2 ---------------- */

static void pw_scalar(uint8_t ps[32], const uint8_t pw_hash[64]) {
    static const uint64_t L2[4] = {0xb024c634b9eba7daULL, 0x29bdf3bd45ef39acULL,
                                   0x0000000000000000ULL, 0x2000000000000000ULL};
    static const uint64_t L4[4] = {0x60498c6973d74fb4ULL, 0x537be77a8bde7359ULL,
                                   0x0000000000000000ULL, 0x4000000000000000ULL};
    sc_reduce(ps, pw_hash);
    if (ps[0] & 1) sc_add_small(ps, SC_L);
    if (ps[0] & 2) sc_add_small(ps, L2);
    if (ps[0] & 4) sc_add_small(ps, L4);
}

int itell_spake2_start(int is_client, const uint8_t pw_hash[64],
                       const uint8_t rand64[64], uint8_t out_msg[32],
                       itell_spake2_ctx *ctx) {
    uint8_t red[32];
    uint8_t a[32];
    uint8_t tmp[32];
    ge_p3 base, P, maskpt, mask, pstar;
    int i;

    if (!ctx || !pw_hash || !rand64 || !out_msg) return 0;

    memset(ctx, 0, sizeof(*ctx));
    ctx->role = is_client ? 1 : 0;

    sc_reduce(red, rand64);
    /* a = red * 8 */
    for (i = 0; i < 32; i++) {
        uint64_t cur = (uint64_t)red[i] << 3;
        if (i > 0) cur |= (uint64_t)red[i - 1] >> 5;
        a[i] = (uint8_t)cur;
    }
    memcpy(ctx->a, a, 32);
    pw_scalar(ctx->ps, pw_hash);

    if (!ge_frombytes(&base, PT_B)) return 0;
    ge_scalarmult(&P, a, &base);

    if (!ge_frombytes(&maskpt, is_client ? PT_M : PT_N)) return 0;
    ge_scalarmult(&mask, ctx->ps, &maskpt);

    ge_add(&pstar, &P, &mask);
    ge_tobytes(out_msg, &pstar);
    memcpy(ctx->msg, out_msg, 32);
    (void)tmp;
    return 1;
}

int itell_spake2_finish(const itell_spake2_ctx *ctx, const uint8_t their_msg[32],
                        uint8_t out_shared[32]) {
    ge_p3 qstar, peers_mask_pt, peers_mask, q, shared;

    if (!ctx || !their_msg || !out_shared) return 0;
    if (!ge_frombytes(&qstar, their_msg)) return 0;
    if (!ge_frombytes(&peers_mask_pt, ctx->role ? PT_N : PT_M)) return 0;
    ge_scalarmult(&peers_mask, ctx->ps, &peers_mask_pt);

    /* q = qstar - peers_mask : negate mask by negating X and T */
    fe_neg(&peers_mask.X, &peers_mask.X);
    fe_neg(&peers_mask.T, &peers_mask.T);
    ge_add(&q, &qstar, &peers_mask);

    ge_scalarmult(&shared, ctx->a, &q);
    ge_tobytes(out_shared, &shared);
    return 1;
}
