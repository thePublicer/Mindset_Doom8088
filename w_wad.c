/* Emacs style mode select   -*- C++ -*-
 *-----------------------------------------------------------------------------
 *
 *
 *  PrBoom: a Doom port merged with LxDoom and LSDLDoom
 *  based on BOOM, a modified and improved DOOM engine
 *  Copyright (C) 1999 by
 *  id Software, Chi Hoang, Lee Killough, Jim Flynn, Rand Phares, Ty Halderman
 *  Copyright (C) 1999-2001 by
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
 *      Handles WAD file header, directory, lump I/O.
 *
 *-----------------------------------------------------------------------------
 */

// use config.h if autoconf made one -- josh
#ifdef HAVE_CONFIG_H
#include "config.h"
#endif
#ifdef HAVE_UNISTD_H
#include <unistd.h>
#endif

#include <stdint.h>

#if defined MACHINE_80186
#include <dos.h>
#include <fcntl.h>
#include <io.h>
#endif

#include "compiler.h"
#include "d_player.h"
#include "doomtype.h"
#include "i_system.h"

#include "w_wad.h"

#include "globdata.h"

//#define BACKWARDS


//
// TYPES
//

typedef struct
{
  int32_t  filepos;
  uint16_t size;
  int16_t  filler;        // always zero
  char name[8];
} filelump_t;


//
// GLOBALS
//

#if !defined WAD_FILE
#define WAD_FILE "DOOM1.WAD"
#endif

static FILE* fileWAD;

static int16_t numlumps;

static filelump_t __far* fileinfo;

#if !defined MACHINE_80186
static	// used by R_StoreWallRange() in i_vminda.asm
#endif
void __far*__far* lumpcache;

//
// LUMP BASED ROUTINES.
//

#define BUFFERSIZE 512

#if !defined MACHINE_80186
static void _ffread(void __far* ptr, uint16_t size, FILE* fp)
{
	uint8_t __far* dest = ptr;
	uint8_t buffer[BUFFERSIZE];

	while (size >= BUFFERSIZE)
	{
		fread(buffer, BUFFERSIZE, 1, fp);
		_fmemcpy(dest, buffer, BUFFERSIZE);
		dest += BUFFERSIZE;
		size -= BUFFERSIZE;
	}

	if (size > 0)
	{
		fread(buffer, size, 1, fp);
		_fmemcpy(dest, buffer, size);
	}
}
#endif


static boolean W_LoadWADIntoXMS(void)
{
	fseek(fileWAD, 0, SEEK_END);
	int32_t size = ftell(fileWAD);
	boolean xms = Z_InitXms(size);
	if (!xms)
	{
		printf("Not enough XMS available\n");
		return false;
	}

	printf("Loading WAD into XMS\n");
	printf("Get Psyched!\n");

	uint8_t buffer[BUFFERSIZE];

	fseek(fileWAD, 0, SEEK_SET);
	uint32_t dest = 0;

	while (size >= BUFFERSIZE)
	{
		fread(buffer, BUFFERSIZE, 1, fileWAD);
		Z_MoveConventionalMemoryToExtendedMemory(dest, buffer, BUFFERSIZE);
		dest += BUFFERSIZE;
		size -= BUFFERSIZE;
	}

	if (size > 0)
	{
		fread(buffer, size, 1, fileWAD);
		Z_MoveConventionalMemoryToExtendedMemory(dest, buffer, size);
	}

	return true;
}


#if defined MACHINE_80186
// DOS remembers for every open file which cluster it used last. To go back in a
// file, it has to follow the chain of clusters again from the start of the file.
// That takes longer than reading a lump. So the WAD is opened a few times, to
// have different places to start from.
#define MAX_WAD_HANDLES 12

typedef struct
{
	int      handle;
	uint16_t lastused;
	uint32_t position;
} wadhandle_t;

static wadhandle_t wadhandles[MAX_WAD_HANDLES];
static int16_t numwadhandles;

static void W_OpenWADHandles(void)
{
	wadhandles[0].handle = fileno(fileWAD);
	numwadhandles = 1;

	while (numwadhandles < MAX_WAD_HANDLES && _dos_open(WAD_FILE, O_RDONLY, &wadhandles[numwadhandles].handle) == 0)
		numwadhandles++;
}


// Let DOS read everything at once, directly to where it has to go
static void W_ReadDataFromFile(void __far* dest, uint32_t src, uint16_t length)
{
	static uint16_t now;

	// Use the one that's closest before src, or else the one that hasn't been
	// used for the longest time.
	wadhandle_t* closest = NULL;
	wadhandle_t* oldest  = wadhandles;
	now++;
	for (int16_t i = 0; i < numwadhandles; i++)
	{
		wadhandle_t* h = &wadhandles[i];
		if (h->position <= src && (closest == NULL || h->position > closest->position))
			closest = h;
		if ((uint16_t)(now - h->lastused) > (uint16_t)(now - oldest->lastused))
			oldest = h;
	}
	if (closest == NULL)
		closest = oldest;

	closest->position = src + length;
	closest->lastused = now;

	unsigned bytesread;

	lseek(closest->handle, src, SEEK_SET);
	if (_dos_read(closest->handle, dest, length, &bytesread) != 0 || bytesread != length)
		I_Error("Can't read " WAD_FILE ".");
}
#else
static void W_ReadDataFromFile(void __far* dest, uint32_t src, uint16_t length)
{
	fseek(fileWAD, src, SEEK_SET);
	_ffread(dest, length, fileWAD);
}
#endif


