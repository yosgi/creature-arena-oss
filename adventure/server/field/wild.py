"""Shared regions. Clients request actions, never positions or catches."""
import math
from random import Random
from typing import NamedTuple

from activities.life import Life, PEOPLE, PIERS, PASSAGES, GOODS, ITEMS
from activities import shop
# Seconds a hooked partner waits on the shore (fishing.stay in progression.json).
from activities.fishing import TABLE as FISHING
from world import swimmers
HOOK_STAY = FISHING['stay']
from world.regions import FURNITURE
from creatures.roster import PARTNERS, TRAINER_NAMES
from battle.encounter import Encounter, member
from creatures.temperament import decide, Ctx, EMOTE_CODES
from battle.trials import Trial, active_slots, set_parties, difficulty

from world.regions import (ROADWORKS, MAPS, SITES, TOWN, Z, GATES, ROOMS, NAMES, OUTDOORS, TILE,
                           HOME, START, ZONES, REGION_IDS, WIDTH, HEIGHT, cell, center, neighbours,
                           clear, visible, route, zone_look, link_bend, near_gate)

# Wild partners per outdoor zone. A screen shows about twenty of them; more felt crowded.
POPULATION = 36
# Wild health grows with the number of partners that can fight; a single starter keeps the
# original protection.
WILD_HEALTH_BY_TEAM = (.75, .90, 1.0)
# The very first battles: one partner below level 3. Without this, Charmander lost seven of its
# first ten battles.
FIRST_STEPS_LEVEL, FIRST_STEPS_HEALTH = 2, .55
# Wild health and strength when the AI companion joins in solo play. Tuned with balance_report.py
# --battles --only=wild so that a battle lasts as long as fighting alone (about 25 s) and is never
# harder, even when the companion is behind.
WILD_ALLY_HEALTH, WILD_ALLY_STRENGTH = 1.7, 1.2
from creatures.growth import GROWTH
from creatures.field_data import (partner_rarity, FORM_STATS, HABITATS, POOLS, WEIGHTS, CATCH_BASE,
                                  SNEAK_RADIUS, SNEAK_DELAY, CRUSH_GAP, DOWN_SECONDS, DOWN_HOLD,
                                  DOWN_BONUS, SKITTISH, FAMILY, FORMS,
                                  CATALOG, unit, ability, CHAPTER1_SPECIES, SPECIES_LEVELS,
                                  ROAMING_AGGRESSIVE, GATE_CLEARANCE)
from field.journey import Expedition, SPOTS, TRACKS, traits, share_rule, NO_XP
from stories.chapter1 import ChapterOne
from stories.chapter2 import ChapterTwo
from stories.chapter3 import ChapterThree
from stories.chapter4 import ChapterFour, HOLDING
from stories.chapter5 import ChapterFive
from field.signs import Signposts
from world.regions import SIGNS
from activities.skills import FieldSkills
from field.spacing import spread, open_spot, open_sites, roomy, battle_cells
from stories.tide import TideStory, STORY_SPOTS
from stories.lake import LakeStory, LAKE, FIRST as LAKE_FIRST
from stories.north import NorthStory
from stories.ranch import RanchStory, FRAUD, HUT, RETURN
from stories.fog import FogStory
from stories.school import SchoolStory
from stories.ranch_life import RanchLife
from activities.map_play import MapPlay
# Gyms has to come before Expedition in the class order.
from activities.gyms import Gyms
from world import titles
from activities import mounts
from activities.steeds import Steeds
from stories.reins import Reins
from stories.bay import BayStory, PANELS as BAY_PANELS, BAY
from stories.valley import ValleyStory, VALLEY, FAREWELL as VALLEY_FAREWELL, VILLAGE_CELLS
from stories import maple_town
from stories.maple_town import MapleTown

assert NAMES == [name for name, _ in HABITATS]
# Elites and legends stay secret until found, so the static index carries only what the client needs.
PUBLIC_SPOTS = {k: {f: v[f] for f in ('id', 'z', 'kind', 'name') if f in v}
                for k, v in SPOTS.items()}
PUBLIC_SPOTS.update({k: dict(id=k, kind='story', z=TOWN) for k in STORY_SPOTS})
PUBLIC_SPOTS.update({k: dict(id=k, kind='story', z=BAY) for k in BAY_PANELS})
WORLD = dict(catalog=CATALOG, formStats=FORM_STATS, statGrowth=GROWTH,
             skills={k: ability(k) for k in FORMS}, spots=PUBLIC_SPOTS, tracks=TRACKS, items=ITEMS,
             shops=[n+OUTDOORS for n in GOODS], zones=NAMES, parents=[r[0] for r in ROOMS],
             rooms=[r[4] for r in ROOMS], names={k: FORMS[k] for k in FAMILY}, forms=FORMS,
             tile=TILE,
             links=[[z, g['to']] for z in range(OUTDOORS) for g in GATES[z]
                    if z < g['to'] < OUTDOORS])
WORLD['trainerNames'] = TRAINER_NAMES
# The town loop line, its timetable and stalls; the client draws the trains from the same table.
WORLD['town'] = maple_town.public()
WORLD['swimmers'] = swimmers.SCHOOLS
WORLD['shopLabels'] = {n+OUTDOORS: label for n, label in shop.LABELS.items()}
WORLD['signs'] = [list(s) for s in SIGNS]
# Outfit catalogue: name, price, description. The client draws each look by its key.
WORLD['outfits'] = shop.OUTFITS
WORLD['accessorySlots'] = shop.ACCESSORY_SLOTS
WORLD['gearEffects'] = {key: spec[2] for key, spec in shop.GEAR_EFFECTS.items()}
# Spawn cells of nocturnal species (within 3 cells of a zone's night_perch), filled on first use.
PERCHES = {}
# The most nocturnal partners that may gather around one night_perch.
PERCH_CAP = 3
# Zone looks (ground, trees, particles, music family) and world map cells. The client draws from
# these properties, not from fixed indexes.
WORLD['looks'] = [zone_look(z) for z in range(OUTDOORS)]
# Curve of each road on the world map, one entry per item in links.
WORLD['bends'] = [link_bend(a, b) for a, b in WORLD['links']]
# Stable region ids in runtime order (zones, then rooms). Messages still use the integer index.
WORLD['regionIds'] = list(REGION_IDS)
WORLD['titles'] = titles.public()
WORLD['mounts'] = mounts.public()


# Evidence of which each trainer finds one half, by room id.
CLUE_HALVES = {
    'room.lighthouse': ('合照里的救援船，船头有一道白漆。', '灯塔值班表上，最后一班没有签退。'),
    'room.wreck_hold': ('船头的白漆下刻着救援队的编号。', '航海钟停在六点十分，和灯塔的日志一致。'),
    'room.photo_studio': ('底片上还有一只年迈的伙伴。', '相机背面写着「电龙」。'),
}


# Speed in pixels per second. Sneaking wins over everything; running is x1.25 and a fresh loaf
# x1.5, and the larger one applies rather than both.
WALK = 90
SNEAK_SPEED = 45
RUN_RATE = 1.25
BREAD_RATE = 1.5
OUTDOOR_COMPANION_GAP = 3 * TILE
INDOOR_COMPANION_GAP = 2 * TILE


def walk_speed(sneak, run=False, bread=False):
    if sneak:
        return SNEAK_SPEED
    return WALK*max(RUN_RATE if run else 1, BREAD_RATE if bread else 1)


def wild_health(team_size, level=99):
    if team_size == 1 and level <= FIRST_STEPS_LEVEL:
        return FIRST_STEPS_HEALTH
    return WILD_HEALTH_BY_TEAM[team_size - 1]


