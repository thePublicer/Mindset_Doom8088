## Doom8088
![Doom8088](readme_imgs/doom8088.png?raw=true)

Doom was originally designed in 1993 for 32-bit DOS computers with 4 MB of RAM.
It's mostly written in C code with very little assembly code.
It has been ported to all kinds of systems.
Usually these systems are 32-bit or more and have a flat memory model.

Doom8088 is a port for PCs with a 16-bit processor like an 8088 or a 286, and with MDA, CGA, EGA, VGA or MCGA graphics.
It uses 64 kB of EMS memory, if available, as an upper memory block to store data.
And 1507 kB of XMS memory, if available, as a RAM drive.
It's based on [GBADoom](https://github.com/doomhack/GBADoom), a port of PrBoom to the Game Boy Advance.
Download Doom8088 [here](https://github.com/FrenkelS/Doom8088/releases).

Watch what it looks like on a real PC [here](https://www.youtube.com/watch?v=oAX1-lNuUBY).

**What's special?:**
 - Supports only Doom 1 Episode 1
 - Rotating overlaid automap
 - Only demo3 is supported
 - 256, 16, 4 and 2 color modes
 - PC speaker sound effects
 - No music
 - No texture mapped floors and ceilings
 - No light diminishing
 - No saving and loading
 - No multiplayer
 - No PWADs
 - No screen resizing
 - No mouse and joystick support

**Known bugs:**
 - When there's not enough memory for a texture, one color is drawn
 - When there's not enough memory for the intermission screen, the last few frames of gameplay are shown instead
 - When there's not enough memory for a new palette, only the border changes color

## Supported video modes

### VGA 320x200 256 color Mode Y and MCGA 320x200 256 color Mode 13h, effective resolution 240x128
![Doom8088 in 256 colors](readme_imgs/doomvgah.png?raw=true)

### VGA 320x200 256 color Mode Y and MCGA 320x200 256 color Mode 13h, effective resolution 120x128
![Doom8088 in 256 colors](readme_imgs/doomvgam.png?raw=true)

### VGA 320x200 256 color Mode Y and MCGA 320x200 256 color Mode 13h, effective resolution  60x128
![Doom8088 in 256 colors](readme_imgs/doomvgal.png?raw=true)

### EGA 640x200 16 color mode
![Doom8088 in 16 colors](readme_imgs/doomegah.png?raw=true)

### EGA 320x200 16 color mode
![Doom8088 in 16 colors](readme_imgs/doomegam.png?raw=true)

### CGA 320x200 4 color mode
![Doom8088 in 4 colors](readme_imgs/doomcga.png?raw=true)

### CGA 640x200 2 color mode
![Doom8088 in 2 colors](readme_imgs/doomcgabw.png?raw=true)

### Text mode 80x50 16 color mode
![Doom8088 in 16 colors](readme_imgs/doomt80x50.png?raw=true)

### Text mode 80x43 16 color mode
![Doom8088 in 16 colors](readme_imgs/doomt80x43.png?raw=true)

### Text mode 80x25 16 color mode
![Doom8088 in 16 colors](readme_imgs/doomt80x25.png?raw=true)

### Text mode 40x25 16 color mode
![Doom8088 in 16 colors](readme_imgs/doomt40x25.png?raw=true)

### Text mode 80x25 2 color mode
![Doom8088 in 2 colors](readme_imgs/doomt80x25m.png?raw=true)

### Mindset 320x200 16 color mode, effective resolution 60x128
![Doom8088 in 16 colors](readme_imgs/doommindset.png?raw=true)

### Tandy 2000 640x400 8 color mode, effective resolution 60x128
![Doom8088 in 8 colors](readme_imgs/doomtandy2000.png?raw=true)

## Controls:
|Action                           |Keys         |
|---------------------------------|-------------|
|Fire                             |Ctrl         |
|Use                              |Enter & Space|
|Sprint                           |Shift        |
|Walk                             |Arrow keys   |
|Strafe                           |Alt          |
|Strafe left and right            |< & >        |
|Automap                          |Tab          |
|Automap zoom in and out          |+ & -        |
|Automap follow mode              |F            |
|Weapon up and down               |[ & ]        |
|Menu                             |Esc          |
|Switch palette (CGA version only)|F5           |
|Quit to DOS                      |F10          |

## Cheats:
|Code      |Effects                  |Notes                           |
|----------|-------------------------|--------------------------------|
|IDCHOPPERS|Chainsaw                 |                                |
|IDDQD     |God mode                 |                                |
|IDKFA     |Weapons & Keys           |                                |
|IDFA      |Weapons                  |                                |
|IDSPISPOPD|No Clipping              |                                |
|IDBEHOLDV |Invincibility            |                                |
|IDBEHOLDS |Berserk                  |                                |
|IDBEHOLDI |Invisibility             |                                |
|IDBEHOLDR |Radiation shielding suit |                                |
|IDBEHOLDA |Auto-map                 |                                |
|IDBEHOLDL |Lite-Amp Goggles         |                                |
|IDCLEV    |Exit Level               |                                |
|IDEND     |Show end text            |                                |
|IDROCKET  |Enemy Rockets            |(GoldenEye)                     |
|IDRATE    |Toggle FPS counter       |Divide by 10 to get the real FPS|

## Command line arguments:
|Command line argument|Effect               |
|---------------------|---------------------|
|-noems               |Disable EMS          |
|-noxms               |Disable XMS          |
|-nosfx               |Disable sound effects|
|-nosound             |Disable sound effects|
|-timedemo demo3      |Run benchmark        |
|-slowrefresh         |Mindset only: a bit faster, but risky, see [Mindset](#mindset)|

## Building:
1) Install [gcc-ia16](https://launchpad.net/%7Etkchia/+archive/ubuntu/build-ia16) (including [libi86](https://gitlab.com/tkchia/libi86)) and [NASM](https://www.nasm.us) on Ubuntu.

2) Run one of the build scripts:

|Build script |Version                  |
|-------------|-------------------------|
|`buildall.sh`|Build all versions       |
|`bmodeyh.sh` |Mode Y 240x128           |
|`bmodeym.sh` |Mode Y 120x128           |
|`bmodeyl.sh` |Mode Y  60x128           |
|`bmode13h.sh`|Mode 13h 240x128         |
|`bmode13m.sh`|Mode 13h 120x128         |
|`bmode13l.sh`|Mode 13h  60x128         |
|`begah.sh`   |EGA 640x200 16 colors    |
|`begam.sh`   |EGA 320x200 16 colors    |
|`bcga.sh`    |CGA 320x200  4 colors    |
|`bcgabw.sh`  |CGA 640x200  2 colors    |
|`bt80x50.sh` |Text mode 80x50 16 colors|
|`bt80x43.sh` |Text mode 80x43 16 colors|
|`bt80x25.sh` |Text mode 80x25 16 colors|
|`bt40x25.sh` |Text mode 40x25 16 colors|
|`bmda.sh`    |Text mode 80x25  2 colors|

It's possible to build a 32-bit version of Doom8088 with [DJGPP](https://github.com/andrewwutw/build-djgpp) and [Watcom](https://github.com/open-watcom/open-watcom-v2).
First run `setenvdj.bat` once and then `bdj32.bat` for DJGPP, and `setenvwc.bat` followed by `bwc32.bat` for Watcom.
For debugging purposes, the Zone memory can be increased significantly this way.

It's also possible to build a 16-bit version with Watcom: Run `setenvwc.bat` followed by `bwc16.bat`.


The Mindset and Tandy 2000 versions have their own build scripts, see below for the [Mindset](#mindset) and the [Tandy 2000](#tandy-2000).

3) (Optional) Compress `DOOM8088.EXE` with [LZEXE](https://bellard.org/lzexe), just like all the other 16-bit id Software games.

4) Doom8088 needs an IWAD file that has been preprocessed by [jWadUtil](https://github.com/FrenkelS/jWadUtil).

## Mindset
There's a version for the [Mindset](https://en.wikipedia.org/wiki/Mindset_(computer)), a 1984 computer with an 80186 that isn't IBM PC compatible enough for the other versions.

|                        |Mindset II, 512 kB|M1001, 384 kB                             |
|------------------------|------------------|------------------------------------------|
|Levels that fit         |All               |E1M1 and E1M8, so the game ends after E1M1|
|Demo on the title screen|Yes               |No                                        |

It needs a hard disk and DOS.

**What's different?:**
 - 16 colors out of 512. Each Doom color is a checkerboard of two of them
 - The graphics coprocessor copies each frame to the screen, while the 80186 works on the next one
 - Sound effects on the sound coprocessor: three at a time, with volume
 - Joystick support, in either port: button 1 is fire and button 2 is use. The buttons of a mouse do the same

**Building:**
1) Install [Open Watcom](https://github.com/open-watcom/open-watcom-v2), set `WATCOM` to its directory and add its binaries to `PATH`.

2) Run `./bmindset.sh`, or `./bmindset.sh 30` or `./bmindset.sh 120` for another level of detail. `DOOM8088.EXE` is in the directory `MINDSET`.

3) Convert `DOOM1.WAD` of the VGA version of Doom8088: `python3 tools/mindwad.py DOOM1.WAD MINDSET/DOOMMIND.WAD`

4) Copy `DOOM8088.EXE` and `DOOMMIND.WAD` to the same directory on the Mindset. The game reads the WAD faster with `FILES=20` in `CONFIG.SYS`. A `DOOMMIND.WAD` of an older version still works, but converting it again makes the game a bit faster.

