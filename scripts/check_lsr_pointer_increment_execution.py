#!/usr/bin/env python3
"""Execute four actual string routines before/after pointer-phase projection."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_phase_execution import functions, replace_function, verify_run  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

CASES = {'case-00059': 'S_wordcpy', 'case-00072': 'TreeCCHashString',
         'case-00196': 'bstr_i', 'case-00327': 'strcmpic'}
SIZE = 128


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def signed(value, bits=32):
    return (value + (1 << (bits - 1))) % (1 << bits) - (1 << (bits - 1))


def word(byte):
    return 48 <= byte <= 57 or 65 <= byte <= 90 or 97 <= byte <= 122 or byte == 95


def lower(byte):
    return signed(byte, 8) + (32 if 65 <= byte <= 90 else 0)


def scenarios(name):
    singles = [bytes([b]) for b in range(256)]
    strings = [b'', *singles]
    for length in (1, 2, 3, 7, 16, 31, 32, 63):
        strings += [b'A' * length, b'01' * (length // 2) + b'1' * (length % 2),
                    bytes((i * 37 + length) % 255 + 1 for i in range(length))]
    if name == 'strcmpic':
        pairs = [(s, s) for s in strings]
        pairs += [(bytes([b]), b'A') for b in range(256)]
        pairs += [(b'a', bytes([b])) for b in range(256)]
        for length in (1, 2, 3, 7, 16, 31, 63):
            pairs += [(b'A' * length, b'a' * length), (b'A' * length + b'x', b'a' * length + b'Y'),
                      (b'A' * length, b'a' * (length - 1)), (b'A' * (length - 1), b'a' * length)]
        for left, right in pairs:
            a, b = left.split(b'\0')[0] + b'\0', right.split(b'\0')[0] + b'\0'
            i = 0
            while b[i] and lower(a[i]) == lower(b[i]):
                i += 1
            yield left, right, lower(a[i]) - lower(b[i]), None
    else:
        strings += [b'10101' + bytes([b]) + b'101' for b in range(256)]
        for source in strings:
            text = source.split(b'\0')[0]
            result = 0
            if name == 'TreeCCHashString':
                for byte in text:
                    result = signed(result * 33 + signed(byte, 8))
            elif name == 'bstr_i':
                for byte in text:
                    if byte not in (48, 49):
                        break
                    result = signed(result * 2 + (byte & 1))
            else:
                length = 0
                while length < len(text) and word(text[length]):
                    length += 1
                expected = bytearray([165] * SIZE)
                expected[8:8 + length + 1] = text[:length] + b'\0'
                yield source, b'', 0, bytes(expected)
                continue
            yield source, b'', result, None
        if name == 'bstr_i':
            yield None, b'', 0, None


def byte_global(name, data):
    encoded = ''.join(f'\\{byte:02X}' for byte in data)
    return f'@{name} = private constant [{len(data)} x i8] c"{encoded}"\n'


def program(saved, projected, name):
    dependencies = {'__ctype_b_loc'} if name in ('S_wordcpy', 'strcmpic') else set()
    bodies, attrs, hashes = functions(saved, projected, name, dependencies)
    prefix = ''
    if dependencies:
        table = []
        for index in range(-128, 256):
            byte = index & 255
            flags = 16384 if word(byte) else (8192 if byte in (9, 10, 32) else 0)
            flags |= 256 if 65 <= byte <= 90 else 0
            table.append('i16 ' + str(flags))
        prefix += '@ctype = private constant [384 x i16] [' + ', '.join(table) + ']\n'
        prefix += '''@ctype_slot = private constant ptr getelementptr (i16, ptr @ctype, i64 128)
define ptr @__ctype_b_loc() { ret ptr @ctype_slot }
'''
    rows = []
    for i, (left, right, result, expected) in enumerate(scenarios(name)):
        for label, data in (('left', left), ('right', right)):
            if data is not None:
                assert len(data) <= SIZE // 2  # Leave a defined tail for +2 controls.
                prefix += byte_global(f'{label}{i}', data + bytes(SIZE - len(data)))
        if expected is not None:
            prefix += byte_global(f'expected{i}', expected)
        rows.append('{ptr, ptr, i32, ptr} {ptr ' + ('null' if left is None else f'@left{i}')
                    + f', ptr @right{i}, i32 {result}, ptr ' + (f'@expected{i}' if expected is not None else 'null') + '}')
    prefix += f'@rows = private constant [{len(rows)} x {{ptr, ptr, i32, ptr}}] [' + ',\n'.join(rows) + ']\n'
    if name == 'S_wordcpy':
        prefix += '''@destination = global [128 x i8] zeroinitializer
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare i32 @memcmp(ptr, ptr, i64)
'''
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]',
            ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %row = getelementptr [{len(rows)} x {{ptr, ptr, i32, ptr}}], ptr @rows, i64 0, i64 %i',
            ' %leftp = getelementptr {ptr, ptr, i32, ptr}, ptr %row, i32 0, i32 0',
            ' %rightp = getelementptr {ptr, ptr, i32, ptr}, ptr %row, i32 0, i32 1',
            ' %resultp = getelementptr {ptr, ptr, i32, ptr}, ptr %row, i32 0, i32 2',
            ' %expectedp = getelementptr {ptr, ptr, i32, ptr}, ptr %row, i32 0, i32 3',
            ' %left = load ptr, ptr %leftp', ' %right = load ptr, ptr %rightp',
            ' %result = load i32, ptr %resultp', ' %expected = load ptr, ptr %expectedp']
    previous = '%all'
    for label in bodies:
        if name == 'S_wordcpy':
            main += [' call void @llvm.memset.p0.i64(ptr @destination, i8 -91, i64 128, i1 false)',
                     f' %dest_{label} = getelementptr i8, ptr @destination, i64 8',
                     f' call void @{label}(ptr %dest_{label}, ptr %left)',
                     f' %r_{label} = call i32 @memcmp(ptr @destination, ptr %expected, i64 128)',
                     f' %eq_{label} = icmp eq i32 %r_{label}, 0']
        else:
            arguments = 'ptr %left, ptr %right' if name == 'strcmpic' else 'ptr %left'
            main += [f' %r_{label} = call i32 @{label}({arguments})', f' %eq_{label} = icmp eq i32 %r_{label}, %result']
        main += [f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit:', ' %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


def wrong_step(body):
    # Change the input-reader update, never a destination update. Inputs have
    # at most 64 bytes in a zero-padded 128-byte object, so skipping a logical
    # terminator still reaches zero in bounds. Destination writes stay bounded.
    for match in re.finditer(r'(%[\w.]+) = getelementptr i8, ptr %[\w.]+, i64 1\b', body):
        if re.search(r'load i8, ptr ' + re.escape(match[1]) + r'\b', body):
            return body[:match.start()] + match[0][:-1] + '2' + body[match.end():]
    raise ValueError('no byte-reader update for negative control')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--comparison-dir', type=Path, required=True)
    parser.add_argument('--projected-dir', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    proof = json.loads((args.projected_dir / 'report.json').read_text())
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    reference = json.loads((args.comparison_dir / 'report.json').read_text())
    if revision != proof['python_revision'] or revision != reference['python_revision']:
        parser.error('Python revision changed')
    args.output_dir.mkdir(parents=True, exist_ok=False)
    rows = []
    for identity, name in CASES.items():
        evidence = next(c for c in proof['cases'] if c['directory'] == identity)
        assert evidence['function'] == name and evidence['graph_matches'] and evidence['llvm_verified']
        saved, projected = args.comparison_dir / identity, args.projected_dir / identity
        assert digest(saved / 'input.ll') == evidence['input_sha256']
        for label in ('python', 'rust'):
            assert digest(saved / f'{label}.ll') == evidence['source_sha256'][label]
            assert digest(projected / f'{label}-projected.ll') == evidence['projection_sha256'][label]
        assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
        source, count, hashes = program(saved, projected, name)
        path = args.output_dir / f'{identity}.ll'
        path.write_text(source)
        result = verify_run(args.llvm_opt, path)
        if result.returncode:
            raise ValueError(f'{name} oracle failed: {result.returncode}: {result.stderr[:300]}')
        # Exercise the rejected phase on both a raw output and its graph witness.
        for label in ('rust', 'python_projected'):
            path = args.output_dir / f'{identity}-wrong-step-{label}.ll'
            path.write_text(replace_function(source, label, wrong_step))
            if verify_run(args.llvm_opt, path).returncode != 1:
                raise ValueError(f'{name} negative control did not fail its oracle')
        row = {'directory': identity, 'function': name, 'scenarios': count,
               'calls': count * 5, 'negative_controls': 2, 'source_sha256': hashes}
        rows.append(row)
        print(name, count * 5, 'actual/source/projected calls and two defined controls pass', flush=True)
    report = {'python_revision': revision, 'cases': rows,
              'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')


if __name__ == '__main__':
    main()
