/*-----------------------------------------------------------------------------
 *
 *
 *  Copyright (C) 2023-2025 Frenkel Smeijers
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
 *      DOS implementation of i_system.h
 *
 *-----------------------------------------------------------------------------*/

#include <conio.h>
#include <dos.h>
#include <stdarg.h>
#include <time.h>

#include "doomdef.h"
#include "doomtype.h"
#include "compiler.h"
#include "a_taskmn.h"
#include "d_main.h"
#include "i_system.h"
#include "globdata.h"


void I_InitGraphicsHardwareSpecificCode(void);
void I_ShutdownGraphics(void);


static boolean isGraphicsModeSet = false;


//**************************************************************************************
//
// Screen code
//

void I_SetScreenMode(uint16_t mode)
{
	union REGS regs;
	regs.w.ax = mode;
	int86(0x10, &regs, &regs);
}


void I_InitGraphics(void)
{
	I_InitGraphicsHardwareSpecificCode();
	isGraphicsModeSet = true;
}


//**************************************************************************************
//
// Keyboard code
//

#define KEYBOARDINT 9
#define KBDQUESIZE 32
static byte keyboardqueue[KBDQUESIZE];
static int16_t kbdtail, kbdhead;
static boolean isKeyboardIsrSet = false;

#if defined TANDY2000
// The keyboard has its own interrupt, on the second 8259A
#undef KEYBOARDINT
#define KEYBOARDINT				0x78

#define KBD_DATA				0x52	// port B of the 8255A
#define KBD_SELECT				0x54	// port C selects what's on port B
#define KBD_SELECT_SCANCODE		0x03

#define PIC2_COMMAND			0x70
#define PIC2_READ_ISR			0x0b

#define EOI_80186				0xff22
#define EOI_NONSPECIFIC			0x8000
#endif

#if defined MINDSET
// The Mindset's BIOS calls INT 9 when its system controller has a scan code.
#define SYSCTRL_DATA			0x8280
#define SYSCTRL_STATUS			0x8282	// read
#define SYSCTRL_COMMAND			0x8282	// write

#define SYSCTRL_INPUT_FULL		0x02
#define SYSCTRL_READ_BUSY		0x08
#define SYSCTRL_READ_SCANCODE	0x8c

static boolean I_WaitForSystemController(uint8_t busy)
{
	uint16_t timeout = 0;

	while (inp(SYSCTRL_STATUS) & busy)
		if (--timeout == 0)
			return false;

	return true;
}


//
// The joysticks and mice share the keyboard's scan codes. A change is sent as
// five bytes: 60h + the buttons of both ports, then X and Y of port A and X and
// Y of port B. A joystick has no X and Y, it sends its four switches four times.
// That tells them apart. A closed switch is a 0.
//
// bits 0-5: up, down, left, right, button 1, button 2
static volatile uint8_t controllerSwitches[2];	// current state
static volatile uint8_t controllerPressed;		// pressed since the last tic

static uint8_t I_GetControllerSwitches(uint8_t x, uint8_t y, uint8_t buttons)
{
	uint8_t switches = ~buttons & 0x30;

	if (x == y && (x >> 4) == (x & 15))
	{
		uint8_t directions = ~x & 15;

		// Opposite directions at the same time isn't a joystick either
		if ((directions & 3) != 3 && (directions & 12) != 12)
			switches |= directions;
	}

	return switches;
}


static boolean I_IsControllerData(byte data)
{
	static uint8_t packet[5];
	static uint8_t length = 0;

	if (length == 0 && (data & 0xf0) != 0x60)
		return false;

	packet[length++] = data;
	if (length == 5)
	{
		length = 0;
		controllerSwitches[0] = I_GetControllerSwitches(packet[1], packet[2], packet[0] << 2);
		controllerSwitches[1] = I_GetControllerSwitches(packet[3], packet[4], packet[0] << 4);
		controllerPressed |= controllerSwitches[0] | controllerSwitches[1];
	}

	return true;
}
#endif


#if defined __DJGPP__ 
static _go32_dpmi_seginfo oldkeyboardisr, newkeyboardisr;
#else
static void __interrupt __far (*oldkeyboardisr)(void);
#endif

