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
; The slowest parts of the game logic for the Mindset, for Open Watcom's
; assembler: running the thinkers, finding the subsector of a point, collision
; detection and line of sight.
;
; These give exactly the same results as the C code, else demos go out of sync.
; Lines and nodes have integer coordinates. So instead of comparing 32 bit
; numbers with them, the other number is rounded up or down to an integer:
;   x >  n << 16  is  ceil(x)  >  n
;   x >= n << 16  is  floor(x) >= n
;

.186

; offsets in a vector of bounds, in words
BOXTOP			equ 0
BOXBOTTOM		equ 1
BOXLEFT			equ 2
BOXRIGHT		equ 3

; thinker_t
TH_NEXT			equ 4
TH_FUNCTION		equ 8

; mobj_t
MOBJ_X			equ 12
MOBJ_Y			equ 16
MOBJ_Z			equ 20
MOBJ_BNEXT		equ 40
MOBJ_FLOORZ		equ 52
MOBJ_RADIUS		equ 64
MOBJ_MOMX		equ 72
MOBJ_MOMY		equ 76
MOBJ_MOMZ		equ 80
MOBJ_TICS		equ 86
MOBJ_STATE		equ 88
MOBJ_FLAGS		equ 90

MF_SPECIAL		equ 1
MF_SOLID		equ 2
MF_SHOOTABLE	equ 4
MF_COUNTKILL_HIGH equ 40h	; high word of MF_COUNTKILL

; state_t
STATE_NEXTSTATE	equ 9

; line_t
LINE_X1			equ 0
LINE_Y1			equ 2
LINE_X2			equ 4
LINE_Y2			equ 6
LINE_DX			equ 8
LINE_DY			equ 10
LINE_BBOX		equ 16
LINE_SLOPETYPE	equ 27
LINE_VALIDCOUNT	equ 28
LINE_SIZE		equ 36

ST_POSITIVE		equ 2

; mapnode_t
NODE_X			equ 0
NODE_Y			equ 2
NODE_DX			equ 4
NODE_DY			equ 6
NODE_CHILDREN	equ 24
NODE_SIZE		equ 28

; subsector_t
SUB_NUMLINES	equ 4
SUB_FIRSTLINE	equ 6
SUB_SHIFT		equ 3

; seg_t
SEG_LINENUM		equ 14
SEG_SIZE		equ 18

; los_t
LOS_T2			equ 4
LOS_START		equ 12
LOS_DX			equ 20
LOS_DY			equ 24
LOS_BBOX		equ 36

MAPBTOFRAC		equ 7
MAXRADIUS		equ 32


DGROUP group _DATA
_DATA segment word public 'DATA'
	; p_setup.c
	extrn __g_bmapwidth:word
	extrn __g_bmapheight:word
	extrn __g_bmaporgx:word
	extrn __g_bmaporgy:word
	extrn __g_blockmap:word
	extrn __g_blockmaplump:word
	extrn __g_blocklinks:word
	extrn __g_lines:word
	extrn __g_segs:word
	extrn __g_subsectors:word

	; r_draw.c
	extrn _nodes:word
	extrn _numnodes:word
	extrn _validcount:word

	; p_map.c
	extrn __g_tmbbox:word
	extrn _tmthing:word
	extrn _tmx:word
	extrn _tmy:word

	; p_sight.c
	extrn _los:word

	; p_tick.c
	extrn __g_thinkerclasscap:word

	; g_game.c
	extrn __g_respawnmonsters:byte

; the last call of R_PointInSubsector
prevx			dw 0, 0
prevy			dw 0, 0
prevr			dw 0, 0

; The lines that crossed _g_tmbbox the last time. When something moves, they're
; needed for collision detection, and then again for the list of sectors.
MAXBOXLINES		equ 16
	public _boxlines_count
_boxlines_count	dw -1		; -1 if they're unknown
boxlines_box	dw 8 dup (?)
boxlines		dw MAXBOXLINES dup (?)	; offsets

; for P_CrossBSPNode, the rounded values of los
sight_box		dw ?, ?, ?, ?
sight_x			dw ?
sight_y			dw ?
sight_seg		dw ?
sight_count		dw ?
sight_axis		db ?		; is the trace horizontal or vertical?
				db ?
_DATA ends

	extrn P_MobjThinker_:far
	extrn P_MobjBrainlessThinker_:far
	extrn P_SetMobjState_:far
	extrn P_IsLineCrossingTrace_:far
	extrn P_CrossSightLine_:far

PMINDA_TEXT segment word public 'CODE'
	assume cs:PMINDA_TEXT, ds:DGROUP, ss:DGROUP


