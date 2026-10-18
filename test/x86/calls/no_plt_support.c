#include <stdarg.h>
#include <stdint.h>

uint64_t sink(uint64_t x) { return x + 7; }
uint64_t group_sink(uint64_t x) { return x + 7; }
uint64_t plain(uint64_t x) { return x + 11; }
uint64_t string_sink(uint64_t x) { return x + 17; }
double variadic_sink(int n, ...) {
  va_list ap;
  va_start(ap, n);
  double x = va_arg(ap, double);
  va_end(ap);
  return x + n;
}
