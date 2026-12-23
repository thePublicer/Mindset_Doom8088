/* Emacs style mode select   -*- C++ -*-
 *-----------------------------------------------------------------------------
 *
 *
 *  PrBoom: a Doom port merged with LxDoom and LSDLDoom
 *  based on BOOM, a modified and improved DOOM engine
 *  Copyright (C) 1999 by
 *  id Software, Chi Hoang, Lee Killough, Jim Flynn, Rand Phares, Ty Halderman
 *  Copyright (C) 1999-2000 by
 *  Jess Haas, Nicolas Kalkhof, Colin Phipps, Florian Schulze
 *  Copyright 2005, 2006 by
 *  Florian Schulze, Colin Phipps, Neil Stevens, Andrey Budko
 *  Copyright 2023-2025 by
 *  Frenkel Smeijers
 *
 *  This program is free software; you can redistribute it and/or
 *  modify it under the terms of the GNU General Public License
 *  as published by the Free Software Foundation; either version 2
 *  of the License, or (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA
 *  02111-1307, USA.
 *
 * DESCRIPTION:
 *      Fixed point arithemtics, implementation.
 *
 *-----------------------------------------------------------------------------*/

#ifndef __M_FIXED__
#define __M_FIXED__

#include "config.h"
#include "doomtype.h"


/*
 * Fixed point, 32bit as 16.16.
 */

#define FRACBITS 16
#define FRACUNIT (1L<<FRACBITS)


typedef int32_t fixed_t;

/*
 * Absolute Value
 *
 */

#include <stdlib.h>
#define D_abs labs


/*
 * v >> 8 and v >> 12, without the loop that Watcom makes of it
 */

#if defined __WATCOMC__ && defined _M_I86
fixed_t FixedShr8(fixed_t v);
#pragma aux FixedShr8 =	\
	"mov al, ah"		\
	"mov ah, dl"		\
	"mov dl, dh"		\
	"shl dh, 1"			\
	"sbb dh, dh"		\
	parm [dx ax]		\
	value [dx ax]		\
	modify exact [ax dx]
#else
#define FixedShr8(v)	((fixed_t)(v) >> 8)
#endif

#if defined MACHINE_80186
fixed_t FixedShr12(fixed_t v);
#pragma aux FixedShr12 =	\
	".186"				\
	"shr ax, 12"		\
	"mov cx, dx"		\
	"shl cx, 4"			\
	"or ax, cx"			\
	"sar dx, 12"		\
	parm [dx ax]		\
	value [dx ax]		\
	modify exact [ax cx dx]
#else
#define FixedShr12(v)	((fixed_t)(v) >> 12)
#endif


/*
 * a * b, without calling Watcom's function for two 32-bit numbers
 */

#if defined MACHINE_80186
int32_t Mul3216(int32_t a, int16_t b);
#pragma aux Mul3216 =	\
	".186"				\
	"mov cx, ax"		\
	"xchg ax, dx"		\
	"mul bx"			\
	"xchg ax, cx"		\
	"mov si, ax"		\
	"mul bx"			\
	"add dx, cx"		\
	"sar bx, 15"		\
	"and bx, si"		\
	"sub dx, bx"		\
	parm [dx ax] [bx]	\
	value [dx ax]		\
	modify exact [ax bx cx dx si]
#else
#define Mul3216(a, b)	((int32_t)(a) * (int16_t)(b))
#endif


/*
 * Fixed Point Multiplication
 */

fixed_t CONSTFUNC FixedMul(fixed_t a, fixed_t b);
fixed_t CONSTFUNC FixedMulAngle(fixed_t a, fixed_t b);
fixed_t CONSTFUNC FixedMul3216(fixed_t a, uint16_t blw);


//Approx Reciprocal of v
// Divide FFFFFFFFh by a number.
#if defined C_ONLY && !defined MACHINE_80186
#define FixedReciprocal(v)      (0xffffffffu/(v))
#define FixedReciprocalBig(v)   (0xffffffffu/(v))
#define FixedReciprocalSmall(v) (0xffffffffu/(uint16_t)(v))
#else
fixed_t  CONSTFUNC FixedReciprocal(fixed_t v);
uint16_t CONSTFUNC FixedReciprocalBig(fixed_t v);
fixed_t  CONSTFUNC FixedReciprocalSmall(uint16_t v);
#endif


/*
 * Fixed Point Division approximation
 */

fixed_t CONSTFUNC FixedApproxDiv(fixed_t a, fixed_t b);

#endif
