#include <assert.h>
#include <stdint.h>
#include <string.h>

int64_t stack_scalar(int64_t value);
int64_t stack_distinct(void);
int64_t stack_array(int64_t value);
int64_t stack_record(void);
int64_t stack_packed_record(void);
int64_t stack_alignment(void);
int64_t stack_zero_alignment(void);
void stack_markers_only(void);
int64_t stack_branch(int64_t value);

int64_t check_two_slots(int64_t *a, int64_t *b) {
    assert(a != b);
    assert(*a == 17 && *b == 29);
    *a = 41;
    assert(*b == 29);
    return *a + *b;
}

void fill_array(int64_t *slots) {
    assert(((uintptr_t)slots & 15) == 0);
    slots[0] = 10;
    slots[1] = 20;
    slots[2] = 30;
    slots[3] += 7;
}

struct record {
    uint8_t tag;
    int64_t value;
};

void fill_record(struct record *p) {
    assert(((uintptr_t)p & 7) == 0);
    p->tag = 3;
    p->value = 123456789;
}

void fill_packed_record(uint8_t *p) {
    int64_t value = 987654321;
    p[0] = 4;
    memcpy(p + 1, &value, sizeof(value));
}

int main(void) {
    for (int64_t i = -20; i <= 20; ++i) {
        assert(stack_scalar(i) == i);
        assert(stack_array(i) == i + 17);
        assert(stack_branch(i) == i);
    }
    assert(stack_distinct() == 70);
    assert(stack_record() == 123456789);
    assert(stack_packed_record() == 987654321);
    assert(stack_alignment() == 0);
    assert(stack_zero_alignment() == 0);
    stack_markers_only();
    return 0;
}
