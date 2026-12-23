"""Pixel art of chapter four's original creatures (old harbour, clock district, misty woods).

From the repository root:

    python3 adventure/tools/art_gen/chapter4.py              # all 10 forms, overview and
silhouettes
    python3 adventure/tools/art_gen/chapter4.py lanternwisp  # a single one

Parts, rendering, poses and output come from creatures.py and render.py. This file only describes
10 new forms, which are added to creatures.SPECIES and passed to build_species and write_species,
as in chapter3.py.

The overview goes to docs/art/chapter4_creatures.png and silhouette sizes into
data/battle_sprite_silhouettes.json. Frame counts and durations follow an existing creature of
similar build (rig); every picture is generated and never reads or traces existing art.
"""
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import creatures  # noqa: E402
from creatures import E, mirror_pair, eyes, eyes_on, quad_legs  # noqa: E402
from render import euler, transform  # noqa: E402

SHEET = creatures.ROOT / 'docs/art/chapter4_creatures.png'
CREDITS = '本形态为项目原创，由 adventure/tools/art_gen/chapter4.py 程序化生成（帧数与时长参照 {rig} 的 AnimData）。\n'


def ring(c, r, n, size, pal, group, y_off=0.0, phase=0.0, mat='shade'):
    """Places small parts in a ring around the vertical axis (ribs of a lantern, teeth of a gear)."""
    out = []
    for k in range(n):
        a = 2 * math.pi * k / n + phase
        out.append(E((c[0] + r * math.sin(a), c[1] + y_off, c[2] + r * math.cos(a)), size, pal,
                     group, rot=(0, math.degrees(a), 0), mat=mat))
    return out


def flame(c, s, p, pal_out='flame', pal_in='flamecore', group='flame'):
    """A small flame with an outer part and a core, swaying slightly; its material glows and
    ignores the light.
    """
    lean = 8 * p.sway
    f = [E((c[0], c[1] + s * 0.6, c[2]), (s * 0.55, s * 1.05, s * 0.5), pal_out, group, mat='glow'),
         E((c[0], c[1] + s * 0.45, c[2] + 0.1), (s * 0.3, s * 0.6, s * 0.3), pal_in, group,
           mat='glow')]
    transform(f, R=euler(0, 0, lean), pivot=c)
    return f


# ---------------------------------------------------------------- lantern spirit and evolution


def _paper_lantern(h, rx, ry, ribs, p, cap=2.2):
    """Upright oval paper lantern: a round body with bamboo ribs and dark wooden caps above and
    below.
    """
    parts = [E((0, h, 0), (rx, ry, rx), 'paper', 'body'),
             E((0, h + ry + 0.1, 0), (cap, 0.5, cap), 'cap', 'cap'),
             E((0, h - ry - 0.1, 0), (cap * 0.92, 0.55, cap * 0.92), 'cap', 'cap')]
    for k in range(1, ribs + 1):
        dy = ry * (2 * k / (ribs + 1) - 1)
        rr = rx * math.sqrt(max(0.0, 1 - (dy / ry) ** 2)) + 0.12
        parts += ring((0, h + dy, 0), rr, 24, (0.3, 0.5, 1.1), 'rib', 'rib', mat='flat')
    return parts


def _glow_face(h, z, w, hgt, eye_dx, eye_s, p):
    """The warm glow through the paper is the face, and two small flames are the eyes, which
    shrink when blinking.
    """
    parts = [E((0, h + 0.8, z), (w, hgt, 0.9), 'glowface', 'face', mat='glow')]
    k = max(0.3, p.blink)
    for sx in (1, -1):
        # Flame-shaped eyes: a deep orange outer flame on the bright yellow glow, or they would
        # not read as eyes.
        eye = [E((sx * eye_dx, h + 0.9, z + 0.75), (eye_s * 0.5, eye_s * 0.9 * k, 0.3), 'flame',
                 'eye', mat='flat'),
               E((sx * eye_dx, h + 0.9 + eye_s * 0.7 * k, z + 0.75),
                 (eye_s * 0.2, eye_s * 0.35 * k, 0.3), 'flame', 'eye', mat='flat')]
        transform(eye, R=euler(0, 0, 10 * p.sway), pivot=(sx * eye_dx, h + 0.9, z))
        parts += eye
    return parts


