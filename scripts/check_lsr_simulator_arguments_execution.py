#!/usr/bin/env python3
"""Execute simulator main with argument, IO-order and controlled-backend oracles."""
import argparse
import hashlib
import json
import re
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global  # noqa: E402
from check_lsr_pointer_phase_execution import replace_function, verify_run  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from lsr_execution_review import arguments, reviewed_functions  # noqa: E402

STUBS = '''@SYM_TAB = global ptr null
@MEMORY = global ptr null
@symbols = global i8 0
@memory = global i8 0
@loaded = global ptr null
@open_success = global i1 false
@load_status = global i32 0
@expected_name = global ptr null
@event_count = global i64 0
@events = global [128 x i64] zeroinitializer
@bad = global i1 false
@r_mode = private constant [2 x i8] c"r\\00"
declare ptr @malloc(i64)
declare void @free(ptr)
declare i32 @strcmp(ptr, ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)
declare i32 @printf(ptr, ...)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.lifetime.start.p0(i64 immarg, ptr)
declare void @llvm.lifetime.end.p0(i64 immarg, ptr)
define void @event(i64 %kind) {
 %n = load i64, ptr @event_count
 %fits = icmp ult i64 %n, 128
 br i1 %fits, label %store, label %fail
store:
 %p = getelementptr i64, ptr @events, i64 %n
 store i64 %kind, ptr %p
 %next = add i64 %n, 1
 store i64 %next, ptr @event_count
 ret void
fail:
 store i1 true, ptr @bad
 ret void
}
define void @check(i1 %ok) {
 %failed = xor i1 %ok, true
 %old = load i1, ptr @bad
 %now = or i1 %old, %failed
 store i1 %now, ptr @bad
 ret void
}
define void @INIT_SYM_TAB(ptr %p, ...) {
 %same = icmp eq ptr %p, @SYM_TAB
 call void @check(i1 %same)
 call void @event(i64 1)
 store ptr @symbols, ptr %p
 ret void
}
define void @CREATE_MEMORY(ptr %p, ...) {
 %same = icmp eq ptr %p, @MEMORY
 call void @check(i1 %same)
 call void @event(i64 2)
 store ptr @memory, ptr %p
 ret void
}
define noalias ptr @fopen(ptr %name, ptr %mode) {
 call void @event(i64 3)
 %expected = load ptr, ptr @expected_name
 %a = call i32 @strcmp(ptr %name, ptr %expected)
 %b = call i32 @strcmp(ptr %mode, ptr @r_mode)
 %a_ok = icmp eq i32 %a, 0
 %b_ok = icmp eq i32 %b, 0
 %ok = and i1 %a_ok, %b_ok
 call void @check(i1 %ok)
 %success = load i1, ptr @open_success
 br i1 %success, label %allocate, label %fail
allocate:
 %handle = call noalias ptr @malloc(i64 1)
 ret ptr %handle
fail: ret ptr null
}
define void @LOAD(i32 %mode, ptr %status, ptr %file, ...) {
 %wide = zext i32 %mode to i64
 %code = add i64 %wide, 4
 call void @event(i64 %code)
 %s = load ptr, ptr @SYM_TAB
 %m = load ptr, ptr @MEMORY
 %s_ok = icmp eq ptr %s, @symbols
 %m_ok = icmp eq ptr %m, @memory
 %file_ok = icmp ne ptr %file, null
 %globals_ok = and i1 %s_ok, %m_ok
 %ok = and i1 %globals_ok, %file_ok
 call void @check(i1 %ok)
 store ptr %file, ptr @loaded
 %error = load i32, ptr @load_status
 store i32 %error, ptr %status
 %small = trunc i32 %mode to i8
 %byte = add i8 %small, 64
 store i8 %byte, ptr @TYPE_OUT_MODE
 ret void
}
define void @DEBUGGER(i32 %mode, ...) {
 %wide = zext i32 %mode to i64
 %code = add i64 %wide, 6
 call void @event(i64 %code)
 %handle = load ptr, ptr @loaded
 %live = icmp ne ptr %handle, null
 call void @check(i1 %live)
 %small = trunc i32 %mode to i8
 %byte = add i8 %small, 96
 store i8 %byte, ptr @MAIN_ROUTINE
 ret void
}
define i32 @fclose(ptr %file) {
 call void @event(i64 8)
 %handle = load ptr, ptr @loaded
 %same = icmp eq ptr %file, %handle
 call void @check(i1 %same)
 br i1 %same, label %release, label %fail
release:
 call void @free(ptr %file)
 store ptr null, ptr @loaded
 ret i32 0
fail: ret i32 1
}
'''


