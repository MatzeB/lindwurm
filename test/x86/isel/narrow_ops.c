#include <stdint.h>

uint8_t _lshr8(uint32_t x);
int16_t _ashr16(uint32_t x);
uint8_t _lshr8_var(uint32_t x, uint8_t c);
int8_t _ashr8_var(uint32_t x, uint8_t c);
int32_t _ashr12(uint32_t x);
uint64_t _lshr48(uint64_t x);
uint8_t _abs8(uint32_t x);
uint16_t _abs16(uint32_t x);
uint32_t _abs32(int32_t x);
uint64_t _abs64(int64_t x);
int32_t _zext_compare(int32_t a, int32_t b);
int64_t _zext_compare64(uint64_t a, uint64_t b);
int32_t _zext_i1(uint32_t x);
int32_t _zext_i12(uint32_t x);
uint8_t _lshr_load8(const uint8_t *p);
uint64_t _zext_add32(uint32_t a, uint32_t b);
uint64_t _zext_loop(uint32_t n, const void *p);
uint64_t _zext_argument(uint32_t a);

#define CHECK(expression) \
    do { \
        if (!(expression)) \
            return __LINE__; \
    } while (0)

static int32_t sext12(uint32_t x) {
    return (int32_t)(x << 20) >> 20;
}

int main(void) {
    /* Values whose bits above the narrow widths differ from their sign. */
    static const uint32_t words[] = {
        0, 1, 0x7f, 0x80, 0xff, 0x100, 0x1ff, 0x7fff, 0x8000, 0xffff,
        0x10000, 0x12345, 0x800, 0xfff, 0x1800, 0xffffff80, 0x7fffffff,
        0x80000000, 0xffffffff, 0xdeadbeef,
    };
    static const uint64_t longs[] = {
        0, 1, 0x7fffffffffffULL, 0x800000000000ULL, 0xffffffffffffULL,
        0x1000000000000ULL, 0xdeadbeefcafef00dULL, 0x8000000000000000ULL,
        0x7fffffffffffffffULL, 0xffffffffffffffffULL,
    };
    int n = sizeof(words) / sizeof(words[0]);
    int m = sizeof(longs) / sizeof(longs[0]);
    for (int i = 0; i < n; ++i) {
        uint32_t x = words[i];
        CHECK(_lshr8(x) == (uint8_t)((uint8_t)x >> 1));
        CHECK(_ashr16(x) == (int16_t)((int16_t)x >> 3));
        for (uint8_t c = 0; c < 8; ++c) {
            CHECK(_lshr8_var(x, c) == (uint8_t)((uint8_t)x >> c));
            CHECK(_ashr8_var(x, c) == (int8_t)((int8_t)x >> c));
        }
        CHECK(_ashr12(x) == sext12(x) >> 2);
        int8_t b = (int8_t)x;
        int16_t h = (int16_t)x;
        CHECK(_abs8(x) == (uint8_t)(b < 0 ? -b : b));
        CHECK(_abs16(x) == (uint16_t)(h < 0 ? -h : h));
        int32_t w = (int32_t)x;
        CHECK(_abs32(w) == (w < 0 ? 0u - (uint32_t)w : (uint32_t)w));
        CHECK(_zext_i1(x) == (int32_t)(x & 1));
        CHECK(_zext_i12(x) == (int32_t)(x & 0xfff));
        for (int j = 0; j < n; ++j)
            CHECK(_zext_compare((int32_t)x, (int32_t)words[j]) ==
                  ((int32_t)x < (int32_t)words[j]));
    }
    for (int i = 0; i < n; ++i) {
        uint8_t byte = (uint8_t)words[i];
        CHECK(_lshr_load8(&byte) == (uint8_t)(byte >> 2));
        for (int j = 0; j < n; ++j)
            CHECK(_zext_add32(words[i], words[j]) == (uint64_t)(uint32_t)(words[i] + words[j]));
        CHECK(_zext_argument(words[i]) == (uint64_t)words[i]);
    }
    for (uint32_t k = 1; k < 50; ++k)
        CHECK(_zext_loop(k, 0) == (uint64_t)k * (k - 1) / 2);
    for (int i = 0; i < m; ++i) {
        uint64_t x = longs[i];
        CHECK(_lshr48(x) == ((x & 0xffffffffffffULL) >> 5));
        int64_t s = (int64_t)x;
        CHECK(_abs64(s) == (s < 0 ? 0 - x : x));
        for (int j = 0; j < m; ++j)
            CHECK(_zext_compare64(x, longs[j]) == (x < longs[j]));
    }
    return 0;
}