def lanternwisp(p):
    """A floating oval paper lantern with bamboo ribs, dark wooden caps, a handle on top and a red
    tassel below. The glow through the paper is its face, and two small flames are its eyes.
    """
    h = 9.0 + p.bob
    parts = _paper_lantern(h, 3.6, 4.8, 3, p, cap=1.8)
    # handle: a thin bow of bamboo
    for k in range(9):
        a = math.pi * k / 8
        parts.append(E((1.5 * math.cos(a), h + 5.1 + 1.9 * math.sin(a), 0), (0.36, 0.36, 0.36),
                       'handle', 'handle', mat='flat'))
    # an old patch on the front
    parts.append(E((2.0, h - 2.8, 2.9), (0.8, 0.7, 0.3), 'patch', 'patch', mat='flat',
                   rot=(0, 30, 12)))
    parts += _glow_face(h, 3.1, 2.7, 2.3, 1.25, 1.5, p)
    # tassel: a string and a tuft that swing along
    tassel = [E((0, h - 6.2, 0), (0.25, 1.2, 0.25), 'tassel', 'tassel'),
              E((0, h - 8.0, 0), (0.85, 1.3, 0.85), 'tassel', 'tassel'),
              E((0, h - 7.0, 0), (0.55, 0.35, 0.55), 'cap', 'tassel')]
    transform(tassel, R=euler(10 * p.sway, 0, 14 * p.sway), pivot=(0, h - 5.2, 0))
    parts += tassel
    transform(parts, scale=(1.4, 1.4, 1.4))
    return parts


def lanternshade(p):
    """Evolved into a six-sided palace lantern: the same red paper and glowing face in a golden
    frame, with a small curved roof, tassels at the corners, and two paper-sleeve hands holding
    its own light.
    """
    h = 12.0 + p.bob
    parts = _paper_lantern(h, 4.6, 5.0, 3, p, cap=4.4)
    parts += [
        # small roof with a bead
        E((0, h + 6.6, 0), (4.6, 1.3, 4.6), 'roof', 'roof'),
        E((0, h + 8.3, 0), (0.9, 0.9, 0.9), 'gold', 'roof', mat='glow'),
    ]
    # six golden posts
    parts += ring((0, h, 0), 4.9, 6, (0.42, 5.0, 0.42), 'gold', 'post', phase=math.pi / 6)
    # raised hooks at the corners of the roof, with tassels
    for k in range(4):
        a = 2 * math.pi * k / 4 + math.pi / 4
        x, z = 5.4 * math.sin(a), 5.4 * math.cos(a)
        parts.append(E((x, h + 6.2, z), (0.7, 0.45, 0.7), 'gold', 'eave'))
        tassel = [E((x, h + 3.8, z), (0.22, 1.8, 0.22), 'tassel', 'tassel%d' % k),
                  E((x, h + 1.4, z), (0.6, 1.0, 0.6), 'tassel', 'tassel%d' % k)]
        transform(tassel, R=euler(8 * p.sway, 0, 10 * p.sway), pivot=(x, h + 6.0, z))
        parts += tassel
    parts += _glow_face(h, 4.2, 3.0, 2.7, 1.45, 1.7, p)
    parts.append(E((0, h - 1.9, 4.7), (0.7, 0.4, 0.3), 'gold', 'mouth', mat='glow'))
    # paper-sleeve hands beside the frame
    for sx in (1, -1):
        sleeve = [E((sx * 6.0, h - 1.0, 1.0), (1.8, 0.9, 1.0), 'paper2', 'sleeve',
                    rot=(0, 0, -sx * 25)),
                  E((sx * 7.4, h - 2.0, 1.4), (0.7, 0.7, 0.7), 'glowface', 'hand', mat='glow')]
        transform(sleeve, R=euler(0, 0, sx * (10 * p.sway + 0.3 * p.flap)),
                  pivot=(sx * 4.8, h - 0.6, 1.0))
        parts += sleeve
    return parts


# ---------------------------------------------------------------- old umbrella


