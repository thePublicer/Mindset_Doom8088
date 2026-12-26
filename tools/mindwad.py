#!/usr/bin/env python3
"""Make DOOMMIND.WAD, the WAD for the 1984 Mindset version of Doom8088.

usage: mindwad.py DOOM1.WAD DOOMMIND.WAD

The input is the DOOM1.WAD of the Doom8088 VGA version (made by jWadUtil).
The output has the same lumps, but for the Mindset's 320x200 16 color mode,
where a byte holds two pixels, the left one in the high nibble:

 - COLORMAP maps to a byte with two palette entries: a dither pair. Each map
   is followed by one with the pairs swapped, and the light levels are halved:
   16 for light, 1 for invulnerability and 1 for the fuzz effect. The last one
   doesn't map a Doom color, it darkens a dither pair.
 - PLAYPAL* hold the 14 palettes as 16 words for BIOS call INT EFh, AH=0Ah.
 - Full screen pictures and the status bar are 4 bits per pixel, dithered.
 - The other patches that are drawn directly on the screen (menu, font,
   status bar and intermission) hold dither pairs instead of Doom colors.

Walls, sprites and sector colors keep their Doom colors.

The data of the lumps that are read while playing is at the start of the file,
because DOS reads that faster.
"""
import struct
import sys

# The 16 colors (red, green and blue, 0-7) whose 136 pairs are closest to the
# colors Doom shows the most: walls, sprites, floors and ceilings in episode 1
# at the light levels they're seen at. The green and the yellow were picked by
# hand: nukage, armor and keys need them, though they don't cover much.
PALETTE = (
    (0, 0, 0), (1, 0, 0), (0, 0, 2), (1, 1, 1),
    (2, 1, 0), (2, 2, 1), (2, 2, 2), (4, 0, 0),
    (1, 1, 7), (4, 2, 1), (3, 3, 3), (1, 4, 1),
    (6, 2, 2), (5, 4, 3), (6, 6, 6), (7, 6, 2),
)

# pictures without posts and their width
RAW = {'HELP2': 240, 'TITLEPIC': 240, 'WIMAP0': 240, 'STBAR': 240, 'FLOOR4_8': 64}
DIRECT = ('ST', 'M_', 'WI')  # prefixes of patches that are drawn directly

MAPLUMPS = ('THINGS', 'LINEDEFS', 'SIDEDEFS', 'VERTEXES', 'SEGS', 'SSECTORS', 'NODES', 'SECTORS',
            'REJECT', 'BLOCKMAP')
SELDOM = ('HELP2', 'TITLEPIC', 'ENDOOM', 'PLAYPAL', 'COLORMAP', 'TEXTURE1', 'PNAMES')


def read_wad(path):
    with open(path, 'rb') as f:
        data = f.read()
    ident, count, offset = struct.unpack_from('<4sII', data)
    if ident != b'IWAD':
        sys.exit(path + ' is not an IWAD')
    lumps = []
    for i in range(count):
        pos, size, name = struct.unpack_from('<II8s', data, offset + 16 * i)
        lumps.append((name.rstrip(b'\0').decode('ascii'), data[pos:pos + size]))
    return lumps


def is_seldom_read(name):
    """Is it only read between levels, or for a menu? Or is it a sprite that's
    hardly ever seen: the player and the bosses of the last level?"""
    return (name in MAPLUMPS or name in SELDOM
            or name.startswith(('DEMO', 'M_', 'WI', 'PLAY', 'BOSS', 'BAL7')))


SECTOR = 512


def name_code(name):
    """The game finds lumps by this, see W_GetNameCode() in w_wad.c"""
    code = 0
    for word in struct.unpack('<4H', name.encode('ascii').ljust(8, b'\0')):
        code = (code * 93 + word) & 0xffff
    return code