;
; Multiplies a signed 24 bit number with a signed 16 bit number, and keeps the
; low 32 bits of the result.
;
; input:
;   ax = low 16 bits of a
;   cx = a >> 16
;   bx = b
;
; output:
;   dx:ax, changes cx, si and di
;
mul2416 macro
	local positive, large, done
	mov si, ax
	mul bx
	test bx, bx
	jns positive
	sub dx, si
positive:
	jcxz done
	inc cx
	jnz large
	sub dx, bx				; -1
	jmp short done
large:
	dec cx
	mov si, ax
	mov di, dx
	mov ax, cx
	imul bx
	add ax, di
	mov dx, ax
	mov ax, si
done:
endm


;
; At which side of a line is a point?
;
; input:
;   si = x >> 16, relative to the line
;   di = y >> 16, relative to the line
;   al = (x >> 8) & 255
;   ah = (y >> 8) & 255
;   cx = dx of the line
;   dx = dy of the line
;
; output:
;   the flags for jge: is (y >> 8) * dx >= (x >> 8) * dy?
;   changes ax, bx, cx, dx, si, di
;
crossproduct proc near
	push cx
	push di
	push ax

	mov bx, dx
	mov cx, si
	mov ah, cl
	sar cx, 8
	mul2416

	pop cx					; ch = (y >> 8) & 255
	pop di
	pop bx
	push dx
	push ax

	mov ax, di
	mov ah, al
	mov al, ch
	mov cx, di
	sar cx, 8
	mul2416

	pop cx
	sub ax, cx
	pop cx
	sbb dx, cx
	ret
crossproduct endp


;
; int16_t P_PointOnDivlineSide(fixed_t x, fixed_t y, const divline_t *line)
;
; input:
;   dx:ax = x
;   cx:bx = y
;   on the stack: line
;
; output:
;   ax = 0 (front) or 1 (back)
;
DL_X			equ 0
DL_Y			equ 4
DL_DX			equ 8
DL_DY			equ 12

	public P_PointOnDivlineSide_
P_PointOnDivlineSide_ proc far
	push bp
	mov bp, sp
	push si
	push di
	mov si, [bp+6]

	; dx:ax and cx:bx are relative to the line
	sub ax, [si+DL_X]
	sbb dx, [si+DL_X+2]
	sub bx, [si+DL_Y]
	sbb cx, [si+DL_Y+2]

	mov di, [si+DL_DX]
	or di, [si+DL_DX+2]
	jz pod_vertical
	mov di, [si+DL_DY]
	or di, [si+DL_DY+2]
	jz pod_horizontal

	; Try to quickly decide by looking at sign bits
	mov di, dx
	xor di, [si+DL_DY+2]
	js pod_signsback
	mov di, cx
	xor di, [si+DL_DX+2]
	js pod_front			; dy and x have the same sign, dx and y don't
	jmp short pod_calculate
pod_signsback:
	mov di, cx
	xor di, [si+DL_DX+2]
	jns pod_back

pod_calculate:
	mov al, ah
	mov ah, bh
	mov di, cx
	mov cx, [si+DL_DX+2]
	mov bx, [si+DL_DY+2]
	mov si, dx
	mov dx, bx
	call crossproduct
	jl pod_front
pod_back:
	mov ax, 1
pod_return:
	pop di
	pop si
	pop bp
	ret 2

pod_vertical:
	; x <= 0 ? dy > 0 : dy < 0
	mov bx, [si+DL_DY]
	mov cx, [si+DL_DY+2]
	jmp short pod_compare
pod_horizontal:
	; y <= 0 ? dx < 0 : dx > 0
	mov ax, bx
	mov dx, cx
	xor bx, bx
	xor cx, cx
	sub bx, [si+DL_DX]
	sbb cx, [si+DL_DX+2]

; dx:ax <= 0 ? cx:bx > 0 : cx:bx < 0
pod_compare:
	or bx, cx
	jz pod_front
	test dx, dx
	js pod_negative
	or ax, dx
	jz pod_negative
	test cx, cx
	js pod_back
pod_front:
	xor ax, ax
	jmp pod_return
pod_negative:
	test cx, cx
	jns pod_back
	jmp pod_front
P_PointOnDivlineSide_ endp


;
; subsector_t __far* R_PointInSubsector(fixed_t x, fixed_t y)
;
; input:
;   dx:ax = x
;   cx:bx = y
;
; output:
;   dx:ax
;
PIS_X			equ 2		; [bp-PIS_X] is the high word
PIS_Y			equ 6
PIS_NODES		equ 10

	public R_PointInSubsector_
