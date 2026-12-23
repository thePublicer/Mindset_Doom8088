#!/bin/sh
# Builds Doom8088 for the Mindset with Open Watcom.
#
# usage: ./bmindset.sh [30|60|120] [OUTPUT]
#
# The first parameter is the number of columns of the view window, 60 if it's
# not given. WATCOM must be set and Open Watcom's wcc, wasm and wlink must be in
# the path.

set -e

if [ -z "$WATCOM" ]
then
  echo "Set WATCOM to Open Watcom's directory and add its binaries to PATH."
  exit 1
fi

COLUMNS=${1:-60}
OUTPUT=${2:-DOOM8088.EXE}
DIR=MINDSET

RENDER_OPTIONS="-DMINDSET -DMACHINE_80186 -DFLAT_SPAN -DC_ONLY -DVIEWWINDOWWIDTH=$COLUMNS -DFLAT_NUKAGE1_COLOR=117 -DFLAT_SKY_COLOR=0xaa"
CFLAGS="-oh -zp1 -bt=dos -1 -j -zq -s -mm -w3 -za99 -i=$WATCOM/h"

# optimized for time
FAST="i_vmind p_enemy2 p_map p_maputl p_mobj p_sight r_data r_draw r_plane tables w_wad z_zone"

# optimized for space
SMALL="a_msfx a_taskmn am_map d_items d_main f_finale f_lib g_game hu_stuff i_audio i_main i_system info"
SMALL="$SMALL m_cheat m_menu m_random p_doors p_enemy p_floor p_inter p_lights p_plats p_pspr p_setup p_spec"
SMALL="$SMALL p_switch p_telept p_tick p_user r_sky r_things s_sound sounds st_pal st_stuff v_video wi_lib"
SMALL="$SMALL wi_stuff z_bmallo"

ASM="i_vminda m_fixwc p_minda"

mkdir -p $DIR

for f in $FAST
do
  wcc -oaxet $CFLAGS $RENDER_OPTIONS -DWAD_FILE=\"DOOMMIND.WAD\" $f.c -fo=$DIR/$f.obj -fr=$DIR/$f.err
done

for f in $SMALL
do
  wcc -oaxes $CFLAGS $RENDER_OPTIONS $f.c -fo=$DIR/$f.obj -fr=$DIR/$f.err
done

for f in $ASM
do
  wasm -zq -1 -dVIEWWINDOWWIDTH=$COLUMNS $f.asm -fo=$DIR/$f.obj -fr=$DIR/$f.err
done

{
  echo "option quiet"
  echo "option map=$DIR/${OUTPUT%.*}.MAP"
  echo "option stack=3072"
  echo "libpath $WATCOM/lib286"
  echo "libpath $WATCOM/lib286/dos"
  echo "format dos"
  echo "name $DIR/$OUTPUT"
  for f in $FAST $SMALL $ASM
  do
    echo "file $DIR/$f.obj"
  done
} > $DIR/mindset.lnk
wlink @$DIR/mindset.lnk

rm -f $DIR/*.obj $DIR/*.err $DIR/mindset.lnk

ls -l $DIR/$OUTPUT
