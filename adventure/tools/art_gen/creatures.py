"""Pixel art of chapter one's original creatures (maple wood and orchard slope).

From the repository root:

    python3 adventure/tools/art_gen/creatures.py            # all 14 forms and the overview
    python3 adventure/tools/art_gen/creatures.py mapleling  # a single one

Writes SpriteCollab folders assets/pokemon/<key>/ ({Idle,Walk,Attack,Pain,HitGround}-Anim.png,
AnimData.xml, credits.txt) and the overview docs/art/chapter1_creatures.png at 3x. Frame counts
and durations follow an existing creature of similar build (RIG); every picture is generated from
the parts below and never reads or traces existing art.
"""
import math
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass, replace
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
from render import Part, euler, transform, lowest, ramp, render, crop_frames, sheet  # noqa: E402

ROOT = Path(__file__).resolve().parents[3]
ASSETS = ROOT / 'assets/pokemon'
SHEET = ROOT / 'docs/art/chapter1_creatures.png'
ANIMS = ('Walk', 'Attack', 'Idle', 'Pain', 'HitGround')
# Directions 0-4 (down, down-right, right, up-right, up) are rendered; 5-7 mirror 3, 2 and 1.
MIRROR = {5: 3, 6: 2, 7: 1}


@dataclass(frozen=True)
class Pose:
    phase: float = 0.0  # progress of a looping animation, 0..1
    swing: float = 0.0  # legs forward and back, -1..1 (diagonal legs are opposite)
    lift: float = 0.0  # how high the legs are lifted
    bob: float = 0.0  # whole body up and down
    flap: float = 0.0  # opening of the wings in degrees
    lunge: float = 0.0  # lunge as a share of the body length
    pitch: float = 0.0  # lean in degrees (positive: head down, pouncing)
    roll: float = 0.0  # fallen to the side, in degrees
    blink: float = 1.0  # how far the eyes are open
    squash: float = 1.0  # vertical squash
    sway: float = 0.0  # swing of tail and ears, -1..1


def E(c, r, pal, group, rot=(0, 0, 0), mat='shade', alpha=255):
    return Part(c, r, pal, group, rot, mat, alpha)


def mirror_pair(x, *args, **kw):
    """A mirrored pair of parts: x is given for the positive side, and the y and z parts of rot
    are negated on the other one.
    """
    c, r, pal, group = args[0], args[1], args[2], args[3]
    rot = kw.pop('rot', (0, 0, 0))
    out = []
    for s in (1, -1):
        cc = (s * x, c[0], c[1])
        out.append(E(cc, r, pal, group, rot=(rot[0], s * rot[1], s * rot[2]), **kw))
    return out


def eyes(x, y, z, r, p, pal='eye'):
    rr = (r[0], r[1] * max(0.18, p.blink), r[2])
    return mirror_pair(x, (y, z), rr, pal, 'eyes', mat='eye' if p.blink > 0.5 else 'flat')


def eyes_on(head_c, head_r, yaw, rise, size, p, pal='eye', sink=0.35):
    """Puts a pair of eyes on the surface of the head. yaw: angle from straight ahead; rise: angle
    upwards, in degrees.
    """
    a, b = math.radians(yaw), math.radians(rise)
    d = (math.sin(a) * math.cos(b), math.sin(b), math.cos(a) * math.cos(b))
    k = 1 / math.sqrt(sum((d[i] / head_r[i]) ** 2 for i in range(3)))
    x, y, z = (head_c[i] + d[i] * (k - sink) for i in range(3))
    return eyes(x, y, z, size, p, pal)


def quad_legs(x, zf, zb, y, r, pal, p, stride=1.6, group='leg'):
    """Four legs: front left moves with back right, front right with back left."""
    out = []
    for sx, z, phase in ((1, zf, 1), (-1, zf, -1), (1, zb, -1), (-1, zb, 1)):
        s = p.swing * phase
        out.append(E((sx * x, y + max(0, s) * p.lift, z + s * stride), r, pal, group))
    return out


def biped_legs(x, y, z, r, pal, p, stride=0.9, foot=None):
    out = []
    for sx, phase in ((1, 1), (-1, -1)):
        s = p.swing * phase
        out.append(E((sx * x, y + max(0, s) * p.lift, z + s * stride), r, pal, 'leg'))
        if foot:
            out.append(E((sx * x, foot[0] + max(0, s) * p.lift, z + foot[1] + s * stride), foot[2],
                         pal, 'leg'))
    return out


# ---------------------------------------------------------------- species / Every function
# returns a list of parts. meta: pivot (centre height of pitch and squash), length (the lunge is a
# share of it) and rig (the existing creature whose frame counts are used).


def mapleling(p):
    """Round-eared mouse whose tail is a pair of maple seeds that spin when it runs."""
    spin = p.phase * 360 * (2 if p.swing else 0.5) + p.sway * 20
    tail = [E((0, 7.5, -6.4), (0.8, 0.8, 2.4), 'fur', 'tail', rot=(-30, 0, 0)),
            E((0, 9.6, -8.6), (1.2, 1.2, 1.2), 'seed', 'seed')]
    for s in (1, -1):
        wing = [E((s * 2.6, 13.2, -9.2), (1.5, 4.4, 0.5), 'samara', 'samara', rot=(0, 0, -s * 28))]
        transform(wing, R=euler(0, spin, 0), pivot=(0, 9.6, -8.6))
        tail += wing
    ears = []
    for s in (1, -1):
        ear = [E((s * 4.0, 16.2, 3.2), (2.9, 2.9, 0.9), 'fur', 'ear', rot=(0, s * 18, 0)),
               E((s * 4.0, 16.2, 3.75), (1.9, 1.9, 0.5), 'pink', 'ear', rot=(0, s * 18, 0),
                 mat='flat')]
        transform(ear, R=euler(0, 0, -s * 6 * p.sway), pivot=(s * 2.5, 13.5, 3.2))
        ears += ear
    return [
        E((0, 6.2, -1.2), (4.8, 4.4, 5.8), 'fur', 'body'),
        E((0, 5.2, 1.2), (3.6, 3.2, 4.2), 'cream', 'body'),
        E((0, 11.2, 3.6), (5.0, 4.5, 4.4), 'fur', 'head'),
        E((0, 10.0, 7.2), (2.5, 1.8, 1.7), 'cream', 'head'),
        E((0, 10.6, 8.7), (0.9, 0.8, 0.7), 'nose', 'head', mat='flat'),
        *eyes_on((0, 11.2, 3.6), (5.0, 4.5, 4.4), 32, 10, (0.9, 1.4, 0.7), p),
        E((0.6, 15.6, 4.0), (1.4, 0.4, 2.4), 'leaf', 'sprout', rot=(-35, 25, 0)),
        E((2.9, 9.8, 6.6), (0.8, 0.6, 0.4), 'blush', 'head', mat='flat'),
        E((-2.9, 9.8, 6.6), (0.8, 0.6, 0.4), 'blush', 'head', mat='flat'),
        *ears, *tail,
        *quad_legs(2.6, 2.8, -4.0, 1.6, (1.5, 1.7, 1.7), 'furdark', p),
    ]