R_PointInSubsector_ proc far
	cmp ax, prevx
	jne pis_new
	cmp bx, prevy
	jne pis_new
	cmp dx, prevx+2
	jne pis_new
	cmp cx, prevy+2
	jne pis_new
	mov ax, prevr
	mov dx, prevr+2
	ret

pis_new:
	mov prevx, ax
	mov prevx+2, dx
	mov prevy, bx
	mov prevy+2, cx

	push bp
	mov bp, sp
	push dx
	push ax
	push cx
	push bx
	push word ptr _nodes
	push si
	push di

	mov ax, _numnodes
	dec ax
	js pis_trivial			; no nodes, so there's one subsector

	push ds
	mov ds, _nodes+2

pis_loop:
	imul bx, ax, NODE_SIZE
	add bx, [bp-PIS_NODES]
	mov cx, [bx+NODE_DX]
	mov dx, [bx+NODE_DY]
	jcxz pis_vertical
	mov di, [bp-PIS_Y]
	test dx, dx
	jz pis_horizontal
	sub di, [bx+NODE_Y]
	mov si, [bp-PIS_X]
	sub si, [bx+NODE_X]

	; Try to quickly decide by looking at sign bits
	mov ax, dx
	xor ax, si
	mov dx, ax				; the side is dy ^ x < 0
	xor ax, cx
	xor ax, di
	js pis_signs

	mov dx, [bx+NODE_DY]
	mov al, [bp-PIS_X-1]
	mov ah, [bp-PIS_Y-1]
	push bx
	call crossproduct
	pop bx
	jl pis_front

pis_back:
	mov ax, [bx+NODE_CHILDREN+2]
	test ax, ax
	jns pis_loop
	jmp short pis_found

pis_signs:
	test dx, dx
	js pis_back
pis_front:
	mov ax, [bx+NODE_CHILDREN]
	test ax, ax
	jns pis_loop

pis_found:
	pop ds
	and ax, 7fffh
	shl ax, SUB_SHIFT
pis_end:
	add ax, __g_subsectors
	mov dx, __g_subsectors+2
	mov prevr, ax
	mov prevr+2, dx
	pop di
	pop si
	mov sp, bp
	pop bp
	ret

pis_vertical:
	mov ax, [bp-PIS_X]
	cmp ax, [bx+NODE_X]
	jle pis_left
	neg dx
pis_left:
	test dx, dx				; the side is dy > 0 at the left, dy < 0 at the right
	jg pis_back
	jmp pis_front

pis_horizontal:
	cmp di, [bx+NODE_Y]
	jle pis_below
	neg cx
pis_below:
	test cx, cx				; the side is dx < 0 below, dx > 0 above
	jl pis_back
	jmp pis_front

pis_trivial:
	xor ax, ax
	jmp pis_end
R_PointInSubsector_ endp


; ax = floor(a)
floor16 macro a
	mov ax, word ptr a+2
endm

; ax = ceil(a)
ceil16 macro a
	mov ax, word ptr a
	neg ax					; carry if it isn't 0
	mov ax, word ptr a+2
	adc ax, 0
endm

; ax = (_g_tmbbox[side] - origin + radius) >> MAPBLOCKSHIFT
toblock macro side, origin, radius
	mov cx, __g_tmbbox+side*4
	mov ax, __g_tmbbox+side*4+2
	sub cx, origin
	sbb ax, origin+2
if radius
	add ax, radius
endif
	sar ax, MAPBTOFRAC
endm

; Sets the blocks that overlap with _g_tmbbox, limited to the size of the map.
; Jumps to nothing if there are none.
blockrange macro radius, nothing
	local xlok, xhok, ylok, yhok
	toblock BOXLEFT, __g_bmaporgx, -radius
	test ax, ax
	jns xlok
	xor ax, ax
xlok:
	mov [bp-BI_X], ax
	mov bx, ax
	toblock BOXRIGHT, __g_bmaporgx, radius
	cmp ax, __g_bmapwidth
	jl xhok
	mov ax, __g_bmapwidth
	dec ax
xhok:
	sub ax, bx
	jl nothing
	inc ax
	mov [bp-BI_COLUMNS], ax

	toblock BOXBOTTOM, __g_bmaporgy, -radius
	test ax, ax
	jns ylok
	xor ax, ax
ylok:
	mov bx, ax
	toblock BOXTOP, __g_bmaporgy, radius
	cmp ax, __g_bmapheight
	jl yhok
	mov ax, __g_bmapheight
	dec ax
yhok:
	sub ax, bx
	jl nothing
	inc ax
	mov [bp-BI_ROWS], ax

	mov ax, bx
	mul __g_bmapwidth
	add ax, [bp-BI_X]
	mov [bp-BI_X], ax
endm

