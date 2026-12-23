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
 *      Video code for the Tandy 2000 640x400 8 colors
 *      Effective resolutions  30x128
 *                             60x128
 *                            120x128
 *
 *      The graphics board has three planes, with a bit per dot. A pixel of the
 *      240x160 screen is 2 dots wide and 2 lines high. The color maps turn a
 *      Doom color into a pattern of 4 dots for each plane, with other patterns
 *      for the odd rows. See tools/tandywad.py.
 *
 *      In the back buffer the three planes of a row are next to each other. For
 *      the effective resolutions of 30x128 and 60x128, a plane has a bit per
 *      dot there too, so a column is one or two bytes wide. For 120x128 a
 *      column is only 4 dots wide. So that it's still a byte, every byte has
 *      the same 4 dots twice. A row of a plane starts with the 60 bytes of the
 *      even columns, and then come those of the odd columns. I_CopyRows() puts
 *      them together.
 *
 *-----------------------------------------------------------------------------*/

#include <conio.h>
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


#define NUMPLANES	3
#define DOTBYTES	(SCREENWIDTH / 4)			// bytes per row and plane, 8 dots in a byte
#if VIEWWINDOWWIDTH == 120
#define PLANEPITCH	(DOTBYTES * 2)				// the same in the back buffer
#else
#define PLANEPITCH	DOTBYTES
#endif
#define SCREENPITCH	(PLANEPITCH * NUMPLANES)	// bytes per row of the back buffer

#define VRAM_SEGMENT	0xe000
#define VRAMPITCH		80						// bytes per line
#define VRAMLINES		400
#define VRAMSIZE		(VRAMPITCH * VRAMLINES)
#define VRAMOFFSET		(((VRAMPITCH - DOTBYTES) / 2) + (((VRAMLINES - (SCREENHEIGHT * 2)) / 2) * VRAMPITCH))

#define PALETTE_PORT	0x180
#define PLANE_PORT		0x1a0
#define PLANE_GRAPHICS	0x30					// show the graphics, not the text
#define PLANE_TEXT		0x00

// The bytes of a color are COLORMAP_PLANE apart, first those for the even rows
#define COLORMAP_PLANE	256
#define COLORMAP_ODD	(NUMPLANES * COLORMAP_PLANE)


// In i_vminda.asm
extern void I_CopyRows(uint8_t rows);
extern void I_MeltColumn(uint16_t column, uint16_t src, uint16_t dest, uint16_t count);

void V_DrawPost2(uint8_t __far* dest, const byte __far* source, uint16_t mask, uint16_t count, uint16_t oddrow);
#pragma aux V_DrawPost2					\
	parm [es di] [dx si] [bx] [cx] [ax]	\
	modify [ax bx cx dx si di]


void V_DrawOverlay(uint16_t dest, uint16_t bits, uint16_t words);
#pragma aux V_DrawOverlay					\
	parm [di] [si] [ax]						\
	modify [ax bx cx dx si di]


// The screen is [SCREENPITCH * SCREENHEIGHT];
static uint8_t __far* _s_screen;

// also used by i_vminda.asm
uint16_t screenSegment;

// Behind the screen are 16 bytes for the stack of runtex in i_vminda.asm and
// the message of V_DrawMessage(), twice.
#define MESSAGEROWS		8
#define MESSAGEOFFSET	(SCREENPITCH * SCREENHEIGHT + 16)
#if VIEWWINDOWWIDTH == 120
// The message doesn't have the dots twice, so the second version fits next to it
#define MESSAGEWHITE	DOTBYTES
#define MESSAGESIZE		(MESSAGEROWS * SCREENPITCH)
#else
#define MESSAGEWHITE	(MESSAGEROWS * SCREENPITCH)
#define MESSAGESIZE		(2 * MESSAGEROWS * SCREENPITCH)
#endif
#define BACKBUFFERSIZE	(MESSAGEOFFSET + MESSAGESIZE)

// Is V_DrawMessage() drawing the message behind the screen?
static boolean drawingMessage;


#define NUMPALETTES	14

static uint8_t palettes[NUMPALETTES][8];


//
// There are only 16 colors, so gamma correction is another color map
//
void I_ReloadPalette(void)
{
	char lumpName[8] = "COLORMAP";
	if (_g_gamma != 0)
	{
		_fmemcpy(lumpName, "PLAYPAL", 7);
		lumpName[7] = '0' + _g_gamma;
	}

	W_ReadLumpByNum(W_GetNumForName(lumpName), colormaps);
}


static void I_UploadNewPalette(int8_t pal)
{
	for (int8_t i = 0; i < 8; i++)
		outp(PALETTE_PORT + i * 2, palettes[pal][i]);
}


static uint8_t __far* I_SelectPlane(uint8_t plane)
{
	outp(PLANE_PORT, PLANE_GRAPHICS | (1 << plane));
	return D_MK_FP(VRAM_SEGMENT, 0);
}


