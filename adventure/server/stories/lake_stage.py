"""What one sees happen at Starfall Lake: Suicune comes over the water and goes again, Ampharos runs to
them and walks home, two men in black step out of the reeds, a net comes off, Lapras swims out and turns
back (scenes 10 and 11). How the creatures walk is in lake_walks.py.

One rule for all of it. The flags say how far the story is, and `lake_next` reads from them what comes
next, at every step and also after a restart: a scene to watch or a talk. So nothing is lost when somebody
closes a page or a connection breaks. Whoever is near stands and watches; every scene ends by the clock.
Whoever is not connected or has put the controller down holds up no step (field/awake.py) and hears later what
was said, in other words (LATE in lake_data.py).
The server says what goes on since when, web/maps/starfall_lake_story.js moves the pictures.
"""
from math import dist

from field.awake import awake, waits_for
from stories.lake_data import (ASIDE, BOARDWALK_ROW, BOLT, EAST, FRONT, HER_BANK, HER_WAY, ISLE, LAKE, MEN, NET_CELL, POSTS, REEDS, THROUGH,
                               STAGE, TIES, WATCH, WATER)
from stories.lake_walks import DRAGON, LAPRAS, SUICUNE, LakeWalks, along, long, way
from stories.scenes import watches
from world.regions import TILE, cell, center, route

SEEN = 'lake_seen'  # Suicune has come to the boardwalk
LEFT = 'lake_left'  # Ampharos has come running, and Suicune has gone
TOLD = 'lake_told'  # they were surprised to see Ampharos
NEARED = 'lake_neared'  # it came a step closer
KNOWS = 'lake_knows'  # and they were told why it came
OFF = 'lake_off'  # it is on its way home
HOME = 'lake_home'  # and has gone back to the lighthouse
AFTER = (LEFT, TOLD, NEARED, KNOWS, OFF, HOME)
HEARD = 'lake_heard'  # they were told about the noise at the spring
CAME = 'lake_men'  # the men in black: 'out', 'beaten', 'gone'
KNOT = ('lake_knot0', 'lake_knot1')
SWUM = 'lake_swum'  # Lapras swam out and came back
ASKED = 'lake_above'  # they wondered who is above the men in black
FIRST, NET, AFTERMATH, POCKET, HEAR = 'lake_first', 'lake_net', 'lake_aftermath', 'lake_pocket', 'lake_hear'
GIVEN_UP, FREED, RESCUE, WELCOME, WONDER = 'lake_give_up', 'lake_loose', 'lake_rescue', 'lake_welcome', 'lake_wonder'

GAIT = dict(men=52, off=74, suicune=100, run=180, closer=34, home=46, swim=62)  # pixels per second
TIE = 2.2  # seconds a knot takes
HEEDS = 6  # seconds Lapras looks from post to post when somebody looks at her
LENGTH = dict(loose=3.2)
WATCH_THEM = 2.4  # seconds they look after the two in black
STARTS = 1.1  # seconds the rings run ahead of Suicune
RUSH = 3.4  # seconds Ampharos runs at most
# After it has arrived: the lightning, Suicune turns, and the talk begins when it is far out on the lake.
STRIKE, TURNS, FAR = .35, 1.5, 4.6
STAYS = .9  # seconds Ampharos stands with them after the talk
HEARS = 1.9  # and until they hear the noise from the spring
BY_THE_WALK = ('come', 'part', 'near')  # scenes on the west boardwalk; the others are at the net
NEAR = 11*TILE  # whoever is this near watches
STEP = 92  # pixels per second to one's place
SIDE, PAST = 40, 2  # pixels, and seconds of walking, after which the sides change (couch_sides.js)
PARTS = 14*TILE  # so far apart each has a half of the picture
LATE = 6  # seconds after which a scene no longer waits for whoever walks to their place


def on_foot(a, b):
    """The way between two cells, in walking order."""
    path = route(center(*a), center(*b), LAKE, travel=True)
    return [center(*a), *reversed(path)] if path else way(a, b)


