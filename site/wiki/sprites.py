"""Cuts the standing animation of each creature, seen from the front, into one small picture."""
from dataclasses import dataclass
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops

from wiki import ROOT

SPRITES = ROOT/'assets/pokemon'
TICK = 1/60  # AnimData.xml counts in frames of the original game


@dataclass
class Sprite:
    width: int
    height: int
    frames: int
    seconds: float

    def scale(self, box, most):
        """Whole steps where possible, so that all pixels stay the same size."""
        fit = min(most, box/self.width, box/self.height)
        return int(fit) if fit >= 1 else round(fit, 2)


def animation(folder):
    """(sheet, width, height, frames, seconds) of standing still, or of walking without it."""
    anims = {a.findtext('Name'): a for a in ET.parse(folder/'AnimData.xml').iterfind('.//Anim')}
    for name in ('Idle', 'Walk'):
        source = anims[name].findtext('CopyOf', name) if name in anims else name
        sheet = folder/(source+'-Anim.png')
        if source in anims and sheet.is_file():
            anim = anims[source]
            times = [int(d.text) for d in anim.iterfind('./Durations/Duration')]
            return (sheet, int(anim.findtext('FrameWidth')), int(anim.findtext('FrameHeight')),
                    len(times), sum(times)*TICK)
    return None


def cut(form, target):
    """Write target and describe it, or None when the art of this form is not installed."""
    folder = SPRITES/form
    found = animation(folder) if (folder/'AnimData.xml').is_file() else None
    if not found:
        return None
    sheet, width, height, frames, seconds = found
    with Image.open(sheet) as image:
        image = image.convert('RGBA')
        cells = [image.crop((n*width, 0, (n+1)*width, height)) for n in range(frames)]
    # One frame around all cells, so that the creature does not jump about.
    union = cells[0].getchannel('A')
    for cell in cells[1:]:
        union = ImageChops.lighter(union, cell.getchannel('A'))
    box = union.getbbox()
    if not box:
        return None
    w, h = box[2]-box[0], box[3]-box[1]
    strip = Image.new('RGBA', (w*frames, h))
    for n, cell in enumerate(cells):
        strip.paste(cell.crop(box), (n*w, 0))
    target.parent.mkdir(parents=True, exist_ok=True)
    strip.save(target, optimize=True)
    return Sprite(w, h, frames, round(max(seconds, .4), 2))


def artists(form):
    """Names from credits.txt, in the order they worked on it."""
    path = SPRITES/form/'credits.txt'
    if not path.is_file():
        return []
    rows = [line.split('\t') for line in path.read_text(encoding='utf-8').splitlines()]
    return list(dict.fromkeys(row[1].strip() for row in rows if len(row) > 1 and row[1].strip()))