BI_FUNC			equ 4		; func
BI_X			equ 6		; index of the first block of the column
BI_COLUMNS		equ 8		; number of columns left
BI_ROWS			equ 10		; number of rows
BI_COUNT		equ 12		; number of rows left
BI_BLOCK		equ 14		; offset of the block

BI_LINES		equ 16		; offset of _g_lines
BI_CEILTOP		equ 18
BI_FLOORBOTTOM	equ 20
BI_STRIDE		equ 22		; _g_bmapwidth * 2
BI_HITS			equ 24		; number of lines that cross the box


;
; boolean P_BoxLinesIterator(boolean func(line_t __far*))
;
; Calls func for all the lines that cross _g_tmbbox, until it returns false.
; It's P_BlockLinesIterator for all the blocks that overlap with _g_tmbbox,
; with the functions' checks of the line's bounding box and P_BoxOnLineSide.
;
; input:
;   dx:ax = func
;
; output:
;   al
;
	public P_BoxLinesIterator_
P_BoxLinesIterator_ proc far
	push bp
	mov bp, sp
	push dx
	push ax
	sub sp, BI_HITS-BI_FUNC
	push bx
	push cx
	push si
	push di
	push es

	; is it the same box again?
	mov ax, _boxlines_count
	mov _boxlines_count, -1
	mov [bp-BI_HITS], ax
	push ds
	pop es
	mov si, offset DGROUP:__g_tmbbox
	mov di, offset DGROUP:boxlines_box
	mov cx, 8
	cld
	test ax, ax
	js bli_new
	repe cmpsw
	je bli_again
	mov si, offset DGROUP:__g_tmbbox
	mov di, offset DGROUP:boxlines_box
	mov cx, 8
bli_new:
	rep movsw
	mov word ptr [bp-BI_HITS], 0

	blockrange 0, bli_return_true

	mov ax, __g_bmapwidth
	shl ax, 1
	mov [bp-BI_STRIDE], ax
	mov ax, __g_lines
	mov [bp-BI_LINES], ax
	ceil16 __g_tmbbox+BOXTOP*4
	mov [bp-BI_CEILTOP], ax
	floor16 __g_tmbbox+BOXBOTTOM*4
	mov [bp-BI_FLOORBOTTOM], ax

bli_column:
	mov ax, [bp-BI_ROWS]
	mov [bp-BI_COUNT], ax
	mov ax, [bp-BI_X]
	inc word ptr [bp-BI_X]
	shl ax, 1
	add ax, __g_blockmap
	mov [bp-BI_BLOCK], ax

bli_row:
	mov bx, ax
	mov es, __g_blockmap+2
	mov si, es:[bx]
	shl si, 1
	add si, __g_blockmaplump
	inc si					; skip the 0
	inc si

	call bli_bounds
	mov es, __g_lines+2
	mov ds, __g_blockmaplump+2

bli_line:
	lodsw
	cmp ax, -1
	je bli_endofblock
	imul bx, ax, LINE_SIZE
	add bx, [bp-BI_LINES]
	cmp es:[bx+LINE_VALIDCOUNT], dx
	je bli_line				; line has already been checked
	mov es:[bx+LINE_VALIDCOUNT], dx

	cmp es:[bx+LINE_BBOX+BOXRIGHT*2], di
	jle bli_line
	cmp es:[bx+LINE_BBOX+BOXLEFT*2], cx
	jge bli_line
	mov ax, [bp-BI_CEILTOP]
	cmp es:[bx+LINE_BBOX+BOXBOTTOM*2], ax
	jge bli_line
	mov ax, [bp-BI_FLOORBOTTOM]
	cmp es:[bx+LINE_BBOX+BOXTOP*2], ax
	jle bli_line

	; The box always crosses a horizontal or a vertical line when their bounding
	; boxes overlap. Else check if two corners are at different sides.
	push ds
	push ss
	pop ds
	push si
	mov al, es:[bx+LINE_SLOPETYPE]
	cmp al, ST_POSITIVE
	jb bli_hit
	mov si, offset DGROUP:__g_tmbbox+BOXLEFT*4
	mov di, offset DGROUP:__g_tmbbox+BOXTOP*4
	je bli_positive
	mov si, offset DGROUP:__g_tmbbox+BOXRIGHT*4
bli_positive:
	call bli_side
	push ax
	mov si, offset DGROUP:__g_tmbbox+BOXRIGHT*4
	mov di, offset DGROUP:__g_tmbbox+BOXBOTTOM*4
	cmp byte ptr es:[bx+LINE_SLOPETYPE], ST_POSITIVE
	je bli_positive2
	mov si, offset DGROUP:__g_tmbbox+BOXLEFT*4
bli_positive2:
	call bli_side
	pop cx
	cmp al, cl
	je bli_nohit

