#include <stdbool.h>
#include <stdint.h>
#include <string.h>

int8_t _load8(const int8_t *p);
int16_t _load16(const int16_t *p);
bool _load1(const bool *p);
int32_t _load8_both(const int8_t *p);
int32_t _load16_both(const int16_t *p);
int64_t _load8_sext64(const int8_t *p);
int32_t _load8_index(const uint8_t *p, int64_t i);
int32_t _load16_index(const int16_t *p, int64_t i);
void _copy8(int8_t *dst, const int8_t *src);
void _copy16(int16_t *dst, const int16_t *src);
int32_t _load8_compare(const int8_t *p);
int32_t _load16_equal(const int16_t *p, int16_t x);
int32_t _load16_compare_imm(const uint16_t *p);
int32_t _load8_compare_imm(const int8_t *p);
int8_t _load8_mul(const int8_t *p, int8_t x);
int32_t _strlen(const char *s);

#define CHECK(expression) \
    do { \
        if (!(expression)) \
            return __LINE__; \
    } while (0)

int main(void) {
    /* The neighbours of each value must not leak into what is loaded. */
    static const int8_t bytes[] = {-1, 0, 1, -128, 127, -3, 100, -1};
    static const int16_t words[] = {-1, 0, 1, -32768, 32767, -25536, 1234, -1};
    unsigned count = sizeof(bytes) / sizeof(bytes[0]);

    for (unsigned i = 0; i < count; i++) {
        int8_t b = bytes[i];
        int16_t w = words[i];
        CHECK(_load8(&bytes[i]) == b);
        CHECK(_load16(&words[i]) == w);
        CHECK(_load8_both(&bytes[i]) == (int32_t)(uint8_t)b - (int32_t)b);
        CHECK(_load16_both(&words[i]) == (int32_t)(uint16_t)w - (int32_t)w);
        CHECK(_load8_sext64(&bytes[i]) == (int64_t)b);
        CHECK(_load8_index((const uint8_t *)bytes, i) == (uint8_t)b);
        CHECK(_load16_index(words, i) == w);
        CHECK(_load8_compare(&bytes[i]) == (b < 0 ? 1 : 2));
        CHECK(_load16_equal(&words[i], w) == 1);
        CHECK(_load16_equal(&words[i], (int16_t)(w + 1)) == 0);
        CHECK(_load16_compare_imm((const uint16_t *)&words[i]) ==
              ((uint16_t)w > 40000));
        CHECK(_load8_compare_imm(&bytes[i]) == (b == -3));
        CHECK(_load8_mul(&bytes[i], 7) == (int8_t)(b * 7));

        int8_t bytes_out[3] = {0x55, 0x55, 0x55};
        _copy8(&bytes_out[1], &bytes[i]);
        CHECK(bytes_out[0] == 0x55 && bytes_out[1] == b && bytes_out[2] == 0x55);
        int16_t words_out[3] = {0x5555, 0x5555, 0x5555};
        _copy16(&words_out[1], &words[i]);
        CHECK(words_out[0] == 0x5555 && words_out[1] == w &&
              words_out[2] == 0x5555);
    }

    bool yes = true, no = false;
    CHECK(_load1(&yes) && !_load1(&no));
    CHECK(_strlen("") == 0);
    CHECK(_strlen("narrow") == 6);
    CHECK(_strlen("a string with\x80high bytes\xff") == 25);
    return 0;
}
