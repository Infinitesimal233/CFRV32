	.file	"t6.c"
	.option nopic
	.attribute arch, "rv32i2p1"
	.attribute unaligned_access, 0
	.attribute stack_align, 16
	.text
	.align	2
	.globl	main
	.type	main, @function
main:
	addi	sp,sp,-112
	sw	ra,108(sp)
	sw	s0,104(sp)
	addi	s0,sp,112
	lui	a5,%hi(.LC0)
	addi	a4,a5,%lo(.LC0)
	addi	a5,s0,-100
	mv	a3,a4
	li	a4,80
	mv	a2,a4
	mv	a1,a3
	mv	a0,a5
	call	memcpy
	li	a5,20
	sw	a5,-20(s0)
	lw	a5,-20(s0)
	addi	a4,a5,-1
	addi	a5,s0,-100
	mv	a2,a4
	li	a1,0
	mv	a0,a5
	call	mergeSort
	nop
	lw	ra,108(sp)
	lw	s0,104(sp)
	addi	sp,sp,112
	jr	ra
	.size	main, .-main
	.ident	"GCC: (g2ee5e430018-dirty) 12.2.0"
	.text
	.align	2
	.globl	memcpy
	.type	memcpy, @function
memcpy:
	addi	sp,sp,-48
	sw	s0,44(sp)
	addi	s0,sp,48
	sw	a0,-36(s0)
	sw	a1,-40(s0)
	sw	a2,-44(s0)
	lw	a5,-36(s0)
	sw	a5,-24(s0)
	lw	a5,-40(s0)
	sw	a5,-28(s0)
	sw	zero,-20(s0)
	j	.L2
.L3:
	lw	a4,-28(s0)
	lw	a5,-20(s0)
	add	a4,a4,a5
	lw	a3,-24(s0)
	lw	a5,-20(s0)
	add	a5,a3,a5
	lbu	a4,0(a4)
	sb	a4,0(a5)
	lw	a5,-20(s0)
	addi	a5,a5,1
	sw	a5,-20(s0)
.L2:
	lw	a4,-20(s0)
	lw	a5,-44(s0)
	bltu	a4,a5,.L3
	lw	a5,-36(s0)
	mv	a0,a5
	lw	s0,44(sp)
	addi	sp,sp,48
	jr	ra
	.size	memcpy, .-memcpy
	.align	2
	.globl	merge
	.type	merge, @function
merge:
	addi	sp,sp,-224
	sw	s0,220(sp)
	addi	s0,sp,224
	sw	a0,-212(s0)
	sw	a1,-216(s0)
	sw	a2,-220(s0)
	sw	a3,-224(s0)
	lw	a4,-220(s0)
	lw	a5,-216(s0)
	sub	a5,a4,a5
	addi	a5,a5,1
	sw	a5,-32(s0)
	lw	a4,-224(s0)
	lw	a5,-220(s0)
	sub	a5,a4,a5
	sw	a5,-36(s0)
	sw	zero,-20(s0)
	j	.L6
.L7:
	lw	a4,-216(s0)
	lw	a5,-20(s0)
	add	a5,a4,a5
	slli	a5,a5,2
	lw	a4,-212(s0)
	add	a5,a4,a5
	lw	a4,0(a5)
	lw	a5,-20(s0)
	slli	a5,a5,2
	addi	a5,a5,-16
	add	a5,a5,s0
	sw	a4,-100(a5)
	lw	a5,-20(s0)
	addi	a5,a5,1
	sw	a5,-20(s0)
.L6:
	lw	a4,-20(s0)
	lw	a5,-32(s0)
	blt	a4,a5,.L7
	sw	zero,-24(s0)
	j	.L8
.L9:
	lw	a5,-220(s0)
	addi	a4,a5,1
	lw	a5,-24(s0)
	add	a5,a4,a5
	slli	a5,a5,2
	lw	a4,-212(s0)
	add	a5,a4,a5
	lw	a4,0(a5)
	lw	a5,-24(s0)
	slli	a5,a5,2
	addi	a5,a5,-16
	add	a5,a5,s0
	sw	a4,-180(a5)
	lw	a5,-24(s0)
	addi	a5,a5,1
	sw	a5,-24(s0)
.L8:
	lw	a4,-24(s0)
	lw	a5,-36(s0)
	blt	a4,a5,.L9
	sw	zero,-20(s0)
	sw	zero,-24(s0)
	lw	a5,-216(s0)
	sw	a5,-28(s0)
	j	.L10
