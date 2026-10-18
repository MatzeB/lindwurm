#include <stdint.h>
#include <string.h>
extern void shared_sse2_32(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t *, unsigned *);
extern void shared_sse2_64(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *, unsigned *);
extern void shared_sse41_32(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t *, unsigned *);
extern void shared_sse41_64(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *, unsigned *);
extern void shared_avx_32(uint32_t, uint32_t, uint32_t, uint32_t, uint32_t *, unsigned *);
extern void shared_avx_64(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *, unsigned *);
int main(void) {
 const uint32_t v32[] = {0x0ULL,0x80000000ULL,0x3f800000ULL,0xbf800000ULL,0x7f800000ULL,0xff800000ULL,0x7fc12345ULL};
 for (unsigned i = 0; i < 7; ++i) for (unsigned j = 0; j < 7; ++j) {
    uint32_t a = v32[i], b = v32[j], t = v32[(i+j)%7], f = v32[(i+j+3)%7];
    float x, y;
    memcpy(&x, &a, sizeof(x)); memcpy(&y, &b, sizeof(y));
    unsigned expected = x < y, flag;
    uint32_t out[3];
    shared_sse2_32(a, b, t, f, out, &flag);
    if (flag != expected || out[0] != (expected ? t : f) ||
        out[1] != (expected ? f : t) || out[2] != (expected ? a : b)) return 1;
    shared_sse41_32(a, b, t, f, out, &flag);
    if (flag != expected || out[0] != (expected ? t : f) ||
        out[1] != (expected ? f : t) || out[2] != (expected ? a : b)) return 1;
    shared_avx_32(a, b, t, f, out, &flag);
    if (flag != expected || out[0] != (expected ? t : f) ||
        out[1] != (expected ? f : t) || out[2] != (expected ? a : b)) return 1;
 }
 const uint64_t v64[] = {0x0ULL,0x8000000000000000ULL,0x3ff0000000000000ULL,0xbff0000000000000ULL,0x7ff0000000000000ULL,0xfff0000000000000ULL,0x7ff8123456789abcULL};
 for (unsigned i = 0; i < 7; ++i) for (unsigned j = 0; j < 7; ++j) {
    uint64_t a = v64[i], b = v64[j], t = v64[(i+j)%7], f = v64[(i+j+3)%7];
    double x, y;
    memcpy(&x, &a, sizeof(x)); memcpy(&y, &b, sizeof(y));
    unsigned expected = x < y, flag;
    uint64_t out[3];
    shared_sse2_64(a, b, t, f, out, &flag);
    if (flag != expected || out[0] != (expected ? t : f) ||
        out[1] != (expected ? f : t) || out[2] != (expected ? a : b)) return 1;
    shared_sse41_64(a, b, t, f, out, &flag);
    if (flag != expected || out[0] != (expected ? t : f) ||
        out[1] != (expected ? f : t) || out[2] != (expected ? a : b)) return 1;
    shared_avx_64(a, b, t, f, out, &flag);
    if (flag != expected || out[0] != (expected ? t : f) ||
        out[1] != (expected ? f : t) || out[2] != (expected ? a : b)) return 1;
 }
 return 0;
}
