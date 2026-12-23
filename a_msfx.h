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
   module: A_MSFX.H

   Plays PC speaker sound effects on the Mindset's sound coprocessor.
   Based on PCFX.H, by James R. Dose.
**********************************************************************/

#ifndef __MSFX_H
#define __MSFX_H

#define MSFX_VOICES	3

void	MSFX_Play(int16_t lumpnum, int16_t voice, int16_t volume);
void	MSFX_Init(void);
void	MSFX_Service(void);
void	MSFX_Shutdown(void);

#endif
