; Flags of locked instructions, which cannot be repeated, read after a
; call or in another block: a SETcc right after the instruction and a
; comparison of its byte where the flags are needed again
; (_capture_flags() of x86/flags.py). Each function returns 10 where
; the condition holds, else 20.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@seen = external global i32
declare void @clobber()

; Atomicrmw sub of 1, `old == 1`: LOCK DEC and ZF; a call between the producer and the branch.
define i32 @sub_eq_call(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i32 1 seq_cst
  %z = icmp eq i32 %old, 1
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Atomicrmw sub of 1, `old == 1`: LOCK DEC and ZF; the branch after a join, one way through a call.
define i32 @sub_eq_join(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i32 1 seq_cst
  %z = icmp eq i32 %old, 1
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Atomicrmw sub of 1, `old == 1`: LOCK DEC and ZF; a select before a call and a branch after it.
define i32 @sub_eq_twice(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i32 1 seq_cst
  %z = icmp eq i32 %old, 1
  %s = select i1 %z, i32 3, i32 4
  store i32 %s, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; The new value of add below zero: LOCK ADD and SF; a call between the producer and the branch.
define i32 @add_slt_call(ptr %p, i64 %v, i1 %c) {
entry:
  %old = atomicrmw add ptr %p, i64 %v acq_rel
  %new = add i64 %old, %v
  %z = icmp slt i64 %new, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; The new value of add below zero: LOCK ADD and SF; the branch after a join, one way through a call.
define i32 @add_slt_join(ptr %p, i64 %v, i1 %c) {
entry:
  %old = atomicrmw add ptr %p, i64 %v acq_rel
  %new = add i64 %old, %v
  %z = icmp slt i64 %new, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; The new value of add below zero: LOCK ADD and SF; the condition stored, then a call and a branch.
define i32 @add_slt_byte(ptr %p, i64 %v, i1 %c) {
entry:
  %old = atomicrmw add ptr %p, i64 %v acq_rel
  %new = add i64 %old, %v
  %z = icmp slt i64 %new, 0
  store i1 %z, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old < v` of sub, unsigned: LOCK SUB and CF; a call between the producer and the branch.
define i32 @sub_ult_call(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %z = icmp ult i32 %old, %v
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old < v` of sub, unsigned: LOCK SUB and CF; the branch after a join, one way through a call.
define i32 @sub_ult_join(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %z = icmp ult i32 %old, %v
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old > v` of sub, unsigned: LOCK SUB and CF, ZF; a call between the producer and the branch.
define i32 @sub_ugt_call(ptr %p, i16 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i16 %v seq_cst
  %z = icmp ugt i16 %old, %v
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old > v` of sub, unsigned: LOCK SUB and CF, ZF; the branch after a join, one way through a call.
define i32 @sub_ugt_join(ptr %p, i16 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i16 %v seq_cst
  %z = icmp ugt i16 %old, %v
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old > v` of sub, unsigned: LOCK SUB and CF, ZF; a select before a call and a branch after it.
define i32 @sub_ugt_twice(ptr %p, i16 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i16 %v seq_cst
  %z = icmp ugt i16 %old, %v
  %s = select i1 %z, i32 3, i32 4
  store i32 %s, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old < v` of sub, signed: LOCK SUB and SF, OF; a call between the producer and the branch.
define i32 @sub_slt_call(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i32 %v monotonic
  %z = icmp slt i32 %old, %v
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old < v` of sub, signed: LOCK SUB and SF, OF; the branch after a join, one way through a call.
define i32 @sub_slt_join(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i32 %v monotonic
  %z = icmp slt i32 %old, %v
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old < v` of sub, signed: LOCK SUB and SF, OF; the condition stored, then a call and a branch.
define i32 @sub_slt_byte(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i32 %v monotonic
  %z = icmp slt i32 %old, %v
  store i1 %z, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old > v` of sub, signed: LOCK SUB and ZF, SF, OF; a call between the producer and the branch.
define i32 @sub_sgt_call(ptr %p, i8 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i8 %v seq_cst
  %z = icmp sgt i8 %old, %v
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; `old > v` of sub, signed: LOCK SUB and ZF, SF, OF; the branch after a join, one way through a call.
define i32 @sub_sgt_join(ptr %p, i8 %v, i1 %c) {
entry:
  %old = atomicrmw sub ptr %p, i8 %v seq_cst
  %z = icmp sgt i8 %old, %v
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; The old bit 5 of an or setting it: LOCK BTS and CF; a call between the producer and the branch.
define i32 @or_bit_call(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw or ptr %p, i32 32 seq_cst
  %bit = and i32 %old, 32
  %z = icmp ne i32 %bit, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; The old bit 5 of an or setting it: LOCK BTS and CF; the branch after a join, one way through a call.
define i32 @or_bit_join(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw or ptr %p, i32 32 seq_cst
  %bit = and i32 %old, 32
  %z = icmp ne i32 %bit, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; The old bit 5 of an or setting it: LOCK BTS and CF; a select before a call and a branch after it.
define i32 @or_bit_twice(ptr %p, i32 %v, i1 %c) {
entry:
  %old = atomicrmw or ptr %p, i32 32 seq_cst
  %bit = and i32 %old, 32
  %z = icmp ne i32 %bit, 0
  %s = select i1 %z, i32 3, i32 4
  store i32 %s, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.add.cc, overflow: LOCK ADD and OF; a call between the producer and the branch.
define i32 @add_cc_o_call(ptr %p, i32 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.add.cc.i32(ptr %p, i32 %v, i32 0)
  %z = icmp ne i8 %cc, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.add.cc, overflow: LOCK ADD and OF; the branch after a join, one way through a call.
define i32 @add_cc_o_join(ptr %p, i32 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.add.cc.i32(ptr %p, i32 %v, i32 0)
  %z = icmp ne i8 %cc, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.add.cc, overflow: LOCK ADD and OF; the condition stored, then a call and a branch.
define i32 @add_cc_o_byte(ptr %p, i32 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.add.cc.i32(ptr %p, i32 %v, i32 0)
  %z = icmp ne i8 %cc, 0
  store i1 %z, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.sub.cc, parity: LOCK SUB and PF; a call between the producer and the branch.
define i32 @sub_cc_p_call(ptr %p, i64 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.sub.cc.i64(ptr %p, i64 %v, i32 10)
  %z = icmp ne i8 %cc, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.sub.cc, parity: LOCK SUB and PF; the branch after a join, one way through a call.
define i32 @sub_cc_p_join(ptr %p, i64 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.sub.cc.i64(ptr %p, i64 %v, i32 10)
  %z = icmp ne i8 %cc, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.and.cc, equal: LOCK AND and ZF; a call between the producer and the branch.
define i32 @and_cc_e_call(ptr %p, i16 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.and.cc.i16(ptr %p, i16 %v, i32 4)
  %z = icmp ne i8 %cc, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.and.cc, equal: LOCK AND and ZF; the branch after a join, one way through a call.
define i32 @and_cc_e_join(ptr %p, i16 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.and.cc.i16(ptr %p, i16 %v, i32 4)
  %z = icmp ne i8 %cc, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.and.cc, equal: LOCK AND and ZF; a select before a call and a branch after it.
define i32 @and_cc_e_twice(ptr %p, i16 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.and.cc.i16(ptr %p, i16 %v, i32 4)
  %z = icmp ne i8 %cc, 0
  %s = select i1 %z, i32 3, i32 4
  store i32 %s, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.or.cc, not sign: LOCK OR and SF; a call between the producer and the branch.
define i32 @or_cc_ns_call(ptr %p, i8 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.or.cc.i8(ptr %p, i8 %v, i32 9)
  %z = icmp ne i8 %cc, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.or.cc, not sign: LOCK OR and SF; the branch after a join, one way through a call.
define i32 @or_cc_ns_join(ptr %p, i8 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.or.cc.i8(ptr %p, i8 %v, i32 9)
  %z = icmp ne i8 %cc, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.or.cc, not sign: LOCK OR and SF; the condition stored, then a call and a branch.
define i32 @or_cc_ns_byte(ptr %p, i8 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.or.cc.i8(ptr %p, i8 %v, i32 9)
  %z = icmp ne i8 %cc, 0
  store i1 %z, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.xor.cc, less or equal: LOCK XOR and ZF, SF, OF; a call between the producer and the branch.
define i32 @xor_cc_le_call(ptr %p, i32 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.xor.cc.i32(ptr %p, i32 %v, i32 14)
  %z = icmp ne i8 %cc, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.xor.cc, less or equal: LOCK XOR and ZF, SF, OF; the branch after a join, one way through a call.
define i32 @xor_cc_le_join(ptr %p, i32 %v, i1 %c) {
entry:
  %cc = call i8 @llvm.x86.atomic.xor.cc.i32(ptr %p, i32 %v, i32 14)
  %z = icmp ne i8 %cc, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.bts.rm: LOCK BTS and CF; a call between the producer and the branch.
define i32 @bts_rm_call(ptr %p, i64 %v, i1 %c) {
entry:
  %n = and i64 %v, 63
  %cc = call i8 @llvm.x86.atomic.bts.rm.i64(ptr %p, i64 %n)
  %z = icmp ne i8 %cc, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.bts.rm: LOCK BTS and CF; the branch after a join, one way through a call.
define i32 @bts_rm_join(ptr %p, i64 %v, i1 %c) {
entry:
  %n = and i64 %v, 63
  %cc = call i8 @llvm.x86.atomic.bts.rm.i64(ptr %p, i64 %n)
  %z = icmp ne i8 %cc, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.bts.rm: LOCK BTS and CF; a select before a call and a branch after it.
define i32 @bts_rm_twice(ptr %p, i64 %v, i1 %c) {
entry:
  %n = and i64 %v, 63
  %cc = call i8 @llvm.x86.atomic.bts.rm.i64(ptr %p, i64 %n)
  %z = icmp ne i8 %cc, 0
  %s = select i1 %z, i32 3, i32 4
  store i32 %s, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.btr.rm: LOCK BTR and CF; a call between the producer and the branch.
define i32 @btr_rm_call(ptr %p, i32 %v, i1 %c) {
entry:
  %n = and i32 %v, 31
  %cc = call i8 @llvm.x86.atomic.btr.rm.i32(ptr %p, i32 %n)
  %z = icmp eq i8 %cc, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.btr.rm: LOCK BTR and CF; the branch after a join, one way through a call.
define i32 @btr_rm_join(ptr %p, i32 %v, i1 %c) {
entry:
  %n = and i32 %v, 31
  %cc = call i8 @llvm.x86.atomic.btr.rm.i32(ptr %p, i32 %n)
  %z = icmp eq i8 %cc, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.btr.rm: LOCK BTR and CF; the condition stored, then a call and a branch.
define i32 @btr_rm_byte(ptr %p, i32 %v, i1 %c) {
entry:
  %n = and i32 %v, 31
  %cc = call i8 @llvm.x86.atomic.btr.rm.i32(ptr %p, i32 %n)
  %z = icmp eq i8 %cc, 0
  store i1 %z, ptr @seen
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.btc with a constant bit: LOCK BTC and CF; a call between the producer and the branch.
define i32 @btc_imm_call(ptr %p, i16 %v, i1 %c) {
entry:
  %bit = call i16 @llvm.x86.atomic.btc.i16(ptr %p, i8 9)
  %z = icmp ne i16 %bit, 0
  call void @clobber()
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}

; Llvm.x86.atomic.btc with a constant bit: LOCK BTC and CF; the branch after a join, one way through a call.
define i32 @btc_imm_join(ptr %p, i16 %v, i1 %c) {
entry:
  %bit = call i16 @llvm.x86.atomic.btc.i16(ptr %p, i8 9)
  %z = icmp ne i16 %bit, 0
  br i1 %c, label %side, label %join
side:
  call void @clobber()
  br label %join
join:
  br i1 %z, label %yes, label %no
yes:
  ret i32 10
no:
  ret i32 20
}
