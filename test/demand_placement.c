#include <stdbool.h>

int duplicate_join(int a, bool side, bool needed, int *p);
int duplicate_loop(int a, bool side, bool needed, int *p, int n);

int main(void) {
    for (int a = -31; a <= 32; ++a) {
        for (int side = 0; side < 2; ++side) {
            for (int needed = 0; needed < 2; ++needed) {
                int expected = needed ? 3 * a : a;
                int stored = side && needed ? 3 * a : 99;
                int memory = 99;
                if (duplicate_join(a, side, needed, &memory) != expected ||
                    memory != stored)
                    return 1;
                for (int n = 1; n <= 4; ++n) {
                    memory = 99;
                    if (duplicate_loop(a, side, needed, &memory, n) != expected ||
                        memory != stored)
                        return 2;
                }
            }
        }
    }
    return 0;
}
