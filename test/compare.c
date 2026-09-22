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
