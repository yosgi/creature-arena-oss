"""Who suits an easter egg (eggs.py), when one may begin, and the hints before it.

A leading partner who suits notices the place itself; one further back in the party makes its ball
wiggle; when nobody suits, a local says something to themselves. Mixed into Eggs (egg_scene.py).
"""
import logging
from math import dist

from stories import eggs, scenes
from stories.egg_cast import CLOSE
from world.regions import TILE, center

PLAYING = '等一下，这一局还没玩完呢。'  # instead of scenes.HUSH while the trainers run about (eggs.roam)
HEAR = 5*TILE  # how near the murmur of a local is heard
WATCH = 9*TILE  # who is nearer than this to an actor watches the scene
MURMUR = (5, 45)  # seconds it stays, and before it comes back: longer each time, up to
PATIENT = 4  # times as long. It is a hint; who has heard it a few times wants to hear the birds


def egg_playing(f):
    return f.egg_scene and (f.egg_scene['egg'].z,)


def egg_hush(f, i):
    """Whoever is near one of the actors, until they turn to go home."""
    s, p = f.egg_scene, f.players[i]
    if not s or s['home'] is not None or p['region'] != s['egg'].z:
        return False
    near = i == s['seat'] or any(dist(p['pos'], a['pos']) < WATCH for a in s['cast'].values())
    return near and (s['egg'].hush or s.get('roams') and PLAYING or True)