void I_InitGraphicsHardwareSpecificCode(void)
{
	// The port reads as FFh when there's no graphics board
	if (inp(PALETTE_PORT) == 0xff)
		I_Error("Doom8088 needs the high resolution graphics board.");

	W_ReadLumpByNum(W_GetNumForName("PLAYPAL"), palettes);
	I_ReloadPalette();

	_s_screen = Z_MallocStatic(BACKBUFFERSIZE);
	screenSegment = D_FP_SEG(_s_screen) + (D_FP_OFF(_s_screen) >> 4);
	_s_screen = D_MK_FP(screenSegment, 0);
	_fmemset(_s_screen, 0, BACKBUFFERSIZE);

	for (int8_t plane = 0; plane < NUMPLANES; plane++)
		_fmemset(I_SelectPlane(plane), 0, VRAMSIZE);

	I_UploadNewPalette(0);
}


void I_ShutdownGraphics(void)
{
	// The colors DOS uses for text: black and gray, then black and white
	static const uint8_t textcolors[4] = {0, 7, 0, 15};

	outp(PLANE_PORT, PLANE_TEXT);
	for (int8_t i = 0; i < 4; i++)
		outp(PALETTE_PORT + (4 + i) * 2, textcolors[i]);

	I_SetScreenMode(3);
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

	I_CopyRows(drawStatusBar ? SCREENHEIGHT : SCREENHEIGHT - ST_HEIGHT);
	drawStatusBar = true;
}


// R_DrawColumnSprite, R_DrawColumnWall, R_DrawColumnFlat and R_DrawFuzzColumn are in i_vminda.asm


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


// The byte of a pixel in a row of a plane, and the pixel's bits in that byte
#if VIEWWINDOWWIDTH == 120
#define V_PixelOffset(x)	(((x) >> 2) + (((x) & 2) ? DOTBYTES : 0))
#define V_PixelMask(x)		(((x) & 1) ? 0x33 : 0xcc)
#else
#define V_PixelOffset(x)	((x) >> 2)
#define V_PixelMask(x)		(0xc0 >> (((x) & 3) << 1))
#endif


static void V_DrawPixel(uint8_t __far* dest, uint8_t mask, const uint8_t __far* pattern)
{
	for (int8_t plane = 0; plane < NUMPLANES; plane++)
	{
		*dest = (*dest & ~mask) | (*pattern & mask);
		dest    += PLANEPITCH;
		pattern += COLORMAP_PLANE;
	}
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

	uint8_t __far* row = &_s_screen[y0 * SCREENPITCH];

	while (true)
	{
		V_DrawPixel(&row[V_PixelOffset(x0)], V_PixelMask(x0), &colormaps[color + ((y0 & 1) ? COLORMAP_ODD : 0)]);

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
		}
	}
}


//
// Copies a part of a row of a plane from a picture to the back buffer
//
static void V_CopyDots(uint8_t __far* dest, const uint8_t __far* source, uint16_t length)
{
	_fmemcpy(dest, source, length);
#if VIEWWINDOWWIDTH == 120
	_fmemcpy(dest + DOTBYTES, source, length);
#endif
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
		const byte __far* s = &src[(y & 63) * (16 * NUMPLANES)];

		for (int8_t plane = 0; plane < NUMPLANES; plane++)
		{
			for (uint8_t x = 0; x < DOTBYTES; x += 16)
			{
				uint8_t len = 16;

				if (DOTBYTES - x < 16)
					len = DOTBYTES - x;

				V_CopyDots(&d[x], s, len);
			}

			s += 16;
			d += PLANEPITCH;
		}
	}

	Z_ChangeTagToCache(src);
}


void V_DrawRaw(int16_t num, uint16_t offset)
{
	// the offset is in pixels and it's always the start of a row
	uint8_t __far* dest = &_s_screen[(offset / SCREENWIDTH) * SCREENPITCH];

	const uint8_t __far* lump = W_TryGetLumpByNum(num);

#if VIEWWINDOWWIDTH == 120
	// The picture gets twice as big, so there's room for it in the second half
	uint16_t length = W_LumpLength(num);
	const uint8_t __far* source = lump;
	if (source == NULL)
	{
		W_ReadLumpByNum(num, dest + length);
		source = dest + length;
	}

	// The last part of dest is written after it has been read
	for (uint16_t i = 0; i < length; i += DOTBYTES)
	{
		uint8_t row[DOTBYTES];
		_fmemcpy(row, source + i, DOTBYTES);
		V_CopyDots(dest + i * 2, row, DOTBYTES);
	}

	if (lump != NULL)
		Z_ChangeTagToCache(lump);
#else
	if (lump != NULL)
	{
		V_CopyDots(dest, lump, W_LumpLength(num));
		Z_ChangeTagToCache(lump);
	}
	else
		W_ReadLumpByNum(num, dest);
#endif
}


