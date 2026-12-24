"""Xiaosui and her flour (stories/meadow.py): she paces beside the cart while the lane is closed,
pushes it to the ranch once it is free, and has something else to say every day after that.
"""
from math import atan2, dist, pi

from stories.meadow_data import (AFTER, AFTER_NIGHT, AFTER_RAIN, ARRIVED, CART, CART_SPEED,
                                 CART_WAY, JOURNAL, MEADOW, MILL, PACE, PINES, RANCH, WAITING,
                                 WAITING_FLUTE, WAITING_NIGHT, WAITING_RAIN, WAITS_AT, XIAOSUI)
from world.regions import GATES, Z, center
from world.sky import RAIN

NAP = (49, 22)  # where she sleeps during the lullaby
FLOUR = 'mead_flour'  # day on which the flour reached the ranch


def beside_gate():
    """A free cell near the ranch's western exit, for the cart."""
    gate = next(g for g in GATES[RANCH] if g['to'] == MEADOW)
    return gate['x']+2, gate['y']-3


class MeadowFlour:
    """Mixed into Field."""

    # ---- The flour ----
    def cart_time(self):
        return sum(dist(a, b)*24 for a, b in zip(CART_WAY, CART_WAY[1:]))/CART_SPEED

    def cart_arrives(self):
        self.mead_cart = None
        self.flags[FLOUR] = str(self.life.day(self.now))
        self.want_save = True
        self.make_room()
        for i in self.tide_seats():
            self.record(i, JOURNAL['cart'])

    def cart_today(self):
        """Xiaosui unloads at the ranch until the evening of the day the road opened."""
        return self.flags.get(FLOUR) == str(self.life.day(self.now)) and not self.life.night(self.now)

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
        if self.road_ready() or self.life.night(self.now):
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

    def road_pace(self, person, dt):
        """Up and down beside the cart, and a halt when someone comes to talk."""
        from activities.life import stroll_route  # life imports the stories
        person.moving = False
        near = any(p['region'] == MEADOW and dist(p['pos'], person.pos) < 44 and
                   (self.panel[i] or self.walk_to[i]) for i, p in enumerate(self.players))
        if near or any(w and w[1] == ('talk', WAITS_AT) for w in self.walk_to) or (
                self.road_move and self.road_move['phase'] != 'wait'):
            if self.road_move:
                person.direction = 6
            return
        if not person.waypoints:
            far = max(PACE, key=lambda q: dist(center(*q), person.pos))
            person.waypoints = stroll_route(person.pos, *far, MEADOW) or [center(*far)]
        x, y = person.pos
        u, v = person.waypoints[-1]
        d = dist((x, y), (u, v))
        step = 40*dt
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
            if not turn and 'road' not in self.flags:
                return tuple(('小穗', line) for line in XIAOSUI)
            if night:
                return (('小穗', WAITING_NIGHT),)
            if rain and turn % 2:
                return (('小穗', WAITING_RAIN),)
            if 'flute' in self.flags and turn % 3 == 1:
                return (('小穗', WAITING_FLUTE),)
            return tuple(('小穗', line) for line in WAITING[(turn-1) % len(WAITING)])
        if self.cart_today():
            return tuple(('小穗', line) for line in ARRIVED[turn % len(ARRIVED)])
        lines = AFTER[self.road_way()]
        rows = (('小穗', AFTER_NIGHT if night else AFTER_RAIN if rain and turn % 2 else lines[turn % len(lines)]),)
        return rows + ((('小穗', PINES),) if Z('mist_pines') in self.story_regions() else ())

    def mill_talk(self, i):
        """The words are chosen when the talk opens and stay the same while it is read."""
        self.mead_talk['mill', i] = (None, self.mill_rows(i))
        self.folk_next(i, 'mill')

    def mill_words(self, i):
        """The words chosen by mill_talk, or new ones after a reload."""
        if ('mill', i) not in self.mead_talk:
            self.mill_talk(i)
        return self.mead_talk['mill', i][1]
