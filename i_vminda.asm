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
; Column and wall drawing for the Mindset and the Tandy 2000, for Open Watcom's
; assembler. VIEWWINDOWWIDTH must be defined: 30, 60 or 120, and TANDY2000 for
; the Tandy 2000.
;
; The columns are drawn with unrolled code, one block per screen row, so the
; row's offset is in the instruction and even and odd rows can differ: they
; swap the two colors of a dither pair, which makes a checkerboard.
; Drawing starts by calling the block of the first row. It ends with a RET
; that's put in the block after the last row, and taken out afterwards.
;
; On the Tandy 2000 a row has three planes. A color has six bytes: three for the
; even rows and three for the odd ones. See i_vt2000.c.
;
; R_StoreWallRange is here too, because it draws most of the columns.
;

.186

ifdef TANDY2000
if VIEWWINDOWWIDTH eq 120
PLANEPITCH		equ 120		; bytes per row of a plane in the back buffer
ODDCOLUMNS		equ 60		; from the even columns to the odd ones
else
PLANEPITCH		equ 60
endif
SCREENPITCH		equ PLANEPITCH * 3
DOTBYTES		equ 60		; bytes per line of the screen that are used
COLORMAP_PLANE	equ 256		; from one byte of a color to the next one
COLORMAP_ODD	equ 768
COLORMAPS_SIZE	equ 17 * 1536
else
SCREENPITCH		equ 120		; bytes per row of the back buffer
FUZZ_COLORMAP	equ 17 * 512	; see r_main.h
endif
VIEWHEIGHT		equ 128
CENTERY			equ VIEWHEIGHT / 2

ifdef TANDY2000
if VIEWWINDOWWIDTH eq 30
COLSHIFT equ 1				; 2 bytes, 16 dots per column
else
COLSHIFT equ 0				; 1 byte, 8 or 4 dots per column
endif
elseif VIEWWINDOWWIDTH eq 30
COLSHIFT equ 2				; 4 bytes, 8 pixels per column
elseif VIEWWINDOWWIDTH eq 60
COLSHIFT equ 1				; 2 bytes, 4 pixels per column
elseif VIEWWINDOWWIDTH eq 120
COLSHIFT equ 0				; 1 byte, 2 pixels per column
else
.err
endif

OPCODE_RET		equ 0c3h
OPCODE_JMP		equ 0ebh	; jmp short
OPCODE_SKIP		equ 0a8h	; test al, imm8, to not do a jmp short
OPCODE_PAIR		equ 089h	; mov [], r16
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

; texture_t
TEX_WIDTHMASK	equ 0
TEX_OVERLAPPED	equ 6
TEX_PATCHCOUNT	equ 7
TEX_PATCHES		equ 8

; texpatch_t
PATCH_ORIGINX	equ 0
PATCH_NUM		equ 4
PATCH_WIDTH		equ 6
PATCH_SIZE		equ 8

; patch_t
PATCH_IMAGEWIDTH equ 0
PATCH_LEFTOFFSET equ 4
PATCH_TOPOFFSET	equ 6
PATCH_COLUMNOFS	equ 8

; seg_t
SEG_X1			equ 0
SEG_Y1			equ 2
SEG_V2_X		equ 4
SEG_V2_Y		equ 6
SEG_OFFSET		equ 8
SEG_ANGLE		equ 10
SEG_SIDENUM		equ 12
SEG_LINENUM		equ 14
SEG_BACKSECTORNUM equ 17

; side_t
SIDE_XOFFSET	equ 4
SIDE_YOFFSET	equ 6
SIDE_TOP		equ 8
SIDE_BOTTOM		equ 10
SIDE_MIDDLE		equ 12
SIDE_SIZE		equ 14

; line_t
LINE_FLAGS		equ 26
LINE_R_VALIDCOUNT equ 30
LINE_R_FLAGS	equ 32
LINE_SIZE		equ 36

ML_TWOSIDED		equ 4
ML_DONTPEGTOP	equ 8
ML_DONTPEGBOTTOM equ 16
ML_MAPPED_HIGH	equ 1		; high byte of ML_MAPPED
RF_IGNORE		equ 8
RF_CLOSED		equ 16

; sector_t
SECTOR_FLOOR	equ 0
SECTOR_CEILING	equ 4
SECTOR_FLOORPIC	equ 44
SECTOR_CEILINGPIC equ 46
SECTOR_LIGHT	equ 48
SECTOR_SIZE		equ 58

NO_INDEX8		equ 0ffh

SKYFLATNUM		equ -2

; memblock_t
BLOCK_TAG		equ 4
PU_CACHE_RECENT	equ 5

; drawseg_t
DS_CURLINE		equ 0
DS_X1			equ 4
DS_X2			equ 6
DS_SCALE1		equ 8
DS_SCALE2		equ 12
DS_SCALESTEP	equ 16
DS_SILHOUETTE	equ 20
DS_BSILHEIGHT	equ 22
DS_TSILHEIGHT	equ 26
DS_SPRTOPCLIP	equ 30
DS_SPRBOTTOMCLIP equ 32
DS_MASKEDTEXTURECOL equ 34
DS_SIZE			equ 36

; vissprite_t, see r_draw.c
VIS_X1			equ 0
VIS_X2			equ 2
VIS_GX			equ 4
VIS_GY			equ 8
VIS_GZ			equ 12
VIS_STARTFRAC	equ 16
VIS_SCALE		equ 20
VIS_XISCALE		equ 24
VIS_TEXTUREMID	equ 28
VIS_FRACSTEP	equ 32
VIS_LUMP		equ 34
VIS_TOPOFFSET	equ 36
VIS_COLORMAP	equ 38
VIS_SIZE		equ 40
MAXVISSPRITES	equ 80

; mobj_t, see p_minda.asm
MOBJ_X			equ 12
MOBJ_Y			equ 16
MOBJ_Z			equ 20
MOBJ_ANGLE		equ 32
MOBJ_SPRITE		equ 36
MOBJ_FRAME		equ 38
MOBJ_FLAGS		equ 90
MF_SHADOW_HIGH	equ 4		; high word of MF_SHADOW
FF_FULLBRIGHT	equ 8000h

; spriteframe_t
SPRF_LUMP		equ 0
SPRF_FLIPMASK	equ 16
SPRF_ROTATE		equ 17
SPRF_SIZE		equ 18

MAXDRAWSEGS		equ 128
MAXOPENINGS		equ VIEWWINDOWWIDTH * 16

SIL_BOTTOM		equ 1
SIL_TOP			equ 2
SIL_BOTH		equ 3

KIND_SIMPLE		equ 0		; one patch
KIND_PATCHES	equ 1		; more patches next to each other
KIND_OVERLAPPED	equ 2		; overlapping patches

; See FindColumnCacheItem in r_draw.c.
MAX_CACHE_ENTRIES equ 128
MAX_CACHE_TRIES	equ 4
CACHE_HASH		equ 71
CACHE_STEP		equ 119

; Turns a column into the offset of its first byte in the back buffer.
columnoffset macro reg
	local even_column
ifdef TANDY2000
if VIEWWINDOWWIDTH eq 120
	shr reg, 1
	jnc even_column
	add reg, ODDCOLUMNS
even_column:
elseif COLSHIFT
	shl reg, COLSHIFT
endif
else
if COLSHIFT
	shl reg, COLSHIFT
endif
endif
endm


DGROUP group _DATA
_DATA segment word public 'DATA'
	extrn _screenSegment:word

	; r_draw.c
	extrn _floorclip:word
	extrn _ceilingclip:word
	extrn _solidcol:byte
	extrn _opencolumns:word
	extrn _fixedcolormap:word
	extrn _extralight:word
	extrn _floorplane_color:word
	extrn _ceilingplane_color:word
	extrn _rw_distance:word
	extrn _rw_stopx:word
	extrn _rw_scale:word
	extrn _rw_scalestep:word
	extrn _didsolidcol:byte
	extrn _maskedtexture:byte
	extrn _toptexture:word
	extrn _bottomtexture:word
	extrn _midtexture:word
	extrn _textoptexture:word
	extrn _texbottomtexture:word
	extrn _texmidtexture:word
	extrn _rw_midtexturemid:word
	extrn _rw_toptexturemid:word
	extrn _rw_bottomtexturemid:word
	extrn _rw_centerangle:word
	extrn _rw_offset:word
	extrn _rw_lightlevel:word
	extrn _maskedtexturecol:word
	extrn _topfrac:word
	extrn _topstep:word
	extrn _bottomfrac:word
	extrn _bottomstep:word
	extrn _pixhigh:word
	extrn _pixlow:word
	extrn _pixhighstep:word
	extrn _pixlowstep:word
	extrn _finetangentTable_part_3:word
	extrn _finetangentTable_part_4:word

	extrn __s_drawsegs:word
	extrn _ds_p:word
	extrn _curline:word
	extrn _linedef:word
	extrn _frontsector:word
	extrn _backsector:word
	extrn _viewx:word
	extrn _viewy:word
	extrn _viewz:word
	extrn _viewangle16:word
	extrn _rw_angle1:word
	extrn _rw_normalangle:word
	extrn _openings:word
	extrn _lastopening:word
	extrn _screenheightarray:word
	extrn _negonearray:word
	extrn _textureheight:word
	extrn _texturetranslation:word
	extrn _tantoangleTable:word
	extrn _viewangletoxTable:byte

	; r_things.c
	extrn _sprites:word

	; p_minda.asm
	extrn _sprite_tx:word
	extrn _sprite_tz:word

	; p_setup.c
	extrn __g_sides:word
	extrn __g_lines:word
	extrn __g_sectors:word

	; g_game.c
	extrn __g_gametic:word

	; m_menu.c
	extrn __g_gamma:word

	extrn _num_vissprite:word
	extrn _vissprites:byte
	extrn _spryscale:word
	extrn _sprtopscreen:word
	extrn _mfloorclip:word
	extrn _mceilingclip:word
ifndef TANDY2000
	extrn _fullcolormap:byte

	; i_vmind.c
	extrn __s_screen:dword

	; a_msfx.c
	extrn _msfx_playing:byte
	extrn _msfx_registers:byte
	extrn _msfx_voices:byte
else
	; a_pcfx.c
	extrn _PCFX_Sound:word
endif

	; a_taskmn.c
	extrn _tasks:byte
	extrn _taskServiceRate:word
	extrn _taskServiceCount:word
	extrn _OldInt8:word

	; tables.c
	extrn _xtoviewangleTable:word
	extrn _finesineTable_part_1:word

	; w_wad.c
	extrn _lumpcache:word

	; r_draw.c
	extrn _columnCacheEntries:word

; what renderloop needs to know about the top, middle or bottom texture
tier struc
tier_tex		dd ?		; texture_t __far*
tier_num		dw ?		; texture number
tier_mid		dd ?		; texturemid
tier_base		dw ?		; texturemid >> COLEXTRABITS
tier_mask		dw ?		; width mask
tier_lump		dw ?		; offset of the only patch in lumpcache, or for
							; overlapping patches the hash of the texture
tier_kind		db ?		; one of KIND_*
				db ?
; The patch of the last column, because the next one often needs it too. It's not
; for overlapping patches.
tier_first		dw ?		; its first column in the texture
tier_width		dw ?		; number of columns, 0 if there's no patch
tier_seg		dw ?		; segment of the patch
tier ends

midtier			tier <>
toptier			tier <>
bottomtier		tier <>

seg_x2			dw ?		; rw_x * 2
seg_stopx2		dw ?		; rw_stopx * 2
seg_dest		dw ?		; offset of the column in the back buffer
seg_textured	db ?
				db ?
seg_marks label word
seg_markfloor	db ?
seg_markceiling	db ?
ifdef TANDY2000
; six words for the bytes of the color, twice, and six bytes
seg_floor		dw 9 dup (?)
seg_ceiling		dw 9 dup (?)
seg_flat		dw 9 dup (?)
FLATBYTES		equ 12

if COLSHIFT eq 0
; Parts of floors and ceilings that wait for the column next to it, so they can
; be drawn together, see flatpair.
pend struc
pend_dest		dw ?		; -1 if there's nothing
pend_top		dw ?
pend_bottom		dw ?
pend ends

if VIEWWINDOWWIDTH eq 120
floor_pend		pend 2 dup (<-1, 0, 0>)	; for the even and the odd columns
ceiling_pend	pend 2 dup (<-1, 0, 0>)
else
floor_pend		pend <-1, 0, 0>
ceiling_pend	pend <-1, 0, 0>
endif
pair_colors		dw ?
endif
else
seg_floor		dw ?, ?		; colors for the even and the odd rows
seg_ceiling		dw ?, ?
endif
seg_texcol		dw ?
seg_fracstep	dw ?
seg_colormap	dw ?
seg_entry		dw ?		; where to start drawing

wall_start		dw ?
wall_count		dw ?		; number of columns
wall_angle		dw ?		; offset angle as an index of the sine table
wall_dist		dw ?		; distance to the first vertex
wall_side		dd ?		; side_t __far*
wall_rowoffset	dw ?
wall_flags		db ?		; flags of the line
wall_closed		db ?		; is it a closed door?

; heights, relative to viewz
wall_top		dw ?, ?
wall_bottom		dw ?, ?
wall_high		dw ?, ?
wall_low		dw ?, ?

seg_dcvars		dw 9 dup (?)	; draw_column_vars_t for the C functions
_DATA ends

	extrn _columnCache:far
	extrn R_ScaleFromGlobalAngleC_:far
	extrn R_GetTexture_:far
	extrn finesineapprox_:far
	extrn finecosineapprox_:far
	extrn FixedMul_:far
	extrn R_DrawSky_:far
	extrn R_DrawSegTextureColumn_:far
	extrn R_PointOnSegSide_:far
	extrn W_GetLumpByNum_:far
	extrn FixedReciprocal_:far
	extrn R_RenderMaskedSegRange_:far
ifdef TANDY2000
	extrn PCFX_Service_:far
endif

IVMINDA_TEXT segment word public 'CODE'
	assume cs:IVMINDA_TEXT, ds:DGROUP, ss:DGROUP


; one label per row, for the tables
blocklabel macro name, n
name&n label near
endm

blockaddress macro name, n
	dw offset name&n
endm


ifdef TANDY2000
; The color maps are here, because there's no room for them in DGROUP.
	public _colormaps
_colormaps label byte
	db COLORMAPS_SIZE dup (?)


; ss = back buffer, bp = column, es:si = source, ds:di = color map (ds = cs),
; dx = frac, cx = fracstep, bh = 0
texrow macro n
	blocklabel tex, %n
	mov bl, dh				; bl = hi byte of frac
	shr bl, 1				; 0 <= bl <= 127
	mov bl, es:[bx+si]		; bl = source[bl]
plane = 0
rept 3
	mov al, [bx+di+(n and 1)*COLORMAP_ODD+plane*COLORMAP_PLANE]
if COLSHIFT eq 0
	mov [bp+n*SCREENPITCH+plane*PLANEPITCH], al
else
	mov ah, al
	mov [bp+n*SCREENPITCH+plane*PLANEPITCH], ax
endif
plane = plane + 1
endm
	add dx, cx
endm
else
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
endif

textured label near
row = 0
rept VIEWHEIGHT
	texrow %row
row = row + 1
endm
	blocklabel tex, %row
	ret
	even

ifdef TANDY2000
; Draws rows of a texture, with the stack segment as the back buffer, because
; bp uses that without a prefix. Interrupts have to wait until it's done, but
; that's 2 ms at most. The stack is a few bytes behind the screen, see
; I_InitGraphicsHardwareSpecificCode in i_vt2000.c.
;
; input:
;   ax = address of the first row
;   the registers of texrow, but not ds, ss and bh
;
; Changes ax, bx and dx.
SCREENSTACK		equ SCREENPITCH * 160 + 16

tex_sp			dw ?

runtex macro
	local tex_done
	xor bx, bx
	cli
	mov cs:tex_sp, sp
	mov ss, _screenSegment
	mov sp, SCREENSTACK
	push cs
	pop ds
	push offset tex_done
	jmp ax
tex_done:
	mov ax, seg DGROUP
	mov ss, ax
	mov sp, cs:tex_sp
	mov ds, ax
	sti
endm
endif

textable label word
row = 0
rept VIEWHEIGHT + 1
	blockaddress tex, %row
row = row + 1
endm


ifdef TANDY2000
; ds = back buffer, di = column
; al, ah, cl = color, ch, dl, dh = color for odd rows, or for 2 bytes per column
; ax, cx, dx = color, bx, bp, si = color for odd rows
flatplanes macro n, r0, r1, r2
	mov [di+n*SCREENPITCH], r0
	mov [di+n*SCREENPITCH+PLANEPITCH], r1
	mov [di+n*SCREENPITCH+PLANEPITCH*2], r2
endm