bli_hit:
	mov si, [bp-BI_HITS]
	inc word ptr [bp-BI_HITS]
	cmp si, MAXBOXLINES
	jae bli_full
	shl si, 1
	mov [si+boxlines], bx
bli_full:
	mov dx, es
	mov ax, bx
	call dword ptr [bp-BI_FUNC]
	test al, al
	jz bli_return_false

bli_nohit:
	call bli_bounds
	mov es, __g_lines+2
	pop si
	pop ds
	jmp bli_line

bli_endofblock:
	push ss
	pop ds
	mov ax, [bp-BI_BLOCK]
	add ax, [bp-BI_STRIDE]
	mov [bp-BI_BLOCK], ax
	dec word ptr [bp-BI_COUNT]
	jnz bli_row
	dec word ptr [bp-BI_COLUMNS]
	jz bli_return_true
	jmp bli_column

bli_return_false:
	pop si
	pop ax					; ds is already right
	xor ax, ax
	jmp short bli_return

bli_return_true:
	mov ax, [bp-BI_HITS]
	cmp ax, MAXBOXLINES
	ja bli_toomany
	mov _boxlines_count, ax
bli_toomany:
	mov al, 1

bli_return:
	pop es
	pop di
	pop si
	pop cx
	pop bx
	mov sp, bp
	pop bp
	ret

bli_again:
	mov di, [bp-BI_HITS]
	mov _boxlines_count, di
	mov si, offset DGROUP:boxlines
	mov al, 1
	test di, di
	jz bli_return
bli_againloop:
	lodsw
	mov dx, __g_lines+2
	call dword ptr [bp-BI_FUNC]
	test al, al
	jz bli_return
	dec di
	jnz bli_againloop
	jmp bli_return
P_BoxLinesIterator_ endp


; output:
;   dx = validcount
;   cx = ceil(_g_tmbbox[BOXRIGHT])
;   di = floor(_g_tmbbox[BOXLEFT])
;   changes ax
bli_bounds proc near
	ceil16 __g_tmbbox+BOXRIGHT*4
	mov cx, ax
	mov di, __g_tmbbox+BOXLEFT*4+2
	mov dx, _validcount
	ret
bli_bounds endp


; P_PointOnLineSide for a sloped line
;
; input:
;   es:bx = line
;   si = pointer to x
;   di = pointer to y
;
; output:
;   al = side, changes cx, dx, si, di
bli_side proc near
	mov al, [si+1]
	mov ah, [di+1]
	mov si, [si+2]
	sub si, es:[bx+LINE_X1]
	mov di, [di+2]
	sub di, es:[bx+LINE_Y1]
	mov cx, es:[bx+LINE_DX]
	mov dx, es:[bx+LINE_DY]
	push bx
	call crossproduct
	pop bx
	mov al, 0
	jl bli_side_end
	inc ax
bli_side_end:
	ret
bli_side endp


;
; boolean P_BoxThingsIterator(boolean func(mobj_t __far*))
;
; Calls func for all the things that tmthing would touch at (tmx, tmy), until it
; returns false. Skips things that aren't solid, special or shootable.
; It's P_BlockThingsIterator for all the blocks that overlap with _g_tmbbox,
; extended by MAXRADIUS, with the first checks of PIT_CheckThing.
;
; input:
;   dx:ax = func
;
; output:
;   al
;
	public P_BoxThingsIterator_
P_BoxThingsIterator_ proc far
	push bp
	mov bp, sp
	push dx
	push ax
	sub sp, BI_BLOCK-BI_FUNC
	push bx
	push cx
	push si
	push di
	push es

	blockrange MAXRADIUS, bti_return_true

bti_column:
	mov ax, [bp-BI_ROWS]
	mov [bp-BI_COUNT], ax
	mov bx, [bp-BI_X]
	inc word ptr [bp-BI_X]
	shl bx, 2
	add bx, __g_blocklinks

bti_row:
	mov [bp-BI_BLOCK], bx
	mov es, __g_blocklinks+2
	mov ax, es:[bx]
	mov dx, es:[bx+2]
	mov cx, ax
	or cx, dx
	jnz bti_thing

bti_endofblock:
	mov bx, [bp-BI_BLOCK]
	mov ax, __g_bmapwidth
	shl ax, 2
	add bx, ax
	dec word ptr [bp-BI_COUNT]
	jnz bti_row
	dec word ptr [bp-BI_COLUMNS]
	jnz bti_column

bti_return_true:
	mov al, 1

bti_return:
	pop es
	pop di
	pop si
	pop cx
	pop bx
	mov sp, bp
	pop bp
	ret