typedef void (*W_ReadData_f)(void __far* dest, uint32_t src, uint16_t length);
static W_ReadData_f readfunc;


typedef struct
{
  char identification[4]; // Should be "IWAD" or "PWAD".
  int16_t  numlumps;
  int16_t  filler;        // always zero
  int32_t  infotableofs;
} wadinfo_t;

void W_Init(void)
{
	printf("\tadding " WAD_FILE "\n");
	printf("\tshareware version.\n");

	fileWAD = fopen(WAD_FILE, "rb");
	if (fileWAD == NULL)
		I_Error("Can't open " WAD_FILE ".");

	boolean xms = W_LoadWADIntoXMS();
	readfunc = xms ? Z_MoveExtendedMemoryToConventionalMemory : W_ReadDataFromFile;
#if defined MACHINE_80186
	if (!xms)
		W_OpenWADHandles();
#endif

	wadinfo_t header;
	readfunc(&header, 0, sizeof(header));

	fileinfo = Z_MallocStatic(header.numlumps * sizeof(filelump_t));
	readfunc(fileinfo, header.infotableofs, sizeof(filelump_t) * header.numlumps);

	lumpcache = Z_MallocStatic(header.numlumps * sizeof(*lumpcache));
	_fmemset(lumpcache, 0, header.numlumps * sizeof(*lumpcache));

	numlumps = header.numlumps;
}


void W_Shutdown(void)
{
	readfunc = W_ReadDataFromFile;
}


const char __far* PUREFUNC W_GetNameForNum(int16_t num)
{
	return fileinfo[num].name;
}


//
// W_LumpLength
// Returns the buffer size needed to load the given lump.
//

uint16_t PUREFUNC W_LumpLength(int16_t num)
{
	return fileinfo[num].size;
}


#if defined MACHINE_80186
// Compares the 5th and 6th characters of the names of count lumps, count > 0.
// Returns how many lumps are left, including the first one that has the same
// characters, or 0.
static int16_t W_FindName(const char __far* name, uint16_t chars, int16_t count);
#pragma aux W_FindName =		\
	"next:"						\
	"cmp ax, es:[bx+4]"			\
	"je found"					\
	"add bx, 16"				\
	"loop next"					\
	"found:"					\
	parm [es bx] [ax] [cx]		\
	value [cx]					\
	modify exact [bx cx]
#endif


// W_GetNumForName
// bombs out if not found.
//
int16_t PUREFUNC W_GetNumForName(const char *name)
{
	char name8[8];
	strncpy(name8, name, sizeof(name8));

#if defined MACHINE_80186
	// There are more than a thousand names, and starting a level looks up lots of them
	const uint16_t* name4 = (const uint16_t*)name8;
	int16_t i = 0;

	while (i < numlumps)
	{
		i = numlumps - W_FindName(fileinfo[i].name, name4[2], numlumps - i);
		if (i < numlumps)
		{
			const uint16_t __far* lumpname4 = (const uint16_t __far*)fileinfo[i].name;
			if (lumpname4[0] == name4[0] && lumpname4[1] == name4[1] && lumpname4[3] == name4[3])
				return i;
			i++;
		}
	}
#else
#if BACKWARDS
	for (int16_t i = numlumps - 1; i >= 0; i--)
#else
	for (int16_t i = 0; i < numlumps; i++)
#endif
	{
		if (Z_EqualNames(fileinfo[i].name, name8))
		{
			return i;
		}
	}
#endif

	I_Error("W_GetNumForName: %.8s not found", name);
	return -1;
}


void W_ReadLumpByNum(int16_t num, void __far* ptr)
{
	const filelump_t __far* lump = &fileinfo[num];
	readfunc(ptr, lump->filepos, lump->size);
}


const void __far* PUREFUNC W_GetLumpByNumAutoFree(int16_t num)
{
	const filelump_t __far* lump = &fileinfo[num];

	void __far* ptr = Z_MallocLevel(lump->size, NULL);

	readfunc(ptr, lump->filepos, lump->size);
	return ptr;
}


static void __far* PUREFUNC W_GetLumpByNumWithUser(int16_t num, void __far*__far* user)
{
	const filelump_t __far* lump = &fileinfo[num];

	void __far* ptr = Z_MallocStaticWithUser(lump->size, user);

	readfunc(ptr, lump->filepos, lump->size);
	return ptr;
}


int16_t W_GetFirstInt16(int16_t num)
{
	const filelump_t __far* lump = &fileinfo[num];

	int16_t firstInt16;

	readfunc(&firstInt16, lump->filepos, sizeof(int16_t));
	return firstInt16;
}


const void __far* PUREFUNC W_GetLumpByNum(int16_t num)
{
	if (lumpcache[num])
		Z_ChangeTagToStatic(lumpcache[num]);
	else
		lumpcache[num] = W_GetLumpByNumWithUser(num, &lumpcache[num]);

	return lumpcache[num];
}


boolean PUREFUNC W_IsLumpCached(int16_t num)
{
	return lumpcache[num] != NULL;
}


const void __far* PUREFUNC W_TryGetLumpByNum(int16_t num)
{
	if (lumpcache[num])
	{
		Z_ChangeTagToStatic(lumpcache[num]);
		return lumpcache[num];
	}
	else if (Z_IsEnoughFreeMemory(W_LumpLength(num)))
		return W_GetLumpByNum(num);
	else
		return NULL;
}
