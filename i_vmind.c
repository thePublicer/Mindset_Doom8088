/*-----------------------------------------------------------------------------
 *
 *
 *  Copyright (C) 2023-2026 Frenkel Smeijers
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
 * DESCRIPTION:
 *      Video code for the Mindset 320x200 16 colors
 *      Effective resolutions  30x128
 *                             60x128
 *                            120x128
 *
 *      There are two pixels per byte, the left one in the high nibble. The
 *      color maps turn a Doom color into a byte with two different colors that
 *      are swapped on odd rows, to get a checkerboard. See tools/mindwad.py.
 *
 *-----------------------------------------------------------------------------*/

#include <dos.h>
#include <stdint.h>
#include <stdlib.h>

#include "compiler.h"

#include "i_system.h"
#include "i_video.h"
#include "m_random.h"
#include "r_defs.h"
#include "v_video.h"
#include "w_wad.h"

#include "globdata.h"


#define SCREENPITCH	(SCREENWIDTH / 2)		// bytes per row of the back buffer
#define VRAMPITCH	(SCREENWIDTH_VGA / 2)	// bytes per row of the frame buffer
#define VRAMSIZE	(VRAMPITCH * SCREENHEIGHT_VGA)
#define VRAMOFFSET	(((SCREENWIDTH_VGA - SCREENWIDTH) / 4) + (((SCREENHEIGHT_VGA - SCREENHEIGHT) / 2) * VRAMPITCH))

#define COLUMNBYTES	(SCREENPITCH / VIEWWINDOWWIDTH)

#define VIDEOINT	0xef


// also used by i_vminda.asm
uint16_t screenSegment;
uint16_t vramSegment;


// The graphics coprocessor (GCP) copies the back buffer to the frame buffer,
// while the 80186 works on the next frame. The BIOS can do this too, but it
// takes longer than when the 80186 does it. So only the first copy is done by
// the BIOS. That leaves a packet with the parameters, which is used for all the
// other copies. The GCP's words are big-endian.

#define GCP_SEGMENT			0xbfd7
#define GCP_PACKET_OFFSET	4		// of GCP_SEGMENT, in words
#define GCP_PACKET_SEGMENT	5

#define PACKET_HEIGHT		6		// in words

#define SWAPBYTES(x)		(((x) << 8) | ((x) >> 8))

typedef struct
{
	uint16_t sourceoffset;
	uint16_t sourcesegment;
	uint16_t sourcewidth;	// in bytes
	int16_t  sourcex;
	int16_t  sourcey;
	int16_t  destx;
	int16_t  desty;
	uint16_t width;			// in pixels
	uint16_t height;
	uint16_t next;
} bltcopy_t;

static uint16_t __far* packet;


extern void I_BltCopy(uint16_t function, uint16_t count, uint16_t flags, int16_t x, int16_t y, const bltcopy_t __far* params);
#pragma aux I_BltCopy =	\
	"int 0xef"			\
	parm [ax] [cx] [dx] [si] [di] [es bx] modify [ax];

// The GCP's busy pin is connected to the 80186's test pin
extern void I_WaitForGCP(void);
#pragma aux I_WaitForGCP = "wait";

// Clear the status and start, just like the BIOS does
extern void I_StartGCP(uint16_t segment);
#pragma aux I_StartGCP =			\
	"mov es, ax"					\
	"mov dx, 0x8300"				\
	"cli"							\
	"mov word ptr es:[4], 0"		\
	"sti"							\
	"out dx, ax"					\
	parm [ax] modify [es dx];

void V_DrawPost2(uint8_t __far* dest, const byte __far* source, uint16_t masks, uint16_t count, uint16_t oddrow);
#pragma aux V_DrawPost2					\
	parm [es di] [dx si] [bx] [cx] [ax]	\
	modify [ax cx si di]

void V_DrawOverlay(uint16_t dest, uint16_t bits, uint16_t words);
#pragma aux V_DrawOverlay	\
	parm [di] [si] [ax]		\
	modify [ax bx cx dx si di]


// The screen is [SCREENPITCH * SCREENHEIGHT], followed by the message of
// V_DrawMessage(), twice.
#define MESSAGEROWS		8
#define MESSAGEOFFSET	(SCREENPITCH * SCREENHEIGHT)
#define MESSAGESIZE		(MESSAGEROWS * SCREENPITCH)
#define BACKBUFFERSIZE	(MESSAGEOFFSET + 2 * MESSAGESIZE)

static uint8_t __far* _s_screen;