def write_wad(path, lumps):
    """The directory keeps the order of the lumps, but the data of the lumps
    that are read while playing comes first. To get to a position in a file,
    DOS follows the chain of clusters from the start.

    DOS reads the first and the last sector of a lump separately if they aren't
    completely part of it. So big lumps start at the start of a sector, and small
    ones never cross the end of one. They go into the gaps behind the big ones."""
    names = {name for name, _ in lumps}
    if len({name_code(name) for name in names}) != len(names):
        sys.exit('Two lumps have names with the same code, so the game would mix them up')

    body, position = bytearray(12), {}

    def align():
        body.extend(bytes(-len(body) % SECTOR))

    for seldom in (False, True):
        group = [i for i in range(len(lumps)) if is_seldom_read(lumps[i][0]) == seldom]
        small = sorted((i for i in group if len(lumps[i][1]) < SECTOR), key=lambda i: -len(lumps[i][1]))

        def fill():
            for i in small[:]:
                if len(lumps[i][1]) <= -len(body) % SECTOR:
                    position[i] = len(body)
                    body.extend(lumps[i][1])
                    small.remove(i)

        for i in group:
            if len(lumps[i][1]) >= SECTOR:
                fill()
                align()
                position[i] = len(body)
                body.extend(lumps[i][1])
        while small:
            fill()
            align()
    align()

    directory = bytearray()
    for i, (name, data) in enumerate(lumps):
        directory += struct.pack('<II8s', position[i], len(data), name.encode('ascii'))
    with open(path, 'wb') as f:
        f.write(struct.pack('<4sII', b'IWAD', len(lumps), len(body)) + body[12:] + directory)


def posts(patch):
    """Yield (column, row, offset of first pixel, length) of every post."""
    width = struct.unpack_from('<h', patch)[0]
    for x in range(width):
        # columnofs is 32 bits wide, the game uses the low 16 bits
        pos = struct.unpack_from('<H', patch, 8 + 4 * x)[0]
        while patch[pos] != 0xff:
            yield x, patch[pos], pos + 3, patch[pos + 1]
            pos += patch[pos + 1] + 4


def to_linear(v):
    v /= 255
    return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4


def to_oklab(rgb):
    r, g, b = rgb
    l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ** (1 / 3)
    m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ** (1 / 3)
    s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ** (1 / 3)
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


def distance(a, b):
    return sum((p - q) ** 2 for p, q in zip(a, b))


def expand(level):
    """0-7 to 0-255"""
    return level << 5 | level << 2 | level >> 1


# How much the contrast between the two colors of a pair counts
CONTRAST = 0.1


def make_pairs(palette):
    linear = [tuple(to_linear(expand(c)) for c in rgb) for rgb in palette]
    lab = [to_oklab(rgb) for rgb in linear]
    pairs = []
    for a in range(16):
        for b in range(a, 16):
            mix = to_oklab([(p + q) / 2 for p, q in zip(linear[a], linear[b])])
            pairs.append((a << 4 | b, mix, CONTRAST * distance(lab[a], lab[b])))
    return pairs


def best_pair(lab, pairs):
    return min(pairs, key=lambda p: distance(lab, p[1]) + p[2])[0]


def swap(pair):
    return pair >> 4 | (pair & 15) << 4


def palette_words(palette):
    """Bits 0-8 are for a television: red, green and blue, 0-7.
    Bits 12-15 are for a digital RGB monitor: blue, green, red and intensity."""
    words = []
    for r, g, b in palette:
        top = max(r, g, b)
        word = r | g << 3 | b << 6
        if top >= 2:
            for level, bit in (b, 12), (g, 13), (r, 14):
                if level * 3 >= top * 2:
                    word |= 1 << bit
            if top >= 5:
                word |= 1 << 15
        elif top:
            word |= 1 << 15
        words.append(word)
    return words


def tint(level, normal, tinted):
    """Apply the change Doom makes to a color in one of its 14 palettes."""
    return max(0, min(7, round((level * 255 / 7 * (1 - normal) + tinted) * 7 / 255)))


def make_playpal(doom, palette, doom_normal):
    """The 14 palettes for a Doom PLAYPAL lump. Doom's palettes are the normal
    palette faded to a color, so get the amount and the color from black and
    white, then do the same with the Mindset palette."""
    out = bytearray()
    black = min(range(256), key=lambda i: sum(doom_normal[i]))
    white = max(range(256), key=lambda i: sum(doom_normal[i]))
    for p in range(14):
        pal = doom[p * 768:p * 768 + 768]
        new = []
        for rgb in palette:
            # gamma and fades are both smooth, so use the nearest Doom colors
            c = []
            for channel, level in enumerate(rgb):
                lo, hi = pal[black * 3 + channel], pal[white * 3 + channel]
                if p == 0:
                    c.append(level)
                else:
                    c.append(tint(level, 1 - (hi - lo) / 255, lo))
            new.append(tuple(c))
        out += struct.pack('<16H', *palette_words(new))
    return bytes(out)


