#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECLARE(name) \
    extern uint64_t lea64_##name(uint64_t, uint64_t); \
    extern uint32_t lea32_##name(uint32_t, uint32_t); \
    extern uint32_t load_##name(uint64_t, uint64_t)
DECLARE(left);
DECLARE(right);
DECLARE(outer);
DECLARE(scaled);
DECLARE(scaled_offset);
DECLARE(negative);
extern void store_scaled_offset(void *, uint64_t, uint32_t);
extern uintptr_t gep_negative(void *);
extern uintptr_t gep_large(void *);
extern uint64_t lea_min(uint64_t, uint64_t);
extern uint64_t lea_max(uint64_t, uint64_t);
extern uint64_t lea_too_large(uint64_t, uint64_t);
extern uint64_t three_terms(uint64_t, uint64_t, uint64_t);
extern uint64_t two_scales(uint64_t, uint64_t);
extern uint32_t nested_gep(void *, uint64_t, uint64_t);
extern uint64_t shared_add(uint64_t, uint64_t);
extern uint64_t shared_gep_index(void *, uint64_t);
extern uint64_t shared_flags(uint64_t, uint64_t);
extern uint32_t narrow_address(void *, uint32_t);
extern uint64_t narrow_pointer(uint64_t);

int main(void) {
    const uint64_t values[] = {0, 1, 7, UINT32_MAX, UINT64_C(1) << 32,
                              UINT64_C(1) << 63, UINT64_MAX};
    for (unsigned i = 0; i < sizeof(values) / sizeof(values[0]); ++i) {
        uint64_t a = values[i];
        assert(narrow_pointer(a) == (uint32_t)a);
        for (unsigned j = 0; j < sizeof(values) / sizeof(values[0]); ++j) {
            uint64_t b = values[j];
            assert(lea64_left(a, b) == a + b + 7);
            assert(lea64_right(a, b) == a + b + 7);
            assert(lea64_outer(a, b) == a + b + 7);
            assert(lea64_scaled(a, b) == a * 4 + b);
            assert(lea64_scaled_offset(a, b) == a + (b + 3) * 4);
            assert(lea64_negative(a, b) == a + b - 7);
            assert(lea32_left(a, b) == (uint32_t)(a + b + 7));
            assert(lea32_right(a, b) == (uint32_t)(a + b + 7));
            assert(lea32_outer(a, b) == (uint32_t)(a + b + 7));
            assert(lea32_scaled(a, b) == (uint32_t)(a * 4 + b));
            assert(lea32_scaled_offset(a, b) == (uint32_t)(a + (b + 3) * 4));
            assert(lea32_negative(a, b) == (uint32_t)(a + b - 7));
            assert(lea_min(a, b) == a + b - UINT64_C(2147483648));
            assert(lea_max(a, b) == a + b + UINT64_C(2147483647));
            assert(lea_too_large(a, b) == a + b + UINT64_C(2147483648));
            assert(three_terms(a, b, 11) == a + b + 11);
            assert(two_scales(a, b) == a * 4 + b * 8);
            assert(shared_add(a, b) == b);
            assert(shared_flags(a, b) == b);
        }
    }

    unsigned char storage[128];
    for (unsigned i = 0; i < sizeof(storage); ++i) storage[i] = i;
    uintptr_t base = (uintptr_t)storage;
    uint32_t expected;
    memcpy(&expected, storage + 12, sizeof(expected));
    assert(load_left(base, 5) == expected);
    assert(load_right(base, 5) == expected);
    assert(load_outer(base, 5) == expected);
    assert(load_scaled(3, base) == expected);
    assert(load_scaled_offset(base, 0) == expected);
    assert(load_negative(base, 19) == expected);
    assert(nested_gep(storage, 4, 2) == expected);
    memcpy(&expected, storage + 6, sizeof(expected));
    assert(narrow_address(storage, UINT32_MAX) == expected);
    uint64_t wide;
    memcpy(&wide, storage + 8, sizeof(wide));
    assert(shared_gep_index(storage, 1) == wide - 8);
    assert(gep_negative(storage + 4) == base);
    assert(gep_large(storage) == base + UINT64_C(2147483648));
    store_scaled_offset(storage, 0, UINT32_C(0x12345678));
    memcpy(&expected, storage + 12, sizeof(expected));
    assert(expected == UINT32_C(0x12345678));
    puts("address modes: OK");
    return 0;
}