def pinecurl(p):
    """Hedgehog with pine-cone scales on its back that rolls into a cone when startled."""
    parts = [
        E((0, 5.6, -1.0), (6.2, 5.2, 7.0), 'skin', 'body'),
        E((0, 5.6, 4.8), (4.0, 3.8, 3.2), 'face', 'head'),
        E((0, 5.0, 7.8), (1.9, 1.6, 1.9), 'face', 'head'),
        E((0, 5.3, 9.5), (0.9, 0.8, 0.6), 'nose', 'head', mat='flat'),
        *eyes_on((0, 5.6, 4.8), (4.0, 3.8, 3.2), 34, 18, (0.8, 1.2, 0.6), p),
        *quad_legs(3.4, 3.2, -4.6, 1.2, (1.4, 1.3, 1.6), 'face', p, stride=1.0),
    ]
    # Scales in rows along the back, odd rows offset by half a scale, with raised tips.
    k = 0
    for row, (phi, ring) in enumerate(((78, 1), (56, 5), (34, 7), (14, 7))):
        for j in range(ring):
            theta = (j - (ring - 1) / 2) * (150 / max(ring, 2)) if ring > 1 else 0
            th, ph = math.radians(theta), math.radians(phi)
            # a point on the back (theta around the z axis, phi from the top towards the rear)
            x = 6.2 * math.sin(th) * math.cos(ph) * 1.05
            y = 5.6 + 5.2 * math.cos(th) * math.cos(ph) * 1.02 + 0.3
            z = -1.0 - 7.0 * math.sin(ph) * 0.98 + 2.6
            pal = 'cone' if (row + j) % 2 else 'steel'
            parts.append(E((x, y, z), (1.9, 1.3, 2.4), pal, 'scale%d' % k,
                           rot=(-25 - phi * 0.4, 0, -theta * 0.8)))
            k += 1
    return parts


def tapwren(p):
    """Small bird with a pointed beak, a red crown and stiff tail feathers to lean on."""
    flap = p.flap
    parts = [
        E((0, 8.2, -0.6), (4.0, 4.6, 5.0), 'brown', 'body', rot=(-18, 0, 0)),
        E((0, 7.6, 2.0), (3.0, 3.6, 2.8), 'cream', 'body'),
        E((0, 13.4, 2.2), (3.5, 3.3, 3.5), 'brown', 'head'),
        E((0, 12.6, 4.2), (2.6, 1.8, 1.6), 'cream', 'head'),
        E((0, 15.5, 1.8), (2.8, 1.5, 3.0), 'red', 'cap'),
        E((0, 16.2, -0.8), (1.0, 1.5, 2.0), 'red', 'cap', rot=(30, 0, 0)),
        E((0, 13.4, 6.4), (0.9, 0.8, 2.0), 'beak', 'beak'),
        E((0, 13.3, 8.5), (0.5, 0.5, 1.4), 'beak', 'beak'),
        *eyes_on((0, 13.4, 2.2), (3.5, 3.3, 3.5), 48, 12, (0.7, 1.1, 0.7), p),
        E((0, 5.2, -6.6), (2.0, 0.7, 3.4), 'wing', 'tail', rot=(35, 0, 0)),
        *biped_legs(1.5, 2.2, 0.4, (0.55, 1.9, 0.55), 'leg', p, foot=(0.6, 0.9, (0.6, 0.45, 1.2))),
    ]
    for s in (1, -1):
        wing = [E((s * 4.2, 8.6, -1.4), (1.1, 3.4, 4.6), 'wing', 'wing', rot=(-15, 0, 0)),
                E((s * 4.5, 7.6, -2.6), (0.6, 1.8, 2.6), 'bar', 'wing', rot=(-15, 0, 0),
                  mat='flat')]
        transform(wing, R=euler(0, 0, s * flap), pivot=(s * 3.4, 10.5, -1))
        parts += wing
    return parts


def orchardgrub(p):
    """Chubby fruit grub with half an apple as a shell."""
    wave = [math.sin(2 * math.pi * (p.phase - k * 0.2)) * (0.7 if p.swing or p.lift else 0.2)
            for k in range(5)]
    segs = [((0, 5.0, 7.0), (3.8, 3.6, 3.2)), ((0, 4.6, 3.6), (4.4, 4.2, 3.0)),
            ((0, 4.4, -0.4), (4.6, 4.3, 3.2)), ((0, 3.8, -4.4), (4.0, 3.6, 3.0)),
            ((0, 3.0, -7.4), (2.8, 2.6, 2.4))]
    parts = []
    for k, (c, r) in enumerate(segs):
        parts.append(E((c[0], c[1] + max(0, wave[k]), c[2]), r, 'grub', 'seg%d' % k))
    lift = max(0, wave[2])
    parts += [
        E((0, 7.2 + lift, -1.0), (6.0, 4.6, 6.2), 'apple', 'shell'),
        E((0, 5.4 + lift, -1.0), (6.3, 1.1, 6.4), 'flesh', 'rim'),
        E((0, 11.8 + lift, -1.0), (0.5, 1.6, 0.5), 'stem', 'stem'),
        E((1.8, 12.2 + lift, -0.8), (2.0, 0.4, 1.1), 'leaf', 'leaf', rot=(0, 20, -25)),
        *eyes(1.8, 6.0 + max(0, wave[0]), 9.6, (0.8, 1.1, 0.6), p),
        E((1.0, 3.6, 10.0), (0.6, 0.6, 0.8), 'mandible', 'mouth'),
        E((-1.0, 3.6, 10.0), (0.6, 0.6, 0.8), 'mandible', 'mouth'),
        E((2.6, 5.0, 9.0), (0.8, 0.5, 0.4), 'blush', 'seg0', mat='flat'),
        E((-2.6, 5.0, 9.0), (0.8, 0.5, 0.4), 'blush', 'seg0', mat='flat'),
    ]
    for z, k in ((3.6, 1), (-0.4, 2), (-4.4, 3)):
        parts += mirror_pair(3.2, (1.2 + max(0, wave[k]) * 0.5, z), (0.8, 1.2, 0.8), 'grubdark',
                             'leg')
    return parts


