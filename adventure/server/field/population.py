"""Wild partners in the shared field: daily populations, spawning, and those pulled ashore or
lying down.
"""
import math

from activities.fishing import HOOK_STAY
from battle.trials import Trial
from creatures.field_data import (CHAPTER1_SPECIES, FORMS, GATE_CLEARANCE, POOLS,
                                  ROAMING_AGGRESSIVE, SPECIES_LEVELS, on_land)
from field.movement import direction
from field.spacing import battle_cells, near_grass, open_sites, open_spot, spread
from i18n import say
from world.regions import (HOME, OUTDOORS, REGION_IDS, SITES, TILE, TOWN, ZONES, Z, cell, center, clear,
                           near_gate)
from world.sky import RAIN

# Wild partners per outdoor zone. A screen shows about twenty of them; more felt crowded.
POPULATION = 36
# Spawn cells of nocturnal species (within 3 cells of a zone's night_perch), filled on first use.
PERCHES = {}
# The most nocturnal partners that may gather around one night_perch.
PERCH_CAP = 3


def calm_spot(z, spot):
    """Whether an aggressive chapter-one species may spawn or walk here: not in town and not
    within GATE_CLEARANCE cells of an exit.
    """
    if z >= OUTDOORS or ZONES[z].get('town'):
        return False
    x, y = cell(spot)
    return not near_gate(z, x, y, GATE_CLEARANCE)


