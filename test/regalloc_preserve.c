#include <assert.h>
#include <stdint.h>
#include <stdio.h>

extern uint64_t preserve_rcx(uint64_t, uint64_t, uint64_t, uint64_t);
extern uint64_t preserve_rdx(uint64_t, uint64_t, uint64_t);
extern uint64_t permute(uint64_t, uint64_t);
extern double permute_fp(double, double);
extern uint64_t preserve_then_spill(uint64_t, uint64_t, uint64_t, uint64_t);

uint64_t mix(uint64_t a, uint64_t b, uint64_t c) {
    return 3 * a + 5 * b + 7 * c;
}

double mix_fp(double a, double b, double c) {
    return 3 * a + 5 * b + 7 * c;
}

int main(void) {
    for (uint64_t i = 1; i < 200; ++i) {
        uint64_t x = i * UINT64_C(0x123456789abcdef);
        uint64_t amount = i % 32;
        uint64_t keep = ~x;
        assert(preserve_rcx(x, amount, 0, keep) == (x << amount) + keep);
        assert(preserve_rdx(x, i, keep) == x / i + keep);
        assert(permute(x, keep) == mix(keep, x, x));
        assert(permute_fp((double)i, 0.5) == mix_fp(0.5, (double)i, (double)i));
        assert(preserve_then_spill(x, amount, 0, keep) ==
               mix(x << amount, 2, 3) + keep);
    }
    puts("register preservation: OK");
}