.L13:
	lw	a5,-20(s0)
	slli	a5,a5,2
	addi	a5,a5,-16
	add	a5,a5,s0
	lw	a4,-100(a5)
	lw	a5,-24(s0)
	slli	a5,a5,2
	addi	a5,a5,-16
	add	a5,a5,s0
	lw	a5,-180(a5)
	bgt	a4,a5,.L11
	lw	a5,-20(s0)
	addi	a4,a5,1
	sw	a4,-20(s0)
	lw	a4,-28(s0)
	addi	a3,a4,1
	sw	a3,-28(s0)
	slli	a4,a4,2
	lw	a3,-212(s0)
	add	a4,a3,a4
	slli	a5,a5,2
	addi	a5,a5,-16
	add	a5,a5,s0
	lw	a5,-100(a5)
	sw	a5,0(a4)
	j	.L10
.L11:
	lw	a5,-24(s0)
	addi	a4,a5,1
	sw	a4,-24(s0)
	lw	a4,-28(s0)
	addi	a3,a4,1
	sw	a3,-28(s0)
	slli	a4,a4,2
	lw	a3,-212(s0)
	add	a4,a3,a4
	slli	a5,a5,2
	addi	a5,a5,-16
	add	a5,a5,s0
	lw	a5,-180(a5)
	sw	a5,0(a4)
.L10:
	lw	a4,-20(s0)
	lw	a5,-32(s0)
	bge	a4,a5,.L14
	lw	a4,-24(s0)
	lw	a5,-36(s0)
	blt	a4,a5,.L13
	j	.L14
.L15:
	lw	a5,-20(s0)
	addi	a4,a5,1
	sw	a4,-20(s0)
	lw	a4,-28(s0)
	addi	a3,a4,1
	sw	a3,-28(s0)
	slli	a4,a4,2
	lw	a3,-212(s0)
	add	a4,a3,a4
	slli	a5,a5,2
	addi	a5,a5,-16
	add	a5,a5,s0
	lw	a5,-100(a5)
	sw	a5,0(a4)
.L14:
	lw	a4,-20(s0)
	lw	a5,-32(s0)
	blt	a4,a5,.L15
	j	.L16
.L17:
	lw	a5,-24(s0)
	addi	a4,a5,1
	sw	a4,-24(s0)
	lw	a4,-28(s0)
	addi	a3,a4,1
	sw	a3,-28(s0)
	slli	a4,a4,2
	lw	a3,-212(s0)
	add	a4,a3,a4
	slli	a5,a5,2
	addi	a5,a5,-16
	add	a5,a5,s0
	lw	a5,-180(a5)
	sw	a5,0(a4)
.L16:
	lw	a4,-24(s0)
	lw	a5,-36(s0)
	blt	a4,a5,.L17
	nop
	nop
	lw	s0,220(sp)
	addi	sp,sp,224
	jr	ra
	.size	merge, .-merge
	.align	2
	.globl	mergeSort
	.type	mergeSort, @function
mergeSort:
	addi	sp,sp,-48
	sw	ra,44(sp)
	sw	s0,40(sp)
	addi	s0,sp,48
	sw	a0,-36(s0)
	sw	a1,-40(s0)
	sw	a2,-44(s0)
	lw	a4,-40(s0)
	lw	a5,-44(s0)
	bge	a4,a5,.L20
	lw	a4,-44(s0)
	lw	a5,-40(s0)
	sub	a5,a4,a5
	srli	a4,a5,31
	add	a5,a4,a5
	srai	a5,a5,1
	mv	a4,a5
	lw	a5,-40(s0)
	add	a5,a5,a4
	sw	a5,-20(s0)
	lw	a2,-20(s0)
	lw	a1,-40(s0)
	lw	a0,-36(s0)
	call	mergeSort
	lw	a5,-20(s0)
	addi	a5,a5,1
	lw	a2,-44(s0)
	mv	a1,a5
	lw	a0,-36(s0)
	call	mergeSort
	lw	a3,-44(s0)
	lw	a2,-20(s0)
	lw	a1,-40(s0)
	lw	a0,-36(s0)
	call	merge
.L20:
	nop
	lw	ra,44(sp)
	lw	s0,40(sp)
	addi	sp,sp,48
	jr	ra
	.size	mergeSort, .-mergeSort
	.section	.rodata
	.align	2
.LC0:
	.word	64
	.word	34
	.word	25
	.word	12
	.word	22
	.word	11
	.word	90
	.word	45
	.word	78
	.word	33
	.word	19
	.word	87
	.word	56
	.word	23
	.word	41
	.word	67
	.word	29
	.word	81
	.word	14
	.word	50