; dx:ax = thing
bti_thing:
	mov es, dx
	mov bx, ax
	test byte ptr es:[bx+MOBJ_FLAGS], MF_SOLID or MF_SPECIAL or MF_SHOOTABLE
	jz bti_next

	les si, dword ptr _tmthing
	mov cx, es:[si+MOBJ_RADIUS]
	mov di, es:[si+MOBJ_RADIUS+2]
	mov es, dx
	add cx, es:[bx+MOBJ_RADIUS]
	adc di, es:[bx+MOBJ_RADIUS+2]	; di:cx = blockdist

	mov ax, es:[bx+MOBJ_X]
	mov dx, es:[bx+MOBJ_X+2]
	sub ax, _tmx
	sbb dx, _tmx+2
	jns bti_xpositive
	neg dx
	neg ax
	sbb dx, 0
bti_xpositive:
	sub ax, cx
	sbb dx, di
	jge bti_next			; didn't hit it

	mov ax, es:[bx+MOBJ_Y]
	mov dx, es:[bx+MOBJ_Y+2]
	sub ax, _tmy
	sbb dx, _tmy+2
	jns bti_ypositive
	neg dx
	neg ax
	sbb dx, 0
bti_ypositive:
	sub ax, cx
	sbb dx, di
	jge bti_next

	; don't clip against self
	mov dx, es
	mov ax, bx
	cmp ax, _tmthing
	jne bti_hit
	cmp dx, _tmthing+2
	je bti_next

bti_hit:
	push es					; C code doesn't keep es
	call dword ptr [bp-BI_FUNC]
	pop es
	test al, al
	jz bti_return			; return false

bti_next:
	mov ax, es:[bx+MOBJ_BNEXT]
	mov dx, es:[bx+MOBJ_BNEXT+2]
	mov cx, ax
	or cx, dx
	jnz bti_thing
	jmp bti_endofblock
P_BoxThingsIterator_ endp


;
; P_DivlineSide for a point and a line with integer coordinates
;
; input:
;   bx = pointer to the x and y of the point
;   si = x >> 16, relative to the line
;   di = y >> 16, relative to the line
;   cx = dx of the line
;   dx = dy of the line
;
; output:
;   al = 0 (front), 1 (back) or 2 (on), changes ax, cx, dx, si, di
;
divlineside proc near
	jcxz ds_vertical
	test dx, dx
	jz ds_horizontal

	mov ax, si
	imul dx
	xchg ax, di
	mov si, dx				; si:di = left
	imul cx					; dx:ax = right
	sub ax, di
	sbb dx, si
	jl ds_front
	or ax, dx
	jz ds_on
	mov al, 1
	ret
ds_front:
	mov al, 0
	ret
ds_on:
	mov al, 2
	ret

ds_vertical:
	mov cx, si
	or cx, [bx]
	jz ds_on
	test si, si
	js ds_left
	neg dx
ds_left:
	xor ax, ax
	test dx, dx				; dy > 0 at the left, dy < 0 at the right
	jle ds_return
	inc ax
ds_return:
	ret

ds_horizontal:
	mov dx, di
	or dx, [bx+4]
	jz ds_on
	test di, di
	jns ds_above
	neg cx
ds_above:
	xor ax, ax
	test cx, cx				; dx < 0 below, dx > 0 above
	jle ds_return
	inc ax
	ret
divlineside endp


;
; boolean P_CrossBSPNode(int16_t bspnum)
;
; Returns true if los crosses the given node successfully.
;
; input:
;   ax = bspnum
;
; output:
;   al
;
	public P_CrossBSPNode_
P_CrossBSPNode_ proc far
	push bx
	push cx
	push dx
	push si
	push di
	push es

	push ax
	floor16 _los+LOS_BBOX+BOXTOP*4
	mov sight_box+BOXTOP*2, ax
	ceil16 _los+LOS_BBOX+BOXBOTTOM*4
	mov sight_box+BOXBOTTOM*2, ax
	ceil16 _los+LOS_BBOX+BOXLEFT*4
	mov sight_box+BOXLEFT*2, ax
	floor16 _los+LOS_BBOX+BOXRIGHT*4
	mov sight_box+BOXRIGHT*2, ax
	ceil16 _los+LOS_START
	mov sight_x, ax
	ceil16 _los+LOS_START+4
	mov sight_y, ax

	mov sight_axis, 1
	mov ax, _los+LOS_DX
	or ax, _los+LOS_DX+2
	jz cbn_axis
	mov ax, _los+LOS_DY
	or ax, _los+LOS_DY+2
	jz cbn_axis
	mov sight_axis, 0
cbn_axis:
	pop ax

	call crossnode
	mov al, 0
	jc cbn_return
	inc ax
