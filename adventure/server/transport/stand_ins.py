"""Stand-ins for creatures whose sprites are not installed: one figure per type.

The Pokémon sprites are a separate download (tools/install_art.py). Without them the story runs with
these figures, so that everybody can work on it. tools/stand_ins.py draws them.
"""
from pathlib import Path

from creatures.roster import read

FOLDER = Path(__file__).resolve().parents[2]/'web/stand_ins'
SIZE, FRAMES = 32, 12
COLORS = {
    'normal': '#c9bfa8', 'fire': '#f08a4b', 'water': '#6ba4e8', 'grass': '#7fc56b',
    'electric': '#f2cf4a', 'ice': '#9adbe3', 'fighting': '#c8604e', 'poison': '#a873c4',
    'ground': '#d3a765', 'flying': '#a9b8ee', 'psychic': '#ee86a8', 'bug': '#a9bf4a',
    'rock': '#b3a06a', 'ghost': '#8374b0', 'dragon': '#7a72e0', 'dark': '#7d6c66',
    'steel': '#a9b3c2', 'fairy': '#efaed0',
}


def types():
    """The first type of every form of the game."""
    return {form['id']: form.get('type')
            for path in ('data/roster_001_151.json', *read('data/roster_expansions.json')['packs'])
            for form in read(path).get('forms', [])}


def sheet(kind):
    return FOLDER/((kind if kind in COLORS else 'normal')+'.png')