flatrow macro n
	blocklabel flat, %n
if n and 1
if COLSHIFT eq 0
	flatplanes n, ch, dl, dh
else
	flatplanes n, bx, bp, si
endif
else
if COLSHIFT eq 0
	flatplanes n, al, ah, cl
else
	flatplanes n, ax, cx, dx
endif
endif
endm

; the same for two bytes
pairrow macro n
	blocklabel pair, %n
if n and 1
	flatplanes n, bx, bp, si
else
	flatplanes n, ax, cx, dx
endif
endm
else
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
endif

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

ifdef TANDY2000
if COLSHIFT eq 0
	assume ds:nothing
row = 0
rept VIEWHEIGHT
	pairrow %row
row = row + 1
endm
	blocklabel pair, %row
	ret
	even
	assume ds:DGROUP

pairtable label word
row = 0
rept VIEWHEIGHT + 1
	blockaddress pair, %row
row = row + 1
endm
endif
endif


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
	columnoffset bp
	mov di, [bx+DC_COLORMAP]
ifdef TANDY2000
	les si, dword ptr [bx+DC_SOURCE]
	pop ax
	runtex
else
	mov es, _screenSegment
	lds si, dword ptr [bx+DC_SOURCE]
	pop ax
	xor bx, bx
	call ax

	push ss
	pop ds
endif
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


ifdef TANDY2000
; Gets the bytes of a color ready for drawflat.
;
; input:
;   si = color, an offset in _colormaps
;   di = where to put the bytes: seg_floor, seg_ceiling or seg_flat
;
; Changes ax.
loadflat proc near
i = 0
rept 6
	mov al, cs:[si+i*COLORMAP_PLANE]
if COLSHIFT eq 0
	mov [di+i+FLATBYTES], al
endif
	mov ah, al
	mov [di+i*2], ax
i = i + 1
endm
	ret
loadflat endp


if COLSHIFT eq 0
; Draws rows ax to bx (ax <= bx) of two columns with their bytes next to each
; other. di is the even one.
drawpair proc near
	push cx
	push dx
	shl bx, 1
	mov bp, cs:[bx+pairtable+2]
	mov byte ptr cs:[bp], OPCODE_RET
	push bp
	xchg bx, ax
	shl bx, 1
	mov bx, cs:[bx+pairtable]
	mov seg_entry, bx
	mov ax, [si]
	mov cx, [si+2]
	mov dx, [si+4]
	mov bx, [si+6]
	mov bp, [si+8]
	mov si, [si+10]
	mov ds, _screenSegment
	call word ptr ss:seg_entry
	push ss
	pop ds
	pop bp
	mov byte ptr cs:[bp], OPCODE_PAIR
	pop dx
	pop cx
	ret
drawpair endp


; Draws rows ax to bx (ax <= bx) of a floor or a ceiling, or lets them wait for
; the column with the byte next to it. Nearly always most of the rows are the
; same, and two bytes take as long as one.
;
; input:
;   si = color
;   bp = floor_pend or ceiling_pend
;
; Changes ax, bx, si, di and bp.
flatpair proc near
	mov di, seg_dest
if VIEWWINDOWWIDTH eq 120
	cmp di, ODDCOLUMNS
	jb pair_even_column
	add bp, size pend
pair_even_column:
endif
	test di, 1
	jnz pair_second

	; is there a column to wait for?
	mov di, seg_x2
if VIEWWINDOWWIDTH eq 120
	add di, 2 * 2
else
	add di, 1 * 2
endif
	cmp di, seg_stopx2
	mov di, seg_dest
	jge pair_single
	mov [bp].pend_dest, di
	mov [bp].pend_top, ax
	mov [bp].pend_bottom, bx
	ret
pair_single:
	jmp drawflat

pair_second:
	cmp [bp].pend_dest, -1
	je pair_single
	mov [bp].pend_dest, -1
	mov pair_colors, si
	push cx
	push dx
	mov cx, [bp].pend_top
	mov dx, [bp].pend_bottom

	; ax to bx is the column at di, cx to dx is the one at di-1
	cmp ax, dx
	jg pair_apart
	cmp cx, bx
	jg pair_apart

	cmp ax, cx
	je pair_top_done
	jl pair_top_second
	dec di						; cx to ax-1
	push ax
	push bx
	mov bx, ax
	dec bx
	mov ax, cx
	call drawflat
	pop bx
	pop ax
	inc di
	jmp short pair_top_done
pair_top_second:				; ax to cx-1
	push bx
	mov bx, cx
	dec bx
	call drawflat
	pop bx
	mov ax, cx
pair_top_done:

	cmp bx, dx
	je pair_bottom_done
	mov si, pair_colors
	jl pair_bottom_first
	push ax						; dx+1 to bx
	mov ax, dx
	inc ax
	call drawflat
	pop ax
	mov bx, dx
	jmp short pair_bottom_done
pair_bottom_first:				; bx+1 to dx
	dec di
	push ax
	push bx
	mov ax, bx
	inc ax
	mov bx, dx
	call drawflat
	pop bx
	pop ax
	inc di
pair_bottom_done:

	pop dx
	pop cx
	mov si, pair_colors
	dec di
	jmp drawpair

pair_apart:
	call drawflat
	mov si, pair_colors
	dec di
	mov ax, cx
	mov bx, dx
	pop dx
	pop cx
	jmp drawflat
flatpair endp


; Draws the rows that were waiting for this column, but it had no rows for them.
flushpend macro name, colors
	mov di, [bx+name.pend_dest]
	mov [bx+name.pend_dest], -1
	push bx
	mov ax, [bx+name.pend_top]
	mov si, offset DGROUP:colors
	mov bx, [bx+name.pend_bottom]
	call drawflat
	pop bx
endm
endif


; Draws rows ax to bx (ax <= bx) of a column in one color.
;
; input:
;   si = color, filled in by loadflat
;   di = column
;
; Changes ax, bx, bp and si.
drawflat proc near
	push cx
	push dx
	shl bx, 1
	mov bp, cs:[bx+flattable+2]
	mov byte ptr cs:[bp], OPCODE_RET
	push bp
	xchg bx, ax
	shl bx, 1
	mov bx, cs:[bx+flattable]
	mov seg_entry, bx
if COLSHIFT eq 0
	mov ax, [si+FLATBYTES]
	mov cx, [si+FLATBYTES+2]
	mov dx, [si+FLATBYTES+4]
else
	mov ax, [si]
	mov cx, [si+2]
	mov dx, [si+4]
	mov bx, [si+6]
	mov bp, [si+8]
	mov si, [si+10]
endif
	mov ds, _screenSegment
	call word ptr ss:seg_entry
	push ss
	pop ds
	pop bp
	mov byte ptr cs:[bp], OPCODE_FLAT
	pop dx
	pop cx
	ret
drawflat endp


; void R_DrawColumnFlat(uint8_t color, const draw_column_vars_t *dcvars)
; The color is one of Doom's colors.
;
; input:
;   al = color
;   dx = dcvars

	public R_DrawColumnFlat_
R_DrawColumnFlat_ proc far
	push bx
	push si
	push di
	push bp
	mov bx, dx
	mov dx, [bx+DC_YH]
	cmp dx, [bx+DC_YL]
	jl flat_nothing

	xor ah, ah
	add ax, offset _colormaps
	mov si, ax
	mov di, offset DGROUP:seg_flat
	call loadflat
	mov si, di
	mov di, [bx+DC_X]
	columnoffset di
	mov ax, [bx+DC_YL]
	mov bx, dx
	call drawflat

flat_nothing:
	pop bp
	pop di
	pop si
	pop bx
	ret
R_DrawColumnFlat_ endp

else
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
	columnoffset di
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
endif


; Fills in a tier for renderloop.
settier macro name, texptr, texnum, texmid
	local done, not_overlapped
	les di, dword ptr texptr
	mov word ptr name.tier_tex, di
	mov word ptr name.tier_tex+2, es
	mov ax, texnum
	mov name.tier_num, ax
	mov ax, texmid
	mov dx, texmid+2
	mov word ptr name.tier_mid, ax
	mov word ptr name.tier_mid+2, dx
	shl ax, 1
	rcl dx, 1
	mov al, ah
	mov ah, dl
	mov name.tier_base, ax
	mov ax, es:[di+TEX_WIDTHMASK]
	mov name.tier_mask, ax
	cmp byte ptr es:[di+TEX_OVERLAPPED], 0
	je not_overlapped
	mov ax, name.tier_num
	imul ax, ax, CACHE_HASH
	mov name.tier_lump, ax
	mov al, KIND_OVERLAPPED
	jmp short done
not_overlapped:
	mov al, KIND_PATCHES
	cmp byte ptr es:[di+TEX_PATCHCOUNT], 1
	jne done
	mov ax, es:[di+TEX_PATCHES+PATCH_NUM]
	shl ax, 2
	add ax, _lumpcache
	mov name.tier_lump, ax
	mov al, KIND_SIMPLE
done:
	mov name.tier_kind, al
	mov name.tier_width, 0
endm


; C code can load lumps, and then patches may move.
forgetpatches macro
	xor ax, ax
	mov midtier.tier_width, ax
	mov toptier.tier_width, ax
	mov bottomtier.tier_width, ax
endm


; Adds a 32-bit step to a 32-bit variable. The step is in the instructions.
addstep macro var, name
	add word ptr var, 1234h
name&_lo label near
	adc word ptr var+2, 1234h
name&_hi label near
endm

setstep macro var, name
	mov ax, var
	mov word ptr cs:[name&_lo-2], ax
	mov ax, var+2
	mov word ptr cs:[name&_hi-2], ax
endm


; Jumps to target, or doesn't. Which one is decided by setswitch, because looking
; at a variable in every column takes a lot longer.
switch macro name, target
name label byte
	jmp short target
endm

; Changes al. If the zero flag is set, the switch will jump.
setswitch macro name
	local jumps
	mov al, OPCODE_JMP
	jz jumps
	mov al, OPCODE_SKIP
jumps:
	mov cs:name, al
endm

; The same for a near jump that always jumps, but to different places.
; It's the number of bytes from the end of the jump.
setjump macro name, target
	mov word ptr cs:[name+1], offset target - offset name - 3
endm


; Draws rows ax to bx (ax <= bx) of a floor or a ceiling.
; Changes ax and bx.
ifdef TANDY2000
flatcolumn macro colors, waiting
	push si
	push di
	mov si, offset DGROUP:colors
if COLSHIFT eq 0
	mov bp, offset DGROUP:waiting
	call flatpair
else
	mov di, seg_dest
	call drawflat
endif
	pop di
	pop si
endm
else
flatcolumn macro colors, waiting
	push si
	push di
	push cx
	shl bx, 1
	mov si, cs:[bx+flattable+2]
	mov byte ptr cs:[si], OPCODE_RET
	xchg bx, ax
	shl bx, 1
	mov di, seg_dest
	mov ax, colors
	mov cx, colors+2
	mov ds, _screenSegment
	call word ptr cs:[bx+flattable]
	push ss
	pop ds
	mov byte ptr cs:[si], OPCODE_FLAT
	pop cx
	pop di
	pop si
endm
endif


; Draws the walls, the floor and the ceiling of a range of columns.
; It does the same as R_RenderSegLoop in r_draw.c, with one difference: there
; R_DrawSky changes the color map of the wall below the sky to full bright.
;
; input:
;   ax = rw_x, less than rw_stopx
;   seg_textured, seg_markfloor, seg_markceiling
;
; Changes all registers but ds and ss.

renderloop proc near
	mov bx, ax
	columnoffset ax
	mov seg_dest, ax
	shl bx, 1
	mov seg_x2, bx
	mov ax, _rw_stopx
	shl ax, 1
	mov seg_stopx2, ax

ifdef TANDY2000
	mov si, _floorplane_color
	mov di, offset DGROUP:seg_floor
	call loadflat
	mov si, _ceilingplane_color
	mov di, offset DGROUP:seg_ceiling
	call loadflat
else
	mov al, byte ptr _floorplane_color
	mov ah, al
	mov seg_floor, ax
	rol ax, 4
	mov seg_floor+2, ax
	mov al, byte ptr _ceilingplane_color
	mov ah, al
	mov seg_ceiling, ax
	rol ax, 4
	mov seg_ceiling+2, ax
endif

	; round up
	mov ax, 0ffffh
	add _topfrac, ax
	adc _topfrac+2, 0

	setstep _topstep, topstep
	setstep _bottomstep, bottomstep

	mov ax, _rw_lightlevel
	call R_LoadColorMap_
	mov seg_colormap, ax

	; What is the same for all columns is put in the code
	cmp seg_markceiling, 0
	setswitch switch_ceiling
	cmp seg_markfloor, 0
	setswitch switch_floor
	mov ax, seg_stopx2
	mov word ptr cs:[stop_x2-2], ax

	cmp seg_textured, 0
	jne init_textured
	setjump jump_textured, tiers
	jmp init_no_mid
init_textured:
	setjump jump_textured, texture_column
	setstep _rw_scalestep, scalestep

	; rw_distance is seldom negative
	mov ax, _rw_distance
	xor ax, cs:tangent_sign
	jns tangent_sign_ok
	xor cs:tangent_sign, ax
	cmp _rw_distance, 0
	mov al, OPCODE_JMP
	jl tangent_negative
	mov al, OPCODE_SKIP
tangent_negative:
	mov cs:switch_tangent_1, al
	mov cs:switch_tangent_2, al
	mov cs:switch_tangent_steep, al
tangent_sign_ok:

	cmp _midtexture, 0
	je init_no_mid
	settier midtier, _texmidtexture, _midtexture, _rw_midtexturemid
	mov cs:switch_mid, OPCODE_SKIP
	jmp seg_column

init_no_mid:
	mov cs:switch_mid, OPCODE_JMP
	mov ax, offset top_done - offset jump_top - 3
	cmp seg_markceiling, 0
	je init_top
	mov ax, offset no_top - offset jump_top - 3
init_top:
	cmp _toptexture, 0
	jne init_toptier
	jmp init_bottom
init_toptier:
	settier toptier, _textoptexture, _toptexture, _rw_toptexturemid
	setstep _pixhighstep, pixhighstep
	mov ax, offset top_tier - offset jump_top - 3
init_bottom:
	mov word ptr cs:[jump_top+1], ax

	mov ax, offset bottom_done - offset jump_bottom - 3
	cmp seg_markfloor, 0
	je init_no_bottom
	mov ax, offset no_bottom - offset jump_bottom - 3
init_no_bottom:
	cmp _bottomtexture, 0
	jne init_bottomtier
	jmp init_marks
init_bottomtier:
	settier bottomtier, _texbottomtexture, _bottomtexture, _rw_bottomtexturemid
	setstep _pixlowstep, pixlowstep
	mov ax, 0ffffh				; round up
	add _pixlow, ax
	adc _pixlow+2, 0
	mov ax, offset bottom_tier - offset jump_bottom - 3
init_marks:
	mov word ptr cs:[jump_bottom+1], ax

	cmp seg_marks, 0
	setswitch switch_marks
	cmp _maskedtexture, 1		; sets the carry flag if there's none
	mov al, OPCODE_JMP
	jnc init_masked
	mov al, OPCODE_SKIP
init_masked:
	mov cs:switch_masked, al

	; si = ceilingclip, di = floorclip, cx = yl, dx = yh
seg_column:
	mov bx, seg_x2
	mov si, [bx+_ceilingclip]
	mov di, [bx+_floorclip]
	mov cx, _topfrac+2
	mov dx, _bottomfrac+2

	; no space above wall?
	lea ax, [si+1]
	cmp cx, ax
	jge yl_ok
	mov cx, ax
yl_ok:

	switch switch_ceiling, ceiling_done
	mov bx, cx
	cmp bx, di
	jle ceiling_clipped
	mov bx, di
ceiling_clipped:
	dec bx
	mov si, bx
	cmp ax, bx
	jg ceiling_done
	cmp _ceilingplane_color, -2
	je ceiling_sky
	flatcolumn seg_ceiling, ceiling_pend
	jmp short ceiling_done

ceiling_sky:
	mov seg_dcvars+DC_YL, ax
	mov seg_dcvars+DC_YH, bx
	mov ax, seg_x2
	shr ax, 1
	mov seg_dcvars+DC_X, ax
	mov ax, offset DGROUP:seg_dcvars
	call R_DrawSky_
	forgetpatches

ceiling_done:
	lea ax, [di-1]
	cmp dx, ax
	jle yh_ok
	mov dx, ax
yh_ok:

	switch switch_floor, floor_done
	mov bx, dx
	cmp bx, si
	jge floor_clipped
	mov bx, si
floor_clipped:
	inc bx
	mov di, bx
	cmp bx, ax
	jg floor_done
	xchg ax, bx
	flatcolumn seg_floor, floor_pend
floor_done:

jump_textured label byte
	jmp near ptr tiers			; or texture_column

	; seg_texcol = rw_offset + or - ((rw_distance * finetangent(angle)) >> FRACBITS)
texture_column:
	mov bp, dx
	mov bx, seg_x2
	mov bx, [bx+_xtoviewangleTable]
	add bx, _rw_centerangle
	shr bx, 3
	cmp bx, 2048
	jge tangent_right
	cmp bx, 1024
	jl tangent_0

	neg bx						; 1024 <= angle < 2048
	shl bx, 1
	mov ax, [bx+_finetangentTable_part_3+2*2047]
	mul _rw_distance
	switch switch_tangent_1, tangent_1_negative
tangent_1_ok:
	add dx, _rw_offset
	mov seg_texcol, dx
	jmp short scale_column

tangent_1_negative:
	sub dx, [bx+_finetangentTable_part_3+2*2047]
	jmp tangent_1_ok

tangent_2_negative:
	sub dx, [bx+_finetangentTable_part_3-2*2048]
	jmp tangent_2_ok

tangent_0:						; 0 <= angle < 1024
	neg bx
	add bx, 1023
	call tangent_steep
	add dx, _rw_offset
	mov seg_texcol, dx
	jmp short scale_column

tangent_3:						; 3072 <= angle < 4096
	sub bx, 3072
	call tangent_steep
	mov ax, _rw_offset
	sub ax, dx
	mov seg_texcol, ax
	jmp short scale_column

tangent_right:
	cmp bx, 3072
	jge tangent_3

	shl bx, 1					; 2048 <= angle < 3072
	mov ax, [bx+_finetangentTable_part_3-2*2048]
	mul _rw_distance
	switch switch_tangent_2, tangent_2_negative
tangent_2_ok:
	mov ax, _rw_offset
	sub ax, dx
	mov seg_texcol, ax

	; seg_fracstep = FixedReciprocal(rw_scale) >> COLEXTRABITS
	; That's 0xffffffff / rw_scale / 128 = 0x01ffffff / rw_scale.
scale_column:
	mov bx, _rw_scale
	cmp _rw_scale+2, 0
	jne scale_big
	mov dx, 01ffh
	cmp bx, dx
	jbe scale_tiny				; the result doesn't fit in 16 bits
	mov ax, 0ffffh
	div bx

scale_done:
	mov seg_fracstep, ax
	mov dx, bp
	addstep _rw_scale, scalestep

	; draw the wall tiers
	switch switch_mid, tiers
	mov bx, offset DGROUP:midtier
	call drawtier
	mov si, VIEWHEIGHT
	mov di, -1
	jmp column_end

	; Only the lowest 16 bits
scale_tiny:
	push cx
	mov ax, 0ffffh
	xor dx, dx
	div bx
	mov cx, ax
	mov ax, 0ffffh
	div bx
	shl ax, 1					; cx:ax >>= 7
	rcl cx, 1
	mov al, ah
	mov ah, cl
	pop cx
	jmp scale_done

	; see FixedReciprocalBig in m_fixwc.asm
scale_big:
	push cx
	push si
	push di
	mov cx, _rw_scale+2
	mov di, cx
	mov si, bx
	mov ax, 0ffffh
	mov dx, ax
scale_shift:
	shr dx, 1
	shr cx, 1
	rcr bx, 1
	jnz scale_shift				; rcr doesn't change ZF
	div bx
	mov cx, ax
	mul di
	not ax
	mov bx, ax
	mov ax, cx
	mul si
	mov ax, cx
	sub bx, dx
	sbb dx, dx
	add ax, dx
	shr ax, 7
	pop di
	pop si
	pop cx
	jmp scale_done

	; two sided line
tiers:
jump_top label byte
	jmp near ptr top_done		; or no_top, or top_tier

top_tier:
	mov ax, _pixhigh+2
	addstep _pixhigh, pixhighstep
	cmp ax, di
	jl top_clipped
	lea ax, [di-1]
top_clipped:
	mov si, cx
	dec si
	cmp ax, cx
	jl top_done
	mov si, ax
	push si
	push di
	push dx
	mov dx, ax
	mov bx, offset DGROUP:toptier
	call drawtier
	pop dx
	pop di
	pop si
	jmp short top_done

no_top:
	mov si, cx
	dec si
top_done:

jump_bottom label byte
	jmp near ptr bottom_done	; or no_bottom, or bottom_tier

bottom_tier:
	mov ax, _pixlow+2
	addstep _pixlow, pixlowstep
	cmp ax, si
	jg bottom_clipped
	lea ax, [si+1]
bottom_clipped:
	mov di, dx
	inc di
	cmp ax, dx
	jg bottom_done
	mov di, ax
	push si
	push di
	mov cx, ax
	mov bx, offset DGROUP:bottomtier
	call drawtier
	pop di
	pop si
	jmp short bottom_done

	; save the texture column for backdrawing of masked mid texture
save_texcol:
	mov bx, _maskedtexturecol
	add bx, seg_x2
	mov ax, seg_texcol
	mov [bx], ax
	jmp column_end

no_bottom:
	mov di, dx
	inc di
bottom_done:

	; is there nothing left to see through this column?
	switch switch_marks, not_solid
	lea ax, [si+1]
	cmp di, ax
	jg not_solid
	mov bx, seg_x2
	shr bx, 1
	mov [bx+_solidcol], 1
	dec _opencolumns
	mov _didsolidcol, 1
not_solid:

	switch switch_masked, save_texcol

column_end:
	mov bx, seg_x2
	mov [bx+_floorclip], di
	mov [bx+_ceilingclip], si
	addstep _topfrac, topstep
	addstep _bottomfrac, bottomstep
ifdef TANDY2000
if COLSHIFT eq 0
	mov ax, seg_dest
	test al, 1
	jz nothing_waits
if VIEWWINDOWWIDTH eq 60
	mov ax, ceiling_pend.pend_dest
	and ax, floor_pend.pend_dest
	inc ax						; the offset of a column is never -1
	jz nothing_waits
endif
	push bx
	xor bx, bx
if VIEWWINDOWWIDTH eq 120
	cmp ax, ODDCOLUMNS
	jb flush_even_column
	mov bx, size pend
flush_even_column:
endif
	cmp [bx+ceiling_pend.pend_dest], -1
	je no_ceiling_waits
	flushpend ceiling_pend, seg_ceiling
no_ceiling_waits:
	cmp [bx+floor_pend.pend_dest], -1
	je no_floor_waits
	flushpend floor_pend, seg_floor
no_floor_waits:
	pop bx
nothing_waits:
endif
endif
ifdef TANDY2000
if VIEWWINDOWWIDTH eq 120
	mov ax, seg_dest
	add ax, ODDCOLUMNS
	cmp ax, PLANEPITCH
	jb dest_done
	sub ax, PLANEPITCH - 1
dest_done:
	mov seg_dest, ax
else
	add seg_dest, 1 shl COLSHIFT
endif
else
	add seg_dest, 1 shl COLSHIFT
endif
	add bx, 2
	mov seg_x2, bx
	cmp bx, 1234h				; seg_stopx2
stop_x2 label near
	jge seg_end
	jmp seg_column

seg_end:
	ret
renderloop endp

tangent_sign	dw 8000h	; its sign is the one of rw_distance the last time


; dx = (rw_distance * finetangentTable_part_4[bx]) >> FRACBITS
; Changes ax and bx.
tangent_steep proc near
	shl bx, 2
	mov ax, [bx+_finetangentTable_part_4+2]
	mul _rw_distance
	push ax
	mov ax, [bx+_finetangentTable_part_4]
	mul _rw_distance
	switch switch_tangent_steep, tangent_steep_negative
tangent_steep_ok:
	pop ax
	add dx, ax
	ret
tangent_steep_negative:
	sub dx, [bx+_finetangentTable_part_4]
	jmp tangent_steep_ok
tangent_steep endp


; Draws a column of a wall texture.
;
; input:
;   bx = tier
;   cx = yl
;   dx = yh
;
; Changes all registers but ds and ss.

drawtier proc near
	cmp cx, dx
	jle tier_visible
	ret
tier_visible:
	mov ax, seg_texcol
	and ax, [bx].tier_mask
	mov si, ax
	sub si, [bx].tier_first
	cmp si, [bx].tier_width
	jae tier_other
	mov es, [bx].tier_seg

	; si = column of the patch, es = patch
tier_column:
	shl si, 2
	mov si, es:[si+PATCH_COLUMNOFS]
	add si, 3

	; es:si = source
	; put a RET after the last row
tier_draw:
	mov di, dx
	shl di, 1
	mov di, cs:[di+textable+2]
	mov byte ptr cs:[di], OPCODE_RET
	push di

	mov bp, cx
	shl bp, 1

	; frac = (texturemid >> COLEXTRABITS) + (yl - CENTERY) * fracstep
	xchg ax, cx
	sub ax, CENTERY
	mov cx, seg_fracstep
	mul cx
	add ax, [bx].tier_base
	xchg dx, ax

	mov ax, cs:[bp+textable]	; where to start
	mov bp, seg_dest
	mov di, seg_colormap
ifdef TANDY2000
	runtex
else
	xor bx, bx
	push es
	mov es, _screenSegment
	pop ds
	call ax

	push ss
	pop ds
endif
	pop di
	mov byte ptr cs:[di], OPCODE_MOV_R8
	ret

	; ax = column of the texture
tier_other:
	cmp [bx].tier_kind, KIND_PATCHES
	je tier_patches
	ja tier_overlapped
	mov si, ax
	mov [bx].tier_first, 0
	mov [bx].tier_width, 0ffffh
	mov di, [bx].tier_lump

	; si = column of the patch, di = offset of the patch's pointer in lumpcache
tier_patch:
	mov es, _lumpcache+2
	mov ax, es:[di+2]
	test ax, ax
	jz tier_c					; it isn't in memory
	; The header of its memory block is before it. If it's a PU_CACHE block,
	; make it PU_CACHE_RECENT. See z_zone.c.
	dec ax
	mov es, ax
	or byte ptr es:[BLOCK_TAG], 1
	inc ax
	mov es, ax					; the offset of a lump is always 0
	mov [bx].tier_seg, ax
	jmp tier_column

	; find the patch with this column
tier_patches:
	les di, [bx].tier_tex
	mov ch, es:[di+TEX_PATCHCOUNT]	; yl < 256
tier_find:
	mov si, ax
	sub si, es:[di+TEX_PATCHES+PATCH_ORIGINX]
	jl tier_next
	cmp si, es:[di+TEX_PATCHES+PATCH_WIDTH]
	jl tier_found
tier_next:
	add di, PATCH_SIZE
	dec ch
	jnz tier_find
	ret
tier_found:
	xor ch, ch
	mov ax, es:[di+TEX_PATCHES+PATCH_ORIGINX]
	mov [bx].tier_first, ax
	mov ax, es:[di+TEX_PATCHES+PATCH_WIDTH]
	mov [bx].tier_width, ax
	mov di, es:[di+TEX_PATCHES+PATCH_NUM]
	shl di, 2
	add di, _lumpcache
	jmp tier_patch

	; overlapping patches: is the column in the cache?
	; The same as FindColumnCacheItem in r_draw.c.
tier_overlapped:
	and al, 0fch
	mov si, ax
	shr si, 2
	xor si, [bx].tier_lump
	or ah, byte ptr [bx].tier_num
	mov di, MAX_CACHE_TRIES
tier_try:
	and si, MAX_CACHE_ENTRIES - 1
	shl si, 1
	cmp ax, [si+_columnCacheEntries]
	je tier_cached
	cmp word ptr [si+_columnCacheEntries], 0
	je tier_c
	shr si, 1
	add si, CACHE_STEP
	dec di
	jnz tier_try
	jmp short tier_c
tier_cached:
	shl si, 6					; 128 bytes per column
	add si, offset _columnCache
	mov ax, seg _columnCache
	mov es, ax
	jmp tier_draw

	; let C load or compose it
tier_c:
	mov ax, seg_x2
	shr ax, 1
	mov seg_dcvars+DC_X, ax
	mov seg_dcvars+DC_YL, cx
	mov seg_dcvars+DC_YH, dx
	mov ax, seg_fracstep
	mov seg_dcvars+DC_FRACSTEP, ax
	mov ax, word ptr [bx].tier_mid
	mov seg_dcvars+DC_TEXTUREMID, ax
	mov ax, word ptr [bx].tier_mid+2
	mov seg_dcvars+DC_TEXTUREMID+2, ax
	mov ax, seg_colormap
	mov seg_dcvars+DC_COLORMAP, ax
	mov ax, offset DGROUP:seg_dcvars
	push ax
	mov cx, seg_texcol
	les ax, [bx].tier_tex
	mov dx, es
	mov bx, [bx].tier_num
	call R_DrawSegTextureColumn_	; it takes the parameter off the stack
	forgetpatches
	ret
drawtier endp


; Compares two signed 32-bit variables. Jumps to target if a <= b.
jumple macro a, b, target
	local greater
	mov ax, a+2
	cmp ax, b+2
	jl target
	jg greater
	mov ax, a
	cmp ax, b
	jbe target
greater:
endm


; frac = CENTERY * FRACUNIT - FixedMul(height, rw_scale)
; step = -FixedMul(height, rw_scalestep)
projectheight macro height, frac, step
	local done
	mov ax, height
	mov dx, height+2
	mov bx, _rw_scale
	mov cx, _rw_scale+2
	call wallmul
	xor bx, bx
	sub bx, ax
	mov frac, bx
	mov bx, CENTERY
	sbb bx, dx
	mov frac+2, bx
	cmp wall_count, 1			; the step isn't used then
	je done
	mov ax, height
	mov dx, height+2
	mov bx, _rw_scalestep
	mov cx, _rw_scalestep+2
	call wallmul
	neg dx
	neg ax
	sbb dx, 0
	mov step, ax
	mov step+2, dx
done:
endm


; texmid += Mod(rowoffset, textureheight[texture]) << FRACBITS
addrowoffset macro texture, texmid
	local done
	mov ax, wall_rowoffset
	test ax, ax
	jz done
	mov bx, texture
	call modheight
	add texmid+2, ax
done:
endm


; Looks up the texture of a side. The C function keeps bx, cx, si, di and bp.
loadtexture macro sidetexture, texture, texptr
	les bx, dword ptr wall_side
	mov bx, es:[bx+sidetexture]
	mov si, bx					; si = untranslated texture
	shl bx, 1
	les di, dword ptr _texturetranslation
	mov ax, es:[bx+di]
	mov texture, ax
	call R_GetTexture_
	mov texptr, ax
	mov texptr+2, dx
endm


; const uint8_t* R_LoadColorMap(int16_t lightlevel)
; It does the same as the C version in r_draw.c.
;
; input:
;   ax = lightlevel
;
; output:
;   ax

	public R_LoadColorMap_
R_LoadColorMap_ proc far
	cmp _fixedcolormap, 0
	jne colormap_fixed
	push bx
	push dx
	push es

	; horizontal walls are darker, vertical ones are lighter
	les bx, dword ptr _curline
	mov dx, es
	or dx, bx
	jz colormap_light
	mov dx, es:[bx+SEG_Y1]
	cmp dx, es:[bx+SEG_V2_Y]
	je colormap_darker
	mov dx, es:[bx+SEG_X1]
	cmp dx, es:[bx+SEG_V2_X]
	jne colormap_light
	add ax, 32
colormap_darker:
	sub ax, 16
colormap_light:

	; ((256 - lightlevel) >> 2) - 24, 0 <= ax < 32
	mov dx, _extralight
	add dx, __g_gamma
	shl dx, 4
	add ax, dx
	neg ax
	add ax, 256 - 4 * 24
	jns colormap_not_brightest
	xor ax, ax
colormap_not_brightest:
	shr ax, 2
	cmp ax, 31
	jbe colormap_not_darkest
	mov ax, 31
colormap_not_darkest:

	; one color map for two light levels
ifdef TANDY2000
	shr ax, 1
	imul ax, ax, 6 * 256
	add ax, offset _colormaps
else
	and al, 1eh
	mov ah, al
	xor al, al
	add ax, offset DGROUP:_fullcolormap
endif
	pop es
	pop dx
	pop bx
	ret

colormap_fixed:
	mov ax, _fixedcolormap
	ret
R_LoadColorMap_ endp


; void R_ClipWallSegment(int16_t first, int16_t last, const boolean solid)
; Draws a wall in the columns that aren't solid. It does the same as the C version
; in r_draw.c.
;
; input:
;   ax = first
;   dx = last + 1
;   bl = solid

	public R_ClipWallSegment_
R_ClipWallSegment_ proc far
	push cx
	push si
	push di
	push es
	push ss
	pop es
	cld
	mov si, dx
	add si, offset DGROUP:_solidcol		; the end
	mov di, ax
	add di, offset DGROUP:_solidcol

	; find a column that isn't solid
