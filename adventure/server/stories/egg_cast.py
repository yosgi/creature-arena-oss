"""Who takes part in the scene of an easter egg (eggs.py) and where they stand.

A partner of the story who has joined the team plays its own part: the one that walks in front
simply does it, one further back in the party walks out, and while it is in the box or with a
friend far away, the egg waits. Mixed into Eggs (egg_scene.py).
"""
from math import cos, dist, hypot, pi, sin

from field.movement import direction
from stories.eggs import FACES, MATE, PARTNER
from world.regions import TILE, center, clear

CLOSE = 10*TILE  # how near the friend must be for their partners to count
PACE, RUN = 78, 135  # pixels per second
BEHIND = 34


class EggCast:
    def egg_cast(self, egg, by, seat=None):
        """{name: actor} for the scene that trainer `by` begins and whose partner belongs to
        `seat`, or None when somebody is not there now."""
        seat = by if seat is None else seat
        mine = self.players[seat]
        cast = {PARTNER: self.egg_follower(seat, mine['slot'])}
        for name, person in egg.cast.items():
            if person.bond and person.bond == self.books[seat][mine['slot']].get('bond'):
                continue  # the scene is about this very partner
            # The leader of the party is about to walk to the place.
            taken = [center(*egg.at), *(a['pos'] for a in cast.values()), *(p['pos'] for p in self.players)]
            someone = self.egg_person(egg, person, by, taken)
            if not someone:
                return None
            cast[name] = someone
        return cast

    def egg_here(self, egg, by, seat):
        """Whether everybody of egg_cast is there. Asked for every egg in every view, so it does not
        look for places to stand."""
        bond = self.books[seat][self.players[seat]['slot']].get('bond')
        return all(person.bond and person.bond == bond or self.egg_present(egg, person, by)
                   for person in egg.cast.values())

    def egg_present(self, egg, person, by):
        if person.bond and self.shared_story_claimed(person.bond):
            return bool(self.egg_party_place(person.bond, by))
        looks = person.form or person.look is not None
        if person.at and looks:
            return True
        spot = person.spot and self.location(person.spot, egg.z)
        return bool(spot and (looks or spot.get('form') or spot.get('trainer') is not None))

    def egg_person(self, egg, person, by, taken=()):
        """Somebody of the cast where they stand, or from the party, or None."""
        if person.bond and self.shared_story_claimed(person.bond):
            at = self.egg_party_place(person.bond, by)
            return at and self.egg_follower(*at, taken=taken)
        spot = person.spot and self.location(person.spot, egg.z)
        form, look, outfit = person.form, person.look, person.outfit
        if spot and not form and look is None:
            form, look, outfit = spot.get('form', ''), spot.get('trainer'), spot.get('outfit', '')
        at = person.at or spot and (spot['x'], spot['y'])
        if not at or not form and look is None:
            return None
        return actor(center(*at), FACES[person.face], form=form, look=look, outfit=outfit, scale=person.scale,
                     place=[spot['id'], spot['kind']] if spot else None)  # drawn in the same size

    def egg_company(self, i):
        """Seats whose partners are at hand for trainer i, i first."""
        a, b = self.players[i], self.players[1-i]
        near = a['region'] == b['region'] and dist(a['pos'], b['pos']) <= CLOSE and self.egg_ready(1-i)
        return [i, 1-i] if near else [i]

    def egg_party_place(self, bond, by):
        """(seat, slot) of a partner of the story who travels along near this trainer, or None. One
        that walks in front comes first, so that nobody is there twice."""
        rows = [(slot != self.players[seat]['slot'], n, seat, slot)
                for n, seat in enumerate(self.egg_company(by)) for slot in self.party[seat]
                if self.books[seat][slot].get('bond') == bond]
        return min(rows)[2:] if rows else None

    def egg_follower(self, seat, slot, taken=()):
        """A partner of this trainer, beside them. The one in front is drawn as their follower;
        another one stands clear of `taken`."""
        p, mon = self.players[seat], self.books[seat][slot]
        face, z, leads = p.get('face', 0), p['region'], slot == p['slot']  # no face before the first step
        angle = face*pi/4
        around = [(sin(angle), -cos(angle)), (1, 0), (-1, 0), (0, -1), (0, 1), (.8, .8), (-.8, .8), (.8, -.8), (-.8, -.8)]
        walls = self.walls(seat, z)
        spots = [s for s in ([p['pos'][0]+a*BEHIND, p['pos'][1]+b*BEHIND] for a, b in around)
                 if clear(s, z, walls)] or [list(p['pos'])]
        pos = next((s for s in spots if all(dist(s, other) > 26 for other in taken)),
                   max(spots, key=lambda s: min((dist(s, other) for other in taken), default=0)))
        out = actor(pos, face, form=mon['form'], seat=seat if leads else None,
                    shiny=bool(mon.get('shiny')), scale=mon.get('size', 1))
        out.update(back=seat, slot=slot, out=0 if leads else 1)
        return out


def actor(pos, face, form='', look=None, outfit='', seat=None, **more):
    return dict(pos=list(pos), face=face, form=form, look=look, outfit=outfit, seat=seat, back=seat,
                path=[], speed=PACE, moving=False, pose='', pose_id=0, pose_until=0, emote=0,
                emote_until=0, air=0, air_at=0, up=False, out=0, in_at=None, **more)


def egg_step(a, dt):
    """Walk along the path; its next point is the last entry."""
    left = a['speed']*dt
    a['moving'] = bool(a['path'])
    while a['path'] and left > 0:
        (x, y), (u, v) = a['pos'], a['path'][-1]
        far = hypot(u-x, v-y)
        if far > .5:
            a['face'] = direction(u-x, v-y)
        if far <= left:
            a['pos'] = [u, v]
            a['path'].pop()
            left -= far
        else:
            a['pos'] = [x+(u-x)*left/far, y+(v-y)*left/far]
            left = 0


def length(pos, path):
    total = 0
    for spot in reversed(path):
        total, pos = total+dist(pos, spot), spot
    return total
