#include <stdint.h>

int32_t _cmp_rr(int32_t a, int32_t b);
int32_t _cmp_ri64(uint64_t a);
int32_t _cmp_rm(int32_t a, const int32_t *p);
int32_t _cmp_mr(const uint64_t *p, uint64_t a);
int32_t _cmp_mi(const int32_t *p);
int32_t _cmp_m0(const int64_t *p);
int32_t _test_rr(int32_t a);
int32_t _test_mask(int32_t a);
int32_t _test_and_rr(int64_t a, int64_t b);
int32_t _test_mask_mem(const int32_t *p);
int32_t _sign_nonneg(int32_t a);
int32_t _sign_neg(int64_t a);
int32_t _load_used_twice(const int32_t *p);
int32_t _const_left(int32_t a);
int32_t _sub_swapped(int32_t a, int32_t b);
int32_t _flags_dec(int32_t n);
int32_t _flags_and_signed(int32_t a, int32_t b);
int32_t _flags_and_greater(int32_t a, int32_t b);
int32_t _flags_add_greater(int32_t a, int32_t b);
int32_t _flags_sub_equal(int32_t a, int32_t b);
int64_t _flags_add_memory(const int64_t *p, int64_t a);
int32_t _bt_shl32(uint32_t x, uint32_t n);
int32_t _bt_lshr64(uint64_t x, uint64_t n);
int32_t _bt_const64(uint64_t x);
int32_t _bt_load(const uint32_t *p, uint32_t n);
uint32_t _shl_masked(uint32_t x, uint32_t n);

#define CHECK(expression) \
    do { \
        if (!(expression)) \
            return __LINE__; \
    } while (0)

int main(void) {
    static const int32_t ints[] = {
        0, 1, -1, 5, 6, 7, 8, 12, 256, 257, -256, 1000, INT32_MIN, INT32_MAX,
    };
    static const uint64_t longs[] = {
        0, 1, 999, 1000, 1001, UINT64_MAX, (uint64_t)INT64_MIN, INT64_MAX,
    };
    int n = sizeof(ints) / sizeof(ints[0]);
    int m = sizeof(longs) / sizeof(longs[0]);
    for (int i = 0; i < n; ++i) {
        int32_t a = ints[i];
        CHECK(_cmp_mi(&ints[i]) == (a > 7));
        CHECK(_test_rr(a) == (a != 0));
        CHECK(_test_mask(a) == ((a & 12) == 0));
        CHECK(_test_mask_mem(&ints[i]) == ((a & 256) != 0));
        CHECK(_sign_nonneg(a) == (a >= 0));
        CHECK(_load_used_twice(&ints[i]) == (a > 7 ? a : 0));
        CHECK(_const_left(a) == (5 < a));
        for (int j = 0; j < n; ++j) {
            CHECK(_cmp_rr(a, ints[j]) == (a < ints[j]));
            CHECK(_cmp_rm(a, &ints[j]) == (a < ints[j]));
            /* Stay clear of overflow, which the IR leaves undefined. */
            if ((a >= 0) == (ints[j] >= 0) || a == ints[j]) {
                CHECK(_sub_swapped(a, ints[j]) == (ints[j] < a ? a - ints[j] : 0));
            }
        }
    }
    for (int32_t k = 1; k <= 20; ++k)
        CHECK(_flags_dec(k) == 3 * k);
    static const uint64_t patterns[] = {
        0, 1, 0x80000000, 0xdeadbeef, 0x10000000000ULL, 0xfedcba9876543210ULL,
        0xffffffffffffffffULL, 0x8000000000000000ULL,
    };
    for (int i = 0; i < (int)(sizeof(patterns) / sizeof(patterns[0])); ++i) {
        uint64_t x = patterns[i];
        uint32_t w = (uint32_t)x;
        CHECK(_bt_const64(x) == ((x >> 40) & 1));
        for (uint32_t n = 0; n < 64; ++n) {
            /* Indices past the width, which the and cuts down, included. */
            CHECK(_bt_shl32(w, n + 32) == ((w >> (n & 31)) & 1));
            CHECK(_bt_lshr64(x, n) == !((x >> n) & 1));
            CHECK(_shl_masked(w, n) == (w << (n & 31)));
            if (n < 32)
                CHECK(_bt_load(&w, n) == ((w >> n) & 1));
        }
    }
    for (int i = 0; i < n; ++i) {
        for (int j = 0; j < n; ++j) {
            int32_t a = ints[i], b = ints[j];
            CHECK(_flags_and_signed(a, b) == ((a & b) < 0 ? (a & b) : 7));
            CHECK(_flags_and_greater(a, b) == ((a | b) > 0 ? (a | b) : 7));
            /* Only where the sum and difference do not overflow. */
            int64_t sum = (int64_t)a + b, difference = (int64_t)a - b;
            if (sum == (int32_t)sum)
                CHECK(_flags_add_greater(a, b) == (sum > 0 ? (int32_t)sum : 0));
            if (difference == (int32_t)difference)
                CHECK(_flags_sub_equal(a, b) == (a == b ? 100 : (int32_t)difference));
        }
    }
    for (int i = 0; i < m; ++i) {
        for (int j = 0; j < m; ++j) {
            int64_t value = (int64_t)longs[j], a = (int64_t)longs[i];
            int64_t sum = (int64_t)((uint64_t)a + (uint64_t)value);
            CHECK(_flags_add_memory(&value, a) == (sum != 0 ? sum : 5));
        }
    }
    for (int i = 0; i < m; ++i) {
        uint64_t a = longs[i];
        CHECK(_cmp_ri64(a) == (a > 1000));
        CHECK(_cmp_m0((const int64_t *)&longs[i]) == (a == 0));
        CHECK(_sign_neg((int64_t)a) == ((int64_t)a < 0));
        for (int j = 0; j < m; ++j) {
            CHECK(_cmp_mr(&longs[i], longs[j]) == (a < longs[j]));
            CHECK(_test_and_rr((int64_t)a, (int64_t)longs[j]) == ((a & longs[j]) != 0));
        }
    }
    return 0;
}
