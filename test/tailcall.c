#include <assert.h>
#include <stdint.h>
#include <stdio.h>

void tail_void(uint64_t);
uint64_t tail_integer(uint64_t);
uint8_t tail_byte(uint8_t);
void *tail_pointer(void *);
void tail_swap(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t);
uint64_t tail_variadic(uint64_t, uint64_t);
uint64_t tail_after_call(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t);
uint64_t ordinary_modified(uint64_t);
uint64_t ordinary_different(uint64_t);
uint64_t ordinary_store(uint64_t, uint64_t *);
uint64_t ordinary_load(uint64_t, uint64_t *);
void ordinary_alloca(void);
uint64_t tail_count(uint64_t, uint64_t);

static uint64_t recorded[6];
void record(uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e, uint64_t f) {
    recorded[0] = a; recorded[1] = b; recorded[2] = c;
    recorded[3] = d; recorded[4] = e; recorded[5] = f;
}
uint64_t integer_sink(uint64_t a) { return a ^ UINT64_C(0xfedcba9876543210); }
uint8_t byte_sink(uint8_t a) { return a ^ 0xa5; }
void *pointer_sink(void *p) { return p; }
void byval_sink(void *p) { (void)p; }

/* Reject a corrupt SysV vector count or stack alignment at the actual jump
   target, then return a value in RAX (which aliases the AL input). */
__asm__(
    ".text\n"
    ".globl variadic_sink\n"
    "variadic_sink:\n"
    "testb %al, %al\n"
    "jne 1f\n"
    "leaq 8(%rsp), %rax\n"
    "testb $15, %al\n"
    "jne 1f\n"
    "leaq (%rdi,%rsi,4), %rax\n"
    "ret\n"
    "1: ud2\n"
    ".globl touch\n"
    "touch:\n"
    "xorq %rax, %rax\n"
    "xorq %rcx, %rcx\n"
    "xorq %rdx, %rdx\n"
    "xorq %rsi, %rsi\n"
    "xorq %rdi, %rdi\n"
    "xorq %r8, %r8\n"
    "xorq %r9, %r9\n"
    "xorq %r10, %r10\n"
    "xorq %r11, %r11\n"
    "ret\n"
);

int main(void) {
    tail_void(37);
    for (int i = 0; i < 6; ++i) assert(recorded[i] == 37);
    tail_swap(11, 22, 33, 44, 55, 66);
    for (int i = 0; i < 6; ++i) assert(recorded[i] == (uint64_t)(6 - i) * 11);
    assert(tail_integer(UINT64_C(0x8123456789abcdef)) == integer_sink(UINT64_C(0x8123456789abcdef)));
    assert(tail_byte(0xe7) == byte_sink(0xe7));
    assert(tail_pointer(recorded) == recorded);
    assert(tail_variadic(7, 19) == 19 + 4 * 7);

    /* Keep real values in every preserved GPR while the tail caller spills
       arguments across touch(), restores its frame, and jumps onwards. */
    register uint64_t b __asm__("rbx") = 101;
    register uint64_t p __asm__("rbp") = 102;
    register uint64_t r12 __asm__("r12") = 103;
    register uint64_t r13 __asm__("r13") = 104;
    register uint64_t r14 __asm__("r14") = 105;
    register uint64_t r15 __asm__("r15") = 106;
    __asm__ volatile("" : "+r"(b), "+r"(p), "+r"(r12), "+r"(r13), "+r"(r14), "+r"(r15));
    assert(tail_after_call(11, 22, 33, 44, 55, 66) == 231 + 44);
    __asm__ volatile("" : "+r"(b), "+r"(p), "+r"(r12), "+r"(r13), "+r"(r14), "+r"(r15));
    assert(b == 101 && p == 102 && r12 == 103 && r13 == 104 && r14 == 105 && r15 == 106);

    uint64_t stored = 0;
    assert(ordinary_modified(37) == integer_sink(37) + 1);
    assert(ordinary_different(37) == 42);
    assert(ordinary_store(37, &stored) == integer_sink(37));
    assert(stored == integer_sink(37));
    assert(ordinary_load(37, &stored) == integer_sink(37));
    ordinary_alloca();
    assert(tail_count(1000000, 17) == UINT64_C(500000500017));
    puts("tail calls: OK");
}