Speed of demo3 on an emulated Mindset II, in frames per second. `-timedemo` runs the game logic once per frame. When
playing, the game logic runs up to four times per frame to keep up, so that's slower:

|Effective resolution|`-timedemo`|Playing|
|--------------------|-----------|-------|
|30x128              |5.6        |3.0    |
|60x128              |4.3        |2.6    |
|120x128             |2.9        |1.9    |

**`-slowrefresh`:**

`DOOM8088 -slowrefresh` makes the game about 4% faster on the emulator, by refreshing the memory half as often while playing. That's less often than memory chips need according to their data sheets. Most chips can probably handle it, but if yours can't, the game can crash or write wrong data to the disk. So only try it with a disk that you have a backup of. It hasn't been tested on a real Mindset, and an emulator can't show this problem. The game sets the normal rate again when you quit.

## Tandy 2000
There's also a version for the [Tandy 2000](https://en.wikipedia.org/wiki/Tandy_2000), a 1983 computer with an 8 MHz 80186 that runs MS-DOS, but isn't IBM PC compatible enough for the other versions.

It needs a hard disk, the high resolution graphics board and 512 kB of memory. E1M6 needs 640 kB, and so does E1M3 with 120 columns: with less, the game stops with an error message when that level starts. With 120 columns and 512 kB, some walls are drawn in a single color, because their textures don't fit in memory.

**What's different?:**
 - 640x400 with 8 colors. Each Doom color is a pattern of 4x2 dots in up to three of them
 - The game is in the middle of the screen, 480x320 dots big. There's no hardware that helps with drawing or copying
 - Sound effects on the PC speaker

**Building:**
1) Install Open Watcom, like for the [Mindset](#mindset).

2) Run `./btandy2k.sh`, or `./btandy2k.sh 30` or `./btandy2k.sh 120` for another level of detail. `DOOM8088.EXE` is in the directory `TANDY2K`.

3) Convert `DOOM1.WAD` of the VGA version of Doom8088: `python3 tools/tandywad.py DOOM1.WAD TANDY2K/DOOMT2K.WAD`

4) Copy `DOOM8088.EXE` and `DOOMT2K.WAD` to the same directory on the Tandy 2000.

Speed of demo3 on an emulated Tandy 2000 with 768 kB, in frames per second:

|Effective resolution|`-timedemo`|Playing|
|--------------------|-----------|-------|
|30x128              |5.9        |3.6    |
|60x128              |4.4        |2.9    |
|120x128             |2.4        |1.8    |