def umbrellow(p):
    """An old oil-paper umbrella hopping on one leg: patched, with a broken rib sticking out, one
    large eye in the middle and a tongue below the rim.
    """
    up = p.bob * 0.8 + max(0, p.swing) * p.lift * 0.6
    top = 13.0 + up
    parts = [
        # canopy: a flattened dome with a ring of pleats in alternating colours
        E((0, top, 0), (7.6, 3.0, 7.6), 'canopy', 'canopy'),
        E((0, top + 2.6, 0), (1.0, 1.2, 1.0), 'wood', 'tip'),
    ]
    for k in range(8):
        a = 2 * math.pi * k / 8
        x, z = 6.6 * math.sin(a), 6.6 * math.cos(a)
        parts.append(E((x, top - 1.4, z), (2.6, 1.0, 2.0), ('canopy', 'canopy2')[k % 2],
                       'pleat%d' % k, rot=(0, math.degrees(a), 0)))
        parts.append(E((7.8 * math.sin(a), top - 2.2, 7.8 * math.cos(a)), (0.35, 0.35, 0.35),
                       'wood', 'ribtip'))
    # broken rib
    parts.append(E((-7.0, top - 0.4, -3.4), (0.3, 0.3, 2.6), 'wood', 'broken', rot=(-30, -60, 25)))
    # patches
    parts.append(E((4.0, top + 1.2, -3.6), (1.6, 0.4, 1.3), 'patch', 'patch', rot=(0, 35, -15),
                   mat='flat'))
    parts.append(E((-3.4, top + 1.6, 3.0), (1.2, 0.4, 1.0), 'patch2', 'patch', rot=(0, -20, 15),
                   mat='flat'))
    # the large eye in front, and the tongue
    parts += [E((0, top + 0.2, 7.0), (1.9, 1.7 * max(0.18, p.blink), 0.6), 'eyewhite', 'eye',
                mat='flat' if p.blink < 0.5 else 'shade'),
              E((0, top + 0.1, 7.5), (0.9, 1.0 * max(0.18, p.blink), 0.3), 'eye', 'pupil',
                mat='eye' if p.blink > 0.5 else 'flat')]
    tongue = [E((0, top - 3.6, 7.0), (1.0, 1.6, 0.4), 'tongue', 'tongue', rot=(20, 0, 0))]
    transform(tongue, R=euler(0, 0, 10 * p.sway), pivot=(0, top - 2.4, 7.0))
    parts += tongue
    # the handle is the leg: a bamboo stick with a foot like a wooden sandal
    parts += [E((0, (top - 2.6) / 2 + 1.4, 0), (0.6, (top - 2.6) / 2, 0.6), 'wood', 'leg'),
              E((0, 1.0 + max(0, p.swing) * p.lift * 0.6, 0.6), (1.5, 0.7, 2.2), 'geta', 'foot'),
              E((0, 3.6, 0), (0.8, 0.5, 0.8), 'cord', 'leg')]
    return parts


# ---------------------------------------------------------------- pendulum cat and evolution


def _pendulum(base, length, bob_r, p, pal_rod='brass', pal_bob='brass2', gear=False):
    """Pendulum tail: a thin rod with a weight, swinging with phase, faster while walking."""
    swing = 32 * math.sin(2 * math.pi * p.phase) + 10 * p.sway
    x, y, z = base
    rod = [E((x, y - length / 2, z), (0.35, length / 2, 0.35), pal_rod, 'rod'),
           E((x, y - length, z), (bob_r, bob_r, bob_r * 0.45), pal_bob, 'bob')]
    if gear:
        rod += ring((x, y - length, z), bob_r * 1.05, 8, (0.45, 0.45, 0.4), pal_bob, 'cog')
        rod.append(E((x, y - length, z + bob_r * 0.42), (bob_r * 0.45, bob_r * 0.45, 0.2), 'dial',
                     'bob', mat='flat'))
    transform(rod, R=euler(0, 0, swing), pivot=base)
    return rod


def _dial(c, r, pal='dial', hands='hand'):
    """Small clock face for forehead or chest: dial and two hands."""
    x, y, z = c
    return [E(c, (r, r, 0.3), pal, 'dial', mat='flat'),
            E((x, y + r * 0.35, z + 0.15), (0.18, r * 0.42, 0.15), hands, 'hands', mat='flat'),
            E((x + r * 0.28, y + 0.05, z + 0.15), (r * 0.36, 0.16, 0.15), hands, 'hands',
              mat='flat', rot=(0, 0, 15))]


