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
; The slowest parts of the game logic for the Mindset and the Tandy 2000, for
; Open Watcom's assembler: running the thinkers, finding the subsector of a
; point, linking things, collision detection and line of sight. It also has the
; part of the renderer that walks through the BSP tree.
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
MOBJ_SNEXT		equ 24
MOBJ_SPREV		equ 28
; The segment of the functions of things that only wait for their next state.
; They aren't real functions, see p_mobj.h. P_RunThinkers never calls them.
THINKER_WAITING	equ 1
THINKER_STILL	equ 1		; the offset of P_MobjStillThinker

MOBJ_ANGLE		equ 32
MOBJ_SPRITE		equ 36
MOBJ_TYPE		equ 37
MOBJ_FRAME		equ 38
MOBJ_BNEXT		equ 40
MOBJ_BPREV		equ 44
MOBJ_SUBSECTOR	equ 48
MOBJ_FLOORZ		equ 52
MOBJ_CEILINGZ	equ 56
MOBJ_DROPOFFZ	equ 60
MOBJ_RADIUS		equ 64
MOBJ_HEIGHT		equ 68
MOBJ_MOMX		equ 72
MOBJ_MOMY		equ 76
MOBJ_MOMZ		equ 80
MOBJ_TICS		equ 86
MOBJ_STATE		equ 88
MOBJ_FLAGS		equ 90
MOBJ_MOVEDIR	equ 98
MOBJ_SECTORLIST	equ 110

MF_SPECIAL		equ 1
MF_SOLID		equ 2
MF_SHOOTABLE	equ 4
MF_NOSECTOR		equ 8
MF_NOBLOCKMAP	equ 16
MF_DROPOFF_HIGH	equ 4		; high byte of the low word of MF_DROPOFF
MF_NOCLIP_HIGH	equ 10h		; and of MF_NOCLIP
MF_COUNTKILL_HIGH equ 40h	; high word of MF_COUNTKILL

; state_t
STATE_SPRITE	equ 0
STATE_FRAME		equ 1
STATE_TICS		equ 3
STATE_ACTION	equ 5
STATE_NEXTSTATE	equ 9
STATE_SIZE		equ 11

; mobjinfo_t
MOBJINFO_SPEED	equ 25
MOBJINFO_SIZE	equ 46

; player_t
PLAYER_CHEATS	equ 94
CF_ENEMY_ROCKETS equ 4

; msecnode_t
SECNODE_SECTOR	equ 0
SECNODE_TNEXT	equ 12

DI_NODIR		equ 8

; line_t
LINE_X1			equ 0
LINE_Y1			equ 2
LINE_X2			equ 4
LINE_Y2			equ 6
LINE_DX			equ 8
LINE_DY			equ 10
LINE_SIDENUM	equ 12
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
NODE_BBOX		equ 8
NODE_CHILDREN	equ 24
NODE_SIZE		equ 28

; side_t
SIDE_SECTOR		equ 0
SIDE_SIZE		equ 14

; sector_t
SECTOR_FLOOR	equ 0
SECTOR_CEILING	equ 4
SECTOR_VALIDCOUNT equ 20
SECTOR_THINGLIST equ 22
SECTOR_FLOORPIC	equ 44
SECTOR_CEILINGPIC equ 46
SECTOR_LIGHT	equ 48

SKYFLATNUM		equ -2
NUKAGE			equ -3		; animated, see r_plane.c

; subsector_t
SUB_NUMLINES	equ 4
SUB_FIRSTLINE	equ 6
SUB_SHIFT		equ 3

; seg_t
SEG_LINENUM		equ 14
SEG_SIZE		equ 18

; los_t
LOS_ZSTART		equ 0
LOS_T2			equ 4
LOS_START		equ 12
LOS_DX			equ 20
LOS_DY			equ 24
LOS_TOPSLOPE	equ 28
LOS_BOTTOMSLOPE	equ 32
LOS_BBOX		equ 36
LOS_MAXZ		equ 52
LOS_MINZ		equ 56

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
	extrn __g_sectors:word
	extrn __g_sides:word
	extrn __g_numsectors:word
	extrn __g_rejectmatrix:word
	extrn _nodeblocks:word
	extrn _nodeblocks_width:word
	extrn _nodeblocks_height:word

	; r_draw.c
	extrn _nodes:word
	extrn _numnodes:word
	extrn _validcount:word
	extrn _viewx:word
	extrn _viewy:word
	extrn _viewz:word
	extrn _viewcos:word
	extrn _viewsin:word
	extrn _opencolumns:word
	extrn _frontsector:word
	extrn _curline:word
	extrn _floorplane_color:word
	extrn _ceilingplane_color:word

	; r_plane.c
	extrn _nukage:word

	; p_map.c
	extrn __g_tmbbox:word
	extrn _tmthing:word
	extrn _tmx:word
	extrn _tmy:word
	extrn __s_sector_list:word
	extrn __g_ceilingline:word
	extrn __g_numspechit:word
	extrn __g_tmfloorz:word
	extrn __g_tmceilingz:word
	extrn __g_tmdropoffz:word

	; p_maputl.c
	extrn __g_trace:word
	extrn __g_opentop:word
	extrn __g_openbottom:word
	extrn __g_openrange:word
	extrn __g_lowfloor:word

	; p_sight.c
	extrn _los:word

	; p_tick.c
	extrn __g_thinkerclasscap:word

	; info.c
	extrn _states:word
	extrn _mobjinfo:word

	; g_game.c
	extrn __g_respawnmonsters:byte
	extrn __g_player:byte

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

; see p_mobj.h
	public _P_MobjBrainlessThinker
	public _P_MobjStillThinker
_P_MobjBrainlessThinker	dw 0, THINKER_WAITING
_P_MobjStillThinker		dw THINKER_STILL, THINKER_WAITING

; P_TryMove has already set the box for P_CreateSecNodeList
	public _boxisset
_boxisset		db 0

; the last call of P_CheckSight
sight_result	db 0
sight_things	dw 0, 0, 0, 0

; P_Move: which way does a direction go?
move_x			db 1, 1, 0, -1, -1, -1, 0, 1
move_y			db 0, 1, 1, 1, 0, -1, -1, -1

; P_IsBehind: the angle of an octant, first of y >= 0, then of y < 0.
; For each, first |x| <= |y|, then |x| > |y|, for x >= 0 and then for x < 0
octants			dd 1fffffffh, 000000000h, 40000000h, 7fffffffh
				dd 0c0000000h, 0e0000000h, 9fffffffh, 80000000h

; for P_BlockLineIntercepts: the start of the trace, rounded up, and how much
; that is more, / 256
trace_x			dw ?
trace_y			dw ?
trace_fractions	db ?, ?

; for findblocknode
block_margin	dw ?, ?

; for P_CrossBSPNode, the rounded values of los
sight_box		dw ?, ?, ?, ?
sight_x			dw ?
sight_y			dw ?
sight_endx		dw ?
sight_endy		dw ?
sight_seg		dw ?
sight_axis		db ?		; is the trace horizontal or vertical?
sight_flat		db ?		; or almost, so that the high word of dx or dy is 0?

; for R_RenderBSPNode
view_cos		dw ?		; viewcos / 4
view_sin		dw ?		; viewsin / 4
last_light	dw ?		; light level of the last sector
last_colormap	dw ?		; and its color map
_DATA ends

	extrn P_MobjThinker_:far
	extrn A_CyberAttack_:far
	extrn P_RemoveMobj_:far
	extrn P_IsRocketState_:far
	extrn PIT_CheckThing_:far
	extrn PIT_CheckLine_:far
	extrn P_CrossSpecialLines_:far
	extrn P_MoveBlocked_:far
	extrn PIT_AddLineIntercepts_:far
	extrn P_AddLineIntercept_:far
	extrn P_IsLineCrossingTrace_:far
	extrn P_CrossSightLine_:far
	extrn P_CreateSecNodeList_:far
	extrn R_CheckBBox_:far
	extrn R_AddLine_:far
	extrn R_ProjectSprite_:far
	extrn R_LoadColorMap_:far
	extrn R_LoadSkyPatch_:far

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
	; Usually the high words are enough: if d = y * dx - x * dy, then the low
	; bytes can't change the sign if |d| >= |dx| + |dy|. The high words of the
	; products must fit in a byte, else the 32 bit results below overflow.
	push dx
	push ax
	mov ax, si
	imul dx
	add dx, 80h
	test dh, dh
	jnz cp_exact
	push dx
	mov bx, ax
	mov ax, di
	imul cx
	add dx, 80h
	test dh, dh
	jnz cp_exact2
	sub ax, bx
	pop bx
	sbb dx, bx
	jz cp_positive
	inc dx
	jz cp_negative
	dec dx
	jz cp_positive
	add sp, 4
	test dx, dx
	ret

; |dx| + |dy| in dx
cp_sum macro
	local dxpositive, dypositive
	push bp
	mov bp, sp
	mov dx, [bp+4]
	pop bp
	test dx, dx
	jns dypositive
	neg dx