def scenarios():
    patterns = [[], [b'file.sim'], [b'-n', b'file.sim'], [b'-x', b'file.sim'],
                [b'--', b'file.sim'], [b'-', b'file.sim'], [b'-nX', b'file.sim'],
                [b'-n', b'-x', b'--', b'file.sim'], [b'-n', b'-n', b'file.sim'],
                [b'file.sim', b'-n', b'ignored'], [b'-n'], [b'-x'], [b'-n', b'-x']]
    for count in (2, 3, 7, 8, 15, 16, 31):
        flags = [b'-n' if i % 3 == 0 else b'-bad' + str(i).encode() for i in range(count)]
        patterns += [flags + [b'file.sim'], flags]
    for argv in patterns:
        for success in (False, True):
            for error in (0, 1, -7):
                yield [b'sim', *argv], len(argv) + 1, success, error
    # LLVM-defined padded argument tables also exercise nonpositive argc. A
    # readable filename slot avoids the source's libc fopen(NULL) failure path.
    for argc in (0, -1, -(1 << 31)):
        for success in (False, True):
            yield [b'sim'], argc, success, 0


def reference(argv, argc, success, error):
    trace, output, mode, index = [], b'', 1, 1
    type_out, routine = bytearray(b'ABCDEF'), bytearray(b'abcdefghi')
    if argc == 1:
        return [10], b'usage:  run [-n] file\n', 1, False, bytes(type_out), bytes(routine)
    if argc > 1:
        while argv[index].startswith(b'-'):
            if argv[index] == b'-n':
                mode = 0
            else:
                trace.append(11)
                output += b"Illegal command directive, '" + argv[index] + b"'. Ignoring.\n"
            index += 1
            if index >= argc:
                break
    if index >= argc:
        trace.append(10)
        output += b'run: requires a file name.\n'
    trace += [1, 2, 3]
    if not success:
        trace.append(11)
        output += argv[index] + b': No such file or directory\n'
    else:
        trace.append(4 + mode)
        type_out[0] = 64 + mode
        if error == 0:
            trace.append(6 + mode)
            routine[0] = 96 + mode
        trace.append(8)
    return trace, output, index, True, bytes(type_out), bytes(routine)


def observe_io(body):
    # Observe ordering immediately before the original IO calls. Keep their
    # original operands, contracts and variadic ABI; only a void observer is added.
    return re.sub(r'(?m)^([ \t]*)(%[\w.]+ = (?:tail )?call i32[^\n]*@(puts|printf)\([^\n]*)$',
                  lambda m: f'{m[1]}call void @event(i64 {10 if m[3] == "puts" else 11})\n{m[1]}{m[2]}', body)


