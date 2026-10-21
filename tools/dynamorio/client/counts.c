/* SPDX-License-Identifier: BSD-3-Clause
 * Copyright (c) 2026 function_bench and llparse contributors.
 * Basic-block execution counts with inline conditional-branch counters.
 */
#include "dr_api.h"
#include "drmgr.h"
#include "drreg.h"
#include "drx.h"
#include <linux/sched.h>
#include <string.h>
#include <sys/syscall.h>

typedef struct block {
    uint64 count;
    int64 taken;
    struct block *next;
    size_t size;
    uint n;
    int branch;
    bool main_image;
    ptr_uint_t offsets[];
} block_t;

static app_pc image_start, image_end;
static block_t *blocks;
static void *table_lock;
static const char *output_prefix = "counts";
static bool single_thread, clean_branches, branches = true;
static int threads;
static uint serial;
static char image_path[MAXIMUM_PATH];
static void dump_segment(const char *reason);

static const char *syscall_name(int number)
{
    switch (number) {
    case SYS_vfork: return "vfork";
    case SYS_clone: return "clone";
    case SYS_clone3: return "clone3";
    case SYS_execve: return "execve";
    case SYS_execveat: return "execveat";
    default: return "none";
    }
}

static void reject(const char *reason, int number, uint64 flags)
{
    char message[MAXIMUM_PATH + 512], filename[MAXIMUM_PATH];
    dr_snprintf(message, sizeof(message),
                "instruction_counts: %s; pid=%d tid=%d image=%s "
                "syscall=%s(%d) flags=0x%llx\n",
                reason, dr_get_process_id(), dr_get_thread_id(dr_get_current_drcontext()),
                image_path, syscall_name(number), number, flags);
    /* Application stderr may have been closed or redirected (e.g. smail).
     * Keep failures alongside the segments, including failures in a child
     * whose exit status the parent ignores. Close before aborting: no exit
     * callback or completed profile is needed to deliver this diagnostic.
     * DR protects client-opened descriptors from application close calls. */
    dr_snprintf(filename, sizeof(filename), "%s.%d.%d.error", output_prefix,
                dr_get_process_id(), dr_get_thread_id(dr_get_current_drcontext()));
    file_t output = dr_open_file(filename, DR_FILE_WRITE_APPEND);
    if (output != INVALID_FILE) {
        dr_fprintf(output, "%s", message);
        dr_close_file(output);
    }
    dr_fprintf(STDERR, "%s", message);
    dr_abort();
}

static void require(bool ok)
{
    if (!ok)
        reject("unsupported instrumentation", -1, 0);
}

static void thread_init(void *ctx)
{
    (void)ctx;
    if (dr_atomic_add32_return_sum(&threads, 1) > 1 && single_thread) {
        reject("--single-thread saw a second thread", -1, 0);
    }
}

static void thread_exit(void *ctx)
{
    (void)ctx;
    dr_atomic_add32_return_sum(&threads, -1);
}

static void fork_init(void *ctx)
{
    (void)ctx;
    /* The child owns a private copy. Never inherit the parent's prefix. */
    threads = 1;
    /* A vanished sibling may have owned the inherited client lock. */
    table_lock = dr_mutex_create();
    for (block_t *b = blocks; b; b = b->next) {
        b->count = 0;
        b->taken = 0;
    }
}

static bool syscall_filter(void *ctx, int number)
{
    (void)ctx;
    return number == SYS_execve || number == SYS_execveat ||
           number == SYS_vfork || number == SYS_clone || number == SYS_clone3;
}

static bool pre_syscall(void *ctx, int number)
{
    /* vfork shares the parent's memory until exec, so resetting inherited
     * counters is not the fork protocol. posix_spawn uses CLONE_VFORK too,
     * through clone or clone3 depending on libc/kernel support. */
    uint64 flags = 0;
    if (number == SYS_clone)
        flags = (uint64)dr_syscall_get_param(ctx, 0);
    if (number == SYS_clone3 &&
        !dr_safe_read((void *)dr_syscall_get_param(ctx, 0), sizeof(flags),
                      &flags, NULL)) {
        reject("unreadable clone3 flags", number, 0);
    }
    if (number == SYS_vfork || (flags & CLONE_VFORK)) {
        reject("vfork/posix_spawn is unvalidated (shared-memory child)", number, flags);
    }
    if (number != SYS_execve && number != SYS_execveat)
        return true;
    /* Snapshot before the syscall, including failed exec attempts. Keeping
     * other threads stopped across exec is unsupported by DR, so reject this
     * case rather than silently losing the concurrently executing suffix. */
    if (threads != 1) {
        reject("exec with live sibling threads is unsupported", number, 0);
    }
    dump_segment("pre-exec");
    return true;
}