dypositive:
	mov bx, cx
	test bx, bx
	jns dxpositive
	neg bx
dxpositive:
	add dx, bx
endm

cp_positive:
	cp_sum
	cmp ax, dx
	jb cp_exact
	add sp, 4
	xor ax, ax
	ret

cp_negative:
	neg ax
	jz cp_exact
	cp_sum
	cmp ax, dx
	jb cp_exact
	add sp, 4
	or ax, -1
	ret

cp_exact2:
	pop dx
cp_exact:
	pop ax
	pop dx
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
; int16_t P_PointOnLineSide(fixed_t x, fixed_t y, const line_t __far* line)
;
; input:
;   dx:ax = x
;   cx:bx = y
;   on the stack: line
;
; output:
;   ax = 0 or 1
;
	public P_PointOnLineSide_
P_PointOnLineSide_ proc far
	push bp
	mov bp, sp
	push si
	push di
	les si, dword ptr [bp+6]
	mov di, es:[si+LINE_DX]
	test di, di
	jz pol_vertical
	cmp word ptr es:[si+LINE_DY], 0
	je pol_horizontal

	mov al, ah
	mov ah, bh
	xchg cx, di
	sub di, es:[si+LINE_Y1]
	mov bx, dx
	sub bx, es:[si+LINE_X1]
	mov dx, es:[si+LINE_DY]
	mov si, bx
	call crossproduct
	jl pol_front
pol_back:
	mov ax, 1
pol_return:
	pop di
	pop si
	pop bp
	ret 4

pol_vertical:
	; x <= x1 ? dy > 0 : dy < 0
	mov di, es:[si+LINE_DY]
	neg ax
	adc dx, 0				; ceil(x)
	cmp dx, es:[si+LINE_X1]
	jle pol_compare
	neg di
	jmp short pol_compare
pol_horizontal:
	; y <= y1 ? dx < 0 : dx > 0
	neg bx
	adc cx, 0				; ceil(y)
	cmp cx, es:[si+LINE_Y1]
	jg pol_compare
	neg di
pol_compare:
	test di, di
	jg pol_back
pol_front:
	xor ax, ax
	jmp pol_return
P_PointOnLineSide_ endp


;
; Finds the deepest node that has a whole block of 256 * 256 units at one side
; of all the nodes above it. So the search for a point in that block can start
; there. The block is made 1 unit larger, to be safe for points that are rounded.
;
; input:
;   si = x >> 16, relative to the origin of the map
;   di = y >> 16, relative to the origin of the map
;
; output:
;   ax = node or subsector, changes bx, cx, dx, si, di, es
;
BLOCK_RADIUS	equ 128+2

findblocknode proc near
	; the center of the block
	and si, 0ff00h
	add si, 128
	add si, __g_bmaporgx+2
	and di, 0ff00h
	add di, 128
	add di, __g_bmaporgy+2
	mov es, _nodes+2
	mov ax, _numnodes
	dec ax

fbn_loop:
	push ax
	imul bx, ax, NODE_SIZE
	add bx, _nodes

	; How much can the cross product below differ inside the block?
	mov ax, es:[bx+NODE_DX]
	cwd
	xor ax, dx
	sub ax, dx				; |dx|
	mov cx, ax
	mov ax, es:[bx+NODE_DY]
	cwd
	xor ax, dx
	sub ax, dx				; |dy|
	add ax, cx
	mov dx, BLOCK_RADIUS
	mul dx
	mov block_margin, ax
	mov block_margin+2, dx

	; y * dx - x * dy
	mov ax, si
	sub ax, es:[bx+NODE_X]
	imul word ptr es:[bx+NODE_DY]
	push dx
	push ax
	mov ax, di
	sub ax, es:[bx+NODE_Y]
	imul word ptr es:[bx+NODE_DX]
	pop cx
	sub ax, cx
	pop cx
	sbb dx, cx
	mov cx, NODE_CHILDREN+2	; back
	jns fbn_back
	mov cx, NODE_CHILDREN	; front
	neg dx
	neg ax
	sbb dx, 0
fbn_back:
	cmp dx, block_margin+2
	jb fbn_found
	ja fbn_oneside
	cmp ax, block_margin
	jbe fbn_found
fbn_oneside:
	pop ax
	add bx, cx
	mov ax, es:[bx]
	test ax, ax
	jns fbn_loop
	ret

fbn_found:
	pop ax
	ret
findblocknode endp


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

	; Which node is the first one that can have the block of the point at both
	; sides? A row of nodeblocks has 32 words.
	mov di, cx
	sub di, __g_bmaporgy+2
	cmp di, _nodeblocks_height
	jae pis_start
	mov si, dx
	sub si, __g_bmaporgx+2
	cmp si, _nodeblocks_width
	jae pis_start
	mov bx, di
	xor bl, bl
	shr bx, 2
	mov ax, si
	mov al, ah
	xor ah, ah
	shl ax, 1
	add bx, ax
	les ax, dword ptr _nodeblocks
	add bx, ax
	mov ax, es:[bx]
	not ax					; 0 if it's unknown
	cmp ax, -1
	jne pis_start
	push es
	push bx
	call findblocknode
	pop bx
	pop es
	mov es:[bx], ax
	not word ptr es:[bx]

pis_start:
	push ds
	mov ds, _nodes+2
	test ax, ax
	js pis_found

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


;
; void R_RenderBSPNode(int16_t bspnum)
;
; Renders all subsectors below a node. It does the same as the C version in
; r_draw.c, but it stops when all columns are solid, because then there's
; nothing left to see.
;
; input:
;   ax = bspnum
;
	public R_RenderBSPNode_
R_RenderBSPNode_ proc far
	push bx
	push cx
	push dx
	push si
	push di
	push es

	mov dx, _viewcos+2
	mov bx, _viewcos
	sar dx, 1
	rcr bx, 1
	sar dx, 1
	rcr bx, 1
	mov view_cos, bx
	mov dx, _viewsin+2
	mov bx, _viewsin
	sar dx, 1
	rcr bx, 1
	sar dx, 1
	rcr bx, 1
	mov view_sin, bx
	mov last_light, 8000h		; none

	call bspnode

	pop es
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret
R_RenderBSPNode_ endp


; ax = node or subsector, changes all registers but bp, ds and ss
bspnode proc near
	test ax, ax
	jns bsp_node
	jmp drawsubsector

	; at which side is the view point? See R_PointInSubsector.
bsp_node:
	imul bx, ax, NODE_SIZE
	add bx, _nodes
	mov es, _nodes+2
	mov cx, es:[bx+NODE_DX]
	mov dx, es:[bx+NODE_DY]
	jcxz bsp_vertical
	mov di, _viewy+2
	test dx, dx
	jz bsp_horizontal
	sub di, es:[bx+NODE_Y]
	mov si, _viewx+2
	sub si, es:[bx+NODE_X]

	mov ax, dx
	xor ax, si
	mov dx, ax				; the side is dy ^ x < 0
	xor ax, cx
	xor ax, di
	js bsp_signs

	mov dx, es:[bx+NODE_DY]
	mov al, byte ptr _viewx+1
	mov ah, byte ptr _viewy+1
	push bx
	call crossproduct
	pop bx
	jl bsp_front

bsp_back:
	mov ax, es:[bx+NODE_CHILDREN+2]
	push word ptr es:[bx+NODE_CHILDREN]
	add bx, NODE_BBOX
	jmp short bsp_children

bsp_vertical:
	mov ax, _viewx+2
	cmp ax, es:[bx+NODE_X]
	jle bsp_left
	neg dx
bsp_left:
	test dx, dx				; the side is dy > 0 at the left, dy < 0 at the right
	jg bsp_back
	jmp short bsp_front

bsp_horizontal:
	cmp di, es:[bx+NODE_Y]
	jle bsp_below
	neg cx
bsp_below:
	test cx, cx				; the side is dx < 0 below, dx > 0 above
	jl bsp_back
	jmp short bsp_front

bsp_signs:
	test dx, dx
	js bsp_back
bsp_front:
	mov ax, es:[bx+NODE_CHILDREN]
	push word ptr es:[bx+NODE_CHILDREN+2]
	add bx, NODE_BBOX+8

	; ax = child at the side of the view point, bx = bounding box of the other one
bsp_children:
	push bx
	call bspnode
	pop ax
	pop cx
	cmp _opencolumns, 0
	je bsp_return
	mov dx, _nodes+2
	call R_CheckBBox_			; keeps cx
	test al, al
	mov ax, cx
	jz bsp_return
	jmp bspnode
bsp_return:
	ret
bspnode endp


; The color of a floor or a ceiling
;
; input:
;   si = floorpic or ceilingpic
;   di = color map
;
; output:
;   ax, changes si
planecolor macro
	local not_nukage
	cmp si, NUKAGE
	jne not_nukage
	mov si, _nukage
not_nukage:
	add si, di
ifdef TANDY2000
	mov ax, si					; a color is several bytes
else
	mov al, [si]
	xor ah, ah
endif
endm


