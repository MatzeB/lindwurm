#include <stdint.h>

int32_t _poison_argument(int32_t a);
int32_t _poison_phi(int32_t a);
int32_t _undef_operand(int32_t a);
void _poison_store(int16_t *p);

/* Reads the argument that is defined, and none of the poison ones. */
int32_t _callee(int32_t a, int64_t unused, void *also_unused) {
    (void)unused;
    (void)also_unused;
    return a + 1;
}

#define CHECK(expression) \
    do { \
        if (!(expression)) \
            return __LINE__; \
    } while (0)

int main(void) {
    int16_t words[3] = {0x5555, 0x5555, 0x5555};

    CHECK(_poison_argument(41) == 42);
    /* The poison input belongs to the path whose result is not used. */
    CHECK(_poison_phi(21) == 42);
    CHECK(_poison_phi(0) == 7);
    CHECK(_poison_phi(-5) == 7);
    /* x - x is zero whatever the undef operand turned out to be. */
    CHECK(_undef_operand(123) == 0);
    _poison_store(&words[1]);
    CHECK(words[0] == 0x5555 && words[2] == 0x5555);
    return 0;
}
