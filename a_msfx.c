/*
Copyright (C) 1994-1995 Apogee Software, Ltd.
Copyright (C) 2023-2026 Frenkel Smeijers

This program is free software; you can redistribute it and/or
modify it under the terms of the GNU General Public License
as published by the Free Software Foundation; either version 2
of the License, or (at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.

See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this program; if not, write to the Free Software
Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA  02111-1307, USA.

*/
/**********************************************************************
   module: A_MSFX.C

   Plays PC speaker sound effects on the Mindset's sound coprocessor.
   It has three voices with a volume where the PC has one without.
   Based on PCFX.C, by James R. Dose.
**********************************************************************/

#include <dos.h>
#include <stdint.h>
#include <stdlib.h>

#include "compiler.h"
#include "doomtype.h"
#include "doomdef.h"
#include "a_msfx.h"
#include "a_taskmn.h"
#include "w_wad.h"

#define MSFX_PRIORITY 1

// The sound effects are made for 140 Hz. This makes them 5% longer, but with
// a timer rate that's a multiple of 2.5 ms, 140 Hz needs 200 interrupts per
// second and 133 Hz needs 133.
#define SND_TICRATE     133     // tic rate for updating sound

#define MAX_LENGTH      146


// The sound coprocessor is set through the BIOS
#define SYSTEMINT			0xee
#define SET_SOUND_MODE		0x24
#define SET_SOUND_REGISTERS	0x25
#define ONBOARD_CSP			1

#define MODE_MUSIC			1	// mode 1, the default
#define MODE_SOUND_EFFECTS	2	// mode 2

// The registers, and for each group of them the bit that updates it
typedef struct
{
	uint8_t		modulation[2];
	uint16_t	frequency[3];
	uint8_t		noisemask[2];
	uint8_t		volume[4];
	uint8_t		modulationfrequency[6];
	uint8_t		sinemask[2];
	uint8_t		ramp[4];
} cspregisters_t;

#define UPDATE_ALL				0xffff
#define UPDATE_FREQUENCY(voice)	(1 << (2 + (voice)))
#define UPDATE_VOLUME(voice)	(1 << (6 + (voice)))

// Only use the sine's zeros and peaks, that's close to a square wave
#define SQUARE_WAVE				0xc0

// A frequency count is the pitch in Hz * 8.0282,
// a PC speaker sample is 1193182 / the pitch in Hz
#define SAMPLE_TO_FREQUENCY		9579100L
#define MAX_FREQUENCY			0x7fff
#define MIN_SAMPLE				((uint16_t)(SAMPLE_TO_FREQUENCY / MAX_FREQUENCY) + 1)


typedef struct
{
	const uint16_t __far* volatile sound;
	uint16_t	lengthLeft;
	uint16_t	lastSample;
	uint8_t		volume;
} voice_t;

static uint16_t	__far data[MSFX_VOICES][MAX_LENGTH];
static voice_t	voices[MSFX_VOICES];
volatile boolean	msfx_playing;	// is there something to do for MSFX_Service()?

static cspregisters_t registers;

static boolean	MSFX_Installed = false;


// 32 bit / 16 bit with a 16 bit result
uint16_t DIV3216(uint32_t a, uint16_t b);
#pragma aux DIV3216 =	\
	"div bx"			\
	parm [dx ax] [bx]	\
	value [ax]			\
	modify exact [ax dx]


// These are called from an interrupt, where SS isn't always DGROUP. So there's
// no int86x() here, as that needs near pointers to variables on the stack.
void BIOS_SetSoundMode(uint16_t command, uint16_t mode);
#pragma aux BIOS_SetSoundMode =	\
	"int 0xee"					\
	parm [ax] [bx]				\
	modify [ax bx cx dx si di es]

void BIOS_SetSoundRegisters(uint16_t command, uint16_t update, uint16_t updateStereo, const cspregisters_t __far* regs);
#pragma aux BIOS_SetSoundRegisters =	\
	"int 0xee"							\
	parm [ax] [bx] [cx] [es si]			\
	modify [ax bx cx dx si di es]