; The same as R_Subsector in r_draw.c.
; ax = subsector + 8000h, changes all registers but bp, ds and ss
drawsubsector proc near
	inc ax
	jz sub_offset				; -1 is subsector 0
	dec ax
	shl ax, SUB_SHIFT
sub_offset:
	mov bx, ax
	add bx, __g_subsectors
	mov es, __g_subsectors+2
	mov cx, es:[bx+SUB_NUMLINES]
	imul ax, word ptr es:[bx+SUB_FIRSTLINE], SEG_SIZE
	add ax, __g_segs
	push cx
	push ax
	les bx, es:[bx]
	mov _frontsector, bx
	mov _frontsector+2, es

	mov ax, es:[bx+SECTOR_LIGHT]
	cmp ax, last_light
	je sub_light_done
	mov last_light, ax
	call R_LoadColorMap_
	mov last_colormap, ax
	les bx, dword ptr _frontsector
sub_light_done:
	mov di, last_colormap

	; is the floor below the view point?
	mov ax, es:[bx+SECTOR_FLOOR+2]
	cmp ax, _viewz+2
	jl sub_floor
	jg sub_no_floor
	mov ax, es:[bx+SECTOR_FLOOR]
	cmp ax, _viewz
	jb sub_floor
sub_no_floor:
	mov ax, -1
	jmp short sub_floor_done
sub_floor:
	mov si, es:[bx+SECTOR_FLOORPIC]
	planecolor
sub_floor_done:
	mov _floorplane_color, ax

	; is the ceiling above it?
	mov si, es:[bx+SECTOR_CEILINGPIC]
	cmp si, SKYFLATNUM
	je sub_sky
	mov ax, es:[bx+SECTOR_CEILING+2]
	cmp ax, _viewz+2
	jg sub_ceiling
	jl sub_no_ceiling
	mov ax, es:[bx+SECTOR_CEILING]
	cmp ax, _viewz
	ja sub_ceiling
sub_no_ceiling:
	mov ax, -1
	jmp short sub_ceiling_done
sub_sky:
	call R_LoadSkyPatch_
	les bx, dword ptr _frontsector
	mov ax, SKYFLATNUM
	jmp short sub_ceiling_done
sub_ceiling:
	planecolor
sub_ceiling_done:
	mov _ceilingplane_color, ax

	; Add the things of the sector, but only once
	mov ax, _validcount
	cmp ax, es:[bx+SECTOR_VALIDCOUNT]
	je sub_things_done
	mov es:[bx+SECTOR_VALIDCOUNT], ax
	les bx, es:[bx+SECTOR_THINGLIST]
	mov ax, es
	or ax, bx
	jz sub_things_done
	push bp
	call addthings
	pop bp
sub_things_done:

	pop si
	pop cx
	jcxz sub_end
sub_line:
	mov ax, si
	mov dx, __g_segs+2
	call R_AddLine_				; keeps cx and si
	cmp _opencolumns, 0
	je sub_end
	add si, SEG_SIZE
	dec cx
	jnz sub_line
sub_end:
	; R_LoadColorMap uses it if it isn't NULL
	xor ax, ax
	mov _curline, ax
	mov _curline+2, ax
	ret
drawsubsector endp


; Calls R_ProjectSprite for the things of a sector, except for most of those that
; it would reject because they're out of view. They're found with 16 bit numbers.
; Those are less than 6 units off. The high words of tz and tx are in units of 4.
; For the others it calculates sprite_tz, the distance from the view plane, and
; sprite_tx, how far they're to the right of the view direction.
;
; input:
;   es:bx = first thing
;
; Changes all registers but ds and ss.
_DATA segment
	public _sprite_tx
	public _sprite_tz
_sprite_tx		dw ?, ?
_sprite_tz		dw ?, ?
thing_x			dw ?, ?		; relative to the view point
thing_y			dw ?, ?
_DATA ends

; dx:ax = FixedMulAngle(value, angle), the high word of angle is 0 or -1
; Changes cx and si.
mulangle macro value, angle
	local positive, angle_positive
	mov ax, value
	mul angle
	mov cx, dx
	mov ax, value+2
	mov si, ax
	mul angle
	add ax, cx
	adc dx, 0
	test si, si
	jns positive
	sub dx, angle
positive:
	cmp angle+2, 0
	je angle_positive
	sub ax, value
	sbb dx, si
angle_positive:
endm

addthings proc near
	mov di, es:[bx+MOBJ_X+2]
	sub di, _viewx+2
	mov bp, es:[bx+MOBJ_Y+2]
	sub bp, _viewy+2

	; tz = x * cos + y * sin, too near if < 4, too far if > 1280
	mov ax, di
	imul view_cos
	mov si, ax
	mov cx, dx
	mov ax, bp
	imul view_sin
	add si, ax
	adc cx, dx
	cmp cx, -2
	jle thing_next
	cmp cx, 322
	jge thing_next

	; tx = x * sin - y * cos, out of view if |tx| > tz + 128
	mov ax, di
	imul view_sin
	mov si, ax
	mov di, dx
	mov ax, bp
	imul view_cos
	sub si, ax
	sbb di, dx
	jns thing_positive
	not di
thing_positive:
	add cx, 37
	cmp di, cx
	jge thing_next

	; now with all the bits
	mov ax, es:[bx+MOBJ_X]
	mov dx, es:[bx+MOBJ_X+2]
	sub ax, _viewx
	sbb dx, _viewx+2
	mov thing_x, ax
	mov thing_x+2, dx
	mov ax, es:[bx+MOBJ_Y]
	mov dx, es:[bx+MOBJ_Y+2]
	sub ax, _viewy
	sbb dx, _viewy+2
	mov thing_y, ax
	mov thing_y+2, dx

	mulangle thing_x, _viewcos
	mov di, ax
	mov bp, dx
	mulangle thing_y, _viewsin
	add ax, di
	adc dx, bp
	cmp dx, 4					; too near?
	jl thing_reject
	cmp dx, 1280				; too far?
	jl thing_tz_ok
	jg thing_reject
	test ax, ax
	jz thing_tz_ok
thing_reject:
	jmp thing_next
thing_tz_ok:
	mov _sprite_tz, ax
	mov _sprite_tz+2, dx

	mulangle thing_y, _viewcos
	mov di, ax
	mov bp, dx
	mulangle thing_x, _viewsin
	sub ax, di
	sbb dx, bp
	mov _sprite_tx, ax
	mov _sprite_tx+2, dx
	test dx, dx
	jns thing_tx_positive
	neg dx
	neg ax
	sbb dx, 0
thing_tx_positive:

	; The angle of view is 90 degrees, so |tx| <= tz + 128 only leaves the
	; sprites that are at least partially in view. No sprite reaches further than
	; 128 from the center of its thing. That's three times what the widest one
	; needs, so it doesn't matter that things are rounded.
	; Also, |tx| <= tz * 4.
	mov di, _sprite_tz
	mov cx, _sprite_tz+2
	add cx, 128
	cmp dx, cx
	jg thing_reject
	jl thing_not_wide
	cmp ax, di
	ja thing_reject
thing_not_wide:
	sub cx, 128
	shl di, 1
	rcl cx, 1
	shl di, 1
	rcl cx, 1
	cmp dx, cx
	jg thing_reject
	jl thing_visible
	cmp ax, di
	ja thing_reject
thing_visible:

	push es
	push bx
	mov ax, bx
	mov dx, es
	mov bx, last_light
	call R_ProjectSprite_
	pop bx
	pop es

thing_next:
	les bx, es:[bx+MOBJ_SNEXT]
	mov ax, es
	or ax, bx
	jz things_done
	jmp addthings
things_done:
	ret
addthings endp


;
; void P_SetBox(fixed_t x, fixed_t y)
;
; Sets tmx and tmy, and _g_tmbbox to the box around tmthing if it's there.
; A radius is an integer.
;
; input:
;   dx:ax = x
;   cx:bx = y
;
	public P_SetBox_
P_SetBox_ proc far
	push si
	les si, dword ptr _tmthing
	call setbox
	pop si
	ret
P_SetBox_ endp

; es:si = tmthing
setbox proc near
	mov _tmx, ax
	mov __g_tmbbox+BOXLEFT*4, ax
	mov __g_tmbbox+BOXRIGHT*4, ax
	mov _tmx+2, dx
	mov _tmy, bx
	mov __g_tmbbox+BOXTOP*4, bx
	mov __g_tmbbox+BOXBOTTOM*4, bx
	mov _tmy+2, cx
	mov ax, es:[si+MOBJ_RADIUS+2]
	mov bx, ax
	add ax, dx
	mov __g_tmbbox+BOXRIGHT*4+2, ax
	sub dx, bx
	mov __g_tmbbox+BOXLEFT*4+2, dx
	mov ax, bx
	add ax, cx
	mov __g_tmbbox+BOXTOP*4+2, ax
	sub cx, bx
	mov __g_tmbbox+BOXBOTTOM*4+2, cx
	ret
setbox endp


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

