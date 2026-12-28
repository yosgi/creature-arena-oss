"""The misty woods while the two cannot see each other: nobody waits with nothing to do, and nobody waits for
ever.

Whoever has had their talk first sends the drifted little ones home or gathers the hair of the fox, and rings a
bell of the road, which the friend hears with its direction. When the friend stays away, has put the controller
down or takes long, they may have the other talk as well; the first to arrive has it. Nothing here is needed to
go on, and only what was found is saved.
"""
from math import dist

from field.awake import awake
from i18n import say
from stories.fog_data import (
    AGAIN_HERE, BELLS, ENTER, GATHERED, GRANNY, HAIR, HEARD, HOME, LEAD, LOST_AT, MATE_GRACE, MAY_GO, PATIENCE, RUNG, SENT_HOME, STRAYS, THIN,
    TUFTS, WOODS)
from world.places import heading
from world.regions import TILE, center, route


# The mist that takes them: it rises over the whole picture, they are somewhere else under it, and it lifts.
AGAIN_SEEN = 'fog_together'  # the two have greeted each other again
COVER, HOLD, LIFT = 1.7, .9, 2.2
BLINK = 4  # seconds a friend who stands on the bridge has to come back, before the other one is told to be alone
READING = 60  # seconds the last of the two talks may stay open before the mist thins all the same
STUCK = 25  # seconds after which the mist takes whoever still stands at the bridge, whatever keeps them
SLOWER = 6  # seconds a trainer who has read it waits for the friend who still reads
CROSSING = 20  # seconds the two may read before it rises in any case
THERE = 1.9  # playing alone: seconds until the mist has shown the other side, before anybody speaks
LIFTED, MET = 1.7, 9  # until it has lifted again and the companion comes walking; and when they are together at the latest
CALLS, ANSWERED, CALLED = 9, 4*TILE, 45  # playing alone: seconds between two calls of the companion's bell, how near it one has
# come to answer it, and after how many seconds the story goes on in any case
IN_SIGHT = 5*TILE  # two players greet each other from here
BESIDE = 3.4*TILE  # she stops three cells away (field/walking.py)
AWAY_FROM = 8*TILE  # how far out of the mist she comes
ENTRY, BY_THE_BRIDGE = (5, 24), 9*TILE  # nobody is taken from further inside, as in a save from before
PARTED = {LEAD: (30, 20), GRANNY: (10, 14)}  # some steps from each of the two talks


