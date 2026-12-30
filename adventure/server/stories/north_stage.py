"""What one sees happen at the broken bridge: Machamp tries once more, Skarmory goes to its nest, Mubo walks over the
bridge by himself and Machamp clears the pass (scenes 20 and 21).

Nobody is moved or held for any of it: both banks are in one picture (`camera` in web/maps/north_wind_bridge.js), the
people speak in bubbles, and whoever is near sees it from where they stand. The flags say how far the story is, and
`north_next` reads from them what comes next, also after a restart. Whoever was away hears from the narrator what
happened (MISSED in north_data.py).
"""
from math import dist

from field.awake import waits_for
from stories.north_data import (LOGS, LOOK_TIME, MACHAMP, MEET, MISSED, NEARBY, NEST_TIME, SOUTH, TANG, TOLD, WALK_TIME, WIND)
from stories.scenes import watches
from world import north_map as nm
from world.boxes import Aside, creature, person
from world.regions import TILE, cell, center

HEAD = center(32, 16)  # in front of the bridge
MIDDLE = center(32, 11)  # the middle of the bridge
POST = center(29, 8)  # the old post with the lighthouse
HOLD = 60  # seconds a scene waits for somebody beside it who still has a page open
# Where Machamp stands once the pass is clear, the best first: beside the pass, out of the way of the house.
# Where the three walk over the bridge, in pixels as in WALK (web/maps/north_wind_story.js): all of it, and what is left once
# they are on the bridge. Machamp is broad, so it has a line on each side.
AHEAD = ([(852, 204), (784, 204), (780, 222)], [(780, 250), (786, 204), (806, 160), (948, 156)],
         *([(780+d, 290), (780+d, 150)] for d in (-13, 13)))
CROSSING = ([(876, 420), (786, 372), (780, 340), (780, 250)], *([(732, 372+d), (776, 372+d)] for d in (-13, 13)),
            *([(780+d, 372), (780+d, 290)] for d in (-13, 13)), *AHEAD)
ON_BRIDGE = 12.5  # seconds of the walk: nobody is left in the south
RESTS = (30, 7), (34, 7), (28, 7), (35, 6)
CLEARED = 22.4  # seconds into the walk: the pass is open and Machamp looks for its place
LENGTH = dict(look=LOOK_TIME, nest=NEST_TIME)