def make_gamma(doom, doom_normal):
    """0-7 to 0-7 for a gamma corrected PLAYPAL lump, from its grays"""
    grays = sorted({(n[0], doom[3 * i]) for i, n in enumerate(doom_normal) if n[0] == n[1] == n[2]})
    table = []
    for level in range(8):
        v = expand(level)
        table.append(round(min(grays, key=lambda g: abs(g[0] - v))[1] * 7 / 255))
    table[0] = 0
    return table


def convert_raw(data, width, doom_linear, palette):
    """Error diffusion (Sierra Lite, serpentine) to 4 bits per pixel."""
    linear = [tuple(to_linear(expand(c)) for c in rgb) for rgb in palette]
    # compare in a space that's about as uniform as the eye's
    target = [[v ** 0.5 for v in rgb] for rgb in linear]
    height = len(data) // width
    pixels = [0] * len(data)
    error = [[0.0] * 3 for _ in range(width + 2)]
    for y in range(height):
        below = [[0.0] * 3 for _ in range(width + 2)]
        step = 1 if y % 2 == 0 else -1
        for x in range(width)[::step]:
            want = [max(0.0, min(1.0, c + 0.9 * e))
                    for c, e in zip(doom_linear[data[y * width + x]], error[x + 1])]
            root = [c ** 0.5 for c in want]
            i = min(range(16), key=lambda n: 3 * (root[0] - target[n][0]) ** 2
                    + 6 * (root[1] - target[n][1]) ** 2 + (root[2] - target[n][2]) ** 2)
            pixels[y * width + x] = i
            for c in range(3):
                e = want[c] - linear[i][c]
                error[x + 1 + step][c] += e / 2
                below[x + 1][c] += e / 4
                below[x + 1 - step][c] += e / 4
        error = below
    return bytes(a << 4 | b for a, b in zip(pixels[::2], pixels[1::2]))


def convert(lumps, palette):
    named = dict(lumps)
    playpal = named['PLAYPAL']
    doom = [tuple(playpal[3 * i:3 * i + 3]) for i in range(256)]
    doom_linear = [tuple(to_linear(v) for v in rgb) for rgb in doom]
    doom_lab = [to_oklab(rgb) for rgb in doom_linear]
    pairs = make_pairs(palette)
    to_pair = [best_pair(lab, pairs) for lab in doom_lab]

    # fuzz: the nearest pair with about 60% of the light, that's clearly darker
    linear = [tuple(to_linear(expand(c)) for c in rgb) for rgb in palette]
    fuzz = bytearray()
    for b in range(256):
        light = [(p + q) / 2 for p, q in zip(linear[b >> 4], linear[b & 15])]
        lightness = to_oklab(light)[0]
        darker = [p for p in pairs if p[1][0] < 0.9 * lightness] or pairs[:1]
        fuzz.append(best_pair(to_oklab([0.6 * c for c in light]), darker))

    out = []
    for name, data in lumps:
        if name == 'COLORMAP':
            maps = [bytes(to_pair[c] for c in data[n * 256:n * 256 + 256]) for n in range(0, 33, 2)]
            data = b''.join(m + bytes(swap(b) for b in m) for m in maps + [fuzz])
        elif name.startswith('PLAYPAL'):
            gamma = make_gamma(data, doom) if name != 'PLAYPAL' else range(8)
            data = make_playpal(playpal, [tuple(gamma[c] for c in rgb) for rgb in palette], doom)
        elif name in RAW:
            data = convert_raw(data, RAW[name], doom_linear, palette)
        elif name.startswith(DIRECT) and len(data) > 8:
            new = bytearray(data)
            for _, _, pos, length in posts(data):
                new[pos:pos + length] = bytes(to_pair[c] for c in data[pos:pos + length])
            data = bytes(new)
        out.append((name, data))
    return out


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    write_wad(sys.argv[2], convert(read_wad(sys.argv[1]), PALETTE))


if __name__ == '__main__':
    main()