clip_range:
	mov cx, si
	sub cx, di
	jle clip_end
	xor al, al
	repne scasb
	jne clip_end
	dec di						; first column

	; how many are there?
	mov cx, si
	sub cx, di
	mov dx, di
	repe scasb
	je clip_last
	dec di
clip_last:
	push di
	mov cx, dx
	mov ax, dx
	mov dx, di
	sub dx, offset DGROUP:_solidcol + 1
	sub ax, offset DGROUP:_solidcol
	push _opencolumns			; R_StoreWallRange can change it
	call R_StoreWallRange_		; keeps bx, cx, si, di and es
	pop ax
	test bl, bl
	jz clip_not_solid
	xchg cx, di
	sub cx, di
	sub ax, cx
	mov _opencolumns, ax
	mov al, 1
	rep stosb
clip_not_solid:
	pop di
	jmp clip_range

clip_end:
	pop es
	pop di
	pop si
	pop cx
	ret
R_ClipWallSegment_ endp


; static void R_StoreWallRange(const int16_t start, const int16_t stop)
; A wall segment will be drawn between start and stop pixels (inclusive).
; It does the same as the C version in r_draw.c.
;
; input:
;   ax = start
;   dx = stop, not less than start

	public R_StoreWallRange_
R_StoreWallRange_ proc far
	push bx
	push cx
	push si
	push di
	push bp
	push es

	; don't overflow and crash
	mov di, _ds_p
	cmp di, offset DGROUP:__s_drawsegs + MAXDRAWSEGS * DS_SIZE
	jne wall_drawsegs_ok
	jmp wall_return
wall_drawsegs_ok:

	mov wall_start, ax
	mov [di+DS_X1], ax
	mov [di+DS_X2], dx
	mov cx, dx
	inc dx
	mov _rw_stopx, dx
	sub cx, ax
	inc cx
	mov wall_count, cx

	les si, dword ptr _curline
	mov [di+DS_CURLINE], si
	mov [di+DS_CURLINE+2], es

	mov ax, es:[si+SEG_SIDENUM]
	imul ax, SIDE_SIZE
	add ax, __g_sides
	mov word ptr wall_side, ax
	mov ax, __g_sides+2
	mov word ptr wall_side+2, ax

	; calculate rw_distance for scale calculation
	mov ax, es:[si+SEG_ANGLE]
	mov _rw_normalangle, ax
	sub ax, _rw_angle1
	mov bx, ax
	cwd
	xor ax, dx
	sub ax, dx
	cmp ax, 4000h				; ANG90_16
	jle wall_angle_ok
	mov bx, 4000h
wall_angle_ok:
	shr bx, 3
	mov wall_angle, bx

	mov ax, es:[si+SEG_X1]
	mov dx, es:[si+SEG_Y1]

	; mark the segment as visible for auto map
	les si, dword ptr _linedef	; set by R_AddLine
	or byte ptr es:[si+LINE_R_FLAGS+1], ML_MAPPED_HIGH
	mov cl, es:[si+LINE_FLAGS]
	mov wall_flags, cl
	mov cl, es:[si+LINE_R_FLAGS]
	and cl, RF_CLOSED
	mov wall_closed, cl

	call far ptr R_PointToDist_
	mov wall_dist, ax
	mov ax, wall_angle
	call finecosineapprox_
	call distmul
	mov _rw_distance, dx

	; Openings overflow. Nevermind.
	mov ax, _lastopening
	sub ax, offset DGROUP:_openings
	sar ax, 1
	add ax, wall_count
	add ax, wall_count
	cmp ax, MAXOPENINGS
	jle wall_openings_ok
	jmp wall_return
wall_openings_ok:

	; calculate scale at both ends and step
	mov ax, wall_start
	call far ptr R_ScaleFromGlobalAngle_
	mov di, _ds_p
	mov _rw_scale, ax
	mov _rw_scale+2, dx
	mov [di+DS_SCALE1], ax
	mov [di+DS_SCALE1+2], dx

	mov cx, wall_count
	dec cx
	jz wall_one_column
	mov ax, _rw_stopx
	dec ax
	call far ptr R_ScaleFromGlobalAngle_
	mov [di+DS_SCALE2], ax
	mov [di+DS_SCALE2+2], dx

	sub ax, _rw_scale			; dx:ax = (scale2 - rw_scale) / cx
	sbb dx, _rw_scale+2
	mov si, dx
	jns wall_step_positive
	neg dx
	neg ax
	sbb dx, 0
wall_step_positive:
	mov cx, wall_count
	dec cx
	xchg bx, ax
	mov ax, dx
	xor dx, dx
	div cx
	xchg bx, ax
	div cx
	mov dx, bx
	test si, si
	jns wall_step_ok
	neg dx
	neg ax
	sbb dx, 0
wall_step_ok:
	mov _rw_scalestep, ax
	mov _rw_scalestep+2, dx
	mov [di+DS_SCALESTEP], ax
	mov [di+DS_SCALESTEP+2], dx
	jmp short wall_scale_done

wall_one_column:
	mov [di+DS_SCALE2], ax
	mov [di+DS_SCALE2+2], dx
wall_scale_done:

	; calculate texture boundaries
	;  and decide if floor / ceiling marks are needed
	les si, dword ptr _frontsector
	mov bx, _viewz
	mov cx, _viewz+2
	mov ax, es:[si+SECTOR_CEILING]
	mov dx, es:[si+SECTOR_CEILING+2]
	sub ax, bx
	sbb dx, cx
	mov wall_top, ax
	mov wall_top+2, dx
	mov ax, es:[si+SECTOR_FLOOR]
	mov dx, es:[si+SECTOR_FLOOR+2]
	sub ax, bx
	sbb dx, cx
	mov wall_bottom, ax
	mov wall_bottom+2, dx
	mov ax, es:[si+SECTOR_LIGHT]
	mov _rw_lightlevel, ax

	xor ax, ax
	mov _midtexture, ax
	mov _toptexture, ax
	mov _bottomtexture, ax
	mov [di+DS_MASKEDTEXTURECOL], ax
	mov _maskedtexture, al

	les bx, dword ptr wall_side
	mov ax, es:[bx+SIDE_YOFFSET]
	mov wall_rowoffset, ax

	cmp _backsector+2, 0
	je wall_one_sided
	jmp wall_two_sided


	; single sided line
wall_one_sided:
	call wall_solid

	loadtexture SIDE_MIDDLE, _midtexture, _texmidtexture

	mov ax, wall_top			; top of texture at top
	mov dx, wall_top+2
	test wall_flags, ML_DONTPEGBOTTOM
	jz wall_mid_ok
	mov bx, si					; bottom of texture at bottom
	shl bx, 1
	les di, dword ptr _textureheight
	mov ax, wall_bottom
	mov dx, wall_bottom+2
	add dx, es:[bx+di]
wall_mid_ok:
	mov _rw_midtexturemid, ax
	mov _rw_midtexturemid+2, dx
	addrowoffset _midtexture, _rw_midtexturemid
	call initmarks				; it's terminal, so it must mark ends
	jmp wall_textured


wall_two_sided:
	les si, dword ptr _backsector
	mov bx, _viewz
	mov cx, _viewz+2
	mov ax, es:[si+SECTOR_CEILING]
	mov dx, es:[si+SECTOR_CEILING+2]
	sub ax, bx
	sbb dx, cx
	mov wall_high, ax
	mov wall_high+2, dx
	mov ax, es:[si+SECTOR_FLOOR]
	mov dx, es:[si+SECTOR_FLOOR+2]
	sub ax, bx
	sbb dx, cx
	mov wall_low, ax
	mov wall_low+2, dx

	cmp wall_closed, 0
	je wall_not_closed
	call wall_solid
	jmp wall_silhouette_done

wall_not_closed:
	xor bx, bx					; silhouette
	mov [di+DS_SPRTOPCLIP], bx
	mov [di+DS_SPRBOTTOMCLIP], bx

	jumple wall_bottom, wall_low, wall_floor_not_higher
	mov bl, SIL_BOTTOM
	les si, dword ptr _frontsector
	mov ax, es:[si+SECTOR_FLOOR]
	mov dx, es:[si+SECTOR_FLOOR+2]
	jmp short wall_bsilheight
wall_floor_not_higher:
	mov ax, wall_low			; is the back floor above the view?
	mov dx, wall_low+2
	test dx, dx
	js wall_floor_done
	or ax, dx
	jz wall_floor_done
	mov bl, SIL_BOTTOM
	mov ax, 0ffffh
	mov dx, 7fffh
wall_bsilheight:
	mov [di+DS_BSILHEIGHT], ax
	mov [di+DS_BSILHEIGHT+2], dx
wall_floor_done:

	jumple wall_high, wall_top, wall_ceiling_not_lower
	les si, dword ptr _frontsector
	mov ax, es:[si+SECTOR_CEILING]
	mov dx, es:[si+SECTOR_CEILING+2]
	jmp short wall_tsilheight
wall_ceiling_not_lower:
	cmp wall_high+2, 0			; is the back ceiling below the view?
	jge wall_ceiling_done
	xor ax, ax
	mov dx, 8000h
wall_tsilheight:
	or bl, SIL_TOP
	mov [di+DS_TSILHEIGHT], ax
	mov [di+DS_TSILHEIGHT+2], dx
wall_ceiling_done:
	mov [di+DS_SILHOUETTE], bx
wall_silhouette_done:

	; bl = markfloor, bh = markceiling
	mov bx, 0101h
	jumple wall_high, wall_bottom, wall_marked	; closed door
	jumple wall_top, wall_low, wall_marked
	xor bx, bx
wall_marked:
	call initmarks				; before wall_top changes

	push ds
	les si, dword ptr _backsector
	lds di, dword ptr _frontsector
	mov ax, es:[si+SECTOR_LIGHT]
	cmp ax, [di+SECTOR_LIGHT]
	je wall_same_light
	mov bx, 0101h
wall_same_light:
	mov ax, es:[si+SECTOR_FLOORPIC]
	cmp ax, [di+SECTOR_FLOORPIC]
	je wall_same_floorpic
	mov bl, 1
wall_same_floorpic:
	mov ax, es:[si+SECTOR_CEILINGPIC]
	mov dx, [di+SECTOR_CEILINGPIC]
	pop ds
	cmp ax, dx
	je wall_same_ceilingpic
	mov bh, 1
	jmp short wall_no_sky
wall_same_ceilingpic:
	; hack to allow height changes in outdoor areas
	cmp ax, SKYFLATNUM
	jne wall_no_sky
	mov ax, wall_high
	mov wall_top, ax
	mov ax, wall_high+2
	mov wall_top+2, ax
wall_no_sky:

	mov ax, wall_low
	cmp ax, wall_bottom
	jne wall_other_floor
	mov ax, wall_low+2
	cmp ax, wall_bottom+2
	je wall_same_floor
wall_other_floor:
	mov bl, 1
wall_same_floor:
	mov ax, wall_high
	cmp ax, wall_top
	jne wall_other_ceiling
	mov ax, wall_high+2
	cmp ax, wall_top+2
	je wall_same_ceiling
wall_other_ceiling:
	mov bh, 1
wall_same_ceiling:
	and seg_marks, bx

	jumple wall_top, wall_high, wall_no_top
	loadtexture SIDE_TOP, _toptexture, _textoptexture
	mov ax, wall_top
	mov dx, wall_top+2
	test wall_flags, ML_DONTPEGTOP
	jnz wall_top_ok
	mov bx, si
	shl bx, 1
	les di, dword ptr _textureheight
	mov ax, wall_high
	mov dx, wall_high+2
	add dx, es:[bx+di]
wall_top_ok:
	mov _rw_toptexturemid, ax
	mov _rw_toptexturemid+2, dx
	addrowoffset _toptexture, _rw_toptexturemid
	projectheight wall_high, _pixhigh, _pixhighstep
wall_no_top:

	jumple wall_low, wall_bottom, wall_no_bottom
	loadtexture SIDE_BOTTOM, _bottomtexture, _texbottomtexture
	mov ax, wall_low
	mov dx, wall_low+2
	test wall_flags, ML_DONTPEGBOTTOM
	jz wall_bottom_ok
	mov ax, wall_top
	mov dx, wall_top+2
wall_bottom_ok:
	mov _rw_bottomtexturemid, ax
	mov _rw_bottomtexturemid+2, dx
	addrowoffset _bottomtexture, _rw_bottomtexturemid
	projectheight wall_low, _pixlow, _pixlowstep
wall_no_bottom:

	; allocate space for masked texture tables
	les bx, dword ptr wall_side
	cmp word ptr es:[bx+SIDE_MIDDLE], 0
	je wall_no_masked
	mov _maskedtexture, 1
	mov di, _ds_p
	mov ax, _lastopening
	mov dx, wall_count
	shl dx, 1
	add dx, ax
	mov _lastopening, dx
	sub ax, wall_start
	sub ax, wall_start
	mov _maskedtexturecol, ax
	mov [di+DS_MASKEDTEXTURECOL], ax
	jmp short wall_textured
wall_no_masked:
	mov ax, _toptexture
	or ax, _bottomtexture
	mov seg_textured, 0
	jz wall_offset_done

	; calculate rw_offset (only needed for textured lines)
wall_textured:
	mov seg_textured, 1
	mov ax, wall_angle
	call finesineapprox_
	neg dx
	neg ax
	sbb dx, 0
	call distmul
	les bx, dword ptr wall_side
	add dx, es:[bx+SIDE_XOFFSET]
	les bx, dword ptr _curline
	add dx, es:[bx+SEG_OFFSET]
	mov _rw_offset, dx

	mov ax, _viewangle16
	add ax, 4000h				; ANG90_16
	sub ax, _rw_normalangle
	mov _rw_centerangle, ax
wall_offset_done:

	; calculate incremental stepping values for texture edges
	projectheight wall_top, _topfrac, _topstep
	projectheight wall_bottom, _bottomfrac, _bottomstep

	; render it
	cmp _ceilingplane_color, -1
	jne wall_ceiling_ok
	mov seg_markceiling, 0
wall_ceiling_ok:
	cmp _floorplane_color, -1
	jne wall_floor_ok
	mov seg_markfloor, 0
wall_floor_ok:

	mov _didsolidcol, 0
	mov ax, wall_start
	call renderloop

	mov di, _ds_p
	mov bx, [di+DS_SILHOUETTE]

	; cph - if a column was made solid by this wall, we _must_ save full clipping info
	cmp _didsolidcol, 0			; only set for two sided lines
	je wall_not_solid
	les si, dword ptr _backsector
	test bl, SIL_BOTTOM
	jnz wall_solid_top
	mov ax, es:[si+SECTOR_FLOOR]
	mov dx, es:[si+SECTOR_FLOOR+2]
	mov [di+DS_BSILHEIGHT], ax
	mov [di+DS_BSILHEIGHT+2], dx
wall_solid_top:
	test bl, SIL_TOP
	jnz wall_solid_done
	mov ax, es:[si+SECTOR_CEILING]
	mov dx, es:[si+SECTOR_CEILING+2]
	mov [di+DS_TSILHEIGHT], ax
	mov [di+DS_TSILHEIGHT+2], dx
wall_solid_done:
	mov bl, SIL_BOTH
wall_not_solid:

	; save sprite clipping info
	mov bh, _maskedtexture
	test bh, bh
	jnz wall_save_top
	test bl, SIL_TOP
	jz wall_top_saved
wall_save_top:
	cmp word ptr [di+DS_SPRTOPCLIP], 0
	jne wall_top_saved
	mov si, offset DGROUP:_ceilingclip
	call saveclip
	mov [di+DS_SPRTOPCLIP], ax
wall_top_saved:

	test bh, bh
	jnz wall_save_bottom
	test bl, SIL_BOTTOM
	jz wall_bottom_saved
wall_save_bottom:
	cmp word ptr [di+DS_SPRBOTTOMCLIP], 0
	jne wall_bottom_saved
	mov si, offset DGROUP:_floorclip
	call saveclip
	mov [di+DS_SPRBOTTOMCLIP], ax
wall_bottom_saved:

	test bh, bh
	jz wall_done
	test bl, SIL_TOP
	jnz wall_masked_top
	mov word ptr [di+DS_TSILHEIGHT], 0
	mov word ptr [di+DS_TSILHEIGHT+2], 8000h
wall_masked_top:
	test bl, SIL_BOTTOM
	jnz wall_masked_bottom
	mov word ptr [di+DS_BSILHEIGHT], 0ffffh
	mov word ptr [di+DS_BSILHEIGHT+2], 7fffh
wall_masked_bottom:
	mov bl, SIL_BOTH

wall_done:
	xor bh, bh
	mov [di+DS_SILHOUETTE], bx
	add di, DS_SIZE
	mov _ds_p, di

