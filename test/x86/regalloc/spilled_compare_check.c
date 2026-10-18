#include <stdint.h>
#include <stdio.h>

static uint64_t right_value;
uint64_t compare_rhs(void) { return right_value; }
extern unsigned compare64(uint64_t);
extern unsigned compare32(uint32_t);
extern unsigned compare16(uint16_t);
extern unsigned compare8(uint8_t);

static int check(uint64_t a, uint64_t b) {
  right_value = b;
  unsigned want64 = (a == b) | ((a != b) << 1) |
      (((int64_t)a < (int64_t)b) << 2) |
      (((int64_t)a > (int64_t)b) << 3) | ((a < b) << 4) | ((a > b) << 5);
  uint32_t x = (uint32_t)a, y = (uint32_t)b;
  unsigned want32 = (x == y) | ((x != y) << 1) |
      (((int32_t)x < (int32_t)y) << 2) |
      (((int32_t)x > (int32_t)y) << 3) | ((x < y) << 4) | ((x > y) << 5);
  uint16_t x16 = (uint16_t)a, y16 = (uint16_t)b;
  unsigned want16 = (x16 == y16) | ((x16 != y16) << 1) |
      (((int16_t)x16 < (int16_t)y16) << 2) |
      (((int16_t)x16 > (int16_t)y16) << 3) |
      ((x16 < y16) << 4) | ((x16 > y16) << 5);
  uint8_t x8 = (uint8_t)a, y8 = (uint8_t)b;
  unsigned want8 = (x8 == y8) | ((x8 != y8) << 1) |
      (((int8_t)x8 < (int8_t)y8) << 2) |
      (((int8_t)x8 > (int8_t)y8) << 3) |
      ((x8 < y8) << 4) | ((x8 > y8) << 5);
  if (compare64(a) != want64 || compare32(x) != want32 ||
      compare16(x16) != want16 || compare8(x8) != want8) {
    fprintf(stderr, "spilled comparison mismatch\n");
    return 1;
  }
  return 0;
}

int main(void) {
  static const uint64_t edges[] = {
    0, 1, 2, 127, 128, 255, 32767, 32768, 65535, UINT32_MAX, INT32_MAX, UINT64_C(0x80000000),
    INT64_MAX, UINT64_C(0x8000000000000000), UINT64_MAX, UINT64_MAX-1
  };
  for (unsigned i = 0; i < sizeof(edges)/sizeof(edges[0]); ++i)
    for (unsigned j = 0; j < sizeof(edges)/sizeof(edges[0]); ++j)
      if (check(edges[i], edges[j])) return 1;
  uint64_t seed = UINT64_C(0xa513940ecb7682df);
  for (int i = 0; i < 4096; ++i) {
    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
    uint64_t a = seed;
    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17;
    if (check(a, seed)) return 1;
  }
  return 0;
}
