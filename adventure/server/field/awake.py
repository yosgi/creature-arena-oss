"""Whom the story waits for: one rule for every scene that two may watch.

A trainer whose connection is lost, or who has pressed nothing for AWAY seconds (with a menu open, before a
result, or just standing there), holds up nobody. The story goes on with the friend, nothing of theirs is closed,
and what they missed is told to them later (both.py): these are the seconds that talks for both use as well.
With nobody awake beside them there is no hurry, so then they are waited for as before.
"""
from field.together import AWAY


def awake(f, i):
    """Whether this trainer is connected and has the controller in hand. The companion of a single player never has."""
    return not (f.offline[i] or f.solo and i) and f.now-f.pressed_at[i] < AWAY


def dozes(f, i):
    """Whether the friend of trainer i plays on while i has put the controller down: then i says nothing."""
    return not f.solo and awake(f, 1-i) and not awake(f, i)


def has_a_say(f, i):
    """Whether what trainer i answers for both waits for the friend's answer, wherever the friend is. In a battle one
    presses nothing here and is there all the same."""
    j = 1-i
    return not (f.solo or f.offline[j]) and bool(f.fights[j] or awake(f, j))


def waits_for(f, i):
    """Whether a step of the story waits until this trainer has free hands."""
    if f.offline[i] or f.solo and i:
        return False
    j = 1-i
    return awake(f, i) or not (awake(f, j) and f.players[j]['region'] == f.players[i]['region'])