wall_return:
	pop es
	pop bp
	pop di
	pop si
	pop cx
	pop bx
	ret
R_StoreWallRange_ endp


; Nothing can be seen through drawseg di.
wall_solid proc near
	mov word ptr [di+DS_SILHOUETTE], SIL_BOTH
	mov word ptr [di+DS_SPRTOPCLIP], offset DGROUP:_screenheightarray
	mov word ptr [di+DS_SPRBOTTOMCLIP], offset DGROUP:_negonearray
	mov word ptr [di+DS_BSILHEIGHT], 0ffffh
	mov word ptr [di+DS_BSILHEIGHT+2], 7fffh
	mov word ptr [di+DS_TSILHEIGHT], 0
	mov word ptr [di+DS_TSILHEIGHT+2], 8000h
	ret
wall_solid endp


; Marks the floor and the ceiling.
; If a floor / ceiling plane is on the wrong side of the view
; plane, it is definitely invisible and doesn't need to be marked.
; Changes ax, si and es.
initmarks proc near
	mov seg_marks, 0101h
	cmp wall_bottom+2, 0		; above view plane
	jl initmarks_ceiling
	mov seg_markfloor, 0
initmarks_ceiling:
	mov ax, wall_top+2			; below view plane
	test ax, ax
	js initmarks_sky
	or ax, wall_top
	jnz initmarks_done
initmarks_sky:
	les si, dword ptr _frontsector
	cmp word ptr es:[si+SECTOR_CEILINGPIC], SKYFLATNUM
	je initmarks_done
	mov seg_markceiling, 0
initmarks_done:
	ret
initmarks endp


; Copies the clip values at si of this wall to the openings.
; Changes cx, dx, si and es.
;
; output:
;   ax = address of the value for column 0

saveclip proc near
	push di
	push ds
	pop es
	mov dx, wall_start
	shl dx, 1
	add si, dx
	mov di, _lastopening
	mov ax, di
	sub ax, dx
	mov cx, wall_count
	cld
	rep movsw
	mov _lastopening, di
	pop di
	ret
saveclip endp


; dx = (wall_dist * dx:ax) >> FRACBITS
; Changes ax, bx and cx.
distmul proc near
	mov cx, ax
	mov bx, dx					; 0 or -1
	mul wall_dist
	and bx, wall_dist
	sub dx, bx
	cmp wall_dist, 0
	jge distmul_ok
	sub dx, cx
distmul_ok:
	ret
distmul endp


; dx:ax = FixedMul(dx:ax, cx:bx)
; It's fast if cx is 0 or -1.
; Changes bx, cx and si.
wallmul proc near
	mov si, dx
	jcxz wallmul_small
	inc cx
	jz wallmul_negative
	dec cx
	call FixedMul_
	ret

wallmul_negative:				; the same, minus dx:ax
	push ax
	push dx
	call wallmul_small
	pop bx
	pop cx
	sub ax, cx
	sbb dx, bx
	ret

wallmul_small:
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
	ret
wallmul endp


; ax = Mod(ax, textureheight[bx])
; Changes bx, cx, dx, si and es.
modheight proc near
	shl bx, 1
	les si, dword ptr _textureheight
	mov bx, es:[bx+si]
	mov cx, bx
	dec cx
	test bx, cx
	jnz modheight_div
	and ax, cx
	ret
modheight_div:
	cwd
	idiv bx
	xchg ax, dx
	test ax, ax
	jns modheight_ok
	add ax, bx
modheight_ok:
	ret
modheight endp


CLIPANGLE		equ 2008h		; xtoviewangleTable[0]
ANG45			equ 2000h
ANG90			equ 4000h
ANG180			equ 8000h
ANG270			equ 0c000h

if VIEWWINDOWWIDTH eq 120
VIEWANGLETOXMAX	equ 1034		; see r_draw.c
elseif VIEWWINDOWWIDTH eq 60
VIEWANGLETOXMAX	equ 1046
else
VIEWANGLETOXMAX	equ 1068
endif

; ax = tantoangle16(ax * 2048 / dx), ax <= dx and dx != 0
; Changes bx and dx.
slopeangle macro
	mov bx, dx
	mov dx, 2048
	mul dx
	div bx
	shl ax, 2
	mov bx, ax
	mov ax, [bx+_tantoangleTable+2]
endm


; angle16_t R_PointToAngle16(int16_t x, int16_t y)
; The angle of a point, seen from viewx and viewy.
;
; input:
;   ax = x
;   dx = y
;
; output:
;   ax = angle
;
; Changes bx and dx.

	public R_PointToAngle16_
R_PointToAngle16_ proc far
	sub ax, _viewx+2
	sub dx, _viewy+2
	call pointtoangle
	ret
R_PointToAngle16_ endp


; The same, but ax and dx are relative to the view point.
pointtoangle proc near
	test ax, ax
	js angle_left
	test dx, dx
	js angle_right_below

	cmp ax, dx
	jle angle_octant_1
	xchg ax, dx					; 0 <= y < x
	slopeangle
	ret
angle_octant_1:
	test dx, dx
	jz angle_zero				; x = y = 0
	slopeangle
	neg ax
	add ax, ANG90 - 1
angle_zero:
	ret

angle_right_below:
	neg dx
	cmp ax, dx
	jle angle_octant_7
	xchg ax, dx
	slopeangle
	neg ax
	ret
angle_octant_7:
	slopeangle
	add ax, ANG270
	ret

angle_left:
	neg ax
	test dx, dx
	js angle_left_below
	cmp ax, dx
	jle angle_octant_2
	xchg ax, dx
	slopeangle
	neg ax
	add ax, ANG180 - 1
	ret
angle_octant_2:
	slopeangle
	add ax, ANG90
	ret

angle_left_below:
	neg dx
	cmp ax, dx
	jle angle_octant_5
	xchg ax, dx
	slopeangle
	add ax, ANG180
	ret
angle_octant_5:
	slopeangle
	neg ax
	add ax, ANG270 - 1
	ret
pointtoangle endp


; Turns an angle between -CLIPANGLE and CLIPANGLE into a column.
;
; input:
;   bx = angle
;
; output:
;   ax = column
;
; Changes bx.
angletox macro
	local tox_done
	add bx, ANG90
	shr bx, 3
	mov ax, VIEWWINDOWWIDTH
	cmp bx, VIEWANGLETOXMAX
	jb tox_done
	xor ax, ax
	cmp bx, 3073
	jae tox_done
	mov al, [bx+_viewangletoxTable-VIEWANGLETOXMAX]
tox_done:
endm


; static void R_AddLine(const seg_t __far* line)
; Clips the given segment and adds any visible pieces to the line list.
; It does the same as the C version in r_draw.c, but it skips most of the lines
; whose back side is visible without calculating their angles. Close to the line
; that may be wrong, so the check with the rounded angles is still needed.
;
; input:
;   dx:ax = line

_DATA segment
back_product	dd ?
vertex_x		dw 0		; the last second vertex, relative to the view point
vertex_y		dw 0
vertex_angle	dw 0		; and its angle
_DATA ends

	public R_AddLine_
R_AddLine_ proc far
	push bx
	push cx
	push si
	push di
	push bp
	push es

	mov si, ax
	mov es, dx

	mov cx, es:[si+SEG_X1]		; cx, bx = first vertex
	mov bx, es:[si+SEG_Y1]
	mov bp, es:[si+SEG_V2_X]	; bp, di = second vertex
	mov di, es:[si+SEG_V2_Y]
	mov ax, _viewx+2
	sub cx, ax
	sub bp, ax
	mov ax, _viewy+2
	sub bx, ax
	sub di, ax

	; The line can only be seen from its front, and then x1 * y2 - y1 * x2 < 0.
	; The angles aren't exact, so near 180 degrees they have to decide. That's
	; only possible if x1 and x2 and also y1 and y2 have different signs.
	mov ax, bx
	imul bp
	mov word ptr back_product, ax
	mov word ptr back_product+2, dx
	mov ax, cx
	imul di
	sub ax, word ptr back_product
	sbb dx, word ptr back_product+2
	js addline_front
	jnz addline_back
	test ax, ax
	jz addline_front
	mov ax, cx
	xor ax, bp
	jns addline_back
	mov ax, bx
	xor ax, di
	js addline_front
addline_back:
	jmp addline_end

	; Often the first vertex is the second one of the last line
addline_front:
	cmp cx, vertex_x
	jne addline_vertex
	cmp bx, vertex_y
	jne addline_vertex
	mov cx, vertex_angle
	jmp short addline_angle2
addline_vertex:
	mov ax, cx
	mov dx, bx
	call pointtoangle
	mov cx, ax					; cx = angle1
addline_angle2:
	mov vertex_x, bp
	mov vertex_y, di
	mov ax, bp
	mov dx, di
	call pointtoangle			; ax = angle2
	mov vertex_angle, ax

	mov bx, cx
	sub bx, ax					; bx = span
	js addline_end				; the back side
	mov _rw_angle1, cx
	sub cx, _viewangle16
	sub ax, _viewangle16

	; clip to the edges of the view
	mov dx, cx
	add dx, CLIPANGLE
	sub dx, 2 * CLIPANGLE
	jbe angle1_ok
	cmp dx, bx
	jae addline_end				; totally off the left edge
	mov cx, CLIPANGLE
angle1_ok:
	mov dx, CLIPANGLE
	sub dx, ax
	sub dx, 2 * CLIPANGLE
	jbe angle2_ok
	cmp dx, bx
	jae addline_end				; totally off the right edge
	mov ax, -CLIPANGLE
angle2_ok:

	xchg bx, ax
	angletox
	mov di, ax					; di = x2
	mov bx, cx
	angletox					; ax = x1
	cmp ax, di
	jae addline_end				; does not cross a pixel

	mov _curline, si
	mov _curline+2, es
	mov cx, ax					; cx = x1

	xor ax, ax
	xor dx, dx
	mov bl, es:[si+SEG_BACKSECTORNUM]
	cmp bl, NO_INDEX8
	je no_backsector
	mov al, bl
	imul ax, ax, SECTOR_SIZE
	add ax, __g_sectors
	mov dx, __g_sectors+2
no_backsector:
	mov _backsector, ax
	mov _backsector+2, dx

	imul bx, es:[si+SEG_LINENUM], LINE_SIZE
	add bx, __g_lines
	mov es, __g_lines+2
	mov _linedef, bx
	mov _linedef+2, es
	mov ax, es:[bx+LINE_R_VALIDCOUNT]
	cmp ax, word ptr __g_gametic
	je lineflags_ok
	call recalclineflags
	les bx, dword ptr _linedef
lineflags_ok:
	mov bx, es:[bx+LINE_R_FLAGS]
	test bx, RF_IGNORE
	jnz addline_end
	and bx, RF_CLOSED
	mov ax, cx
	mov dx, di
	call R_ClipWallSegment_

addline_end:
	pop es
	pop bp
	pop di
	pop si
	pop cx
	pop bx
	ret
R_AddLine_ endp


; static boolean R_CheckBBox(const int16_t __far* bspcoord)
; Checks if some part of the box might be visible.
; It does the same as the C version in r_draw.c.
;
; input:
;   dx:ax = bspcoord
;
; output:
;   al = 1 if it might be visible, 0 if not

BOXTOP			equ 0			; offsets in the box
BOXBOTTOM		equ 2
BOXLEFT			equ 4
BOXRIGHT		equ 6

	even
; the corners that define the edges, seen from each of the 9 areas
boxcorners label byte
	db BOXRIGHT, BOXTOP,    BOXLEFT,  BOXBOTTOM
	db BOXRIGHT, BOXTOP,    BOXLEFT,  BOXTOP
	db BOXRIGHT, BOXBOTTOM, BOXLEFT,  BOXTOP
	db 0, 0, 0, 0
	db BOXLEFT,  BOXTOP,    BOXLEFT,  BOXBOTTOM
	db 0, 0, 0, 0
	db BOXRIGHT, BOXBOTTOM, BOXRIGHT, BOXTOP
	db 0, 0, 0, 0
	db BOXLEFT,  BOXTOP,    BOXRIGHT, BOXBOTTOM
	db BOXLEFT,  BOXBOTTOM, BOXRIGHT, BOXBOTTOM
	db BOXLEFT,  BOXBOTTOM, BOXRIGHT, BOXTOP

	public R_CheckBBox_
R_CheckBBox_ proc far
	push bx
	push cx
	push si
	push di
	push bp
	push es

	mov si, ax
	mov es, dx

	; di = area
	xor di, di
	mov ax, _viewx+2
	cmp ax, es:[si+BOXRIGHT]	; viewx < right ?
	jge box_right
	cmp _viewx, 1				; is viewx <= left ? Round it up.
	sbb ax, -1
	cmp ax, es:[si+BOXLEFT]
	jle box_x_done
	mov di, 1
	jmp short box_x_done
box_right:
	; a box always has a width, but the left side goes first
	cmp _viewx, 1
	sbb ax, -1
	cmp ax, es:[si+BOXLEFT]
	jle box_x_done
	mov di, 2
box_x_done:
	mov ax, _viewy+2
	cmp ax, es:[si+BOXTOP]		; viewy >= top ?
	jge box_y_done
	add di, 4
	cmp _viewy, 1				; viewy > bottom ?
	sbb ax, -1
	cmp ax, es:[si+BOXBOTTOM]
	jg box_y_done
	add di, 4
box_y_done:
	cmp di, 5
	jne box_outside
	jmp box_visible				; inside of the box
box_outside:

	shl di, 2
	xor bh, bh
	mov bl, cs:[di+boxcorners]
	mov ax, es:[bx+si]
	mov bl, cs:[di+boxcorners+1]
	mov dx, es:[bx+si]
	sub ax, _viewx+2
	sub dx, _viewy+2
	call pointtoangle
	sub ax, _viewangle16
	mov cx, ax					; cx = angle1
	xor bh, bh
	mov bl, cs:[di+boxcorners+2]
	mov ax, es:[bx+si]
	mov bl, cs:[di+boxcorners+3]
	mov dx, es:[bx+si]
	sub ax, _viewx+2
	sub dx, _viewy+2
	call pointtoangle
	sub ax, _viewangle16
	mov bx, ax					; bx = angle2

	cmp cx, bx
	jge box_in_front
	; Either angle1 or angle2 is behind us, so it doesn't matter if it gets the
	; correct sign.
	mov ax, cx
	and ah, 0c0h
	cmp ah, 80h
	jne box_angle2_behind
	mov cx, 7fffh
	jmp short box_in_front
box_angle2_behind:
	mov bx, 8000h
box_in_front:

	cmp bx, CLIPANGLE
	jge box_invisible			; both off the left edge
	cmp cx, -CLIPANGLE
	jle box_invisible			; both off the right edge
	cmp cx, CLIPANGLE
	jle box_angle1_ok
	mov cx, CLIPANGLE
box_angle1_ok:
	cmp bx, -CLIPANGLE
	jge box_angle2_ok
	mov bx, -CLIPANGLE
box_angle2_ok:
	angletox
	mov dx, ax					; dx = last column + 1
	mov bx, cx
	angletox					; ax = first column

	; are all the columns solid already?
	mov cx, dx
	sub cx, ax
	jbe box_invisible			; does not cross a pixel
	mov di, offset DGROUP:_solidcol
	add di, ax
	push ds
	pop es
	xor al, al
	cld
	repne scasb
	jne box_invisible
box_visible:
	mov al, 1
	jmp short box_end
box_invisible:
	xor al, al
box_end:
	pop es
	pop bp
	pop di
	pop si
	pop cx
	pop bx
	ret
R_CheckBBox_ endp


; ax = 0FFFFFFFFh / cx:bx, cx != 0
; It does the same as FixedReciprocalBig in m_fixwc.asm.
; Changes bx, cx, dx, si and di.
reciprocalbig macro
	local rec_shift
	mov si, bx
	mov di, cx
	mov ax, 0ffffh
	mov dx, ax
	test ch, ch
	jz rec_shift
	mov dl, dh					; at least 8 bits, so do those at once
	xor dh, dh
	mov bl, bh
	mov bh, cl
	mov cl, ch
	xor ch, ch
rec_shift:
	shr dx, 1
	shr cx, 1
	rcr bx, 1
	jnz rec_shift				; rcr doesn't change ZF
	div bx
	mov cx, ax
	mul di
	not ax
	mov bx, ax
	mov ax, cx
	mul si
	mov ax, cx
	sub bx, dx
	sbb dx, dx
	add ax, dx
endm


; static int16_t R_PointToDist(int16_t x, int16_t y)
; It does the same as the C version in r_draw.c.
;
; input:
;   ax = x
;   dx = y
;
; output:
;   ax = distance to the view point

	public R_PointToDist_