def strawcaw(p):
    """Crow in a scarecrow's straw cape, wearing a stolen hat."""
    parts = [
        E((0, 9.0, -0.6), (4.4, 5.2, 5.2), 'black', 'body', rot=(-15, 0, 0)),
        E((0, 15.6, 2.0), (3.6, 3.4, 3.8), 'black', 'head'),
        E((0, 15.2, 6.0), (1.1, 1.0, 2.2), 'beak', 'beak'),
        E((0, 14.8, 7.9), (0.6, 0.6, 1.0), 'beak', 'beak'),
        # a light mask like a scarecrow's, because dark eyes on a black head would blur together
        *mirror_pair(1.7, (16.0, 4.6), (1.5, 1.6, 0.6), 'mask', 'mask', mat='flat'),
        *eyes_on((0, 15.6, 2.0), (3.6, 3.4, 3.8), 30, 14, (1.0, 1.3, 0.8), p, pal='gold', sink=0.1),
        # straw of the cape and its hem
        E((0, 10.6, -0.6), (6.0, 2.6, 6.0), 'straw', 'cape'),
        E((1.6, 11.8, 5.2), (1.6, 1.4, 0.7), 'patch', 'cape', mat='flat'),
        # the stolen hat
        E((0, 20.2, -0.4), (3.0, 0.55, 3.0), 'hat', 'hat', rot=(-18, 0, 0)),
        E((0, 21.4, -0.7), (1.9, 1.5, 1.9), 'hat', 'hat', rot=(-18, 0, 0)),
        E((0, 20.7, -0.6), (2.0, 0.45, 2.0), 'band', 'band', rot=(-18, 0, 0), mat='flat'),
        E((0, 6.0, -6.4), (2.6, 0.8, 3.6), 'black', 'tail', rot=(30, 0, 0)),
        *biped_legs(1.6, 2.2, 0.6, (0.6, 2.1, 0.6), 'leg', p, foot=(0.6, 0.9, (0.6, 0.45, 1.3))),
    ]
    for k in range(12):
        a = 2 * math.pi * k / 12
        parts.append(E((5.8 * math.cos(a), 8.8, 5.8 * math.sin(a) - 0.4), (0.7, 2.0, 0.7),
                       'straw' if k % 2 else 'straw2', 'fringe',
                       rot=(math.degrees(math.sin(a)) * 0.3, 0, 0)))
    for s in (1, -1):
        wing = [E((s * 4.8, 9.0, -1.6), (1.2, 3.8, 4.6), 'black', 'wing', rot=(-12, 0, 0))]
        transform(wing, R=euler(0, 0, s * p.flap), pivot=(s * 4, 11, -1))
        parts += wing
    return parts


def nestkeeper(p):
    """Round bird that always carries an empty nest on its head."""
    parts = [
        E((0, 8.0, 0.0), (5.8, 5.8, 5.8), 'plume', 'body'),
        E((0, 7.0, 2.8), (4.5, 4.5, 3.6), 'cream', 'body'),
        E((0, 13.4, 1.2), (4.2, 3.8, 4.0), 'plume', 'head'),
        E((0, 13.0, 5.2), (1.0, 0.8, 1.3), 'orange', 'beak'),
        *eyes_on((0, 13.4, 1.2), (4.2, 3.8, 4.0), 38, 10, (0.8, 1.2, 0.6), p),
        E((2.9, 12.5, 3.8), (0.9, 0.6, 0.5), 'blush', 'head', mat='flat'),
        E((-2.9, 12.5, 3.8), (0.9, 0.6, 0.5), 'blush', 'head', mat='flat'),
        E((0, 6.0, -5.8), (2.2, 0.8, 2.6), 'plumedark', 'tail', rot=(25, 0, 0)),
        *biped_legs(2.0, 1.4, 0.6, (0.7, 1.6, 0.7), 'orange', p),
        # empty nest: a base, a ring of twigs and a dark hollow
        E((0, 16.2, 0.8), (3.6, 0.5, 3.6), 'twigdark', 'nest'),
        E((0, 16.9, 0.8), (3.2, 0.3, 3.2), 'nestin', 'nestin', mat='flat'),
        # a few twigs sticking out
        E((4.4, 17.4, 2.6), (2.2, 0.35, 0.35), 'twig', 'stick', rot=(0, -30, 20)),
        E((-4.2, 17.2, -1.2), (2.0, 0.35, 0.35), 'twig2', 'stick', rot=(0, -40, -15)),
        E((1.0, 17.6, -4.4), (0.35, 0.35, 1.8), 'twig', 'stick', rot=(-20, 20, 0)),
    ]
    # two offset rings of twigs of different length: the ragged edge reads as a nest and not a pot
    for k in range(18):
        a = 2 * math.pi * k / 18 + 0.3
        rr = 4.1 + 0.5 * ((k * 7) % 3 - 1)
        y = 16.7 + 0.45 * ((k * 5) % 3)
        ln = 1.4 + 0.5 * (k % 3)
        parts.append(E((rr * math.cos(a), y, rr * math.sin(a) + 0.8), (ln, 0.45, 0.5),
                       ('twig', 'twig2', 'twigdark')[k % 3], 'nest',
                       rot=(0, -math.degrees(a) + 90 + 35 * ((k % 4) - 1.5), 18 * ((k % 3) - 1))))
    for s in (1, -1):
        wing = [E((s * 5.7, 8.4, -0.4), (1.4, 3.6, 4.2), 'plumedark', 'wing')]
        transform(wing, R=euler(0, 0, s * p.flap), pivot=(s * 4.8, 10.5, 0))
        parts += wing
    return parts


