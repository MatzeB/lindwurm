#!/usr/bin/env python3
"""Execute PSEUDO_BYTE with actual helpers, byte output and full state oracles."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global  # noqa: E402
from check_lsr_pointer_phase_execution import replace_function, verify_run  # noqa: E402
from check_lsr_stable_base_execution import field  # noqa: E402
from lsr_execution_review import additional_function, arguments, reviewed_functions  # noqa: E402

ERRORS = {
    18: b'eERROR[18]: Null hexidecimal/character constant.\n',
    20: b'eERROR[20]: Illegal hexidecimal.\n',
    21: b'eERROR[21]: Illegal hexidecimal/character constant. Missing close quote.\n',
    22: b'eERROR[22]: Hexidecimal number is not divisible into whole bytes.\n',
    19: b'eERROR[19]: Expected hexidecimal or character constant.\n',
    12: b'eERROR[12]: Location exceeds the memory size (1048576)\n',
}


def reference(data, location, flag):
    result, output = bytearray(data), b''
    first = result[8]
    if first not in (ord('X'), ord('C')):
        return bytes(result), location, flag, ERRORS[19]
    result[9] = 39
    if result[10] == 39:
        return bytes(result), location, flag, ERRORS[18]
    at, count, invalid = 10, 0, False
    while result[at] not in (0, 39):
        if first == ord('C'):
            count += 1
        elif not invalid:
            if result[at] in b'0123456789ABCDEF':
                count += 1
            else:
                invalid = True
        at += 1
    if invalid:
        output += ERRORS[20]
    closed = result[at] == 39
    if not closed:
        output += ERRORS[21]
    if first == ord('X') and count % 2:
        output += ERRORS[22]
    elif closed and not invalid:
        increment = count // 2 if first == ord('X') else count
        old = location
        if not flag:
            if old == 1048576 or old + increment > 1048576:
                flag, location = 1, 1048575
                output += ERRORS[12]
            else:
                location += increment
        text = bytes(result[10:at])
        payload = text if first == ord('X') else ''.join(f'{b:02X}' for b in text).encode()
        output += f't{old}B'.encode() + payload + b'\n'
    after = result[at + int(closed)]
    if after not in (0, 9, 32):
        output += b'eERROR[13]: Expected a <space> after the operand, found ' + bytes([after]) + b'.\n'
    return bytes(result), location, flag, output


def scenarios():
    for byte in range(256):
        for kind in (b'X', b'C'):
            yield kind + b"'" + bytes([byte]) + b"'", (0, 1048575, 1048576)[byte % 3], byte % 2
        yield bytes([byte]) + b"'AB' ", byte - 128, 0
    for length in (0, 1, 2, 3, 7, 8, 15, 16, 31, 32, 63):
        for kind in (b'X', b'C'):
            payload = (b'0123456789ABCDEF' * 4)[:length] if kind == b'X' else bytes((i * 37 % 255) + 1 for i in range(length)).replace(b"'", b'?')
            for suffix in (b"'", b"'\t", b"'!", b"'\x80", b''):
                yield kind + b'?' + payload + suffix, 1048575, 0
    for data in (b'', b'C', b'X', b"X'ABCg77'!", b"X'ABG12' ", b"C'ab\nc'\n", b"X'00FF'", b"C'xyz'"):
        for location in (-10, 0, 1048574, 1048575, 1048576):
            for flag in (0, 1):
                yield data, location, flag


def helpers(root):
    paths = {name: root / name for name in ('3_convert.ll', '5_pass1.ll', '9_scan_line.ll')}
    sources = {name: path.read_text() for name, path in paths.items()}
    group, bodies, attrs = 1000, '', ''
    for file, name, renamed, deps in [
        ('3_convert.ll', 'CHAR_TO_DIGIT', 'char_to_digit_impl', set()),
        ('3_convert.ll', 'PRT_NUM', 'PRT_NUM', {'pow', 'fputc', 'puts', 'str.17'}),
        ('5_pass1.ll', 'CHANGE_LOCATION', 'CHANGE_LOCATION', {'LOCATION_EXCEEDS_MEM_SIZE', '.str', 'fprintf'}),
        ('9_scan_line.ll', 'eoln', 'eoln', set()),
        ('9_scan_line.ll', 'IS_BLANK_OR_TAB', 'IS_BLANK_OR_TAB', set()),
    ]:
        body, attributes, group = additional_function(sources[file], name, renamed, deps, group)
        if name == 'CHANGE_LOCATION':
            body = body.replace('@.str', '@location_error')
        bodies += body
        attrs += attributes
    globals_ir = next(line for line in sources['3_convert.ll'].splitlines() if line.startswith('@str.17 =')) + '\n'
    globals_ir += next(line for line in sources['5_pass1.ll'].splitlines() if line.startswith('@.str =')).replace('@.str =', '@location_error =') + '\n'
    # The old-style caller passes a sign-extended byte as i32. Bridge to the
    # real helper's i8 signext definition explicitly, preserving that ABI value.
    bodies += '''define i32 @CHAR_TO_DIGIT(i32 %byte, i32 %base, ...) {
 %small = trunc i32 %byte to i8
 %result = call i32 @char_to_digit_impl(i8 signext %small, i32 %base)
 ret i32 %result
}
'''
    return globals_ir + bodies, attrs, {str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in paths.values()}


def program(args, proof):
    dependencies = {'.str', '.str.1', '.str.2', '.str.3', '.str.4', '.str.5', '.str.7', '.str.8',
                    'eoln', 'CHAR_TO_DIGIT', 'CHANGE_LOCATION', 'PRT_NUM', 'IS_BLANK_OR_TAB', 'fwrite', 'fprintf', 'fputc'}
    bodies, attrs, hashes, original = reviewed_functions(args, proof, 'case-00265', 'PSEUDO_BYTE', dependencies)
    prefix = '\n'.join(line for line in original.splitlines() if line.startswith('@') and line.split(' =')[0][1:] in dependencies) + '\n'
    helper_ir, helper_attrs, helper_hashes = helpers(args.helper_root)
    prefix += helper_ir + '''@LOCATION_EXCEEDS_MEM_SIZE = global i32 0
@location = global [3 x i32] zeroinitializer
@operand = global [256 x i8] zeroinitializer
@output = global [2048 x i8] zeroinitializer
declare ptr @tmpfile()
declare i64 @ftell(ptr)
declare void @rewind(ptr)
declare i64 @fread(ptr, i64, i64, ptr)
declare i64 @fwrite(ptr, i64, i64, ptr)
declare i32 @fprintf(ptr, ptr, ...)
declare i32 @fputc(i32, ptr)
declare i32 @fclose(ptr)
declare i32 @puts(ptr)
declare double @pow(double, double)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
%case = type {ptr, ptr, i32, i32, i32, i32, ptr, i64}
'''
    rows = []
    for index, (content, location, flag) in enumerate(scenarios()):
        assert len(content) < 100
        data = bytes([165] * 8) + content + bytes(248 - len(content))
        memory, new_location, new_flag, output = reference(data, location, flag)
        prefix += byte_global(f'input{index}', data) + byte_global(f'expected{index}', memory)
        prefix += byte_global(f'output{index}', output + b'\0')
        rows.append(f'%case {{ptr @input{index}, ptr @expected{index}, i32 {location}, i32 {flag}, '
                    f'i32 {new_location}, i32 {new_flag}, ptr @output{index}, i64 {len(output)}}}')
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ',\n'.join(rows) + ']\n'
    before = ''.join(field(i, kind, name) for i, (kind, name) in enumerate([
        ('ptr', 'input'), ('ptr', 'expected'), ('i32', 'location'), ('i32', 'flag'),
        ('i32', 'new_location'), ('i32', 'new_flag'), ('ptr', 'output'), ('i64', 'length')]))
    wrappers = ''
    for label in bodies:
        wrappers += f'''define i1 @run_{label}() {{
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %next_case]
 %all = phi i1 [true, %entry], [%combined, %next_case]
 %row = getelementptr [{len(rows)} x %case], ptr @rows, i64 0, i64 %i
{before}
 call void @llvm.memcpy.p0.p0.i64(ptr @operand, ptr %input, i64 256, i1 false)
 %loc = getelementptr i32, ptr @location, i64 1
 %guard = getelementptr i32, ptr @location, i64 2
 store i32 12345, ptr @location
 store i32 %location, ptr %loc
 store i32 -12345, ptr %guard
 store i32 %flag, ptr @LOCATION_EXCEEDS_MEM_SIZE
 %file = call ptr @tmpfile()
 %exists = icmp ne ptr %file, null
 br i1 %exists, label %invoke, label %failed
invoke:
 %data = getelementptr i8, ptr @operand, i64 8
 call void @{label}(ptr null, ptr %data, ptr %loc, ptr null, ptr %file)
 %size = call i64 @ftell(ptr %file)
 call void @rewind(ptr %file)
 %read = call i64 @fread(ptr @output, i64 1, i64 2048, ptr %file)
 %closed = call i32 @fclose(ptr %file)
 %size_ok = icmp eq i64 %size, %length
 %read_ok = icmp eq i64 %read, %length
 %closed_ok = icmp eq i32 %closed, 0
 %out_diff = call i32 @memcmp(ptr @output, ptr %output, i64 %length)
 %out_ok = icmp eq i32 %out_diff, 0
 %mem_diff = call i32 @memcmp(ptr @operand, ptr %expected, i64 256)
 %mem_ok = icmp eq i32 %mem_diff, 0
 %actual_loc = load i32, ptr %loc
 %loc_ok = icmp eq i32 %actual_loc, %new_location
 %actual_flag = load i32, ptr @LOCATION_EXCEEDS_MEM_SIZE
 %flag_ok = icmp eq i32 %actual_flag, %new_flag
 %first_guard = load i32, ptr @location
 %last_guard = load i32, ptr %guard
 %guard0_ok = icmp eq i32 %first_guard, 12345
 %guard1_ok = icmp eq i32 %last_guard, -12345
 %c0 = and i1 %size_ok, %read_ok
 %c1 = and i1 %c0, %closed_ok
 %c2 = and i1 %c1, %out_ok
 %c3 = and i1 %c2, %mem_ok
 %c4 = and i1 %c3, %loc_ok
 %c5 = and i1 %c4, %flag_ok
 %c6 = and i1 %c5, %guard0_ok
 %ok = and i1 %c6, %guard1_ok
 br label %next_case
next_case:
 %combined = and i1 %all, %ok
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, {len(rows)}
 br i1 %done, label %exit, label %loop
failed: ret i1 false
exit: ret i1 %combined
}}
'''
    main, previous = 'define i32 @main() {\n', 'true'
    for label in bodies:
        main += f' %r_{label} = call i1 @run_{label}()\n %a_{label} = and i1 {previous}, %r_{label}\n'
        previous = f'%a_{label}'
    main += f' %status = select i1 {previous}, i32 0, i32 1\n ret i32 %status\n}}\n'
    return prefix + ''.join(bodies.values()) + wrappers + main + attrs + helper_attrs, len(rows), hashes, helper_hashes


def wrong_start(body):
    return re.sub(r'(getelementptr i8, ptr %[\w.]+, i64 )2\b', r'\g<1>3', body, count=1)


def wrong_output_byte(body):
    pattern = r'(?m)^([ \t]*)(?:tail )?call void \(i32, i32, i32, ptr, \.\.\.\) @PRT_NUM\(i32 noundef (%[\w.]+),'
    match = re.search(pattern, body)
    if match is None:
        raise ValueError('missing byte-format call')
    start, end = match.span()
    return (body[:start] + f'{match[1]}%wrong_byte = xor i32 {match[2]}, 1\n'
            + body[start:end].replace(match[2], '%wrong_byte') + body[end:])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--helper-root', type=Path, default=Path.home() / 'llparse_bench_state/ll_files/ir/MultiSource_Benchmarks_Prolangs-C_assembler')
    args, proof = arguments(parser)
    source, count, hashes, helper_hashes = program(args, proof)
    path = args.output_dir / 'PSEUDO_BYTE.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode or result.stdout:
        raise ValueError(f'byte assembler memory/location/output oracle failed: {result.returncode}: {result.stderr[:400]}')
    for label in ('rust', 'python_projected'):
        for name, change in [('payload-start', wrong_start), ('output-byte', wrong_output_byte)]:
            path = args.output_dir / f'{label}-wrong-{name}.ll'
            path.write_text(replace_function(source, label, change))
            if verify_run(args.llvm_opt, path).returncode != 1:
                raise ValueError('defined assembler control did not fail')
    report = {'python_revision': proof['python_revision'], 'directory': 'case-00265', 'function': 'PSEUDO_BYTE',
              'scenarios': count, 'calls': count * 5, 'negative_controls': 4, 'source_sha256': hashes,
              'helper_sources_sha256': helper_hashes,
              'scope': 'All five PSEUDO_BYTE bodies with actual corpus eoln/IS_BLANK_OR_TAB/CHAR_TO_DIGIT/PRT_NUM/CHANGE_LOCATION helpers and real host temporary FILE streams, pow and formatted IO. Bridge old-style i32 byte call to actual i8 signext CHAR_TO_DIGIT explicitly. Independently check complete operand storage, location guards/value, memory-limit flag and exact output length/bytes. Cover all byte values, invalid prefixes/digits, null/odd/missing/extra quotes, delimiter errors, negative character values, lengths through 63, preexisting/crossing memory limits and repeated fresh streams. eoln recognizes NUL only. Counts and location sums remain in i32; out-of-memory/filesystem errors and libc errno/internal FILE representation are not independently observed.',
              'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('PSEUDO_BYTE:', count * 5, 'actual/source/projected calls; four defined controls pass')


if __name__ == '__main__':
    main()
