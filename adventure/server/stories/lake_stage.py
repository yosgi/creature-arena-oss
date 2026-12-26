"""What one sees happen at Starfall Lake: Suicune comes over the water, Ampharos walks home, two men in
black step out of the reeds, a net comes off, Lapras swims out and turns back (scenes 10 and 11).

One rule for all of it. The flags say how far the story is, and `lake_next` reads from them what comes
next, at every step and also after a restart: a scene to watch or a talk. So nothing is lost when somebody
closes a page or a connection breaks. Whoever is near stands and watches; every scene ends by the clock.
The server says what goes on since when, web/maps/starfall_lake_story.js moves the pictures.
"""
from math import dist

from stories.lake_data import (ASIDE, COMES, DRAGON_HOME, DRAGON_SPOT, EAST, FRONT, LAKE, MEN, NET_CELL,
                               OUT, POSTS, REEDS, STAGE, TIES, WATCH, WATER)
from stories.scenes import watches
from world.regions import TILE, cell, center, route

SEEN = 'lake_seen'  # Suicune has come to the boardwalk
HOME = 'lake_home'  # Ampharos is on its way back to the lighthouse
HEARD = 'lake_heard'  # they were told about the noise at the spring
CAME = 'lake_men'  # the men in black: 'out', 'beaten', 'gone'
KNOT = ('lake_knot0', 'lake_knot1')
SWUM = 'lake_swum'  # Lapras swam out and came back
ASKED = 'lake_above'  # they wondered who is above the men in black
FIRST, NET, AFTERMATH, HEAR = 'lake_first', 'lake_net', 'lake_aftermath', 'lake_hear'
GIVEN_UP, FREED, RESCUE, WELCOME, WONDER = 'lake_give_up', 'lake_loose', 'lake_rescue', 'lake_welcome', 'lake_wonder'

GAIT = dict(come=78, home=46, men=52, off=74)  # pixels per second
PAUSE = 1.1  # seconds they stand before the first word
TIE = 2.2  # seconds a knot takes
LENGTH = dict(loose=4.2, swim=6.4)
LEAVES = 7  # seconds Suicune takes back to the island; nobody has to wait for it
NEAR = 11*TILE  # whoever is this near watches
STEP = 92  # pixels per second to one's place
LATE = 6  # seconds after which a scene no longer waits for whoever walks to their place


def way(*cells):
    return [center(*c) for c in cells]


def long(path):
    return sum(dist(a, b) for a, b in zip(path, path[1:]))


def on_foot(a, b):
    """The way between two cells, in walking order."""
    path = route(center(*a), center(*b), LAKE, travel=True)
    return [center(*a), *reversed(path)] if path else way(a, b)


