"""The misty woods while the two cannot see each other: nobody waits with nothing to do, and nobody waits for
ever.

Whoever has had their talk first sends the drifted little ones home or gathers the hair of the fox, and rings a
bell of the road, which the friend hears with its direction. When the friend stays away, has put the controller
down or takes long, they may have the other talk as well; the first to arrive has it. Nothing here is needed to
go on, and only what was found is saved.
"""
from math import dist

from field.together import AWAY
from i18n import say
from stories.fog_data import (
    BELLS, GATHERED, HAIR, HEARD, HOME, LEAD, MATE_GRACE, MAY_GO, PATIENCE, RUNG, SENT_HOME, STRAYS, THIN,
    TUFTS, WOODS)
from world.places import heading
from world.regions import center


class FogApart:
    """Mixed into FogStory."""

    def init_fog_apart(self):
        self.fog_waited = [None, None]  # since when each trainer has been done and waits
        self.fog_going = [False, False]  # who may have the other talk as well
        self.fog_rung = None  # (when, seat, bell) of the last bell while apart

    def fog_waits(self, i):
        """This trainer has had a talk and the other one is still to come."""
        return bool(not self.solo and self.fog_on() and THIN not in self.flags and self.fog_met(i)
                    and not all(flag in self.flags for flag in HEARD.values()))

    def fog_may_go(self, i):
        return self.fog_waits(i) and self.fog_going[i]

    def fog_task_open(self, key):
        flag, keys = (HOME, STRAYS) if key in STRAYS else (HAIR, TUFTS)
        return self.fog_on() and THIN not in self.flags and str(keys.index(key)) not in self.flags.get(flag, '')

    def tick_fog_apart(self, here):
        for i in (0, 1):
            if not (i in here and self.fog_waits(i)):
                self.fog_waited[i], self.fog_going[i] = None, False
                continue
            if self.fog_waited[i] is None:
                self.fog_waited[i] = self.now
            j = 1-i
            present = j in here
            idle = present and self.now-self.pressed_at[j] >= AWAY
            gone = not present and self.now-max(self.fog_mate_at[i], self.fog_waited[i]) >= MATE_GRACE
            late = self.now-self.fog_waited[i] >= PATIENCE
            if (gone or idle or late) and not self.fog_going[i]:
                self.fog_going[i] = True
                self.changes[i] += 1
                self.notice(i, MAY_GO[next(k for k in HEARD if HEARD[k] not in self.flags)])
        if self.fog_apart():
            self.fog_hear_bells()

    def fog_hear_bells(self):
        """Any bell of the road that one of them rings is heard by the other, with where it comes from."""
        for bell in BELLS:
            i, at = self.play_by.get(bell[0], (None, -99))
            if i is None or self.now-at > 1 or self.fog_rung and self.fog_rung[0] >= at:
                continue
            self.fog_rung = at, i, bell[0]
            p = self.players[1-i]
            there = center(*bell[1:])
            if not self.offline[1-i] and dist(p['pos'], there) > 60:
                self.notice(1-i, say(RUNG, bearing=heading(p['pos'], there)), 'shopBell')

    def fog_touch(self, i, key):
        """Things done by simply arriving, without a panel."""
        if key not in STRAYS and key not in TUFTS:
            return False
        flag, keys, words = (HOME, STRAYS, SENT_HOME) if key in STRAYS else (HAIR, TUFTS, GATHERED)
        if self.fog_task_open(key) and self.fog_seat_visible(i, key):
            found = self.flags.get(flag, '')
            self.flags[flag] = found+str(keys.index(key))
            self.want_save = True
            if key in STRAYS:
                self.fog_act(key)
            self.notice(i, words[len(found)], 'confirm' if len(found) == 2 else 'rustle')
        return True

    def fog_task_kind(self, i):
        return STRAYS if self.fog_met(i) == LEAD else TUFTS

    def fog_task_near(self, i):
        """The nearest thing this waiting trainer can still do, or None."""
        from world.places import SPOTS
        p = self.players[i]
        if p['region'] != WOODS:
            return None
        left = [k for k in self.fog_task_kind(i) if self.fog_task_open(k)]
        return min(left, key=lambda k: dist(p['pos'], center(SPOTS[k]['x'], SPOTS[k]['y'])), default=None)
