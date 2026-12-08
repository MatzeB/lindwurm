The stack protector (llvm_transform/stack_protector.py): what it inserts
in LLVM IR, the assembly of its checks, and a program that overflows a
protected buffer.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_protect_stack ${TESTDIR}/stack_protector.ll
  define i32 @array(i64 %i) sspstrong {
  entry:
    %StackGuardSlot = alloca ptr, align 8
    %StackGuard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    call void @llvm.stackprotector(ptr %StackGuard, ptr %StackGuardSlot)
    %buf = alloca [16 x i8], align 16
    %x = alloca i64, align 8
    call void @use(ptr %buf)
    call void @use(ptr %x)
    %p = getelementptr i8, ptr %buf, i64 %i
    %v = load i8, ptr %p, align 1
    %r = zext i8 %v to i32
    %Guard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    %StackGuardSlotValue = load volatile ptr, ptr %StackGuardSlot, align 8
    %SSPCheck = icmp eq ptr %Guard, %StackGuardSlotValue
    br i1 %SSPCheck, label %SP_return, label %CallStackCheckFailBlk, !prof !{!"branch_weights", i32 1048575, i32 1}
  
  SP_return:
    ret i32 %r
  
  CallStackCheckFailBlk:
    call void @__stack_chk_fail() noreturn nounwind
    unreachable
  }
  define i32 @scalar(i32 %x) sspstrong {
  entry:
    %s = alloca i32, align 4
    store volatile i32 %x, ptr %s, align 4
    %v = load volatile i32, ptr %s, align 4
    ret i32 %v
  }
  define void @address_taken() sspstrong {
  entry:
    %StackGuardSlot = alloca ptr, align 8
    %StackGuard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    call void @llvm.stackprotector(ptr %StackGuard, ptr %StackGuardSlot)
    %s = alloca i32, align 4
    call void @use(ptr %s)
    %Guard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    %StackGuardSlotValue = load volatile ptr, ptr %StackGuardSlot, align 8
    %SSPCheck = icmp eq ptr %Guard, %StackGuardSlotValue
    br i1 %SSPCheck, label %SP_return, label %CallStackCheckFailBlk, !prof !{!"branch_weights", i32 1048575, i32 1}
  
  SP_return:
    ret void
  
  CallStackCheckFailBlk:
    call void @__stack_chk_fail() noreturn nounwind
    unreachable
  }
  define void @ssp_small() ssp "stack-protector-buffer-size"="8" {
  entry:
    %buf = alloca [7 x i8], align 1
    call void @use(ptr %buf)
    ret void
  }
  define void @ssp_large() ssp "stack-protector-buffer-size"="8" {
  entry:
    %StackGuardSlot = alloca ptr, align 8
    %StackGuard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    call void @llvm.stackprotector(ptr %StackGuard, ptr %StackGuardSlot)
    %buf = alloca [8 x i8], align 1
    call void @use(ptr %buf)
    %Guard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    %StackGuardSlotValue = load volatile ptr, ptr %StackGuardSlot, align 8
    %SSPCheck = icmp eq ptr %Guard, %StackGuardSlotValue
    br i1 %SSPCheck, label %SP_return, label %CallStackCheckFailBlk, !prof !{!"branch_weights", i32 1048575, i32 1}
  
  SP_return:
    ret void
  
  CallStackCheckFailBlk:
    call void @__stack_chk_fail() noreturn nounwind
    unreachable
  }
  define void @ssp_ints() ssp {
  entry:
    %buf = alloca [8 x i32], align 4
    call void @use(ptr %buf)
    ret void
  }
  define i32 @required(i32 %x) sspreq {
  entry:
    %StackGuardSlot = alloca ptr, align 8
    %StackGuard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    call void @llvm.stackprotector(ptr %StackGuard, ptr %StackGuardSlot)
    %Guard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    %StackGuardSlotValue = load volatile ptr, ptr %StackGuardSlot, align 8
    %SSPCheck = icmp eq ptr %Guard, %StackGuardSlotValue
    br i1 %SSPCheck, label %SP_return, label %CallStackCheckFailBlk, !prof !{!"branch_weights", i32 1048575, i32 1}
  
  SP_return:
    ret i32 %x
  
  CallStackCheckFailBlk:
    call void @__stack_chk_fail() noreturn nounwind
    unreachable
  }
  define void @tail(i1 %c) sspstrong {
  entry:
    %StackGuardSlot = alloca ptr, align 8
    %StackGuard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    call void @llvm.stackprotector(ptr %StackGuard, ptr %StackGuardSlot)
    %buf = alloca [4 x i32], align 16
    call void @use(ptr %buf)
    br i1 %c, label %then, label %else
  
  then:
    %Guard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    %StackGuardSlotValue = load volatile ptr, ptr %StackGuardSlot, align 8
    %SSPCheck = icmp eq ptr %Guard, %StackGuardSlotValue
    br i1 %SSPCheck, label %SP_return, label %CallStackCheckFailBlk, !prof !{!"branch_weights", i32 1048575, i32 1}
  
  SP_return:
    tail call void @use(ptr null)
    ret void
  
  else:
    %Guard1 = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    %StackGuardSlotValue1 = load volatile ptr, ptr %StackGuardSlot, align 8
    %SSPCheck1 = icmp eq ptr %Guard1, %StackGuardSlotValue1
    br i1 %SSPCheck1, label %SP_return1, label %CallStackCheckFailBlk, !prof !{!"branch_weights", i32 1048575, i32 1}
  
  SP_return1:
    ret void
  
  CallStackCheckFailBlk:
    call void @__stack_chk_fail() noreturn nounwind
    unreachable
  }
  define void @throws() sspstrong {
  entry:
    %StackGuardSlot = alloca ptr, align 8
    %StackGuard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    call void @llvm.stackprotector(ptr %StackGuard, ptr %StackGuardSlot)
    %buf = alloca [4 x i32], align 16
    call void @use(ptr %buf)
    %Guard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257)), align 8
    %StackGuardSlotValue = load volatile ptr, ptr %StackGuardSlot, align 8
    %SSPCheck = icmp eq ptr %Guard, %StackGuardSlotValue
    br i1 %SSPCheck, label %SP_return, label %CallStackCheckFailBlk, !prof !{!"branch_weights", i32 1048575, i32 1}
  
  SP_return:
    call void @throw()
    unreachable
  
  CallStackCheckFailBlk:
    call void @__stack_chk_fail() noreturn nounwind
    unreachable
  }

  $ cg_test.py ${TESTDIR}/stack_protector.ll | sed -n '/^array:/,/^\.Lfunc_end/p;/^tail:/,/^\.Lfunc_end/p'
  array:
  \t.cfi_startproc (esc)
  \tsubq\t$40, %rsp (esc)
  \t.cfi_def_cfa_offset 48 (esc)
  \tmovq\t%fs:40, %rax (esc)
  \tmovq\t%rax, 32(%rsp) (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tleaq\t16(%rsp), %rdi (esc)
  \tcallq\tuse@PLT (esc)
  \tleaq\t8(%rsp), %rdi (esc)
  \tcallq\tuse@PLT (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovzbl\t16(%rsp,%rax), %eax (esc)
  \tmovq\t%fs:40, %rcx (esc)
  \tcmpq\t32(%rsp), %rcx (esc)
  \tjne\t.LBB0_2 (esc)
  \taddq\t$40, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB0_2:
  \t.cfi_def_cfa_offset 48 (esc)
  \tcallq\t__stack_chk_fail@PLT (esc)
  \tud2 (esc)
  .Lfunc_end0:
  tail:
  \t.cfi_startproc (esc)
  \tsubq\t$40, %rsp (esc)
  \t.cfi_def_cfa_offset 48 (esc)
  \tmovq\t%fs:40, %rax (esc)
  \tmovq\t%rax, 32(%rsp) (esc)
  \tmovl\t%edi, (%rsp) (esc)
  \tleaq\t16(%rsp), %rdi (esc)
  \tcallq\tuse@PLT (esc)
  \ttestb\t$1, (%rsp) (esc)
  \tjne\t.LBB7_3 (esc)
  \tmovq\t%fs:40, %rax (esc)
  \tcmpq\t32(%rsp), %rax (esc)
  \tjne\t.LBB7_5 (esc)
  \taddq\t$40, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB7_3:
  \t.cfi_def_cfa_offset 48 (esc)
  \tmovq\t%fs:40, %rax (esc)
  \tcmpq\t32(%rsp), %rax (esc)
  \tjne\t.LBB7_5 (esc)
  \txorl\t%edi, %edi (esc)
  \tcallq\tuse@PLT (esc)
  \taddq\t$40, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB7_5:
  \t.cfi_def_cfa_offset 48 (esc)
  \tcallq\t__stack_chk_fail@PLT (esc)
  \tud2 (esc)
  .Lfunc_end7:

  $ cg_test.py ${TESTDIR}/stack_protector_check.ll > check.s
  $ cc -w check.s -o check
  $ ./check; echo $?
  returned
  0
  $ ulimit -c 0; bash -c './check overflow; echo $?' 2>/dev/null
  134