class FogApart:
    """Mixed into FogStory."""

    def init_fog_apart(self):
        self.fog_parting = {}  # seat -> since when the mist takes this trainer
        self.fog_came = None  # since when the two are on the way in together
        self.fog_read = None  # since when one of them has read the talk at the bridge
        self.fog_over = None  # playing alone: since when the view goes over to the companion
        self.fog_call = None  # playing alone: [since when the companion rings, bell, last ring]
        self.fog_meet = None  # and since when the two find each other again
        self.fog_answer = None  # (when, who) answers once the two have found each other again
        self.fog_blinked = None  # since when a friend in the woods has been without a connection
        self.fog_stood = [None, None]  # since when each trainer has been at the bridge
        self.fog_told_at = None  # since when both talks have begun
        self.fog_left = [None, None]  # where each trainer lost the connection while apart
        self.fog_waited = [None, None]  # since when each trainer has been done and waits
        self.fog_going = [False, False]  # who may have the other talk as well
        self.fog_rung = None  # (when, seat, bell) of the last bell while apart

    # ---- How they lose each other ----
    def fog_crossing(self):
        """The two have come off the bridge side by side, and the mist has not taken them yet."""
        return self.fog_came is not None

    def fog_at_bridge(self, i):
        """In the woods by the bridge, and the mist has not taken this trainer yet."""
        p = self.players[i]
        return bool('fog_parted' not in self.seen[i] and not self.fog_met(i) and THIN not in self.flags
                    and p['region'] == WOODS and dist(p['pos'], center(*ENTRY)) < BY_THE_BRIDGE)

    def fog_lost(self, i):
        """This trainer has said the words at the bridge, and still stands there. fog_due: said since the mist takes
        people away, so that nobody of an older save is swept off when they pass the bridge once more."""
        return bool('fog_due' in self.seen[i] and self.fog_at_bridge(i) and self.fog_free(i))

    def fog_arrives(self, i):
        """From the first step off the bridge until the mist has taken them, this belongs to the story: a press that
        was meant for the way out would close the talk before the page has shown it."""
        if self.fights[i] or self.results[i] or not self.fog_at_bridge(i):
            return False
        return 'fog_due' in self.seen[i] or (ENTER not in self.seen[i] and (self.fog_on() or self.fog_waiting())
                                             and self.fog_free(i))

    def fog_halt(self, i):
        """The feet only: Field.stop would also close what this trainer still reads."""
        self.paths[i].clear()
        self.walk_to[i] = self.errand[i] = self.axis[i] = None
        self.dash[i] = False
        self.players[i]['moving'] = False

    def fog_blink(self):
        """Whether the friend in the woods has only just lost the connection: a talk for two waits for them so long."""
        gone = [i for i in (0, 1) if not self.solo and self.offline[i] and self.players[i]['region'] == WOODS]
        if len(gone) != 1:
            self.fog_blinked = None
            return False
        if self.fog_blinked is None:
            self.fog_blinked = self.now
        return self.now-self.fog_blinked < BLINK

    def fog_part(self, here):
        together = self.solo or len(here) == 2
        if self.fog_came is None and together and not any(ENTER in self.seen[i] for i in here) and all(map(self.fog_free, here)):
            self.fog_came = self.now
        for i in (0, 1):
            if not (i in here and 'fog_due' in self.seen[i] and self.fog_arrives(i)):
                self.fog_stood[i] = None
            elif self.fog_stood[i] is None:
                self.fog_stood[i] = self.now
        stuck = [i for i in here if self.fog_stood[i] is not None and self.now-self.fog_stood[i] > STUCK]
        done = [i for i in here if i not in self.fog_parting and (self.fog_lost(i) or i in stuck)]
        if self.fog_came is None:
            self.fog_read = None
            taken = done
        else:
            # Together: when both have read it. The mist waits a little for the slower one, and never for long.
            if done and self.fog_read is None:
                self.fog_read = self.now
            late = self.now-self.fog_came > CROSSING or self.fog_read is not None and self.now-self.fog_read > SLOWER
            reading = [i for i in here if 'fog_parted' not in self.seen[i] and i not in done]
            taken = here if late or done and not (reading and together and not self.solo) else []
        for i in taken:
            if i not in self.fog_parting and 'fog_parted' not in self.seen[i]:
                self.fog_parting[i] = self.now
                self.fog_halt(i)
        if self.fog_came is not None and not self.fog_parting and not together:
            self.fog_came = None  # one of them has gone back or lost the connection
        for i, at in list(self.fog_parting.items()):
            if self.now-at >= COVER and 'fog_parted' not in self.seen[i]:
                self.fog_carry(i)
            if self.now-at >= COVER+HOLD+LIFT:
                del self.fog_parting[i]

    def fog_carry(self, i):
        """Under the white: one is in the middle of the wood, the other at its edge."""
        p, q = self.players[i], self.players[1-i]
        self.seen[i]['fog_parted'] = 1
        self.seen[i].pop('fog_due', None)
        self.fog_came = None
        self.want_save = True
        for n in (0, 1):
            self.changes[n] += 1
        if p['region'] != WOODS or self.fights[i] or dist(p['pos'], center(*ENTRY)) > BY_THE_BRIDGE:
            return
        place = LEAD if i == 0 else GRANNY
        other = GRANNY if place == LEAD else LEAD
        near = lambda key: q['region'] == WOODS and not self.solo and dist(q['pos'], center(*PARTED[key])) < 8*TILE
        if HEARD[place] in self.flags and HEARD[other] not in self.flags or near(place) and not near(other):
            place, other = other, place
        self.fog_halt(i)
        p.update(pos=center(*PARTED[place]), face=4, moving=False)
        if self.solo:
            self.fog_halt(1)
            q.update(region=WOODS, pos=center(*PARTED[other]), moving=False)
        self.fog_left[i] = None
        self.notice(i, LOST_AT[place])

    def fog_swept(self, i):
        """Nobody walks while the mist covers everything."""
        return i in self.fog_parting and self.now-self.fog_parting[i] < COVER+HOLD

    # ---- Playing alone: the other side, and the way back ----
    def fog_listen(self):
        """The companion rings a bell of the road. True once the player has gone there or has rung back; whoever
        does neither is found all the same."""
        p = self.players[0]
        if self.fog_call is None:
            other = GRANNY if self.fog_met(0) == LEAD else LEAD
            far = [b for b in BELLS if dist(p['pos'], center(*b[1:])) > ANSWERED] or BELLS
            bell = min(far, key=lambda b: dist(center(*PARTED[other]), center(*b[1:])))
            self.fog_call = [self.now, bell, -99]
        since, bell, last = self.fog_call
        there = center(*bell[1:])
        rang = any(self.play_by.get(b[0], (0, -99))[1] >= since for b in BELLS)
        if rang or dist(p['pos'], there) <= ANSWERED or self.now-since >= CALLED:
            return True
        if self.now-last >= CALLS:
            self.fog_call[2] = self.now
            self.fog_rung = self.now, 1, bell[0]
            self.notice(0, say(RUNG, bearing=heading(p['pos'], there)), 'shopBell')
        return False

    def fog_go_over(self):
        """True once the picture has arrived where the companion is."""
        if self.fog_over is None:
            self.fog_over = self.now
            self.fog_halt(0)
            self.changes[0] += 1
        return self.now-self.fog_over >= THERE

    def fog_come_back(self):
        """The companion stands a little way off in the thinning mist, on the way from where she was."""
        p, q = self.players
        self.fog_meet = self.now
        for i in (0, 1):
            self.fog_halt(i)
        other = GRANNY if self.fog_met(0) == LEAD else LEAD
        walls, spot = self.walls(1, WOODS), None
        at, left = p['pos'], AWAY_FROM
        way = (route(p['pos'], center(*PARTED[other]), WOODS, True, walls)
               or route(center(*PARTED[self.fog_met(0) or LEAD]), center(*PARTED[other]), WOODS, True, walls))
        for to in way[::-1]:
            far = dist(at, to)
            if far >= left:
                spot = [a+(b-a)*left/far for a, b in zip(at, to)]
                break
            at, left = to, left-far
        q.update(region=WOODS, pos=spot or list(at), moving=False)

    def fog_found(self):
        """Whether the companion has come to the player's side."""
        p, q = self.players
        since = self.now-self.fog_meet
        return since > MET or since > LIFTED and not q['moving'] and dist(p['pos'], q['pos']) < BESIDE

    def fog_see_again(self, here):
        """Two players who stand beside each other for the first time since they lost each other say so. While one of
        them has put the controller down it waits: speak_up would give both lines to the other."""
        if self.fog_answer and self.now >= self.fog_answer[0]:
            seat, self.fog_answer = self.fog_answer[1], None
            if self.players[seat]['region'] == WOODS and awake(self, seat):
                self.speak_up(seat, AGAIN_HERE[1])
        if (self.solo or len(here) < 2 or AGAIN_SEEN in self.flags
                or not all(self.fog_free(i) and awake(self, i) for i in here)
                or dist(self.players[0]['pos'], self.players[1]['pos']) > IN_SIGHT):
            return
        self.flags[AGAIN_SEEN] = '1'
        self.want_save = True
        first = 0 if self.players[0]['moving'] or not self.players[1]['moving'] else 1  # whoever comes speaks first
        self.fog_answer = self.speak_up(first, AGAIN_HERE[0])+.2, 1-first

    def fog_led(self, i):
        """The story shows something and nobody walks by themselves."""
        if self.fog_over is not None:
            return True
        return self.fog_meet is not None and (i == 0 or self.now-self.fog_meet < LIFTED)

    def fog_waits(self, i):
        """This trainer has had a talk, and the friend has yet to have or to finish theirs."""
        return bool(not self.solo and self.fog_on() and THIN not in self.flags and self.fog_met(i))

    def fog_read_enough(self):
        """Both talks have begun long ago: a friend who sleeps over the last one keeps the page, and the mist thins."""
        if not all(flag in self.flags for flag in HEARD.values()):
            self.fog_told_at = None
            return False
        if self.fog_told_at is None:
            self.fog_told_at = self.now
        return not self.solo and self.now-self.fog_told_at >= READING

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
            idle = present and not awake(self, j)
            gone = not present and self.now-max(self.fog_mate_at[i], self.fog_waited[i]) >= MATE_GRACE
            late = self.now-self.fog_waited[i] >= PATIENCE
            if (gone or idle or late) and not self.fog_going[i] and not all(flag in self.flags for flag in HEARD.values()):
                self.fog_going[i] = True
                self.changes[i] += 1
                self.notice(i, MAY_GO[next(k for k in HEARD if HEARD[k] not in self.flags)])
        self.fog_come_again()
        if self.fog_apart():
            self.fog_hear_bells()

    def fog_come_again(self):
        """Whoever loses the connection walks behind the friend. Back again while they cannot see each other, they
        stand where they were."""
        for i in (0, 1):
            p = self.players[i]
            if self.offline[i]:
                if self.fog_left[i] is None and self.fog_apart():
                    self.fog_left[i] = list(p['pos'])
                continue
            at, self.fog_left[i] = self.fog_left[i], None
            if at and self.fog_apart() and not self.fights[i] and dist(p['pos'], at) > TILE:
                self.fog_halt(i)
                p.update(pos=at, moving=False)
                self.changes[i] += 1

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
