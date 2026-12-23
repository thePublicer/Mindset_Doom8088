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
 *      LineOfSight/Visibility checks, uses REJECT Lookup Table.
 *
 *-----------------------------------------------------------------------------*/

#include "d_player.h"
#include "r_main.h"
#include "p_map.h"
#include "p_maputl.h"
#include "p_setup.h"

#include "globdata.h"


typedef struct {
  fixed_t sightzstart, t2x, t2y;   // eye z of looker
  divline_t strace;                // from t1 to t2
  fixed_t topslope, bottomslope;   // slopes to top and bottom of target
  fixed_t bbox[4];
  fixed_t maxz,minz;               // cph - z optimisations for 2sided lines
} los_t;


#if !defined MACHINE_80186
static
#endif
los_t los;


//
// P_DivlineSide
// Returns side 0 (front), 1 (back), or 2 (on).
//

static int8_t P_DivlineSide(fixed_t x, fixed_t y, const divline_t *node)
{
  fixed_t left, right;
  return
    !node->dx ? x == node->x ? 2 : x <= node->x ? node->dy > 0 : node->dy < 0 :
    !node->dy ? y == node->y ? 2 : y <= node->y ? node->dx < 0 : node->dx > 0 :
    (right = ((y - node->y) >> FRACBITS) * (node->dx >> FRACBITS)) <
    (left  = ((x - node->x) >> FRACBITS) * (node->dy >> FRACBITS)) ? 0 :
    right == left ? 2 : 1;
}


static uint16_t PUREFUNC P_InterceptVector2(const divline_t *v2, const divline_t *v1)
{
	fixed_t a = Mul3216(FixedShr8(v1->x - v2->x), v1->dy >> FRACBITS);
	fixed_t b = Mul3216(FixedShr8(v2->y - v1->y), v1->dx >> FRACBITS);

	fixed_t num = a + b;

	if (num == 0)
		return 0;

	fixed_t c = FixedMul(v2->dx, FixedShr8(v1->dy));
	fixed_t d = FixedMul(v2->dy, FixedShr8(v1->dx));

	fixed_t den = c - d;

	den = FixedShr12(den);
	if (den == 0)
		return 0;

	fixed_t r = (num << 4) / den;
	return (uint32_t)r <= 0xffffu ? r : 0xffffu;
}


#if defined MACHINE_80186
// P_CrossSubsector and P_CrossBSPNode are in p_minda.asm, except for this

//
// P_IsLineCrossingTrace
// Returns true if the vertices of the line are at different sides of a
// horizontal or vertical strace.
//

boolean P_IsLineCrossingTrace(const line_t __far* line)
{
    fixed_t v1x = (fixed_t)line->v1.x<<FRACBITS;
    fixed_t v1y = (fixed_t)line->v1.y<<FRACBITS;
    fixed_t v2x = (fixed_t)line->v2.x<<FRACBITS;
    fixed_t v2y = (fixed_t)line->v2.y<<FRACBITS;

    return P_DivlineSide(v1x, v1y, &los.strace) != P_DivlineSide(v2x, v2y, &los.strace);
}


//
// P_CrossSightLine
// Returns true if strace crosses a line that's on its way successfully.
//

boolean P_CrossSightLine(const line_t __far* line, const seg_t __far* seg)
{
    if (!(line->flags & ML_TWOSIDED))
        return false;

    // no wall to block sight with?
    const sector_t __far* front = &_g_sectors[seg->frontsectornum];
    const sector_t __far* back  = &_g_sectors[seg->backsectornum];
    if (front->floorheight == back->floorheight && front->ceilingheight == back->ceilingheight)
        return true;

    // possible occluder
    // because of ceiling height differences
    const fixed_t opentop = front->ceilingheight < back->ceilingheight ?
                front->ceilingheight : back->ceilingheight ;

    // because of floor height differences
    const fixed_t openbottom = front->floorheight > back->floorheight ?
                front->floorheight : back->floorheight ;

    // cph - reject if does not intrude in the z-space of the possible LOS
    if ((opentop >= los.maxz) && (openbottom <= los.minz))
        return true;

    // cph - if bottom >= top or top < minz or bottom > maxz then it must be
    // solid wrt this LOS
    if ((openbottom >= opentop) || (opentop < los.minz) || (openbottom > los.maxz))
        return false;

    divline_t divl;
    divl.x  = (fixed_t)line->v1.x<<FRACBITS;
    divl.y  = (fixed_t)line->v1.y<<FRACBITS;
    divl.dx = ((fixed_t)line->v2.x<<FRACBITS) - divl.x;
    divl.dy = ((fixed_t)line->v2.y<<FRACBITS) - divl.y;

    // crosses a two sided line
    uint16_t frac = P_InterceptVector2(&los.strace, &divl);

    if (front->floorheight != back->floorheight)
    {
        fixed_t slope = frac != 0 ? Mul3216(FixedReciprocalSmall(frac), (openbottom - los.sightzstart) >> FRACBITS) : INT32_MAX;
        if (slope > los.bottomslope)
            los.bottomslope = slope;
    }

    if (front->ceilingheight != back->ceilingheight)
    {
        fixed_t slope = frac != 0 ? Mul3216(FixedReciprocalSmall(frac), (opentop - los.sightzstart) >> FRACBITS) : INT32_MAX;
        if (slope < los.topslope)
            los.topslope = slope;
    }

    if (los.topslope <= los.bottomslope)
        return false;               // stop

    return true;
}