def capfrog(p):
    """Frog with a mushroom as an umbrella that only comes out in the rain."""
    parts = [
        E((0, 5.2, -0.6), (5.2, 4.4, 5.2), 'frog', 'body'),
        E((0, 4.4, 2.4), (3.9, 3.3, 3.1), 'cream', 'body'),
        E((0, 8.8, 2.6), (5.0, 3.4, 4.2), 'frog', 'head'),
        *mirror_pair(2.8, (11.2, 4.6), (1.6, 1.6, 1.6), 'frog', 'bulge'),
        *eyes(2.9, 11.6, 6.0, (0.9, 1.2, 0.6), p),
        E((0, 8.0, 6.7), (2.4, 0.4, 0.3), 'frogdark', 'head', mat='flat'),
        E((0, 12.9, -0.6), (4.4, 0.8, 4.4), 'gill', 'gill'),
        E((0, 15.0, -0.6), (5.4, 2.6, 5.4), 'cap', 'cap'),
    ]
    for x, z, y in ((0, -0.6, 17.6), (2.9, 0.8, 16.4), (-2.8, -1.8, 16.5), (-1.6, 2.6, 16.0),
                    (2.2, -3.6, 16.4), (4.2, -1.8, 15.4)):
        parts.append(E((x, y, z), (1.2, 0.5, 1.2), 'spot', 'cap', mat='flat'))
    for s, phase in ((1, 1), (-1, -1)):
        sw = p.swing * phase
        parts.append(E((s * 4.3, 2.2 + max(0, sw) * p.lift, -2.6 + sw * 1.2), (2.0, 2.0, 3.0),
                       'frogdark', 'leg'))
        parts.append(E((s * 3.0, 1.4 + max(0, -sw) * p.lift, 4.2 - sw * 1.0), (1.2, 1.4, 1.3),
                       'frogdark', 'leg'))
    return parts


def _badger(p, big=False):
    s = 1.0
    parts = [
        E((0, 7.0, -1.4), (6.0, 5.2, 8.0), 'grey', 'body'),
        E((0, 9.0, 6.0), (4.2, 3.8, 4.2), 'white', 'head'),
        *mirror_pair(1.9, (9.9, 6.6), (1.3, 3.0, 3.6), 'black', 'stripe', mat='flat'),
        E((0, 8.0, 9.6), (1.8, 1.6, 1.8), 'white', 'head'),
        E((0, 8.4, 11.2), (1.0, 0.8, 0.6), 'nose', 'head', mat='flat'),
        *eyes_on((0, 9.0, 6.0), (4.2, 3.8, 4.2), 30, 14, (0.7, 1.0, 0.6), p, pal='amber'),
        *mirror_pair(3.0, (12.4, 4.4), (1.3, 1.3, 0.7), 'grey', 'ear'),
        E((0, 7.2, -9.8), (1.6, 1.4, 2.2), 'grey', 'tail', rot=(-20, 0, 0)),
    ]
    # wide front paws with three claws, short hind legs
    for sx, phase in ((1, 1), (-1, -1)):
        sw = p.swing * phase
        y = 1.7 + max(0, sw) * p.lift
        z = 5.0 + sw * 1.8
        parts.append(E((sx * 4.4, y, z), (2.7, 1.7, 2.7), 'black', 'paw'))
        parts.append(E((sx * 4.0, y + 2.6, z - 0.6), (1.6, 2.2, 1.6), 'black', 'paw'))
        for dx in (-1.4, 0, 1.4):
            parts.append(E((sx * 4.4 + dx, y - 0.4, z + 2.5), (0.45, 0.5, 0.9), 'claw', 'claw'))
        parts.append(E((-sx * 3.4, 1.8 + max(0, -sw) * p.lift, -6.0 - sw * 1.4), (1.8, 1.8, 2.0),
                       'black', 'leg'))
    if big:
        # the evolution has stone plates on its back, shoulders and wrists
        for x, y, z, r, rot in ((0, 12.4, -1.0, (3.4, 1.8, 3.8), (-8, 0, 0)),
                                (0, 11.4, -5.6, (2.8, 1.6, 2.8), (-25, 0, 0)),
                                (3.8, 11.0, 2.4, (2.4, 1.8, 2.6), (0, 0, -30)),
                                (-3.8, 11.0, 2.4, (2.4, 1.8, 2.6), (0, 0, 30)),
                                (2.4, 12.2, -3.6, (1.6, 1.4, 1.8), (0, 0, -20)),
                                (-2.4, 12.2, -3.6, (1.6, 1.4, 1.8), (0, 0, 20))):
            parts.append(E((x, y, z), r, 'rock', 'rock%d' % len(parts), rot=rot))
        for sx in (1, -1):
            parts.append(E((sx * 4.2, 3.6, 4.8), (2.4, 1.2, 2.4), 'rock', 'cuff',
                           rot=(0, 0, sx * 10)))
        parts.append(E((0, 9.6, 3.0), (4.6, 2.6, 2.8), 'white', 'ruff'))
        transform(parts, scale=(1.42, 1.42, 1.42))
    return parts


def hollowbadger(p):
    """Badger with very wide front paws, guarding the hollow it dug itself."""
    return _badger(p)


def cragbadger(p):
    """Evolved hollow badger with stone plates on its back and stone claws."""
    return _badger(p, big=True)


def russetail(p):
    """Fox in a cloak of fallen leaves; standing still it looks like a pile of leaves."""
    parts = [
        E((0, 7.6, -0.6), (3.7, 3.9, 6.2), 'fox', 'body'),
        E((0, 7.4, 3.8), (2.8, 3.3, 2.4), 'cream', 'body'),
        E((0, 12.4, 5.0), (3.6, 3.3, 3.3), 'fox', 'head'),
        E((0, 11.3, 8.4), (1.6, 1.4, 2.4), 'cream', 'head'),
        E((0, 11.8, 10.7), (0.7, 0.6, 0.5), 'nose', 'head', mat='flat'),
        *eyes_on((0, 12.4, 5.0), (3.6, 3.3, 3.3), 40, 12, (0.7, 1.0, 0.6), p),
        *quad_legs(1.9, 3.4, -3.6, 2.6, (1.0, 2.6, 1.0), 'foxdark', p, stride=1.8),
    ]
    for s in (1, -1):
        ear = [E((s * 2.2, 15.8, 4.4), (1.3, 2.3, 0.8), 'fox', 'ear', rot=(0, 0, -s * 15)),
               E((s * 2.7, 17.7, 4.4), (0.8, 1.0, 0.6), 'foxdark', 'ear', rot=(0, 0, -s * 15))]
        transform(ear, R=euler(0, 0, -s * 5 * p.sway), pivot=(s * 2, 14, 4.4))
        parts += ear
    tail = [E((0, 9.2, -8.8), (3.0, 3.0, 4.6), 'fox', 'tail', rot=(-35, 0, 0)),
            E((0, 12.0, -11.6), (2.1, 2.1, 2.1), 'cream', 'tail')]
    transform(tail, R=euler(0, 12 * p.sway, 0), pivot=(0, 8, -5))
    parts += tail
    # Leaf cloak: flat leaves overlapping along back and shoulders.
    leaves = ((0, 11.6, 1.6, (2.4, 0.6, 3.2), (10, 0, 0), 'leafA'),
              (2.6, 10.8, -0.6, (2.2, 0.6, 3.0), (0, 20, -40), 'leafB'),
              (-2.6, 10.8, -0.6, (2.2, 0.6, 3.0), (0, -20, 40), 'leafC'),
              (0, 11.4, -2.8, (2.3, 0.6, 3.0), (-8, 0, 0), 'leafB'),
              (2.4, 10.2, -4.0, (2.0, 0.6, 2.8), (0, -15, -45), 'leafA'),
              (-2.4, 10.2, -4.0, (2.0, 0.6, 2.8), (0, 15, 45), 'leafC'),
              (0, 10.8, -6.0, (1.8, 0.6, 2.4), (-25, 0, 0), 'leafA'))
    for k, (x, y, z, r, rot, pal) in enumerate(leaves):
        parts.append(E((x, y, z), r, pal, 'leaf%d' % k, rot=rot))
    return parts