def program(args, proof):
    dependencies = {'llvm.lifetime.start.p0', 'llvm.lifetime.end.p0', 'puts', 'printf',
                    'INIT_SYM_TAB', 'CREATE_MEMORY', 'SYM_TAB', 'MEMORY', 'fopen', 'LOAD', 'DEBUGGER', 'fclose',
                    '.str.2', '.str.4', '.str.5', 'str', 'str.6'}
    bodies, attrs, hashes, original = reviewed_functions(args, proof, 'case-00316', 'main', dependencies)
    bodies = {label: observe_io(body) for label, body in bodies.items()}
    prefix = '\n'.join(line for line in original.splitlines() if line.startswith('@') and 'external' not in line) + '\n'
    prefix += STUBS
    prefix += '%case = type {i32, ptr, ptr, i64, ptr, ptr, i1, i32, i64, ptr, i1, ptr, ptr, ptr}\n'
    rows, stdout = [], b''
    for index, (arguments_list, argc, success, error) in enumerate(scenarios()):
        argv = [*arguments_list, b'padded.sim', b'padded.sim', b'padded.sim']
        events, text, name_index, initialized, type_out, routine = reference(argv, argc, success, error)
        assert all(len(arg) < 64 and b'\0' not in arg for arg in argv)
        data = b''.join(arg + bytes(64 - len(arg)) for arg in argv)
        prefix += byte_global(f'argv_data{index}', data).replace('private constant', 'global')
        prefix += byte_global(f'argv_expected{index}', data)
        pointers = [f'ptr getelementptr (i8, ptr @argv_data{index}, i64 {i * 64})' for i in range(len(argv))]
        prefix += f'@argv{index} = global [{len(argv)} x ptr] [' + ','.join(pointers) + ']\n'
        prefix += f'@argv_table_expected{index} = private constant [{len(argv)} x ptr] [' + ','.join(pointers) + ']\n'
        prefix += f'@events{index} = private constant [{len(events)} x i64] [' + ','.join(f'i64 {n}' for n in events) + ']\n'
        prefix += byte_global(f'name{index}', argv[name_index] + b'\0')
        prefix += byte_global(f'type{index}', type_out) + byte_global(f'routine{index}', routine)
        rows.append(f'%case {{i32 {argc}, ptr @argv{index}, ptr @argv_table_expected{index}, i64 {len(argv)}, '
                    f'ptr @argv_data{index}, ptr @argv_expected{index}, i1 {str(success).lower()}, i32 {error}, '
                    f'i64 {len(events)}, ptr @events{index}, i1 {str(initialized).lower()}, '
                    f'ptr @type{index}, ptr @routine{index}, ptr @name{index}}}')
        stdout += text
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ',\n'.join(rows) + ']\n'
    prefix += byte_global('type_initial', b'ABCDEF') + byte_global('routine_initial', b'abcdefghi')
    before = ''.join(field(i, kind, name) for i, (kind, name) in enumerate([
        ('i32', 'argc'), ('ptr', 'argv'), ('ptr', 'table_expected'), ('i64', 'slots'),
        ('ptr', 'data'), ('ptr', 'snapshot'), ('i1', 'success'), ('i32', 'error'),
        ('i64', 'events'), ('ptr', 'trace'), ('i1', 'initialized'), ('ptr', 'type_expected'),
        ('ptr', 'routine_expected'), ('ptr', 'name')]))
    before += ''' %table_size = mul i64 %slots, 8
 %data_size = mul i64 %slots, 64
 call void @llvm.memcpy.p0.p0.i64(ptr %argv, ptr %table_expected, i64 %table_size, i1 false)
 call void @llvm.memcpy.p0.p0.i64(ptr %data, ptr %snapshot, i64 %data_size, i1 false)
 call void @llvm.memcpy.p0.p0.i64(ptr @TYPE_OUT_MODE, ptr @type_initial, i64 6, i1 false)
 call void @llvm.memcpy.p0.p0.i64(ptr @MAIN_ROUTINE, ptr @routine_initial, i64 9, i1 false)
 store ptr null, ptr @SYM_TAB
 store ptr null, ptr @MEMORY
 store ptr null, ptr @loaded
 store i64 0, ptr @event_count
 store i1 false, ptr @bad
 store i1 %success, ptr @open_success
 store i32 %error, ptr @load_status
 store ptr %name, ptr @expected_name
'''
    after = ''' %return_ok = icmp eq i32 %actual, 0
 %count = load i64, ptr @event_count
 %count_ok = icmp eq i64 %count, %events
 %trace_size = mul i64 %events, 8
 %trace_diff = call i32 @memcmp(ptr @events, ptr %trace, i64 %trace_size)
 %trace_ok = icmp eq i32 %trace_diff, 0
 %table_diff = call i32 @memcmp(ptr %argv, ptr %table_expected, i64 %table_size)
 %table_ok = icmp eq i32 %table_diff, 0
 %data_diff = call i32 @memcmp(ptr %data, ptr %snapshot, i64 %data_size)
 %data_ok = icmp eq i32 %data_diff, 0
 %type_diff = call i32 @memcmp(ptr @TYPE_OUT_MODE, ptr %type_expected, i64 6)
 %type_ok = icmp eq i32 %type_diff, 0
 %routine_diff = call i32 @memcmp(ptr @MAIN_ROUTINE, ptr %routine_expected, i64 9)
 %routine_ok = icmp eq i32 %routine_diff, 0
 %sym_expected = select i1 %initialized, ptr @symbols, ptr null
 %mem_expected = select i1 %initialized, ptr @memory, ptr null
 %sym = load ptr, ptr @SYM_TAB
 %mem = load ptr, ptr @MEMORY
 %sym_ok = icmp eq ptr %sym, %sym_expected
 %mem_ok = icmp eq ptr %mem, %mem_expected
 %handle = load ptr, ptr @loaded
 %released = icmp eq ptr %handle, null
 %bad = load i1, ptr @bad
 %interface_ok = xor i1 %bad, true
 %c0 = and i1 %return_ok, %count_ok
 %c1 = and i1 %c0, %trace_ok
 %c2 = and i1 %c1, %table_ok
 %c3 = and i1 %c2, %data_ok
 %c4 = and i1 %c3, %type_ok
 %c5 = and i1 %c4, %routine_ok
 %c6 = and i1 %c5, %sym_ok
 %c7 = and i1 %c6, %mem_ok
 %c8 = and i1 %c7, %released
 %ok = and i1 %c8, %interface_ok'''
    main = main_loop(len(rows), bodies, before, ' %actual = call i32 @$label(i32 %argc, ptr %argv)', after)
    return prefix + ''.join(bodies.values()) + main + attrs, len(rows), hashes, stdout * len(bodies)