def ally_foe(m, team_size, level=99):
    """A wild opponent when the AI companion joins: more health and strength."""
    return dict(unit(m, wild_health(team_size, level)*WILD_ALLY_HEALTH),
                strength=WILD_ALLY_STRENGTH)


# When a straight push hits a corner and the open path is this close (in pixels), slide along the
# edge. Stepped boardwalks have many such corners.
CORNER = TILE


def round_corner(x, y, dx, dy, z, walls):
    """How far (signed pixels) this step should shift sideways when the way ahead is blocked, or
    0.
    Only for pushes that point mostly along one axis, including one 22.5 degree notch of a gamepad
    stick. A diagonal push keeps sliding along the wall.
    """
    side = abs(dx) > abs(dy)  # moving left or right: shift up or down
    ahead, drift = (dx, dy) if side else (dy, dx)
    if not ahead or abs(drift) > abs(ahead)*.45:
        return 0
    at = lambda k, go = 0: [x+go, y+k] if side else [x+k, y+go]
    if clear(at(0, ahead), z, walls):
        return 0
    def gap(sign):
        for k in range(1, CORNER+1):
            if not clear(at(sign*k), z, walls):
                return None
            if clear(at(sign*k, ahead), z, walls):
                return k
    left, right = gap(-1), gap(1)
    # Pushing straight at a tree or a rock, with both sides about equally near (within a pixel):
    # stop in front of it, so that the action button works.
    if left is None and right is None or None not in (left, right) and abs(left-right) <= 2:
        return 0
    sign = -1 if right is None or left is not None and left < right else 1
    near = left if sign < 0 else right
    return sign*min(near, math.hypot(dx, dy))


def step_player(x, y, dx, dy, z, walls, slip=0, steering=False):
    """Take one step and return the new position. While sliding round a corner the slight tilt of
    the stick is ignored, otherwise the two cancel out beside the gap.
    """
    side = abs(dx) > abs(dy)
    if slip:
        return (x, y+slip) if side else (x+slip, y)
    # With a stick, move along the main axis first; the slight tilt would push someone who just
    # reached the gap back behind the wall.
    for across in ((side, not side) if steering else (True, False)):
        if across and clear([x+dx, y], z, walls):
            x += dx
        elif not across and clear([x, y+dy], z, walls):
            y += dy
    return x, y


def direction(dx, dy):
    return round(math.atan2(-dx, dy)*4/math.pi) % 8


class Capture(NamedTuple):
    rate: int
    reason: str
    quiet: int
    behind: int
    down: bool


def calm_spot(z, spot):
    """Whether an aggressive chapter-one species may spawn or walk here: not in town and not
    within GATE_CLEARANCE cells of an exit.
    """
    if z >= OUTDOORS or ZONES[z].get('town'):
        return False
    x, y = cell(spot)
    return not near_gate(z, x, y, GATE_CLEARANCE)