; The blocks from position - si to position + si, limited to the size of the map
;
; output:
;   ax = first block
;   bx = number of blocks, jumps to nothing if there are none
;   changes cx
thingblocks macro position, origin, size, nothing
	local lowok, highok
	mov cx, position
	mov ax, position+2
	sub cx, origin
	sbb ax, origin+2
	mov bx, ax
	sub ax, si
	sar ax, MAPBTOFRAC
	jns lowok
	xor ax, ax
lowok:
	add bx, si
	sar bx, MAPBTOFRAC
	cmp bx, size
	jl highok
	mov bx, size
	dec bx
highok:
	sub bx, ax
	jl nothing
	inc bx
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

BI_RADIUS		equ 16		; of tmthing
BI_WIDTH		equ 18		; _g_bmapwidth * 4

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
; void P_LineOpening(const line_t __far* linedef)
;
; Sets opentop, openbottom, openrange and lowfloor to the window through a two
; sided line.
;
; input:
;   dx:ax = linedef
;
	public P_LineOpening_
P_LineOpening_ proc far
	push bx
	push si
	mov bx, ax
	mov es, dx
	mov ax, es:[bx+LINE_SIDENUM+2]
	cmp ax, -1
	je plo_onesided

	; es:bx and es:si = sectors
	mov bx, es:[bx+LINE_SIDENUM]
	imul bx, bx, SIDE_SIZE
	imul si, ax, SIDE_SIZE
	mov ax, __g_sides
	add bx, ax
	add si, ax
	mov es, __g_sides+2
	mov bx, es:[bx+SIDE_SECTOR]
	mov si, es:[si+SIDE_SECTOR]
	mov es, __g_sectors+2

	; the highest floor
	mov ax, es:[bx+SECTOR_FLOOR]
	mov dx, es:[bx+SECTOR_FLOOR+2]
	cmp dx, es:[si+SECTOR_FLOOR+2]
	jg plo_floor
	jl plo_swap
	cmp ax, es:[si+SECTOR_FLOOR]
	jae plo_floor
plo_swap:
	xchg bx, si
	mov ax, es:[bx+SECTOR_FLOOR]
	mov dx, es:[bx+SECTOR_FLOOR+2]
plo_floor:
	mov __g_openbottom, ax
	mov __g_openbottom+2, dx
	mov ax, es:[si+SECTOR_FLOOR]
	mov __g_lowfloor, ax
	mov ax, es:[si+SECTOR_FLOOR+2]
	mov __g_lowfloor+2, ax

	; the lowest ceiling
	mov ax, es:[bx+SECTOR_CEILING]
	mov dx, es:[bx+SECTOR_CEILING+2]
	cmp dx, es:[si+SECTOR_CEILING+2]
	jl plo_ceiling
	jg plo_otherceiling
	cmp ax, es:[si+SECTOR_CEILING]
	jbe plo_ceiling
plo_otherceiling:
	mov ax, es:[si+SECTOR_CEILING]
	mov dx, es:[si+SECTOR_CEILING+2]
plo_ceiling:
	mov __g_opentop, ax
	mov __g_opentop+2, dx
	sub ax, __g_openbottom
	sbb dx, __g_openbottom+2
plo_return:
	mov __g_openrange, ax
	mov __g_openrange+2, dx
	pop si
	pop bx
	ret

plo_onesided:
	xor ax, ax
	xor dx, dx
	jmp plo_return
P_LineOpening_ endp


; Jumps to label if value isn't in -16.0 ... 16.0. Changes ax
iflong macro value, label
	local no
	mov ax, value+2
	add ax, 16
	cmp ax, 32
	ja label
	jb no
	cmp word ptr value, 0
	jne label
no:
endm

;
; boolean P_BlockLineIntercepts(int16_t x, int16_t y)
;
; It's P_BlockLinesIterator with PIT_AddLineIntercepts. The check at which sides
; of the trace the ends of a line are is P_PointOnDivlineSide.
;
; input:
;   ax = x
;   dx = y
;
; output:
;   al
;
	public P_BlockLineIntercepts_
P_BlockLineIntercepts_ proc far
	push bx
	push cx
	push si
	push di
	push bp
	push es
	cmp ax, __g_bmapwidth
	jae abl_nothing			; or if it's negative
	cmp dx, __g_bmapheight
	jb abl_inside
abl_nothing:
	jmp abl_return_true

abl_inside:
	mov cx, ax
	mov ax, dx
	mul __g_bmapwidth
	add ax, cx
	shl ax, 1
	mov bx, ax
	add bx, __g_blockmap
	mov es, __g_blockmap+2
	mov si, es:[bx]
	shl si, 1
	add si, __g_blockmaplump
	inc si					; skip the 0
	inc si

	; bp = 0 if P_PointOnDivlineSide can be used and the trace isn't parallel to
	; an axis
	mov bp, 1
	mov ax, __g_trace+DL_DX
	or ax, __g_trace+DL_DX+2
	jz abl_slow
	mov ax, __g_trace+DL_DY
	or ax, __g_trace+DL_DY+2
	jz abl_slow
	iflong __g_trace+DL_DX, abl_fast
	iflong __g_trace+DL_DY, abl_fast
	jmp short abl_slow
abl_fast:
	dec bp
abl_slow:

	mov ax, __g_trace+DL_X
	neg ax
	mov trace_fractions, ah
	mov ax, __g_trace+DL_X+2
	adc ax, 0
	mov trace_x, ax
	mov ax, __g_trace+DL_Y
	neg ax
	mov trace_fractions+1, ah
	mov ax, __g_trace+DL_Y+2
	adc ax, 0
	mov trace_y, ax

	mov es, __g_lines+2
	mov ds, __g_blockmaplump+2
	cld

	; ds:si = list, es = segment of the lines, bp
abl_line:
	lodsw
	cmp ax, -1
	je abl_return_true
	imul bx, ax, LINE_SIZE
	add bx, ss:__g_lines
	mov ax, ss:_validcount
	cmp es:[bx+LINE_VALIDCOUNT], ax
	je abl_line				; line has already been checked
	mov es:[bx+LINE_VALIDCOUNT], ax
	push si
	test bp, bp
	jnz abl_callslow

	mov si, es:[bx+LINE_X1]
	mov di, es:[bx+LINE_Y1]
	call traceside
	push ax
	mov si, es:[bx+LINE_X2]
	mov di, es:[bx+LINE_Y2]
	call traceside
	pop cx
	pop si
	cmp ax, cx
	je abl_line				; line isn't crossed

	push ds
	push es
	push ss
	pop ds
	mov ax, bx
	mov dx, es
	call P_AddLineIntercept_
abl_called:
	pop es
	pop ds
	test al, al
	jnz abl_line
	jmp short abl_return	; return false

abl_callslow:
	pop si
	push ds
	push es
	push ss
	pop ds
	mov ax, bx
	mov dx, es
	call PIT_AddLineIntercepts_
	jmp abl_called

abl_return_true:
	mov al, 1
abl_return:
	push ss
	pop ds
	pop es
	pop bp
	pop di
	pop si
	pop cx
	pop bx
	ret
P_BlockLineIntercepts_ endp

; P_PointOnDivlineSide for _g_trace and a point with integer coordinates
;
; input:
;   si = x
;   di = y
;
; output:
;   ax = 0 (front) or 1 (back), changes cx, dx, si, di
traceside proc near
	sub si, ss:trace_x
	sub di, ss:trace_y

	; Try to quickly decide by looking at sign bits
	mov ax, si
	xor ax, ss:__g_trace+DL_DY+2
	mov cx, ss:__g_trace+DL_DX+2
	mov dx, di
	xor dx, cx
	xor dx, ax
	jns trs_calculate
	rol ax, 1
	and ax, 1				; is it dy ^ x < 0?
	ret

trs_calculate:
	mov ax, word ptr ss:trace_fractions
	mov dx, ss:__g_trace+DL_DY+2
	push bx
	call crossproduct
	pop bx
	mov ax, 0
	jl trs_front
	inc ax
trs_front:
	ret
traceside endp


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
	sub sp, BI_WIDTH-BI_FUNC
	push bx
	push cx
	push si
	push di
	push es

	les bx, dword ptr _tmthing
	mov si, es:[bx+MOBJ_RADIUS+2]
	mov [bp-BI_RADIUS], si
	add si, MAXRADIUS

	thingblocks _tmx, __g_bmaporgx, __g_bmapwidth, bti_return_true
	mov [bp-BI_COLUMNS], bx
	mov di, ax
	thingblocks _tmy, __g_bmaporgy, __g_bmapheight, bti_return_true
	mov [bp-BI_ROWS], bx

	mov bx, __g_bmapwidth
	mul bx
	add ax, di
	shl ax, 2
	add ax, __g_blocklinks
	mov [bp-BI_X], ax
	shl bx, 2
	mov [bp-BI_WIDTH], bx
	mov cx, [bp-BI_RADIUS]	; cx stays the same, func keeps it too
	mov es, __g_blocklinks+2

bti_column:
	mov ax, [bp-BI_ROWS]
	mov [bp-BI_COUNT], ax
	mov bx, [bp-BI_X]
	add word ptr [bp-BI_X], 4

bti_row:
	mov ax, es:[bx]
	or ax, es:[bx+2]
	jnz bti_things

