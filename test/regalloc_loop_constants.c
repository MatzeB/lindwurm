#include <assert.h>
#include <stdint.h>
#include <stdio.h>

struct node {
    struct node *next;
    int32_t state;
    void *payload;
    struct node *(*fn)(void *, struct node *);
    uint64_t tag;
};

extern void walk(struct node *);
extern uint64_t last_tag;
static unsigned calls;

static struct node *callback(void *arg, struct node *node) {
    assert(arg == (node->state == 3 ? node->payload : NULL));
    ++calls;
    /* Exercise the caller-saved registers the loop's constants must survive. */
    __asm__ volatile("" : : : "rax", "rcx", "rdx", "rsi", "rdi", "r8",
                     "r9", "r10", "r11", "memory");
    return node->next;
}

int main(void) {
    struct node nodes[65];
    for (unsigned size = 1; size <= 65; ++size) {
        unsigned expected_calls = 0;
        uint64_t expected_tag = 0;
        for (unsigned i = 0; i < size; ++i) {
            int state = i % 8;
            nodes[i] = (struct node){i + 1 < size ? &nodes[i + 1] : NULL,
                                    state, &nodes[i], callback, i + 100};
            if (state == 0 || state == 1 || state == 3) {
                ++expected_calls;
                expected_tag = nodes[i].tag;
            }
        }
        calls = 0;
        last_tag = 0;
        walk(nodes);
        assert(calls == expected_calls && last_tag == expected_tag);
        nodes[0].state = 99;
        walk(nodes);
        walk(NULL);
        assert(calls == expected_calls && last_tag == expected_tag);
    }
    puts("loop register preservation: OK");
}
