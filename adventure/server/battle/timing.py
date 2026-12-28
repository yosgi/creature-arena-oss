"""Timed presses in a battle: who may be asked, and their setting.

The rules and every decision are in the referee (scripts/battle/timed_press.gd). Here a press is
only checked for its form, and each trainer's setting and experience are passed on.
"""
from math import isfinite

from field.awake import dozes

MODES = ('on', 'wide', 'off')


def clean(value):
    """A press as the page sent it, or None. prompt: number of the prompt; off: how many seconds
    after the moment it was pressed on that screen, negative before it.
    """
    if not isinstance(value, dict):
        return None
    prompt, off = value.get('prompt'), value.get('off')
    if type(prompt) is not int or not 0 < prompt < 1 << 31:
        return None
    if type(off) not in (int, float) or not isfinite(off) or abs(off) > 10:
        return None
    return dict(prompt=prompt, off=off)


def choose(player, mode):
    """The trainer's own setting; it also holds in the battle that is on."""
    if isinstance(mode, str) and mode in MODES:
        player['timing'] = mode


def prepare(field, fight):
    """Before a step: the setting of each seat, in the order of the referee's seats.

    Whoever had put the controller down when the battle began is not asked until they touch anything.
    Only then: a battle needs no press, so somebody who watches one for minutes has not gone.
    """
    resting = fight.game.resting
    for side, seat in enumerate(fight.seats):
        player, pressed = field.players[seat], field.pressed_at[seat]
        if seat not in resting:
            resting[seat] = pressed if dozes(field, seat) else None
        elif resting[seat] != pressed:
            resting[seat] = None
        fight.game.timing[side] = None if resting[seat] is not None else dict(
            mode=player.get('timing', 'on'), known=bool(player.get('timed')))


def settle(field, fight):
    """After a step: remember who has pressed in time once, so the first explanation is not shown
    again.
    """
    for side in fight.game.timed:
        if side < len(fight.seats):
            player = field.players[fight.seats[side]]
            if not player.get('timed'):
                player['timed'] = True
                field.want_save = True
