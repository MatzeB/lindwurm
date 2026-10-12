#include <stdint.h>

typedef int64_t (*function_type)(void *, int64_t);

int64_t _indirect_argument(int64_t (*function)(int64_t), int64_t value);
int64_t _virtual_call(void *object, int64_t value);
int64_t _virtual_offset_call(void *object, int64_t value);

static int64_t negate(int64_t value) {
    return -value;
}

struct vtable {
    function_type first;
    function_type second;
};

struct object {
    const struct vtable *vtable;
    int64_t factor;
};

static int64_t multiply(void *self, int64_t value) {
    const struct object *object = self;
    return object->factor * value;
}

static int64_t negate_object(void *self, int64_t value) {
    (void)self;
    return -value;
}

int main(void) {
    const struct vtable vtable = {multiply, negate_object};
    const struct object object = {&vtable, -7};
    return _indirect_argument(negate, 42) != -42 ||
           _virtual_call((void *)&object, 6) != -42 ||
           _virtual_offset_call((void *)&object, 6) != -6;
}