static void __interrupt __far I_KeyboardISR(void)	
{
#if defined MINDSET
	if (!I_WaitForSystemController(SYSCTRL_INPUT_FULL))
		return;
	outp(SYSCTRL_COMMAND, SYSCTRL_READ_SCANCODE);
	if (!I_WaitForSystemController(SYSCTRL_READ_BUSY))
		return;

	byte scancode = inp(SYSCTRL_DATA);
	if (I_IsControllerData(scancode))
		return;

	// FFh is an overrun
	if (scancode == 0xff)
		return;

	keyboardqueue[kbdhead & (KBDQUESIZE - 1)] = scancode;
	kbdhead++;
#elif defined TANDY2000
	outp(KBD_SELECT, KBD_SELECT_SCANCODE);
	keyboardqueue[kbdhead & (KBDQUESIZE - 1)] = inp(KBD_DATA);
	kbdhead++;

	// acknowledge the interrupt, for the 80186 only if the 8259A has no other
	outp(PIC2_COMMAND, 0x20);
	outp(PIC2_COMMAND, PIC2_READ_ISR);
	if (inp(PIC2_COMMAND) == 0)
		outpw(EOI_80186, EOI_NONSPECIFIC);
#else
	// Get the scan code
	keyboardqueue[kbdhead & (KBDQUESIZE - 1)] = inp(0x60);
	kbdhead++;

	// Tell the XT keyboard controller to clear the key
	byte temp;
	outp(0x61, (temp = inp(0x61)) | 0x80);
	outp(0x61, temp);

	// acknowledge the interrupt
	outp(0x20, 0x20);
#endif
}


void I_InitKeyboard(void)
{
	replaceInterrupt(oldkeyboardisr, newkeyboardisr, KEYBOARDINT, I_KeyboardISR);
	isKeyboardIsrSet = true;
}


#define SC_ESCAPE			0x01
#define SC_MINUS			0x0c
#define SC_PLUS				0x0d
#define SC_TAB				0x0f
#define SC_BRACKET_LEFT		0x1a
#define SC_BRACKET_RIGHT	0x1b
#define SC_ENTER			0x1c
#define SC_CTRL				0x1d
#define SC_LSHIFT			0x2a
#define SC_RSHIFT			0x36
#define SC_COMMA			0x33
#define SC_PERIOD			0x34
#define SC_ALT				0x38
#define SC_SPACE			0x39
#define SC_F10				0x44
#define SC_UPARROW			0x48
#define SC_DOWNARROW		0x50
#define SC_LEFTARROW		0x4b
#define SC_RIGHTARROW		0x4d

#if defined TANDY2000
// The codes above are for the keypad, these are for the arrow keys
#define SC_T2K_UPARROW		0x29
#define SC_T2K_DOWNARROW	0x4a
#define SC_T2K_LEFTARROW	0x2b
#define SC_T2K_RIGHTARROW	0x4e
#endif

#define SC_Q	0x10
#define SC_P	0x19
#define SC_A	0x1e
#define SC_L	0x26
#define SC_Z	0x2c
#define SC_M	0x32


#if defined VIDEO_MODE_CGA
#define SC_F5				0x3f
void I_SwitchPalette(void);
#endif


#if defined MINDSET
//
// Joysticks and mouse buttons, in either controller port
//
static void I_ReadJoysticks(void)
{
	static const uint8_t joykeys[6] = {KEYD_UP, KEYD_DOWN, KEYD_LEFT, KEYD_RIGHT, KEYD_B, KEYD_A};
	static uint8_t oldswitches;

	// A short press also counts
	_disable();
	uint8_t switches = controllerPressed | controllerSwitches[0] | controllerSwitches[1];
	controllerPressed = 0;
	_enable();

	uint8_t changes = switches ^ oldswitches;
	oldswitches = switches;

	for (int8_t i = 0; i < 6; i++)
	{
		if (changes & (1 << i))
		{
			event_t ev;
			ev.type  = (switches & (1 << i)) ? ev_keydown : ev_keyup;
			ev.data1 = joykeys[i];
			D_PostEvent(&ev);
		}
	}
}
#endif