def pendulyn(p):
    """Grey-blue kitten with a small clock face on its forehead and a brass pendulum as a tail
    that swings with every step.
    """
    body_c, body_r = (0, 5.6, -0.6), (3.2, 3.0, 4.8)
    head_c, head_r = (0, 9.0, 4.0), (3.3, 3.0, 2.9)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 4.8, 1.6), (2.4, 2.4, 2.6), 'cream', 'belly'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 8.0, 6.4), (1.6, 1.1, 0.9), 'cream', 'muzzle'),
        E((0, 8.5, 7.1), (0.4, 0.3, 0.3), 'nose', 'nose'),
        *eyes_on(head_c, head_r, 30, 8, (0.75, 0.95, 0.45), p),
        *mirror_pair(2.1, (11.8, 3.6), (1.0, 1.6, 0.6), 'fur', 'ear', rot=(0, 0, -18)),
        *mirror_pair(2.1, (11.6, 3.85), (0.55, 1.0, 0.3), 'pink', 'ear', rot=(0, 0, -18),
                     mat='flat'),
        # whiskers
        *mirror_pair(2.2, (8.0, 6.6), (1.4, 0.1, 0.1), 'cream', 'whisker', mat='flat',
                     rot=(0, 0, 8)),
        # collar with a bell
        E((0, 7.2, 3.0), (2.6, 0.55, 2.2), 'collar', 'collar'),
        E((0, 6.5, 4.9), (0.7, 0.7, 0.7), 'brass', 'bell'),
        *_dial((0, 10.6, 6.6), 0.9),
        *quad_legs(1.8, 2.4, -3.4, 1.6, (1.0, 1.6, 1.0), 'fur', p, stride=1.0),
    ]
    # the tail rises first and the pendulum hangs from its tip, so a side view shows it swinging
    # behind the back
    parts += [E((0, 8.4, -5.0), (0.8, 2.2, 0.8), 'fur', 'tail', rot=(-25, 0, 0)),
              E((0, 11.0, -6.0), (0.9, 0.9, 0.9), 'brass2', 'tail')]
    parts += _pendulum((0, 11.4, -6.6), 4.6, 1.5, p)
    transform(parts, scale=(1.15, 1.15, 1.15))
    return parts


def horolynx(p):
    """Evolved into a large lynx: tufted ears, a mane like a gear, a clock on its chest, and a
    gear at the end of the pendulum.
    """
    body_c, body_r = (0, 8.6, -1.0), (4.4, 4.2, 7.0)
    head_c, head_r = (0, 13.2, 6.2), (4.0, 3.6, 3.4)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 7.4, 2.4), (3.2, 3.2, 3.4), 'cream', 'belly'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 12.0, 9.0), (2.0, 1.4, 1.1), 'cream', 'muzzle'),
        E((0, 12.6, 9.9), (0.5, 0.35, 0.35), 'nose', 'nose'),
        *eyes_on(head_c, head_r, 30, 10, (0.85, 1.0, 0.5), p),
        *mirror_pair(2.6, (16.8, 5.6), (1.2, 2.0, 0.7), 'fur', 'ear', rot=(0, 0, -15)),
        *mirror_pair(2.9, (19.4, 5.6), (0.35, 1.2, 0.3), 'furdark', 'tuft', rot=(0, 0, -25)),
        *mirror_pair(2.6, (16.6, 5.9), (0.6, 1.2, 0.3), 'pink', 'ear', rot=(0, 0, -15), mat='flat'),
        *_dial((0, 9.8, 5.6), 1.6),
        *quad_legs(2.8, 4.2, -5.6, 2.6, (1.5, 2.6, 1.5), 'fur', p, stride=1.4),
    ]
    # gear mane: a ring of brass teeth behind the neck
    for k in range(9):
        a = math.radians(-120 + 30 * k)
        parts.append(E((3.6 * math.sin(a), 12.0 + 2.6 * math.cos(a) * 0.4,
                        3.0 - 1.2 * abs(math.cos(a))), (0.9, 0.9, 0.9), ('brass', 'brass2')[k % 2],
                       'mane'))
    # two dark stripes on the back
    for z in (0.0, -3.0):
        parts.append(E((0, 12.6, z), (2.6, 0.35, 0.6), 'furdark', 'stripe', mat='flat'))
    parts += [E((0, 12.0, -8.0), (1.1, 3.0, 1.1), 'fur', 'tail', rot=(-25, 0, 0)),
              E((0, 15.4, -9.4), (1.1, 1.1, 1.1), 'brass2', 'tail')]
    parts += _pendulum((0, 15.8, -10.0), 6.4, 2.2, p, gear=True)
    transform(parts, scale=(1.08, 1.08, 1.08))
    return parts