static void branch_count(app_pc pc, app_pc target, app_pc fallthrough,
                         int taken, block_t *block)
{
    (void)pc; (void)target; (void)fallthrough;
    if (taken) {
        if (single_thread)
            block->taken++;
        else
            dr_atomic_add64_return_sum(&block->taken, 1);
    }
}

/* Materialize the original branch condition before touching flags. Unlike
 * clean calls this keeps instrumentation in the generated basic block. */
static bool inline_branch(void *ctx, instrlist_t *bb, instr_t *inst, block_t *block)
{
    int opcode = instr_get_opcode(inst);
    int condition;
    if (opcode >= OP_jo && opcode <= OP_jnle)
        condition = opcode - OP_jo;
    else if (opcode >= OP_jo_short && opcode <= OP_jnle_short)
        condition = opcode - OP_jo_short;
    else
        return false; /* jrcxz/loop need their register-dependent semantics. */
    reg_id_t value, address;
    require(drreg_reserve_register(ctx, bb, inst, NULL, &value) == DRREG_SUCCESS);
    require(drreg_reserve_register(ctx, bb, inst, NULL, &address) == DRREG_SUCCESS);
    require(drreg_reserve_aflags(ctx, bb, inst) == DRREG_SUCCESS);
    require(drreg_restore_app_aflags(ctx, bb, inst) == DRREG_SUCCESS);
    opnd_t low = opnd_create_reg(reg_resize_to_opsz(value, OPSZ_1));
    instrlist_meta_preinsert(bb, inst, INSTR_CREATE_setcc(ctx, OP_seto + condition, low));
    instrlist_meta_preinsert(bb, inst, INSTR_CREATE_movzx(ctx,
        opnd_create_reg(reg_resize_to_opsz(value, OPSZ_4)), low));
    instrlist_meta_preinsert(bb, inst, INSTR_CREATE_mov_imm(ctx,
        opnd_create_reg(address), OPND_CREATE_INTPTR(&block->taken)));
    instr_t *add = INSTR_CREATE_add(ctx,
        OPND_CREATE_MEM64(address, 0), opnd_create_reg(value));
    if (!single_thread)
        instr_set_prefix_flag(add, PREFIX_LOCK);
    instrlist_meta_preinsert(bb, inst, add);
    require(drreg_unreserve_aflags(ctx, bb, inst) == DRREG_SUCCESS);
    require(drreg_unreserve_register(ctx, bb, inst, address) == DRREG_SUCCESS);
    require(drreg_unreserve_register(ctx, bb, inst, value) == DRREG_SUCCESS);
    return true;
}

static dr_emit_flags_t analyze(void *ctx, void *tag, instrlist_t *bb,
                              bool trace, bool translating, void **data)
{
    (void)ctx; (void)tag; (void)trace; (void)translating;
    *data = NULL;
    instr_t *first = instrlist_first_app(bb);
    if (!first)
        return DR_EMIT_DEFAULT;
    app_pc pc = instr_get_app_pc(first);
    bool main_image = pc >= image_start && pc < image_end;
    uint n = 0;
    for (instr_t *i = first; i; i = instr_get_next_app(i))
        n++;
    size_t size = sizeof(block_t) + n * sizeof(ptr_uint_t);
    block_t *block = dr_global_alloc(size);
    memset(block, 0, size);
    block->size = size;
    block->n = n;
    block->main_image = main_image;
    block->branch = -1;
    n = 0;
    for (instr_t *i = first; i; i = instr_get_next_app(i), n++) {
        block->offsets[n] = main_image ? instr_get_app_pc(i) - image_start : 0;
        if (instr_is_cbr(i)) {
            require(block->branch == -1);
            block->branch = n;
        }
    }
    dr_mutex_lock(table_lock);
    block->next = blocks;
    blocks = block;
    dr_mutex_unlock(table_lock);
    *data = block;
    return DR_EMIT_DEFAULT;
}

