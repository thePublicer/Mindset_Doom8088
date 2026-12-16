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
; Column drawing and buffer copying for the Mindset, for Open Watcom's
; assembler. VIEWWINDOWWIDTH must be defined: 30, 60 or 120.
;
; The columns are drawn with unrolled code, one block per screen row, so the
; row's offset is in the instruction and even and odd rows can differ: they
; swap the two colors of a dither pair, which makes a checkerboard.
; Drawing starts by calling the block of the first row. It ends with a RET
; that's put in the block after the last row, and taken out afterwards.
;

.186

SCREENPITCH		equ 120		; bytes per row of the back buffer
VRAMPITCH		equ 160		; bytes per row of the frame buffer
VIEWHEIGHT		equ 128
CENTERY			equ VIEWHEIGHT / 2

if VIEWWINDOWWIDTH eq 30
COLSHIFT equ 2				; 4 bytes, 8 pixels per column
elseif VIEWWINDOWWIDTH eq 60
COLSHIFT equ 1				; 2 bytes, 4 pixels per column
elseif VIEWWINDOWWIDTH eq 120
COLSHIFT equ 0				; 1 byte, 2 pixels per column
else
.err
endif

OPCODE_RET		equ 0c3h
OPCODE_MOV_R8	equ 08ah	; mov bl, dh
if COLSHIFT eq 0
OPCODE_FLAT		equ 088h	; mov [], r8
else
OPCODE_FLAT		equ 089h	; mov [], r16
endif

; draw_column_vars_t
DC_X			equ 0
DC_YL			equ 2
DC_YH			equ 4
DC_FRACSTEP		equ 6
DC_TEXTUREMID	equ 8
DC_SOURCE		equ 12
DC_COLORMAP		equ 16

DGROUP group _DATA
_DATA segment word public 'DATA'
	extrn _screenSegment:word
	extrn _vramSegment:word
_DATA ends

IVMINDA_TEXT segment word public 'CODE'
	assume cs:IVMINDA_TEXT, ds:DGROUP, ss:DGROUP


; one label per row, for the tables
blocklabel macro name, n
name&n label near
endm

blockaddress macro name, n
	dw offset name&n
endm


; es = back buffer, bp = column, ds:si = source, ss:di = color map,
; dx = frac, cx = fracstep, bh = 0
texrow macro n
	blocklabel tex, %n
	mov bl, dh				; bl = hi byte of frac
	shr bl, 1				; 0 <= bl <= 127
	mov bl, [bx+si]			; bl = source[bl]
if n and 1
	mov al, ss:[bx+di+256]	; the same colors, swapped
else
	mov al, ss:[bx+di]
endif
if COLSHIFT eq 0
	mov es:[bp+n*SCREENPITCH], al
else
	mov ah, al
	mov es:[bp+n*SCREENPITCH], ax
if COLSHIFT eq 2
	mov es:[bp+n*SCREENPITCH+2], ax
endif
endif
	add dx, cx
endm

textured label near
row = 0
rept VIEWHEIGHT
	texrow %row
row = row + 1
endm
	blocklabel tex, %row
	ret
	even

textable label word
row = 0
rept VIEWHEIGHT + 1
	blockaddress tex, %row
row = row + 1
endm


; ds = back buffer, di = column, ax = colors, cx = colors for odd rows
flatrow macro n
	blocklabel flat, %n
if n and 1
if COLSHIFT eq 0
	mov [di+n*SCREENPITCH], cl
else
	mov [di+n*SCREENPITCH], cx
if COLSHIFT eq 2
	mov [di+n*SCREENPITCH+2], cx
endif
endif
else
if COLSHIFT eq 0
	mov [di+n*SCREENPITCH], al
else
	mov [di+n*SCREENPITCH], ax
if COLSHIFT eq 2
	mov [di+n*SCREENPITCH+2], ax
endif
endif
endif
endm

	assume ds:nothing
row = 0
rept VIEWHEIGHT
	flatrow %row
row = row + 1
endm
	blocklabel flat, %row
	ret
	even
	assume ds:DGROUP

flattable label word
row = 0
rept VIEWHEIGHT + 1
	blockaddress flat, %row
row = row + 1
endm


; void R_DrawColumnSprite(const draw_column_vars_t *dcvars)
;
; input:
;   ax = dcvars

	public R_DrawColumnSprite_
	public R_DrawColumnWall_