# ---------------------------------------------------------------- mirror moth and evolution


def _shard_wing(sx, base, shards, p, pals, group, crack='crack'):
    """A wing made of broken mirrors: flat ellipses with a dark crack between them."""
    wing = []
    for k, (dx, dy, dz, w, hgt, ang) in enumerate(shards):
        wing.append(E((base[0] + sx * dx, base[1] + dy, base[2] + dz), (w, hgt, 0.25),
                      pals[k % len(pals)], group, rot=(0, 0, sx * ang), mat='flat'))
        wing.append(E((base[0] + sx * (dx + w * 0.55), base[1] + dy, base[2] + dz - 0.1),
                      (0.12, hgt * 0.9, 0.3), crack, group, rot=(0, 0, sx * ang), mat='flat'))
    transform(wing, R=euler(0, sx * 15, sx * (20 + p.flap)), pivot=(sx * 1.0, base[1], base[2]))
    return wing


def mirrormoth(p):
    """Fluffy grey-white moth with feathered antennae and wings of broken mirror pieces that
    reflect the sky.
    """
    h = 9.0 + p.bob
    parts = [
        E((0, h, -1.0), (1.8, 1.8, 3.6), 'fuzz', 'body'),
        E((0, h + 0.4, 2.4), (2.0, 1.9, 1.8), 'fuzz', 'head'),
        E((0, h + 0.2, 1.2), (2.4, 1.5, 1.2), 'fuzz2', 'collar'),
        *eyes(0.95, h + 0.6, 3.9, (0.7, 0.8, 0.4), p),
        E((0, h - 0.8, -4.2), (1.2, 1.0, 1.4), 'fuzz2', 'body'),
    ]
    for sx in (1, -1):
        ant = [E((sx * 0.9, h + 3.0, 3.2), (0.18, 1.6, 0.18), 'fuzz2', 'ant',
                 rot=(20, 0, -sx * 20)),
               E((sx * 1.4, h + 4.4, 3.6), (0.7, 1.0, 0.2), 'fuzz2', 'ant', rot=(20, 0, -sx * 20),
                 mat='flat')]
        parts += ant
        parts += _shard_wing(sx, (2.0, h + 1.2, 0.0),
                             [(2.0, 1.6, 0.0, 1.7, 1.9, 15), (4.4, 2.6, -0.2, 1.6, 1.6, 35),
                              (3.0, -1.2, -0.4, 1.6, 1.3, -20), (5.6, 0.2, -0.3, 1.2, 1.4, 5)], p,
                             ('mirror', 'mirror2', 'sky'), 'wing%d' % sx)
    transform(parts, scale=(1.35, 1.35, 1.35))
    return parts


def kaleidomoth(p):
    """Evolved mirror moth: the pieces are now prisms in three colours, overlapping and flashing
    when it turns.
    """
    h = 12.0 + p.bob
    parts = [
        E((0, h, -1.4), (2.4, 2.4, 4.6), 'fuzz', 'body'),
        E((0, h + 0.6, 3.0), (2.6, 2.4, 2.2), 'fuzz', 'head'),
        E((0, h + 0.2, 1.4), (3.2, 2.0, 1.6), 'fuzz2', 'collar'),
        *eyes(1.2, h + 0.9, 4.9, (0.85, 1.0, 0.45), p),
        E((0, h - 1.0, -5.6), (1.6, 1.3, 1.8), 'fuzz2', 'body'),
        # a prism on the forehead
        E((0, h + 2.6, 4.2), (0.8, 0.8, 0.5), 'gold', 'gem', mat='glow'),
    ]
    for sx in (1, -1):
        parts += [E((sx * 1.1, h + 4.0, 3.8), (0.2, 2.0, 0.2), 'fuzz2', 'ant',
                    rot=(20, 0, -sx * 22)),
                  E((sx * 1.8, h + 5.8, 4.2), (0.9, 1.3, 0.2), 'fuzz2', 'ant',
                    rot=(20, 0, -sx * 22), mat='flat')]
        parts += _shard_wing(sx, (2.4, h + 1.6, 0.0),
                             [(2.4, 2.2, 0.0, 2.0, 2.4, 15), (5.4, 3.6, -0.2, 2.0, 2.0, 35),
                              (8.0, 2.0, -0.3, 1.5, 1.8, 50), (3.6, -1.6, -0.4, 2.0, 1.6, -20),
                              (6.6, -0.8, -0.4, 1.6, 1.4, -5), (4.6, 0.8, 0.1, 1.2, 1.2, 10)], p,
                             ('prism1', 'prism2', 'prism3', 'mirror'), 'wing%d' % sx)
    transform(parts, scale=(1.2, 1.2, 1.2))
    return parts


