#include <stdint.h>

int32_t _fshl32(int32_t a, int32_t b, int32_t count);
int64_t _fshl64_7(int64_t a, int64_t b);
int32_t _fshr32(int32_t a, int32_t b, int32_t count);
int64_t _fshr64_7(int64_t a, int64_t b);
int32_t _rotl32(int32_t a, int32_t count);
int64_t _rotl64_7(int64_t a);
int32_t _rotr32(int32_t a, int32_t count);
int64_t _rotr64_7(int64_t a);
int32_t _rotl32_pattern(int32_t a, int32_t count);
int32_t _fshl32_pattern(int32_t a, int32_t b);

static uint32_t fshl32(uint32_t a, uint32_t b, uint32_t count) {
    count &= 31;
    return count == 0 ? a : (a << count) | (b >> (32 - count));
}

static uint64_t fshl64(uint64_t a, uint64_t b, uint64_t count) {
    count &= 63;
    return count == 0 ? a : (a << count) | (b >> (64 - count));
}

static uint32_t fshr32(uint32_t a, uint32_t b, uint32_t count) {
    count &= 31;
    return count == 0 ? b : (b >> count) | (a << (32 - count));
}

static uint64_t fshr64(uint64_t a, uint64_t b, uint64_t count) {
    count &= 63;
    return count == 0 ? b : (b >> count) | (a << (64 - count));
}

#define CHECK(expression) \
    do { \
        if (!(expression)) \
            return __LINE__; \
    } while (0)

int main(void) {
    const uint32_t a32 = UINT32_C(0x70f0c3a5);
    const uint32_t b32 = UINT32_C(0x12345678);
    const uint64_t a64 = UINT64_C(0x70f0c3a512345678);
    const uint64_t b64 = UINT64_C(0x123456789abcdef0);

    CHECK(_fshl32(a32, b32, 19) == fshl32(a32, b32, 19));
    CHECK(_fshl64_7(a64, b64) == fshl64(a64, b64, 7));
    CHECK(_fshr32(a32, b32, 19) == fshr32(a32, b32, 19));
    CHECK(_fshr64_7(a64, b64) == fshr64(a64, b64, 7));
    CHECK(_rotl32(a32, 19) == fshl32(a32, a32, 19));
    CHECK(_rotl64_7(a64) == fshl64(a64, a64, 7));
    CHECK(_rotr32(a32, 19) == fshr32(a32, a32, 19));
    CHECK(_rotr64_7(a64) == fshr64(a64, a64, 7));
    CHECK(_rotl32_pattern(a32, 19) == fshl32(a32, a32, 19));
    CHECK(_fshl32_pattern(a32, b32) == fshl32(a32, b32, 7));
    return 0;
}
