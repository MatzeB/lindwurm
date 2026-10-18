#include <assert.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

uint64_t normal(uint64_t);
uint64_t tail(uint64_t);
uint64_t group_tail(uint64_t);
uint64_t local(uint64_t);
uint64_t ordinary(uint64_t);
uint64_t string_attribute(uint64_t);
uint64_t tail_frame(uint64_t);
double variadic(int, double);
void copy(void *, const void *, uint64_t);
void move(void *, const void *, uint64_t);
void fill(void *, unsigned char, uint64_t);
double sine(double);
double explicit_sine(double);

uint64_t local_sink(uint64_t x) { return x + 19; }

int main(void) {
  uint64_t sum = 0;
  const uint64_t rounds = 1000000;
  for (uint64_t i = 0; i < rounds; ++i)
    sum += normal(i) + tail(i);
  assert(sum == rounds * (rounds - 1) + 15 * rounds);
  const uint64_t values[] = {0, 1, 42, UINT64_MAX, INT64_MAX, 1ULL << 63};
  for (unsigned i = 0; i < sizeof(values) / sizeof(values[0]); ++i) {
    uint64_t x = values[i];
    assert(group_tail(x) == x + 7);
    assert(local(x) == x + 19);
    assert(ordinary(x) == x + 11);
    assert(string_attribute(x) == x + 17);
    assert(tail_frame(x) == 2 * x + 18);
  }
  assert(variadic(4, 1.25) == 5.25);
  unsigned char a[1024], b[1024], expected[1024];
  for (unsigned i = 0; i < sizeof(a); ++i)
    a[i] = i * 37;
  copy(b, a, sizeof(a));
  assert(memcmp(a, b, sizeof(a)) == 0);
  memcpy(expected, a, sizeof(a));
  memmove(expected + 3, expected, sizeof(a) - 3);
  move(b + 3, b, sizeof(b) - 3);
  assert(memcmp(b, expected, sizeof(b)) == 0);
  fill(b + 1, 0x97, sizeof(b) - 2);
  memset(expected + 1, 0x97, sizeof(expected) - 2);
  assert(memcmp(b, expected, sizeof(b)) == 0);
  for (int i = -100; i <= 100; ++i) {
    double x = i * 0.125;
    assert(sine(x) == sin(x));
    assert(explicit_sine(x) == sin(x));
  }
  return 0;
}
