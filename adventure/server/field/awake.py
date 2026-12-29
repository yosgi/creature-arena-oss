"""Whom the story waits for: one rule for every scene that two may watch.

A trainer whose connection is lost, or who has pressed nothing for AWAY seconds (with a menu open, before a
result, or just standing there), holds up nobody. The story goes on with the friend, nothing of theirs is closed,
and what they missed is told to them later (both.py): these are the seconds that talks for both use as well.
With nobody awake beside them there is no hurry, so then they are waited for as before.
"""
from field.together import AWAY
from i18n import say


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


def ask_once_more(f, i, key, cmd, theirs):
    """The friend has answered this question otherwise and is not there now. True the first time that trainer i would
    settle it: their page then says what the friend wants, and only the same answer again counts."""
    mark = key, cmd, theirs
    if theirs in (None, cmd) or f.solo or has_a_say(f, i) or f.once_more[i] == mark:
        f.once_more[i] = None
        return False
    f.once_more[i] = mark
    return True


def once_more(f, i, key):
    """The line for the page of this question while trainer i is asked again, or nothing."""
    mark = f.once_more[i]
    if not mark or mark[0] != key or has_a_say(f, i):
        return ()
    return (('旁白', say('{name}这会儿不在。你还想这么定，就再选一次。', name=f.partner_name(i))),)


def overruled(f, i, cmd, theirs):
    """Whether the friend, who is not there, had wanted something else: they are told what became of it."""
    return theirs not in (None, cmd) and not f.solo and not has_a_say(f, i)


def tell_overruled(f, i, wish):
    text = say('你不在的时候，{name}定下来了：{wish}。', name=f.partner_name(1-i), wish=wish)
    f.decided[1-i].append(text)
    f.big(1-i, text)


def waits_for(f, i):
    """Whether a step of the story waits until this trainer has free hands."""
    if f.offline[i] or f.solo and i:
        return False
    j = 1-i
    return awake(f, i) or not (awake(f, j) and f.players[j]['region'] == f.players[i]['region'])