void I_StartTic(void)
{
#if defined MINDSET
	I_ReadJoysticks();
#endif

	//
	// process keyboard events
	//
	byte k;
	event_t ev;

#if defined MACHINE_80186
	const int16_t first = kbdtail;
#endif

	while (kbdtail < kbdhead)
	{
#if defined MACHINE_80186
		// A frame takes longer than a short key press, so when a key is pressed
		// and released since the last tic, keep the release for the next tic.
		k = keyboardqueue[kbdtail & (KBDQUESIZE - 1)];
		if (k & 0x80)
			for (int16_t i = first; i < kbdtail; i++)
				if (keyboardqueue[i & (KBDQUESIZE - 1)] == (k & 0x7f))
					return;
#endif

		k = keyboardqueue[kbdtail & (KBDQUESIZE - 1)];
		kbdtail++;

		// extended keyboard shift key bullshit
		if ((k & 0x7f) == SC_LSHIFT || (k & 0x7f) == SC_RSHIFT)
		{
			if (keyboardqueue[(kbdtail - 2) & (KBDQUESIZE - 1)] == 0xe0)
				continue;
			k &= 0x80;
			k |= SC_RSHIFT;
		}

		if (k == 0xe0)
			continue;               // special / pause keys
		if (keyboardqueue[(kbdtail - 2) & (KBDQUESIZE - 1)] == 0xe1)
			continue;                               // pause key bullshit

		if (k == 0xc5 && keyboardqueue[(kbdtail - 2) & (KBDQUESIZE - 1)] == 0x9d)
		{
			//ev.type  = ev_keydown;
			//ev.data1 = KEY_PAUSE;
			//D_PostEvent(&ev);
			continue;
		}

		if (k & 0x80)
			ev.type = ev_keyup;
		else
			ev.type = ev_keydown;

		k &= 0x7f;
		switch (k)
		{
			case SC_ESCAPE:
				ev.data1 = KEYD_START;
				break;
			case SC_ENTER:
			case SC_SPACE:
				ev.data1 = KEYD_A;
				break;
			case SC_RSHIFT:
				ev.data1 = KEYD_SPEED;
				break;
#if defined TANDY2000
			case SC_T2K_UPARROW:
#endif
			case SC_UPARROW:
				ev.data1 = KEYD_UP;
				break;
#if defined TANDY2000
			case SC_T2K_DOWNARROW:
#endif
			case SC_DOWNARROW:
				ev.data1 = KEYD_DOWN;
				break;
#if defined TANDY2000
			case SC_T2K_LEFTARROW:
#endif
			case SC_LEFTARROW:
				ev.data1 = KEYD_LEFT;
				break;
#if defined TANDY2000
			case SC_T2K_RIGHTARROW:
#endif
			case SC_RIGHTARROW:
				ev.data1 = KEYD_RIGHT;
				break;
			case SC_TAB:
				ev.data1 = KEYD_SELECT;
				break;
			case SC_CTRL:
				ev.data1 = KEYD_B;
				break;
			case SC_ALT:
				ev.data1 = KEYD_STRAFE;
				break;
			case SC_COMMA:
				ev.data1 = KEYD_L;
				break;
			case SC_PERIOD:
				ev.data1 = KEYD_R;
				break;
			case SC_MINUS:
				ev.data1 = KEYD_MINUS;
				break;
			case SC_PLUS:
				ev.data1 = KEYD_PLUS;
				break;
			case SC_BRACKET_LEFT:
				ev.data1 = KEYD_BRACKET_LEFT;
				break;
			case SC_BRACKET_RIGHT:
				ev.data1 = KEYD_BRACKET_RIGHT;
				break;

#if defined VIDEO_MODE_CGA
			case SC_F5:
				if (ev.type == ev_keydown)
					I_SwitchPalette();
				continue;
#endif

			case SC_F10:
				I_Quit();
			default:
				if (SC_Q <= k && k <= SC_P)
				{
					ev.data1 = "qwertyuiop"[k - SC_Q];
					break;
				}
				else if (SC_A <= k && k <= SC_L)
				{
					ev.data1 = "asdfghjkl"[k - SC_A];
					break;
				}
				else if (SC_Z <= k && k <= SC_M)
				{
					ev.data1 = "zxcvbnm"[k - SC_Z];
					break;
				}
				else
					continue;
		}
		D_PostEvent(&ev);
	}
}