class LakeStage(LakeWalks):
    """Mixed into LakeStory."""

    def init_lake_stage(self):
        self.lake_scene = None  # dict(kind, at, till, holds, seats, paths): what is to be seen now
        self.lake_go = [None, None]  # on the way to one's place: dict(path, face, till)
        self.lake_ties = [None, None]  # who unties each knot: dict(seat, at)
        self.lake_off = None  # the two in black on their way out of sight: dict(at, paths)
        self.lake_side = 0  # who of the two is on the left
        self.lake_first = True  # the page has just been opened: its first picture takes the sides as they stand
        self.lake_past = 0  # seconds they have walked the other way round
        self.lake_hears = 0  # when they notice the noise
        self.init_lake_walks()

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

    def lake_at_net(self, i):
        return self.lake_near(i, NET_CELL, 5*TILE)

    def lake_south(self, i):
        """South of the boardwalk, with the planks between them and the island."""
        return self.players[i]['region'] == LAKE and self.players[i]['pos'][1] > BOARDWALK_ROW*TILE

    def lake_calm(self, i):
        """Whether a scene may begin before the eyes of this trainer now."""
        return bool(self.lake_free(i) and not self.panel[i] and not self.life.talk[i] and not self.lurk[i]
                    and not self.in_menu(i) and self.unseen[i] <= self.now and not self.rest[i] and not self.egg_scene)

    def lake_audience(self, spot):
        """The seats that watch what happens at this cell, or [] while nobody can, or a friend beside
        them still has their hands full."""
        humans = [0] if self.solo else [i for i in self.lake_people() if self.lake_near(i, spot)]
        # Nobody can watch from the saddle: whoever rides gets down. On the water one simply swims on.
        riders = [i for i in humans if self.steed_mine(i)]
        for i in riders:
            self.lake_get_down(i)
        humans = [i for i in humans if not self.afloat(i) and (self.lake_calm(i) or waits_for(self, i))]
        if riders or not humans or not all(self.lake_near(i, spot) and self.lake_calm(i) for i in humans):
            return []
        return [0, 1] if self.solo else humans

    def lake_get_down(self, i):
        if (self.players[i].get('ride') or {}).get('ph') == 'ride' and not self.steed_then[i]:
            self.mount_off(i)

    def lake_watchers(self, spot):
        """Who is at this cell and can watch now or soon: not whoever sleeps over an open page there."""
        return [i for i in self.lake_people() if not (self.solo and i) and self.lake_near(i, spot)
                and (self.lake_calm(i) or waits_for(self, i))]

    def lake_beside(self):
        """Who sees what happens at the net now, or None while somebody there still has their hands full."""
        near = [i for i in self.lake_people() if self.lake_near(i, NET_CELL)]
        if any(waits_for(self, i) and not self.lake_calm(i) for i in near):
            return None
        return [i for i in near if self.solo and i or self.lake_calm(i)]

    def lake_reader(self, seats):
        """The one of them for whom a talk opens: rather somebody who is awake."""
        free = [i for i in seats if not (self.solo and i) and self.lake_free(i) and not self.panel[i]]
        return min(free, key=lambda i: not awake(self, i), default=None)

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

    def lake_line_up(self, seats, places):
        """To their places, each on the side where they were. The halves of a shared picture keep their sides
        while nobody walks far (web/world/couch_sides.js), so whoever is on the left stays there."""
        left = self.lake_side
        for i in seats:
            self.lake_walk(i, places[i if left == 0 else 1-i], 4)

    def tick_lake_side(self, dt):
        """Who of the two is on the left of a shared picture, 0 or 1, by the rule of web/world/couch_sides.js:
        whoever walks past the other changes sides only after a while of walking, and at once when they are so
        far apart that the picture parts. A battle and its result keep the sides, for the friend is set down
        beside the other one meanwhile."""
        if any(self.offline) and not self.solo:
            self.lake_first = True
        elif any(self.fights) and self.lake_first:
            self.lake_side, self.lake_first = 0, False
        if (FIRST in self.flags and LEFT not in self.flags  # until they stand there and watch
                or any(self.fights) or any(self.results) or self.lake_scene):
            return
        a, b = self.players
        wide, high = b['pos'][0]-a['pos'][0], abs(b['pos'][1]-a['pos'][1])
        left = int(wide < 0)
        if self.lake_first and a['region'] == b['region'] and not any(self.panel):
            self.lake_side, self.lake_first = left, any(self.offline) and not self.solo
        if a['region'] != b['region'] or left == self.lake_side or abs(wide) <= SIDE or abs(wide) < .4*high:
            self.lake_past = 0
        elif abs(wide) > PARTS:
            self.lake_side, self.lake_past = left, 0
        elif a['moving'] or b['moving']:
            self.lake_past += dt
            if self.lake_past >= PAST:
                self.lake_side, self.lake_past = left, 0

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

    def lake_leads(self, i):
        """Whether nothing but the story is offered to this trainer: during its scenes and in the moments
        between its talks. An open page alone does not count: the browser closes it at once and offers
        the next thing without waiting for the server."""
        return bool(self.lake_held(i)
                    or FIRST in self.flags and HEARD not in self.flags and self.lake_near(i, FRONT))

    def lake_scenes(self):
        """What goes on now, as (name, since when, cell)."""
        out = []
        if self.lake_scene:
            s = self.lake_scene
            out.append((s['kind'], s['at'], FRONT if s['kind'] in BY_THE_WALK else NET_CELL))
        out += [('tie%d' % n, tie['at'], NET_CELL) for n, tie in enumerate(self.lake_ties) if tie]
        return out

    def lake_playing(self):
        """(LAKE,) while something is to be seen or the next part is about to begin (`playing` in episode.py)."""
        return (LAKE,) if self.lake_people() and (self.lake_scenes() or self.lake_pending()) else ()

    def lake_pending(self):
        """Whether the last words of the battle or the rescue are still to come to somebody at the lake: no
        news now."""
        flags = self.flags
        return (ASKED not in flags if NET in flags else FIRST in flags and HEARD not in flags) and any(
            self.players[i]['region'] == LAKE and not self.offline[i] for i in self.team(0))

    def lake_hush(self, i):
        here = self.players[i]['region'] == LAKE
        near = [watches(self, 'lake:'+name, at, i, dist(self.players[i]['pos'], center(*spot)) if here else 1e9)
                for name, at, spot in self.lake_scenes()]
        return any(near)

    # ---- What comes next ----
    def lake_open(self, key, flag, spot, far=NEAR):
        """The story tells this talk now, to whoever is there; both hear it (field/both.py)."""
        i = min((n for n in self.team(0) if self.lake_near(n, spot, far) and self.lake_calm(n)), default=None,
                key=lambda n: (not awake(self, n), dist(self.players[n]['pos'], center(*spot))))
        if i is None:
            return
        self.flags[flag] = '1'
        self.want_save = True
        self.tide_open(i, key)

    def lake_reads(self, *keys):
        """Whether somebody here still reads one of these, or is about to."""
        return any(self.attends(i, key) for i in self.team(0) for key in keys if waits_for(self, i))

    def lake_results(self):
        """Whether somebody still looks at the result of a battle."""
        return any(self.results[i] and waits_for(self, i) for i in range(2))

    def lake_next(self):
        if not self.tide_story['active'] or self.lake_scene or any(self.lake_go) or any(self.lake_ties):
            return
        flags = self.flags
        if FIRST not in flags:
            return self.lake_meets()
        if NET not in flags:
            if HEARD not in flags:
                return self.lake_after()
            if self.lake_reads(HEAR):
                return
            if flags.get(CAME) == 'beaten' and not self.lake_reads(GIVEN_UP) and not self.lake_results():
                return self.lake_men_leave()
            if flags.get(CAME) == 'gone' and all(k in flags for k in KNOT):
                return self.lake_net_off()
            if CAME not in flags:
                return self.lake_men_come()
            return
        if SWUM not in flags:
            if not self.lake_watchers(NET_CELL):
                # They ran off: she is at the landing already when they come there.
                flags.update({'lake_freed': '1', SWUM: '1'})
                self.want_save = True
                return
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
        here = [i for i in self.team(0) if self.lake_on_stage(i) and not self.offline[i]]
        if not here or SEEN in self.flags:
            return
        riders = [i for i in here if self.players[i].get('ride')]
        for i in riders:
            self.lake_get_down(i)
        seats = [] if riders else self.lake_audience(FRONT)
        if not any(i in seats for i in here):
            return
        self.lake_line_up(seats, WATCH)
        self.lake_play('come', seats, self.lake_suicune_comes(STARTS, GAIT['suicune'])+.7)

    def lake_came(self, seats):
        self.lake_mark(SEEN)
        i = self.lake_reader(seats)
        if i is not None:
            self.tide_open(i, FIRST)

    def lake_mark(self, *flags):
        self.flags.update(dict.fromkeys(flags, '1'))
        self.want_save = True

    def lake_after(self):
        """From the end of the battle to the noise at the spring: Ampharos comes and Suicune goes, they are
        surprised, it comes closer, they learn why, it walks home, and they hear something."""
        flags = self.flags
        if self.lake_results() or self.lake_reads(AFTERMATH, POCKET):
            return
        if LEFT not in flags:
            if not self.lake_watchers(FRONT) and any(self.lake_near(i, NET_CELL, 6*TILE) for i in self.lake_people()):
                return self.lake_mark(LEFT, NEARED, OFF, HOME)  # nobody stayed to look: they only hear of it
            return self.lake_parts()
        if TOLD not in flags:
            return self.lake_open(AFTERMATH, TOLD, FRONT, far=1e9)
        if NEARED not in flags or KNOWS not in flags:
            at = cell(self.lake_place_of(DRAGON) or center(*FRONT))
            beside = self.lake_watchers(at)
            if NEARED in flags:
                return self.lake_open(POCKET, KNOWS, at, NEAR if beside else 1e9)
            return self.lake_nears(at) if beside else self.lake_mark(NEARED)  # they have gone on without it
        if OFF not in flags:
            self.lake_mark(OFF)
            self.lake_dragon_leaves(GAIT['home'], STAYS)
            self.lake_hears = self.now+HEARS
        elif self.now >= self.lake_hears:
            # Whoever is at the spring already is the one who speaks: they see what it is.
            there = any(self.lake_at_net(i) and self.lake_calm(i) for i in self.team(0))
            self.lake_open(HEAR, HEARD, NET_CELL if there else FRONT, far=1e9)

    def lake_parts(self):
        """Ampharos comes running, its lightning strikes the water, and Suicune turns and walks away."""
        seats = self.lake_audience(FRONT)
        if not seats:
            return
        self.lake_line_up(seats, WATCH)
        there = self.lake_dragon_comes(.4, GAIT['run'], RUSH)
        self.lake_suicune_goes(there+TURNS, GAIT['suicune'])
        self.lake_play('part', seats, there+FAR, flash=self.now+there+STRIKE, bolt=center(*BOLT))

    def lake_parted(self, seats):
        self.lake_mark(LEFT)
        self.lake_look_at_dragon(seats)

    def lake_look_at_dragon(self, seats):
        for i in seats:
            x, y = self.players[i]['pos']
            self.players[i]['face'] = self.lake_heading(self.lake_dragon[0]-x, self.lake_dragon[1]-y)
            self.changes[i] += 1

    def lake_nears(self, at):
        """The step closer, when it knows them; else it looks back to where it came from."""
        seats = self.lake_audience(at)
        if not seats:
            return
        knows = 'tide_photo' in self.flags
        takes = self.lake_dragon_nears(GAIT['closer']) if knows else self.lake_send(DRAGON, [center(*at)], 1, face=6)
        self.lake_look_at_dragon(seats)
        self.lake_play('near', seats, takes+1.3, touch=self.now+takes if knows else None)

    def lake_dragon_here(self):
        """Ampharos is at the lake from the battle until nobody sees it any more; meanwhile it is not at the
        lighthouse."""
        return FIRST in self.flags and HOME not in self.flags

    def tick_lake_figures(self):
        """Whoever goes is gone only when nobody sees it any more."""
        flags, walks = self.flags, self.lake_walks
        if OFF in flags and HOME not in flags:
            self.tick_lake_dragon(GAIT['home'])
            if self.lake_unseen(self.lake_dragon):
                self.lake_mark(HOME)
        if HOME in flags:
            walks.pop(DRAGON, None)
        if 'lake_lapras' in flags:
            walks.pop(SUICUNE, None)  # on its island it is a place of the map now, never two of them
        if SUICUNE in walks and not self.lake_scene and not self.lake_walking(SUICUNE) and (
                LEFT not in flags or self.lake_unseen(self.lake_place_of(SUICUNE))):
            del walks[SUICUNE]
        if LAPRAS in walks and not self.lake_scene:
            del walks[LAPRAS]

    # ---- Scene 11 ----
    def lake_men_come(self):
        """They come out as soon as somebody is at the net."""
        if not any(self.lake_at_net(i) for i in self.team(0) if not self.offline[i]):
            return
        seats = self.lake_audience(NET_CELL)
        if not seats:
            return
        self.lake_line_up(seats, ASIDE)
        paths = [on_foot(a, b) for a, b in zip(REEDS, MEN)]
        self.lake_play('men', seats, max(2.4, max(map(long, paths))/GAIT['men']+.5), paths=paths)

    def lake_men_out(self, seats):
        self.flags[CAME] = 'out'
        self.want_save = True
        i = self.lake_reader(seats)
        if i is not None:
            self.tide_open(i, NET)

    def lake_men_leave(self):
        near = self.lake_beside()
        if near is None:
            return
        self.flags[CAME] = 'gone'
        self.want_save = True
        if not self.lake_unseen(center(*MEN[0])):
            self.lake_off = dict(at=self.now, paths=[[*on_foot(a, b), center(*c)] for a, b, c in zip(MEN, EAST, THROUGH)])
        if near:
            self.lake_play('off', near, WATCH_THEM)

    def tick_lake_off(self):
        """The two in black walk on until nobody sees them any more, or, followed, out of the map."""
        off = self.lake_off
        if not off:
            return
        now = [along(path, self.now-off['at'], GAIT['off']) for path in off['paths']]
        if all(self.lake_unseen(at) for at, *_ in now) or not any(moving for *_, moving in now):
            self.lake_off = None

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
        near = self.lake_beside()
        if near is None:
            return
        self.lake_net_open()
        if near:
            self.lake_play('loose', near, LENGTH['loose'])

    def lake_swims(self):
        near = self.lake_beside()
        if near is None:
            return
        if near:
            # Two lengths out, a turn, and back to the bank.
            there = self.lake_send(LAPRAS, way(*HER_WAY, HER_BANK), GAIT['swim'], .2)
            self.lake_play('swim', near, there+1.5)

    def lake_swum(self, seats):
        self.flags[SWUM] = '1'
        self.want_save = True
        i = self.lake_reader(seats)
        if i is not None and not self.shared_story_claimed('lake_lapras'):
            self.tide_open(i, RESCUE)

    # ---- Every step ----
    def tick_lake_stage(self, dt):
        self.tick_lake_side(dt)
        self.tick_lake_walk(dt)
        self.tick_lake_ties()
        self.tick_lake_figures()
        self.tick_lake_off()
        s = self.lake_scene
        if s:
            dark = [i for i in s['seats'] if self.unseen[i] > self.now and not (self.solo and i)]
            here = [i for i in s['seats'] if self.lake_free(i)]
            if not here or dark:  # nobody sees it: from the beginning once they do
                if s['kind'] in ('come', 'part', 'men', 'swim'):
                    self.lake_scene = None
                    self.lake_walks.clear()
                    return
            if self.now >= s['till']:
                self.lake_scene = None
                for i in s['seats']:
                    self.changes[i] += 1
                over = dict(come=self.lake_came, men=self.lake_men_out, swim=self.lake_swum,
                            part=self.lake_parted, near=lambda _: self.lake_mark(NEARED)).get(s['kind'])
                if over:
                    over(here)
        else:
            self.lake_next()

    def lake_moves(self):
        return bool(self.lake_people() and (self.lake_scene or self.lake_walks or self.lake_off or any(self.lake_go) or any(self.lake_ties)))

    def lake_attends(self, i):
        """What this trainer looks at, so that their partner keeps out of the way."""
        if self.players[i]['region'] != LAKE:
            return None
        s = self.lake_scene
        if s and i in s['seats']:
            return center(*WATER) if s['kind'] == 'come' else self.lake_dragon if s['kind'] in BY_THE_WALK else center(*NET_CELL)
        page = self.panel[i] and self.panel[i][0]
        if page in (AFTERMATH, POCKET):
            return self.lake_place_of(DRAGON)
        if page in (FIRST, SUICUNE):
            return center(*(WATER if page == FIRST else ISLE))
        if page in (NET, GIVEN_UP, FREED, RESCUE, WELCOME) and self.lake_near(i, NET_CELL):
            return center(*(HER_BANK if SWUM in self.flags else NET_CELL))
        n = next((n for n, tie in enumerate(self.lake_ties) if tie and tie['seat'] == i), None)
        return n is not None and center(*POSTS[n]) or None

    def lake_stand(self, z):
        """The men in black, Ampharos and Suicune: nobody walks through them."""
        if z != LAKE:
            return ()
        dragon = self.lake_place_of(DRAGON)
        men = self.flags.get(CAME) in ('out', 'beaten') and NET not in self.flags and not self.lake_scene
        lord = self.tide_story['active'] and self.lake_visible(SUICUNE)  # on its island
        return [dragon]*bool(dragon)+[center(*at) for at in MEN]*men+[center(*ISLE)]*bool(lord)

    def lake_stage_view(self):
        """For the browser, in the clock of the server."""
        flags, s = self.flags, self.lake_scene
        out = dict(now=round(self.now, 2), water='clear' if NET in flags else 'dark', cells=CELLS,
                   who=self.lake_figures(), held=[i for i in range(2) if self.lake_leads(i)])
        if s:
            out['scene'] = {k: round(s[k], 2) if k in ('at', 'till', 'flash', 'touch') and s[k] else s[k]
                            for k in ('kind', 'at', 'till', 'seats', 'paths', 'flash', 'bolt', 'touch') if k in s}
        if FIRST in flags and NET not in flags or s and s['kind'] == 'loose':
            out['net'] = [int(k in flags) for k in KNOT]
            out['ties'] = [tie and dict(seat=tie['seat'], at=tie['at'] and round(tie['at'], 2)) for tie in self.lake_ties]
            if flags.get(CAME) in ('out', 'beaten'):
                out['men'] = 1
            out['knots'] = self.lake_knots()  # what is to be done now is shown at the posts
            if self.lake_heed is not None and self.now-self.lake_heed < HEEDS:
                out['heed'] = round(self.lake_heed, 2)
        if self.lake_off:
            out['off'] = dict(self.lake_off, at=round(self.lake_off['at'], 2))
        if NET in flags:
            out['heap'] = 1
            out['low'] = int(SWUM in flags)  # she offers her back
        return out


# Where things are, for the drawing: one table for both sides.
CELLS = dict(water=list(WATER), net=list(NET_CELL), posts=[list(c) for c in POSTS],
             men=[list(c) for c in MEN])