boolean P_CrossBSPNode(int16_t bspnum);

#else
//
// P_CrossSubsector
// Returns true
//  if strace crosses the given subsector successfully.
//

static boolean P_CrossSubsector(int16_t num)
{
    const seg_t __far* seg = _g_segs + _g_subsectors[num].firstline;
    int16_t count;
    fixed_t opentop = 0, openbottom = 0;
    const sector_t __far* front = NULL;
    const sector_t __far* back  = NULL;

    for (count = _g_subsectors[num].numlines; --count >= 0; seg++)
    { // check lines
        int16_t linenum = seg->linenum;

        line_t __far* line = &_g_lines[linenum];
        divline_t divl;

        // allready checked other side?
        if(line->validcount == validcount)
            continue;

        line->validcount = validcount;

        if ((fixed_t)line->bbox[BOXLEFT  ]<<FRACBITS > los.bbox[BOXRIGHT ] ||
            (fixed_t)line->bbox[BOXRIGHT ]<<FRACBITS < los.bbox[BOXLEFT  ] ||
            (fixed_t)line->bbox[BOXBOTTOM]<<FRACBITS > los.bbox[BOXTOP   ] ||
            (fixed_t)line->bbox[BOXTOP   ]<<FRACBITS < los.bbox[BOXBOTTOM])
            continue;

        // cph - do what we can before forced to check intersection
        if (line->flags & ML_TWOSIDED)
        {

            // no wall to block sight with?
            front = &_g_sectors[seg->frontsectornum];
            back  = &_g_sectors[seg->backsectornum];
            if (front->floorheight == back->floorheight && front->ceilingheight == back->ceilingheight)
                continue;

            // possible occluder
            // because of ceiling height differences
            opentop = front->ceilingheight < back->ceilingheight ?
                        front->ceilingheight : back->ceilingheight ;

            // because of floor height differences
            openbottom = front->floorheight > back->floorheight ?
                        front->floorheight : back->floorheight ;

            // cph - reject if does not intrude in the z-space of the possible LOS
            if ((opentop >= los.maxz) && (openbottom <= los.minz))
                continue;
        }

        // Forget this line if it doesn't cross the line of sight
        fixed_t v1x = (fixed_t)line->v1.x<<FRACBITS;
        fixed_t v1y = (fixed_t)line->v1.y<<FRACBITS;
        fixed_t v2x = (fixed_t)line->v2.x<<FRACBITS;
        fixed_t v2y = (fixed_t)line->v2.y<<FRACBITS;

        if (P_DivlineSide(v1x, v1y, &los.strace) == P_DivlineSide(v2x, v2y, &los.strace))
            continue;

        divl.x = v1x;
        divl.y = v1y;
        divl.dx = v2x - v1x;
        divl.dy = v2y - v1y;

        // line isn't crossed?
        if (P_DivlineSide(los.strace.x, los.strace.y, &divl) == P_DivlineSide(los.t2x, los.t2y, &divl))
            continue;


        // cph - if bottom >= top or top < minz or bottom > maxz then it must be
        // solid wrt this LOS
        if (!(line->flags & ML_TWOSIDED) || (openbottom >= opentop) ||
                (opentop < los.minz) || (openbottom > los.maxz))
            return false;

        // crosses a two sided line
        uint16_t frac = P_InterceptVector2(&los.strace, &divl);

        if (front->floorheight != back->floorheight)
        {
            fixed_t slope = frac != 0 ? ((openbottom - los.sightzstart) >> FRACBITS) * FixedReciprocalSmall(frac) : INT32_MAX;
            if (slope > los.bottomslope)
                los.bottomslope = slope;
        }

        if (front->ceilingheight != back->ceilingheight)
        {
            fixed_t slope = frac != 0 ? ((opentop - los.sightzstart) >> FRACBITS) * FixedReciprocalSmall(frac) : INT32_MAX;
            if (slope < los.topslope)
                los.topslope = slope;
        }

        if (los.topslope <= los.bottomslope)
            return false;               // stop

    }
    // passed the subsector ok
    return true;
}