R_PointToDist_ proc far
	push bx
	push cx
	push si
	push di
	push bp

	; cx:bx = abs(x - viewx)
	mov cx, ax
	xor bx, bx
	sub bx, _viewx
	sbb cx, _viewx+2
	jns dist_x_positive
	neg cx
	neg bx
	sbb cx, 0
dist_x_positive:
	; dx:ax = abs(y - viewy)
	xor ax, ax
	sub ax, _viewy
	sbb dx, _viewy+2
	jns dist_y_positive
	neg dx
	neg ax
	sbb dx, 0
dist_y_positive:

	; cx:bx is the largest
	cmp dx, cx
	jb dist_sorted
	ja dist_swap
	cmp ax, bx
	jbe dist_sorted
dist_swap:
	xchg ax, bx
	xchg dx, cx
dist_sorted:
	test cx, cx
	jz dist_zero				; less than 1

	push cx
	push bx
	push dx
	push ax
	reciprocalbig
	mov cx, ax

	; dx:ax = dy * reciprocal >> FRACBITS
	pop ax
	mul cx
	mov bx, dx
	pop ax
	mul cx
	add ax, bx
	adc dx, 0

	; index of the sine table = 2047 - (dx:ax >> 6), and dx is 0 or 1
	shr dx, 1
	rcr ax, 1
	shr ax, 5
	mov bx, 2047
	sub bx, ax
	shl bx, 1
	pop ax
	pop dx
	div word ptr [bx+_finesineTable_part_1]	; always more than dx

dist_end:
	pop bp
	pop di
	pop si
	pop cx
	pop bx
	ret

dist_zero:
	xor ax, ax
	jmp dist_end
R_PointToDist_ endp


; static fixed_t R_ScaleFromGlobalAngle(int16_t x)
; It does the same as the C version in r_draw.c.
;
; input:
;   ax = x
;
; output:
;   dx:ax = scale

	public R_ScaleFromGlobalAngle_
R_ScaleFromGlobalAngle_ proc far
	cmp _rw_distance, 0
	jge scale_distance_ok
	jmp R_ScaleFromGlobalAngleC_
scale_distance_ok:
	push bx
	push cx
	push si
	push di
	push ax

	mov bx, ax
	shl bx, 1
	mov bx, [bx+_xtoviewangleTable]
	add bx, ANG90				; anglea, its sine is always positive
	mov si, bx
	add si, _viewangle16
	sub si, _rw_normalangle		; angleb

	; cx:bx = den = rw_distance * sin(anglea)
	shr bx, 3
	cmp bx, 2048
	jb scale_sine_a
	neg bx
	add bx, 4095
scale_sine_a:
	shl bx, 1
	mov ax, [bx+_finesineTable_part_1]
	mul _rw_distance
	mov bx, ax
	mov cx, dx

	; dx = sin(angleb)
	test si, si
	js scale_smallest			; negative
	shr si, 3
	cmp si, 2048
	jb scale_sine_b
	neg si
	add si, 4095
scale_sine_b:
	shl si, 1
	mov dx, [si+_finesineTable_part_1]

	test cx, cx
	jz scale_small_den

	; dx:ax = num = VIEWWINDOWHEIGHT * sin(angleb) = sin(angleb) << 7
	push dx
	reciprocalbig
	mov cx, ax
	pop dx
	xor ax, ax
	shr dx, 1
	rcr ax, 1
	mov al, dl
	xchg al, ah					; ah = lo byte of dx, al = bit 7
	mov dl, dh
	xor dh, dh

	; dx:ax = num * reciprocal >> FRACBITS
	mov bx, dx
	mul cx
	mov ax, bx
	mov bx, dx
	mul cx
	add ax, bx
	adc dx, 0

	; between 256 and 64 * FRACUNIT
	cmp dx, 64
	jae scale_largest
	test dx, dx
	jnz scale_end
	test ah, ah
	jnz scale_end
scale_smallest:
	mov ax, 256
	xor dx, dx
scale_end:
	pop bx
	pop di
	pop si
	pop cx
	pop bx
	ret

scale_largest:
	mov dx, 64
	xor ax, ax
	jmp scale_end

scale_small_den:
	pop ax
	pop di
	pop si
	pop cx
	pop bx
	jmp R_ScaleFromGlobalAngleC_
R_ScaleFromGlobalAngle_ endp


; void R_ProjectSprite(mobj_t __far* thing, int16_t lightlevel)
; Adds a thing to vissprites if it might be visible. addsprites in p_minda.asm has
; already rejected the things that are out of view.
; It does the same as the C version in r_draw.c.
;
; input:
;   dx:ax = thing
;   bx = lightlevel
;   sprite_tx, sprite_tz

_DATA segment
proj_thing		dd ?
proj_light		dw ?
proj_tx			dw ?, ?		; left side of the sprite, relative to the view direction
proj_scale		dw ?, ?		; columns per unit
proj_left		dw ?, ?		; the same as a column
proj_flip		db ?
				db ?
_DATA ends

; cx:ax = (a << 16) / bx, changes dx
divintegers macro a
	mov ax, a
	xor dx, dx
	div bx
	mov cx, ax
	xor ax, ax
	div bx
endm

	public R_ProjectSprite_
R_ProjectSprite_ proc far
	push bx
	push cx
	push si
	push di
	push bp

	mov si, ax
	mov es, dx					; es:si = thing
	mov word ptr proj_thing, ax
	mov word ptr proj_thing+2, dx
	mov proj_light, bx

	imul bp, _num_vissprite, VIS_SIZE
	cmp bp, MAXVISSPRITES * VIS_SIZE
	jb proj_room
	jmp proj_end
proj_room:
	add bp, offset DGROUP:_vissprites	; bp = vissprite

	mov ax, es:[si+MOBJ_X]
	mov [bp+VIS_GX], ax
	mov ax, es:[si+MOBJ_Y]
	mov [bp+VIS_GY], ax
	mov ax, es:[si+MOBJ_X+2]
	mov [bp+VIS_GX+2], ax
	mov dx, es:[si+MOBJ_Y+2]
	mov [bp+VIS_GY+2], dx

	; decide which patch to use for sprite relative to player
	mov bl, es:[si+MOBJ_SPRITE]
	xor bh, bh
	shl bx, 2
	imul cx, word ptr es:[si+MOBJ_FRAME], SPRF_SIZE	; without FF_FULLBRIGHT, because it's even
	mov si, es:[si+MOBJ_ANGLE+2]
	les di, dword ptr _sprites
	les di, es:[di+bx]
	add di, cx					; es:di = spriteframe
	xor bx, bx
	cmp byte ptr es:[di+SPRF_ROTATE], 0
	je proj_rotation_ok
	sub ax, _viewx+2
	sub dx, _viewy+2
	call pointtoangle
	sub ax, si
	add ax, ANG45 / 2 * 9
	mov bl, ah
	xor bh, bh
	shr bl, 5
proj_rotation_ok:
	mov al, es:[di+SPRF_FLIPMASK]
	mov cl, bl
	shr al, cl
	and al, 1
	mov proj_flip, al
	shl bx, 1
	mov ax, es:[di+bx+SPRF_LUMP]
	mov [bp+VIS_LUMP], ax

	mov bx, ax
	shl bx, 2
	les di, dword ptr _lumpcache
	mov dx, es:[bx+di+2]
	test dx, dx
	jnz proj_cached
	call W_GetLumpByNum_
proj_cached:
	; what Z_ChangeTagToCache does
	dec dx
	mov es, dx
	mov word ptr es:[BLOCK_TAG], PU_CACHE_RECENT
	inc dx
	mov es, dx					; es:0 = patch

	; calculate edges of the shape
	mov ax, es:[PATCH_LEFTOFFSET]
	cmp proj_flip, 0
	je proj_offset_ok
	neg ax
	add ax, es:[PATCH_IMAGEWIDTH]
proj_offset_ok:
	mov dx, _sprite_tx+2
	sub dx, ax
	mov proj_tx+2, dx
	mov si, _sprite_tx
	mov proj_tx, si

	mov bx, _sprite_tz+2
	divintegers VIEWWINDOWWIDTH / 2
	mov proj_scale, ax
	mov proj_scale+2, cx

	mov bx, ax
	mov ax, si
	mov dx, proj_tx+2
	call FixedMul_
	add dx, VIEWWINDOWWIDTH / 2
	cmp dx, VIEWWINDOWWIDTH
	jg proj_hidden				; off the side
	mov proj_left, ax
	mov proj_left+2, dx

	mov ax, proj_tx
	mov dx, proj_tx+2
	add dx, es:[PATCH_IMAGEWIDTH]
	mov bx, proj_scale
	mov cx, proj_scale+2
	call FixedMul_
	add dx, VIEWWINDOWWIDTH / 2 - 1
	js proj_hidden				; off the side

	; is it wider than a quarter of a column?
	mov bx, proj_left
	mov cx, proj_left+2
	add bx, 4000h
	adc cx, 0
	cmp dx, cx
	jl proj_hidden
	jg proj_visible
	cmp ax, bx
	ja proj_visible
proj_hidden:
	jmp proj_end

proj_visible:
	inc _num_vissprite
	cmp dx, VIEWWINDOWWIDTH - 1
	jle proj_x2_ok
	mov dx, VIEWWINDOWWIDTH - 1
proj_x2_ok:
	mov [bp+VIS_X2], dx

	mov bx, _sprite_tz+2
	divintegers VIEWHEIGHT
	mov [bp+VIS_SCALE], ax
	mov [bp+VIS_SCALE+2], cx

	mov ax, _sprite_tz
	shl ax, 1
	rcl bx, 1
	shl ax, 1
	rcl bx, 1
	mov [bp+VIS_FRACSTEP], bx

	mov ax, proj_scale
	mov dx, proj_scale+2
	call FixedReciprocal_
	xor bx, bx
	xor cx, cx					; cx:bx = startfrac
	cmp proj_flip, 0
	je proj_not_flipped
	mov cx, es:[PATCH_IMAGEWIDTH]
	dec cx
	dec bx
	neg dx
	neg ax
	sbb dx, 0
proj_not_flipped:
	mov [bp+VIS_XISCALE], ax
	mov [bp+VIS_XISCALE+2], dx

	mov si, proj_left+2
	test si, si
	jns proj_x1_ok
	; it starts left of the view
	neg si
	mov di, dx
	mul si
	add bx, ax
	adc cx, dx
	mov ax, di
	mul si
	add cx, ax
	xor si, si
proj_x1_ok:
	mov [bp+VIS_X1], si
	mov [bp+VIS_STARTFRAC], bx
	mov [bp+VIS_STARTFRAC+2], cx

	mov cx, es:[PATCH_TOPOFFSET]
	mov [bp+VIS_TOPOFFSET], cx
	les si, proj_thing
	mov ax, es:[si+MOBJ_Z]
	mov dx, es:[si+MOBJ_Z+2]
	mov [bp+VIS_GZ], ax
	mov [bp+VIS_GZ+2], dx
	add dx, cx
	sub ax, _viewz
	sbb dx, _viewz+2
	mov [bp+VIS_TEXTUREMID], ax
	mov [bp+VIS_TEXTUREMID+2], dx

	; get light level
	xor ax, ax					; shadow draw
	test byte ptr es:[si+MOBJ_FLAGS+2], MF_SHADOW_HIGH
	jnz proj_colormap_ok
	mov ax, _fixedcolormap
	test ax, ax
	jnz proj_colormap_ok
ifdef TANDY2000
	mov ax, offset _colormaps
else
	mov ax, offset DGROUP:_fullcolormap
endif
	test byte ptr es:[si+MOBJ_FRAME+1], FF_FULLBRIGHT shr 8
	jnz proj_colormap_ok
	mov ax, proj_light
	call R_LoadColorMap_
proj_colormap_ok:
	mov [bp+VIS_COLORMAP], ax

proj_end:
	pop bp
	pop di
	pop si
	pop cx
	pop bx
	ret
R_ProjectSprite_ endp


; void R_ClipSprite(const vissprite_t* spr)
; Sets floorclip and ceilingclip for the columns of a sprite. Masked textures that
; are behind the sprite are drawn.
;
; input:
;   ax = spr

_DATA segment
sclip_x1			dw ?		; columns of the sprite
sclip_x2			dw ?
sclip_first		dw ?		; columns of the sprite that a drawseg covers
sclip_last		dw ?
sclip_top		dw ?, ?		; height of the top of the sprite
_DATA ends

; Copies the clipping of a drawseg to the columns that aren't clipped yet.
clipcolumns macro sprclip, clip, unclipped
	local next_column, clipped
	mov di, sclip_first
	mov cx, sclip_last
	sub cx, di
	inc cx
	shl di, 1
	mov si, [bx+sprclip]
	add si, di
	add di, offset DGROUP:clip
next_column:
	lodsw
	cmp word ptr [di], unclipped
	jne clipped
	mov [di], ax
clipped:
	inc di
	inc di
	loop next_column
endm

	public R_ClipSprite_
R_ClipSprite_ proc far
	push bx
	push cx
	push dx
	push si
	push di
	push bp
	push es
	cld
	mov bp, ax					; bp = sprite

	push ds
	pop es
	mov dx, [bp+VIS_X1]
	mov sclip_x1, dx
	mov ax, [bp+VIS_X2]
	mov sclip_x2, ax
	sub ax, dx
	inc ax
	jle sclip_nothing
	shl dx, 1
	mov bx, ax
	mov cx, ax
	mov di, offset DGROUP:_floorclip
	add di, dx
	mov ax, VIEWHEIGHT
	rep stosw
	mov cx, bx
	mov di, offset DGROUP:_ceilingclip
	add di, dx
	mov ax, -1
	rep stosw
sclip_nothing:

	mov ax, [bp+VIS_GZ]
	mov sclip_top, ax
	mov ax, [bp+VIS_GZ+2]
	add ax, [bp+VIS_TOPOFFSET]
	mov sclip_top+2, ax

	; look at the drawsegs from the last to the first
	mov bx, _ds_p
	jmp short sclip_restart
sclip_none:
	jmp sclip_end
sclip_restart:
	mov ax, sclip_x1
	mov dx, sclip_x2
sclip_next:
	sub bx, DS_SIZE
	cmp bx, offset DGROUP:__s_drawsegs
	jb sclip_none
	cmp [bx+DS_X1], dx
	jg sclip_next
	cmp [bx+DS_X2], ax
	jl sclip_next
	cmp byte ptr [bx+DS_SILHOUETTE], 0
	jne sclip_found
	cmp word ptr [bx+DS_MASKEDTEXTURECOL], 0
	je sclip_next
sclip_found:
	cmp ax, [bx+DS_X1]
	jge sclip_first_ok
	mov ax, [bx+DS_X1]
sclip_first_ok:
	mov sclip_first, ax
	cmp dx, [bx+DS_X2]
	jle sclip_last_ok
	mov dx, [bx+DS_X2]
sclip_last_ok:
	mov sclip_last, dx

	; If both ends of the seg are closer than the sprite, it's in front of it. If
	; both are farther away, it's behind it.
	xor cx, cx
	mov ax, [bp+VIS_SCALE]
	mov dx, [bp+VIS_SCALE+2]
	cmp dx, [bx+DS_SCALE1+2]
	jg sclip_farther_1
	jl sclip_closer_1
	cmp ax, [bx+DS_SCALE1]
	ja sclip_farther_1
sclip_closer_1:
	inc cx
sclip_farther_1:
	cmp dx, [bx+DS_SCALE2+2]
	jg sclip_farther_2
	jl sclip_closer_2
	cmp ax, [bx+DS_SCALE2]
	ja sclip_farther_2
sclip_closer_2:
	inc cx
sclip_farther_2:
	dec cx
	js sclip_behind
	jnz sclip_in_front
	push bx
	push word ptr [bx+DS_CURLINE+2]
	push word ptr [bx+DS_CURLINE]
	mov ax, [bp+VIS_GX]
	mov dx, [bp+VIS_GX+2]
	mov bx, [bp+VIS_GY]
	mov cx, [bp+VIS_GY+2]
	call R_PointOnSegSide_		; it takes the parameter off the stack
	pop bx
	test al, al
	jnz sclip_in_front

sclip_behind:
	cmp word ptr [bx+DS_MASKEDTEXTURECOL], 0
	je sclip_restart
	push bx
	mov ax, bx
	mov dx, sclip_first
	mov bx, sclip_last
	call R_RenderMaskedSegRange_
	cld
	pop bx
	jmp sclip_restart

sclip_end:
	pop es
	pop bp
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret

sclip_in_front:
	test byte ptr [bx+DS_SILHOUETTE], SIL_BOTTOM
	jz sclip_no_bottom
	mov ax, [bp+VIS_GZ+2]
	cmp ax, [bx+DS_BSILHEIGHT+2]
	jg sclip_no_bottom
	jl sclip_bottom
	mov ax, [bp+VIS_GZ]
	cmp ax, [bx+DS_BSILHEIGHT]
	jae sclip_no_bottom
