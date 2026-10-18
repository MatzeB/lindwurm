#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern uint64_t shared_address(void *, int64_t);

int main(void) {
  unsigned char actual[512], expected[512];
  uint64_t seed = UINT64_C(0x729b1d35c6840fae);
  for (int trial = 0; trial < 128; ++trial) {
    for (unsigned i = 0; i < sizeof(actual); ++i) {
      seed ^= seed << 13;
      seed ^= seed >> 7;
      seed ^= seed << 17;
      actual[i] = (unsigned char)seed;
    }
    memcpy(expected, actual, sizeof(actual));
    int64_t index = trial % 17 - 8;
    unsigned char *want = expected + 192 + trial % 8 + index * 8;
    uint64_t a, b;
    memcpy(&a, want + 8, sizeof(a));
    memcpy(&b, want + 24, sizeof(b));
    uint64_t sum = a + b;
    uint64_t mixed = sum ^ UINT64_C(0xfedcba9876543210);
    memcpy(want, &sum, sizeof(sum));
    memcpy(want + 40, &mixed, sizeof(mixed));
    if (shared_address(actual + 192 + trial % 8, index) != mixed ||
        memcmp(actual, expected, sizeof(actual)) != 0) {
      fprintf(stderr, "shared address mismatch: %d\n", trial);
      return 1;
    }
  }
  return 0;
}