def thornbeetle(p):
    """Beetle with thorns on its back that defends its territory."""
    parts = [
        E((0, 6.0, -1.6), (6.0, 4.6, 7.4), 'shell', 'shell'),
        E((0, 5.0, 6.8), (3.4, 3.0, 3.0), 'black', 'head'),
        E((0, 7.2, 9.4), (0.8, 2.4, 0.8), 'horn', 'horn', rot=(40, 0, 0)),
        E((0, 9.2, 11.0), (0.6, 1.2, 0.6), 'horn', 'horn', rot=(60, 0, 0)),
        *mirror_pair(1.4, (4.0, 9.6), (0.6, 0.6, 1.2), 'black', 'mandible', rot=(0, 20, 0)),
        *eyes(1.9, 5.8, 9.0, (0.7, 0.9, 0.6), p, pal='glow'),
        E((2.2, 10.4, -3.0), (1.8, 0.4, 1.0), 'leaf', 'vine', rot=(0, 30, -15)),
        E((-2.8, 10.0, 1.0), (1.4, 0.4, 0.8), 'leaf', 'vine', rot=(0, -30, 15)),
    ]
    for k, (x, z) in enumerate(((0, 1.8), (2.8, -0.6), (-2.8, -0.6), (0, -3.6), (3.0, -4.2),
                                (-3.0, -4.2), (0, -6.8))):
        y = 6.0 + 4.4 * math.sqrt(max(0.05, 1 - (x / 6.2) ** 2 - ((z + 1.6) / 7.6) ** 2))
        tilt = math.degrees(math.atan2(x, 6))
        parts.append(E((x, y + 0.9, z), (0.8, 1.6, 0.8), 'thorn', 'thorn%d' % k,
                       rot=(-10, 0, -tilt)))
        parts.append(E((x * 1.05, y + 2.4, z - 0.2), (0.4, 0.9, 0.4), 'thorn', 'thorn%d' % k,
                       rot=(-10, 0, -tilt)))
    for z, phase in ((4.0, 1), (0.0, -1), (-4.0, 1)):
        for sx in (1, -1):
            sw = p.swing * phase * sx
            parts.append(E((sx * 5.6, 2.0 + max(0, sw) * p.lift * 0.6, z + sw * 1.2),
                           (2.2, 0.6, 0.6), 'black', 'leg', rot=(0, 0, sx * 35)))
    return parts


def mistmoth(p):
    """Moth with translucent wings that is only out in the woods at night."""
    h = 6.0 + p.bob
    parts = [
        E((0, h + 6.0, 0.0), (3.1, 3.3, 3.1), 'fuzz', 'body'),
        E((0, h + 4.2, -4.0), (2.5, 2.5, 3.8), 'fuzz2', 'abdomen', rot=(20, 0, 0)),
        E((0, h + 9.0, 2.6), (2.8, 2.6, 2.6), 'fuzz', 'head'),
        E((0, h + 7.6, 1.4), (3.6, 1.4, 3.2), 'collar', 'collar'),
        *eyes(1.6, h + 9.4, 4.5, (1.1, 1.3, 0.7), p, pal='violet'),
        *biped_legs(1.2, h + 2.4, 0.8, (0.4, 1.6, 0.4), 'fuzz2', replace(p, swing=0)),
    ]
    for s in (1, -1):
        ant = [E((s * 1.6, h + 13.0, 3.2), (1.3, 2.4, 0.4), 'antenna', 'antenna',
                 rot=(10, 0, -s * 25))]
        parts += ant
        wing = [E((s * 6.8, h + 9.0, -0.6), (6.6, 0.5, 5.0), 'wingedge', 'wing', alpha=210),
                E((s * 6.6, h + 9.3, -0.6), (5.6, 0.5, 4.0), 'wing', 'wing', alpha=190),
                E((s * 9.0, h + 9.6, -1.0), (1.5, 0.6, 1.5), 'spot', 'wingspot', mat='flat'),
                E((s * 4.8, h + 6.8, -4.6), (4.2, 0.5, 3.4), 'wingedge', 'wing', alpha=210),
                E((s * 4.7, h + 7.1, -4.5), (3.4, 0.5, 2.6), 'wing2', 'wing', alpha=190)]
        # Wings raised and swept back: from the side they stand up instead of covering the body.
        transform(wing, R=euler(-22, 0, s * (48 + p.flap)), pivot=(s * 1.8, h + 7.0, -1))
        parts += wing
    return parts


