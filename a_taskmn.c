/*
Copyright (C) 1994-1995 Apogee Software, Ltd.
Copyright (C) 2023-2025 Frenkel Smeijers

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
   module: TASK_MAN.C

   author: James R. Dose
   date:   July 25, 1994

   Low level timer task scheduler.

   (c) Copyright 1994 James R. Dose.  All Rights Reserved.
**********************************************************************/

#include <conio.h>
#include <dos.h>
#include <stdint.h>

#include "doomtype.h"
#include "compiler.h"
#include "doomdef.h"
#include "a_taskmn.h"


/*---------------------------------------------------------------------
   Global variables
---------------------------------------------------------------------*/

#if defined MACHINE_80186
// 16 bits are enough. On the Tandy 2000 the rates are never more than 10 ms.
typedef uint16_t rate_t;
#else
typedef int32_t rate_t;
#endif

typedef struct
{
	void				(*taskService)(void);
	rate_t				rate;
	volatile rate_t		count;
	boolean				active;
} task_t;


#define TIMERINT 8

#define MAX_TASKS 2
#if defined MACHINE_80186
#define MAX_SERVICE_RATE 0xffffU
#else
#define MAX_SERVICE_RATE 0x10000L
#endif

#if defined MINDSET
// The Mindset has the 80186's timers and interrupt controller instead of an
// 8253 and an 8259. The rates are still counted in 1193182 Hz.
#define MINDSET_TICK			2983	// 2.5 ms
#define MINDSET_DEFAULT_TICKS	22		// 55 ms

// The timers of the 80186. Each time timer 2 reaches its maximum, DMA channel 0
// refreshes a row of the memory and timer 0, the system timer, counts one up.
#define TIMER0_COUNT			0xff50
#define TIMER0_MAXCOUNT_A		0xff52
#define TIMER2_COUNT			0xff60
#define TIMER2_MAXCOUNT			0xff62

#elif defined TANDY2000
// Timer 0 of the 80186 counts at 2 MHz. The BIOS lets it interrupt every 10 ms
// and needs to be called that often. The rates are still counted in 1193182 Hz.
#define TANDY2000_BIOS_RATE		11932	// 10 ms
#define TANDY2000_BIOS_COUNT	20000

#define TIMER0_COUNT			0xff50
#define TIMER0_MAXCOUNT_A		0xff52
#else
#define EndOfInterrupt()		outp(0x20, 0x20)
#endif

#if defined MACHINE_80186
// used by TS_ServiceSchedule(), which is in i_vminda.asm
#define TASK_STATIC
#else
#define TASK_STATIC static
#endif

TASK_STATIC task_t tasks[MAX_TASKS];


#if defined __DJGPP__
static _go32_dpmi_seginfo OldInt8, NewInt8;
#else
TASK_STATIC void __interrupt __far (*OldInt8)(void);
#endif


TASK_STATIC volatile rate_t taskServiceRate  = MAX_SERVICE_RATE;
TASK_STATIC volatile rate_t taskServiceCount = 0;

static boolean isTS_Installed = false;


#if defined MINDSET
/*---------------------------------------------------------------------
   Function: TS_SetSlowRefresh

   Refreshes the memory half as often, so the 80186 can use the bus more.
   That's less often than memory chips need according to their data
   sheets, so it's only done with -slowrefresh. TS_SetClockSpeed() must be
   called afterwards, because this changes the speed of timer 0 too.
---------------------------------------------------------------------*/

static boolean isRefreshSlow = false;

static void TS_SetSlowRefresh(boolean slow)
{
	static uint16_t biosMaxCount;

	if (slow == isRefreshSlow)
		return;

	if (slow)
		biosMaxCount = inpw(TIMER2_MAXCOUNT);

	_disable();

	// A timer only stops at exactly its maximum. Start at 0, because if it's
	// already past the new one, there's no refresh until it has wrapped around.
	outpw(TIMER2_COUNT, 0);
	outpw(TIMER2_MAXCOUNT, slow ? biosMaxCount * 2 : biosMaxCount);

	_enable();

	isRefreshSlow = slow;
}
#endif


/*---------------------------------------------------------------------
   Function: TS_SetClockSpeed

   Sets the rate of the 8253 timer.
---------------------------------------------------------------------*/