sclip_bottom:
	clipcolumns DS_SPRBOTTOMCLIP, _floorclip, VIEWHEIGHT
sclip_no_bottom:

	test byte ptr [bx+DS_SILHOUETTE], SIL_TOP
	jz sclip_no_top
	mov ax, sclip_top+2
	cmp ax, [bx+DS_TSILHEIGHT+2]
	jl sclip_no_top
	jg sclip_tops
	mov ax, sclip_top
	cmp ax, [bx+DS_TSILHEIGHT]
	jbe sclip_no_top
sclip_tops:
	clipcolumns DS_SPRTOPCLIP, _ceilingclip, -1
sclip_no_top:
	jmp sclip_restart
R_ClipSprite_ endp


; Jumps to target if a <= b, for two heights in the segment of the sectors.
heightle macro a, b, target
	local greater
	mov ax, es:[a+2]
	cmp ax, es:[b+2]
	jl target
	jg greater
	mov ax, es:[a]
	cmp ax, es:[b]
	jbe target
greater:
endm

; Jumps to target if they're different.
heightne macro a, b, target
	mov ax, es:[a]
	cmp ax, es:[b]
	jne target
	mov ax, es:[a+2]
	cmp ax, es:[b+2]
	jne target
endm

; Sets the flags of linedef. It does the same as R_RecalcLineFlags in r_draw.c.
; It's called once per frame for every line that's in view.
;
; Changes ax, bx, dx and es.
recalclineflags proc near
	les bx, dword ptr _linedef
	mov ax, __g_gametic
	mov es:[bx+LINE_R_VALIDCOUNT], ax
	test byte ptr es:[bx+LINE_FLAGS], ML_TWOSIDED
	jnz flags_two_sided
	mov dl, RF_CLOSED
	jmp flags_line_segment

flags_two_sided:
	push si
	push di
	push cx
	les bx, dword ptr _curline
	mov cx, es:[bx+SEG_SIDENUM]
	imul cx, cx, SIDE_SIZE
	add cx, __g_sides			; cx = side
	mov si, _frontsector
	les di, dword ptr _backsector

	heightle di+SECTOR_CEILING, si+SECTOR_FLOOR, flags_closed
	heightle si+SECTOR_CEILING, di+SECTOR_FLOOR, flags_closed
	heightle di+SECTOR_CEILING, di+SECTOR_FLOOR, flags_shut

flags_open:
	; Is there nothing to see? Then it's a line used for triggers
	xor dl, dl
	heightne di+SECTOR_CEILING, si+SECTOR_CEILING, flags_done
	heightne di+SECTOR_FLOOR, si+SECTOR_FLOOR, flags_done
	mov ax, es:[di+SECTOR_CEILINGPIC]
	cmp ax, es:[si+SECTOR_CEILINGPIC]
	jne flags_done
	mov ax, es:[di+SECTOR_FLOORPIC]
	cmp ax, es:[si+SECTOR_FLOORPIC]
	jne flags_done
	mov ax, es:[di+SECTOR_LIGHT]
	cmp ax, es:[si+SECTOR_LIGHT]
	jne flags_done
	mov es, __g_sides+2
	mov bx, cx
	cmp word ptr es:[bx+SIDE_MIDDLE], 0
	jne flags_done
	mov dl, RF_IGNORE
	jmp short flags_done

flags_shut:
	; The door is closed because the back is shut. Preserve a kind of transparent
	; door or lift, and skies
	mov bx, cx
	heightle si+SECTOR_CEILING, di+SECTOR_CEILING, flags_top_ok
	push es
	mov es, __g_sides+2
	cmp word ptr es:[bx+SIDE_TOP], 0
	pop es
	je flags_open
flags_top_ok:
	heightle di+SECTOR_FLOOR, si+SECTOR_FLOOR, flags_bottom_ok
	push es
	mov es, __g_sides+2
	cmp word ptr es:[bx+SIDE_BOTTOM], 0
	pop es
	je flags_open
flags_bottom_ok:
	cmp word ptr es:[di+SECTOR_CEILINGPIC], SKYFLATNUM
	jne flags_closed
	cmp word ptr es:[si+SECTOR_CEILINGPIC], SKYFLATNUM
	jne flags_closed
	jmp flags_open

flags_closed:
	mov dl, RF_CLOSED
flags_done:
	pop cx
	pop di
	pop si
	les bx, dword ptr _linedef
flags_line_segment:
	mov ax, es:[bx+LINE_R_FLAGS]
	and ax, ML_MAPPED_HIGH shl 8
	or al, dl
	mov es:[bx+LINE_R_FLAGS], ax
	ret
recalclineflags endp


ifdef TANDY2000
; void V_DrawPost2(uint8_t __far* dest, const byte __far* source, uint16_t mask, uint16_t count, uint16_t oddrow)
; Draws one post of a patch without scaling.
;
; input:
;   es:di = dest
;   dx:si = source
;   bl = mask of the pixel
;   cx = count, at least 1
;   ax = 1 if the first row is an odd row, 0 if not

	public V_DrawPost2_
postrow macro odd
	lodsb
	mov bl, al
plane = 0
rept 3
	mov al, cs:[bx+_colormaps+odd*COLORMAP_ODD+plane*COLORMAP_PLANE]
	mov ah, es:[di+plane*PLANEPITCH]
	xor al, ah
	and al, dl
	xor al, ah
	mov es:[di+plane*PLANEPITCH], al
plane = plane + 1
endm
	add di, SCREENPITCH
	dec cx
endm

V_DrawPost2_ proc far
	push ds
	mov ds, dx
	mov dl, bl
	xor bh, bh
	cld
	shr ax, 1
	jc post_odd

post_even:
	postrow 0
	jz post_end
post_odd:
	postrow 1
	jz post_end
	jmp post_even

post_end:
	pop ds
	ret
V_DrawPost2_ endp

else
; void V_DrawPatchNotScaled(int16_t x, int16_t y, const patch_t __far* patch)
; Draws a patch without scaling. The pixels are pairs of colors.
;
; input:
;   ax = x
;   dx = y
;   cx:bx = patch

dpns_y			equ [bp-2]
dpns_dest		equ [bp-4]	; offset of the column in row 0
dpns_width		equ [bp-6]	; columns to do
dpns_patch		equ [bp-8]	; offset of the patch

	public V_DrawPatchNotScaled_
V_DrawPatchNotScaled_ proc far
	push si
	push di
	push ds
	enter 8, 0
	mov ds, cx
	mov es, ss:_screenSegment
	cld

	sub dx, [bx+PATCH_TOPOFFSET]
	mov dpns_y, dx
	sub ax, [bx+PATCH_LEFTOFFSET]
	mov dx, 00ff0h				; dl = mask of the pixel to draw, dh = to keep
	sar ax, 1
	jnc dpns_even
	xchg dl, dh
dpns_even:
	add ax, word ptr ss:__s_screen
	mov dpns_dest, ax
	mov ax, [bx+PATCH_IMAGEWIDTH]
	or ax, ax
	jle dpns_end
	mov dpns_width, ax
	mov dpns_patch, bx

dpns_column:
	mov si, [bx+PATCH_COLUMNOFS]
	add bx, 4
	add si, dpns_patch
	jmp short dpns_post

dpns_row_even:
	lodsb
	and al, dl
	mov ah, es:[di]
	and ah, dh
	or  al, ah
	stosb
	add di, SCREENPITCH - 1
	dec cx
	jz dpns_post_end
dpns_row_odd:
	lodsb
	ror al, 4					; swap the colors
	and al, dl
	mov ah, es:[di]
	and ah, dh
	or  al, ah
	stosb
	add di, SCREENPITCH - 1
	dec cx
	jnz dpns_row_even

dpns_post_end:
	inc si
dpns_post:
	lodsw						; al = topdelta, ah = length
	cmp al, 0ffh
	je dpns_next
	inc si
	mov cl, ah
	xor ch, ch
	jcxz dpns_post_end
	xor ah, ah
	add ax, dpns_y
	imul di, ax, SCREENPITCH
	add di, dpns_dest
	shr ax, 1
	jnc dpns_row_even
	jmp dpns_row_odd

dpns_next:
	xchg dl, dh
	cmp dl, 0f0h
	jne dpns_same_byte
	inc word ptr dpns_dest
dpns_same_byte:
	dec word ptr dpns_width
	jnz dpns_column

dpns_end:
	leave
	pop ds
	pop di
	pop si
	ret
V_DrawPatchNotScaled_ endp
endif


; void R_DrawMaskedColumnSprite(const draw_column_vars_t *dcvars, const column_t __far* column)
; Draws all the posts of a column. It does the same as R_DrawMaskedColumn in
; r_draw.c does with R_DrawColumnSprite, except that it never starts at the
; pixel above the post, which could be anything.
;
; input:
;   bx = dcvars
;   es:si = column

_DATA segment
masked_yh		dw ?		; last row that isn't clipped
masked_yl		dw ?		; first row that isn't clipped
masked_base		dw ?		; texturemid >> COLEXTRABITS
masked_step		dw ?
masked_colormap	dw ?
masked_dest		dw ?		; offset of the column in the back buffer
sprite_x2		dw ?		; column * 2
sprite_frac		dd ?		; column of the patch
sprite_patch	dw ?		; segment of the patch
_DATA ends

	public R_DrawMaskedColumnSprite_
R_DrawMaskedColumnSprite_ proc far
	cmp byte ptr es:[si], 0ffh
	jne masked_init
	ret
masked_init:
	push bp

	mov di, [bx+DC_X]
	mov ax, di
	columnoffset ax
	mov masked_dest, ax
	shl di, 1
	mov bp, _mfloorclip
	mov ax, ds:[bp+di]
	dec ax
	mov masked_yh, ax
	mov bp, _mceilingclip
	mov ax, ds:[bp+di]
	inc ax
	mov masked_yl, ax
	mov al, OPCODE_JMP
	call masked_scale
	call masked_vars
	call drawposts
	pop bp
	ret
R_DrawMaskedColumnSprite_ endp


; void R_DrawSpriteColumns(const draw_column_vars_t *dcvars, const patch_t __far* patch, fixed_t frac, fixed_t xiscale)
; Draws the columns of a sprite, starting with column frac of the patch and ending
; with the last one of the patch or of the view window.
;
; input:
;   bx = dcvars
;   es = patch, its offset is 0
;   dx:ax = frac
;   cx:di = xiscale

	public R_DrawSpriteColumns_
R_DrawSpriteColumns_ proc far
	push bp

	; A sprite can start just after the last column of the view
	cmp word ptr [bx+DC_X], VIEWWINDOWWIDTH
	jge sprite_end

	mov sprite_patch, es
	mov word ptr sprite_frac, ax
	mov word ptr sprite_frac+2, dx
	mov word ptr cs:[xiscale_lo-2], di
	mov word ptr cs:[xiscale_hi-2], cx
	mov ax, es:[PATCH_IMAGEWIDTH]
	cmp dx, ax					; is there a column frac?
	jae sprite_end
	mov word ptr cs:[sprite_width-2], ax
	mov ax, [bx+DC_X]
	shl ax, 1
	mov sprite_x2, ax

	cmp _spryscale+2, 1			; sets the carry flag if it's 0
	mov al, OPCODE_JMP
	jnc sprite_bigscale
	mov al, OPCODE_SKIP
sprite_bigscale:
	call masked_scale
	call masked_vars

sprite_column:
	; is something of this column visible?
	mov bx, sprite_x2
	mov si, _mfloorclip
	mov ax, [bx+si]
	dec ax
	mov si, _mceilingclip
	mov dx, [bx+si]
	inc dx
	cmp dx, ax
	jg sprite_next
	mov masked_yh, ax
	mov masked_yl, dx

	mov es, sprite_patch
	mov si, word ptr sprite_frac+2
	shl si, 2
	mov si, es:[si+PATCH_COLUMNOFS]
	cmp byte ptr es:[si], 0ffh
	je sprite_next
	shr bx, 1
	columnoffset bx
	mov masked_dest, bx
	call drawposts

sprite_next:
	mov ax, word ptr sprite_frac
	mov dx, word ptr sprite_frac+2
	add ax, 1234h
xiscale_lo label near
	adc dx, 1234h
xiscale_hi label near
	cmp dx, 1234h
sprite_width label near
	jae sprite_end				; also if it's negative
	mov word ptr sprite_frac, ax
	mov word ptr sprite_frac+2, dx
	mov ax, sprite_x2
	add ax, 2
	mov sprite_x2, ax
	cmp ax, VIEWWINDOWWIDTH * 2
	jb sprite_column

sprite_end:
	pop bp
	ret
R_DrawSpriteColumns_ endp


; Does drawposts have to look at the high word of spryscale? al = OPCODE_JMP or
; OPCODE_SKIP
masked_scale proc near
	mov cs:switch_bigscale_1, al
	mov cs:switch_bigscale_2, al
	ret
masked_scale endp


; Copies what drawposts needs from dcvars.
;
; input:
;   bx = dcvars
;
; Changes ax and dx.
masked_vars proc near
	mov ax, [bx+DC_FRACSTEP]
	mov masked_step, ax
	mov ax, [bx+DC_COLORMAP]
	mov masked_colormap, ax
	mov dx, [bx+DC_TEXTUREMID]
	mov ax, [bx+DC_TEXTUREMID+2]
	shl dx, 1
	rcl ax, 1
	mov dl, dh
	mov dh, al
	mov masked_base, dx
	ret
masked_vars endp


; Parts of drawposts for a scale of at least 1
masked_bigscale_1:
	mov ax, bx
	mul _spryscale+2
	add di, ax
	jmp masked_topscreen

masked_bigscale_2:
	mul _spryscale+2
	add bx, ax
	jmp masked_bottomscreen


; Draws the posts of a column, at least one.
;
; input:
;   es:si = column
;   masked_yh, masked_yl, masked_dest and what masked_vars and masked_scale set
;
; Changes all registers but ds and ss.
drawposts proc near
masked_post:
	; di:cx = topscreen = sprtopscreen + spryscale * topdelta
	mov al, es:[si]
	xor ah, ah
	mov bx, ax
	mul _spryscale
	mov cx, ax
	mov di, dx
	switch switch_bigscale_1, masked_bigscale_1
masked_topscreen:
	add cx, _sprtopscreen
	adc di, _sprtopscreen+2

	; bx = yh = (topscreen + spryscale * length - 1) >> FRACBITS
	mov al, es:[si+1]
	xor ah, ah
	mov bp, ax
	mul _spryscale
	mov bx, dx
	xchg ax, bp
	switch switch_bigscale_2, masked_bigscale_2
masked_bottomscreen:
	add bp, cx
	adc bx, di
	sub bp, 1
	sbb bx, 0

	; di = yl = (topscreen + FRACUNIT - 1) >> FRACBITS
	add cx, 0ffffh
	adc di, 0

	cmp bx, masked_yh
	jle masked_yh_ok
	mov bx, masked_yh
masked_yh_ok:
	cmp di, masked_yl
	jge masked_yl_ok
	mov di, masked_yl
masked_yl_ok:
	cmp di, bx
	jg masked_next

	; put a RET after the last row
	shl bx, 1
	mov bx, cs:[bx+textable+2]
	mov byte ptr cs:[bx], OPCODE_RET
	push bx

	; frac = ((texturemid - topdelta) >> COLEXTRABITS) + (yl - CENTERY) * fracstep
	mov ax, di
	shl di, 1
	sub ax, CENTERY
	mov cx, masked_step
	mul cx
	add ax, masked_base
	mov dl, es:[si]
	shl dl, 1
	sub ah, dl
	mov dx, ax
	cmp dh, 254					; rounded to just above the first pixel?
	jb masked_frac_ok
	xor dx, dx
masked_frac_ok:

	mov ax, cs:[di+textable]
	mov di, masked_colormap
	mov bp, masked_dest
	add si, 3
ifdef TANDY2000
	runtex
else
	push es
	mov es, _screenSegment
	pop ds
	xor bx, bx
	call ax
	push ds
	pop es
	push ss
	pop ds
endif
	sub si, 3
	pop bx
	mov byte ptr cs:[bx], OPCODE_MOV_R8

masked_next:
	mov al, es:[si+1]
	xor ah, ah
	add si, ax
	add si, 4
	cmp byte ptr es:[si], 0ffh
	je masked_end
	jmp masked_post

masked_end:
	ret
drawposts endp


; void R_DrawFuzzColumn(const draw_column_vars_t *dcvars)
; Creates a fuzzy image by copying pixels from adjacent ones above and below.
; On the Tandy 2000 half of the dots are black, on the Mindset the pixels are
; darkened with a color map.
;
; input:
;   ax = dcvars