def _deer(p, big=False):
    parts = [
        E((0, 12.0, -1.0), (4.0, 4.4, 7.2), 'deer', 'body'),
        E((0, 10.8, 0.4), (3.0, 3.0, 5.6), 'cream', 'body'),
        E((0, 16.2, 5.0), (2.2, 3.8, 2.4), 'deer', 'neck', rot=(-25, 0, 0)),
        E((0, 20.0, 7.0), (2.8, 2.6, 3.2), 'deer', 'head'),
        E((0, 19.2, 10.0), (1.6, 1.5, 2.0), 'cream', 'head'),
        E((0, 19.6, 11.8), (0.7, 0.6, 0.5), 'nose', 'head', mat='flat'),
        *eyes_on((0, 20.0, 7.0), (2.8, 2.6, 3.2), 45, 12, (0.7, 1.0, 0.6), p),
        *mirror_pair(3.0, (21.4, 5.8), (1.9, 0.8, 1.0), 'deer', 'ear', rot=(0, 0, 25)),
        E((0, 14.2, -8.2), (1.4, 1.6, 1.4), 'cream', 'tail'),
        *quad_legs(2.2, 4.4, -5.0, 4.6, (1.0, 4.5, 1.0), 'deerdark', p, stride=2.0),
    ]
    # hooves follow the legs
    for leg in [q for q in parts if q.group == 'leg']:
        parts.append(E((leg.c[0], leg.c[1] - 3.9, leg.c[2] + 0.2), (1.05, 0.8, 1.15), 'hoof',
                       'hoof'))
    # spots on the back
    for x, z in ((1.8, 2.0), (-1.6, 0.0), (2.0, -2.6), (-1.8, -4.0), (0.2, -1.4)):
        parts.append(E((x, 16.0, z), (0.7, 0.4, 0.8), 'spot', 'body', mat='flat'))
    # Maple antlers: two main branches with burning maple leaves at the forks.
    antler = [(1.4, 23.2, 6.4, (0.6, 1.9, 0.6), (0, 0, -18), 'antler'),
              (2.6, 25.6, 6.0, (0.5, 1.6, 0.5), (-10, 0, -40), 'antler'),
              (1.6, 26.6, 6.6, (0.5, 1.5, 0.5), (15, 0, 5), 'antler'),
              (4.2, 27.0, 5.6, (1.6, 1.4, 0.5), (0, 0, -30), 'flame'),
              (1.8, 28.6, 6.8, (1.4, 1.6, 0.5), (0, 0, 10), 'flame2'),
              (3.0, 24.2, 7.6, (1.1, 1.0, 0.5), (0, 0, -60), 'flame')]
    if big:
        antler += [(3.4, 28.8, 5.2, (0.5, 1.6, 0.5), (-10, 0, -20), 'antler'),
                   (5.6, 29.4, 4.8, (1.8, 1.5, 0.5), (0, 0, -35), 'flame2'),
                   (3.6, 31.0, 5.0, (1.5, 1.8, 0.5), (0, 0, 5), 'flame'),
                   (5.4, 25.8, 6.4, (1.2, 1.1, 0.5), (0, 0, -70), 'flame2')]
    for x, y, z, r, rot, pal in antler:
        mat = 'glow' if pal.startswith('flame') else 'shade'
        parts += mirror_pair(x, (y, z), r, pal, 'antler' if mat == 'shade' else 'flame', rot=rot,
                             mat=mat)
    if big:
        # the evolution has a mane of maple leaves and an ember for a tail
        for k, (y, z) in enumerate(((19.0, 3.4), (17.0, 2.4), (15.2, 1.2), (18.0, 4.6))):
            parts += mirror_pair(1.4, (y, z), (1.6, 1.2, 0.6), 'mane' if k % 2 else 'mane2',
                                 'mane%d' % k, rot=(0, 30, -20))
        parts.append(E((0, 15.0, -8.8), (1.6, 1.8, 1.6), 'flame', 'tail', mat='glow'))
        transform(parts, scale=(1.3, 1.3, 1.3))
    return parts


def crimsonhart(p):
    """Deer with antlers like burning maple branches; leaves turn red where it walks."""
    return _deer(p)


def emberstag(p):
    """Evolved maple deer: more branches, and a mane of maple leaves."""
    return _deer(p, big=True)


# ---------------------------------------------------------------- species table

SPECIES = {
    'mapleling': dict(build=mapleling, rig='sentret', pivot=7, length=14, kind='quad',
                      palette=dict(fur='#dfa968', furdark='#a8683e', cream='#f6e6c2',
                                   nose='#5a3a3a', leaf='#8cc152', pink='#f2b8a8',
                                   blush='#f08a7a', seed='#8a5a32', samara='#e8603c',
                                   eye='#2a2030')),
    'pinecurl': dict(build=pinecurl, rig='sandshrew', pivot=6, length=16, kind='quad',
                     palette=dict(skin='#7a5a40', face='#ead2a6', nose='#3a2a2a', cone='#a8723e',
                                  steel='#9aa6b4', eye='#2a2030')),
    'tapwren': dict(build=tapwren, rig='natu', pivot=8, length=12, kind='bird',
                    palette=dict(brown='#9a6a44', cream='#f2dfb4', red='#d84a3a', beak='#5b5a66',
                                 wing='#7c5236',
                                 bar='#efe3c6', leg='#8a7a6a', eye='#1e1a24')),
    'orchardgrub': dict(build=orchardgrub, rig='caterpie', pivot=5, length=16, kind='crawl',
                        palette=dict(grub='#f4e3a1', grubdark='#c9a96a', apple='#d8443a',
                                     flesh='#f8efcf', stem='#6a4a2a',
                                     leaf='#6fb04a', mandible='#7a5a3a', blush='#f2a08a',
                                     eye='#2a2030')),
    'strawcaw': dict(build=strawcaw, rig='murkrow', pivot=9, length=12, kind='bird',
                     palette=dict(black='#3a3546', beak='#d9c48a', gold='#c8321e', mask='#f6ecd2',
                                  straw='#e2c35a', straw2='#c9a440',
                                  patch='#5a7ac0', hat='#8a6a48', band='#6a4a8a', leg='#7a7064')),
    'nestkeeper': dict(build=nestkeeper, rig='hoothoot', pivot=8, length=12, kind='bird',
                       palette=dict(plume='#a9c3d6', plumedark='#7d97b4', cream='#f4ecd8',
                                    orange='#eea04a', blush='#f0a0a0',
                                    twig='#a07850', twig2='#86603c', twigdark='#6a4a2e',
                                    nestin='#4a3222', eye='#1e1a24')),
    'capfrog': dict(build=capfrog, rig='wooper', pivot=6, length=12, kind='hop',
                    palette=dict(frog='#5fae8a', frogdark='#3f8468', cream='#e8f0c8', cap='#c65a3a',
                                 spot='#f6ead0',
                                 gill='#e6cfa6', eye='#1e1a24')),
    'hollowbadger': dict(build=hollowbadger, rig='teddiursa', pivot=7, length=18, kind='quad',
                         palette=dict(grey='#8d8a86', white='#efe9df', black='#3d3534',
                                      nose='#2a2222', claw='#f0e6c8',
                                      amber='#2a1e1a')),
    'cragbadger': dict(build=cragbadger, rig='ursaring', pivot=10, length=26, kind='quad',
                       palette=dict(grey='#7f7a72', white='#e8e0d0', black='#3a302c',
                                    nose='#2a2222', claw='#d8cdb0',
                                    amber='#2a1e1a', rock='#a89878')),
    'russetail': dict(build=russetail, rig='vulpix', pivot=8, length=14, kind='quad',
                      palette=dict(fox='#c8642e', foxdark='#6a3422', cream='#f4e4c8',
                                   nose='#2a2020', leafA='#d9a13b',
                                   leafB='#a8452a', leafC='#8a9a3a', eye='#1e1a24')),
    'thornbeetle': dict(build=thornbeetle, rig='paras', pivot=5, length=16, kind='crawl',
                        palette=dict(shell='#3f7a3c', black='#2f2a3a', horn='#c9b36b',
                                     thorn='#d8c48a', leaf='#8ac852',
                                     glow='#f2d24b')),
    'mistmoth': dict(build=mistmoth, rig='venomoth', pivot=14, length=10, kind='fly',
                     palette=dict(fuzz='#c9bce8', fuzz2='#8f7fc4', collar='#f6f2ff',
                                  antenna='#7d6cb4', wing='#a9d8ee',
                                  wing2='#bcd3f2', wingedge='#6f8fc4', spot='#5a4ab6',
                                  violet='#2a1a5a')),
    'crimsonhart': dict(build=crimsonhart, rig='ponyta', pivot=12, length=16, kind='quad',
                        palette=dict(deer='#c26a3c', deerdark='#8a4428', cream='#f2dcc0',
                                     nose='#2a1e1e', hoof='#4a3a34',
                                     spot='#f6ead8', antler='#7a4e34', flame='#f0582c',
                                     flame2='#ffb238', eye='#1e1a24')),
    'emberstag': dict(build=emberstag, rig='rapidash', pivot=16, length=22, kind='quad',
                      palette=dict(deer='#a8452e', deerdark='#6e2c20', cream='#f0d4b4',
                                   nose='#2a1e1e', hoof='#3e302c',
                                   spot='#f6e0c8', antler='#6a3e2a', flame='#f0582c',
                                   flame2='#ffc040', mane='#e0a43a',
                                   mane2='#8cae3a', eye='#1e1a24')),
}


