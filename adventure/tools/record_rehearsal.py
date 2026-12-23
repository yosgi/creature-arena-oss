"""Records web/battle_rehearsal.json, the short sample battle that the arena plays unseen while the
loading screen is up (web/battle.html), so that the first real battle does not stop to load its
scene and compile its shaders.

Run it again after changing the battle snapshot:
    PROLOGUE_GODOT=godot python3 adventure/tools/record_rehearsal.py
"""
import asyncio
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT/'web/battle_rehearsal.json'
sys.path.insert(0, str(ROOT/'server'))

PACKETS = 26  # more would only make the loading screen longer


def pick(frames):
    """The packets that first show each kind of event, plus the next one, which draws its effect."""
    seen, keep = set(), {0, 1, len(frames)-1}
    for i, frame in enumerate(frames):
        kinds = {event['type'] for event in frame['events']}
        if kinds-seen and len(keep) < PACKETS-1:
            keep |= {i, min(i+1, len(frames)-1)}
        seen |= kinds
    return [frames[i] for i in sorted(keep)]


async def record():
    from battle.encounter import REQUIREMENTS, member
    from battle.bridge import Match
    from battle.trials import set_parties
    from creatures.field_data import unit
    from world.regions import Z
    # A gym-level pair: energy, projectiles, dashes and lasting effects all appear.
    sides = [[unit(member(key, 30, Z('tide_town')))] for key in ('charmander', 'squirtle')]
    game = Match([[side[0]['family']] for side in sides], True, opponents=[],
                 gates=[list(REQUIREMENTS), list(REQUIREMENTS)])
    game.spec['field'] = [side[0] for side in sides]
    set_parties(game, sides)
    game.assist = [True, True]
    game.meta.update(loaded=[True, True], mounted=[True, True], count=0)
    frames = []
    while not game.winner:
        await game.advance()
        # As the page receives them (web/game/arena.js).
        frames.append(dict(json.loads(json.dumps(game.frames[0])), id='rehearsal',
                           evolutionLocked=True, battleMusic='battle'))
    await asyncio.sleep(.5)  # the process ends by itself
    return frames

if __name__ == '__main__':
    chosen = pick(asyncio.run(record()))
    OUT.write_text(json.dumps(chosen, ensure_ascii=False, separators=(',', ':'))+'\n')
    print(len(chosen), 'packets,', OUT.stat().st_size, 'bytes')