//**************************************************************************************
//
// Returns time in 1/35th second tics.
//

#define TIMER_PRIORITY 0

static volatile int32_t ticcount;

static boolean isTimerSet;


static void I_TimerISR(void)
{
	ticcount++;
}


int32_t I_GetTime(void)
{
    return ticcount;
}


void I_InitTimer(void)
{
	TS_ScheduleTask(I_TimerISR, TICRATE, TIMER_PRIORITY);

	isTimerSet = true;
}


static void I_ShutdownTimer(void)
{
	TS_Terminate(TIMER_PRIORITY);
	TS_Shutdown();
}


//**************************************************************************************
//
// Exit code
//

static void I_Shutdown(void)
{
	if (isGraphicsModeSet)
		I_ShutdownGraphics();

	I_ShutdownSound();

	if (isTimerSet)
		I_ShutdownTimer();

	if (isKeyboardIsrSet)
	{
		restoreInterrupt(KEYBOARDINT, oldkeyboardisr, newkeyboardisr);
	}

	W_Shutdown();
	Z_Shutdown();
}


segment_t I_GetTextModeVideoMemorySegment(void);

#if defined MACHINE_80186
extern uint16_t screenSegment;
#endif

#if defined MINDSET

//
// I_PrintEndoom40
// The text is made for 80 columns, so wrap it to 40 columns.
// The borders are left out.
//
static void I_PrintEndoom40(const uint8_t __far* endoom)
{
	char word[40];
	uint8_t length = 0;
	uint8_t column = 0;

	for (uint8_t y = 0; y < 23; y++)
	{
		boolean empty = true;

		for (uint8_t x = 0; x < 80; x++)
		{
			uint8_t c = endoom[(y * 80 + x) * 2];

			if (' ' < c && c < 127)
			{
				empty = false;
				if (length < sizeof(word) - 1)
					word[length++] = c;
			}
			else if (length != 0)
			{
				word[length] = '\0';

				if (column + 1 + length > 39)
				{
					printf("\n");
					column = 0;
				}

				column += printf(column == 0 ? "%s" : " %s", word);
				length = 0;
			}
		}

		// an empty line ends a paragraph
		if (empty && column != 0)
		{
			printf("\n\n");
			column = 0;
		}
	}
}
#endif

void I_Quit(void)
{
	I_Shutdown();

	int16_t lumpnum = W_GetNumForName("ENDOOM");
	union REGS regs;

#if defined MACHINE_80186
	// The text screen isn't at B800:0000, so print the text through the BIOS
	// The game is over, so there's room for it in the back buffer
	uint8_t __far* endoom = D_MK_FP(screenSegment, 0);
	W_ReadLumpByNum(lumpnum, endoom);

#if defined MINDSET
	if (I_GetTextColumns() == 40)
	{
		I_PrintEndoom40(endoom);
		exit(0);
	}
#endif

	for (uint16_t i = 0; i < 80 * 23; i++)
	{
		regs.h.ah = 2;
		regs.h.bh = 0;
		regs.h.dl = i % 80;
		regs.h.dh = i / 80;
		int86(0x10, &regs, &regs);

		regs.h.ah = 9;
		regs.h.al = endoom[i * 2];
		regs.h.bh = 0;
		regs.h.bl = 7;
		regs.w.cx = 1;
		int86(0x10, &regs, &regs);
	}
#else
	W_ReadLumpByNum(lumpnum, D_MK_FP(I_GetTextModeVideoMemorySegment(), 0 + __djgpp_conventional_base));
#endif

	regs.h.ah = 2;
	regs.h.bh = 0;
	regs.h.dl = 0;
	regs.h.dh = 23;
	int86(0x10, &regs, &regs);

	printf("\n");
	exit(0);
}


void I_Error (const char *error, ...)
{
	va_list argptr;

	I_Shutdown();

	va_start(argptr, error);
	vprintf(error, argptr);
	va_end(argptr);
	printf("\n");
	exit(1);
}