class EggHints:
    # ---- Who suits ----
    def egg_fits(self, egg, seat, slot):
        """The take this partner brings, or None. Nobody meets itself."""
        mon = self.books[seat][slot]
        take = None if mon.get('released') else egg.who.get(mon['form'])
        bond = mon.get('bond')
        if egg.bond and bond != egg.bond:
            return None
        if take and bond and not egg.own and any(c.bond == bond for c in egg.cast.values()):
            return None
        return take

    def egg_new(self, egg, take):
        seen = self.egg_log.get(egg.id, {})
        return take not in seen and (egg.grows or not seen)

    def egg_again(self, egg, take):
        return self.egg_seen(egg.id, take) and (
            egg.again == 'always'
            or egg.again == 'day' and self.egg_days.get(egg.id) != self.egg_morning())

    def egg_open(self, egg):
        return not egg.when or bool(self.egg_ask(egg, 'when', False, self))

    def egg_ask(self, egg, part, otherwise, *args):
        """Call a function of the record. It is asked several times a second and outside a scene, so a
        mistake in it is logged once and must not reach the room."""
        try:
            return getattr(egg, part)(*args)
        except Exception:
            if (egg.id, part) not in self.egg_faults:
                self.egg_faults.add((egg.id, part))
                logging.exception('Easter egg %s: %s failed', egg.id, part)
            return otherwise

    def egg_ready(self, i, going=False):
        """On foot, without a battle, a dialogue or a story scene. A scene goes on meanwhile, also
        when it hands over a present. going: an invitation from before it waits, and so does news for
        this trainer (tick_words)."""
        return bool(self.bond_free(i, invited=going) and not self.players[i].get('ride'))

    def egg_free(self, i):
        """Whether nothing at all goes on with this trainer."""
        return bool(self.egg_ready(i) and not self.bond_choosing(i) and not self.cards_due[i]
                    and self.now-(self.gains[i] or (0, -9))[1] >= 8)

    def egg_stage(self, z=None):
        """Another story is showing something, on this map or anywhere."""
        return scenes.showing(self, but='eggs') if z is None else z in scenes.playing(self, but='eggs')

    def egg_calm(self):
        """Whether an egg may begin: news and scenes of the stories come first."""
        news = self.order_told is not None and self.order_stage() > self.order_told
        return not (self.egg_scene or self.egg_stage() or self.fog_apart() or news
                    or self.meal or self.five or self.race or self.race_until)

    def egg_seats(self, egg, i):
        """Seats whose leading partner counts when trainer i stands at the place, i first."""
        j = 1-i
        a, b = self.players[i], self.players[j]
        if (egg.both and a['region'] == b['region'] and dist(a['pos'], b['pos']) <= CLOSE
            and self.egg_free(j)):
            return [i, j]
        return [i]

    def egg_actor(self, egg, i):
        """(seat, take) of the partner who does it when trainer i begins, or None."""
        rows = [(seat, self.egg_fits(egg, seat, self.players[seat]['slot']))
                for seat in self.egg_seats(egg, i)]
        for suits in (self.egg_new, self.egg_again):
            for seat, take in rows:
                if take and suits(egg, take) and self.egg_here(egg, i, seat):
                    return seat, take
        return None

    # ---- Hints ----
    def egg_look_around(self):
        self.egg_hint, self.egg_ball = [None, None], [None, None]
        if self.egg_scene or not eggs.TABLE:
            self.egg_murmur = None
            return
        regions = {p['region'] for p in self.players}
        near = [egg for egg in eggs.TABLE.values() if egg.z in regions and self.egg_open(egg)
                and any(self.egg_far(egg, i) <= max(egg.hint*TILE, HEAR)*2 for i in (0, 1))]
        if not near or not self.egg_calm():
            self.egg_murmur = None
            return
        for i in (0, 1):
            here = sorted((e for e in near if self.egg_far(e, i) <= e.hint*TILE),
                          key=lambda e: self.egg_far(e, i))
            if not here or not self.egg_free(i):
                continue
            for egg in here:
                take = self.egg_fits(egg, i, self.players[i]['slot'])
                if (take and self.egg_new(egg, take) and (egg.both or not (self.solo and i))
                    and self.egg_here(egg, i, i)):
                    self.egg_hint[i] = egg
                    break
        for i in (0,) if self.solo else (0, 1):
            for egg in sorted(near, key=lambda e: self.egg_far(e, i)):
                if self.egg_far(egg, i) > egg.hint*TILE or not self.egg_free(i):
                    break
                if self.egg_hint[i] or self.egg_hint[1-i] is egg and 1-i in self.egg_seats(egg, i):
                    continue
                slot = next((n for n in self.party[i][1:]
                             if (take := self.egg_fits(egg, i, n)) and self.egg_new(egg, take)), None)
                if slot is not None and self.egg_here(egg, i, i):
                    self.egg_ball[i] = (egg, slot)
                    break
        self.egg_listen(near)

    def egg_far(self, egg, i):
        """Pixels from this trainer to the egg."""
        p = self.players[i]
        return dist(p['pos'], center(*egg.at)) if p['region'] == egg.z else float('inf')

    def egg_speaker(self, egg):
        """Where the murmur is heard: over the resident of that name, or None while they are not near
        the place. Anybody else stands at local_at."""
        at = center(*egg.local_at)
        for person in self.life.residents:
            if person.shown[0] == egg.local[0]:
                return person.pos if person.z == egg.z and dist(person.pos, at) <= HEAR else None
        return at

    def egg_listen(self, near):
        """A local says something to themselves when nobody gets another hint: no partner suits in
        the party of a trainer who is here. The companion of somebody who plays alone never
        changes partners."""
        def nobody(egg):
            return not any(self.egg_fits(egg, i, n) for i in (0, 1)
                           if self.egg_far(egg, i) <= max(egg.hint*TILE, HEAR) and not self.offline[i]
                           for n in (self.party[i] if not (self.solo and i) else self.party[i][:1] if egg.both else []))
        if self.egg_murmur and self.now < self.egg_murmur[1] and nobody(self.egg_murmur[0]):
            return
        self.egg_murmur = None
        for egg in near:
            said, times = self.egg_murmured.get(egg.id, (-999, 0))
            if (not egg.local or self.egg_seen(egg.id)
                or self.now-said < MURMUR[0]+MURMUR[1]*min(times, PATIENT)):
                continue
            at = self.egg_speaker(egg)
            if (at and any(p['region'] == egg.z and dist(p['pos'], at) <= HEAR and self.egg_free(i)
                    and not (self.solo and i) and self.egg_here(egg, i, i)
                    for i, p in enumerate(self.players))
                and nobody(egg)):
                self.egg_murmured[egg.id] = (self.now, times+1)
                self.egg_murmur = (egg, self.now+MURMUR[0], egg.local[1+times % (len(egg.local)-1)])
                return