#define NUMPALETTES	14

static uint16_t __far palettes[NUMPALETTES][16];


void I_ReloadPalette(void)
{
	char lumpName[8] = "PLAYPAL";
	if (_g_gamma != 0)
	{
		lumpName[7] = '0' + _g_gamma;
	}

	W_ReadLumpByNum(W_GetNumForName(lumpName), (byte __far*)palettes);
}


static void I_UploadNewPalette(int8_t pal)
{
	union REGS regs;
	struct SREGS sregs;

	segread(&sregs);
	regs.h.ah = 0x0a;	// set color palette
	regs.h.al = 0;		// border color
	regs.w.cx = 16;
	regs.w.dx = 0;
	regs.w.bx = D_FP_OFF(palettes[pal]);
	sregs.es  = D_FP_SEG(palettes[pal]);
	int86x(VIDEOINT, &regs, &regs, &sregs);
}


static void I_InitScreenCopy(void)
{
	union REGS regs;

	regs.h.ah = 0x02;	// set transfer mode
	regs.w.bx = 0;		// replace, opaque
	int86(VIDEOINT, &regs, &regs);

	bltcopy_t params;
	params.sourceoffset  = 0;
	params.sourcesegment = screenSegment;
	params.sourcewidth   = SCREENPITCH;
	params.sourcex       = 0;
	params.sourcey       = 0;
	params.destx         = (VRAMOFFSET % VRAMPITCH) * 2;
	params.desty         =  VRAMOFFSET / VRAMPITCH;
	params.width         = SCREENPITCH * 2;
	params.height        = SCREENHEIGHT;
	params.next          = 0xffff;
	I_BltCopy(0x0800, 1, 0, 0, 0, &params);
	I_WaitForGCP();

	const uint16_t __far* gcp = D_MK_FP(GCP_SEGMENT, 0);
	packet = D_MK_FP(SWAPBYTES(gcp[GCP_PACKET_SEGMENT]), SWAPBYTES(gcp[GCP_PACKET_OFFSET]));
}


//
// I_GetTextMode
// Returns the text mode that was set when the game was started.
// The Mindset starts in 40 columns, so it can be used with a TV.
// The first call must be before the screen mode is changed.
//
uint8_t I_GetTextMode(void)
{
	static uint8_t textmode = 0xff;

	if (textmode == 0xff)
	{
		union REGS regs;
		regs.h.ah = 0x0f;	// get video mode
		int86(0x10, &regs, &regs);
		textmode = regs.h.al <= 3 ? regs.h.al : 3;
	}

	return textmode;
}


uint8_t I_GetTextColumns(void)
{
	return I_GetTextMode() <= 1 ? 40 : 80;
}


void I_InitGraphicsHardwareSpecificCode(void)
{
	union REGS regs;

	regs.h.ah = 0x00;	// set screen mode
	regs.h.al = 2;		// 320x200, 16 colors
	int86(VIDEOINT, &regs, &regs);

	regs.h.ah = 0x0e;	// get buffer info
	int86(VIDEOINT, &regs, &regs);
	vramSegment = regs.w.bx;
	_fmemset(D_MK_FP(vramSegment, 0), 0, VRAMSIZE);

	I_ReloadPalette();
	I_UploadNewPalette(0);

	_s_screen = Z_MallocStatic(BACKBUFFERSIZE);
	screenSegment = D_FP_SEG(_s_screen) + (D_FP_OFF(_s_screen) >> 4);
	_s_screen = D_MK_FP(screenSegment, 0);
	_fmemset(_s_screen, 0, SCREENPITCH * SCREENHEIGHT);

	I_InitScreenCopy();
}


//
// I_WaitForScreenCopy
// Must be called before drawing to the back buffer again.
//
void I_WaitForScreenCopy(void)
{
	I_WaitForGCP();
}


void I_ShutdownGraphics(void)
{
	I_WaitForScreenCopy();
	I_SetScreenMode(I_GetTextMode());
}


static int8_t newpal;


//
// I_SetPalette
//
void I_SetPalette(int8_t pal)
{
	newpal = pal;
}


//
// I_FinishUpdate
//

#define NO_PALETTE_CHANGE 100

static boolean drawStatusBar = true;

void I_FinishUpdate(void)
{
	if (newpal != NO_PALETTE_CHANGE)
	{
		I_UploadNewPalette(newpal);
		newpal = NO_PALETTE_CHANGE;
	}

	uint16_t rows = drawStatusBar ? SCREENHEIGHT : SCREENHEIGHT - ST_HEIGHT;
	I_WaitForGCP();
	packet[PACKET_HEIGHT] = SWAPBYTES(rows);
	I_StartGCP(GCP_SEGMENT);
	drawStatusBar = true;
}