# ---------------------------------------------------------------- animation


def read_rig(name):
    """Reads frame counts, durations and the hit frame of an existing creature. Pain falls back to
    Hurt and HitGround to Faint.
    """
    root = ET.parse(ASSETS / name / 'AnimData.xml').getroot()
    anims = {a.findtext('Name'): a for a in root.findall('./Anims/Anim')}

    def info(*names):
        for n in names:
            a = anims.get(n)
            if a is None:
                continue
            src = a.findtext('CopyOf')
            if src:
                a = anims[src]
            d = [int(x.text) for x in a.findall('./Durations/Duration')]
            return dict(durations=d, hit=a.findtext('HitFrame'), ret=a.findtext('ReturnFrame'),
                        rush=a.findtext('RushFrame'))
        return None

    out = dict(Walk=info('Walk'), Attack=info('Attack'), Idle=info('Idle', 'Walk'),
               Pain=info('Pain', 'Hurt'), HitGround=info('HitGround', 'Faint'))
    if out['HitGround'] is None:
        out['HitGround'] = dict(durations=[4, 4, 4, 4, 4, 6, 4, 4], hit=None, ret=None, rush=None)
    if len(out['Pain']['durations']) < 4:
        # A Hurt of only two frames is stretched to the 12 frames of Pain, or the recoil would not
        # be visible.
        out['Pain'] = dict(durations=[4, 1, 1, 1, 2, 1, 4, 2, 2, 2, 2, 2], hit=None, ret=None,
                           rush=None)
    return out


def ease(x):
    return 0.5 - 0.5 * math.cos(math.pi * max(0.0, min(1.0, x)))


