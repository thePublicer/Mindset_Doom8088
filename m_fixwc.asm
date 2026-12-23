;
; Copyright (C) 2023-2026 Frenkel Smeijers
;
; This program is free software; you can redistribute it and/or
; modify it under the terms of the GNU General Public License
; as published by the Free Software Foundation; either version 2
; of the License, or (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License
; along with this program. If not, see <https://www.gnu.org/licenses/>.
;
; m_fixed.asm for Open Watcom: the same routines with Watcom's register
; calling convention.
;

.186

MFIXWC_TEXT segment word public 'CODE'
	assume cs:MFIXWC_TEXT


; Based on https://github.com/sqpat/RealDOOM/blob/master/math.asm
;
; input:
;   dx:ax = a
;   cx:bx = b
;
; output:
;   dx:ax

	public FixedMul_
FixedMul_ proc far
	push si

	mov si, dx

	jcxz bhw_zero

	; ax = alw, bx = blw, cx = bhw, dx = ahw, si = ahw
	push ax
	mul bx
	push dx
	mov ax, si
	mul cx
	xchg ax, si
	cwd
	and dx, bx
	sub si, dx
	mul bx
	pop bx
	add bx, ax
	adc si, dx
	mov ax, cx
	cwd
	pop cx
	and dx, cx
	sub si, dx
	mul cx
	add ax, bx
	adc dx, si

	pop si
	ret

bhw_zero:
	; ax = alw, bx = blw, cx = 0, dx = ahw, si = ahw
	mul bx
	mov cx, dx
	mov ax, si
	cwd
	and dx, bx
	xor si, si
	sub si, dx
	mul bx
	add ax, cx
	adc dx, si

	pop si
	ret
FixedMul_ endp


; input:
;   dx:ax = a
;   cx:bx = b, cx = 0000h or cx = ffffh
;
; output:
;   dx:ax

	public FixedMulAngle_
FixedMulAngle_ proc far
	push si
	push di

	; di:si = b < 0 ? a : 0
	mov si, cx
	and si, ax
	mov di, cx
	and di, dx

	mov cx, dx
	mul bx
	xchg dx, cx				; cx = hi(alw * blw)
	mov ax, dx
	cwd
	and dx, bx
	add di, dx				; correction for a negative ahw
	mul bx
	add ax, cx
	adc dx, 0

	sub ax, si
	sbb dx, di

	pop di
	pop si
	ret
FixedMulAngle_ endp


; input:
;   dx:ax = a
;   bx    = blw
;
; output:
;   dx:ax

	public FixedMul3216_
FixedMul3216_ proc far
	push cx
	push si

	mov cx, dx
	mul bx
	xchg dx, cx				; cx = hi(alw * blw)
	mov ax, dx
	cwd
	and dx, bx
	mov si, dx				; correction for a negative ahw
	mul bx
	add ax, cx
	adc dx, 0
	sub dx, si

	pop si
	pop cx
	ret
FixedMul3216_ endp


; Divide FFFFFFFFh by a 32-bit number.
; Based on https://github.com/FDOS/kernel/blob/master/kernel/ludivmul.inc
;
; input:
;   dx:ax = divisor
;
; output:
;   dx:ax = quotient of division of FFFFFFFFh by divisor

	public FixedReciprocal_
FixedReciprocal_ proc far
	test dx, dx				; divisor > 2^16-1 ?
	jnz big_divisor
	jmp FixedReciprocalSmall_

big_divisor:
	push cs
	call near ptr FixedReciprocalBig_
	xor dx, dx
	ret
FixedReciprocal_ endp


; Divide FFFFFFFFh by a 16-bit number.
;
; input:
;   ax = divisor
;
; output:
;   dx:ax = quotient of division of FFFFFFFFh by divisor

	public FixedReciprocalSmall_
FixedReciprocalSmall_ proc far
	push bx
	push cx
	xchg bx, ax				; bx = divisor
	mov ax, 0ffffh
	mov cx, ax
	xor dx, dx
	div bx					; quotient-hi in ax
	xchg ax, cx				; cx = quotient-hi, ax = FFFFh
	div bx					; ax = quotient-lo
	mov dx, cx				; dx = quotient-hi
	pop cx
	pop bx
	ret
FixedReciprocalSmall_ endp


; Divide FFFFFFFFh by a 32-bit number.
;
; input:
;   dx:ax = divisor, dx != 0
;
; output:
;   ax = quotient of division of FFFFFFFFh by divisor

	public FixedReciprocalBig_
FixedReciprocalBig_ proc far
	push bx
	push cx
	push dx
	push si
	push di

	xchg bx, ax				; bx = divisor-lo
	mov cx, dx				; cx = divisor-hi
	mov ax, 0ffffh
	mov dx, ax

	mov si, bx				; divisor now in
	mov di, cx				;  di:si and cx:bx
	test ch, ch
	jz shift_loop
	mov dl, dh				; at least 8 bits, so do those at once
	xor dh, dh
	mov bl, bh
	mov bh, cl
	mov cl, ch
	xor ch, ch
shift_loop:
	shr dx, 1				; shift both dividend = FFFFFFFFh
	shr cx, 1				;  and divisor
	rcr bx, 1				;   right by 1 bit
	jnz shift_loop			;    loop if cx non-zero (rcr does not touch ZF)
	div bx					; compute quotient FFFFh:FFFFh>>x / cx:bx>>x
	mov cx, ax				; save quotient
	mul di					; quotient * divisor hi-word (low only)
	not ax					; dividend high - divisor high * quotient
	mov bx, ax				; save dividend high
	mov ax, cx
	mul si					; quotient * divisor lo-word
	mov ax, cx				; get quotient
	sub bx, dx				; subtract (divisor-lo * quot.)-hi from dividend-hi
	sbb dx, dx				; 0 if remainder > 0, else FFFFh
	add ax, dx				; correct quotient if necessary

	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret
FixedReciprocalBig_ endp

MFIXWC_TEXT ends
	end
