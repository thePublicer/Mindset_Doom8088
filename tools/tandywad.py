#!/usr/bin/env python3
"""Make DOOMT2K.WAD, the WAD for the Tandy 2000 version of Doom8088.

usage: tandywad.py DOOM1.WAD DOOMT2K.WAD

The input is the DOOM1.WAD of the Doom8088 VGA version (made by jWadUtil).
The output has the same lumps, but for the Tandy 2000's 640x400 graphics, which
have three planes: 8 colors out of 16. A Doom pixel is 2 dots wide and 2 lines
high. A Doom color is a pattern of 4 dots, with another one for the odd rows.

 - COLORMAP has six maps for each light level: the patterns of planes 0, 1 and 2
   for the even rows, then for the odd rows. A pattern is twice in a byte. The
   light levels are halved: 16 for light and 1 for invulnerability.
 - PLAYPAL has the 14 palettes: 8 bytes, with bits for intensity, red, green and
   blue. PLAYPAL1 to PLAYPAL5 are COLORMAPs for the gamma settings.
 - Full screen pictures and the status bar are dithered. Every row has 60 bytes
   for each of the planes, FLOOR4_8 has 16.

Everything else keeps its Doom colors.

The data of the lumps that are read while playing is at the start of the file,
because DOS reads that faster.
"""
import itertools
import struct
import sys

from mindwad import RAW, best_pair, distance, read_wad, to_linear, to_oklab, write_wad

# Intensity, red, green and blue. Black, blue, green, red, brown, gray, light red
# and white: one of the best sets for the colors Doom shows the most, that also
# has highlights. Black must be the first one.
PALETTE = (0, 1, 2, 4, 6, 7, 12, 15)

# How much a difference in hue counts, compared to one in lightness
CHROMA = 2
# How much the contrast between the colors of a pattern counts
CONTRAST = 0.1


def rgbi(color):
    """Red, green and blue (0-255) of one of the 16 colors"""
    if color == 8:
        return 0, 0, 0    # intensity alone is black
    return tuple(((color >> bit & 1) << 1 | color >> 3) * 0x55 for bit in (2, 1, 0))


def to_lab(rgb):
    l, a, b = to_oklab([to_linear(v) for v in rgb])
    return l, CHROMA * a, CHROMA * b