R_DrawColumnWall_ label far
R_DrawColumnSprite_ proc far
	push bx
	mov bx, ax
	mov ax, [bx+DC_YL]
	push cx
	mov cx, [bx+DC_YH]
	cmp cx, ax
	jl tex_nothing

	push dx
	push si
	push di
	push bp
	push es

	; put a RET after the last row
	mov si, cx
	shl si, 1
	mov si, cs:[si+textable+2]
	mov byte ptr cs:[si], OPCODE_RET
	push si

	mov di, ax
	shl di, 1
	push word ptr cs:[di+textable]

	; frac = (texturemid >> COLEXTRABITS) + (yl - CENTERY) * fracstep
	sub ax, CENTERY
	mov cx, [bx+DC_FRACSTEP]
	mul cx
	mov dx, [bx+DC_TEXTUREMID]
	mov bp, [bx+DC_TEXTUREMID+2]
	shl dx, 1
	rcl bp, 1
	mov dl, dh
	xchg ax, bp
	mov dh, al
	add dx, bp

	mov bp, [bx+DC_X]
if COLSHIFT
	shl bp, COLSHIFT
endif
	mov di, [bx+DC_COLORMAP]
	mov es, _screenSegment
	lds si, dword ptr [bx+DC_SOURCE]
	pop ax
	xor bx, bx
	call ax

	push ss
	pop ds
	pop si
	mov byte ptr cs:[si], OPCODE_MOV_R8

	pop es
	pop bp
	pop di
	pop si
	pop dx
tex_nothing:
	pop cx
	pop bx
	ret
R_DrawColumnSprite_ endp


; void R_DrawColumnFlat(uint8_t color, const draw_column_vars_t *dcvars)
;
; input:
;   al = color
;   dx = dcvars

	public R_DrawColumnFlat_
R_DrawColumnFlat_ proc far
	push bx
	mov bx, dx
	push cx
	mov cx, [bx+DC_YH]
	mov dx, [bx+DC_YL]
	cmp cx, dx
	jl flat_nothing

	push si
	push di

	mov si, cx
	shl si, 1
	mov si, cs:[si+flattable+2]
	mov byte ptr cs:[si], OPCODE_RET

	mov ah, al
	mov cx, ax
	rol cx, 4

	mov di, [bx+DC_X]
if COLSHIFT
	shl di, COLSHIFT
endif
	mov bx, dx
	shl bx, 1
	mov ds, _screenSegment
	call word ptr cs:[bx+flattable]

	push ss
	pop ds
	mov byte ptr cs:[si], OPCODE_FLAT

	pop di
	pop si
flat_nothing:
	pop cx
	pop bx
	ret
R_DrawColumnFlat_ endp


; void I_CopyToScreen(uint16_t dest, uint16_t rows)
; Copies the first rows of the back buffer to the frame buffer.
;
; input:
;   ax = offset of the first row in the frame buffer
;   dx = number of rows

	public I_CopyToScreen_
I_CopyToScreen_ proc far
	push cx
	push si
	push di
	push es

	mov di, ax
	xor si, si
	mov es, _vramSegment
	mov ds, _screenSegment
	cld
copy_row:
	mov cx, SCREENPITCH / 2
	rep movsw
	add di, VRAMPITCH - SCREENPITCH
	dec dx
	jnz copy_row

	push ss
	pop ds
	pop es
	pop di
	pop si
	pop cx
	ret
I_CopyToScreen_ endp



; void V_DrawPost2(uint8_t __far* dest, const byte __far* source, uint16_t masks, uint16_t count, uint16_t oddrow)
; Draws one post of a patch without scaling. The pixels are pairs of colors.
;
; input:
;   es:di = dest
;   dx:si = source
;   bl = mask of the pixel to draw, bh = mask of the pixel to keep
;   cx = count, at least 1
;   ax = 1 if the first row is an odd row, 0 if not

	public V_DrawPost2_
V_DrawPost2_ proc far
	push ds
	mov ds, dx
	cld
	shr ax, 1
	jc post_odd

post_even:
	lodsb
	and al, bl
	mov ah, es:[di]
	and ah, bh
	or  al, ah
	stosb
	add di, SCREENPITCH - 1
	dec cx
	jz post_end

post_odd:
	lodsb
	ror al, 4				; swap the colors
	and al, bl
	mov ah, es:[di]
	and ah, bh
	or  al, ah
	stosb
	add di, SCREENPITCH - 1
	dec cx
	jnz post_even

post_end:
	pop ds
	ret
V_DrawPost2_ endp

IVMINDA_TEXT ends
	end