class NorthStage:
    """Mixed into NorthStory."""

    def init_north_stage(self):
        self.n_show = None  # (kind, since when): what is to be seen now
        self.n_rest = None  # the cell Machamp chose at the end of the walk
        self.n_home_at = self.now-999  # when the supper ended
        self.n_looked = False  # Machamp has been seen trying
        self.n_step_at = self.now-99  # when this step of the story began
        self.n_cries = []  # what Tang still has to call over, once somebody is at the bridge to hear it
        self.n_cry = None  # (what about, since when)

    # ---- What the page gets ----
    def north_showing(self):
        return self.n_show and [self.n_show[0], round(self.now-self.n_show[1], 2)]

    def north_crying(self):
        return [self.n_cry[0], round(self.now-self.n_cry[1], 2)] if self.n_cry and self.now-self.n_cry[1] < 3.4 else None

    def north_boxes(self):
        return [creature(30, 15, 48, 60), person(36, 17)]

    def north_post_boxes(self):
        return [creature(29, 8, 20, 44), person(*nm.POST_MUBO)]

    def north_end_boxes(self):
        """Machamp and Mubo, at the table or wherever it is asked on a later day."""
        from field.staging import fits
        x, y = self.north_machamp()
        boxes = [creature(x, y, 48, 60)]
        mubo = self.north_folk_of('north_mubo')
        old = person(*cell(center(*mubo['goal'])))
        return [*boxes, old] if self.north_outside('north_mubo') and fits([*boxes, old]) else boxes

    # ---- What waits meanwhile ----
    def north_shows(self):
        """Whether something is to be seen first, before they go on building."""
        return bool(self.n_show) or self.north_step() == 'beam' and 'north_nest' not in self.flags

    def north_scene(self):
        """(name, since when) of what runs by itself now, or None."""
        if self.n_show:
            return self.n_show
        if self.north_step() == 'walk' and self.n_walk:
            return 'walk', self.n_step_at
        return ('tie', self.n_rope['t']) if self.north_step() == 'rope' and self.n_rope['mode'] == 'tie' else None

    def north_playing(self):
        return (WIND,) if self.north_scene() and self.north_crew(MIDDLE, NEARBY) else ()

    def north_rest(self):
        """After clearing the pass Machamp goes where nobody stands, and stays there while they roll the snowman."""
        if self.n_walk < CLEARED:
            self.n_rest = None
        elif not self.n_rest:
            stand = [self.sides[i][1] if i in self.sides and self.turn[i] else p['pos']  # or are just going to
                     for i, p in enumerate(self.players) if p['region'] == WIND]
            free = [min((dist(at, center(*q)) for at in stand), default=99) for q in RESTS]
            self.n_rest = next((q for q, d in zip(RESTS, free) if d >= 2*TILE), RESTS[free.index(max(free))])

    def north_hush(self, i):
        scene = self.north_scene()
        return bool(scene and self.players[i]['region'] == WIND
                    and watches(self, 'north:'+scene[0], scene[1], i, dist(self.players[i]['pos'], MIDDLE)))

    def north_hold(self):
        """Whether somebody at the bridge still reads a page: then it begins a little later, for them as well."""
        return self.now-self.n_step_at < HOLD and any(
            waits_for(self, i) and (self.panel[i] or self.results[i] or self.in_menu(i))
            for i in self.north_seats() if self.players[i]['region'] == WIND and dist(self.players[i]['pos'], MIDDLE) < NEARBY)

    def north_missed(self, kind):
        """Whoever plays, but was not there, is told what happened."""
        there = self.north_crew(MIDDLE, NEARBY)
        for i in self.north_seats():
            if i not in there and not self.offline[i]:
                self.notice(i, MISSED[kind])

    # ---- What comes next ----
    def north_next(self, crew):
        flags, at = self.flags, self.north_step()
        if self.n_cry and self.now-self.n_cry[1] > 9:
            self.n_cry = None
        if self.n_show:
            kind, since = self.n_show
            if self.now-since < LENGTH[kind]:
                return
            self.n_show = None
            if kind == 'look':
                self.n_looked = True
            else:
                flags['north_nest'] = 1
                self.want_save = True
                self.north_pop('gift', center(33, 14))
                self.north_missed('nest')
        if at == 'gather':
            self.north_meets(crew)
        elif at == 'beam' and 'north_nest' not in flags:
            if self.north_crew(MIDDLE, NEARBY) and not self.north_hold():
                self.n_show = 'nest', self.now
        elif at == 'done' and TOLD not in flags and not self.north_supper():
            near = [i for i in crew if dist(self.players[i]['pos'], POST) < 5*TILE and self.north_free(i)]
            if near and not self.north_folk_of('north_mubo')['moving']:
                flags[TOLD] = 1
                self.want_save = True
                self.north_tell(near[0], TOLD)
        if self.n_cries and not self.n_cry and self.north_crew(HEAD, 10*TILE):
            self.n_cry = self.n_cries.pop(0), self.now

    def north_meets(self, crew):
        """They see Machamp try, and Tang calls over; then Mubo speaks."""
        for i in crew:
            if MEET in self.seen[i] or dist(self.players[i]['pos'], HEAD) >= 150 or not self.north_free(i):
                continue
            if 'north_met' not in self.flags:
                if not self.n_looked:
                    return self.north_look()
                self.north_met()
            self.tell_team(i, MEET, self.north_free, self.north_tell)

    def north_look(self):
        self.n_show, self.n_cry = ('look', self.now), (TANG, self.now+.8)

    def north_met(self):
        self.flags['north_met'] = 1
        self.north_record(LOGS[MEET])

    def north_first(self, i):
        """Whoever walks straight to Mubo and speaks to him sees the opening first: what is missing is said after it."""
        if self.n_looked:
            self.north_met()
            self.tell_team(i, MEET, self.north_free, self.north_tell)
        elif not self.n_show:
            self.north_look()
        return True  # else his words come by themselves when it is over (north_meets)

    def tick_north_walk(self, dt):
        """Mubo crosses the bridge. It only plays while someone watches and restarts otherwise, so nobody misses it."""
        if self.north_step() != 'walk':
            return
        crew = self.north_crew(MIDDLE, NEARBY)
        if not crew:
            self.n_walk = 0
            self.n_rest = None
            return
        if self.n_walk == 0 and self.north_hold():
            return
        # Nobody stands where they walk; whoever stops there later goes aside as well, and nothing waits for them.
        free = self.make_way('north_walk', WIND, Aside(ways=CROSSING if self.n_walk < ON_BRIDGE else AHEAD))
        if self.n_walk == 0 and not free:
            return
        self.n_walk += dt
        self.north_rest()
        for i in crew:
            self.grace[i] = max(self.grace[i], self.now+3)
        if self.n_walk < WALK_TIME:
            return
        self.n_walk = 0
        self.n_rest = None
        self.flags[MACHAMP] = '山脊石桥搭好了，北山垭口也通了。'
        self.north_folk_arrive()
        self.north_go('soup')
        for i, p in enumerate(self.players):
            if p['region'] == WIND and cell(p['pos']) in nm.TABLE:
                self.stop(i)
                p['pos'] = center(36, 8)
        self.north_record(LOGS['walk'])
        self.north_missed('walk')
        for i in crew:
            self.big(i, '木伯自己走过来了。小棠家门口煮好了热汤，过桥去坐坐吧。')