cbn_return:
	pop es
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret
P_CrossBSPNode_ endp


; input:
;   ax = bspnum
;
; output:
;   carry if it's blocked
crossnode proc near
	test ax, ax
	js cn_subsector

	imul bx, ax, NODE_SIZE
	add bx, _nodes
	mov es, _nodes+2

	mov si, _los+LOS_T2+2
	sub si, es:[bx+NODE_X]
	mov di, _los+LOS_T2+6
	sub di, es:[bx+NODE_Y]
	mov cx, es:[bx+NODE_DX]
	mov dx, es:[bx+NODE_DY]
	push bx
	mov bx, offset DGROUP:_los+LOS_T2
	call divlineside
	pop bx
	push ax

	mov si, _los+LOS_START+2
	sub si, es:[bx+NODE_X]
	mov di, _los+LOS_START+6
	sub di, es:[bx+NODE_Y]
	mov cx, es:[bx+NODE_DX]
	mov dx, es:[bx+NODE_DY]
	push bx
	mov bx, offset DGROUP:_los+LOS_START
	call divlineside
	pop bx
	pop dx					; dl = side of the end
	and ax, 1				; al = side of the start

	mov si, ax
	shl si, 1
	cmp al, dl
	mov ax, es:[bx+si+NODE_CHILDREN]
	je crossnode			; doesn't touch the other side

	; the partition plane is crossed here
	xor si, 2
	push word ptr es:[bx+si+NODE_CHILDREN]
	call crossnode			; cross the starting side
	pop ax
	jnc crossnode			; cross the ending side
	ret

cn_subsector:
	cmp ax, -1
	jne cn_notfirst
	xor ax, ax
cn_notfirst:
	and ax, 7fffh
	shl ax, SUB_SHIFT
	mov bx, ax
	add bx, __g_subsectors
	mov es, __g_subsectors+2
	mov ax, es:[bx+SUB_NUMLINES]
	mov sight_count, ax
	imul ax, word ptr es:[bx+SUB_FIRSTLINE], SEG_SIZE
	add ax, __g_segs
	jmp short cn_first

cn_next:
	mov ax, sight_seg
	add ax, SEG_SIZE
cn_first:
	mov sight_seg, ax
	dec sight_count
	js cn_passed

	mov es, __g_segs+2
	mov bx, ax
	imul bx, word ptr es:[bx+SEG_LINENUM], LINE_SIZE
	add bx, __g_lines
	mov es, __g_lines+2

	; already checked other side?
	mov ax, _validcount
	cmp es:[bx+LINE_VALIDCOUNT], ax
	je cn_next
	mov es:[bx+LINE_VALIDCOUNT], ax

	mov ax, es:[bx+LINE_BBOX+BOXLEFT*2]
	cmp ax, sight_box+BOXRIGHT*2
	jg cn_next
	mov ax, es:[bx+LINE_BBOX+BOXRIGHT*2]
	cmp ax, sight_box+BOXLEFT*2
	jl cn_next
	mov ax, es:[bx+LINE_BBOX+BOXBOTTOM*2]
	cmp ax, sight_box+BOXTOP*2
	jg cn_next
	mov ax, es:[bx+LINE_BBOX+BOXTOP*2]
	cmp ax, sight_box+BOXBOTTOM*2
	jl cn_next

	; Forget this line if it doesn't cross the line of sight
	cmp sight_axis, 0
	jne cn_axis
	mov si, es:[bx+LINE_X1]
	mov di, es:[bx+LINE_Y1]
	call tracesigns
	push ax
	mov si, es:[bx+LINE_X2]
	mov di, es:[bx+LINE_Y2]
	call tracesigns
	pop cx
	cmp al, cl
	je cn_next

cn_crosses:
	; line isn't crossed?
	mov si, _los+LOS_START+2
	mov di, _los+LOS_START+6
	mov ax, offset DGROUP:_los+LOS_START
	call sightlineside
	push ax
	mov si, _los+LOS_T2+2
	mov di, _los+LOS_T2+6
	mov ax, offset DGROUP:_los+LOS_T2
	call sightlineside
	pop cx
	cmp al, cl
	je cn_next

	mov ax, bx
	mov dx, es
	mov bx, sight_seg
	mov cx, __g_segs+2
	call P_CrossSightLine_
	test al, al
	jnz cn_next
	stc
	ret

cn_passed:
	clc						; passed the subsector ok
	ret

cn_axis:
	push bx
	push es
	mov ax, bx
	mov dx, es
	call P_IsLineCrossingTrace_
	pop es
	pop bx
	test al, al
	jnz cn_crosses
	jmp cn_next
crossnode endp