def pose_for(anim, i, info, kind):
    n = len(info['durations'])
    ph = i / n
    s = math.sin(2 * math.pi * ph)
    if anim == 'Walk':
        if kind in ('bird', 'hop'):
            return Pose(phase=ph, swing=s, lift=1.0, bob=1.6 * abs(s),
                        flap=18 * abs(s) if kind == 'bird' else 0)
        if kind == 'fly':
            return Pose(phase=ph, bob=1.2 * s, flap=24 * s)
        if kind == 'crawl':
            return Pose(phase=ph, swing=s, lift=1.0, bob=0.4 * abs(s))
        return Pose(phase=ph, swing=s, lift=1.2, bob=0.8 * abs(s), sway=s)
    if anim == 'Idle':
        blink = 0.15 if n >= 3 and i == n // 2 else 1.0
        if kind == 'fly':
            return Pose(phase=ph, bob=0.8 * s, flap=14 * s, blink=blink)
        return Pose(phase=ph, squash=1 + 0.035 * s, bob=0.4 * max(0, s), blink=blink, sway=s)
    if anim == 'Attack':
        hit = int(info['hit'] or n // 3)
        ret = int(info['ret'] or min(n - 1, hit + 3))
        if i < hit:
            k = i / max(1, hit)
            lunge, pitch = -0.12 * math.sin(math.pi * k) + 0.6 * max(
                0, k - 0.6) / 0.4, -8 * math.sin(math.pi * k)
        elif i <= ret:
            k = (i - hit) / max(1, ret - hit)
            lunge, pitch = 0.6 * (1 - ease(k)) + 0.0, 14 * (1 - ease(k))
        else:
            lunge, pitch = 0.0, 0.0
        flap = 30 if kind in ('bird', 'fly') and hit - 1 <= i <= ret else 0
        return Pose(phase=ph, lunge=lunge, pitch=pitch, flap=flap, bob=1.0 if kind == 'fly' else 0)
    if anim == 'Pain':
        f = 1.0 if i < max(1, n // 4) else max(0.0, 1 - (i - n // 4) / max(1, n - n // 4 - 1))
        return Pose(phase=ph, lunge=-0.2 * f, pitch=-16 * f, squash=1 - 0.08 * f,
                    blink=0.15 if f > 0.4 else 1.0, flap=-10 * f if kind in ('bird', 'fly') else 0)
    if anim == 'HitGround':
        k = ease(i / max(1, n * 0.6))
        bounce = 0.0 if k < 1 else 0.6 * math.sin(math.pi * min(1, (i - n * 0.6) / max(1, n * 0.4)))
        return Pose(phase=ph, roll=86 * k, blink=0.15 if k > 0.25 else 1.0, bob=bounce)
    raise ValueError(anim)


def posed(spec, pose):
    parts = spec['build'](pose)
    if spec['kind'] == 'fly':
        bob = 0.0  # the shape functions move flying creatures up and down themselves
    else:
        bob = pose.bob
    pv = spec['pivot']
    if pose.squash != 1:
        sy = pose.squash
        sxz = 1 / math.sqrt(sy)
        transform(parts, scale=(sxz, sy, sxz))
    if pose.pitch:
        transform(parts, R=euler(pose.pitch, 0, 0), pivot=(0, pv, 0))
    if pose.roll:
        transform(parts, R=euler(0, 0, -pose.roll), pivot=(0, pv * 0.5, 0))
        low = lowest(parts)
        if spec['kind'] == 'fly':
            transform(parts, t=(0, -low * 0.85, 0))
        else:
            transform(parts, t=(0, -low, 0))
    transform(parts, t=(0, bob, pose.lunge * spec['length']))
    return parts


def build_species(key):
    spec = SPECIES[key]
    pal = {k: ramp(v) for k, v in spec['palette'].items()}
    rig = read_rig(spec['rig'])
    out = {}
    for anim in ANIMS:
        info = rig[anim]
        n = len(info['durations'])
        raw = {d: [] for d in range(5)}
        for i in range(n):
            pose = pose_for(anim, i, info, spec['kind'])
            for d in range(5):
                raw[d].append(render(posed(spec, pose), d, pal))
        flat = [f for d in range(5) for f in raw[d]]
        fw, fh, cropped = crop_frames(flat)
        rows = [cropped[d * n:(d + 1) * n] for d in range(5)]
        for d, src in MIRROR.items():
            rows.append(None)
        full = rows[:5] + [None, None, None]
        for d, src in MIRROR.items():
            full[d] = [np.ascontiguousarray(f[:, ::-1]) for f in rows[src]]
        out[anim] = dict(fw=fw, fh=fh, rows=full, info=info)
    return out


def anim_xml(anims, shadow=1):
    root = ET.Element('AnimData')
    ET.SubElement(root, 'ShadowSize').text = str(shadow)
    group = ET.SubElement(root, 'Anims')
    for index, name in enumerate(ANIMS):
        a = anims[name]
        node = ET.SubElement(group, 'Anim')
        ET.SubElement(node, 'Name').text = name
        ET.SubElement(node, 'Index').text = str(index)
        ET.SubElement(node, 'FrameWidth').text = str(a['fw'])
        ET.SubElement(node, 'FrameHeight').text = str(a['fh'])
        if name == 'Attack':
            for tag, k in (('RushFrame', 'rush'), ('HitFrame', 'hit'), ('ReturnFrame', 'ret')):
                if a['info'][k] is not None:
                    ET.SubElement(node, tag).text = a['info'][k]
        durs = ET.SubElement(node, 'Durations')
        for d in a['info']['durations']:
            ET.SubElement(durs, 'Duration').text = str(d)
    ET.indent(root, '  ')
    return '<?xml version="1.0"?>\n' + ET.tostring(root, encoding='unicode') + '\n'


CREDITS = '本形态为项目原创，由 adventure/tools/art_gen/creatures.py 程序化生成（帧数与时长参照 {rig} 的 AnimData）。\n'


def silhouette(anims):
    """[largest opaque width, height, height above the feet] over all frames of Idle and Walk, as
    in battle_sprite_silhouettes.json.
    """
    w = h = up = 0
    for name in ('Idle', 'Walk'):
        a = anims[name]
        foot = a['fh'] // 2 + 4
        for row in a['rows']:
            for f in row:
                ys, xs = np.nonzero(f[..., 3] > 0)
                if len(xs):
                    w, h = max(w, xs.max() - xs.min() + 1), max(h, ys.max() - ys.min() + 1)
                    up = max(up, foot - ys.min())
    return [int(w), int(h), float(up)]


def write_species(key, anims):
    folder = ASSETS / key
    folder.mkdir(parents=True, exist_ok=True)
    for name, a in anims.items():
        sheet(a['rows'], a['fw'], a['fh']).save(folder / f'{name}-Anim.png', optimize=True)
    (folder / 'AnimData.xml').write_text(anim_xml(anims))
    (folder / 'credits.txt').write_text(CREDITS.format(rig=SPECIES[key]['rig']))


def contact_sheet(all_anims, scale=3):
    """One row for each creature: the idle frame in five directions (down, down-right, right,
    up-right, up), the hit frame of the attack to the right, and the last frame on the ground.
    """
    cell = 64
    cols = 7
    label_w = 120
    img = Image.new('RGBA', (label_w + cols * cell * scale, len(all_anims) * cell * scale),
                    (58, 84, 70, 255))
    draw = ImageDraw.Draw(img)
    for r, (key, anims) in enumerate(all_anims.items()):
        y0 = r * cell * scale
        if r % 2:
            draw.rectangle((0, y0, img.width, y0 + cell * scale - 1), fill=(64, 92, 76, 255))
        draw.text((8, y0 + cell * scale // 2 - 6), key, fill=(255, 240, 210, 255))
        idle, attack, faint = anims['Idle'], anims['Attack'], anims['HitGround']
        hit = int(attack['info']['hit'] or 0)
        frames = [(idle, d, 0) for d in range(5)] + [(attack, 2, hit),
                                                     (faint, 2, len(faint['rows'][2]) - 1)]
        for c, (a, d, i) in enumerate(frames):
            f = Image.fromarray(a['rows'][d][i], 'RGBA')
            f = f.resize((f.width * scale, f.height * scale), Image.NEAREST)
            cx = label_w + c * cell * scale + cell * scale // 2
            cy = y0 + cell * scale // 2
            foot = (a['fh'] // 2 + 4) * scale
            img.alpha_composite(f, (cx - f.width // 2, cy + 10 * scale - foot))
    return img


SILHOUETTES = ROOT / 'data/battle_sprite_silhouettes.json'


def record_silhouettes(found):
    """Adds the silhouettes of the new forms to battle_sprite_silhouettes.json, sorted by key with
    one entry on each line as before.
    """
    import json
    data = json.loads(SILHOUETTES.read_text())
    data.update(found)
    lines = ['  %s: %s' % (json.dumps(k), json.dumps(v)) for k, v in sorted(data.items())]
    SILHOUETTES.write_text('{\n' + ',\n'.join(lines) + '\n}\n')


def main(keys):
    built = {}
    for key in keys:
        anims = build_species(key)
        write_species(key, anims)
        built[key] = anims
        print(key, {n: (a['fw'], a['fh'], len(a['rows'][0])) for n, a in anims.items()},
              'silhouette', silhouette(anims))
    record_silhouettes({k: silhouette(a) for k, a in built.items()})
    if set(keys) == set(SPECIES):
        SHEET.parent.mkdir(parents=True, exist_ok=True)
        contact_sheet(built).convert('RGB').save(SHEET, optimize=True)
        print('contact sheet', SHEET.relative_to(ROOT))
    return built


if __name__ == '__main__':
    main(sys.argv[1:] or list(SPECIES))