static void TS_SetClockSpeed(int32_t speed)
{
	_disable();

#if defined MINDSET
	// The system timer's rate is a multiple of 2.5 ms
	uint16_t ticks;
	if (0 < speed && speed < MAX_SERVICE_RATE)
	{
		ticks = speed / MINDSET_TICK;
		if (ticks == 0)
			ticks = 1;
		taskServiceRate = ticks * MINDSET_TICK;
	}
	else
	{
		ticks = MINDSET_DEFAULT_TICKS;
		taskServiceRate = MAX_SERVICE_RATE;
	}

	union REGS regs;
	regs.h.ah = 0x34;	// set system timer rate
	regs.w.cx = ticks;
	int86(0xee, &regs, &regs);

	if (isRefreshSlow)
	{
		// The BIOS doesn't know that timer 0 counts at half the speed
		uint16_t count = inpw(TIMER0_MAXCOUNT_A);
		_disable();
		outpw(TIMER0_COUNT, 0);
		outpw(TIMER0_MAXCOUNT_A, count / 2);
	}
#elif defined TANDY2000
	if (0 < speed && speed < TANDY2000_BIOS_RATE)
		taskServiceRate = speed;
	else
		taskServiceRate = TANDY2000_BIOS_RATE;

	outpw(TIMER0_MAXCOUNT_A, (int32_t)taskServiceRate * TANDY2000_BIOS_COUNT / TANDY2000_BIOS_RATE);
	outpw(TIMER0_COUNT, 0);
#else
	if (0 < speed && speed < MAX_SERVICE_RATE)
		taskServiceRate = speed;
	else
		taskServiceRate = MAX_SERVICE_RATE;

	outp(0x43, 0x36);
	outp(0x40, LOBYTE(taskServiceRate));
	outp(0x40, HIBYTE(taskServiceRate));
#endif

	_enable();
}


/*---------------------------------------------------------------------
   Function: TS_ServiceSchedule

   Interrupt service routine
---------------------------------------------------------------------*/

#if defined MACHINE_80186
// Task 0 is the game's clock. Task 1 is the sound effects, which have the rate
// of the timer. Most of the time there's little to do, so then it only saves
// the registers that it needs.
extern void __interrupt __far TS_ServiceSchedule (void);
#else
static void __interrupt __far TS_ServiceSchedule (void)
{
	for (int16_t i = 0; i < MAX_TASKS; i++)
	{
		task_t *task = &tasks[i];
		if (task->active)
		{
			task->count += taskServiceRate;

			while (task->count >= task->rate)
			{
				task->count -= task->rate;
				task->taskService();
			}
		}
	}

	taskServiceCount += taskServiceRate;
	if (taskServiceCount > 0xffffL)
	{
		taskServiceCount &= 0xffff;
		_chain_intr(OldInt8);
	} else {
		EndOfInterrupt();
	}
}
#endif


/*---------------------------------------------------------------------
   Function: TS_Startup

   Sets up the task service routine.
---------------------------------------------------------------------*/

static void TS_Startup(void)
{
	if (!isTS_Installed)
	{
		taskServiceRate  = MAX_SERVICE_RATE;
		taskServiceCount = 0;

		replaceInterrupt(OldInt8, NewInt8, TIMERINT, TS_ServiceSchedule);

#if defined MINDSET
		// The caller sets the clock speed
		TS_SetSlowRefresh(M_CheckParm("-slowrefresh") != 0);
#endif

		isTS_Installed = true;
	}
}


/*---------------------------------------------------------------------
   Function: TS_Shutdown

   Ends processing of all tasks.
---------------------------------------------------------------------*/

void TS_Shutdown(void)
{
	if (isTS_Installed)
	{
#if defined MINDSET
		TS_SetSlowRefresh(false);
#endif
		TS_SetClockSpeed(0);

		restoreInterrupt(TIMERINT, OldInt8, NewInt8);

		isTS_Installed = false;
	}
}


/*---------------------------------------------------------------------
   Function: TS_SetTimer

   Calculates the rate at which a task will occur and sets the clock
   speed if necessary.
---------------------------------------------------------------------*/

static uint16_t TS_SetTimer(int16_t tickBase)
{
	uint16_t speed = 1193182L / tickBase;
	if (speed < taskServiceRate)
		TS_SetClockSpeed(speed);

	return speed;
}


/*---------------------------------------------------------------------
   Function: TS_ScheduleTask

   Schedules a new task for processing.
---------------------------------------------------------------------*/

void TS_ScheduleTask(void (*function)(void), int16_t rate, int16_t priority)
{
	if (!isTS_Installed)
		TS_Startup();

	tasks[priority].taskService = function;
	tasks[priority].rate        = TS_SetTimer(rate);
	tasks[priority].count       = 0;
	tasks[priority].active      = false;


	_disable();

	tasks[priority].active = true;

	_enable();
}


/*---------------------------------------------------------------------
   Function: TS_SetTimerToMaxTaskRate

   Finds the fastest running task and sets the clock to operate at
   that speed.
---------------------------------------------------------------------*/

static void TS_SetTimerToMaxTaskRate(void)
{
	_disable();

	int32_t maxServiceRate = MAX_SERVICE_RATE;

	for (int16_t i = 0; i < MAX_TASKS; i++)
		if (tasks[i].rate < maxServiceRate)
			maxServiceRate = tasks[i].rate;

	if (taskServiceRate != maxServiceRate)
		TS_SetClockSpeed(maxServiceRate);

	_enable();
}


/*---------------------------------------------------------------------
   Function: TS_Terminate

   Ends processing of a specific task.
---------------------------------------------------------------------*/

void TS_Terminate(int16_t priority)
{
	_disable();

	tasks[priority].rate = MAX_SERVICE_RATE;

	TS_SetTimerToMaxTaskRate();

	_enable();
}