static void MSFX_SetMode(uint8_t mode)
{
	BIOS_SetSoundMode((SET_SOUND_MODE << 8) | ONBOARD_CSP, mode);
}


static void MSFX_SetRegisters(uint16_t update)
{
	BIOS_SetSoundRegisters((SET_SOUND_REGISTERS << 8) | ONBOARD_CSP, update, 0, &registers);
}


/*---------------------------------------------------------------------
   Function: MSFX_Service

   Task Manager routine to perform the playback of the sound effects.
   TS_ServiceSchedule() in i_vminda.asm only calls it if there are any.
---------------------------------------------------------------------*/

void MSFX_Service(void)
{
	uint16_t update = 0;
	boolean busy = false;

	for (uint8_t i = 0; i < MSFX_VOICES; i++)
	{
		voice_t* voice = &voices[i];

		uint16_t value = 0;
		if (voice->sound)
		{
			if (voice->lengthLeft == 0)
				voice->sound = NULL;
			else
			{
				value = *voice->sound++;
				voice->lengthLeft--;
			}
			busy = true;
		}

		if (value != voice->lastSample)
		{
			voice->lastSample = value;

			if (value)
			{
				if (value < MIN_SAMPLE)
					value = MIN_SAMPLE;
				registers.frequency[i] = DIV3216(SAMPLE_TO_FREQUENCY, value);
				update |= UPDATE_FREQUENCY(i);
			}

			uint8_t volume = value ? voice->volume : 0;
			if (volume != registers.volume[i])
			{
				registers.volume[i] = volume;
				update |= UPDATE_VOLUME(i);
			}
		}
	}

	msfx_playing = busy;

	if (update)
		MSFX_SetRegisters(update);
}


/*---------------------------------------------------------------------
   Function: MSFX_Play

   Starts playback of a Muse sound effect.
---------------------------------------------------------------------*/

typedef struct {
	uint16_t	length;
	uint16_t	data[];
} pcspkmuse_t;


void MSFX_Play(int16_t lumpnum, int16_t voicenum, int16_t volume)
{
	voice_t* voice = &voices[voicenum];

	// The service routine silences it
	_disable();
	voice->sound = NULL;
	_enable();

	const pcspkmuse_t __far* pcspkmuse = W_GetLumpByNum(lumpnum);
	uint16_t length = pcspkmuse->length;
	if (length > MAX_LENGTH)
		length = MAX_LENGTH;
	_fmemcpy(data[voicenum], pcspkmuse->data, length * sizeof(uint16_t));
	Z_ChangeTagToCache(pcspkmuse);

	// 0-127 to 0-254
	if (volume < 0)
		volume = 0;
	else if (volume > 127)
		volume = 127;

	_disable();

	voice->lengthLeft = length;
	voice->lastSample = 0;
	voice->volume     = volume * 2;
	voice->sound      = data[voicenum];
	msfx_playing      = true;

	_enable();
}


/*---------------------------------------------------------------------
   Function: MSFX_Init

   Initializes the sound effect engine.
---------------------------------------------------------------------*/

void MSFX_Init(void)
{
	if (MSFX_Installed)
		return;

	MSFX_SetMode(MODE_SOUND_EFFECTS);

	registers.sinemask[0] = SQUARE_WAVE;
	registers.sinemask[1] = SQUARE_WAVE;
	MSFX_SetRegisters(UPDATE_ALL);

	TS_ScheduleTask(&MSFX_Service, SND_TICRATE, MSFX_PRIORITY);

	MSFX_Installed = true;
}


/*---------------------------------------------------------------------
   Function: MSFX_Shutdown

   Ends the use of the sound effect engine.
---------------------------------------------------------------------*/

void MSFX_Shutdown(void)
{
	if (MSFX_Installed)
	{
		TS_Terminate(MSFX_PRIORITY);
		msfx_playing = false;

		memset(&registers, 0, sizeof(registers));
		registers.sinemask[0] = 0xff;
		registers.sinemask[1] = 0xff;
		MSFX_SetRegisters(UPDATE_ALL);
		MSFX_SetMode(MODE_MUSIC);

		MSFX_Installed = false;
	}
}