// R_DrawColumnSprite, R_DrawColumnWall, R_DrawColumnFlat and R_DrawFuzzColumn
// are in i_vminda.asm


//
// V_ClearViewWindow
//
void V_ClearViewWindow(void)
{
	_fmemset(_s_screen, 0, SCREENPITCH * (SCREENHEIGHT - ST_HEIGHT));
}


void V_InitDrawLine(void)
{
	// Do nothing
}


void V_ShutdownDrawLine(void)
{
	// Do nothing
}


inline static uint8_t V_SwapColors(uint8_t colors)
{
	return (colors >> 4) | (colors << 4);
}


//
// V_DrawLine()
//
// Draw a line in the frame buffer.
// Classic Bresenham w/ whatever optimizations needed for speed
//
// Passed the frame coordinates of line, and the color to be drawn
// Returns nothing
//
void V_DrawLine(int16_t x0, int16_t y0, int16_t x1, int16_t y1, uint8_t color)
{
	int16_t dx = abs(x1 - x0);
	int16_t sx = x0 < x1 ? 1 : -1;

	int16_t dy = -abs(y1 - y0);
	int16_t sy = y0 < y1 ? 1 : -1;

	int16_t err = dx + dy;

	uint8_t colors = fullcolormap[color];
	if (y0 & 1)
		colors = V_SwapColors(colors);

	uint8_t __far* row = &_s_screen[y0 * SCREENPITCH];

	while (true)
	{
		uint8_t mask = (x0 & 1) ? 0x0f : 0xf0;
		uint8_t __far* dest = &row[x0 >> 1];
		*dest = (*dest & ~mask) | (colors & mask);

		if (x0 == x1 && y0 == y1)
			break;

		int16_t e2 = 2 * err;

		if (e2 >= dy)
		{
			err += dy;
			x0  += sx;
		}

		if (e2 <= dx)
		{
			err += dx;
			y0  += sy;
			if (sy > 0)
				row += SCREENPITCH;
			else
				row -= SCREENPITCH;
			colors = V_SwapColors(colors);
		}
	}
}


/*
 * V_DrawBackground tiles a 64x64 patch over the entire screen, providing the
 * background for the Help and Setup screens, and plot text between levels.
 * cphipps - used to have M_DrawBackground, but that was used the framebuffer
 * directly, so this is my code from the equivalent function in f_finale.c
 */
void V_DrawBackground(int16_t backgroundnum)
{
	/* erase the entire screen to a tiled background */
	const byte __far* src = W_GetLumpByNum(backgroundnum);

	uint8_t __far* d = _s_screen;

	for (int16_t y = 0; y < SCREENHEIGHT; y++)
	{
		const byte __far* s = &src[(y & 63) * 32];

		for (uint8_t x = 0; x < SCREENPITCH; x += 32)
		{
			uint8_t len = 32;

			if (SCREENPITCH - x < 32)
				len = SCREENPITCH - x;

			_fmemcpy(&d[x], s, len);
		}

		d += SCREENPITCH;
	}

	Z_ChangeTagToCache(src);
}


void V_DrawRaw(int16_t num, uint16_t offset)
{
	const uint8_t __far* lump = W_TryGetLumpByNum(num);

	offset /= 2;

	if (lump != NULL)
	{
		uint16_t lumpLength = W_LumpLength(num);
		_fmemcpy(&_s_screen[offset], lump, lumpLength);
		Z_ChangeTagToCache(lump);
	}
	else
		W_ReadLumpByNum(num, &_s_screen[offset]);
}


//
// Draws a part of a lump that is as wide as the screen. x and width are in
// pixels and must be even. Returns false if there isn't enough memory for it.
//
boolean V_DrawRawPart(int16_t num, int16_t y, int16_t x, int16_t width)
{
	const uint8_t __far* lump = W_TryGetLumpByNum(num);
	if (lump == NULL)
		return false;

	const uint8_t __far* source = lump + x / 2;
	uint8_t __far* dest = &_s_screen[y * SCREENPITCH + x / 2];

	for (uint16_t i = W_LumpLength(num) / SCREENPITCH; i > 0; i--)
	{
		_fmemcpy(dest, source, width / 2);
		source += SCREENPITCH;
		dest   += SCREENPITCH;
	}

	Z_ChangeTagToCache(lump);
	return true;
}


