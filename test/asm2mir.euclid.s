	.file	"euclid.ll"
	.text
	.globl	gcd                             # -- Begin function gcd
	.p2align	4
	.type	gcd,@function
gcd:                                    # @gcd
	.cfi_startproc
# %bb.0:                                # %entry
	movl	%edi, %eax
	testl	%esi, %esi
	je	.LBB0_3
	.p2align	4
.LBB0_2:                                # %body
                                        # =>This Inner Loop Header: Depth=1
	cltd
	idivl	%esi
	movl	%esi, %eax
	movl	%edx, %esi
	testl	%esi, %esi
	jne	.LBB0_2
.LBB0_3:                                # %exit
	retq
.Lfunc_end0:
	.size	gcd, .Lfunc_end0-gcd
	.cfi_endproc
                                        # -- End function
	.section	".note.GNU-stack","",@progbits
