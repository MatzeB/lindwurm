// Compare our generated code with an independent, bit-at-a-time loop.
#include <stdint.h>
#include <stdio.h>
#include <string.h>
static uint64_t reference(uint64_t x, unsigned width) {
    uint64_t r = 0;
    for (unsigned i = 0; i < width; ++i) { r = (r << 1) | (x & 1); x >>= 1; }
    return r;
}
extern uint8_t reverse8(uint8_t);
extern void reverse_v16i8(const void *, void *);
extern void reverse_v32i8(const void *, void *);
extern uint16_t reverse16(uint16_t);
extern void reverse_v8i16(const void *, void *);
extern void reverse_v16i16(const void *, void *);
extern uint32_t reverse32(uint32_t);
extern void reverse_v4i32(const void *, void *);
extern void reverse_v8i32(const void *, void *);
extern uint64_t reverse64(uint64_t);
extern void reverse_v2i64(const void *, void *);
extern void reverse_v4i64(const void *, void *);
int main(void) {
 uint64_t seed = 0x123456789abcdef0ULL;
 for (unsigned iteration = 0; iteration < 4096; ++iteration) {
    uint8_t input[32 / sizeof(uint8_t)], output[32 / sizeof(uint8_t)];
    for (unsigned i = 0; i < sizeof(input) / sizeof(input[0]); ++i) {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
        input[i] = iteration < 256 ? iteration + i : seed;
        if (reverse8(input[i]) != reference(input[i], 8)) return 8;
    }
    memset(output, 0xa5, sizeof(output));
    reverse_v16i8(input, output);
    for (unsigned i = 0; i < 16; ++i)
        if (output[i] != reference(input[i], 8)) {
            fprintf(stderr, "v16i8 iteration %u lane %u\n", iteration, i);
            return 1;
        }
    memset(output, 0xa5, sizeof(output));
    reverse_v32i8(input, output);
    for (unsigned i = 0; i < 32; ++i)
        if (output[i] != reference(input[i], 8)) {
            fprintf(stderr, "v32i8 iteration %u lane %u\n", iteration, i);
            return 1;
        }
 }
 for (unsigned iteration = 0; iteration < 4096; ++iteration) {
    uint16_t input[32 / sizeof(uint16_t)], output[32 / sizeof(uint16_t)];
    for (unsigned i = 0; i < sizeof(input) / sizeof(input[0]); ++i) {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
        input[i] = iteration < 256 ? iteration + i : seed;
        if (reverse16(input[i]) != reference(input[i], 16)) return 16;
    }
    memset(output, 0xa5, sizeof(output));
    reverse_v8i16(input, output);
    for (unsigned i = 0; i < 8; ++i)
        if (output[i] != reference(input[i], 16)) {
            fprintf(stderr, "v8i16 iteration %u lane %u\n", iteration, i);
            return 1;
        }
    memset(output, 0xa5, sizeof(output));
    reverse_v16i16(input, output);
    for (unsigned i = 0; i < 16; ++i)
        if (output[i] != reference(input[i], 16)) {
            fprintf(stderr, "v16i16 iteration %u lane %u\n", iteration, i);
            return 1;
        }
 }
 for (unsigned iteration = 0; iteration < 4096; ++iteration) {
    uint32_t input[32 / sizeof(uint32_t)], output[32 / sizeof(uint32_t)];
    for (unsigned i = 0; i < sizeof(input) / sizeof(input[0]); ++i) {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
        input[i] = iteration < 256 ? iteration + i : seed;
        if (reverse32(input[i]) != reference(input[i], 32)) return 32;
    }
    memset(output, 0xa5, sizeof(output));
    reverse_v4i32(input, output);
    for (unsigned i = 0; i < 4; ++i)
        if (output[i] != reference(input[i], 32)) {
            fprintf(stderr, "v4i32 iteration %u lane %u\n", iteration, i);
            return 1;
        }
    memset(output, 0xa5, sizeof(output));
    reverse_v8i32(input, output);
    for (unsigned i = 0; i < 8; ++i)
        if (output[i] != reference(input[i], 32)) {
            fprintf(stderr, "v8i32 iteration %u lane %u\n", iteration, i);
            return 1;
        }
 }
 for (unsigned iteration = 0; iteration < 4096; ++iteration) {
    uint64_t input[32 / sizeof(uint64_t)], output[32 / sizeof(uint64_t)];
    for (unsigned i = 0; i < sizeof(input) / sizeof(input[0]); ++i) {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
        input[i] = iteration < 256 ? iteration + i : seed;
        if (reverse64(input[i]) != reference(input[i], 64)) return 64;
    }
    memset(output, 0xa5, sizeof(output));
    reverse_v2i64(input, output);
    for (unsigned i = 0; i < 2; ++i)
        if (output[i] != reference(input[i], 64)) {
            fprintf(stderr, "v2i64 iteration %u lane %u\n", iteration, i);
            return 1;
        }
    memset(output, 0xa5, sizeof(output));
    reverse_v4i64(input, output);
    for (unsigned i = 0; i < 4; ++i)
        if (output[i] != reference(input[i], 64)) {
            fprintf(stderr, "v4i64 iteration %u lane %u\n", iteration, i);
            return 1;
        }
 }
 return 0;
}