void ST_Drawer(void)
{
	static boolean covered;

	if (!ST_NeedUpdate())
		drawStatusBar = false;
	else if (covered || !ST_RefreshParts())
	{
		ST_doRefresh();
		covered = false;
	}

	// A menu may be drawn over the status bar
	if (_g_menuactive)
		covered = true;
}


//
// V_DrawMessage
// Drawing a message takes a patch per letter. So when it changes, it's drawn
// behind the screen, on black and on white. Together they tell which pixels to
// change, and to what color.
//
void V_DrawMessage(int16_t (*drawtext)(void), boolean changed)
{
	static uint16_t words;

	if (changed)
	{
		uint8_t __far* screen = _s_screen;

		_s_screen = screen + MESSAGEOFFSET;
		_fmemset(_s_screen, 0x00, MESSAGESIZE);
		drawtext();

		_s_screen += MESSAGESIZE;
		_fmemset(_s_screen, 0xff, MESSAGESIZE);
		int16_t width = drawtext();

		_s_screen = screen;
		if (width > SCREENWIDTH)
			width = SCREENWIDTH;
		words = (width + 3) / 4;
	}

	V_DrawOverlay(0, MESSAGEOFFSET, words);
}


//
// Draws one post of a patch, whose pixels are pairs of colors already.
// fracstep is 8.8 fixed point.
//
static void V_DrawPost(int16_t x, int16_t y, const byte __far* source, uint16_t fracstep, int16_t count)
{
	uint8_t __far* dest = &_s_screen[y * SCREENPITCH + (x >> 1)];
	const uint8_t mask = (x & 1) ? 0x0f : 0xf0;
	const uint8_t keep = ~mask;
	uint8_t odd = y & 1;
	uint16_t frac = 0;

	while (count-- > 0)
	{
		uint8_t colors = source[frac >> 8];
		if (odd)
			colors = V_SwapColors(colors);

		*dest = (*dest & keep) | (colors & mask);

		dest += SCREENPITCH;
		frac += fracstep;
		odd  ^= 1;
	}
}


void V_DrawPatchNotScaled(int16_t x, int16_t y, const patch_t __far* patch)
{
	y -= patch->topoffset;
	x -= patch->leftoffset;

	int16_t width = patch->width;

	for (int16_t col = 0; col < width; col++, x++)
	{
		const column_t __far* column = (const column_t __far*)((const byte __far*)patch + (uint16_t)patch->columnofs[col]);

		// step through the posts in a column
		while (column->topdelta != 0xff)
		{
			const uint8_t length = column->length;
			if (length)
			{
				int16_t dy = y + column->topdelta;
				V_DrawPost2(&_s_screen[dy * SCREENPITCH + (x >> 1)], (const byte __far*)column + 3, (x & 1) ? 0xf00f : 0x0ff0, length, dy & 1);
			}

			column = (const column_t __far*)((const byte __far*)column + length + 4);
		}
	}
}


void V_DrawPatchScaled(int16_t x, int16_t y, const patch_t __far* patch)
{
	static const int32_t   DX  = (((int32_t)SCREENWIDTH)<<FRACBITS) / SCREENWIDTH_VGA;
	static const int16_t   DXI = ((((int32_t)SCREENWIDTH_VGA)<<FRACBITS) / SCREENWIDTH) >> 8;
	static const int32_t   DY  = ((((int32_t)SCREENHEIGHT)<<FRACBITS)+(FRACUNIT-1)) / SCREENHEIGHT_VGA;
	static const int16_t   DYI = ((((int32_t)SCREENHEIGHT_VGA)<<FRACBITS) / SCREENHEIGHT) >> 8;

	y -= patch->topoffset;
	x -= patch->leftoffset;

	const int16_t left   = ( x * DX ) >> FRACBITS;
	const int16_t right  = ((x + patch->width)  * DX) >> FRACBITS;
	const int16_t bottom = ((y + patch->height) * DY) >> FRACBITS;

	uint16_t   col = 0;

	for (int16_t dc_x = left; dc_x < right; dc_x++, col += DXI)
	{
		if (dc_x < 0)
			continue;
		else if (dc_x >= SCREENWIDTH)
			break;

		const column_t __far* column = (const column_t __far*)((const byte __far*)patch + (uint16_t)patch->columnofs[col >> 8]);

		// step through the posts in a column
		while (column->topdelta != 0xff)
		{
			int16_t dc_yl = (((y + column->topdelta) * DY) >> FRACBITS);

			if ((dc_yl >= SCREENHEIGHT) || (dc_yl > bottom))
				break;

			int16_t dc_yh = (((y + column->topdelta + column->length) * DY) >> FRACBITS);

			V_DrawPost(dc_x, dc_yl, (const byte __far*)column + 3, DYI, dc_yh - dc_yl);

			column = (const column_t __far*)((const byte __far*)column + column->length + 4);
		}
	}
}


