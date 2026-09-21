#include <stdint.h>

void _memcpy(void *destination, const void *source, uint64_t length);
void _memmove(void *destination, const void *source, uint64_t length);
void _memset(void *destination, int8_t value, uint64_t length);

int main(void) {
    const uint8_t source[] = {3, 1, 4, 1, 5, 9, 2, 6};
    uint8_t destination[sizeof(source)] = {};
    _memcpy(destination, source, sizeof(source));
    for (uint64_t index = 0; index < sizeof(source); ++index) {
        if (destination[index] != source[index]) {
            return 1;
        }
    }

    _memmove(destination + 1, destination, sizeof(destination) - 1);
    for (uint64_t index = 1; index < sizeof(destination); ++index) {
        if (destination[index] != source[index - 1]) {
            return 1;
        }
    }

    _memset(destination, 0x5a, sizeof(destination));
    for (uint64_t index = 0; index < sizeof(destination); ++index) {
        if (destination[index] != 0x5a) {
            return 1;
        }
    }
    return 0;
}