bti_endofblock:
	add bx, [bp-BI_WIDTH]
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

bti_things:
	mov [bp-BI_BLOCK], bx
	les bx, es:[bx]
	jmp short bti_thing

bti_blockdone:
	mov bx, [bp-BI_BLOCK]
	mov es, __g_blocklinks+2
	jmp bti_endofblock

bti_next:
	les bx, es:[bx+MOBJ_BNEXT]
	mov ax, es
	or ax, bx
	jz bti_blockdone

; es:bx = thing
bti_thing:
	test byte ptr es:[bx+MOBJ_FLAGS], MF_SOLID or MF_SPECIAL or MF_SHOOTABLE
	jz bti_next

	; Most things are too far away. Their distance is > blockdist if the
	; distance between the high words is, else calculate it.
	mov di, es:[bx+MOBJ_RADIUS+2]
	add di, cx				; blockdist, an integer
	mov si, di
	shl si, 1
	mov ax, es:[bx+MOBJ_X+2]
	sub ax, _tmx+2
	add ax, di
	cmp ax, si
	ja bti_next
	mov ax, es:[bx+MOBJ_Y+2]
	sub ax, _tmy+2
	add ax, di
	cmp ax, si
	ja bti_next

	mov ax, es:[bx+MOBJ_X]
	mov dx, es:[bx+MOBJ_X+2]
	sub ax, _tmx
	sbb dx, _tmx+2
	jns bti_xpositive
	neg dx
	neg ax
	sbb dx, 0
bti_xpositive:
	cmp dx, di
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
	cmp dx, di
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

	jmp bti_next
P_BoxThingsIterator_ endp


; Puts thing ds:si at the start of list es:di
linkthing macro next, prev
	local first
	mov ax, es:[di]
	mov dx, es:[di+2]
	mov [si+next], ax
	mov [si+next+2], dx
	mov [si+prev], di
	mov [si+prev+2], es
	mov es:[di], si
	mov es:[di+2], ds
	mov bx, ax
	or ax, dx
	jz first
	mov es, dx
	lea ax, [si+next]
	mov es:[bx+prev], ax
	mov es:[bx+prev+2], ds
first:
endm

; Removes thing ds:si from the list. es:di = its prev pointer
unlinkthing macro next, prev
	local last
	mov bx, [si+next]
	mov dx, [si+next+2]
	mov es:[di], bx
	mov es:[di+2], dx
	mov ax, bx
	or ax, dx
	jz last
	mov ax, es
	mov es, dx
	mov es:[bx+prev], di
	mov es:[bx+prev+2], ax
last:
endm


;
; void P_SetThingPosition(mobj_t __far* thing)
;
; input:
;   dx:ax = thing
;
	public P_SetThingPosition_
P_SetThingPosition_ proc far
	push bx
	push cx
	push si
	push di

	; link into subsector
	mov si, ax
	push dx
	mov es, dx
	mov ax, es:[si+MOBJ_X]
	mov dx, es:[si+MOBJ_X+2]
	mov bx, es:[si+MOBJ_Y]
	mov cx, es:[si+MOBJ_Y+2]
	push cs
	call near ptr R_PointInSubsector_
	pop ds
	mov [si+MOBJ_SUBSECTOR], ax
	mov [si+MOBJ_SUBSECTOR+2], dx
	test byte ptr [si+MOBJ_FLAGS], MF_NOSECTOR
	jnz stp_blockmap

	; invisible things don't go into the sector links
	mov es, dx
	mov bx, ax
	les di, es:[bx]
	add di, SECTOR_THINGLIST
	linkthing MOBJ_SNEXT, MOBJ_SPREV

	; When P_TryMove found no lines, the thing is only in this sector. If that's
	; the only one in the old list too, then P_CreateSecNodeList changes nothing.
	cmp ss:_boxisset, 0
	je stp_newlist
	cmp ss:_boxlines_count, 0
	jne stp_newlist
	les bx, dword ptr ss:__s_sector_list
	mov ax, es
	or ax, bx
	jz stp_newlist
	mov ax, [si+MOBJ_SPREV]
	sub ax, SECTOR_THINGLIST
	cmp ax, es:[bx+SECNODE_SECTOR]
	jne stp_newlist
	mov ax, [si+MOBJ_SPREV+2]
	cmp ax, es:[bx+SECNODE_SECTOR+2]
	jne stp_newlist
	mov ax, es:[bx+SECNODE_TNEXT]
	or ax, es:[bx+SECNODE_TNEXT+2]
	jnz stp_newlist
	mov [si+MOBJ_SECTORLIST], bx
	mov [si+MOBJ_SECTORLIST+2], es
	mov ss:__s_sector_list, ax
	mov ss:__s_sector_list+2, ax
	jmp short stp_blockmap

stp_newlist:
	mov ax, si
	mov dx, ds
	push ds
	push ss
	pop ds
	call P_CreateSecNodeList_
	pop ds

stp_blockmap:
	; inert things don't need to be in blockmap
	test byte ptr [si+MOBJ_FLAGS], MF_NOBLOCKMAP
	jnz stp_return
	mov ax, [si+MOBJ_X]
	sub ax, ss:__g_bmaporgx
	mov cx, [si+MOBJ_X+2]
	sbb cx, ss:__g_bmaporgx+2
	sar cx, MAPBTOFRAC
	cmp cx, ss:__g_bmapwidth
	jae stp_offmap
	mov ax, [si+MOBJ_Y]
	sub ax, ss:__g_bmaporgy
	mov ax, [si+MOBJ_Y+2]
	sbb ax, ss:__g_bmaporgy+2
	sar ax, MAPBTOFRAC
	cmp ax, ss:__g_bmapheight
	jae stp_offmap
	mul ss:__g_bmapwidth
	add ax, cx
	shl ax, 2
	les di, dword ptr ss:__g_blocklinks
	add di, ax
	linkthing MOBJ_BNEXT, MOBJ_BPREV

stp_return:
	push ss
	pop ds
	pop di
	pop si
	pop cx
	pop bx
	ret

stp_offmap:
	xor ax, ax
	mov [si+MOBJ_BNEXT], ax
	mov [si+MOBJ_BNEXT+2], ax
	mov [si+MOBJ_BPREV], ax
	mov [si+MOBJ_BPREV+2], ax
	jmp stp_return
P_SetThingPosition_ endp


;
; void P_UnsetThingPosition(mobj_t __far* thing)
;
; input:
;   dx:ax = thing
;
	public P_UnsetThingPosition_
P_UnsetThingPosition_ proc far
	push bx
	push si
	push di
	mov si, ax
	mov ds, dx

	test byte ptr [si+MOBJ_FLAGS], MF_NOSECTOR
	jnz utp_blockmap
	les di, [si+MOBJ_SPREV]
	unlinkthing MOBJ_SNEXT, MOBJ_SPREV

	; P_CreateSecNodeList and P_DelSeclist need the sector list
	xor ax, ax
	xchg ax, [si+MOBJ_SECTORLIST]
	mov ss:__s_sector_list, ax
	xor ax, ax
	xchg ax, [si+MOBJ_SECTORLIST+2]
	mov ss:__s_sector_list+2, ax

utp_blockmap:
	test byte ptr [si+MOBJ_FLAGS], MF_NOBLOCKMAP
	jnz utp_return
	les di, [si+MOBJ_BPREV]
	mov ax, es
	or ax, di
	jz utp_return			; it's off the map
	unlinkthing MOBJ_BNEXT, MOBJ_BPREV

utp_return:
	push ss
	pop ds
	pop di
	pop si
	pop bx
	ret
P_UnsetThingPosition_ endp


; Offset of a mobj_t's sector / size of a sector_t. The offset is a multiple of
; it, so it's halved and then multiplied with the inverse of 29 modulo 65536.
sectornum macro register
	sub register, __g_sectors
	shr register, 1
	imul register, register, 49717-65536
endm

; Sets the start, the end, the length and the bounding box of los for one axis
;
; input:
;   ds:si = t1
;   es:di = t2
;
; Changes ax, bx, cx, dx
sighttrace macro offs, position, low, high
	local backwards, done
	mov bx, [si+position]
	mov cx, [si+position+2]
	mov ss:_los+LOS_START+offs, bx
	mov ss:_los+LOS_START+offs+2, cx
	mov ax, es:[di+position]
	mov dx, es:[di+position+2]
	mov ss:_los+LOS_T2+offs, ax
	mov ss:_los+LOS_T2+offs+2, dx
	sub ax, bx
	sbb dx, cx
	mov ss:_los+LOS_DX+offs, ax
	mov ss:_los+LOS_DX+offs+2, dx
	js backwards
	mov ss:_los+LOS_BBOX+low*4, bx
	mov ss:_los+LOS_BBOX+low*4+2, cx
	add ax, bx
	adc dx, cx
	mov ss:_los+LOS_BBOX+high*4, ax
	mov ss:_los+LOS_BBOX+high*4+2, dx
	jmp short done