# ---------------------------------------------------------------- mist fox


def hazefox(p):
    """Slender pale violet fox whose face is covered by lasting mist with two faint lights; the
    tip of its tail dissolves into mist.
    """
    body_c, body_r = (0, 6.0, -0.8), (2.8, 2.8, 5.2)
    head_c, head_r = (0, 9.4, 4.4), (2.6, 2.4, 2.6)
    parts = [
        E(body_c, body_r, 'fur', 'body'),
        E((0, 5.2, 1.6), (2.0, 2.2, 2.4), 'chest', 'chest'),
        E(head_c, head_r, 'fur', 'head'),
        E((0, 8.6, 6.8), (1.0, 0.9, 1.6), 'fur', 'snout'),
        *mirror_pair(1.7, (12.4, 3.6), (0.9, 2.0, 0.6), 'fur', 'ear', rot=(0, 0, -14)),
        *mirror_pair(1.7, (12.2, 3.85), (0.5, 1.3, 0.3), 'inner', 'ear', rot=(0, 0, -14),
                     mat='flat'),
        # mist mask: a translucent layer over the whole face with two lights in it
        E((0, 9.2, 6.0), (2.6, 2.3, 1.5), 'mist', 'mask', alpha=200),
        *eyes(0.95, 9.6, 7.3, (0.4, 0.45, 0.2), p, pal='glint'),
        *quad_legs(1.5, 2.6, -3.6, 1.6, (0.8, 1.6, 0.8), 'paw', p, stride=1.2),
    ]
    # bushy tail ending in three puffs of mist
    sway = 12 * p.sway
    tail = [E((0, 8.0, -6.6), (1.6, 1.8, 2.8), 'fur', 'tail', rot=(40, 0, 0)),
            E((0, 10.4, -8.4), (1.8, 1.8, 2.0), 'chest', 'tail', rot=(40, 0, 0))]
    for k, (dx, dy, dz, s) in enumerate(((0.0, 12.0, -9.4, 1.4), (1.0, 13.0, -8.4, 1.0),
                                         (-1.0, 13.2, -9.8, 0.9))):
        tail.append(E((dx, dy, dz), (s, s * 0.8, s), 'mist', 'puff%d' % k, alpha=190))
    transform(tail, R=euler(0, 0, sway), pivot=(0, 7.0, -5.0))
    parts += tail
    transform(parts, scale=(1.12, 1.12, 1.12))
    return parts


# ---------------------------------------------------------------- lantern carp