class LakeStage:
    """Mixed into LakeStory."""

    def init_lake_stage(self):
        self.lake_scene = None  # dict(kind, at, till, holds, seats, paths): what is to be seen now
        self.lake_left = -99  # when Suicune went back to the island
        self.lake_go = [None, None]  # on the way to one's place: dict(path, face, till)
        self.lake_ties = [None, None]  # who unties each knot: dict(seat, at)

    # ---- Who is there ----
    def lake_people(self):
        """The trainers at the lake, the companion of a single player included."""
        return [i for i in range(2) if self.players[i]['region'] == LAKE and (not self.offline[i] or self.solo and i)]

    def lake_free(self, i):
        p = self.players[i]
        return bool(p['region'] == LAKE and not p.get('ride') and not self.fights[i] and not self.results[i]
                    and not p.get('battling') and not self.lake_rides[i] and not self.life.lines[i]
                    and (self.solo and i or not self.offline[i]))

    def lake_near(self, i, spot, far=NEAR):
        return self.players[i]['region'] == LAKE and dist(self.players[i]['pos'], center(*spot)) < far

    def lake_calm(self, i):
        """Whether a scene may begin before the eyes of this trainer now."""
        return bool(self.lake_free(i) and not self.panel[i] and not self.life.talk[i] and not self.lurk[i]
                    and not self.in_menu(i) and self.unseen[i] <= self.now and not self.rest[i] and not self.egg_scene)

    def lake_audience(self, spot):
        """The seats that watch what happens at this cell, or [] while nobody can, or a friend beside
        them still has their hands full."""
        humans = [0] if self.solo else [i for i in self.lake_people() if self.lake_near(i, spot)]
        if not humans or not all(self.lake_near(i, spot) and self.lake_calm(i) for i in humans):
            return []
        return [0, 1] if self.solo else humans

    # ---- Scenes ----
    def lake_play(self, kind, seats, till, holds=None, **more):
        self.lake_scene = dict(kind=kind, at=self.now, till=self.now+till, seats=list(seats),
                               holds=self.now+(till if holds is None else holds), **more)
        for i in seats:
            self.stop(i)
            self.changes[i] += 1
        self.refresh = 0

    def lake_walk(self, i, goal, face):
        """Lead a trainer to their place on foot, never by a jump. Whoever cannot get there stays."""
        p, z = self.players[i], LAKE
        path = route(p['pos'], center(*goal), z, travel=True, blocked=self.walls(i, z))
        if path and long([p['pos'], *reversed(path)]) < NEAR:
            self.lake_go[i] = dict(path=path, face=face, till=self.now+LATE)
        else:
            p['face'] = face

    def tick_lake_walk(self, dt):
        for i, go in enumerate(self.lake_go):
            if not go:
                continue
            p = self.players[i]
            if not self.lake_free(i) or self.now > go['till']:
                self.lake_go[i] = None
                p['moving'] = False
                continue
            left = STEP*dt
            while go['path'] and left > 0:
                (x, y), (u, v) = p['pos'], go['path'][-1]
                far = dist((x, y), (u, v))
                if far <= left:
                    p['pos'] = list(go['path'].pop())
                else:
                    p.update(pos=[x+(u-x)*left/far, y+(v-y)*left/far], face=self.lake_heading(u-x, v-y))
                left -= far
            p['moving'] = bool(go['path'])
            if not go['path']:
                self.lake_go[i] = None
                p['face'] = go['face']
                self.changes[i] += 1

    @staticmethod
    def lake_heading(dx, dy):
        from field.movement import direction
        return direction(dx, dy)

    def lake_held(self, i):
        s = self.lake_scene
        return bool(self.lake_rides[i] or self.lake_go[i] or s and i in s['seats'] and self.now < s['holds']
                    or any(tie and tie['seat'] == i for tie in self.lake_ties))

    def lake_scenes(self):
        """What goes on now, as (name, since when, cell)."""
        out = []
        if self.lake_scene:
            s = self.lake_scene
            out.append((s['kind'], s['at'], dict(come=FRONT, home=DRAGON_SPOT).get(s['kind'], NET_CELL)))
        out += [('tie%d' % n, tie['at'], NET_CELL) for n, tie in enumerate(self.lake_ties) if tie]
        return out

    def lake_playing(self):
        """(LAKE,) while something is to be seen or the next part is about to begin (`playing` in episode.py)."""
        return (LAKE,) if self.lake_people() and (self.lake_scenes() or self.lake_pending()) else ()

    def lake_pending(self):
        """Whether the last words of the rescue are still to come to somebody at the lake: no news now."""
        return NET in self.flags and ASKED not in self.flags and any(
            self.players[i]['region'] == LAKE and not self.offline[i] for i in self.team(0))

    def lake_hush(self, i):
        here = self.players[i]['region'] == LAKE
        near = [watches(self, 'lake:'+name, at, i, dist(self.players[i]['pos'], center(*spot)) if here else 1e9)
                for name, at, spot in self.lake_scenes()]
        return any(near)

    # ---- What comes next ----
    def lake_open(self, key, flag, spot, far=NEAR):
        """The story tells this talk now, to whoever is there; both hear it (field/both.py)."""
        i = next((n for n in self.team(0) if self.lake_near(n, spot, far) and self.lake_calm(n)), None)
        if i is None:
            return
        self.flags[flag] = '1'
        self.want_save = True
        self.tide_open(i, key)

    def lake_reads(self, *keys):
        """Whether somebody here still reads one of these, or is about to."""
        return any(self.attends(i, key) for i in self.team(0) for key in keys if not self.offline[i])

    def lake_next(self):
        if not self.tide_story['active'] or self.lake_scene or any(self.lake_go) or any(self.lake_ties):
            return
        flags = self.flags
        if FIRST not in flags:
            return self.lake_meets()
        if HOME not in flags:
            if not self.lake_reads(AFTERMATH) and not any(self.results):
                self.lake_dragon_leaves()
            return
        if NET not in flags:
            if HEARD not in flags:
                return self.lake_open(HEAR, HEARD, DRAGON_SPOT, far=1e9)
            if self.lake_reads(HEAR):
                return
            if flags.get(CAME) == 'beaten' and not self.lake_reads(GIVEN_UP) and not any(self.results):
                return self.lake_men_leave()
            if flags.get(CAME) == 'gone' and all(k in flags for k in KNOT):
                return self.lake_net_off()
            if CAME not in flags:
                return self.lake_men_come()
            return
        if SWUM not in flags:
            if flags.get('lake_freed') != '1':
                return self.lake_open(FREED, 'lake_freed', NET_CELL)
            if not self.lake_reads(FREED):
                self.lake_swims()
        elif ASKED not in flags and not self.lake_reads(RESCUE, WELCOME) and not any(self.gains_shown()):
            self.lake_open(WONDER, ASKED, NET_CELL, far=1e9)

    def gains_shown(self):
        """The card of a new partner is still on the screen."""
        return [self.now-(self.gains[i] or (0, -9))[1] < 3 for i in self.team(0)]

    # ---- Scene 10 ----
    def lake_on_stage(self, i):
        x, y = cell(self.players[i]['pos'])
        return self.players[i]['region'] == LAKE and STAGE[0] <= x <= STAGE[2] and STAGE[1] <= y <= STAGE[3]

    def lake_meets(self):
        """They see the lake first. On the boardwalk Suicune comes to them, over the water."""
        if any(page and page[0] == FIRST for page in self.panel):
            self.flags.setdefault(SEEN, '1')  # they are talking to it already, so it need not come again
        if FIRST in self.busy_sites:
            return
        who = next((i for i in self.team(0) if self.lake_on_stage(i) and not self.offline[i]), None)
        if who is None or SEEN in self.flags:
            return
        if self.players[who].get('ride'):
            if (self.players[who]['ride'] or {}).get('ph') == 'ride':
                self.act(who, 'interact', {'ride': 'off'})
            return
        seats = self.lake_audience(FRONT)
        if who not in seats:
            return
        for i in seats:
            self.lake_walk(i, WATCH[i], 4)
        path = way(*COMES)
        self.lake_play('come', seats, long(path)/GAIT['come']+PAUSE, path=path)

    def lake_came(self, seats):
        self.flags[SEEN] = '1'
        self.want_save = True
        i = next((n for n in seats if not (self.solo and n) and self.lake_free(n) and not self.panel[n]), None)
        if i is not None:
            self.tide_open(i, FIRST)

    def lake_dragon_here(self):
        """Ampharos is at the lake from the battle until it has walked home; meanwhile it is not at the
        lighthouse."""
        return bool(FIRST in self.flags and HOME not in self.flags
                    or self.lake_scene and self.lake_scene['kind'] == 'home')

    def lake_dragon_leaves(self):
        """It turns round and walks back along the boardwalk; they look after it for a moment."""
        seats = [i for i in self.lake_people() if self.lake_near(i, DRAGON_SPOT)]
        if seats and not all(self.lake_calm(i) for i in seats if not (self.solo and i)):
            return
        self.flags[HOME] = '1'
        self.want_save = True
        if seats:
            path = on_foot(DRAGON_SPOT, DRAGON_HOME)
            self.lake_play('home', seats, min(14, long(path)/GAIT['home']+.6), holds=3.4, path=path)
            for i in seats:
                self.players[i]['face'] = 2

    # ---- Scene 11 ----
    def lake_men_come(self):
        """They come out as soon as somebody is at the net."""
        if not any(self.lake_near(i, NET_CELL, 5*TILE) for i in self.team(0) if not self.offline[i]):
            return
        seats = self.lake_audience(NET_CELL)
        if not seats:
            return
        for i in seats:
            self.lake_walk(i, ASIDE[i], 4)
        paths = [on_foot(a, b) for a, b in zip(REEDS, MEN)]
        self.lake_play('men', seats, max(2.4, max(map(long, paths))/GAIT['men']+.5), paths=paths)

    def lake_men_out(self, seats):
        self.flags[CAME] = 'out'
        self.want_save = True
        i = next((n for n in seats if not (self.solo and n) and self.lake_free(n) and not self.panel[n]), None)
        if i is not None:
            self.tide_open(i, NET)

    def lake_men_leave(self):
        near = [i for i in self.lake_people() if self.lake_near(i, NET_CELL)]
        if near and not all(self.lake_calm(i) for i in near if not (self.solo and i)):
            return
        self.flags[CAME] = 'gone'
        self.want_save = True
        if near:
            paths = [on_foot(a, b) for a, b in zip(MEN, EAST)]
            self.lake_play('off', near, min(12, max(map(long, paths))/GAIT['off']+.4), holds=2.4, paths=paths)

    def lake_knots(self):
        """The knots that are still tied and may be untied now."""
        if self.flags.get(CAME) != 'gone' or NET in self.flags or self.lake_scene:
            return []
        return [n for n in (0, 1) if KNOT[n] not in self.flags and not self.lake_ties[n]]

    def lake_untie(self, i, n):
        """One knot each. Alone, the companion walks round and takes the other one."""
        if n not in self.lake_knots() or not self.lake_free(i) or self.lake_go[i]:
            return
        self.stop(i)
        self.lake_ties[n] = dict(seat=i, at=None)
        self.lake_walk(i, TIES[n], 6 if n == 0 else 2)
        self.changes[i] += 1
        if self.solo and 1-n in self.lake_knots():
            self.paths[1].clear()
            self.lake_ties[1-n] = dict(seat=1, at=None)
            self.lake_walk(1, TIES[1-n], 2 if n == 0 else 6)
        self.refresh = 0

    def tick_lake_ties(self):
        for n, tie in enumerate(self.lake_ties):
            if not tie:
                continue
            i = tie['seat']
            if not self.lake_free(i):
                self.lake_ties[n] = None  # the knot is still there
            elif self.lake_go[i]:
                continue
            elif tie['at'] is None:
                if not self.lake_near(i, TIES[n], TILE):
                    if not (self.solo and i):
                        self.lake_ties[n] = None
                        continue
                    self.players[i]['pos'] = center(*TIES[n])  # the companion lost the way
                tie['at'] = self.now
                self.players[i].update(face=6 if n == 0 else 2, moving=False)
                self.refresh = 0
            elif self.now-tie['at'] >= TIE:
                self.lake_ties[n] = None
                self.flags[KNOT[n]] = '1'
                self.want_save = True
                self.changes[i] += 1

    def lake_net_off(self):
        near = [i for i in self.lake_people() if self.lake_near(i, NET_CELL)]
        if near and not all(self.lake_calm(i) for i in near if not (self.solo and i)):
            return
        self.lake_net_open()
        if near:
            self.lake_play('loose', near, LENGTH['loose'])

    def lake_swims(self):
        near = [i for i in self.lake_people() if self.lake_near(i, NET_CELL)]
        if near and not all(self.lake_calm(i) for i in near if not (self.solo and i)):
            return
        if near:
            self.lake_play('swim', near, LENGTH['swim'], path=way(NET_CELL, *OUT))
        elif not self.lake_people():
            self.flags[SWUM] = '1'  # nobody is there: she waits at the landing

    def lake_swum(self, seats):
        self.flags[SWUM] = '1'
        self.want_save = True
        i = next((n for n in seats if not (self.solo and n) and self.lake_free(n)), None)
        if i is not None and not self.shared_story_claimed('lake_lapras'):
            self.tide_open(i, RESCUE)

    # ---- Every step ----
    def tick_lake_stage(self, dt):
        self.tick_lake_walk(dt)
        self.tick_lake_ties()
        s = self.lake_scene
        if s:
            dark = [i for i in s['seats'] if self.unseen[i] > self.now and not (self.solo and i)]
            here = [i for i in s['seats'] if self.lake_free(i)]
            if not here or dark:  # nobody sees it: from the beginning once they do
                if s['kind'] in ('come', 'men', 'swim'):
                    self.lake_scene = None
                    return
            if self.now >= s['till']:
                self.lake_scene = None
                for i in s['seats']:
                    self.changes[i] += 1
                over = dict(come=self.lake_came, men=self.lake_men_out, swim=self.lake_swum).get(s['kind'])
                if over:
                    over(here)
        else:
            self.lake_next()

    def lake_moves(self):
        return bool(self.lake_people() and (self.lake_scene or any(self.lake_go) or any(self.lake_ties)))

    def lake_attends(self, i):
        """What this trainer looks at, so that their partner keeps out of the way."""
        if self.players[i]['region'] != LAKE:
            return None
        s = self.lake_scene
        if s and i in s['seats']:
            return center(*(WATER if s['kind'] == 'come' else DRAGON_SPOT if s['kind'] == 'home' else NET_CELL))
        n = next((n for n, tie in enumerate(self.lake_ties) if tie and tie['seat'] == i), None)
        return n is not None and center(*POSTS[n]) or None

    def lake_stand(self, z):
        """The men in black and Ampharos: nobody walks through them."""
        if z != LAKE or self.lake_scene:
            return ()
        out = [center(*DRAGON_SPOT)] if self.lake_dragon_here() else []
        return out+[center(*at) for at in MEN]*(self.flags.get(CAME) in ('out', 'beaten') and NET not in self.flags)

    def lake_stage_view(self):
        """For the browser, in the clock of the server."""
        flags, s = self.flags, self.lake_scene
        out = dict(now=round(self.now, 2), water='clear' if NET in flags else 'dark', cells=CELLS)
        if s:
            out['scene'] = {k: round(s[k], 2) if k in ('at', 'till') else s[k]
                            for k in ('kind', 'at', 'till', 'seats', 'path', 'paths') if k in s}
        if FIRST not in flags:
            out['suicune'] = int(SEEN in flags)
        elif self.now-self.lake_left < LEAVES:
            out['left'] = round(self.lake_left, 2)
        if FIRST in flags and NET not in flags or s and s['kind'] == 'loose':
            out['net'] = [int(k in flags) for k in KNOT]
            out['ties'] = [tie and dict(seat=tie['seat'], at=tie['at'] and round(tie['at'], 2)) for tie in self.lake_ties]
            if flags.get(CAME) in ('out', 'beaten'):
                out['men'] = 1
        if NET in flags:
            out['heap'] = 1
            if not self.lake_sails() and (self.lake_cove or SWUM not in flags):
                out['lapras'] = 1  # still in the cove
        return out


# Where things are, for the drawing: one table for both sides.
CELLS = dict(water=list(WATER), comes=[list(c) for c in COMES], net=list(NET_CELL), posts=[list(c) for c in POSTS],
             men=[list(c) for c in MEN], out=[list(c) for c in OUT], dragon=list(DRAGON_SPOT))