backwards:
	mov ss:_los+LOS_BBOX+high*4, bx
	mov ss:_los+LOS_BBOX+high*4+2, cx
	add ax, bx
	adc dx, cx
	mov ss:_los+LOS_BBOX+low*4, ax
	mov ss:_los+LOS_BBOX+low*4+2, dx
done:
endm

;
; boolean P_CheckSight(mobj_t __far* t1, mobj_t __far* t2)
;
; Returns true if a straight line between t1 and t2 is unobstructed.
;
; input:
;   dx:ax = t1
;   cx:bx = t2
;
; output:
;   al
;
	public P_CheckSight_
P_CheckSight_ proc far
	; the same things as the last time?
	cmp ax, sight_things
	jne cs_new
	cmp bx, sight_things+4
	jne cs_new
	cmp dx, sight_things+2
	jne cs_new
	cmp cx, sight_things+6
	jne cs_new
	mov al, sight_result
	ret

cs_new:
	mov sight_things, ax
	mov sight_things+2, dx
	mov sight_things+4, bx
	mov sight_things+6, cx
	push si
	push di
	push dx

	; Is the sight between their sectors rejected by the REJECT table?
	mov si, ax
	mov di, bx
	mov es, dx
	les bx, es:[si+MOBJ_SUBSECTOR]
	mov ax, es:[bx]
	sectornum ax
	mov es, cx
	les bx, es:[di+MOBJ_SUBSECTOR]
	mov bx, es:[bx]
	sectornum bx
	mul __g_numsectors
	add bx, ax
	mov ax, cx
	mov cl, bl
	sar bx, 3
	mov es, __g_rejectmatrix+2
	add bx, __g_rejectmatrix
	mov dl, es:[bx]
	mov es, ax
	and cl, 7
	shr dl, cl
	pop ds
	test dl, 1
	jz cs_notrejected
	xor ax, ax
	jmp cs_return

	; ds:si = t1, es:di = t2
cs_notrejected:
	; same subsector? obviously visible
	mov ax, [si+MOBJ_SUBSECTOR]
	cmp ax, es:[di+MOBJ_SUBSECTOR]
	jne cs_trace
	mov ax, [si+MOBJ_SUBSECTOR+2]
	cmp ax, es:[di+MOBJ_SUBSECTOR+2]
	jne cs_trace
	mov al, 1
	jmp cs_return

	; Look from the eyes of t1 to any part of t2
cs_trace:
	inc ss:_validcount

	; z + height - height / 4
	mov ax, [si+MOBJ_HEIGHT]
	mov dx, [si+MOBJ_HEIGHT+2]
	mov bx, ax
	mov cx, dx
	sar cx, 1
	rcr bx, 1
	sar cx, 1
	rcr bx, 1
	sub ax, bx
	sbb dx, cx
	add ax, [si+MOBJ_Z]
	adc dx, [si+MOBJ_Z+2]
	mov ss:_los+LOS_ZSTART, ax
	mov ss:_los+LOS_ZSTART+2, dx

	mov bx, es:[di+MOBJ_Z]
	mov cx, es:[di+MOBJ_Z+2]
	sub bx, ax
	sbb cx, dx
	mov ss:_los+LOS_BOTTOMSLOPE, bx
	mov ss:_los+LOS_BOTTOMSLOPE+2, cx
	add bx, es:[di+MOBJ_HEIGHT]
	adc cx, es:[di+MOBJ_HEIGHT+2]
	mov ss:_los+LOS_TOPSLOPE, bx
	mov ss:_los+LOS_TOPSLOPE+2, cx

	sighttrace 0, MOBJ_X, BOXLEFT, BOXRIGHT
	sighttrace 4, MOBJ_Y, BOXBOTTOM, BOXTOP

	push ss
	pop ds
	xor ax, ax
	mov _los+LOS_MINZ, ax
	mov _los+LOS_MINZ+2, 8000h
	dec ax
	mov _los+LOS_MAXZ, ax
	mov _los+LOS_MAXZ+2, 7fffh

	mov ax, _numnodes
	dec ax					; the head node is the last node output
	push cs
	call near ptr P_CrossBSPNode_

cs_return:
	push ss
	pop ds
	mov sight_result, al
	pop di
	pop si
	ret
P_CheckSight_ endp


; dx:ax = di * b - si * a, with the flags for jl. If the products have different
; signs then only the sign of dx is right, and dx isn't 0.
;
; a and b must not be 0. Changes si and di.
compareproducts macro a, b
	local calculate, done
	mov ax, di
	xor ax, b
	push ax
	xor ax, si
	xor ax, a
	pop ax
	jns calculate			; the products have the same sign
	test si, si
	jz calculate
	test di, di
	jz calculate
	mov dx, ax
	or dx, 1
	jmp short done
calculate:
	mov ax, si
	imul a
	xchg ax, di
	mov si, dx				; si:di = left
	imul b					; dx:ax = right
	sub ax, di
	sbb dx, si
done:
endm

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

	compareproducts dx, cx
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
	push bp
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
	ceil16 _los+LOS_T2
	mov sight_endx, ax
	ceil16 _los+LOS_T2+4
	mov sight_endy, ax

	mov sight_axis, 1
	mov ax, _los+LOS_DX
	or ax, _los+LOS_DX+2
	jz cbn_axis
	mov ax, _los+LOS_DY
	or ax, _los+LOS_DY+2
	jz cbn_axis
	mov sight_axis, 0
	mov sight_flat, 0
	cmp _los+LOS_DX+2, 0
	je cbn_flat
	cmp _los+LOS_DY+2, 0
	jne cbn_axis
cbn_flat:
	mov sight_flat, 1
cbn_axis:
	pop ax

	call crossnode
	mov al, 0
	jc cbn_return
	inc ax
cbn_return:
	pop es
	pop bp
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret
P_CrossBSPNode_ endp


; dx:ax = (y - node.y) * node.dx - (x - node.x) * node.dy, with the flags for jl
;
; input:
;   es:bx = node, cx = node.dx, bp = node.dy
nodeproduct macro x, y
	mov si, x
	sub si, es:[bx+NODE_X]
	mov di, y
	sub di, es:[bx+NODE_Y]
	compareproducts bp, cx
endm

; A node that's parallel to an axis.
;
; input:
;   ax = position of the node on the other axis
;   dx = > 0 if the low side is the back side, else < 0
;   startlo, endlo = floor of the start and the end of the trace
;   starthi, endhi = ceil of the start and the end of the trace
straightnode macro startlo, starthi, endlo, endhi
	local lowfront, startfront1, startfront2
	test dx, dx
	js lowfront
	cmp startlo, ax
	jge startfront1
	cmp endlo, ax
	jl cn_back
	jmp cn_crossfromback
startfront1:
	cmp endhi, ax
	jg cn_front
	jmp cn_crossfromfront
lowfront:
	cmp starthi, ax
	jle startfront2
	cmp endhi, ax
	jg cn_back
	jmp cn_crossfromback
startfront2:
	cmp endlo, ax
	jl cn_front
	jmp cn_crossfromfront
endm


cn_isubsector:
	jmp cn_subsector
cn_isvertical:
	jmp cn_vertical
cn_ishorizontal:
	jmp cn_horizontal

; The start of the trace is at the front of a node if it's on it. If the end is
; on a node, then the node is crossed.
;
; input:
;   ax = bspnum
;
; output:
;   carry if it's blocked, changes everything except ds
crossnode proc near
	mov es, _nodes+2
	test ax, ax
	js cn_isubsector

cn_node:
	imul bx, ax, NODE_SIZE
	add bx, _nodes
	mov cx, es:[bx+NODE_DX]
	mov dx, es:[bx+NODE_DY]
	jcxz cn_isvertical
	test dx, dx
	jz cn_ishorizontal

	mov bp, dx
	nodeproduct _los+LOS_START+2, _los+LOS_START+6
	jl cn_startfront
	or ax, dx
	jz cn_startfront
	nodeproduct _los+LOS_T2+2, _los+LOS_T2+6
	jl cn_crossfromback
	or ax, dx
	jz cn_crossfromback

cn_back:
	mov ax, es:[bx+NODE_CHILDREN+2]
	test ax, ax
	jns cn_node
	jmp cn_subsector

cn_startfront:
	nodeproduct _los+LOS_T2+2, _los+LOS_T2+6
	jge cn_crossfromfront

cn_front:
	mov ax, es:[bx+NODE_CHILDREN]
	test ax, ax
	jns cn_node
	jmp cn_subsector

	; the partition plane is crossed here
cn_crossfromback:
	push word ptr es:[bx+NODE_CHILDREN]
	mov ax, es:[bx+NODE_CHILDREN+2]
	jmp short cn_cross
cn_crossfromfront:
	push word ptr es:[bx+NODE_CHILDREN+2]
	mov ax, es:[bx+NODE_CHILDREN]
cn_cross:
	call crossnode			; cross the starting side
	pop ax
	jnc crossnode			; cross the ending side
	ret

cn_vertical:
	mov ax, es:[bx+NODE_X]
	straightnode _los+LOS_START+2, sight_x, _los+LOS_T2+2, sight_endx

