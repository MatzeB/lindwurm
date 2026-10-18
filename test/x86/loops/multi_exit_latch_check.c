#include <stdint.h>
extern uint64_t multi_exit(const void *, uint64_t);
int main(void) {
    unsigned char input[1024];
    uint32_t seed = 12345;
    for (unsigned pattern = 0; pattern < 4; ++pattern) {
        for (unsigned i = 0; i < 1024; ++i) {
            seed = seed * 1664525 + 1013904223;
            input[i] = pattern < 3 ? pattern : seed % 3;
        }
        for (unsigned n = 1; n <= 1024; ++n)
            if (multi_exit(input, n) != input[n - 1] + 1u)
                return 1;
    }
    return 0;
}