def paperkoi(p):
    """A paper carp lantern: red and white scales on bamboo ribs with a small light inside,
    glowing on the canal at night.
    """
    h = 7.0 + p.bob
    wag = 14 * math.sin(2 * math.pi * p.phase) + 6 * p.sway
    parts = [
        E((0, h, 0), (2.8, 2.9, 5.6), 'paper', 'body', mat='glow'),
        E((0, h - 0.3, 4.6), (2.2, 2.2, 2.0), 'paper', 'head', mat='glow'),
        E((0, h - 0.8, 6.4), (1.0, 0.7, 0.5), 'red', 'mouth'),
        *eyes(1.5, h + 0.6, 5.6, (0.6, 0.7, 0.4), p),
        # red paper scales
        E((0, h + 2.2, 1.0), (1.8, 0.8, 2.6), 'red', 'spot', mat='flat'),
        E((1.6, h + 0.8, -2.2), (1.2, 1.0, 1.6), 'red', 'spot', rot=(0, 20, 0), mat='flat'),
        E((-1.8, h + 0.2, 1.8), (1.0, 1.0, 1.4), 'red', 'spot', rot=(0, -20, 0), mat='flat'),
        # back fin
        E((0, h + 3.4, -0.8), (0.3, 1.4, 2.6), 'fin', 'fin', mat='flat'),
        # short tassel below the belly
        E((0, h - 3.6, 0.6), (0.3, 0.9, 0.3), 'red', 'tassel'),
    ]
    # bamboo ribs around the body
    for z, rr in ((2.6, 2.6), (0.0, 2.95), (-2.6, 2.5)):
        parts.append(E((0, h, z), (rr + 0.05, rr + 0.05, 0.25), 'rib', 'rib', mat='flat'))
    # side fins
    for sx in (1, -1):
        fin = [E((sx * 2.8, h - 1.2, 2.0), (1.6, 0.25, 1.1), 'fin', 'pfin', mat='flat',
                 rot=(0, sx * 20, sx * 20))]
        transform(fin, R=euler(0, 0, sx * 12 * math.sin(2 * math.pi * p.phase)),
                  pivot=(sx * 2.2, h - 1.0, 2.0))
        parts += fin
    # tail: a large fan swinging around its base
    tail = [E((0, h, -6.0), (1.0, 1.4, 1.2), 'paper', 'stalk', mat='glow'),
            E((0, h + 1.4, -8.2), (0.3, 2.2, 1.8), 'fin', 'tail', rot=(-25, 0, 0), mat='flat'),
            E((0, h - 1.4, -8.2), (0.3, 2.0, 1.8), 'red', 'tail', rot=(25, 0, 0), mat='flat')]
    transform(tail, R=euler(0, wag, 0), pivot=(0, h, -5.2))
    parts += tail
    transform(parts, scale=(1.1, 1.1, 1.1))
    return parts


# ---------------------------------------------------------------- the faceless one


def faceless(p):
    """A small figure in a cloak of mist, with a smooth and empty face in the hood and mist around
    its feet.
    """
    h = 7.0 + p.bob
    parts = [
        # cloak: wide below, narrow above
        E((0, h - 1.2, 0), (3.6, 3.4, 3.2), 'cloak', 'cloak'),
        E((0, h + 2.4, 0), (2.6, 2.6, 2.4), 'cloak', 'cloak'),
        # hood and the face inside
        E((0, h + 5.6, -0.2), (2.9, 2.9, 2.8), 'cloak2', 'hood'),
        E((0, h + 5.4, 1.4), (2.0, 2.2, 1.6), 'face', 'face'),
        E((0, h + 8.0, -1.4), (0.8, 1.2, 0.8), 'cloak2', 'hood', rot=(-35, 0, 0)),
        # a dull round clasp on the chest
        E((0, h + 1.8, 2.3), (0.6, 0.6, 0.3), 'clasp', 'clasp', mat='glow'),
    ]
    # small hands out of the sleeves
    for sx in (1, -1):
        arm = [E((sx * 2.8, h + 1.4, 0.6), (0.9, 1.6, 0.9), 'cloak2', 'sleeve',
                 rot=(0, 0, sx * 25)),
               E((sx * 3.4, h - 0.2, 1.2), (0.55, 0.55, 0.55), 'face', 'hand')]
        transform(arm, R=euler(10 * p.sway * sx, 0, 0), pivot=(sx * 2.4, h + 2.4, 0.4))
        parts += arm
    # mist at the feet
    for k, (x, z, s) in enumerate(((0, 0, 2.6), (2.2, 1.0, 1.6), (-2.2, -0.6, 1.7),
                                   (0.8, -2.2, 1.4))):
        parts.append(E((x, 1.4, z), (s, s * 0.55, s), 'mist', 'mist%d' % k, alpha=180))
    transform(parts, scale=(1.35, 1.35, 1.35))
    return parts


# ---------------------------------------------------------------- species table

