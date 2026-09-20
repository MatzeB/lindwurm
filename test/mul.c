#include <stdint.h>

int32_t _mul32_reg(int32_t a, int32_t b);
int32_t _mul32_imm(int32_t a);
int32_t _mul32_imm_negative(int32_t a);
int32_t _mul32_imm_left(int32_t a);
int32_t _mul32_load(int32_t a, const int32_t *p);
int32_t _mul32_load_left(int32_t a, const int32_t *p);
int32_t _mul32_load_imm(const int32_t *p);
int64_t _mul64_reg(int64_t a, int64_t b);
int64_t _mul64_imm(int64_t a);
int64_t _mul64_imm_wide(int64_t a);
int64_t _mul64_load(int64_t a, const int64_t *p);
int64_t _mul64_load_imm(const int64_t *p);
int32_t _mul32_by2(int32_t a);
int32_t _mul32_by3(int32_t a);
int64_t _mul64_by5(int64_t a);
int64_t _mul64_by9(int64_t a);
int32_t _mul32_by16(int32_t a);
int64_t _mul64_by1024(int64_t a);
int32_t _mul_index(const int32_t *p, int64_t i);
int16_t _mul16(int16_t a, int16_t b);
int8_t _mul8_imm(int8_t a);
int32_t _mul_shared(int32_t a, int32_t b);

int32_t _identity(int32_t a) { return a; }

#define CHECK(expression) \
    do { \
        if (!(expression)) \
            return __LINE__; \
    } while (0)

/* Unsigned arithmetic wraps the way `mul` does, without undefined behavior. */
static int32_t mul32(int32_t a, int32_t b) {
    return (int32_t)((uint32_t)a * (uint32_t)b);
}

static int64_t mul64(int64_t a, int64_t b) {
    return (int64_t)((uint64_t)a * (uint64_t)b);
}

int main(void) {
    static const int32_t values32[] = {0, 1, -1, 2, 7, -13, 46341, 0x12345678,
                                       INT32_MAX, INT32_MIN};
    static const int64_t values64[] = {0, 1, -1, 3, -13, 0x123456789abcdef0,
                                       3037000500, INT64_MAX, INT64_MIN};
    static const int32_t table[] = {10, 20, 30, 40, 50};
    unsigned n32 = sizeof(values32) / sizeof(values32[0]);
    unsigned n64 = sizeof(values64) / sizeof(values64[0]);

    for (unsigned i = 0; i < n32; i++) {
        int32_t a = values32[i];
        CHECK(_mul32_imm(a) == mul32(a, 1000));
        CHECK(_mul32_imm_negative(a) == mul32(a, -7));
        CHECK(_mul32_imm_left(a) == mul32(a, 100));
        CHECK(_mul32_load_imm(&a) == mul32(a, 37));
        CHECK(_mul32_by2(a) == mul32(a, 2));
        CHECK(_mul32_by3(a) == mul32(a, 3));
        CHECK(_mul32_by16(a) == mul32(a, 16));
        CHECK(_mul16((int16_t)a, 321) == (int16_t)mul32((int16_t)a, 321));
        CHECK(_mul8_imm((int8_t)a) == (int8_t)mul32((int8_t)a, 23));
        for (unsigned j = 0; j < n32; j++) {
            int32_t b = values32[j];
            CHECK(_mul32_reg(a, b) == mul32(a, b));
            CHECK(_mul32_load(a, &b) == mul32(a, b));
            CHECK(_mul32_load_left(a, &b) == mul32(a, b));
            CHECK(_mul_shared(a, b) == mul32(mul32(a, b), 2));
        }
    }
    for (unsigned i = 0; i < n64; i++) {
        int64_t a = values64[i];
        CHECK(_mul64_imm(a) == mul64(a, -1000));
        CHECK(_mul64_imm_wide(a) == mul64(a, 1311768467463790320));
        CHECK(_mul64_load_imm(&a) == mul64(a, 37));
        CHECK(_mul64_by5(a) == mul64(a, 5));
        CHECK(_mul64_by9(a) == mul64(a, 9));
        CHECK(_mul64_by1024(a) == mul64(a, 1024));
        for (unsigned j = 0; j < n64; j++) {
            int64_t b = values64[j];
            CHECK(_mul64_reg(a, b) == mul64(a, b));
            CHECK(_mul64_load(a, &b) == mul64(a, b));
        }
    }
    for (int64_t i = 0; i < 5; i++)
        CHECK(_mul_index(table, i) == table[i]);
    return 0;
}