//
// Draws columns x to x + width - 1 of a raw picture, both have to be multiples
// of 4. Returns false if the picture isn't in memory.
//
boolean V_DrawRawPart(int16_t num, int16_t y, int16_t x, int16_t width)
{
	const uint8_t __far* lump = W_TryGetLumpByNum(num);
	if (lump == NULL)
		return false;

	const uint8_t __far* source = lump + x / 4;
	uint8_t __far* dest = &_s_screen[y * SCREENPITCH + x / 4];

	for (uint16_t i = W_LumpLength(num) / DOTBYTES; i > 0; i--)
	{
		V_CopyDots(dest, source, width / 4);
		source += DOTBYTES;
		dest   += PLANEPITCH;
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
// Draws one post of a patch. fracstep is 8.8 fixed point.
//
static void V_DrawPost(int16_t x, int16_t y, const byte __far* source, uint16_t fracstep, int16_t count)
{
	uint8_t __far* dest = &_s_screen[y * SCREENPITCH + V_PixelOffset(x)];
	const uint8_t mask = V_PixelMask(x);
	uint16_t odd = (y & 1) ? COLORMAP_ODD : 0;
	uint16_t frac = 0;

	while (count-- > 0)
	{
		V_DrawPixel(dest, mask, &colormaps[odd + source[frac >> 8]]);

		dest += SCREENPITCH;
		frac += fracstep;
		odd  ^= COLORMAP_ODD;
	}
}


void V_DrawPatchNotScaled(int16_t x, int16_t y, const patch_t __far* patch)
{
	y -= patch->topoffset;
	x -= patch->leftoffset;

	int16_t width = patch->width;

	for (int16_t col = 0; col < width; col++, x++)
	{
#if VIEWWINDOWWIDTH == 120
		const uint16_t offset = drawingMessage ? x >> 2 : V_PixelOffset(x);
		const uint8_t  mask   = drawingMessage ? 0xc0 >> ((x & 3) << 1) : V_PixelMask(x);
#else
		const uint16_t offset = V_PixelOffset(x);
		const uint8_t  mask   = V_PixelMask(x);
#endif
		const column_t __far* column = (const column_t __far*)((const byte __far*)patch + (uint16_t)patch->columnofs[col]);

		// step through the posts in a column
		while (column->topdelta != 0xff)
		{
			const uint8_t length = column->length;
			if (length)
			{
				int16_t dy = y + column->topdelta;
				V_DrawPost2(&_s_screen[dy * SCREENPITCH + offset], (const byte __far*)column + 3, mask, length, dy & 1);
			}

			column = (const column_t __far*)((const byte __far*)column + length + 4);
		}
	}
}


//
// Draws the message at the top of the screen. That takes long, so it's drawn
// twice behind the screen: on black and on white. Dots that are black on black
// and white on white are not part of the message. Then it's a matter of
// screen = (screen & white) | black.
//
void V_DrawMessage(int16_t (*drawtext)(void), boolean changed)
{
	static uint16_t words;

	if (changed)
	{
		uint8_t __far* screen = _s_screen;

		drawingMessage = true;

		_s_screen = screen + MESSAGEOFFSET;
		_fmemset(_s_screen, 0x00, MESSAGESIZE);
		drawtext();

		_s_screen += MESSAGEWHITE;
#if VIEWWINDOWWIDTH == 120
		for (uint16_t i = 0; i < MESSAGESIZE; i += PLANEPITCH)
			_fmemset(_s_screen + i, 0xff, DOTBYTES);
#else
		_fmemset(_s_screen, 0xff, MESSAGEROWS * SCREENPITCH);
#endif
		int16_t width = drawtext();

		_s_screen = screen;
		drawingMessage = false;
		if (width > SCREENWIDTH)
			width = SCREENWIDTH;
		words = (((width - 1) >> 2) + 2) / 2;
	}

	V_DrawOverlay(0, MESSAGEOFFSET, words);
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


// The screen melts in columns of 16 dots
#define WIPECOLUMNS (DOTBYTES / 2)

static  int16_t __far* wipe_y_lookup;


void wipe_StartScreen(void)
{
	// Do nothing
}


static boolean wipe_ScreenWipe(int16_t ticks)
{
	boolean done = true;

	for (int16_t i = 0; i < WIPECOLUMNS; i++)
	{
		// Moving a column takes a while, so do all the ticks at once
		int16_t oldy = wipe_y_lookup[i];
		int16_t y = oldy;

		for (int16_t t = 0; t < ticks && y < SCREENHEIGHT; t++)
		{
			/* cph 2001/07/29 -
			 *  The original melt rate was 8 pixels/sec, i.e. 25 frames to melt
			 *  the whole screen, so make the melt rate depend on SCREENHEIGHT
			 *  so it takes no longer in high res
			 */
			y += (y < 0) ? 1 : (y < 16) ? y + 1 : SCREENHEIGHT / 25;
		}

		if (y > SCREENHEIGHT)
			y = SCREENHEIGHT;

		wipe_y_lookup[i] = y;

		if (oldy < SCREENHEIGHT)
			done = false;

		if (oldy < 0)
			oldy = 0;

		if (y > oldy)
			I_MeltColumn(i, oldy, y, SCREENHEIGHT - y);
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
