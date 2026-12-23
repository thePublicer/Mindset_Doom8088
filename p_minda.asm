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
MOBJ_SPRITE		equ 36
MOBJ_FRAME		equ 38
MOBJ_BNEXT		equ 40
MOBJ_BPREV		equ 44
MOBJ_SUBSECTOR	equ 48
MOBJ_FLOORZ		equ 52
MOBJ_RADIUS		equ 64
MOBJ_MOMX		equ 72
MOBJ_MOMY		equ 76
MOBJ_MOMZ		equ 80
MOBJ_TICS		equ 86
MOBJ_STATE		equ 88
MOBJ_FLAGS		equ 90
MOBJ_SECTORLIST	equ 110

MF_SPECIAL		equ 1
MF_SOLID		equ 2
MF_SHOOTABLE	equ 4
MF_NOSECTOR		equ 8
MF_NOBLOCKMAP	equ 16
MF_COUNTKILL_HIGH equ 40h	; high word of MF_COUNTKILL

; state_t
STATE_SPRITE	equ 0
STATE_FRAME		equ 1
STATE_TICS		equ 3
STATE_ACTION	equ 5
STATE_NEXTSTATE	equ 9
STATE_SIZE		equ 11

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
NODE_BBOX		equ 8
NODE_CHILDREN	equ 24
NODE_SIZE		equ 28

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
	extrn __g_sectors:word
	extrn __g_numsectors:word
	extrn __g_rejectmatrix:word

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

	; p_sight.c
	extrn _los:word

	; p_tick.c
	extrn __g_thinkerclasscap:word

	; info.c
	extrn _states:word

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
sight_endx		dw ?
sight_endy		dw ?
sight_seg		dw ?
sight_axis		db ?		; is the trace horizontal or vertical?
				db ?

; for R_RenderBSPNode
view_cos		dw ?		; viewcos / 4
view_sin		dw ?		; viewsin / 4
last_light	dw ?		; light level of the last sector
last_colormap	dw ?		; and its color map
_DATA ends

	extrn P_MobjThinker_:far
	extrn P_MobjBrainlessThinker_:far
	extrn P_SetMobjState_:far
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
	mov _tmx, ax
	mov __g_tmbbox+BOXLEFT*4, ax
	mov __g_tmbbox+BOXRIGHT*4, ax
	mov _tmx+2, dx
	mov _tmy, bx
	mov __g_tmbbox+BOXTOP*4, bx
	mov __g_tmbbox+BOXBOTTOM*4, bx
	mov _tmy+2, cx
	les si, dword ptr _tmthing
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
	pop si
	ret
P_SetBox_ endp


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
	add di, [bp-BI_RADIUS]			; blockdist, an integer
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

	xor cx, cx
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

;
; boolean P_IsSightRejected(mobj_t __far* t1, mobj_t __far* t2)
;
; Is the sight between the sectors of two things rejected by the REJECT table?
;
; input:
;   dx:ax = t1
;   cx:bx = t2
;
; output:
;   al
;
	public P_IsSightRejected_
P_IsSightRejected_ proc far
	push si
	mov si, ax
	mov es, dx
	les si, es:[si+MOBJ_SUBSECTOR]
	mov ax, es:[si]
	sectornum ax
	mov es, cx
	les bx, es:[bx+MOBJ_SUBSECTOR]
	mov bx, es:[bx]
	sectornum bx
	mul __g_numsectors
	add bx, ax
	mov cl, bl
	sar bx, 3
	les si, dword ptr __g_rejectmatrix
	mov al, es:[bx+si]
	and cl, 7
	shr al, cl
	and al, 1
	pop si
	ret
P_IsSightRejected_ endp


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
	mov ax, x
	sub ax, es:[bx+NODE_X]
	imul bp
	mov si, ax
	mov di, dx
	mov ax, y
	sub ax, es:[bx+NODE_Y]
	imul cx
	sub ax, si
	sbb dx, di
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

	mov bx, offset DGROUP:__g_thinkerclasscap

rt_next:
	lds bx, dword ptr [bx+TH_NEXT]

; ds:bx = thinker
rt_loop:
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

	dec word ptr [bx+MOBJ_TICS]
	jg rt_next
	js rt_forever			; it was -1
	jmp rt_nextstate

; It has no function, and that's how the list ends
rt_nofunction:
	cmp bx, offset DGROUP:__g_thinkerclasscap
	jne rt_next
	mov ax, ds
	mov dx, ss
	cmp ax, dx
	jne rt_next

	pop es
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret

rt_forever:
	inc word ptr [bx+MOBJ_TICS]

	; check for nightmare respawn
	cmp ss:__g_respawnmonsters, 0
	je rt_next
	test word ptr [bx+MOBJ_FLAGS+2], MF_COUNTKILL_HIGH
	jz rt_next
	jmp short rt_call

rt_notmobjthinker:
	cmp ax, offset P_MobjBrainlessThinker_
	jne rt_other
	cmp word ptr [bx+TH_FUNCTION+2], seg P_MobjBrainlessThinker_
	jne rt_other
	dec word ptr [bx+MOBJ_TICS]
	jg rt_next
	jz rt_nextstate
	inc word ptr [bx+MOBJ_TICS]	; it was -1
	jmp rt_next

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
