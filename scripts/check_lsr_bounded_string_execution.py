#!/usr/bin/env python3
"""Execute all five strncmpic bodies with signed-byte, bound and alias oracles."""
import argparse
import hashlib
import json
import re
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global, scenarios, signed  # noqa: E402
from check_lsr_pointer_phase_execution import replace_function, verify_run  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from lsr_execution_review import arguments, reviewed_functions  # noqa: E402


def upper(byte, mode):
    return (65 <= byte <= 90) if mode == 0 else (bool(byte & 1) if mode == 1 else bool((byte * 37 + 11) & 64))


def expected(storage, left, right, limit, mode):
    if limit <= 0:
        return 0
    for i in range(limit):
        a, b = storage[left + i], storage[right + i]
        folded_a = signed(a, 8) + 32 * upper(a, mode)
        folded_b = signed(b, 8) + 32 * upper(b, mode)
        if b == 0 or folded_a != folded_b:
            return folded_a - folded_b
    return 0


def program(args, proof):
    bodies, attrs, hashes, _ = reviewed_functions(args, proof, 'case-00326', 'strncmpic', {'__ctype_b_loc'})
    prefix = ''
    for mode in range(3):
        flags = [f'i16 {(((index & 255) * 37) & 0xfeff) | (256 * upper(index & 255, mode))}' for index in range(-128, 256)]
        prefix += f'@ctype{mode} = private constant [384 x i16] [' + ','.join(flags) + ']\n'
    prefix += '''@ctype_slot = global ptr null
define ptr @__ctype_b_loc() { ret ptr @ctype_slot }
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
%case = type {ptr, ptr, i32, i32, ptr, ptr, ptr}
'''
    buffers = []
    seen = set()
    for left, right, _, _ in scenarios('strcmpic'):
        pair = (left, right)
        if pair in seen:
            continue
        seen.add(pair)
        assert len(left) <= 64 and len(right) <= 64
        buffers.append((left + bytes(128 - len(left)) + right + bytes(128 - len(right)), 0, 128))
    # Same-base, identical and overlapping slices; the entire 256-byte storage
    # is observed after every call, including guard regions and terminators.
    for length in (0, 1, 2, 7, 16, 31, 63):
        for data in (b'A' * length, b'a' * length, bytes((i * 37 + length) % 255 + 1 for i in range(length))):
            storage = bytes([165] * 8) + data + bytes(248 - len(data))
            buffers += [(storage, 8, 8), (storage, 8, 9), (storage, 9, 8)]
    rows = []
    limits = (-(1 << 31), -3, -1, 0, 1, 2, 3, 7, 16, 31, 63, 64, 65, (1 << 31) - 1)
    for index, (storage, left, right) in enumerate(buffers):
        assert len(storage) == 256
        prefix += byte_global(f'data{index}', storage).replace('private constant', 'global')
        prefix += byte_global(f'expected{index}', storage)
        for mode in range(3):
            for limit in limits:
                result = expected(storage, left, right, limit, mode)
                rows.append(f'%case {{ptr getelementptr (i8, ptr @data{index}, i64 {left}), '
                            f'ptr getelementptr (i8, ptr @data{index}, i64 {right}), i32 {limit}, i32 {result}, '
                            f'ptr @data{index}, ptr @expected{index}, ptr getelementptr (i16, ptr @ctype{mode}, i64 128)}}')
        # n<=0 must not dereference either pointer or consult the ctype slot.
        for limit in limits[:4]:
            rows.append(f'%case {{ptr null, ptr null, i32 {limit}, i32 0, '
                        f'ptr @data{index}, ptr @expected{index}, ptr null}}')
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ',\n'.join(rows) + ']\n'
    before = ''.join(field(i, kind, name) for i, (kind, name) in enumerate(
        [('ptr', 'left'), ('ptr', 'right'), ('i32', 'limit'), ('i32', 'expected'),
         ('ptr', 'data'), ('ptr', 'snapshot'), ('ptr', 'table')]))
    before += ''' call void @llvm.memcpy.p0.p0.i64(ptr %data, ptr %snapshot, i64 256, i1 false)
 store ptr %table, ptr @ctype_slot
'''
    main = main_loop(len(rows), bodies, before,
                     ' %actual = call i32 @$label(ptr %left, ptr %right, i32 %limit)', ''' %value_ok = icmp eq i32 %actual, %expected
 %memory = call i32 @memcmp(ptr %data, ptr %snapshot, i64 256)
 %memory_ok = icmp eq i32 %memory, 0
 %ok = and i1 %value_ok, %memory_ok''')
    return prefix + ''.join(bodies.values()) + main + attrs, len(rows), hashes


def wrong_byte(body):
    assert '%lsr_wrong_byte' not in body
    # Both slices have at least 64 bytes of padding. Moving the first reader
    # one byte ahead still reaches a zero in its allocation on all controls.
    return re.sub(r'(?m)^([ \t]*)(%[\w.]+ = load i8, ptr )(%[\w.]+)([^\n]*)$',
                  lambda m: f'{m[1]}%lsr_wrong_byte = getelementptr i8, ptr {m[3]}, i64 1\n'
                            f'{m[1]}{m[2]}%lsr_wrong_byte{m[4]}', body, count=1)


def main():
    args, proof = arguments(argparse.ArgumentParser(description=__doc__))
    source, count, hashes = program(args, proof)
    path = args.output_dir / 'strncmpic.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode:
        raise ValueError(f'string return/memory oracle failed: {result.returncode}: {result.stderr[:400]}')
    for label in ('rust', 'python_projected'):
        path = args.output_dir / f'{label}-wrong-byte.ll'
        path.write_text(replace_function(source, label, wrong_byte))
        if verify_run(args.llvm_opt, path).returncode != 1:
            raise ValueError('defined byte-reader control did not fail')
    report = {'python_revision': proof['python_revision'], 'directory': 'case-00326', 'function': 'strncmpic',
              'scenarios': count, 'calls': count * 5, 'negative_controls': 2, 'source_sha256': hashes,
              'scope': 'All five actual/source/projected bodies checked for exact signed-byte folded difference and unchanged complete 256-byte storage. Three controlled ctype tables, all byte values, embedded zeroes, long equal prefixes, positive/negative/INT_MIN/INT_MAX bounds, null bypass inputs and identical/overlapping slices. Positive calls stop at a right zero within allocated padded storage. Ctype returns a constant slot address consistent with memory(none); table loads remain real. Locale implementation effects, errno and speculative read footprints are not independently observed.',
              'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('strncmpic:', count * 5, 'actual/source/projected calls; two defined controls pass')


if __name__ == '__main__':
    main()