def wrong_mode(body):
    return re.sub(r'(icmp eq i8 %[\w.]+, )110\b', r'\g<1>120', body, count=1)


def omit_debugger(body):
    return re.sub(r'(?m)^[ \t]*(?:tail )?call void \(i32, \.\.\.\) @DEBUGGER\([^\n]*\n', '', body, count=1)


def main():
    args, proof = arguments(argparse.ArgumentParser(description=__doc__))
    source, count, hashes, expected = program(args, proof)
    path = args.output_dir / 'simulator_main.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode or result.stdout != expected:
        raise ValueError(f'simulator call/IO/state oracle failed: {result.returncode}; '
                         f'stdout {len(result.stdout)}/{len(expected)} bytes; {result.stderr[:400]}')
    for label in ('rust', 'python_projected'):
        for control, mutate in [('mode', wrong_mode), ('debugger', omit_debugger)]:
            path = args.output_dir / f'{label}-wrong-{control}.ll'
            path.write_text(replace_function(source, label, mutate))
            result = verify_run(args.llvm_opt, path)
            if result.returncode != 1:
                raise ValueError('defined simulator control did not fail its state oracle')
    report = {'python_revision': proof['python_revision'], 'directory': 'case-00316', 'function': 'main',
              'scenarios': count, 'calls': count * 5, 'negative_controls': 4, 'source_sha256': hashes,
              'stdout_sha256': hashlib.sha256(expected).hexdigest(),
              'scope': 'All five actual/source/projected argument parsers with real host puts/printf and controlled INIT/CREATE/fopen/LOAD/DEBUGGER/fclose interfaces. Fresh malloc handles satisfy fopen noalias; every successful positive handle is released. Observe IO immediately before original calls without changing their operands/contracts/variadic ABI. Check complete ordered traces, filename/mode arguments, source globals, mutable argv table/string footprints, error-controlled debugger entry, stdout and return 0. Padded nonnull filename slots make exhausted/nonpositive argc paths LLVM-defined; ordinary C argv[argc]=NULL/fopen(NULL), full simulator backends, actual file loading, errno and unreturned stack bytes are outside this execution scope.',
              'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('simulator main:', count * 5, 'actual/source/projected calls; four defined controls pass')


if __name__ == '__main__':
    main()