cn_horizontal:
	mov dx, cx
	neg dx
	mov ax, es:[bx+NODE_Y]
	straightnode _los+LOS_START+6, sight_y, _los+LOS_T2+6, sight_endy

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
	mov bp, ax				; number of lines left
	imul si, word ptr es:[bx+SUB_FIRSTLINE], SEG_SIZE
	add si, __g_segs
	jmp short cn_next

cn_reload:
	mov si, sight_seg
cn_next:					; si = next seg
	dec bp
	js cn_passed

	mov es, __g_segs+2
	imul bx, word ptr es:[si+SEG_LINENUM], LINE_SIZE
	add si, SEG_SIZE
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
	mov sight_seg, si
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
	je cn_reload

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
	je cn_reload

	mov ax, bx
	mov dx, es
	mov bx, sight_seg
	sub bx, SEG_SIZE
	mov cx, __g_segs+2
	call P_CrossSightLine_
	test al, al
	jnz cn_reload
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
	jmp cn_reload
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
	sub di, sight_y
	cmp sight_flat, 0
	jne ts_flat
	compareproducts <word ptr _los+LOS_DY+2>, <word ptr _los+LOS_DX+2>
	jl ts_front
	or ax, dx
	jz ts_on
	mov al, 1
	ret
ts_flat:
	mov ax, si
	imul word ptr _los+LOS_DY+2
	xchg ax, di
	mov si, dx				; si:di = left
	imul word ptr _los+LOS_DX+2
	sub ax, di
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

	mov bx, offset DGROUP:__g_thinkerclasscap

rt_next:
	lds bx, dword ptr [bx+TH_NEXT]

; ds:bx = thinker
rt_loop:
	cmp word ptr [bx+TH_FUNCTION+2], THINKER_WAITING
	jne rt_notwaiting
rt_wait:
	dec word ptr [bx+MOBJ_TICS]
	jg rt_next
	jz rt_nextstate

	; it was -1
	inc word ptr [bx+MOBJ_TICS]

	; check for nightmare respawn
	cmp ss:__g_respawnmonsters, 0
	je rt_next
	cmp word ptr [bx+TH_FUNCTION], THINKER_STILL
	jne rt_next
	test word ptr [bx+MOBJ_FLAGS+2], MF_COUNTKILL_HIGH
	jz rt_next
	mov word ptr [bx+TH_FUNCTION], offset P_MobjThinker_
	mov word ptr [bx+TH_FUNCTION+2], seg P_MobjThinker_
	jmp short rt_call

rt_notwaiting:
	mov ax, [bx+TH_FUNCTION]
	cmp ax, offset P_MobjThinker_
	jne rt_other
	cmp word ptr [bx+TH_FUNCTION+2], seg P_MobjThinker_
	jne rt_other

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
	mov word ptr [bx+TH_FUNCTION], THINKER_STILL
	mov word ptr [bx+TH_FUNCTION+2], THINKER_WAITING
	jmp rt_wait

rt_other:
	or ax, [bx+TH_FUNCTION+2]
	jz rt_nofunction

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

; It has no function, and that's how the list ends
rt_nofunction:
	cmp bx, offset DGROUP:__g_thinkerclasscap
	jne rt_notlast
	mov ax, ds
	mov dx, ss
	cmp ax, dx
	jne rt_notlast

	pop es
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret

rt_notlast:
	jmp rt_next

; It's P_SetMobjState. Most states only change how the thing looks.
rt_nextstate:
	mov si, [bx+MOBJ_STATE]
	mov ax, ss:[si+STATE_NEXTSTATE]
	test ax, ax
	jz rt_setmobjstate		; S_NULL
	imul si, ax, STATE_SIZE
	add si, offset DGROUP:_states
	mov cx, ss:[si+STATE_ACTION]
	or cx, ss:[si+STATE_ACTION+2]
	jnz rt_setmobjstate
	mov cx, ss:[si+STATE_TICS]
	jcxz rt_setmobjstate
	mov [bx+MOBJ_TICS], cx
	mov [bx+MOBJ_STATE], si
	mov al, ss:[si+STATE_SPRITE]
	mov [bx+MOBJ_SPRITE], al
	mov ax, ss:[si+STATE_FRAME]
	mov [bx+MOBJ_FRAME], ax
	jmp rt_next

rt_setmobjstate:
	mov si, [bx+TH_NEXT]
	mov di, [bx+TH_NEXT+2]
	mov cx, bx
	mov dx, ds
	push ss
	pop ds
	mov bx, ax
	mov ax, cx
	push cs
	call near ptr P_SetMobjState_
	mov bx, si
	mov ds, di
	jmp rt_loop
P_RunThinkers_ endp


;
; boolean P_SetMobjState(mobj_t __far* mobj, statenum_t state)
;
; Returns true if the mobj is still present.
;
; input:
;   dx:ax = mobj
;   bx = state
;
; output:
;   al
;
	public P_SetMobjState_
P_SetMobjState_ proc far
	push si
	push di
	push es
	mov si, ax

sms_loop:
	mov es, dx
	test bx, bx
	jz sms_null
	imul di, bx, STATE_SIZE
	add di, offset DGROUP:_states
	mov es:[si+MOBJ_STATE], di
	mov ax, [di+STATE_TICS]
	mov es:[si+MOBJ_TICS], ax
	mov al, [di+STATE_SPRITE]
	mov es:[si+MOBJ_SPRITE], al
	mov ax, [di+STATE_FRAME]
	mov es:[si+MOBJ_FRAME], ax

	; Call action functions when the state is set
	mov ax, [di+STATE_ACTION]
	or ax, [di+STATE_ACTION+2]
	jz sms_noaction
	push dx
	test byte ptr __g_player+PLAYER_CHEATS, CF_ENEMY_ROCKETS
	jnz sms_cheat
sms_action:
	mov ax, si
	call dword ptr [di+STATE_ACTION]
sms_actiondone:
	pop dx
	mov es, dx
sms_noaction:
	mov bx, [di+STATE_NEXTSTATE]
	cmp word ptr es:[si+MOBJ_TICS], 0
	je sms_loop
	mov al, 1
sms_return:
	pop es
	pop di
	pop si
	ret

sms_null:
	mov es:[si+MOBJ_STATE], bx
	mov ax, si
	call P_RemoveMobj_
	xor ax, ax
	jmp sms_return

sms_cheat:
	push dx
	mov ax, si
	call P_IsRocketState_
	pop dx
	test al, al
	jz sms_action
	mov ax, si
	call A_CyberAttack_
	jmp sms_actiondone
P_SetMobjState_ endp


; Is dx:ax > 24.0? Then jump to label.
ifabove24 macro label
	local no
	cmp dx, 24
	jg label
	jne no
	test ax, ax
	jnz label
no:
endm

;
; boolean P_TryMove(mobj_t __far* thing, fixed_t x, fixed_t y)
;
; Attempt to move to a new position, crossing special lines.
; It starts with P_CheckBox.
;
; input:
;   dx:ax = thing
;   cx:bx = x
;   on the stack: y
;
; output:
;   al
;
TM_Y			equ 6		; [bp+TM_Y]
TM_THING		equ 4		; [bp-TM_THING]
TM_X			equ 8
TM_OLDX			equ 12
TM_OLDY			equ 16

	public P_TryMove_
P_TryMove_ proc far
	push bp
	mov bp, sp
	push dx
	push ax
	push cx
	push bx
	sub sp, TM_OLDY-TM_X
	push si
	push di
	push es

	mov _tmthing, ax
	mov _tmthing+2, dx
	mov si, ax
	mov es, dx
	mov ax, bx
	mov dx, cx
	mov bx, [bp+TM_Y]
	mov cx, [bp+TM_Y+2]
	call setbox

	xor ax, ax
	mov __g_ceilingline, ax
	mov __g_ceilingline+2, ax
	mov __g_numspechit, ax
	inc _validcount
	test byte ptr es:[si+MOBJ_FLAGS+1], MF_NOCLIP_HIGH
	jz ptm_clip
	mov _boxlines_count, -1	; the lines of this box aren't known
	call trymove_heights
	jmp ptm_move

ptm_no:
	xor ax, ax
	jmp ptm_return

	; Check things first, possibly picking things up.
