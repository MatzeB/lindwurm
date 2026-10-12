#include <stdint.h>

int32_t _and32_reg(int32_t a, int32_t b);
int32_t _and32_imm(int32_t a);
int32_t _and32_load(int32_t a, const int32_t *p);
int64_t _and64_reg(int64_t a, int64_t b);
int64_t _and64_imm(int64_t a);
int64_t _and64_load(int64_t a, const int64_t *p);

int32_t _or32_reg(int32_t a, int32_t b);
int32_t _or32_imm(int32_t a);
int32_t _or32_load(int32_t a, const int32_t *p);
int64_t _or64_reg(int64_t a, int64_t b);
int64_t _or64_imm(int64_t a);
int64_t _or64_load(int64_t a, const int64_t *p);

int32_t _xor32_reg(int32_t a, int32_t b);
int32_t _xor32_imm(int32_t a);
int32_t _xor32_load(int32_t a, const int32_t *p);
int64_t _xor64_reg(int64_t a, int64_t b);
int64_t _xor64_imm(int64_t a);
int64_t _xor64_load(int64_t a, const int64_t *p);

#define CHECK(expression) \
    do { \
        if (!(expression)) \
            return __LINE__; \
    } while (0)

int main(void) {
    const int32_t a32 = 0x70f0c3a5;
    const int32_t b32 = 0x12345678;
    const int64_t a64 = UINT64_C(0x70f0c3a512345678);
    const int64_t b64 = UINT64_C(0x123456789abcdef0);

    CHECK(_and32_reg(a32, b32) == (a32 & b32));
    CHECK(_and32_imm(a32) == (a32 & 305419896));
    CHECK(_and32_load(a32, &b32) == (a32 & b32));
    CHECK(_and64_reg(a64, b64) == (a64 & b64));
    CHECK(_and64_imm(a64) == a64);
    CHECK(_and64_load(a64, &b64) == (a64 & b64));

    CHECK(_or32_reg(a32, b32) == (a32 | b32));
    CHECK(_or32_imm(a32) == (a32 | 305419896));
    CHECK(_or32_load(a32, &b32) == (a32 | b32));
    CHECK(_or64_reg(a64, b64) == (a64 | b64));
    CHECK(_or64_imm(a64) == -1);
    CHECK(_or64_load(a64, &b64) == (a64 | b64));

    CHECK(_xor32_reg(a32, b32) == (a32 ^ b32));
    CHECK(_xor32_imm(a32) == (a32 ^ 305419896));
    CHECK(_xor32_load(a32, &b32) == (a32 ^ b32));
    CHECK(_xor64_reg(a64, b64) == (a64 ^ b64));
    CHECK(_xor64_imm(a64) == ~a64);
    CHECK(_xor64_load(a64, &b64) == (a64 ^ b64));
    return 0;
}