static boolean P_CrossBSPNode(int16_t bspnum)
{
    while (!(bspnum & NF_SUBSECTOR))
    {
        const mapnode_t __far* bsp = nodes + bspnum;

        divline_t dl;
        dl.x = ((fixed_t)bsp->x << FRACBITS);
        dl.y = ((fixed_t)bsp->y << FRACBITS);
        dl.dx = ((fixed_t)bsp->dx << FRACBITS);
        dl.dy = ((fixed_t)bsp->dy << FRACBITS);

        int8_t side,side2;
        side = P_DivlineSide(los.strace.x,los.strace.y,&dl)&1;
        side2= P_DivlineSide(los.t2x, los.t2y, &dl);

        if (side == side2)
            bspnum = bsp->children[side]; // doesn't touch the other side
        else         // the partition plane is crossed here
            if (!P_CrossBSPNode(bsp->children[side]))
                return false;  // cross the starting side
            else
                bspnum = bsp->children[side^1];  // cross the ending side
    }
    return P_CrossSubsector(bspnum == -1 ? 0 : bspnum & ~NF_SUBSECTOR);
}
#endif


#if defined MACHINE_80186
typedef char assertSectorSize[sizeof(sector_t) == 58 ? 1 : -1];	// p_minda.asm needs it

// in p_minda.asm
boolean P_IsSightRejected(mobj_t __far* t1, mobj_t __far* t2);

// There's only one address for each thing
#define thingaddress_t			const mobj_t __far*
#define thingAddress(thing)		(thing)
#else
#define thingaddress_t			uint32_t
#define thingAddress(thing)		linearAddress(thing)

static uint32_t linearAddress(const void __far* ptr)
{
#if defined _M_I86
	uint32_t seg = D_FP_SEG(ptr);
	uint16_t off = D_FP_OFF(ptr);

	return seg * 16 + off;
#else
	return (uint32_t)ptr;
#endif
}


//
// P_IsSightRejected
// First check for trivial rejection.
// Determine subsector entries in REJECT table.
//

static boolean P_IsSightRejected(mobj_t __far* t1, mobj_t __far* t2)
{
  const sector_t __far* s1 = t1->subsector->sector;
  const sector_t __far* s2 = t2->subsector->sector;
  int16_t pnum = (s1-_g_sectors)*_g_numsectors + (s2-_g_sectors);

  return (_g_rejectmatrix[pnum>>3] & (1 << (pnum&7))) != 0;
}
#endif


//
// P_CheckSight
// Returns true
//  if a straight line between t1 and t2 is unobstructed.
// Uses REJECT.
//
// killough 4/20/98: cleaned up, made to use new LOS struct

boolean P_CheckSight(mobj_t __far* t1, mobj_t __far* t2)
{
  static thingaddress_t prevlat1;
  static thingaddress_t prevlat2;
  static boolean prevr;

  if (prevlat1 == thingAddress(t1)
   && prevlat2 == thingAddress(t2))
    return prevr;
  prevlat1 = thingAddress(t1);
  prevlat2 = thingAddress(t2);

  // Check in REJECT table.

  if (P_IsSightRejected(t1, t2))   // can't possibly be connected
  {
    prevr = false;
    return prevr;
  }

  /* killough 11/98: shortcut for melee situations
   * same subsector? obviously visible
   * cph - compatibility optioned for demo sync, cf HR06-UV.LMP */
  if (t1->subsector == t2->subsector)
  {
    prevr = true;
    return prevr;
  }

  // An unobstructed LOS is possible.
  // Now look from eyes of t1 to any part of t2.

  validcount++;

  los.topslope = (los.bottomslope = t2->z - (los.sightzstart =
                                             t1->z + t1->height -
                                             (t1->height>>2))) + t2->height;
  los.strace.dx = (los.t2x = t2->x) - (los.strace.x = t1->x);
  los.strace.dy = (los.t2y = t2->y) - (los.strace.y = t1->y);

  if (t1->x > t2->x)
    los.bbox[BOXRIGHT] = t1->x, los.bbox[BOXLEFT] = t2->x;
  else
    los.bbox[BOXRIGHT] = t2->x, los.bbox[BOXLEFT] = t1->x;

  if (t1->y > t2->y)
    los.bbox[BOXTOP] = t1->y, los.bbox[BOXBOTTOM] = t2->y;
  else
    los.bbox[BOXTOP] = t2->y, los.bbox[BOXBOTTOM] = t1->y;


    los.maxz = INT32_MAX; los.minz = INT32_MIN;

  // the head node is the last node output
  prevr = P_CrossBSPNode(numnodes-1);
  return prevr;
}