CH4_SPECIES = {
    'lanternwisp': dict(build=lanternwisp, rig='misdreavus', pivot=9, length=10, kind='fly',
                        palette=dict(paper='#d9482e', cap='#2a1a1e', handle='#8a5a3a',
                                     patch='#e8c890', rib='#5a1810',
                                     glowface='#ffe27a', flame='#8a1e08', flamecore='#ff9a3a',
                                     tassel='#f0c040', eye='#2a1a20')),
    'lanternshade': dict(build=lanternshade, rig='haunter', pivot=12, length=10, kind='fly',
                         palette=dict(paper='#c8382a', paper2='#e88a5a', cap='#2a1a1e',
                                      rib='#5a1810', roof='#3a1a22',
                                      gold='#e8c050', glowface='#ffe27a', flame='#8a1e08',
                                      flamecore='#ff9a3a',
                                      tassel='#e8c050', eye='#2a1a20')),
    'umbrellow': dict(build=umbrellow, rig='hoppip', pivot=10, length=8, kind='hop',
                      palette=dict(canopy='#8a5ab0', canopy2='#6a8ac0', wood='#7a5a3a',
                                   patch='#d8c08a', patch2='#c86a5a',
                                   eyewhite='#f4efe2', eye='#2a1a30', tongue='#e86a7a',
                                   geta='#5a3a2a', cord='#c8342a')),
    'pendulyn': dict(build=pendulyn, rig='vulpix', pivot=7, length=14, kind='quad',
                     palette=dict(fur='#7e8ab0', cream='#ece2cc', nose='#d27a8a', pink='#f0b0b8',
                                  collar='#3a4a7a',
                                  brass='#d8b04a', brass2='#b88a2e', dial='#f8f4e6', hand='#2a2a36',
                                  eye='#f0c048')),
    'horolynx': dict(build=horolynx, rig='espeon', pivot=11, length=18, kind='quad',
                     palette=dict(fur='#6a76a0', furdark='#3e4670', cream='#e8dcc4', nose='#c86a7a',
                                  pink='#e8a4ae',
                                  brass='#e0b84a', brass2='#b8902e', dial='#faf6ea', hand='#22222e',
                                  eye='#ffcc48')),
    'mirrormoth': dict(build=mirrormoth, rig='butterfree', pivot=9, length=8, kind='fly',
                       palette=dict(fuzz='#d8d4dc', fuzz2='#a8a2b4', mirror='#c8dceb',
                                    mirror2='#9ab8d0', sky='#e8f2fa',
                                    crack='#3a3a4a', eye='#3a2a5a')),
    'kaleidomoth': dict(build=kaleidomoth, rig='venomoth', pivot=12, length=10, kind='fly',
                        palette=dict(fuzz='#e0d8e8', fuzz2='#a89ac0', prism1='#f0a0c8',
                                     prism2='#8ad8e8', prism3='#f2d878',
                                     mirror='#d8e6f2', crack='#3a3048', gold='#f6d870',
                                     eye='#3a2a5a')),
    'hazefox': dict(build=hazefox, rig='vulpix', pivot=7, length=14, kind='quad',
                    palette=dict(fur='#b8a8d0', chest='#ece6f4', inner='#d8a8c8', paw='#8a7aa8',
                                 mist='#f2f4f8',
                                 glint='#a8f0ff')),
    'paperkoi': dict(build=paperkoi, rig='goldeen', pivot=7, length=12, kind='fly',
                     palette=dict(paper='#fbf2e2', red='#e04a3a', fin='#f6c8b0', rib='#b08a5a',
                                  eye='#2a1a20')),
    'faceless': dict(build=faceless, rig='mew', pivot=8, length=8, kind='fly',
                     palette=dict(cloak='#8a90a0', cloak2='#6a7080', face='#f2efe8',
                                  clasp='#c8d8f0', mist='#e8ecf2')),
}


def write_species(key, anims):
    creatures.write_species(key, anims)
    (creatures.ASSETS / key / 'credits.txt').write_text(CREDITS.format(rig=CH4_SPECIES[key]['rig']))


def main(keys):
    creatures.SPECIES.update(CH4_SPECIES)
    built = {}
    for key in keys:
        if key not in CH4_SPECIES:
            raise SystemExit('unknown chapter 4 form: %s' % key)
        anims = creatures.build_species(key)
        write_species(key, anims)
        built[key] = anims
        print(key, {n: (a['fw'], a['fh'], len(a['rows'][0])) for n, a in anims.items()},
              'silhouette', creatures.silhouette(anims))
    creatures.record_silhouettes({k: creatures.silhouette(a) for k, a in built.items()})
    if set(keys) == set(CH4_SPECIES):
        SHEET.parent.mkdir(parents=True, exist_ok=True)
        creatures.contact_sheet(built).convert('RGB').save(SHEET, optimize=True)
        print('contact sheet', SHEET.relative_to(creatures.ROOT))
    return built


if __name__ == '__main__':
    main(sys.argv[1:] or list(CH4_SPECIES))
