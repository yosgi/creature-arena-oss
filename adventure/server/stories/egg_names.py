"""The names an easter egg (eggs.py) may use for people, clothes, things and gifts.

What the browser can draw is listed in its own files, so they are read here: a wrong name is found
when the server starts and not in the middle of a scene. tests/test_eggs_view.py compares the
result with the real tables of the browser.
"""
import re
from functools import lru_cache
from pathlib import Path

from activities.items import ITEMS
from world.places import SPOTS

WEB = Path(__file__).resolve().parents[2]/'web'
# One entry of a table of pictures: `name: [width, height, ...`, `name: { size...`, `name = [...`
# or the name of a function or picture made elsewhere. Settings such as `lit: 1` do not count.
PICTURE = r"\b%s'?(?:\s*[:=]\s*(?:\[\s*\d+,\s*\d+,\s*-?\d+,|\{\s*(?:paint|size)\b)|:\s*[A-Za-z_]\w*\s*[(,}\n])"


@lru_cache(None)
def source(*names):
    return '\n'.join(path.read_text(encoding='utf-8') for name in names for path in sorted(WEB.glob(name)))


@lru_cache(None)
def looks():
    """How many people there are to choose from, or None when the table is written differently."""
    table = re.search(r'PEOPLE = \[(.*?)^\]', source('trainer_art.js'), re.S | re.M)
    return len(re.findall(r'^ *someone\(', table[1], re.M)) or None if table else None


@lru_cache(None)
def outfits():
    tables = re.findall(r'(?:OUTFIT_LOOKS|COSTUMES|FOLK_LOOKS)(?: = |, )\{(.*?)^\}', source('trainer_art.js', 'outfit_art.js', 'tide_folk_looks.js', 'lake_folk_looks.js', 'maps/maple_bridge_looks.js'), re.S | re.M)
    return {name for table in tables for name in re.findall(r'^  (\w+): ?(?:\{|wear\()', table, re.M)}


@lru_cache(None)
def pictured(kind):
    """Whether there is a picture of this name (KINDS of web/map_props.js)."""
    return bool(re.search(PICTURE % re.escape(kind), source('map_props.js', 'maps/*.js')))


def drawn(egg, prop):
    """Whether a map file draws this thing of the egg in every state (its part `eggs`)."""
    return bool(re.search(r"""['"`]%s\.%s['"`]""" % (re.escape(egg), re.escape(prop)), source('maps/*.js')))


def gift(item, count):
    return (item == 'coins' or item in ITEMS) and type(count) is int and count > 0


def place(key, z):
    """Whether this place can be in this zone. Guests are only known by the story that brings them."""
    if key in SPOTS:
        return SPOTS[key]['z'] == z or key == 'raikou'  # it follows the storm
    from stories.registry import EPISODES  # which hands its eggs over
    return any(key in (e.places or ()) or key in (e.talks or ()) for e in EPISODES)