class Field(Gyms, NorthStory, Reins, Expedition, Signposts, FieldSkills, ChapterOne, ChapterTwo,
            ChapterThree, ChapterFour, ChapterFive, TideStory, RanchStory, RanchLife, MapPlay,
            LakeStory, FogStory, SchoolStory, BayStory, ValleyStory, MapleTown, titles.MapTitles,
            Steeds, mounts.Mounts):
    # Places that are not open yet (regions.ROADWORKS). Tests of the older chapters replace this
    # with an empty set.
    roadworks = ROADWORKS

    def __init__(self, players, solo, seed=None):
        self.players, self.solo = players, solo
        self.rng = Random(seed)
        self.life = Life(seed)
        self.now = self.serial = 0
        self.axis, self.paths = [None, None], [[], []]
        self.events, self.cooldown = [None, None], [0, 0]
        # For a few seconds after a battle, aggressive wild partners do not attack.
        self.grace = [0, 0]
        self.fights = [None, None]
        self.results = [None, None]
        self.changes = [0, 0]
        self.books = []
        self.wild = {}
        self.local = [dict() for _ in MAPS]
        self.walk_to = [None, None]
        # A touch stick pushed all the way runs, only for that movement.
        self.dash = [False, False]
        # Set at key moments such as unlocking a signpost; the room then saves within a second.
        # The room notices catches and doors by itself.
        self.want_save = False
        self.notices = [None, None]
        self.finds = [set(), set()]
        self.harvest = {}
        self.shakes = {}
        self.quiet_at = [0, 0]
        self.respawn = []  # Legacy save field; ordinary encounters no longer respawn individually.
        self.wild_days = {}
        self.downed = set()
        # Ids of partners pulled ashore and waiting for a battle. Left alone they jump back, and
        # they do not count towards the zone's population.
        self.hooked = set()
        # The latest partner each seat received (catch, befriend...); the client shows the reward
        # from it.
        self.gains = [None, None]
        self.gain_serial = Random().randrange(1<<20)
        self.brain = self.refresh = self.last_refresh = 0
        self.tracking = [None, None]
        self.init_skills()
        self.init_play()
        for i, p in enumerate(players):
            starter = PARTNERS[p['partner']]['id']
            offset = OUTDOOR_COMPANION_GAP if solo else 30
            p.update(region=TOWN, pos=[START[0]+i*offset, START[1]], lead=starter, slot=0,
                     sneak=False, run=False, moving=False)
            self.books.append([member(starter, 1, TOWN)])
        self.init_journey(seed)
        # Allocate the first day's shared field; every slot is a random draw.
        # Town is generated last so its three nearby beginner encounters remain easy to find.
        for z in [n for n in range(len(SITES)) if n != TOWN] + [TOWN]:
            self.populate_wild_day(z)

        self.init_signs()
        self.init_titles()
        self.init_tide_story()
        self.init_lake()
        self.init_fog()
        self.init_valley()
        self.init_ranch()
        self.init_bay()
        self.init_town()
        self.init_ch1()
        self.init_ch2()
        self.init_ch3()
        self.init_ch4()
        self.init_ch5()
        self.init_gyms()
        self.init_school()
        self.init_mounts()
        self.init_north()

    def populate_wild_day(self, z):
        """Generate one shared population for a game date, without guaranteed species."""
        spots = spread(z, ZONES[z].get('population', POPULATION), self.rng)
        for j, spot in enumerate(spots):
            self.planned = spots[j+1:]
            self.spawn(z, spot)
        self.planned = []
        if z == TOWN:
            # Retain three accessible encounters near the laboratory, with random species.
            for dx, dy, level in [(-48, -24, 2), (0, 48, 1), (48, -24, 3)]:
                m = self.spawn(z, [HOME[0]+dx, HOME[1]+dy])
                m.update(level=level, face=direction(-dx, -dy), next=self.now+5)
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
            if m.get('hooked') or m.get('habitat') is not None or m.get('water'):
                continue
            self.downed.discard(m['id'])
            self.take(m)
        self.populate_wild_day(z)
        self.want_save = True

    def spawn(self, z, spot, key=None):
        self.serial += 1
        zone = ZONES[z]
        asked = key is not None
        if key is None and hasattr(self, 'sky'):
            if zone.get('ambusher') and self.eco.random() < .18:
                key = zone['ambusher']
            elif self.life.night(self.now) and zone.get('night_rare') and self.eco.random() < .35:
                key = POOLS[z][1]
            elif (self.sky in ('小雨', '阵雨', '雷雨') and zone.get('rain_pichu')
                  and self.eco.random() < .38):
                key = 'pichu'
            elif zone.get('night_key') and self.life.night(self.now) and self.eco.random() < .3:
                key = zone['night_key']
            elif zone.get('dusk_key') and self.dusk() and self.eco.random() < .06:
                key = zone['dusk_key']
        key = key or self.rng.choices(POOLS[z], WEIGHTS)[0]
        for _ in range(6):
            # Nocturnal species drawn by day, and Shikigami drawn outside dusk, are drawn again.
            # The guaranteed opening partners and explicitly requested species are not.
            off_hours = (not asked and hasattr(self, 'sky')
                         and (zone.get('night_key') == key and not self.life.night(self.now)
                              or zone.get('dusk_key') == key and not self.dusk()))
            if not off_hours:
                break
            key = self.rng.choices(POOLS[z], WEIGHTS)[0]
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
                rest = [(k, w) for k, w in zip(POOLS[z], WEIGHTS) if k not in off]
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
                key = POOLS[z][0]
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

    def stop(self, i):
        line = self.life.lines[i]
        if line and line['phase'] == 'fight':
            # Story transfers and duel starts interrupt a fishing line: say so and give no catch.
            self.notice(i, '钓线断了，它游走了。')
        self.panel[i] = None
        self.life.talk[i] = self.life.lines[i] = None
        self.walk_to[i] = None
        self.tracking[i] = None
        self.axis[i] = None
        self.dash[i] = False
        self.paths[i].clear()
        self.players[i]['moving'] = False

    def capture(self, i, m):
        """Return the field throw rate, why a throw is not allowed, and active bonuses, or None
        out of reach.
        A direct throw needs either a level advantage of CRUSH_GAP for the lead partner, or a
        partner you have just knocked down. Anything else has to be fought first.
        """
        p = self.players[i]
        a, b = p['pos'], m['pos']
        d = math.dist(a, b)
        afloat = self.within(i, m)
        if (m['region'] != p['region'] or d > 102
            or not (visible(a, b, p['region']) if afloat is None else afloat)):
            return None
        gap = m['level'] - self.books[i][p['slot']]['level']
        if m['down'] > self.now:
            if i not in m.get('down_team', [m['down_by']]):
                return Capture(0, '好友击倒的', 0, 0, True)
            # A partner lying down ignores sneaking, facing and distance; only rarity and level
            # gap count.
            rate = CATCH_BASE[m['rank']] + DOWN_BONUS - (5*gap if gap > 0
                                                         else 0) + shop.ball_bonus(self, i, True)
            return Capture(max(25, min(95, rate)), '', 0, 0, True)
        angle = m['face']*math.pi/4
        behind = -(a[0]-b[0])*math.sin(angle)+(a[1]-b[1])*math.cos(angle) < -d*.55
        quiet = p['sneak'] and d <= SNEAK_RADIUS and self.now >= self.quiet_at[i]
        reason = ''
        if m.get('hooked') and m.get('owner') != i:
            reason = '好友钓上来的'
        elif m.get('hooked'):
            # A hooked partner always has to be beaten first, whatever the level gap.
            reason = '先对战'
        elif m['wary'] & (1<<i):
            reason = '警觉'
        elif m['rank'] >= 5:
            reason = '稀有'
        elif -gap < CRUSH_GAP:
            reason = '先对战'
        # The bigger the advantage, the easier the catch: +15 at exactly 3 levels, +3 for each
        # further level, at most +30.
        crush = min(30, 15 + 3*(-gap-CRUSH_GAP))
        penalty = round(max(0, d-SNEAK_RADIUS)*.32)
        rate = (0 if reason
                else max(
                    2, min(85, CATCH_BASE[m['rank']]+crush+14*quiet+8*behind-penalty+shop.ball_bonus(self, i, False))))
        return Capture(rate, reason, 14*quiet, 8*behind, False)

    def chance(self, i, m):
        info = self.capture(i, m)
        return info.rate if info else 0

    def start(self, i, m):
        p = self.players[i]
        partner = self.books[i][p['slot']]
        slots = active_slots(self, i)
        ally = self.companion_joins(i)
        if ally:
            self.mate_keeps_pace()
        lineup = [unit(partner), ally_foe(m, len(slots), partner['level']) if ally
                  else unit(m, wild_health(len(slots), partner['level']))]
        fight = self.fights[i] = Encounter(partner, m, lineup)
        fight.host = i
        fight.seats = [i]
        fight.slots = slots
        fight.used = {p['slot']}
        set_parties(fight.game, [[unit(self.books[i][n]) for n in fight.slots], [lineup[1]]])
        if self.sky in ('小雨', '阵雨', '雷雨'):
            fight.game.spec['terrain'] = 'electric' if self.sky == '雷雨' else 'water'
        if m.get('water'):
            fight.game.spec['terrain'] = 'water'
        shop.boost_battle(self, i, fight)
        if ally:
            self.enter_wild(1-i, fight, ai=True)
        self.changes[i] += 1
        p['battling'] = True
        # Reserve by removing it from the shared field in the same server action.
        self.take(m)

    def companion_joins(self, i):
        """In solo play the AI companion joins a wild battle from the start when she is in the
        same zone and free.
        """
        j = 1-i
        return bool(self.solo and i == 0 and self.books[j] and not self.fights[j]
                    and not self.ch3_rival_away() and not self.fog_apart()
                    and self.players[j]['region'] == self.players[i]['region'])

    def nearby_wild_fight(self, i):
        """Only a free, nearby human can join the other trainer's live encounter."""
        j = 1-i
        f = self.fights[j]
        p, other = self.players[i], self.players[j]
        if (self.solo or self.offline[i] or self.offline[j] or self.fights[i] or self.results[i]
            or self.staff_approach[i] or self.panel[i] or self.life.talk[i] or self.life.lines[i]
            or self.invite or not isinstance(f, Encounter) or len(f.seats) != 1 or f.retreating
            or f.outcome or f.game.winner or p['region'] != other['region'] or self.fog_apart()
            or math.dist(p['pos'], other['pos']) > 110
            or not (p.get('ride') and other.get('ride')
                    or visible(p['pos'], other['pos'], p['region']))):
            return None
        return f

    def join_wild(self, i, ident):
        f = self.nearby_wild_fight(i)
        if not f or ident != f.game.id:
            return
        self.enter_wild(i, f)

    def enter_wild(self, i, f, ai=False):
        """The second trainer (a player, or the AI companion in solo play) enters this wild battle
        with their own team.
        """
        slots = active_slots(self, i)
        party = [unit(self.books[i][n]) for n in slots]
        if shop.active(self.life, i, 'tonic', self.now):
            f.ally_tonic = self.life.effects[i].pop('tonic')
            for mon in party:
                mon['mult'] = round(mon.get('mult', 1)*shop.TONIC_RATE, 6)
        self.stop(i)
        f.join(i, slots, party, ai)
        self.fights[i] = f
        self.players[i]['battling'] = True
        self.changes[i] += 1

    def remove(self, i, m, caught, coins=True):
        coins = 3+m["rank"] if coins else 0
        self.life.coins[i] += coins
        if caught:
            # The client shows this reward from the throw animation (events), so it is not
            # recorded again here.
            self.add_mon(i, dict(member(m['key'], m['level'], m['region']), **traits(m)),
                         source='throw')
        return coins

    def knock_down(self, i, m, team=None):
        """The battle is won: the partner lies where it is and only the winner may throw. After a
        while it gets up and runs.
        """
        # Hold it longer while the result is still open (DOWN_HOLD); the 20 second countdown
        # starts when the player continues. It also gets up after DOWN_HOLD if nobody ever closes
        # the result.
        m.update(down=self.now+DOWN_HOLD, down_by=i, down_team=list(team or [i]), velocity=(0, 0),
                 until=0, next=self.now+DOWN_HOLD)
        self.wild[m['id']] = self.local[m['region']][m['id']] = m
        self.downed.add(m['id'])

    def close_result(self, i):
        """Close the result: partners this seat knocked down start their 20 second countdown now.
        Clearing a result after a disconnect goes through here too.
        """
        done = self.results[i]
        m = self.wild.get(done.get('downId')) if done and done.get('down') else None
        if m and i in m.get('down_team', [m['down_by']]) and m['down'] > self.now:
            m['down'] = m['next'] = min(m['down'], self.now+DOWN_SECONDS)
        # The protection after a battle counts from closing the result, however long the player
        # looked at it.
        self.grace[i] = max(self.grace[i], self.now + 10)
        self.changes[i] += 1
        self.results[i] = None
        self.gym_result(i)
        if done and done.get('tideStory'):
            self.tide_reveal(i)
        if done and done.get('lakeStory'):
            self.tide_open(i, done['lakeStory'])
        if done and done.get('fogStory'):
            self.tide_open(i, done['fogStory'])
        if done and done.get('schoolStory'):
            self.school_result_closed(i)
        if done and done.get('bayStory'):
            self.bay_after_result(i, done['bayStory'])
        if done and done.get('valleyStory'):
            self.valley_told.add(i)
            self.tide_open(i, VALLEY_FAREWELL)
        if done and done.get('ranchStory'):
            self.ranch_flee()
            self.tide_open(i, RETURN)
        if done and done.get('northStory'):
            self.tide_open(i, done['northStory'])
        if done and done.get('meadowStory'):
            self.close_road_result(i)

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

    def finish(self, i, outcome):
        fight = self.fights[i]
        if not fight:
            return
        self.grace[i] = self.now + 10
        if isinstance(fight, Trial):
            return self.finish_trial(fight, outcome)
        fight.game.close()
        host = fight.host
        m = fight.target
        joined = fight.game.joined
        participants = fight.seats if joined else [host]
        if outcome == 'victory':
            # The AI companion never throws; knocked-down partners are left for the player.
            capture_seats = [host] if m.get('hooked') or self.solo else participants
            self.knock_down(host, m, capture_seats)
        else:
            self.wild[m['id']] = self.local[m['region']][m['id']] = m
            if m.get('hooked'):
                m['hooked'] = self.now+HOOK_STAY
        for seat in fight.seats:
            p = self.players[seat]
            self.grace[seat] = self.now+10
            p['battling'] = False
            self.changes[seat] += 1
            self.fights[seat] = None
            if seat not in participants:
                if fight.ally_tonic is not None and fight.ally_tonic > self.now:
                    self.life.effects[seat]['tonic'] = fight.ally_tonic
                self.notice(seat, '战斗已结束。')
                continue
            before = fight.partner if seat == host else self.books[seat][p['slot']]
            after = before
            coins = refill = 0
            teammates, growth = [], []
            if outcome == 'victory':
                used = fight.used if seat == host else fight.ally_used
                teammates, growth = self.grow_team(seat, used, m)
                after = self.books[seat][p['slot']]
                self.stats[seat]['battles'] += 1
                self.record(seat, '击败了'+FORMS[m['key']])
                coins = 3+m['rank']
                self.life.coins[seat] += coins
                if not self.life.bags[seat]['balls'] and not self.ch4_holding(seat):
                    refill = self.life.bags[seat]['balls'] = 1
            # The AI companion gets experience, but nobody closes a result for it. Keep none, or
            # it would count as still in battle forever.
            if self.solo and seat == 1:
                continue
            if outcome != 'retreat':
                self.results[seat] = dict(kind='wildResult', result=outcome, key=m['key'],
                                          level=m['level'], before=before, after=after,
                                          gained=after['xp']-before['xp'], coins=coins,
                                          refill=refill, teammates=teammates,
                                          down=DOWN_SECONDS if outcome == 'victory'
                                          and seat in m['down_team'] else 0,
                                          afloat=bool(m.get('water')), downId=m['id'],
                                          **self.growth_result(seat, growth,
                                                               share_rule() if outcome == 'victory'
                                                               else NO_XP.get(outcome, '')))

    async def advance(self, i):
        fight = self.fights[i]
        if not fight or fight.host != i:
            return
        outcome = await fight.tick(self.rng)
        if isinstance(fight, Encounter):
            for n, slots, used in ((0, fight.slots, fight.used),
                                   (1, fight.ally_slots, fight.ally_used)):
                if not slots:
                    continue
                frame = fight.game.frame(n)
                if frame:
                    uid = frame['state'].get('active', {}).get(frame['side'])
                    if uid:
                        used.add(slots[frame['state']['units'][uid]['slot']])
        if self.fights[i] is fight and outcome:
            self.finish(i, outcome)

    def notice(self, i, text):
        self.notices[i] = [self.now, text]

    def story_regions(self):
        """The shared adventure map reveals destinations as the current story is completed."""
        return self._story_regions()-self.roadworks

    def _story_regions(self):
        if not self.tide_story['active']:
            return set(range(OUTDOORS))
        meadow, ranch, lake = (Z(key) for key in ('windmill_meadow', 'ranch', 'starfall_lake'))
        opening = {TOWN, meadow, ranch, lake}
        # Keep places already reached in existing saves accessible.
        reached = {z for row in self.visited for z in row if 0 <= z < OUTDOORS}
        for p in self.players:
            z = p['region']
            reached.add(z if z < OUTDOORS else ROOMS[z-OUTDOORS][0])
        visible = {TOWN} | reached
        if self.tide_seen_gym() and any(self.tide_story['choice']):
            visible.add(meadow)
        if self.road_ready():
            visible.update((meadow, ranch))
        if FRAUD in self.flags:
            visible.update((meadow, ranch, lake))
        if self.lake_roads_open():
            visible.add(lake)
            # Beyond the authored opening, reveal the existing neighboring routes
            # as the shared expedition reaches them.
            for z in (reached-opening) | {lake}:
                visible.update(g['to'] for g in GATES[z] if g['kind'] == 'gate')
        return visible

    def road_ahead(self, revealed):
        """Roads for wayfinding: the open ones plus those that appear once you walk there (see the
        last part of story_regions).
        """
        opening = {TOWN, *(Z(key) for key in ('windmill_meadow', 'ranch'))}
        def passable(a, b):
            if self.gate_open(a, b, revealed):
                return True
            return self.lake_roads_open() and a not in opening and not self.road_blocked(a, b)
        return passable

    def gate_open(self, source, dest, revealed=None):
        if source >= OUTDOORS or dest >= OUTDOORS:
            return True
        if revealed is None:
            revealed = self.story_regions()
        return source in revealed and dest in revealed and not self.road_blocked(source, dest)

    def under_works(self, source, dest):
        return dest in self.roadworks and source not in self.roadworks

    def road_blocked(self, source, dest):
        return (self.tide_story['active'] and {source, dest} == {Z('windmill_meadow'), Z('ranch')}
                and not self.road_ready())

    def walls(self, i, z):
        walls = set(FieldSkills.walls(self, i, z))
        walls.update(self.gym_walls(z))
        walls.update(self.school_walls(z))
        walls.update(self.north_walls(z))
        if z == VALLEY:
            walls |= self.valley_walls()
        if self.tide_story['active'] and z == Z('windmill_meadow') and not self.road_ready():
            road = SPOTS['road']
            walls.add((road['x'], road['y']))
        if z < OUTDOORS and (self.tide_story['active'] or self.roadworks):
            revealed = self.story_regions()
            walls.update((g['x'], g['y']) for g in GATES[z]
                         if g['kind'] == 'gate' and not self.gate_open(z, g['to'], revealed))
            # The roadwork fence is three cells wide, so there is no way around it.
            walls.update((g['x']+n, g['y']) for g in GATES[z] if g['kind'] == 'gate'
                         and self.under_works(z, g['to']) for n in (-1, 1))
        return walls | self.bay_walls(z)

    def wild_walls(self, z):
        # Wild partners stay out of the old village. super() goes down the class chain, so the
        # broken bridge, cut trees and rocks count too.
        walls = super().wild_walls(z)
        return set(walls)|VILLAGE_CELLS if z == VALLEY else walls

    def interact(self, i, value):
        p = self.players[i]
        z = p['region']
        walls = self.walls(i, z)
        if isinstance(value, dict) and 'skill' in value:
            # Field skill: walk up to the obstacle, then use it there (skills.py).
            found = self.skill_target(i, value['skill'])
            if not found:
                return
            dest, target = found
        elif isinstance(value, dict) and 'play' in value:
            # Small things to do, like sitting down or a sand castle: act on the spot when in
            # reach, otherwise walk there first.
            found = self.play_target(i, value['play'])
            if not found:
                return
            dest, target = found
            if dest == p['pos']:
                return self.play_use(i, target[1])
        elif type(value) is int and 0 <= value < len(GATES[z]):
            gate = GATES[z][value]
            if gate['kind'] == 'gate' and self.road_blocked(z, gate['to']):
                if z == Z('windmill_meadow'):
                    return self.visit(i, 'road')
                return self.notice(i, '麦田小径另一侧被卡比兽堵住了。')
            if gate['kind'] == 'gate' and self.under_works(z, gate['to']):
                return self.notice(i, '前面还在修路，过些日子再来吧。')
            if gate['kind'] == 'gate' and not self.gate_open(z, gate['to']):
                return
            dest = center(gate['x'], gate['y'])
            target = ('gate', gate)
        elif value == 'inspect' and z >= OUTDOORS:
            x, y = MAPS[z]['inspect']
            dest = center(x, y+1)
            target = ('inspect', z)
        elif value == 'counter' and z-OUTDOORS in GOODS:
            dest = center(5, 3)
            target = ('counter', z-OUTDOORS)
        elif isinstance(value, dict) and type(value.get('talk')) is int:
            n = value['talk']
            if not 0 <= n < len(PEOPLE):
                return
            r, x, y = self.life.post(n)
            if r != z:
                return
            choices = [center(*pt) for pt in neighbours(x, y) if clear(center(*pt), z, walls)]
            dest = min(choices, key=lambda pt: math.dist(p['pos'], pt))
            target = ('talk', n)
        elif isinstance(value, dict) and type(value.get('prop')) is int:
            n = value['prop']
            if z < OUTDOORS or not 0 <= n < len(FURNITURE[z-OUTDOORS]):
                return
            name, x, y, w, h, note = FURNITURE[z-OUTDOORS][n]
            choices = [center(*pt) for a in range(x, x+w) for b in range(y, y+h)
                       for pt in neighbours(a, b) if clear(center(*pt), z, walls)]
            dest = min(choices, key=lambda pt: math.dist(p['pos'], pt))
            target = ('prop', name+' · '+note)
        elif value == 'pier' and z in PIERS:
            x, y = PIERS[z]
            dest = center(x, y-1)
            target = ('~', (z, x, y))
        elif (isinstance(value, dict) and type(value.get('route')) is int
              and value['route'] in self.life.found):
            _, a, b, _ = PASSAGES[value['route']]
            r, x, y = a if a[0] == z else b
            if r != z:
                return
            dest = next(center(*pt) for pt in neighbours(x, y) if clear(center(*pt), z))
            target = ('shortcut', (z, x, y))
        elif isinstance(value, list) and len(value) == 2 and all(type(n) is int for n in value):
            x, y = value
            if z >= OUTDOORS or not (0 <= x < WIDTH and 0 <= y < HEIGHT):
                return
            kind = MAPS[z]['rows'][y][x]
            if kind not in 'TR~' or math.dist(p['pos'], center(x, y)) > 530:
                return
            choices = [center(*pt) for pt in neighbours(x, y) if clear(center(*pt), z, walls)]
            if not choices:
                return self.notice(i, '从边上靠近试试')
            dest = min(choices, key=lambda pt: math.dist(p['pos'], pt))
            target = (kind, (z, x, y))
        else:
            return
        self.stop(i)
        self.paths[i] = route(p['pos'], dest, z, travel=True, blocked=walls)
        if self.paths[i]:
            self.walk_to[i] = (dest, target)

    def arrive(self, i):
        p = self.players[i]
        dest, (kind, obj) = self.walk_to[i]
        self.stop(i)
        if math.dist(p['pos'], dest) > 2:
            return
        if kind == 'spot':
            return self.inspect(i, obj)
        if kind == 'sign':
            return self.read_sign(i, obj)
        if kind == 'skill':
            return self.use_skill(i, obj)
        if kind == 'play':
            return self.play_use(i, obj)
        if kind == 'gym':
            return self.gym_arrive(i, obj)
        if kind == 'gate':
            return self.cross(i, obj)
        if kind in ('talk', 'counter'):
            if kind == 'talk' and self.life.post(obj)[0] != p['region']:
                return self.notice(i, '已经换地方了。')
            # Self-service counters face north. The harbour ones have no resident in the room, so
            # the position cannot come from a resident number.
            _, x, y = (obj+OUTDOORS, 5, 3) if kind == 'counter' else self.life.post(obj)
            p['face'] = 4 if kind == 'counter' else direction(x*TILE+12-dest[0], y*TILE+12-dest[1])
            return self.life.speak(self, i, obj, kind == 'counter')
        if kind == 'prop':
            return self.notice(i, obj)
        if kind == 'inspect':
            self.finds[i].add(obj)
            p['face'] = 4
            if obj == HUT and self.ranch_evidence(i):
                return
            note = ROOMS[obj-OUTDOORS][6]
            clue = CLUE_HALVES.get(REGION_IDS[obj])
            if clue:
                # Two players each hold half of the evidence. Alone, you read both halves.
                extra = '\n'.join(clue) if self.solo else clue[i]
                # The key holds the stable room id; saves.py migrates older numeric keys such as
                # evidence:16.
                self.seen[i]['evidence:'+REGION_IDS[obj]] = extra
                self.record(i, extra)
                note += '\n'+extra
            return self.notice(i, note)
        z, x, y = obj
        u, v = center(x, y)
        p['face'] = direction(u-dest[0], v-dest[1])
        if self.life.passage(self, i, obj):
            return
        if kind == '~' and not ZONES[z].get('lava'):
            return self.life.cast(self, i, z, x, y)
        self.shakes[obj] = self.now
        if self.harvest.get(obj, 0) > self.now:
            return self.notice(i, '刚刚找过了')
        self.harvest[obj] = self.now+45
        # Shaking a tree, turning a stone or splashing startles one nearby wild partner, which
        # walks towards you.
        nearby = [m for m in self.local[z].values() if m['down'] <= self.now and
                  math.dist(m['pos'], dest) < 285 and visible(m['pos'], dest, z)]
        if not nearby:
            return self.notice(i, {'T': '树叶沙沙响，什么也没掉下来。',
                                   'R': '石头下有一道浅浅的爪印。'}.get(kind, '水下闪过一道银光。'))
        m = min(nearby, key=lambda m: math.dist(m['pos'], dest))
        a, b = m['pos']
        self.run(m, dest[0]-a, dest[1]-b, 68)
        m.update(until=self.now+max(0, math.dist(m['pos'], dest)-28)/68, next=self.now+5)
        self.notice(i, FORMS[m['key']]+'听到了动静！')

    def companion_landing(self, origin, z, seat):
        """Find free ground beside the leader for the companion after a door or a warp."""
        blocked = self.walls(seat, z)
        gap = INDOOR_COMPANION_GAP if z >= OUTDOORS else OUTDOOR_COMPANION_GAP
        x, y = origin
        for step in range(gap, 0, -TILE):
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                point = [x+dx*step, y+dy*step]
                if clear(point, z, blocked) and visible(origin, point, z, blocked):
                    return point
        return origin.copy()

    def cross(self, i, obj):
        z = obj['to']
        if self.road_blocked(self.players[i]['region'], z):
            self.stop(i)
            return self.notice(i, '卡比兽堵住了麦田小径，先想办法让它挪开吧。')
        if not self.gate_open(self.players[i]['region'], z):
            self.stop(i)
            return
        if self.school_shut(i, z):
            return self.stop(i)
        if self.bay_hold_shut(z):
            self.stop(i)
            return self.notice(i, '黑衣人守着舱口，不让人进去。')
        if self.town_leaving(i, obj):
            return
        lake_entry = self.players[i]['region'] == Z('ranch') and z == LAKE
        leaving = self.players[i]['region'] == TOWN and z == Z('windmill_meadow')
        for seat in ([0, 1] if self.solo else [i]):
            self.stop(seat)
            a = self.players[seat]
            a.update(region=z, pos=center(*obj['landing']), face=4 if z >= OUTDOORS else 0)
            if seat != i:
                a['pos'] = self.companion_landing(a['pos'], z, seat)
            self.events[seat] = self.notices[seat] = None
            self.changes[seat] += 1
            if z not in self.visited[seat]:
                self.visited[seat].append(z)
        if z == Z('ranch'):
            self.ranch_enter(i)
        if lake_entry and self.tide_story['active'] and self.lake_visible(LAKE_FIRST):
            self.tide_open(i, LAKE_FIRST)
        if (leaving and self.tide_story['active'] and self.tide_seen_gym()
                and not self.tide_story['departure'][i]):
            self.tide_open(i, 'tide_departure')

    def act(self, i, action, value):
        if type(action) is not str:
            return
        if action == 'title':
            return self.title_report(i, value)
        if (self.lake_rides[i] or self.bay_held(i) or self.valley_watching(i)
            or self.town_act(i, action, value)):
            return
        if action == 'run':
            # Always-run is a personal setting that also changes during a battle. A boolean sets
            # it (the client restores its own choice); anything else toggles it.
            p = self.players[i]
            p['run'] = value if type(value) is bool else not p.get('run', False)
            return
        if self.fights[i]:
            fight = self.fights[i]
            if isinstance(fight, Trial):
                return fight.act(i, action, value)
            return fight.act(action, value, fight.seats.index(i))
        if self.results[i]:
            if action == 'ok':
                self.close_result(i)
            return
        if self.staff_approach[i]:
            if action == 'gymReady':
                self.start_gym_staff(i, value)
            return
        p = self.players[i]
        z = p['region']
        self.ensure_wild_day(z)
        line = self.life.lines[i]
        if line and line['phase'] == 'fight' and action not in ('fish', 'reel'):
            # While reeling in, only press, release and cutting the line count; walking, battles
            # and talks do not interrupt it.
            return
        if self.gym_act(i, action, value):
            return
        if self.ride_act(i, action, value):
            return
        if action == 'joinWild':
            return self.join_wild(i, value)
        if action == 'fish':
            return self.life.fish(self, i, value)
        if action == 'reel':
            return self.life.reel(self, i, value)
        if action == 'use':
            return self.life.use(self, i, value)
        if action == 'rest':
            self.life.rest(self, i, value)
            return self.start_weather()
        if action == 'buy':
            return self.life.buy(self, i, value)
        if action == 'bye':
            self.life.talk[i] = None
            return
        if action == 'interact':
            return self.interact(i, value)
        if action == 'skill':
            return self.use_skill(i, value)
        if action == 'axis':
            # Optional third number: 1 when a touch stick is pushed all the way, which makes this
            # movement a run.
            if (isinstance(value, list) and len(value) in (2, 3)
                and all(type(n) in (int, float) and -1 <= n <= 1 for n in value)):
                dx, dy = value[:2]
                if self.life.lines[i] and not (dx or dy):
                    return
                self.stroll(i)
                length = max(1, math.hypot(dx, dy))
                if dx or dy:
                    self.axis[i] = (dx/length, dy/length, self.now+.34)
                    self.dash[i] = len(value) == 3 and value[2] > 0
        elif action == 'move':
            if (isinstance(value, list) and len(value) == 2
                and all(type(n) is int and 0 <= n < WIDTH*TILE for n in value)):
                self.stroll(i)
                self.paths[i] = route(p['pos'], value, z, blocked=self.walls(i, z))
        elif action == 'approach' and type(value) is int:
            m = self.local[z].get(value)
            if m and math.dist(m['pos'], p['pos']) < 600:
                self.stop(i)
                self.paths[i] = route(p['pos'], m['pos'].copy(), z, blocked=self.walls(i, z))
                self.tracking[i] = value
        elif action == 'sneak':
            p['sneak'] = not p['sneak']
            self.quiet_at[i] = self.now+SNEAK_DELAY
        elif action == 'lead':
            if (type(value) is int and 0 <= value < len(self.books[i])
                and not self.books[i][value].get('released')):
                if value not in self.party[i] and len(self.party[i]) < 6:
                    self.party[i].append(value)
                self.manage(i, ['lead', value])
        elif (action in ('throw', 'challenge') and type(value) is int
              and self.now >= self.cooldown[i]):
            m = self.local[z].get(value)
            info = self.capture(i, m) if m else None
            if not info:
                return
            if m.get('hooked') and m.get('owner') != i:
                return self.notice(i, '这是好友钓上来的。')
            if action == 'challenge' and info.down:
                return self.notice(i, '它已经趴下了。' if not info.reason else '这只是好友击倒的。')
            if action == 'throw' and info.reason:
                return self.notice(i, info.reason if info.down else '先对战')
            if action == 'throw' and self.ch4_holding(i):
                # On a held day the balls are kept at the homing society (chapter four), so the
                # server refuses here.
                return self.notice(i, HOLDING)
            bag = self.life.bags[i]
            if action == 'throw':
                # Spend the selected ball. When it runs out, the next kind in stock is selected
                # and saved.
                kind = shop.ball_kind(self.life, i)
                if not bag.get(kind):
                    return self.notice(i, '精灵球用完了。击败野生伙伴可补 1 个。')
                bag[kind] -= 1
                bag['ballPick'] = kind
                bag['ballPick'] = shop.ball_kind(self.life, i)
            self.stop(i)
            x, y = p['pos']
            u, v = m['pos']
            p['face'] = direction(u-x, v-y)
            if action == 'challenge':
                return self.start(i, m)
            coins = 0
            level, shiny, fresh = m['level'], bool(m.get('shiny')), False
            if self.rng.randrange(100) < info.rate:
                result = 'caught'
                self.take(m)
                self.downed.discard(m['id'])
                # Coins were already paid when it was knocked down, so the catch does not pay them
                # again.
                coins = self.remove(i, m, True, coins=not info.down)
                # First time this species is in the book: the client shows the large reward.
                fresh = sum(b['key'] == m['key'] for b in self.books[i]) == 1
            elif info.down:
                # It broke free but still lies there, and its countdown goes on.
                result = 'escaped'
            else:
                result = 'escaped'
                self.run(m, u-x, v-y, 44)
                # One field attempt per trainer per spawn, even after switching partners.
                m['wary'] |= 1<<i
                m.update(until=self.now+1.1, next=self.now+1.6)
            self.cooldown[i] = self.now + 1.25
            self.events[i] = [self.now, result, m['key'], x, y, u, v, value, coins,
                              result == 'caught' and len(self.books[i])-1 not in self.party[i],
                              # 10 new species, 11 level, 12 shiny, 13 book size (2 = first own
                              # catch)
                              fresh, level, shiny, len(self.books[i]),
                              # 14 rare (a rare hooked partner or species): the client celebrates
                              # more
                              m['rank'] >= 5, partner_rarity(m['key'], m['rank'])]

        elif action in ('sign', 'warp', 'fly'):
            self.sign_act(i, action, value)
        else:
            self.trip_action(i, action, value)

    def run(self, m, dx, dy, speed):
        scale = speed/max(.01, math.hypot(dx, dy))
        m.update(velocity=(dx*scale, dy*scale), face=direction(dx, dy))

    def busy(self, i, include_walk=True):
        p = self.players[i]
        # An open search panel, holding breath at a den and waiting for an answer count as busy,
        # so nothing attacks then.
        # In solo play the second seat is the AI companion. It only joins battles the player
        # starts; if something attacked it, a battle nobody loads would open and end as a lost
        # connection.
        return bool((self.solo and i == 1) or (p.get('ride') or {}).get('ph') in ('on', 'off')
                    or self.town_busy(i) or self.fights[i] or self.results[i] or p.get('battling')
                    or (include_walk and self.walk_to[i]) or self.life.talk[i]
                    or self.life.lines[i] or self.offline[i] or self.panel[i] or self.lurk[i]
                    or self.invite or self.valley_watching(i))

    def temperament(self, m, near, dt, i):
        z = m['region']
        a = decide(m, near, Ctx(now=self.now, rng=self.rng, sky=self.sky,
                                zone_is_town=z == TOWN
                                or (z < OUTDOORS and bool(ZONES[z].get('town'))),
                                indoor=z >= OUTDOORS,
                                player_busy=self.busy(i) or bool(self.rest[i]),
                                grace_until=max(self.grace[i], self.cooldown[i]),
                                lead_level=self.books[i][near['slot']]['level'],
                                has_line_of_sight=visible(m['pos'], near['pos'], z)))
        m['emote'] = EMOTE_CODES.get(a.emote, 0)
        if a.kind == 'engage':
            m['velocity'] = (0, 0)
            m.update(until=self.now, next=self.now+a.hold)
            return self.engage(i, m)
        if a.speed:
            self.run(m, a.dx, a.dy, a.speed)
        else:
            m['velocity'] = (0, 0)
            if a.dx or a.dy:
                m['face'] = direction(a.dx, a.dy)
        m.update(until=self.now+a.hold, next=self.now+a.hold)
        self.step_wild(m, dt)

    def engage(self, i, m):
        """An aggressive wild partner reached a trainer: start a battle as if they had chosen it."""
        if self.busy(i) or self.rest[i] or self.now < max(self.grace[i], self.cooldown[i]):
            return
        # A repel sachet keeps aggressive partners from attacking.
        if shop.repelled(self, i):
            return
        info = self.capture(i, m)
        if not info or info.down:
            return
        self.stop(i)
        p = self.players[i]
        p['face'] = direction(m['pos'][0]-p['pos'][0], m['pos'][1]-p['pos'][1])
        self.notice(i, FORMS[m['key']]+'扑了过来！')
        self.start(i, m)

    def step_wild(self, m, dt):
        x, y = m['pos']
        vx, vy = m['velocity']
        dest = [x+vx*dt, y+vy*dt]
        walls = self.wild_walls(m['region'])
        # Aggressive chapter-one species do not chase up to the exits either.
        calm = m['key'] not in ROAMING_AGGRESSIVE or calm_spot(m['region'], dest)
        if (calm and self.now < m['until'] and clear(dest, m['region'], walls)
            and visible(m['pos'], dest, m['region'], walls) and self.roomy(m, dest)):
            m['pos'] = dest
        else:
            m['velocity'] = (0, 0)

    def crowd(self, z):
        """Everyone who walks in this zone: residents and players. Wild partners keep away from
        them and do not respawn in front of them.
        """
        return [r.pos for r in self.life.residents
                if r.z == z]+[p['pos'] for p in self.players if p['region'] == z]

    def roomy(self, m, dest):
        """Whether this step avoids crowding, residents, places and straying from home
        (spacing.roomy). A charge is not limited.
        """
        if m.get('temper_state', {}).get('mode') == 'charge':
            return True
        z = m['region']
        return roomy(z, m['pos'], dest, m['home'],
                     [o['pos'] for o in self.local[z].values() if o is not m],
                     [r.pos for r in self.life.residents if r.z == z])

    def wander(self, m, near, dt):
        if m['down'] > self.now or m.get('hooked'):
            # Partners lying down or just pulled ashore stay where they are.
            m['emote'] = 0
            return
        if m.get('water'):
            return self.swim(m, near, dt)
        x, y = m['pos']
        if m['next'] <= self.now:
            dx, dy = x-near['pos'][0], y-near['pos'][1]
            d = math.hypot(dx, dy)
            if m['key'] == 'ditto' and d > 90:
                m['velocity'] = (0, 0)
                return
            seat = next((n for n, p in enumerate(self.players) if p is near), None)
            if m['key'] == 'weedle' and self.ambush.get(m['region'], 0) > self.now and d < 240:
                self.run(m, -dx, -dy, min(72, d))
            elif m['key'] == 'scyther' and d < 95:
                # Scyther ambushes in the evergreen wood: it attacks without the warning mark.
                if d <= 20 and seat is not None:
                    m['velocity'] = (0, 0)
                    m.update(until=self.now, next=self.now+8)
                    return self.engage(seat, m)
                self.run(m, -dx, -dy, min(105, d*1.3))
            elif (m['key'] == 'pichu' and self.sky in ('小雨', '阵雨', '雷雨') and m['region'] < OUTDOORS
                  and ZONES[m['region']].get('rain_pichu')):
                u, v = center(*ZONES[m['region']]['rain_pichu'])
                self.run(m, u-x, v-y, min(65, math.hypot(u-x, v-y)))
            elif seat is not None:
                # The temperament of each species is in temperament.py.
                return self.temperament(m, near, dt, seat)
            else:
                self.run(m, self.rng.uniform(-1, 1), self.rng.uniform(-1, 1), 12)
            m['emote'] = 0
            m.update(until=self.now+self.rng.uniform(.6, 1.4), next=self.now+self.rng.uniform(2, 4))
        self.step_wild(m, dt)

    def tick(self, dt):
        self.now += dt
        self.life.tick(self, dt)
        self.tick_trip()
        self.tick_skills()
        self.tick_ch2()
        self.tick_ch3()
        self.tick_ch4()
        self.tick_ch5()
        self.tick_north(dt)
        self.tick_lake()
        self.tick_gyms()
        self.tick_fog()
        rolling = self.tick_play(dt)
        self.tick_school()
        self.tick_bay()
        self.tick_valley()
        self.tick_town(dt)
        self.tick_mounts(dt)
        for i, p in enumerate(self.players):
            if (self.lake_rides[i] or self.bay_held(i) or self.valley_watching(i)
                or self.town_hold(i) or self.gym_held(i) or p.get('ride')):
                continue
            x, y = p['pos']
            z = p['region']
            walls = self.walls(i, z)
            if self.walk_to[i] and not self.paths[i]:
                self.arrive(i)
                continue
            # The solo companion follows the player's run setting, so that she is not left behind.
            run = (p.get('run', False) or self.dash[i]
                   or bool(self.solo and i and self.players[0].get('run', False)))
            speed = walk_speed(p['sneak'], run, self.life.sprint[i] > self.now)
            if not p['sneak']:
                speed *= shop.equipped(self, 0 if self.solo and i else i, 'speed', 1)
            if self.tracking[i] is not None:
                m = self.wild.get(self.tracking[i])
                if not m or (math.dist(m['pos'], p['pos']) < 62 and visible(m['pos'], p['pos'], z)):
                    self.stop(i)
                elif not self.paths[i]:
                    self.tracking[i] = None
            path = self.paths[i]
            if self.solo and i:
                leader = self.players[0]
                gap = INDOOR_COMPANION_GAP if z >= OUTDOORS else OUTDOOR_COMPANION_GAP
                target = leader['pos']
                same_region = z == leader['region']
                distance = math.dist(p['pos'], target) if same_region else 0
                if not same_region or (distance <= gap and visible(p['pos'], target, z, walls)):
                    path.clear()
                elif self.now >= self.brain:
                    self.brain = self.now+.4
                    if path or distance > gap+TILE or not visible(p['pos'], target, z, walls):
                        self.paths[i] = path = route(p['pos'], target, z, True, walls)
            elif (self.offline[i] and not self.fights[i] and not self.results[i]
                  and self.now >= self.brain):
                self.brain = self.now+.5
                partner = self.players[1-i]
                if z == partner['region'] and math.dist(p['pos'], partner['pos']) > 56:
                    self.paths[i] = path = route(p['pos'], partner['pos'].copy(), z, True, walls)
            steering = bool(self.axis[i] and self.axis[i][2] > self.now)
            if steering:
                dx, dy, _ = self.axis[i]
                dx, dy = dx*speed*dt, dy*speed*dt
            elif path:
                u, v = path[-1]
                scale = min(1, speed*dt/max(.01, math.hypot(u-x, v-y)))
                dx, dy = (u-x)*scale, (v-y)*scale
                if scale == 1:
                    path.pop()
            else:
                p['moving'] = False
                continue
            slip = round_corner(x, y, dx, dy, z, walls) if steering else 0
            x, y = step_player(x, y, dx, dy, z, walls, slip, steering)
            p.update(pos=[x, y], face=direction(dx, dy), moving=True)
        # At rest avoid streaming the whole landscape at LAN movement rates.
        if self.now < self.refresh and not rolling and not any(p['moving'] for p in self.players):
            return False
        step = self.now - self.last_refresh
        self.last_refresh = self.now
        self.refresh = self.now+.12
        self.get_up()
        self.tick_hooked()
        for z in {p['region'] for p in self.players}:
            self.ensure_wild_day(z)
            visitors = [p for p in (self.players[:1] if self.solo else self.players)
                        if p['region'] == z and not p.get('battling')]
            if not visitors:
                continue
            # Iterate over a copy: an attack starts a battle, which removes the partner from
            # `local`.
            for m in list(self.local[z].values()):
                if m['id'] not in self.local[z]:
                    continue
                visitors = [p for p in visitors if not p.get('battling')]
                if not visitors:
                    break
                x, y = m['pos']
                if any(abs(x-p['pos'][0]) < 520 and abs(y-p['pos'][1]) < 420 for p in visitors):
                    # A quiet trainer or a solo companion must not hide a running friend's approach.
                    near = min(visitors, key=lambda p: math.dist(p['pos'], m['pos']) +
                               (73 if p['sneak'] and m['key'] in SKITTISH else 0))
                    self.wander(m, near, step)
        if len(self.shakes) > 12:
            self.shakes = {k: t for k, t in self.shakes.items() if self.now-t < 1}
        if len(self.harvest) > 80:
            self.harvest = {k: t for k, t in self.harvest.items() if t > self.now}
        return True

    def hook(self, i, key, level, rank):
        """A hooked partner lands beside the angler. Only the angler may fight it and throw after
        winning; it jumps back after HOOK_STAY seconds.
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
            self.notice(m['owner'], FORMS[m['key']]+'等不及，扑通一声跳回了水里。')

    def view(self, i):
        if self.fights[i]:
            f = self.fights[i]
            return dict(f.scene(i) if isinstance(f, Trial) else f.scene(),
                        wallet=self.life.coins[i])
        if self.results[i]:
            return dict(self.results[i], wallet=self.life.coins[i])
        x, y = self.players[i]['pos']
        z = self.players[i]['region']
        self.ensure_wild_day(z)
        nearby = []
        with_ally = self.companion_joins(i)
        health = wild_health(len(active_slots(self, i)),
                             self.books[i][self.players[i]['slot']]['level'])*(
                                 WILD_ALLY_HEALTH if with_ally else 1)
        strength = WILD_ALLY_STRENGTH if with_ally else 1
        for m in self.local[z].values():
            u, v = m['pos']
            if abs(x-u) < 435 and abs(y-v) < 335:
                info = self.capture(i, m)
                if not info:
                    info = Capture(0, '', 0, 0, False)
                # Index 8: seconds left lying down; index 12: whether this seat knocked it down.
                down = min(DOWN_SECONDS, max(0, math.ceil(m['down']-self.now)))
                nearby.append([m['id'], m['key'], round(u), round(v), m['face'], any(m['velocity']),
                               m['level'], info.rate, down, info.reason,
                               info.quiet, info.behind,
                               int(bool(down) and i in m.get('down_team', [m['down_by']])),
                               m['size'], m['shiny'], m['nature'],
                               0 if down else m.get('emote', 0),
                               # 17 just pulled ashore (1 by you, 2 by your friend)
                               (1 if m['owner'] == i else 2) if m.get('hooked') else 0,
                               difficulty(self, i, m['key'], m['level'], health=health,
                                          strength=strength, ally=with_ally),
                               # 19 in the water (only its shadow shows from afar)
                               int(bool(m.get('water')))])
        gain = self.gains[i] if self.gains[i] and self.now-self.gains[i][1] < 8 else None
        ally = self.nearby_wild_fight(i)
        return self.fog_mask(i, dict(kind='field',
                                     joinWild=dict(id=ally.game.id, name=FORMS[ally.target['key']])
                                     if ally else None, wild=nearby,
                                     gymStaff=list(self.gym_staff(i)), gym=self.gym_scene(i),
                                     gymGreeting=self.gym_greeting(i), gain=gain,
                                     trip=self.trip_view(i), book=self.books[i].copy(),
                                     events=[e if e and self.now-e[0] < 1.6
                                             and self.players[n]['region'] == z else None
                                             for n, e in enumerate(self.events)],
                                     shakes=[[a, b] for (r, a, b), t in self.shakes.items()
                                             if r == z and self.now-t < .55],
                                     finds=sorted(self.finds[i]),
                                     notice=self.notices[i] if self.notices[i]
                                     and self.now-self.notices[i][0] < 4 else None,
                                     busy=self.now < self.cooldown[i], **self.life.view(self, i),
                                     **self.travel_view(i), **self.skills_view(i),
                                     **self.play_view(i)))
