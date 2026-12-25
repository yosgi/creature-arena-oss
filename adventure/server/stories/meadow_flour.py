"""Xiaosui and her flour (stories/meadow.py): she paces beside the cart while the lane is closed,
pushes it to the ranch once it is free, and has something else to say every day after that.

The cart is due from the moment Snorlax wakes until the flour arrives (flag 'mead_due' without
FLOUR). It only leaves by day: a lane that opens in the evening, or a restart in the middle of the
scene, leaves it standing until she can go.
"""
from math import atan2, dist, pi

from stories.meadow_data import (AFTER, AFTER_GONE, AFTER_NIGHT, AFTER_RAIN, ARRIVED, CART, CART_SPEED,
                                 CART_WAY, JOURNAL, MEADOW, MILL, OFF, OFF_LATER, PACE, PINES,
                                 RANCH, TOMORROW, TOMORROW_NIGHT, WAITING, WAITING_FLUTE,
                                 WAITING_NIGHT, WAITING_RAIN, WAITS_AT, WAKING, WAY_FREE, XIAOSUI,
                                 XIAOSUI_ASIDE)
from world.regions import GATES, TILE, Z, cell, center, clear, visible
from world.sky import RAIN

NAP = (48, 22)  # where she sleeps during the lullaby
FLOUR = 'mead_flour'  # day on which the flour reached the ranch
DUE = 'mead_due'  # Snorlax woke in this version of the story, so the cart still has to go
# Long talks (untold in meadow_words.py): Snorlax in the lane, with her note or with herself, who then
# tells her trouble; the same trouble told by herself; and the way to the pine wood.
SLEEPS, SLEEPS_HER, TROUBLE, PINES_TOLD = 'mead_sleeps', 'mead_sleeps_her', 'mead_trouble', 'mead_pines'
CART_PAUSE = 1.2  # seconds between her words and the first turn of the wheels
READING = 25  # seconds she waits while somebody reads what was said about the open lane
BUBBLE = 26  # pixels to the side at which the bubble over her head is off a face above her
TALKING = 5*TILE  # so near, a trainer with her page open is still talking to her
LEAVES = (6, 16.5)  # hours between which she sets out; she unloads until the evening


def beside_gate():
    """A free cell near the ranch's western exit, for the cart."""
    gate = next(g for g in GATES[RANCH] if g['to'] == MEADOW)
    return gate['x']+2, gate['y']-3