// The screen melts in columns of 4 pixels
#define WIPECOLUMNS (SCREENPITCH / 2)

static  int16_t __far* wipe_y_lookup;


void wipe_StartScreen(void)
{
	// Do nothing
}


static boolean wipe_ScreenWipe(int16_t ticks)
{
	boolean done = true;

	uint16_t __far* frontbuffer = D_MK_FP(vramSegment, VRAMOFFSET);
	uint16_t __far* backbuffer  = (uint16_t __far*)_s_screen;

	while (ticks--)
	{
		for (int16_t i = 0; i < WIPECOLUMNS; i++)
		{
			if (wipe_y_lookup[i] < 0)
			{
				wipe_y_lookup[i]++;
				done = false;
				continue;
			}

			// scroll down columns, which are still visible
			if (wipe_y_lookup[i] < SCREENHEIGHT)
			{
				/* cph 2001/07/29 -
				 *  The original melt rate was 8 pixels/sec, i.e. 25 frames to melt
				 *  the whole screen, so make the melt rate depend on SCREENHEIGHT
				 *  so it takes no longer in high res
				 */
				int16_t dy = (wipe_y_lookup[i] < 16) ? wipe_y_lookup[i] + 1 : SCREENHEIGHT / 25;
				// At most dy shall be so that the column is shifted by SCREENHEIGHT (i.e. just invisible)
				if (wipe_y_lookup[i] + dy >= SCREENHEIGHT)
					dy = SCREENHEIGHT - wipe_y_lookup[i];

				uint16_t __far* s = &frontbuffer[i] + ((SCREENHEIGHT - dy - 1) * (VRAMPITCH / 2));
				uint16_t __far* d = &frontbuffer[i] + ((SCREENHEIGHT      - 1) * (VRAMPITCH / 2));

				// scroll down the column. Of course we need to copy from the bottom... up to
				// SCREENHEIGHT - yLookup - dy

				for (int16_t j = SCREENHEIGHT - wipe_y_lookup[i] - dy; j; j--)
				{
					*d = *s;
					d += -(VRAMPITCH / 2);
					s += -(VRAMPITCH / 2);
				}

				// copy new screen. We need to copy only between y_lookup and + dy y_lookup
				s = &backbuffer[i]  + wipe_y_lookup[i] * (SCREENPITCH / 2);
				d = &frontbuffer[i] + wipe_y_lookup[i] * (VRAMPITCH / 2);

				for (int16_t j = 0 ; j < dy; j++)
				{
					*d = *s;
					d += (VRAMPITCH / 2);
					s += (SCREENPITCH / 2);
				}

				wipe_y_lookup[i] += dy;
				done = false;
			}
		}
	}

	return done;
}


static void wipe_initMelt()
{
	wipe_y_lookup = Z_MallocStatic(WIPECOLUMNS * sizeof(int16_t));

	// setup initial column positions (y<0 => not ready to scroll yet)
	wipe_y_lookup[0] = -(M_Random() % 16);
	for (int8_t i = 1; i < WIPECOLUMNS; i++)
	{
		int8_t r = (M_Random() % 3) - 1;

		wipe_y_lookup[i] = wipe_y_lookup[i - 1] + r;

		if (wipe_y_lookup[i] > 0)
			wipe_y_lookup[i] = 0;
		else if (wipe_y_lookup[i] == -16)
			wipe_y_lookup[i] = -15;
	}
}


//
// D_Wipe
//
// CPhipps - moved the screen wipe code from D_Display to here
// The screens to wipe between are already stored, this just does the timing
// and screen updating

void D_Wipe(void)
{
	wipe_initMelt();

	boolean done;
	int32_t wipestart = I_GetTime() - 1;

	do
	{
		int32_t nowtime;
		int16_t tics;
		do
		{
			nowtime = I_GetTime();
			tics = nowtime - wipestart;
		} while (!tics);

		wipestart = nowtime;
		done = wipe_ScreenWipe(tics);

		M_Drawer();                   // menu is drawn even on top of wipes

	} while (!done);

	Z_Free(wipe_y_lookup);
}