fuzzup macro
	dw -SCREENPITCH
endm

fuzzdown macro
	dw SCREENPITCH
endm

	even
fuzzoffset label word
irp offs, <1,0,1,0,1,1,0,1,1,0,1,1,1,0,1,1,1,0,0,0,0,1,0,0,1,1,1,1,0,1,0,1,1,0,0,1,1,0,0,0,0,1,1,1,1,0,1,1,0,1>
if offs
	fuzzdown
else
	fuzzup
endif
endm
fuzzoffset_end label word

fuzzpos			dw offset fuzzoffset

	public R_DrawFuzzColumn_
R_DrawFuzzColumn_ proc far
	push bx
	push cx
	push dx
	push si
	push di

	; adjust borders, because of the pixels above and below
	mov bx, ax
	mov dx, [bx+DC_YL]
	cmp dx, 1
	jge fuzz_yl_ok
	mov dx, 1
fuzz_yl_ok:
	mov cx, [bx+DC_YH]
	cmp cx, VIEWHEIGHT - 2
	jle fuzz_yh_ok
	mov cx, VIEWHEIGHT - 2
fuzz_yh_ok:
	sub cx, dx
	inc cx
	jle fuzz_nothing

	imul di, dx, SCREENPITCH
	mov ax, [bx+DC_X]
	columnoffset ax
	add di, ax
ifdef TANDY2000
	shr dl, 1
	mov dl, 0cch
	jnc fuzz_even
	not dl
fuzz_even:
endif
	mov si, fuzzpos
	mov ds, _screenSegment

fuzz_row:
	mov bx, cs:[si]
	add si, 2
	cmp si, offset fuzzoffset_end
	je fuzz_restart
fuzz_draw:
ifdef TANDY2000
plane = 0
rept 3
	mov al, [bx+di+plane*PLANEPITCH]
	and al, dl
if COLSHIFT eq 0
	mov [di+plane*PLANEPITCH], al
else
	mov ah, al
	mov [di+plane*PLANEPITCH], ax
endif
plane = plane + 1
endm
	not dl
else
	; the colors come from the row above or below, so swap them
	mov bl, [bx+di]
	xor bh, bh
	mov al, byte ptr ss:[bx+_fullcolormap+FUZZ_COLORMAP+256]
if COLSHIFT eq 0
	mov [di], al
else
	mov ah, al
	mov [di], ax
if COLSHIFT eq 2
	mov [di+2], ax
endif
endif
endif
	add di, SCREENPITCH
	loop fuzz_row

	push ss
	pop ds
	mov cs:fuzzpos, si

fuzz_nothing:
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret

fuzz_restart:
	mov si, offset fuzzoffset
	jmp fuzz_draw
R_DrawFuzzColumn_ endp


; void V_DrawOverlay(uint16_t dest, uint16_t bits, uint16_t words)
; Draws MESSAGEROWS rows of a message, see V_DrawMessage.
;
; input:
;   di = dest
;   si = bits, first the version on black, then the one on white
;   ax = words of a row that are used

MESSAGEROWS		equ 8

ifdef TANDY2000
ROWPITCH		equ PLANEPITCH
else
ROWPITCH		equ SCREENPITCH
endif

	public V_DrawOverlay_
V_DrawOverlay_ proc far
	push ds
	push es
	mov dx, _screenSegment
	mov ds, dx
	mov es, dx
	cld
	mov dx, ax
ifdef TANDY2000
	mov bx, MESSAGEROWS * 3
else
	mov bx, MESSAGEROWS
endif
overlay_row:
	mov cx, dx
overlay_word:
	mov ax, [di]
if ROWPITCH eq 120 and SCREENPITCH eq 360
	; The message is there for the bytes of the even and the odd columns.
	; copyword only uses the half of a byte that's right for the column.
	and ax, [si+DOTBYTES]
	or  ax, [si]
	stosw
	mov ax, [di+ODDCOLUMNS-2]
	and ax, [si+DOTBYTES]
	or  ax, [si]
	mov [di+ODDCOLUMNS-2], ax
else
	and ax, [si+MESSAGEROWS*SCREENPITCH]
	or  ax, [si]
	stosw
endif
	add si, 2
	loop overlay_word
	add si, ROWPITCH
	sub si, dx
	sub si, dx
	add di, ROWPITCH
	sub di, dx
	sub di, dx
	dec bx
	jnz overlay_row
	pop es
	pop ds
	ret
V_DrawOverlay_ endp



ifdef TANDY2000
VRAM_SEGMENT	equ 0e000h
VRAMPITCH		equ 80		; bytes per line
VRAMOFFSET		equ 40 * VRAMPITCH + 10
PLANE_PORT		equ 01a0h
PLANE_0			equ 31h		; show the graphics, write to plane 0

; Sets the registers that copyword needs, for 120 columns.
copymasks macro
if VIEWWINDOWWIDTH eq 120
	mov dx, 0f0f0h
	mov bp, 0f0fh
endif
endm

; Copies 2 bytes of a plane from the back buffer to the frame buffer.
copyword macro
if VIEWWINDOWWIDTH eq 120
	; the left 4 dots are of an even column, the right 4 of an odd one
	lodsw
	and ax, dx
	mov bx, [si+ODDCOLUMNS-2]
	and bx, bp
	or  ax, bx
	stosw
else
	movsw
endif
endm

; Copies a row of a plane to two lines. si goes to the next plane, di to the
; next line.
copyplane macro plane
	local copy_words
	mov al, plane
	out dx, al
if VIEWWINDOWWIDTH eq 120
	; from the back buffer to the first line, and from there to the second one
	mov ds, ss:_screenSegment
	copymasks
	mov cl, DOTBYTES / 2 / 10
copy_words:
rept 10
	copyword
endm
	dec cl
	jnz copy_words
	mov dx, PLANE_PORT
	add si, PLANEPITCH - DOTBYTES
	push si
	push es
	pop ds
	lea si, [di-DOTBYTES]
	add di, VRAMPITCH - DOTBYTES
	mov cl, DOTBYTES / 2
	rep movsw
	pop si
else
	mov cl, DOTBYTES / 2
	rep movsw
	sub si, DOTBYTES
	add di, VRAMPITCH - DOTBYTES
	mov cl, DOTBYTES / 2
	rep movsw
endif
endm


; void I_CopyRows(uint8_t rows)
; Copies the top rows of the back buffer to the screen. The planes are done row
; by row, so there's no moment when they're of different frames.
;
; input:
;   al = rows

	public I_CopyRows_
I_CopyRows_ proc far
	push bx
	push cx
	push dx
	push si
	push di
	push bp
	push es

	mov ch, al
	push cx
	cld
	mov ax, VRAM_SEGMENT
	mov es, ax
	mov ds, _screenSegment
	xor si, si
	mov di, VRAMOFFSET
	mov dx, PLANE_PORT
	xor ch, ch

copy_row:
	copyplane PLANE_0
	sub di, VRAMPITCH + DOTBYTES
	copyplane PLANE_0 + 1
	sub di, VRAMPITCH + DOTBYTES
	copyplane PLANE_0 + 3
	add di, VRAMPITCH - DOTBYTES
	pop ax
	dec ah
	jz copy_done
	push ax
	jmp copy_row

copy_done:
	push ss
	pop ds
	pop es
	pop bp
	pop di
	pop si
	pop dx
	pop cx
	pop bx
	ret
I_CopyRows_ endp


; void I_MeltColumn(uint16_t column, uint16_t src, uint16_t dest, uint16_t count)
; Moves count rows of the screen down, from row src to row dest, and copies the
; rows between them from the back buffer. A column is 16 dots wide.
;
; input:
;   ax = column
;   dx = src
;   bx = dest
;   cx = count

_DATA segment
melt_plane		db ?
				db ?
melt_from		dw ?		; last line to move
melt_to			dw ?
melt_lines		dw ?
melt_source		dw ?		; new rows in the back buffer
melt_dest		dw ?
melt_rows		dw ?
_DATA ends

	public I_MeltColumn_
I_MeltColumn_ proc far
	push bx
	push si
	push di
	push bp
	push es

	shl ax, 1
	mov bp, ax					; bp = column in bytes
	shl cx, 1
	mov melt_lines, cx
	mov melt_rows, bx
	sub melt_rows, dx

	; the last line of row n is n * 2 + 1
	mov si, dx
	shl si, 1
	add si, cx
	dec si
	imul si, si, VRAMPITCH
	add si, bp
	add si, VRAMOFFSET
	mov melt_from, si

	mov di, bx
	shl di, 1
	add di, cx
	dec di
	imul di, di, VRAMPITCH
	add di, bp
	add di, VRAMOFFSET
	mov melt_to, di

	imul di, dx, VRAMPITCH * 2
	add di, bp
	add di, VRAMOFFSET
	mov melt_dest, di

	imul si, dx, SCREENPITCH
	add si, bp
	mov melt_source, si

	cld
	mov ax, VRAM_SEGMENT
	mov es, ax
	mov melt_plane, PLANE_0

melt_next_plane:
	mov al, melt_plane
	mov dx, PLANE_PORT
	out dx, al

	mov si, melt_from
	mov di, melt_to
	mov cx, melt_lines
	jcxz melt_new
melt_move:
	mov ax, es:[si]
	mov es:[di], ax
	sub si, VRAMPITCH
	sub di, VRAMPITCH
	loop melt_move

melt_new:
	mov si, melt_source
	mov di, melt_dest
	mov cx, melt_rows
	mov ds, _screenSegment
	copymasks
melt_copy:
	copyword
	mov ax, es:[di-2]
	mov es:[di+VRAMPITCH-2], ax
	add di, VRAMPITCH * 2 - 2
	add si, SCREENPITCH - 2
	loop melt_copy
	push ss
	pop ds

	add melt_source, PLANEPITCH
	; 31h, 32h, 34h
	mov al, melt_plane
	inc al
	cmp al, PLANE_0 + 1
	je melt_again
	inc al
	cmp al, PLANE_0 + 3
	jne melt_end
melt_again:
	mov melt_plane, al
	jmp melt_next_plane

melt_end:
	pop es
	pop bp
	pop di
	pop si
	pop bx
	ret
I_MeltColumn_ endp
endif


ifndef TANDY2000
; void MSFX_Service(void)
; Plays the sound effects: gives the sound coprocessor the next sample of each
; voice. This writes the same as SET SOUND REGISTERS of the BIOS, but that goes
; through all the registers to find the ones that have to change.
; Called from an interrupt that has saved all registers, with ds = DGROUP.

CSP_DATA		equ 082a0h
CSP_COMMAND		equ 082a2h	; write: number of a register, read: status
CSP_BUSY		equ 2
CSP_VOLUME		equ 1ch		; number of the volume register of voice 0

; A frequency count is the pitch in Hz * 8.0282,
; a PC speaker sample is 1193182 / the pitch in Hz
SAMPLE_TO_FREQUENCY equ 9579100
MIN_SAMPLE		equ (SAMPLE_TO_FREQUENCY / 07fffh + 1)

; voice_t
VOICE_SOUND		equ 0
VOICE_LENGTHLEFT equ 4
VOICE_LASTSAMPLE equ 6
VOICE_VOLUME	equ 8
SIZEOF_VOICE	equ 9
MSFX_VOICES		equ 3

; cspregisters_t
CSP_FREQUENCIES	equ 2
CSP_VOLUMES		equ 10

; Waits until the coprocessor has read the previous byte, but not forever.
; dx = CSP_COMMAND, changes al and cx
cspwait macro
	local wait_loop
	mov cx, 0ffffh
wait_loop:
	in al, dx
	test al, CSP_BUSY
	loopnz wait_loop
endm

; bh = number of the register, bl = value, changes al, cx and dx
cspwrite proc near
	mov dx, CSP_COMMAND
	cspwait
	mov al, bh
	out dx, al
	cspwait
	mov al, bl
	mov dx, CSP_DATA
	out dx, al
	ret
cspwrite endp

; numbers of the frequency registers of the voices, low and high byte
cspfrequencies	db 00h, 01h, 02h, 03h, 20h, 22h

	public MSFX_Service_
MSFX_Service_ proc far
	mov si, offset DGROUP:_msfx_voices
	xor di, di					; di = voice
	xor bp, bp					; bp = is there a voice with a sound?
msfx_voice:
	xor ax, ax					; ax = sample
	les bx, [si+VOICE_SOUND]
	mov cx, es
	jcxz msfx_sample			; no sound
	inc bp
	cmp [si+VOICE_LENGTHLEFT], ax
	je msfx_end
	dec word ptr [si+VOICE_LENGTHLEFT]
	mov ax, es:[bx]
	add word ptr [si+VOICE_SOUND], 2
msfx_sample:
	cmp ax, [si+VOICE_LASTSAMPLE]
	je msfx_next
	mov [si+VOICE_LASTSAMPLE], ax
	xor bl, bl					; bl = volume
	or ax, ax
	jz msfx_volume

	mov bx, ax
	cmp bx, MIN_SAMPLE
	jae msfx_divide
	mov bx, MIN_SAMPLE
msfx_divide:
	mov dx, SAMPLE_TO_FREQUENCY shr 16
	mov ax, SAMPLE_TO_FREQUENCY and 0ffffh
	div bx
	shl di, 1
	mov word ptr _msfx_registers[di+CSP_FREQUENCIES], ax
	mov bl, al
	mov bh, cs:cspfrequencies[di]
	push ax
	call cspwrite
	pop ax
	mov bl, ah
	mov bh, cs:cspfrequencies[di+1]
	call cspwrite
	shr di, 1
	mov bl, [si+VOICE_VOLUME]

msfx_volume:
	cmp bl, _msfx_registers[di+CSP_VOLUMES]
	je msfx_next
	mov _msfx_registers[di+CSP_VOLUMES], bl
	mov ax, di
	mov bh, al
	add bh, CSP_VOLUME
	call cspwrite

msfx_next:
	add si, SIZEOF_VOICE
	inc di
	cmp di, MSFX_VOICES
	jb msfx_voice

	or bp, bp
	jnz msfx_done
	mov _msfx_playing, 0
msfx_done:
	ret

msfx_end:
	mov word ptr [si+VOICE_SOUND], ax
	mov word ptr [si+VOICE_SOUND+2], ax
	jmp msfx_sample
MSFX_Service_ endp
endif


; void __interrupt __far TS_ServiceSchedule(void)
; Interrupt service routine of the timer. It plays the sound effects, updates the
; clock and calls the original one every 65536 ticks of 1193182 Hz, or every
; 10 ms on the Tandy 2000.

EOI_80186		equ 0ff22h
TIMERINT		equ 8
ifdef TANDY2000
TANDY2000_BIOS_RATE equ 11932	; see a_taskmn.c
endif

; task_t
TASK_SERVICE	equ 0
TASK_RATE		equ 4
TASK_COUNT		equ 6
TASK_ACTIVE		equ 8

	public TS_ServiceSchedule_
TS_ServiceSchedule_ proc far
	push ax
	push ds
	mov ax, seg DGROUP
	mov ds, ax

ifdef TANDY2000
	cmp _PCFX_Sound, 0
else
	cmp _msfx_playing, 0
endif
	jne service_sound
service_clock:
	mov ax, _taskServiceRate
	cmp _tasks+TASK_ACTIVE, 0
	je service_bios
	add word ptr _tasks+TASK_COUNT, ax
	jc service_task
	mov ax, word ptr _tasks+TASK_COUNT
	cmp ax, word ptr _tasks+TASK_RATE
	jae service_task
service_task_done:
	mov ax, _taskServiceRate
service_bios:
	add _taskServiceCount, ax
ifdef TANDY2000
	cmp _taskServiceCount, TANDY2000_BIOS_RATE
	jae service_chain
else
	jc service_chain
endif

	push dx
	mov dx, EOI_80186
	mov ax, TIMERINT
	out dx, ax
	pop dx
	pop ds
	pop ax
	iret

service_sound:
	pusha
	push es
	cld
ifdef TANDY2000
	call PCFX_Service_
else
	call MSFX_Service_
endif
	pop es
	popa
	jmp service_clock

service_task:
	mov ax, word ptr _tasks+TASK_RATE
	sub word ptr _tasks+TASK_COUNT, ax
	pusha
	push es
	cld
	call dword ptr _tasks+TASK_SERVICE
	pop es
	popa
	jmp service_task_done

service_chain:
ifdef TANDY2000
	sub _taskServiceCount, TANDY2000_BIOS_RATE
endif
	; jump to OldInt8 with the registers as they were
	mov ax, _OldInt8
	mov cs:old_int8, ax
	mov ax, _OldInt8+2
	mov cs:old_int8+2, ax
	pop ds
	pop ax
	jmp dword ptr cs:old_int8

old_int8		dw ?, ?
TS_ServiceSchedule_ endp

IVMINDA_TEXT ends
	end