def arrange(counts):
    """Spread colors over the 4x2 dots of a pattern, given how many dots each
    one gets. The result is a tuple of 8 indexes of counts."""
    def clumps(cells):
        # like colors that are close to each other, on a screen full of patterns
        total = 0
        for (i, a), (j, b) in itertools.combinations(enumerate(cells), 2):
            if a == b:
                dx = min((i - j) % 4, (j - i) % 4)
                dy = 2 * (i // 4 != j // 4)    # a row is two lines
                total += 1 / (dx * dx + dy * dy) ** 1.5 * (2 if dx == 2 or dy else 1)
        return total

    cells = [i for i, n in enumerate(counts) for _ in range(n)]
    return min(sorted(set(itertools.permutations(cells))), key=clumps)


def make_patterns():
    """All mixtures of up to three colors: (pattern, color, contrast)"""
    linear = [tuple(to_linear(v) for v in rgbi(c)) for c in PALETTE]
    lab = [to_lab(rgbi(c)) for c in PALETTE]
    arranged = {}
    patterns = []
    for number in 1, 2, 3:
        for colors in itertools.combinations(range(8), number):
            for counts in itertools.product(range(1, 9), repeat=number):
                if sum(counts) != 8:
                    continue
                if counts not in arranged:
                    arranged[counts] = arrange(counts)
                dots = [colors[i] for i in arranged[counts]]
                l, a, b = to_oklab([sum(linear[d][c] for d in dots) / 8 for c in range(3)])
                mean = [sum(lab[d][c] for d in dots) / 8 for c in range(3)]
                contrast = sum(distance(lab[d], mean) for d in dots) / 8
                # planes 0, 1 and 2 of the even row, then of the odd row
                pattern = bytes(sum((dots[row + x] >> plane & 1) * (0x88 >> x) for x in range(4))
                                for row in (0, 4) for plane in range(3))
                patterns.append((pattern, (l, CHROMA * a, CHROMA * b), CONTRAST * contrast))
    return patterns


def colors_of(playpal):
    return [tuple(playpal[3 * i:3 * i + 3]) for i in range(256)]


class PatternFinder:
    def __init__(self):
        self.patterns = make_patterns()
        self.found = {}

    def find(self, rgb):
        if rgb not in self.found:
            self.found[rgb] = best_pair(to_lab(rgb), self.patterns)
        return self.found[rgb]


def make_colormap(data, doom, finder):
    out = bytearray()
    for level in range(0, 33, 2):
        patterns = [finder.find(doom[c]) for c in data[level * 256:level * 256 + 256]]
        for i in range(6):
            out += bytes(p[i] for p in patterns)
    return bytes(out)


def make_playpal(playpal):
    """Doom's palettes are the normal palette faded to a color. Get the amount
    and the color from black and white, then do the same with the 8 colors.

    The fades for little damage, for items and for the radiation suit are too
    weak to change any of the 16 colors. Little damage gets the first fade that
    shows, the others get another gray and white."""
    doom = colors_of(playpal)
    black, white = doom.index(min(doom, key=sum)), doom.index(max(doom, key=sum))
    lab = {c: to_lab(rgbi(c)) for c in range(16) if c != 8}
    out = bytearray(PALETTE)
    for p in range(1, 14):
        pal = colors_of(playpal[p * 768:p * 768 + 768])
        # keep black: it's also the border, and the dots between other colors
        out.append(0)
        for color in PALETTE[1:]:
            rgb = [lo + v * (hi - lo) / 255
                   for v, lo, hi in zip(rgbi(color), pal[black], pal[white])]
            want = to_lab(rgb)
            out.append(min(lab, key=lambda c: distance(want, lab[c])))
    out[1 * 8:3 * 8] = out[3 * 8:4 * 8] * 2
    for p in range(9, 14):
        tint = {7: 2, 15: 10} if p == 13 else {7: 6, 15: 14}
        out[p * 8:p * 8 + 8] = bytes(tint.get(c, c) for c in PALETTE)
    return bytes(out)


# How much the dots of a picture should be like the color itself. It makes the map
# less noisy, but it's bad for the gray of the status bar.
LIKENESS = {'WIMAP0': 1}


def convert_raw(data, width, doom, likeness):
    """Error diffusion (Sierra Lite, serpentine) to 8 colors, with two dots per
    pixel. A row is two lines high, so most of the error goes to the side."""
    linear = [tuple(to_linear(v) for v in rgbi(c)) for c in PALETTE]
    target = [[v ** 0.5 for v in rgb] for rgb in linear]
    doom_linear = [tuple(to_linear(v) for v in rgb) for rgb in doom]
    target_lab = [to_lab(rgbi(c)) for c in PALETTE]
    unlike = [[likeness * distance(to_lab(rgb), t) for t in target_lab] for rgb in doom]
    dots = width * 2
    out = bytearray()
    error = [[0.0] * 3 for _ in range(dots + 2)]
    for y in range(len(data) // width):
        below = [[0.0] * 3 for _ in range(dots + 2)]
        step = 1 if y % 2 == 0 else -1
        row = [0] * dots
        for x in range(dots)[::step]:
            want = [max(0.0, min(1.0, c + 0.9 * e))
                    for c, e in zip(doom_linear[data[y * width + x // 2]], error[x + 1])]
            root = [c ** 0.5 for c in want]
            other = unlike[data[y * width + x // 2]]
            i = min(range(8), key=lambda n: other[n] + 3 * (root[0] - target[n][0]) ** 2
                    + 6 * (root[1] - target[n][1]) ** 2 + (root[2] - target[n][2]) ** 2)
            row[x] = i
            for c in range(3):
                e = want[c] - linear[i][c]
                error[x + 1 + step][c] += e / 2
                below[x + 1][c] += e / 4
                below[x + 1 - step][c] += e / 4
        for plane in range(3):
            for x in range(0, dots, 8):
                out.append(sum((row[x + i] >> plane & 1) << (7 - i) for i in range(8)))
        error = below
    return bytes(out)


def convert(lumps):
    named = dict(lumps)
    doom = colors_of(named['PLAYPAL'])
    finder = PatternFinder()
    out = []
    for name, data in lumps:
        if name == 'COLORMAP':
            data = make_colormap(data, doom, finder)
        elif name == 'PLAYPAL':
            data = make_playpal(data)
        elif name.startswith('PLAYPAL'):
            data = make_colormap(named['COLORMAP'], colors_of(data), finder)
        elif name in RAW:
            data = convert_raw(data, RAW[name], doom, LIKENESS.get(name, 0))
        out.append((name, data))
    return out


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    write_wad(sys.argv[2], convert(read_wad(sys.argv[1])))


if __name__ == '__main__':
    main()
