#!/usr/bin/env python3
"""Execute ParseInputFile with real input files and complete global-state checks."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global, signed  # noqa: E402
from check_lsr_pointer_phase_execution import replace_function, verify_run  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from lsr_execution_review import arguments, reviewed_functions  # noqa: E402

INTS = [('var_thresh', 'VAR_THRESHOLD'), ('same_row_thresh', 'SAME_ROW_THRESHOLD'),
        ('same_row_v', 'SAME_ROW_V'), ('same_row_h', 'SAME_ROW_H'), ('max_char_size', 'MAX_CHAR_SIZE'),
        ('min_char_size', 'MIN_CHAR_SIZE'), ('kill_small', 'KILL_SMALL_COMP'),
        ('small_thresh', 'SMALL_THRESHOLD'), ('hvar_window', 'HVAR_WINDOW')]
DOUBLES = [('sigma', 'SIGMA'), ('vspread_thresh', 'VSPREAD_THRESHOLD')]


def bits(value):
    return struct.unpack('>Q', struct.pack('>d', value))[0]


def scenarios():
    all_lines = [b'image photo.pgm\n', b'sigma -0.0\n', b'vspread_thresh 0.5\n']
    all_lines += [f'{key} {i * 7 - 13}\n'.encode() for i, (key, _) in enumerate(INTS)]
    yield b''
    yield b'\n' + b''.join(all_lines)
    for key, _ in INTS:
        for value in ('-2147483648', '2147483647', '4294967297', '-4294967297', '17tail'):
            yield f'{key} {value}\n'.encode()
    for key, _ in DOUBLES:
        for value in ('-0.0', '0.5', '-2.25', '1.5tail'):
            yield f'{key}\t{value}\n'.encode()
    for value in (b'a\n', b'other_picture.pgm\n', b'pic.pgm\r\n', b'\n', b'no_newline.pgm'):
        yield b'image ' + value
    for lines in (all_lines, list(reversed(all_lines)), all_lines[5:] + all_lines[:5]):
        yield b''.join(lines)
        yield b'unknown value\n' + b''.join(lines) + b'xxxxxxxxxxxxxxxxxxxxxxxx value\n'
    yield b' \timage \tpadded.pgm\n\tsigma  1.25\n hvar_window\t 37\n'
    yield b'var_thresh 17\nvar_thresh -21\nimage first.pgm\nimage second.pgm\n'
    yield b'unknown 1\nhvar_window 5\n\nsigma 3.5\n'
    yield b'var_thresh -19'


def reference(filename, contents, index):
    image = bytearray((i * 37 + index) % 256 for i in range(800))
    initial = bytes(image)
    image[:len(filename) + 1] = filename + b'\0'
    base = filename.rindex(b'/') + 1
    integers = [index * 7 + i - 32 for i in range(len(INTS))]
    doubles = [bits((index + 1) * (i + 1) / 4) for i in range(len(DOUBLES))]
    initial_ints, initial_doubles = list(integers), list(doubles)
    for line in contents.splitlines(keepends=True):
        assert len(line) < 80 and b'\0' not in line
        if line[:1] == b'\n':
            break
        tokens = re.split(rb'[ \t]+', line.lstrip(b' \t'))
        assert len(tokens) >= 2 and len(tokens[0]) < 25 and 0 < len(tokens[1]) < 80
        key, value = tokens[:2]
        key = key.decode()
        if key == 'image':
            image[base:base + len(value) + 1] = value + b'\0'
            image[base + len(value) - 1] = 0  # The source removes the last byte, even at EOF without LF.
        elif key in dict(INTS):
            match = re.match(rb'[+-]?[0-9]+', value)
            integers[[k for k, _ in INTS].index(key)] = signed(int(match[0]) if match else 0)
        elif key in dict(DOUBLES):
            match = re.match(rb'[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?', value)
            doubles[[k for k, _ in DOUBLES].index(key)] = bits(float(match[0]) if match else 0.0)
    return initial, initial_ints, initial_doubles, bytes(image), integers, doubles


def program(args, proof):
    dependencies = {'llvm.lifetime.start.p0', 'llvm.lifetime.end.p0', 'llvm.memcpy.p0.p0.i64',
                    '__const.ParseInputFile.parms', 'IMAGE', 'strcpy', 'strrchr', 'fopen', '.str.1',
                    'fgets', 'printf', '.str.2', 'exit', 'strtok', '.str.3', 'strcmp', 'strtol', 'strtod', 'strlen', 'fclose'}
    bodies, attrs, hashes, original = reviewed_functions(args, proof, 'case-00186', 'ParseInputFile', dependencies)
    prefix = '\n'.join(line for line in original.splitlines() if line.startswith(('%', '@'))) + '\n'
    prefix += '''declare ptr @strcpy(ptr, ptr)
declare ptr @strrchr(ptr, i32)
declare ptr @fopen(ptr, ptr)
declare ptr @fgets(ptr, i32, ptr)
declare ptr @strtok(ptr, ptr)
declare i32 @strcmp(ptr, ptr)
declare i64 @strtol(ptr, ptr, i32)
declare double @strtod(ptr, ptr)
declare i64 @strlen(ptr)
declare i32 @fclose(ptr)
declare i32 @printf(ptr, ...)
declare void @exit(i32) noreturn
declare void @llvm.lifetime.start.p0(i64 immarg, ptr)
declare void @llvm.lifetime.end.p0(i64 immarg, ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare i32 @memcmp(ptr, ptr, i64)
'''
    fields = ['ptr', 'ptr', 'ptr'] + ['i32'] * (2 * len(INTS)) + ['i64'] * (2 * len(DOUBLES))
    prefix += '%case = type {' + ','.join(fields) + '}\n'
    rows, inputs = [], {}
    directory = args.output_dir / 'inputs'
    directory.mkdir()
    for index, content in enumerate(scenarios()):
        path = directory / f'case-{index:03}.txt'
        path.write_bytes(content)
        filename = str(path.resolve()).encode()
        inputs[str(path)] = hashlib.sha256(content).hexdigest()
        initial, initial_ints, initial_doubles, image, integers, doubles = reference(filename, content, index)
        prefix += byte_global(f'path{index}', filename + b'\0')
        prefix += byte_global(f'initial{index}', initial) + byte_global(f'expected{index}', image)
        values = [f'ptr @path{index}', f'ptr @initial{index}', f'ptr @expected{index}']
        values += [f'i32 {v}' for v in (*initial_ints, *integers)]
        values += [f'i64 {signed(v, 64)}' for v in (*initial_doubles, *doubles)]
        rows.append('%case {' + ','.join(values) + '}')
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ',\n'.join(rows) + ']\n'
    before = field(0, 'ptr', 'path') + field(1, 'ptr', 'initial') + field(2, 'ptr', 'expected')
    before += ' call void @llvm.memcpy.p0.p0.i64(ptr @IMAGE, ptr %initial, i64 800, i1 false)\n'
    after = ' %image = call i32 @memcmp(ptr @IMAGE, ptr %expected, i64 800)\n %image_ok = icmp eq i32 %image, 0\n'
    previous, index = '%image_ok', 3
    for fields_list, kind in ((INTS, 'i32'), (DOUBLES, 'i64')):
        for i, (_, name) in enumerate(fields_list):
            before += field(index + i, kind, f'initial_{name}') + f' store {kind} %initial_{name}, ptr @{name}\n'
            before += field(index + len(fields_list) + i, kind, f'expected_{name}')
            after += f' %actual_{name} = load {kind}, ptr @{name}\n %equal_{name} = icmp eq {kind} %actual_{name}, %expected_{name}\n %ok_{name} = and i1 {previous}, %equal_{name}\n'
            previous = f'%ok_{name}'
        index += 2 * len(fields_list)
    after += f' %ok = and i1 {previous}, true\n'
    main = main_loop(len(rows), bodies, before, ' call void @$label(ptr %path)', after)
    missing = str((directory / 'missing.txt').resolve()).encode()
    prefix += byte_global('missing', missing + b'\0')
    failure_prefix = prefix + ''.join(bodies.values()) + attrs
    failures = {label: failure_prefix + f'define i32 @main() {{\n call void @{label}(ptr @missing)\n ret i32 0\n}}\n' for label in bodies}
    return prefix + ''.join(bodies.values()) + main + attrs, len(rows), hashes, failures, missing + b' not found. Exiting.\n', inputs


def wrong_lookup(body):
    # Keep the table's null-sentinel check and all destination types intact.
    # Matching the wrong first entry changes global values but stays in bounds.
    match = re.search(r'(%[\w.]+) = (?:tail )?call i32 @strcmp\(', body)
    if match is None:
        raise ValueError('missing initial parameter-name comparison')
    return re.sub(r'(icmp )eq( i32 ' + re.escape(match[1]) + r', 0\b)', r'\1ne\2', body, count=1)


def main():
    args, proof = arguments(argparse.ArgumentParser(description=__doc__))
    source, count, hashes, failures, error, inputs = program(args, proof)
    path = args.output_dir / 'ParseInputFile.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode or result.stdout:
        raise ValueError(f'parameter/global oracle failed: {result.returncode}: {result.stderr[:400]}')
    for label in ('rust', 'python_projected'):
        path = args.output_dir / f'{label}-wrong-lookup.ll'
        path.write_text(replace_function(source, label, wrong_lookup))
        if verify_run(args.llvm_opt, path).returncode != 1:
            raise ValueError('defined table-lookup control did not fail')
    for label, source in failures.items():
        path = args.output_dir / f'{label}-missing-file.ll'
        path.write_text(source)
        result = verify_run(args.llvm_opt, path)
        if result.returncode != 1 or result.stdout != error:
            raise ValueError('actual missing-file exit/output oracle failed')
    for path, expected in inputs.items():
        assert hashlib.sha256(Path(path).read_bytes()).hexdigest() == expected
    report = {'python_revision': proof['python_revision'], 'directory': 'case-00186', 'function': 'ParseInputFile',
              'scenarios': count, 'calls': count * 5 + len(failures), 'normal_calls': count * 5,
              'missing_file_calls': len(failures), 'negative_controls': 2, 'source_sha256': hashes,
              'inputs_sha256': inputs,
              'scope': 'All five bodies use real host file/string/numeric libc interfaces. Check all 800 IMAGE bytes and every integer/double global after every normal call, plus unchanged input files; check missing-file stdout and exit 1 in separate processes. Cover all twelve parameter names, sentinel misses, duplicates/order, blank-line stop, empty EOF, whitespace, integer narrowing, finite exact doubles and image newline/EOF trimming. Inputs have a slash in their filename, tokens fit stack buffers, and every processed line has two nonempty tokens; malformed-token/overlong/no-slash undefined source paths are excluded. Source unconditionally trims the last image-value byte, including a last line without LF; preserve that behavior. Errno, internal strtok state and unreturned stack bytes are not independently observed.',
              'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('ParseInputFile:', report['calls'], 'actual/source/projected calls; two defined controls pass')


if __name__ == '__main__':
    main()