class Population:
    """Mixed into Field."""

    def populate_wild_day(self, z):
        """Generate one shared population for a game date, without guaranteed species."""
        spots = spread(z, ZONES[z].get('population', POPULATION), self.rng)
        for j, spot in enumerate(spots):
            self.planned = spots[j+1:]
            self.spawn(z, spot)
        self.planned = []
        if z == TOWN:
            # Retain three accessible encounters near the laboratory, with random species.
            # They stand on the grass closest to the square, never on it.
            homes = [m['home'] for m in self.local[z].values()]
            # The first stands as near as can be: a few steps up the road bring it into view.
            first = near_grass(z, HOME, 1, homes, 1.5*TILE)
            for spot, level in zip(first+near_grass(z, HOME, 2, homes+first), (1, 2, 3)):
                m = self.spawn(z, spot)
                m.update(level=level, face=direction(HOME[0]-spot[0], HOME[1]-spot[1]), next=self.now+5)
        self.wild_days[REGION_IDS[z]] = self.life.day(self.now)

    def ensure_wild_day(self, z):
        if z >= OUTDOORS or self.wild_days.get(REGION_IDS[z]) == self.life.day(self.now):
            return
        # Never invalidate a live wild battle, including a battle shared across a date change.
        if any(f and not isinstance(f, Trial) and f.target['region'] == z for f in self.fights):
            return
        if any(m['down'] > self.now for m in self.local[z].values() if not m.get('hooked')):
            return
        for m in list(self.local[z].values()):
            # Fishing and habitat discoveries have their own lifecycle.
            if m.get('hooked') or m.get('habitat') is not None or m.get('water') and not m.get('lured'):
                continue
            self.downed.discard(m['id'])
            self.take(m)
        self.populate_wild_day(z)
        self.want_save = True

    def spawn(self, z, spot, key=None):
        """One wild partner at this place: the species asked for, or one of the zone that walks."""
        self.serial += 1
        kinds, weights = on_land(z)
        zone = ZONES[z]
        asked = key is not None
        if key is None and hasattr(self, 'sky'):
            if zone.get('ambusher') and self.eco.random() < .18:
                key = zone['ambusher']
            elif self.life.night(self.now) and zone.get('night_rare') and self.eco.random() < .35:
                key = kinds[1]
            elif (self.sky in RAIN and zone.get('rain_pichu')
                  and self.eco.random() < .38):
                key = 'pichu'
            elif zone.get('night_key') and self.life.night(self.now) and self.eco.random() < .3:
                key = zone['night_key']
            elif zone.get('dusk_key') and self.dusk() and self.eco.random() < .06:
                key = zone['dusk_key']
        key = key or self.rng.choices(kinds, weights)[0]
        for _ in range(6):
            # Nocturnal species drawn by day, and Shikigami drawn outside dusk, are drawn again.
            # The guaranteed opening partners and explicitly requested species are not.
            off_hours = (not asked and hasattr(self, 'sky')
                         and (zone.get('night_key') == key and not self.life.night(self.now)
                              or zone.get('dusk_key') == key and not self.dusk()))
            if not off_hours:
                break
            key = self.rng.choices(kinds, weights)[0]
        if not asked and zone.get('night_perch') and key == zone.get('night_key'):
            # Nocturnal species only spawn near their perch (the signal tower, the lamps at Maple
            # station), at least 3 cells from the door so that they do not block it. Each perch
            # holds up to PERCH_CAP; beyond that another local species takes the place.
            px, py = zone['night_perch']
            near = PERCHES.setdefault(z, [q for q in SITES[z]
                                          if max(abs(cell(q)[0]-px), abs(cell(q)[1]-py)) <= 6
                                          and not near_gate(z, *cell(q), 3)])
            crowd = sum(m['key'] == key for m in self.local[z].values())
            if near and crowd < PERCH_CAP:
                # Around the perch, too, pick the cell furthest from the others so that they do
                # not huddle.
                spot = open_spot(z, [m['home']
                                     for m in self.local[z].values()]+getattr(self, 'planned', []),
                                 self.rng, sites=near)
            else:
                # Draw another local species by the normal weights, skipping nocturnal and dusk
                # species.
                off = {zone.get('night_key'), zone.get('dusk_key')}
                rest = [(k, w) for k, w in zip(kinds, weights) if k not in off]
                if rest:
                    key = self.rng.choices([k for k, _ in rest], [w for _, w in rest])[0]
        if key in ROAMING_AGGRESSIVE and not calm_spot(z, spot):
            # Aggressive badgers do not spawn in town or within 3 cells of a road; move them to a
            # spawn far enough from the exits.
            options = ([q for q in open_sites(z) if calm_spot(z, q)]
                       or [q for q in SITES[z] if calm_spot(z, q)])
            if options:
                # Pick the one furthest from the others in this zone, to avoid clusters.
                spot = open_spot(z, [m['home']
                                     for m in self.local[z].values()]+getattr(self, 'planned', []),
                                 self.rng, sites=options)
            else:
                key = kinds[0]
        # Chapter-one species use their own level band; home species use the band of the zone.
        band = (zone['wild'] if z in (TOWN, Z('windmill_meadow'), Z('ranch'))
                else SPECIES_LEVELS.get(key, zone['wild']))
        if key == zone.get('night_key') and zone.get('town') and zone.get('night_perch'):
            # Nocturnal species in town follow the town's level band, so they do not tower over
            # the others there.
            band = zone['wild']
        self.wild[self.serial] = dict(id=self.serial, region=z, key=key, home=spot, pos=list(spot),
                                      face=0, level=self.rng.randint(*band),
                                      rank=POOLS[z].index(key) if key in POOLS[z] else 4, until=0,
                                      down=0, down_by=None, wary=0, velocity=(0, 0),
                                      next=self.now+self.rng.uniform(1, 5))

        self.local[z][self.serial] = self.wild[self.serial]
        if hasattr(self, 'eco'):
            self.give_traits(self.wild[self.serial])
        return self.wild[self.serial]

    def spawn_chapter1(self, z, spot, key, level=None):
        """Spawn one of the original chapter-one species, with rank and level band from
        field_data.CHAPTER1_SPECIES.
        Only tests and debugging call this; the game spawns them through CHAPTER1_POOLS.
        """
        m = self.spawn(z, spot, key)
        _, rank, (low, high), _, _ = CHAPTER1_SPECIES.get(m['key'], CHAPTER1_SPECIES[key])
        m.update(rank=rank, level=level if level is not None else self.rng.randint(low, high))
        return m

    def dusk(self):
        """Dusk, 16:00 to 20:00. Shikigami only comes out then."""
        return 16 <= self.life.hour(self.now) < 20

    def take(self, m):
        del self.local[m['region']][m['id']]
        del self.wild[m['id']]

    def hook(self, i, key, level, rank):
        """A hooked partner lands beside the angler. Either trainer may fight it, and throw after
        the win; it jumps back after HOOK_STAY seconds.
        """
        p = self.players[i]
        z = p['region']
        if z >= OUTDOORS:
            return None
        if p.get('ride'):
            return self.hook_afloat(i, key, level, rank)
        cx, cy = cell(p['pos'])
        walls = self.wild_walls(z)
        spots = [center(cx+dx, cy+dy)
                 for dx, dy in ((-1, 0), (1, 0), (-1, -1), (1, -1), (0, -1), (-1, 1), (1, 1),
                                (0, 1))]
        # Take the free cell furthest from both trainers, including the solo companion, so that
        # nobody overlaps.
        others = [o['pos'] for o in self.players if o['region'] == z and o is not p]
        free = [q for q in spots if clear(q, z, walls)]
        # Do not land within one cell of a battle place (or the cells it can move to,
        # spacing.battle_cells), or the two would compete for the action button.
        fights = battle_cells(z)
        free = ([q for q in free
                 if all(max(abs(cell(q)[0]-a), abs(cell(q)[1]-b)) > 1 for a, b in fights)] or free)
        spot = (max(free, key=lambda q: min([math.dist(q, o) for o in others] or [0])) if free
                else list(p['pos']))
        m = self.spawn(z, spot, key)
        m.update(key=key, level=level, rank=rank, hooked=self.now+HOOK_STAY, owner=i,
                 velocity=(0, 0), until=0, next=self.now+HOOK_STAY,
                 face=direction(p['pos'][0]-spot[0], p['pos'][1]-spot[1]))
        self.hooked.add(m['id'])
        return m

    def tick_hooked(self):
        for ident in list(self.hooked):
            m = self.wild.get(ident)
            if m is None:
                # One that is being fought is not in the field, and one that was caught or escaped
                # needs nothing more.
                if not any(f and getattr(f, 'target', None) is not None
                           and f.target.get('id') == ident for f in self.fights):
                    self.hooked.discard(ident)
                continue
            if m['down'] > self.now or m['hooked'] > self.now:
                continue
            self.hooked.discard(ident)
            self.take(m)
            for seat in self.witnesses(m['owner']):
                self.notice(seat, say('{mon}等不及，扑通一声跳回了水里。', mon=FORMS[m['key']]))

    def get_up(self):
        for ident in [n for n in self.downed if n not in self.wild
                      or self.wild[n]['down'] <= self.now]:
            self.downed.discard(ident)
            m = self.wild.get(ident)
            if not m:
                continue
            self.take(m)
            if m['down_by'] is not None:
                self.notice(m['down_by'],
                            FORMS[m['key']]+('扑通一声跳回了水里。' if m.get('hooked') or m.get('water')
                                             else '爬起来跑进了草丛。'))