class MeadowFlour:
    """Mixed into Field."""

    # ---- The flour ----
    def cart_time(self):
        return sum(dist(a, b)*24 for a, b in zip(CART_WAY, CART_WAY[1:]))/CART_SPEED

    def cart_point(self):
        """Where the rolling cart is now, or None."""
        if self.mead_cart is None or self.now < self.mead_cart:
            return None
        way = [center(*q) for q in CART_WAY]
        left = (self.now-self.mead_cart)*CART_SPEED
        for a, b in zip(way, way[1:]):
            far = dist(a, b)
            if left <= far:
                return [a[0]+(b[0]-a[0])*left/far, a[1]+(b[1]-a[1])*left/far]
            left -= far
        return way[-1]

    def cart_waits(self):
        """The lane is free, and the cart still stands beside it."""
        return (self.tide_story['active'] and DUE in self.flags and FLOUR not in self.flags
                and self.road_ready() and self.mead_cart is None)

    def cart_in_time(self):
        return LEAVES[0] <= self.life.hour(self.now) < LEAVES[1]

    def beside_cart(self):
        """Whether somebody at the ranch looks at the place where the cart unloads."""
        there = center(*beside_gate())
        return any(p['region'] == RANCH and not self.offline[i] and dist(p['pos'], there) < 15*TILE
                   for i, p in enumerate(self.players))

    def tick_cart(self):
        self.mead_linger = self.cart_today() and self.beside_cart()
        here = self.mead_here()
        if self.mead_cart is not None:
            if not here or self.now-self.mead_cart >= self.cart_time():
                self.cart_arrives()
        elif self.cart_waits():
            if not self.cart_in_time():
                self.mead_late = True
            elif not here:
                if not self.beside_cart():
                    self.cart_arrives()  # nobody saw it on the way
            elif self.mead_dark():
                pass  # whoever comes sees it start
            elif self.now > self.mead_open+READING or not self.mead_result and not any(
                    self.panel[i] and self.panel[i][0] == 'meadow_result' for i in here):
                girl = self.life.residents[WAITS_AT]
                if girl.z == MEADOW and dist(girl.pos, center(*CART)) < 4*TILE:
                    self.mead_cart = self.now+CART_PAUSE
                    way = self.road_way()
                    self.mead_say('xiaosui', OFF_LATER if self.mead_late or way == 'lullaby' and not self.hair('x')
                                  else OFF[way])

    def cart_arrives(self):
        self.mead_cart = None
        # She unloads by day. Whoever slept while the cart rolled finds her there in the morning.
        late = self.life.hour(self.now) >= 18
        self.flags[FLOUR] = str(self.life.day(self.now)+late)
        self.want_save = True
        self.mead_make_room()
        for i in self.tide_seats():
            self.record(i, JOURNAL['cart'])

    def cart_today(self):
        """Xiaosui unloads at the ranch until the evening of the day the cart came, or a little
        longer while somebody stands beside her."""
        return self.mead_linger or (
            self.flags.get(FLOUR) == str(self.life.day(self.now)) and not self.life.night(self.now))

    def road_post(self, person):
        """Where Xiaosui is: beside her cart, on the way, at the ranch or at home as ever."""
        if person.n != WAITS_AT or not self.tide_story['active']:
            return False
        dt, self.mead_clock = min(.2, max(0, self.now-self.mead_clock)), self.now
        if self.mead_cart is not None or self.egg_scene and self.egg_scene['egg'].id == 'lullaby':
            person.z, person.pos, person.moving = -1, center(*CART), False  # drawn with the cart
            person.waypoints.clear()
            return True
        if person.z == -1 and self.cart_today() is False:
            person.z, person.pos = MEADOW, center(*NAP)
        if FLOUR in self.flags and (self.cart_today() or person.z in (-1, RANCH)):
            x, y = beside_gate()
            person.waypoints.clear()
            person.moving = False
            if self.cart_today():
                person.z, person.pos, person.direction = RANCH, center(x+1, y+1), 0
                return True
            person.z, person.pos = MILL, center(*person.inside[1:])
            return True
        if self.road_ready() and not self.cart_waits() or self.life.night(self.now):
            self.keep_clear(person)
            return False
        if person.z != MEADOW:
            # She comes out of the mill as every morning; with nobody around she is there already.
            if self.mead_here() or any(p['region'] == MILL for p in self.players):
                return False
            person.z, person.pos = MEADOW, center(*PACE[0])
        if dist(person.pos, center(*PACE[0])) > 9*24 and not any(
                p['region'] == MEADOW and dist(p['pos'], q) < 20*24 for p in self.players
                for q in (person.pos, center(*PACE[0]))):
            person.pos = center(*PACE[0])  # nobody saw her leave the mill
            person.waypoints.clear()
        self.road_pace(person, dt)
        return True

    def keep_clear(self, person):
        """On her ordinary errands she walks around the sleeping Snorlax."""
        if person.z == MEADOW and person.waypoints and person.waypoints is not self.mead_way_seen:
            person.waypoints = self.way_around(person.pos, person.waypoints)
            self.mead_way_seen = person.waypoints

    def road_pace(self, person, dt):
        """Up and down beside the cart, and a halt when someone comes to talk."""
        from activities.life import stroll_route  # life imports the stories
        person.moving = False
        # Once the lane is free she only stops for people who talk to her.
        busy = self.cart_waits()
        near = any(p['region'] == MEADOW and dist(p['pos'], person.pos) < 44 and
                   (self.panel[i] and (not busy or self.panel[i][0] == 'meadow_mill') or self.walk_to[i])
                   for i, p in enumerate(self.players))
        talks = any(self.panel[i] and self.panel[i][0] == 'meadow_mill' and p['region'] == MEADOW
                    and dist(p['pos'], person.pos) < TALKING for i, p in enumerate(self.players))
        if self.road_clears() or not talks:
            self.mead_beside = None
        if self.road_clears():
            return self.pace_to(person, dt, XIAOSUI_ASIDE.get(self.road_way(), (48, 26)))
        yawns = self.egg_murmur and self.egg_murmur[0].id == 'lullaby'
        if near or talks or yawns or any(w and w[1] == ('talk', WAITS_AT) for w in self.walk_to) or (
                self.road_move and self.road_move['phase'] != 'wait'):
            if self.road_move:
                person.direction = 6
            elif talks:  # one step aside, then she stands still until nobody has her page open
                self.mead_beside = self.mead_beside or tuple(self.under_face(person) or person.pos)
                if tuple(person.pos) != self.mead_beside:
                    person.waypoints = [list(self.mead_beside)]
                    self.pace_on(person, dt, 40)
            return
        if not person.waypoints:
            far = max(PACE, key=lambda q: dist(center(*q), person.pos))
            person.waypoints = stroll_route(person.pos, *far, MEADOW) or [center(*far)]
        self.pace_on(person, dt, 40)

    def under_face(self, person):
        """Where Xiaosui goes when she would halt right below a trainer, or None: the bubble over her
        head would lie on their face."""
        faces = [p['pos'] for p in self.players if p['region'] == MEADOW]

        def below(at):
            return any(abs(at[0]-x) < BUBBLE and 0 < at[1]-y < 3*TILE for x, y in faces)
        x, y = person.pos
        if not below(person.pos):
            return None
        walls = self.walls(0, MEADOW)-{cell(person.pos)}  # not her own feet
        sides = [[x+side*n, y] for n in range(6, 2*TILE+1, 6) for side in (1, -1)]
        return next((q for q in sides if not below(q) and all(dist(q, p) >= 20 for p in faces)
                     and clear(q, MEADOW, walls) and visible(person.pos, q, MEADOW, walls)), None)

    def road_clears(self):
        """Whether Snorlax gets up or walks away through the lane."""
        move, at = self.road_move, self.mead_walk and self.mead_walk_point()
        return bool(move and move['phase'] in ('show', 'leave')
                    or at and dist(at[0], center(*PACE[0])) < 7*TILE)

    def pace_to(self, person, dt, goal):
        """Xiaosui makes room for Snorlax and looks at it."""
        from activities.life import stroll_route
        if person.pos == center(*goal):
            person.waypoints.clear()
            person.direction = 6
            return
        if not person.waypoints or person.waypoints[0] != center(*goal):
            person.waypoints = stroll_route(person.pos, *goal, MEADOW) or [center(*goal)]
            person.waypoints[0] = center(*goal)
        self.pace_on(person, dt, 70)

    def pace_on(self, person, dt, speed):
        x, y = person.pos
        u, v = person.waypoints[-1]
        d = dist((x, y), (u, v))
        step = speed*dt
        if d:
            person.moving = True
            person.direction = round(atan2(x-u, v-y)*4/pi) % 8
        if d <= step:
            person.pos = person.waypoints.pop()
        else:
            person.pos = [x+(u-x)*step/d, y+(v-y)*step/d]

    # ---- What she says ----
    def mill_rows(self, i):
        """What Xiaosui says (panel meadow_mill)."""
        turn = self.mead_turn.get((i, 'mill'), 0)
        night, rain = self.life.night(self.now), self.sky in RAIN
        if not self.road_ready():
            if self.road_move:
                return (('小穗', WAKING[turn % len(WAKING)]),)
            if night:
                return (('小穗', WAITING_NIGHT[turn % 2]),)
            if rain and turn % 2:
                return (('小穗', WAITING_RAIN),)
            if 'flute' in self.flags and turn % 3 == 1:
                return (('小穗', WAITING_FLUTE),)
            return tuple(('小穗', line) for line in WAITING[(turn-1) % len(WAITING)])
        if self.cart_waits() or self.mead_cart is not None:
            lines = TOMORROW_NIGHT if night else WAY_FREE if self.cart_in_time() else TOMORROW
            return (('小穗', lines[turn % 2]),)
        if self.cart_today():
            return tuple(('小穗', line) for line in ARRIVED[self.folk_next(i, 'flour') % len(ARRIVED)])
        lines = AFTER_GONE if self.shared_story_claimed('road') else AFTER[self.road_way()]
        return (('小穗', AFTER_NIGHT[turn % 2] if night else AFTER_RAIN if rain and turn % 2 else lines[turn % len(lines)]),)

    def mill_news(self):
        """The long talk that belongs to this moment, or ''."""
        if not self.road_ready():
            return '' if self.road_move else TROUBLE
        if self.cart_waits() or self.mead_cart is not None or self.cart_today():
            return ''
        return PINES_TOLD if Z('mist_pines') in self.story_regions() else ''

    def mill_talk(self, i):
        """The words are chosen when the talk opens and stay the same while it is read."""
        self.mead_talk['mill', i] = (self.mill_news(), self.mill_rows(i))
        self.folk_next(i, 'mill')

    def mill_words(self, i):
        """The words chosen by mill_talk, or new ones after a reload."""
        if ('mill', i) not in self.mead_talk:
            self.mill_talk(i)
        news, rows = self.mead_talk['mill', i]
        ticket = self.panel[i][1]
        if news == TROUBLE and self.untold(i, ticket, TROUBLE, SLEEPS_HER):
            return tuple(('小穗', line) for line in XIAOSUI)
        if news == PINES_TOLD and self.untold(i, ticket, PINES_TOLD):
            return rows+(('小穗', PINES),)
        return rows