static dr_emit_flags_t insert(void *ctx, void *tag, instrlist_t *bb,
                             instr_t *inst, bool trace, bool translating, void *data)
{
    (void)tag; (void)trace; (void)translating;
    block_t *block = data;
    if (!block)
        return DR_EMIT_DEFAULT;
    if (drmgr_is_first_instr(ctx, inst))
        require(drx_insert_counter_update(ctx, bb, inst, SPILL_SLOT_MAX + 1,
                    &block->count, 1, DRX_COUNTER_64BIT |
                    (single_thread ? 0 : DRX_COUNTER_LOCK)));
    if (block->main_image && branches && instr_is_cbr(inst) &&
        (clean_branches || !inline_branch(ctx, bb, inst, block)))
        dr_insert_cbr_instrumentation_ex(ctx, bb, inst, (void *)branch_count,
                                        OPND_CREATE_INTPTR(block));
    return DR_EMIT_DEFAULT;
}

static void dump_segment(const char *reason)
{
    char filename[MAXIMUM_PATH];
    file_t output = INVALID_FILE;
    /* O_EXCL makes filenames unique across exec, which reloads this client
     * with zeroed globals but retains the process ID and output directory. */
    while (output == INVALID_FILE && serial < 1000000) {
        dr_snprintf(filename, sizeof(filename), "%s.%d.%u.csv", output_prefix,
                    dr_get_process_id(), serial++);
        output = dr_open_file(filename, DR_FILE_WRITE_REQUIRE_NEW);
        if (output == INVALID_FILE && !dr_file_exists(filename))
            require(false);
    }
    require(output != INVALID_FILE);
    uint64 total = 0, main_total = 0;
    for (block_t *b = blocks; b; b = b->next) {
        total += b->count * b->n;
        if (b->main_image)
            main_total += b->count * b->n;
    }
    dr_fprintf(output, "# image=%s\n# pid=%d\n# reason=%s\n"
               "# total=%llu\n# main=%llu\noffset,count,taken,fallthrough\n",
               image_path, dr_get_process_id(), reason, total, main_total);
    for (block_t *block = blocks; block; block = block->next) {
        if (block->main_image && block->count) {
            for (uint i = 0; i < block->n; i++) {
                if (branches && (int)i == block->branch)
                    dr_fprintf(output, "0x%llx,%llu,%llu,%llu\n",
                        (uint64)block->offsets[i], block->count,
                        (uint64)block->taken, block->count - block->taken);
                else
                    dr_fprintf(output, "0x%llx,%llu,,\n",
                        (uint64)block->offsets[i], block->count);
            }
        }
        block->count = 0;
        block->taken = 0;
    }
    dr_close_file(output);
}

static void finish(void)
{
    dump_segment("exit");
    for (block_t *block = blocks; block;) {
        block_t *next = block->next;
        dr_global_free(block, block->size);
        block = next;
    }
    dr_mutex_destroy(table_lock);
    drx_exit();
    drreg_exit();
    drmgr_exit();
}

DR_EXPORT void dr_client_main(client_id_t id, int argc, const char *argv[])
{
    (void)id;
    dr_set_client_name("llparse instruction counts", "https://dynamorio.org/");
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--output") && i + 1 < argc)
            output_prefix = argv[++i];
        else if (!strcmp(argv[i], "--single-thread"))
            single_thread = true;
        else if (!strcmp(argv[i], "--clean-branches"))
            clean_branches = true;
        else if (!strcmp(argv[i], "--no-branches"))
            branches = false;
        else
            require(false);
    }
    drreg_options_t opts = { sizeof(opts), 3, false };
    require(drmgr_init());
    require(drreg_init(&opts) == DRREG_SUCCESS);
    require(drx_init());
    module_data_t *image = dr_get_main_module();
    require(image != NULL);
    image_start = image->start;
    image_end = image->end;
    require(strlen(image->full_path) < sizeof(image_path));
    require(strchr(image->full_path, '\n') == NULL);
    dr_snprintf(image_path, sizeof(image_path), "%s", image->full_path);
    dr_free_module_data(image);
    table_lock = dr_mutex_create();
    require(drmgr_register_thread_init_event(thread_init));
    require(drmgr_register_thread_exit_event(thread_exit));
    dr_register_fork_init_event(fork_init);
    dr_register_filter_syscall_event(syscall_filter);
    require(drmgr_register_pre_syscall_event(pre_syscall));
    require(drmgr_register_bb_instrumentation_event(analyze, insert, NULL));
    dr_register_exit_event(finish);
}