; At which side of the trace is a vertex?
;
; input:
;   si = x
;   di = y
;
; output:
;   al = 0 (front), 1 (back) or 2 (on), changes cx, dx, si, di
tracesigns proc near
	sub si, sight_x
	mov ax, si
	imul word ptr _los+LOS_DY+2
	mov cx, ax
	mov si, dx				; si:cx = left
	mov ax, di
	sub ax, sight_y
	imul word ptr _los+LOS_DX+2
	sub ax, cx
	sbb dx, si
	jl ts_front
	or ax, dx
	jz ts_on
	mov al, 1
	ret
ts_front:
	mov al, 0
	ret
ts_on:
	mov al, 2
	ret
tracesigns endp


; At which side of line es:bx is a point?
;
; input:
;   ax = pointer to the x and y of the point
;   si = x >> 16
;   di = y >> 16
;
; output:
;   al = 0 (front), 1 (back) or 2 (on), changes cx, dx, si, di
sightlineside proc near
	sub si, es:[bx+LINE_X1]
	sub di, es:[bx+LINE_Y1]
	mov cx, es:[bx+LINE_DX]
	mov dx, es:[bx+LINE_DY]
	push bx
	mov bx, ax
	call divlineside
	pop bx
	ret
sightlineside endp


;
; void P_RunThinkers(void)
;
; Most things only wait for their next state, or do nothing at all. They're
; handled here, without calling their function.
;
	public P_RunThinkers_
P_RunThinkers_ proc far
	push bx
	push cx
	push dx
	push si
	push di
	push es

	lds bx, dword ptr __g_thinkerclasscap+TH_NEXT

; ds:bx = thinker
rt_loop:
	cmp bx, offset DGROUP:__g_thinkerclasscap
	je rt_maybeend
rt_thinker:
	mov ax, [bx+TH_FUNCTION]
	cmp ax, offset P_MobjThinker_
	jne rt_notmobjthinker
	cmp word ptr [bx+TH_FUNCTION+2], seg P_MobjThinker_
	jne rt_notmobjthinker

	; does it move?
	mov ax, [bx+MOBJ_MOMX]
	or ax, [bx+MOBJ_MOMX+2]
	or ax, [bx+MOBJ_MOMY]
	or ax, [bx+MOBJ_MOMY+2]
	or ax, [bx+MOBJ_MOMZ]
	or ax, [bx+MOBJ_MOMZ+2]
	jnz rt_call
	mov ax, [bx+MOBJ_Z]
	cmp ax, [bx+MOBJ_FLOORZ]
	jne rt_call
	mov ax, [bx+MOBJ_Z+2]
	cmp ax, [bx+MOBJ_FLOORZ+2]
	jne rt_call

	cmp word ptr [bx+MOBJ_TICS], -1
	je rt_forever

rt_countdown:
	dec word ptr [bx+MOBJ_TICS]
	jz rt_nextstate

rt_next:
	lds bx, dword ptr [bx+TH_NEXT]
	cmp bx, offset DGROUP:__g_thinkerclasscap
	jne rt_thinker

rt_maybeend:
	mov ax, ds
	mov dx, ss
	cmp ax, dx
	jne rt_thinker

	pop es
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret

rt_forever:
	; check for nightmare respawn
	cmp ss:__g_respawnmonsters, 0
	je rt_next
	test word ptr [bx+MOBJ_FLAGS+2], MF_COUNTKILL_HIGH
	jz rt_next
	jmp short rt_call

rt_notmobjthinker:
	mov dx, [bx+TH_FUNCTION+2]
	mov cx, ax
	or cx, dx
	jz rt_next				; no function
	cmp ax, offset P_MobjBrainlessThinker_
	jne rt_call
	cmp dx, seg P_MobjBrainlessThinker_
	jne rt_call
	cmp word ptr [bx+MOBJ_TICS], -1
	jne rt_countdown
	jmp rt_next

; The function may free the thinker, so get the next one first
rt_call:
	mov si, [bx+TH_NEXT]
	mov di, [bx+TH_NEXT+2]
	mov ax, bx
	mov dx, ds
	mov es, dx
	push ss
	pop ds
	call dword ptr es:[bx+TH_FUNCTION]
	mov bx, si
	mov ds, di
	jmp rt_loop

rt_nextstate:
	mov si, [bx+TH_NEXT]
	mov di, [bx+TH_NEXT+2]
	mov ax, bx
	mov dx, ds
	mov bx, [bx+MOBJ_STATE]
	push ss
	pop ds
	mov bx, [bx+STATE_NEXTSTATE]
	call P_SetMobjState_
	mov bx, si
	mov ds, di
	jmp rt_loop
P_RunThinkers_ endp

PMINDA_TEXT ends
	end