ptm_clip:
	mov ax, offset PIT_CheckThing_
	mov dx, seg PIT_CheckThing_
	push cs
	call near ptr P_BoxThingsIterator_
	test al, al
	jz ptm_no

	call trymove_heights
	mov ax, offset PIT_CheckLine_
	mov dx, seg PIT_CheckLine_
	push cs
	call near ptr P_BoxLinesIterator_
	test al, al
	jz ptm_no

	les si, [bp-TM_THING]
	mov cx, es:[si+MOBJ_HEIGHT]
	mov bx, es:[si+MOBJ_HEIGHT+2]

	; does it fit?
	mov ax, __g_tmceilingz
	mov dx, __g_tmceilingz+2
	sub ax, __g_tmfloorz
	sbb dx, __g_tmfloorz+2
	sub ax, cx
	sbb dx, bx
	jl ptm_no

	; must it lower itself to fit?
	mov ax, __g_tmceilingz
	mov dx, __g_tmceilingz+2
	sub ax, es:[si+MOBJ_Z]
	sbb dx, es:[si+MOBJ_Z+2]
	sub ax, cx
	sbb dx, bx
	jl ptm_no

	; is it too big a step up?
	mov ax, __g_tmfloorz
	mov dx, __g_tmfloorz+2
	mov cx, ax
	mov bx, dx
	sub ax, es:[si+MOBJ_Z]
	sbb dx, es:[si+MOBJ_Z+2]
	ifabove24 ptm_no2

	; don't stand over a dropoff
	test byte ptr es:[si+MOBJ_FLAGS+1], MF_DROPOFF_HIGH
	jnz ptm_move
	mov ax, cx
	mov dx, bx
	sub ax, __g_tmdropoffz
	sbb dx, __g_tmdropoffz+2
	ifabove24 ptm_no2
	jmp short ptm_move

ptm_no2:
	jmp ptm_no

	; The move is ok, so unlink from the old position and link into the new one
ptm_move:
	mov ax, [bp-TM_THING]
	mov dx, [bp-TM_THING+2]
	push cs
	call near ptr P_UnsetThingPosition_

	les si, [bp-TM_THING]
	mov ax, __g_tmfloorz
	mov es:[si+MOBJ_FLOORZ], ax
	mov ax, __g_tmfloorz+2
	mov es:[si+MOBJ_FLOORZ+2], ax
	mov ax, __g_tmceilingz
	mov es:[si+MOBJ_CEILINGZ], ax
	mov ax, __g_tmceilingz+2
	mov es:[si+MOBJ_CEILINGZ+2], ax
	mov ax, __g_tmdropoffz
	mov es:[si+MOBJ_DROPOFFZ], ax
	mov ax, __g_tmdropoffz+2
	mov es:[si+MOBJ_DROPOFFZ+2], ax

	mov ax, [bp-TM_X]
	xchg ax, es:[si+MOBJ_X]
	mov [bp-TM_OLDX], ax
	mov ax, [bp-TM_X+2]
	xchg ax, es:[si+MOBJ_X+2]
	mov [bp-TM_OLDX+2], ax
	mov ax, [bp+TM_Y]
	xchg ax, es:[si+MOBJ_Y]
	mov [bp-TM_OLDY], ax
	mov ax, [bp+TM_Y+2]
	xchg ax, es:[si+MOBJ_Y+2]
	mov [bp-TM_OLDY+2], ax

	mov _boxisset, 1
	mov ax, si
	mov dx, es
	push cs
	call near ptr P_SetThingPosition_
	mov _boxisset, 0

	; if any special lines were hit, do the effect
	les si, [bp-TM_THING]
	test byte ptr es:[si+MOBJ_FLAGS+1], MF_NOCLIP_HIGH
	jnz ptm_yes
	dec __g_numspechit
	js ptm_yes
	inc __g_numspechit
	push word ptr [bp-TM_OLDY+2]
	push word ptr [bp-TM_OLDY]
	mov cx, [bp-TM_OLDX+2]
	mov bx, [bp-TM_OLDX]
	mov ax, si
	mov dx, es
	call P_CrossSpecialLines_
ptm_yes:
	mov al, 1

ptm_return:
	pop es
	pop di
	pop si
	mov sp, bp
	pop bp
	ret 4
P_TryMove_ endp


; P_SetHeights for P_TryMove
trymove_heights proc near
	mov ax, [bp-TM_X]
	mov dx, [bp-TM_X+2]
	mov bx, [bp+TM_Y]
	mov cx, [bp+TM_Y+2]
	push cs
	call near ptr R_PointInSubsector_
	mov es, dx
	mov bx, ax
	les bx, es:[bx]
	mov ax, es:[bx+SECTOR_FLOOR]
	mov __g_tmfloorz, ax
	mov __g_tmdropoffz, ax
	mov ax, es:[bx+SECTOR_FLOOR+2]
	mov __g_tmfloorz+2, ax
	mov __g_tmdropoffz+2, ax
	mov ax, es:[bx+SECTOR_CEILING]
	mov __g_tmceilingz, ax
	mov ax, es:[bx+SECTOR_CEILING+2]
	mov __g_tmceilingz+2, ax
	ret
trymove_heights endp


; dx:cx += di:ax * direction
movealong macro directions
	local negative, done
	cmp [bx+directions], bh
	je done
	jl negative
	add cx, ax
	adc dx, di
	jmp short done
negative:
	sub cx, ax
	sbb dx, di
done:
endm

;
; boolean P_Move(mobj_t __far* actor)
;
; Move in the current direction, returns false if the move is blocked.
;
; input:
;   dx:ax = actor
;
; output:
;   al
;
	public P_Move_
P_Move_ proc far
	push bx
	push cx
	push si
	push di
	push es
	mov si, ax
	mov es, dx
	mov bl, es:[si+MOBJ_MOVEDIR]
	xor bh, bh
	cmp bl, DI_NODIR
	je mov_blocked

	; di:ax = speed, times 47000 / 65536 for a diagonal
	mov al, es:[si+MOBJ_TYPE]
	xor ah, ah
	imul di, ax, MOBJINFO_SIZE
	mov di, [di+_mobjinfo+MOBJINFO_SPEED]
	xor ax, ax
	test bl, 1
	jz mov_straight
	mov ax, 47000
	mul di
	mov di, dx
mov_straight:

	mov cx, es:[si+MOBJ_Y]
	mov dx, es:[si+MOBJ_Y+2]
	movealong move_y
	push es
	push dx
	push cx
	mov cx, es:[si+MOBJ_X]
	mov dx, es:[si+MOBJ_X+2]
	movealong move_x
	mov bx, cx
	mov cx, dx
	mov ax, si
	mov dx, es
	push cs
	call near ptr P_TryMove_
	pop es
	test al, al
	jz mov_failed

	; fall more slowly, under gravity
	mov ax, es:[si+MOBJ_FLOORZ]
	mov es:[si+MOBJ_Z], ax
	mov ax, es:[si+MOBJ_FLOORZ+2]
	mov es:[si+MOBJ_Z+2], ax
	mov al, 1
mov_return:
	pop es
	pop di
	pop si
	pop cx
	pop bx
	ret

mov_failed:
	; open any specials
	cmp __g_numspechit, 0
	je mov_blocked
	mov ax, si
	mov dx, es
	call P_MoveBlocked_
	jmp mov_return

mov_blocked:
	xor ax, ax
	jmp mov_return
P_Move_ endp


; cx:ax = position of es:di - position of ds:si. dl = 0 or -1, the sign
; changes cx
behinddistance macro position
	local positive
	mov ax, es:[di+position]
	mov cx, es:[di+position+2]
	sub ax, [si+position]
	sbb cx, [si+position+2]
	mov dl, 0
	jns positive
	neg cx
	neg ax
	sbb cx, 0
	dec dx
positive:
endm

;
; int16_t P_IsBehindOctant(const mobj_t __far* actor, const mobj_t __far* mo)
;
; Is mo behind the back of the actor? Usually it's enough to know in which
; octant it is.
;
; input:
;   dx:ax = actor
;   cx:bx = mo
;
; output:
;   ax = 0 (no), 1 (yes) or 2 (unknown)
;
	public P_IsBehindOctant_
P_IsBehindOctant_ proc far
	push si
	push di
	push es
	mov ds, dx
	mov si, ax
	mov es, cx
	mov di, bx

	xor bx, bx				; index in octants
	behinddistance MOBJ_Y
	and dl, 16
	mov bl, dl
	push cx
	push ax
	behinddistance MOBJ_X
	and dl, 8
	or bl, dl
	pop di					; |y|
	pop dx
	cmp cx, dx
	jb ibo_steep
	ja ibo_flat
	cmp ax, di
	jbe ibo_steep
ibo_flat:
	or bl, 4
ibo_steep:
	mov ax, ss:[bx+word ptr octants]
	mov dx, ss:[bx+word ptr octants+2]
	sub ax, [si+MOBJ_ANGLE]
	sbb dx, [si+MOBJ_ANGLE+2]	; the angle is in dx:ax ... dx:ax + ANG45
	push ss
	pop ds

	; dx:ax - ANG270 <= ANG90 + ANG45?
	mov cx, dx
	add cx, 4000h
	cmp cx, 6000h
	jb ibo_no
	ja ibo_notfront
	test ax, ax
	jz ibo_no
ibo_notfront:
	; dx:ax - ANG90 - 1 < ANG90 + ANG45 - 1?
	sub ax, 1
	sbb dx, 4000h
	cmp dx, 5fffh
	jb ibo_yes
	ja ibo_unknown
	cmp ax, 0ffffh
	jb ibo_yes
ibo_unknown:
	mov ax, 2
	jmp short ibo_return
ibo_yes:
	mov ax, 1
	jmp short ibo_return
ibo_no:
	xor ax, ax
ibo_return:
	pop es
	pop di
	pop si
	ret
P_IsBehindOctant_ endp

PMINDA_TEXT ends
	end
