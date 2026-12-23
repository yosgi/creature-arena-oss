"""Riding: Lapras and Gyarados on water, Rapidash on land. Sea data is in seas.py, movement on
land in steeds.py.

The state is part of the player, so it is broadcast and saved with them:
p['ride'] while riding: form, n index in the book (driver only), seat 0 front / 1 back, z region,
at position, a heading (radians, 0 east, clockwise), v speed, ph on / ride / off, t start of this
phase, k progress 0..1, hit bumps, act [number, 'pet' | 'wave' | 'look']
p['moor'] just dismounted, the mount still waits: form, shiny, at, face, z, until
Old saves have neither and load as not riding.

Getting on and off, riding together and saving are shared. For kind='land', steeds.py decides
where one can ride, how it runs and where one lands (steed_*).
"""
import math

from world import seas
from activities import steeds
from world.regions import (MAPS, OUTDOORS, PASSABLE, TILE, WIDTH, LAKE_ISLAND, Z, center, cell,
                           sign_landing)

NEED = 150  # cells to walk together before a partner without a story bond can be ridden
CHUNK = 30  # count in steps of this many cells, so that the book does not change every frame
MOUNT_TIME, LEAVE_TIME = 1.15, .6
REACH = 72  # distance to the water at which a mount comes
MOOR_NEAR = 112  # a waiting mount can be petted from this close
LAND_REACH = 50  # distance to the shore at which one can get off
MOOR_TIME = 7
LIFE_COUNT = 9  # wild partners in one sea at a time
TURN_BACK = 2.2  # for a sharper turn than this it stops first

# Handling: speed is the maximum in pixels per second (walking is 90), accel and brake change it,
# turn is radians per second, glide is how fast it slows down without input.
RIDES = {
    'lapras': dict(kind='water', speed=122, accel=88, brake=150, turn=2.9, glide=1.25, seats=2,
                   wild=False,
                   text='背着两个人慢慢游，停下来还能在它背上钓鱼。'),
    'gyarados': dict(kind='water', speed=208, accel=135, brake=230, turn=2.35, glide=.95, seats=1,
                     wild=True,
                     text='游得很快，急流和漩涡也拦不住它。背上只坐得下一位训练家。'),
    'rapidash': dict(kind='land', speed=208, accel=150, brake=310, turn=5, glide=2.1, seats=2,
                     wild=False,
                     text='路上跑得最快，矮栅栏和倒木一跃就过。背上坐得下两位训练家。'),
}
BAY = Z('shipwreck_bay')
LAKE = Z('starfall_lake')
# Actions ignored while riding, because they need someone on the ground.
GROUNDED = {'sneak', 'site', 'skill', 'sign', 'warp', 'fly', 'shortcut', 'meet', 'rest', 'rescue'}

ELBOW = 50  # least distance between a wild partner in the water and a mount


def roomy(z, at):
    """Whether a wild partner fits here: water below and behind it, so that it does not seem to
    sit on an islet.
    """
    return (seas.open_water(z, at) and seas.open_water(z, (at[0], at[1]-14))
            and not seas.rough(z, at))


def wrap(a):
    return (a+math.pi) % (2*math.pi)-math.pi


def facing(a):
    """Radians (0 east, clockwise) to one of eight facings (0 south, 2 west, 4 north, 6 east)."""
    return round(math.atan2(-math.cos(a), math.sin(a))*4/math.pi) % 8


def ready(mon):
    """Whether this partner lets people ride: at once with a story bond, otherwise after walking
    together.
    """
    return bool(mon.get('bond') or mon.get('walked', 0) >= NEED)


def public():
    from creatures.field_data import ROOT, LINES
    from stories import reins as reins_story
    # Earlier forms: the partner page says that they can be ridden after evolving.
    later = {step: form for form in RIDES for step in LINES[ROOT[form]]
             if LINES[ROOT[form]].index(step) < LINES[ROOT[form]].index(form)}
    return dict(later=later,
                rides={k: dict(kind=v['kind'], text=v['text'], seats=v['seats'])
                       for k, v in RIDES.items()}, need=NEED, lesson=reins_story.public(),
                finds={f['id']: [Z(f['zone']), f['x'], f['y'], f['look']] for f in seas.FINDS},
                **seas.world())


def flood(z, start, walls=()):
    """Every cell that can be walked to from a start cell."""
    rows = MAPS[z]['rows']
    seen, todo = {start}, [start]
    while todo:
        x, y = todo.pop()
        for p in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)):
            if (p not in seen and p not in walls and 0 <= p[1] < len(rows)
                and 0 <= p[0] < len(rows[0]) and rows[p[1]][p[0]] in PASSABLE):
                seen.add(p)
                todo.append(p)
    return seen


def _shore():
    """Land of each sea: mainland (walkable from the signpost) and islets that are only reached by
    water.
    """
    out = {}
    for rid in seas.SEAS:
        z = Z(rid)
        isles = set()
        for x, y, w, h in seas.ISLETS.get(rid, ()):
            isles |= {(x+i, y+j) for i in range(w) for j in range(h)}
        out[z] = dict(main=flood(z, sign_landing(z)), isle=isles,
                      story=flood(z, LAKE_ISLAND) if rid == 'starfall_lake' else set())
    return out


SHORE = _shore()
_spots = {}


class Mounts:
    def init_mounts(self):
        self.mount_walk = {}  # (seat, index) -> cells walked but not yet written to the book
        self.mount_last = [None, None]  # previous position, to count steps
        self.sea_goal = [[], []]  # points to visit after a click on the water, last one first
        self.sea_said = [{}, {}]  # repeat the same hint only after a while
        self.sea_next = {}  # zone -> when the next wild partner appears in the water
        self.sea_empty = {}  # zone -> how long nobody has been on the water
        self.init_steeds()
        self.init_reins()

    def mount_ready(self, i, wild=None, kind='water'):
        """First partner in the team that can be ridden now, on water by default: (index, partner)
        or None.
        """
        for n in self.party[i]:
            mon = self.books[i][n]
            ride = RIDES.get(mon.get('form'))
            if (ride and ride['kind'] == kind and not mon.get('released') and ready(mon)
                and (wild is None or ride['wild'] == wild)):
                return n, mon
        return None

    def mount_busy(self, i):
        return bool(self.fights[i] or self.results[i] or self.panel[i] or self.life.talk[i]
                    or self.life.lines[i] or self.staff_approach[i]
                    or self.players[i].get('battling') or self.lake_rides[i] or self.bay_held(i)
                    or self.town_busy(i))

    def water_spot(self, z, pos, wild=False):
        """Where a mount would stop for someone standing here: the nearest water with room for its
        body.
        """
        key = (z, cell(pos), wild)
        if key not in _spots:
            field = seas.nodes(z)
            i, j = seas.node(center(*key[1]))
            near = [(math.dist(seas.node_pos((a, b)), center(*key[1])), (a, b))
                    for a in range(i-6, i+7) for b in range(j-6, j+7) if (a, b) in field]
            near = [(d, n) for d, n in near if d <= REACH
                    and (wild or not seas.rough(z, seas.node_pos(n)))]
            _spots[key] = seas.node_pos(min(near)[1]) if near else None
        spot = _spots[key]
        return list(spot) if spot else None

    def mount_shut(self, i):
        """Why this water cannot be ridden now, or '' if it can."""
        z = self.players[i]['region']
        if z == BAY and not self.bay_calm():
            return '海面上还翻着浪，它不敢下水。先把村子里的事弄明白吧。'
        return ''

    def mount_offer(self, i):
        """Whether a mount can be called from the shore: (index, partner, stopping place)."""
        p = self.players[i]
        z = p['region']
        if z not in SHORE or p.get('ride') or self.solo and i or self.mount_busy(i):
            return None
        found = self.mount_ready(i)
        if not found:
            return None
        n, mon = found
        spot = self.water_spot(z, p['pos'], RIDES[mon['form']]['wild'])
        return (n, mon, spot) if spot else None

    def dry_land(self, i, z):
        """Ground that can be walked to from the signpost now. Corners closed by the story, trees
        or rocks do not count, or one would land and be stuck.
        """
        walls = frozenset(self.walls(i, z))
        # Two players may have cut different trees, so keep one result per set of walls, at most
        # four per map.
        kept = _dry.setdefault(z, {})
        if walls not in kept:
            if len(kept) >= 4:
                kept.clear()
            kept[walls] = flood(z, sign_landing(z), walls)
        return kept[walls]

    def land_spot(self, i, at, skip=()):
        """Land to step onto from here: the nearest cell with room and a way out."""
        z = self.players[i]['region']
        shore = SHORE.get(z)
        if not shore:
            return None
        x, y = cell(at)
        main = self.dry_land(i, z)
        best = None
        for a in range(x-2, x+3):
            for b in range(y-2, y+3):
                if (a, b) in skip or not ((a, b) in main or (a, b) in shore['isle'] or
                                          (a, b) in shore['story'] and self.lake_cleared()):
                    continue
                d = math.dist(center(a, b), at)
                if d <= LAND_REACH and (best is None or d < best[0]):
                    best = d, (a, b)
        return best and best[1]

    def shore_home(self, i, at=None):
        """Nearest shore with a way back to the road. Used when the mount is suddenly gone."""
        p = self.players[i]
        z = p['region']
        at = at or p['pos']
        return center(*min(self.dry_land(i, z), key=lambda s: math.dist(center(*s), at)))

    def sea_say(self, i, key, text, wait=6):
        if self.sea_said[i].get(key, -99) <= self.now:
            self.sea_said[i][key] = self.now+wait
            self.notice(i, text)

    def mount_name(self, form):
        from creatures.field_data import FORMS
        return FORMS[form]

    def mount_up(self, i):
        p = self.players[i]
        offer = self.mount_offer(i)
        if not offer:
            return
        why = self.mount_shut(i)
        if why:
            return self.notice(i, why)
        n, mon, spot = offer
        self.stop(i)
        p['sneak'] = False
        face = round(math.atan2(p['pos'][1]-spot[1], p['pos'][0]-spot[0]), 2)
        moor = p.pop('moor', None)
        # It waits side-on to the shore, which makes getting on easy.
        a = round(face+math.pi/2, 2)
        p['ride'] = self.seat(p, mon['form'], n, 0, spot, a, mon)
        # It swims over from where it was waiting, or else comes up from below.
        near = (moor and moor['form'] == mon['form'] and moor['z'] == p['region']
                and math.dist(moor['at'], spot) < 180)
        if near:
            p['ride']['glide'] = moor['at']
        p['ride']['swim'] = int(not near)
        if self.solo:
            q = self.players[1]
            if q['region'] == p['region'] and not self.fights[1]:
                self.stop(1)
                if math.dist(q['pos'], p['pos']) > 100:
                    q['pos'] = self.companion_landing(p['pos'], p['region'], 1)
                q.pop('moor', None)
                q['ride'] = self.seat(q, mon['form'], None, 1, spot, a, mon)
        self.want_save = True

    def seat(self, p, form, n, seat, at, a, mon=None):
        return dict(form=form, n=n, shiny=bool(mon and mon.get('shiny')), seat=seat, z=p['region'],
                    at=[round(v, 1) for v in at], a=a, v=0, ph='on', t=self.now, k=0, hit=0,
                    act=[0, ''], swim=0, **{'from': [round(v, 1) for v in p['pos']]})

    def mount_join(self, i):
        """Get on behind the friend on Lapras."""
        host = self.join_offer(i)
        if host is None:
            return
        q = self.players[host]
        r = q['ride']
        self.stop(i)
        p = self.players[i]
        p.pop('moor', None)
        p['sneak'] = False
        p['ride'] = self.seat(p, r['form'], None, 1, r['at'], r['a'])
        p['ride']['shiny'] = r['shiny']

    def join_offer(self, i):
        p, q = self.players[i], self.players[1-i]
        r = q.get('ride')
        if (self.solo or p.get('ride') or not r or r['seat'] or r['ph'] != 'ride'
            or r['z'] != p['region'] or r['v'] > 45 or RIDES[r['form']]['seats'] < 2
            or self.mount_busy(i) or math.dist(r['at'], p['pos']) > 74):
            return None
        return 1-i

    def rider_mate(self, i):
        """The other rider on the same mount as i, or None."""
        r, o = self.players[i].get('ride'), self.players[1-i].get('ride')
        return (1-i if r and o and r['seat'] != o['seat'] and r['z'] == o['z']
                and r['form'] == o['form'] else None)

    def mount_off(self, i):
        p = self.players[i]
        r = p['ride']
        if self.steed_kind(r):
            # A running mount stops first; the rear rider can jump off at any time.
            self.stop(i)
            if r['v'] > 45 and not r['seat']:
                self.steed_then[i] = ('', None)
                return
            return self.steed_leave(i)
        mate = self.rider_mate(i)
        leaving = [i]+([mate] if mate is not None and r['seat'] == 0 else [])
        for seat in leaving:
            if self.fights[seat] or self.results[seat]:
                return self.notice(i, '等好友打完这一场再靠岸吧。')
        taken = []
        for seat in leaving:
            spot = self.land_spot(seat, r['at'], taken)
            if spot is None and taken:
                spot = taken[0]
            if spot is None:
                return self.sea_say(i, 'far', '再靠近岸边一点，才跳得上去。', 2)
            taken.append(spot)
        for seat, spot in zip(leaving, taken):
            q = self.players[seat]
            self.stop(seat)
            self.sea_goal[seat] = []
            q['ride'].update(ph='off', t=self.now, k=0, v=0, to=center(*spot))
        self.want_save = True

    def mount_drop(self, i, text='', home=False):
        """The mount is suddenly gone (left the team, released, warped away, bad data): do not
        leave the rider on the water.
        """
        p = self.players[i]
        r = p.pop('ride', None)
        p.pop('moor', None)
        self.sea_goal[i] = []
        if home and p['region'] in SHORE and not self.steed_kind(r):
            self.stop(i)
            p['pos'] = list(self.shore_home(i, r and r['at']))
        if text:
            self.notice(i, text)
        self.want_save = True

    def mount_sync(self, i):
        """Check that the mount still exists; return whether the ride can go on."""
        p = self.players[i]
        r = p.get('ride')
        if not r:
            return False
        if r['z'] != p['region'] or math.dist(p['pos'], r['at']) > 130:
            # A warp or the story moved the rider elsewhere already, so only put the mount away.
            self.mount_drop(i)
            return False
        land = self.steed_kind(r)
        if r['seat'] == 1:
            mate = self.players[1-i]
            o = mate.get('ride')
            if (r['ph'] != 'off'
                and not (o and o['seat'] == 0 and o['form'] == r['form'] and o['z'] == r['z'])):
                self.mount_drop(i, '' if self.solo else '坐骑先走了，你跳了下来。' if land else '坐骑离开了，你先回到岸上。',
                                True)
                return False
            return True
        n = r['n']
        ok = (type(n) is int and n in self.party[i] and 0 <= n < len(self.books[i])
              and not self.books[i][n].get('released') and self.books[i][n]['form'] == r['form'])
        if land and (ok or r.get('lent')):
            return True
        if r['ph'] != 'off' and (not ok or self.bay_held(i) or self.lake_rides[i]):
            mate = self.rider_mate(i)
            name = self.mount_name(r['form'])
            bye = f'{name}停下来让你下了马，才去休息。' if land else f'{name}先把你送回岸边，才去休息。'
            self.mount_drop(i, '' if ok else bye, True)
            if mate is not None:
                self.mount_drop(mate, '' if ok or self.solo else bye, True)
            return False
        return True

    def ride_act(self, i, action, value):
        """Called first by act(): handles actions while riding. Return True when the action is
        done.
        """
        r = self.players[i].get('ride')
        if action == 'interact' and isinstance(value, dict) and 'ride' in value:
            self.ride_do(i, value.get('ride'), value.get('id'))
            return True
        if not r:
            return False
        if self.steed_kind(r):
            return self.steed_act(i, r, action, value)
        if r['ph'] != 'ride':
            # Nothing interrupts getting on or off, except menus and arranging the team.
            return (action in GROUNDED
                    or action in ('axis', 'move', 'approach', 'interact', 'throw', 'challenge',
                                  'use'))
        if action == 'move':
            if (isinstance(value, list) and len(value) == 2
                and all(type(n) is int and 0 <= n < WIDTH*TILE for n in value)):
                self.stroll(i)
                self.steer_to(i, [float(n) for n in value])
            return True
        if action == 'approach':
            m = self.local[r['z']].get(value) if type(value) is int else None
            if m and m.get('water'):
                self.stop(i)
                self.steer_to(i, list(m['pos']))
            return True
        if (action == 'axis' and self.life.lines[i] and isinstance(value, list)
            and value[:2] != [0, 0]):
            self.sea_goal[i] = []
            return False
        if action == 'axis':
            if isinstance(value, list) and any(value[:2]):
                self.sea_goal[i] = []
            return False
        return action in GROUNDED or action == 'interact'

    def steer_to(self, i, goal):
        """Swim to a clicked point, or to the water nearest to it."""
        host = i if self.players[i]['ride']['seat'] == 0 else None
        if host is None:
            return
        r = self.players[i]['ride']
        z = r['z']
        wild = RIDES[r['form']]['wild']
        if not seas.open_water(z, goal):
            near = min(seas.nodes(z), key=lambda n: math.dist(seas.node_pos(n), goal))
            goal = seas.node_pos(near)
        self.sea_goal[i] = seas.sea_route(z, r['at'], goal, wild)

    def ride_do(self, i, what, ident=None):
        p = self.players[i]
        r = p.get('ride')
        if what == 'on':
            return self.steed_up(i) if ident == 'land' else self.mount_up(i)
        if what == 'join':
            return self.mount_join(i)
        if what == 'find':
            return self.sea_pick(i, ident)
        if what == 'pet' and not r:
            moor = p.get('moor')
            if moor and math.dist(moor['at'], p['pos']) < MOOR_NEAR:
                moor.update(pet=moor.get('pet', 0)+1, until=self.now+MOOR_TIME)
                self.players[i]['face'] = facing(math.atan2(moor['at'][1]-p['pos'][1],
                                                            moor['at'][0]-p['pos'][0]))
            return
        if not r or r['ph'] != 'ride' or self.mount_busy(i):
            return
        if what == 'off':
            return self.mount_off(i)
        if what in ('pet', 'wave'):
            if what == 'pet' and r['v'] > 20:
                return
            r['act'] = [r['act'][0]+1, what]
            if what == 'pet' and r['seat'] == 1:
                # When the rear rider pets it, the mount looks back; the front rider's mount shows
                # that.
                mate = self.players[1-i].get('ride')
                if mate:
                    mate['act'] = [mate['act'][0]+1, 'look']
            return
        if what == 'fish' and r['v'] <= 30 and not self.steed_kind(r):
            spot = self.fish_spot(r)
            if spot:
                self.stop(i)
                self.life.cast(self, i, r['z'], *spot)

    def fish_spot(self, r):
        """Where to cast from the mount: straight ahead, or the nearest direction with water."""
        x, y = cell(r['at'])
        rows = MAPS[r['z']]['rows']
        for turn in (0, 1, -1, 2, -2, 3, -3, 4):
            a = r['a']+turn*math.pi/4
            for far in (3, 2):
                u, v = x+round(math.cos(a)*far), y+round(math.sin(a)*far)
                if 0 <= v < len(rows) and 0 <= u < len(rows[0]) and rows[v][u] == '~':
                    return u, v
        return None

    # Things to find in the water and on islets.
    def sea_finds(self, i):
        p = self.players[i]
        rid = seas.sea(p['region'])
        return [f for f in seas.FINDS if f['zone'] == rid and 'sea:'+f['id'] not in self.seen[i]]

    def find_near(self, i):
        p = self.players[i]
        r = p.get('ride')
        if self.solo and i or p['region'] not in SHORE or self.steed_kind(r):
            return None
        near = [(math.dist(center(f['x'], f['y']), p['pos']), f['id']) for f in self.sea_finds(i)
                if (MAPS[p['region']]['rows'][f['y']][f['x']] == '~') == bool(r)]
        near = [n for n in near if n[0] <= (48 if r else 40)]
        return seas.FIND[min(near)[1]] if near else None

    def sea_pick(self, i, ident):
        f = self.find_near(i)
        if not f or f['id'] != ident or self.mount_busy(i):
            return
        self.stop(i)
        from activities.life import ITEMS
        p = self.players[i]
        p['face'] = facing(math.atan2(center(f['x'], f['y'])[1]-p['pos'][1],
                                      center(f['x'], f['y'])[0]-p['pos'][0]))
        name, cap, _ = ITEMS[f['item']]
        bag = self.life.bags[i]
        self.seen[i]['sea:'+f['id']] = '找到了'
        left = max(0, bag.get(f['item'], 0)+f['count']-cap)
        bag[f['item']] = min(cap, bag.get(f['item'], 0)+f['count'])
        text = f"{name} +{f['count']-left}" if f['count'] > left else ''
        if left:
            # What does not fit into the bag becomes coins, as with fishing.
            self.life.coins[i] += left*3
            text += ('，' if text else '')+f'装不下的换成金币 +{left*3}'
        self.life.hauls_serial += 1
        self.life.hauls[i] = [self.life.hauls_serial, self.now, 'loot', f['item'], f['count'], text]
        if f['page']:
            self.keep(i, 'sea_'+f['id'], f['page'], f['text'])
        self.record(i, f['page'] or f"在水上找到了{name}")
        self.notice(i, f['text'])
        self.want_save = True

    def tick_mounts(self, dt):
        self.tick_steeds()
        self.tick_reins()
        for i, p in enumerate(self.players):
            self.mount_steps(i, p)
            moor = p.get('moor')
            # When its rider goes indoors, a land mount waits at the door.
            waits = moor and p['region'] >= OUTDOORS and self.steed_kind(moor)
            if (moor and not waits
                and (moor['z'] != p['region'] or moor['until'] < self.now
                     and (math.dist(moor['at'], p['pos']) > MOOR_NEAR
                          or moor['until']+14 < self.now))):
                p.pop('moor')
            if self.mount_sync(i) and p['ride']['seat'] == 0:
                self.tick_mount(i, dt)
        for i, p in enumerate(self.players):
            if p.get('ride') and p['ride']['seat'] == 1:
                self.tick_passenger(i)
        self.tick_islets()
        self.tick_sea_life()

    def mount_steps(self, i, p):
        """A partner without a story bond has to walk along for a while before it can be ridden."""
        last, here = self.mount_last[i], (p['region'], *p['pos'])
        self.mount_last[i] = here
        if not last or last[0] != here[0] or p.get('ride'):
            return
        d = math.dist(last[1:], here[1:])
        if not 0 < d < 60:
            return
        for n in self.party[i]:
            mon = self.books[i][n]
            if mon.get('form') not in RIDES or ready(mon):
                continue
            total = self.mount_walk.get((i, n), 0)+d/TILE
            if total >= CHUNK:
                mon['walked'] = mon.get('walked', 0)+CHUNK
                total -= CHUNK
                if ready(mon):
                    where = '它肯让你骑了。' if self.steed_kind(mon) else '到了水边，它肯让你骑了。'
                    self.notice(i, f"{self.mount_name(mon['form'])}伏低身子看着你。{where}")
                    self.record(i, f"{self.mount_name(mon['form'])}肯让我骑了")
                    self.want_save = True
            self.mount_walk[i, n] = total

    def ride_phase(self, i, r):
        """Getting on or off. Return True while riding has not started yet."""
        if r['ph'] == 'ride':
            return False
        p = self.players[i]
        land = self.steed_kind(r)
        length = ((steeds.ON_TIME if land else MOUNT_TIME) if r['ph'] == 'on' else steeds.OFF_TIME
                  if land else LEAVE_TIME)
        r['k'] = round(min(1, (self.now-r['t'])/length), 2)
        a, b = (r['from'], r['at']) if r['ph'] == 'on' else (r['at'], r['to'])
        # Getting on waits for the mount and jumps in the second half; getting off jumps at once.
        q = max(0, (r['k']-.52)/.48) if r['ph'] == 'on' else r['k']
        p['pos'] = [u+(v-u)*q for u, v in zip(a, b)]
        dx, dy = b[0]-a[0], b[1]-a[1]
        if dx or dy:
            p['face'] = facing(math.atan2(dy, dx))
        p['moving'] = True
        if r['k'] < 1:
            return True
        if r['ph'] == 'on':
            r.update(ph='ride', t=self.now)
            r.pop('from', None)
            r.pop('glide', None)
            r.pop('ball', None)
            p['pos'] = list(r['at'])
            p['face'] = facing(r['a'])
            return False
        p.pop('ride')
        p.update(pos=list(r['to']), moving=False)
        if land:
            if r['seat'] == 0:
                p['moor'] = self.steed_wait(r, r['at'], p['pos'])
            self.steed_down(i)
        elif r['seat'] == 0:
            back = math.atan2(p['pos'][1]-r['at'][1], p['pos'][0]-r['at'][0])
            p['moor'] = dict(form=r['form'], shiny=r['shiny'], at=self.moor_spot(r, p['pos']),
                             a=r['a'], look=facing(back), z=r['z'], until=self.now+MOOR_TIME, pet=0,
                             **{'from': r['at']})
        self.want_save = True
        return True

    def moor_spot(self, r, pos):
        """After getting off, the mount backs away and waits without covering the person or
        touching the shore.
        """
        z, at = r['z'], r['at']
        wild = RIDES[r['form']]['wild']
        i, j = seas.node(at)
        field = seas.nodes(z)
        best = None
        for a in range(i-8, i+9):
            for b in range(j-8, j+9):
                if (a, b) not in field:
                    continue
                spot = seas.node_pos((a, b))
                far = math.dist(spot, pos)
                # Straight south is the worst place, because its body would cover the person; keep
                # a larger distance.
                need = 92 if spot[1] > pos[1] and abs(spot[0]-pos[0]) < 60 else 64
                cost = math.dist(spot, at)+max(0, need-far)*4
                if (far < MOOR_NEAR-6 and (best is None or cost < best[0])
                    and seas.straight(z, at, spot, wild)):
                    best = cost, spot
        return best[1] if best else list(at)

    def tick_passenger(self, i):
        p = self.players[i]
        r = p['ride']
        land = self.steed_kind(r)
        if land and self.steed_fighting(i):
            return self.steed_end(i)
        if self.ride_phase(i, r):
            return
        if land and self.mount_busy(i):
            return self.steed_leave(i)
        o = self.players[1-i].get('ride')
        if not o:
            return
        r.update(at=o['at'], a=o['a'], v=o['v'], z=o['z'], hit=o['hit'])
        p.update(pos=list(o['at']), face=facing(o['a']), moving=o['v'] > 6)

    def tick_mount(self, i, dt):
        p = self.players[i]
        r = p['ride']
        if self.steed_kind(r):
            return self.tick_steed(i, dt)
        if self.ride_phase(i, r):
            return
        mate = self.rider_mate(i)
        spec = RIDES[r['form']]
        held = (self.mount_busy(i) or mate is not None and self.mount_busy(mate)
                or mate is not None and self.players[mate]['ride']['ph'] != 'ride')
        # If the front rider disconnects, the rear one takes over, so that they do not both drift
        # at sea.
        pilot = mate if self.offline[i] and mate is not None and not self.solo else i
        axis = self.axis[pilot]
        want = None
        if not held and axis and axis[2] > self.now:
            want = axis[0], axis[1]
        elif not held and self.sea_goal[i]:
            u, v = self.sea_goal[i][-1]
            du, dv = u-r['at'][0], v-r['at'][1]
            d = math.hypot(du, dv)
            last = len(self.sea_goal[i]) == 1
            if d < (10 if last else 20):
                self.sea_goal[i].pop()
            else:
                k = min(1, max(.3, d/70)) if last else 1
                want = du/d*k, dv/d*k
        a, v = r['a'], r['v']
        if want:
            aim = math.atan2(want[1], want[0])
            push = min(1, math.hypot(*want))
            diff = wrap(aim-a)
            top = spec['speed']*push*max(.22, math.cos(min(abs(diff), 1.35)))
            if abs(diff) > TURN_BACK and v > spec['speed']*.35:
                top = 0
            # The faster, the harder to turn: Gyarados takes a wide curve at full speed and turns
            # on the spot when still.
            rate = spec['turn']*(1.25-.35*v/spec['speed'])
            a = wrap(a+max(-rate*dt, min(rate*dt, diff)))
            step = (spec['accel'] if top > v else spec['brake'])*dt
            v += max(-step, min(step, top-v))
        else:
            v *= math.exp(-(6 if held else spec['glide'])*dt)
            if v < 5:
                v = 0
        flow = seas.current(r['z'], r['at'])
        dx, dy = math.cos(a)*v*dt, math.sin(a)*v*dt
        if flow and not held:
            dx, dy = dx+flow[0]*46*dt, dy+flow[1]*46*dt
        if dx or dy:
            x, y = r['at']
            v = self.ride_step(i, r, dx, dy, v, spec, bool(want))
            if r['z'] == p['region'] and math.dist((x, y), r['at']) < 60:
                self.steed_walked(i, r, math.dist((x, y), r['at']))
        r.update(a=round(a, 3), v=round(v, 1))
        p.update(pos=list(r['at']), face=facing(a), moving=v > 6)

    def ride_step(self, i, r, dx, dy, v, spec, pushing):
        """One step on the water: slide along the shore, stop at rapids it cannot enter, and pass
        into the next sea at the edge of the map. Return the new speed.
        """
        z = r['z']
        x, y = r['at']
        side = 1 if x+dx > 64*TILE-16 else -1 if x+dx < 16 else 0
        if side and dx*side > 0:
            if self.sea_cross(i, r, side):
                return v
            r['at'] = [x, y]
            return 0
        def free(a, b):
            if not seas.floats(z, (a, b)):
                return False
            if not spec['wild'] and seas.rough(z, (a, b)) and not seas.rough(z, (x, y)):
                if pushing:
                    name = self.mount_name(r['form'])
                    tip = '让暴鲤龙来试试？' if self.mount_ready(i, True) else '要是有不怕急流的伙伴就好了。'
                    self.sea_say(i, 'rough', f'{name}停住了，朝急流摇摇头。{tip}', 9)
                return False
            return True
        if free(x+dx, y+dy):
            r['at'] = [round(x+dx, 2), round(y+dy, 2)]
            return v
        if y+dy > 46*TILE+14 and pushing and dy > .3:
            self.sea_say(i, 'deep', f"再往外就是看不到边的深海了。{self.mount_name(r['form'])}回头看看你，没有往前。", 25)
        for a, b in ((dx, 0), (0, dy)) if abs(dx) > abs(dy) else ((0, dy), (dx, 0)):
            if (abs(a) > .01 or abs(b) > .01) and free(x+a, y+b):
                r['at'] = [round(x+a, 2), round(y+b, 2)]
                # Scraping along the shore leaves only the speed parallel to it.
                part = (abs(a)+abs(b))/max(.01, math.hypot(dx, dy))
                return min(v, max(v*.965, v*part))
        slip = self.round_shore(free, x, y, dx, dy) if pushing else 0
        if slip:
            r['at'] = ([round(x, 2), round(y+slip, 2)] if abs(dx) > abs(dy)
                       else [round(x+slip, 2), round(y, 2)])
            return max(min(v, 60), 40)
        if v > 60:
            r['hit'] += 1
        return v*.35 if v > 60 else 0

    @staticmethod
    def round_shore(free, x, y, dx, dy):
        """Pushing straight at a corner or an islet slides round it when open water is close; a
        straight shore stops the mount.
        """
        side = abs(dx) > abs(dy)
        ahead = math.copysign(14, dx if side else dy)
        for k in range(4, 57, 4):
            for sign in (1, -1):
                at = (lambda go, off: (x+go, y+off)) if side else (lambda go, off: (x+off, y+go))
                if free(*at(ahead, sign*k)) and all(free(*at(0, sign*n)) for n in range(4, k+1, 4)):
                    return sign*min(k, max(1.5, math.hypot(dx, dy)))
        return 0

    def sea_cross(self, i, r, side):
        """Swim into the next sea. As with roads on land, places whose story is not open yet
        refuse, with a notice on the water.
        """
        z = r['z']
        to = seas.beside(z, side)
        name = self.mount_name(r['form'])
        if to is None:
            return False
        if not self.gate_open(z, to) or self.school_shut(i, to):
            self.sea_say(i, 'shut', f'{name}停住了，不肯再往前。那边还没去过，先从岸上走一趟吧。', 9)
            return False
        if to == BAY and not self.bay_calm():
            self.sea_say(i, 'shut', f'沉船湾那边翻着大浪，{name}往回退了退。先从断桅栈道走过去看看吧。', 9)
            return False
        x = 17 if side > 0 else 64*TILE-17
        mate = self.rider_mate(i)
        for seat in [i]+([mate] if mate is not None else []):
            q = self.players[seat]
            q['region'] = q['ride']['z'] = to
            q['ride']['at'] = [x, r['at'][1]]
            q['pos'] = [x, r['at'][1]]
            self.sea_goal[seat] = []
            self.events[seat] = self.notices[seat] = None
            self.changes[seat] += 1
            if to not in self.visited[seat]:
                self.visited[seat].append(to)
        r['at'] = [x, r['at'][1]]
        self.ensure_wild_day(to)
        self.want_save = True
        return True

    def tick_islets(self):
        """Someone on an islet no longer has a partner to ride: take them back to the shore."""
        for i, p in enumerate(self.players):
            if p.get('ride') or p['region'] not in SHORE or self.solo and i or self.mount_busy(i):
                continue
            spot = cell(p['pos'])
            wet = (spot not in SHORE[p['region']]['isle']
                   and MAPS[p['region']]['rows'][spot[1]][spot[0]] == '~')
            if (wet or spot in SHORE[p['region']]['isle'] and not self.mount_ready(i)
                and self.join_offer(i) is None and not self.mate_afloat(i)):
                self.mount_drop(i, '' if wet else '能下水的伙伴不在队伍里。路过的渔船把你捎回了岸边。', True)
                if self.solo:
                    self.players[1].pop('ride', None)
                    self.players[1]['pos'] = self.companion_landing(p['pos'], p['region'], 1)

    def mate_afloat(self, i):
        """The friend is riding Lapras nearby, so wait to be picked up."""
        r = self.players[1-i].get('ride')
        return bool(not self.solo and r and not self.offline[1-i]
                    and r['z'] == self.players[i]['region'] and RIDES[r['form']]['seats'] > 1)

    def sea_safe(self, i):
        """Used on loading (skills.unstick): no need to move someone who rides on water, or is on
        an islet with a partner that can bring them back.
        """
        p = self.players[i]
        return (bool(p.get('ride')) or p['region'] in SHORE
                and cell(p['pos']) in SHORE[p['region']]['isle']
                and (self.solo and i and self.sea_safe(0) or bool(self.mount_ready(i))))

    def load_mounts(self):
        """On loading, continue the ride if it still fits (standing still on the water); otherwise
        put the mount away, and unstick moves the player to the shore.
        """
        def number(v):
            return type(v) in (int, float) and math.isfinite(v)
        for i, p in enumerate(self.players):
            p.pop('moor', None)
            r = p.get('ride')
            if r is None:
                p.pop('ride', None)
                continue
            land = isinstance(r, dict) and r.get('form') in RIDES and self.steed_kind(r)
            good = (isinstance(r, dict) and r.get('form') in RIDES
                    and (land or p['region'] in SHORE) and r.get('seat') in (0, 1)
                    and isinstance(r.get('at'), list) and len(r['at']) == 2
                    and all(map(number, r['at'])) and number(r.get('a'))
                    and (self.steed_load(i, r) if land else seas.open_water(p['region'], r['at'])))
            if good and r['seat'] == 0:
                n = r.get('n')
                good = (type(n) is int and n in self.party[i]
                        and self.books[i][n].get('form') == r['form'] and ready(self.books[i][n]))
            if not good:
                p.pop('ride')
                continue
            p['ride'] = self.seat(p, r['form'], r.get('n') if r['seat'] == 0 else None, r['seat'],
                                  r['at'], r['a'], r)
            p['ride'].update(ph='ride', k=1)
            p['ride'].pop('from')
            p.update(pos=list(r['at']), face=facing(r['a']), moving=False)
        for i, p in enumerate(self.players):
            r, o = p.get('ride'), self.players[1-i].get('ride')
            if (r and r['seat'] == 1
                and not (o and o['seat'] == 0 and o['form'] == r['form']
                         and self.players[1-i]['region'] == p['region'])):
                p.pop('ride')
        for i, p in enumerate(self.players):
            if p['region'] not in SHORE or p.get('ride') or self.sea_safe(i):
                continue
            x, y = cell(p['pos'])
            shore = SHORE[p['region']]
            if ((x, y) in shore['isle']
                or MAPS[p['region']]['rows'][min(y, len(MAPS[p['region']]['rows'])-1)][
                    min(x, seas.WIDTH-1)] == '~'):
                p['pos'] = list(self.shore_home(i))

    # Wild partners in the water.
    def tick_sea_life(self):
        """A sea only has life while someone is on it; it disappears a while after they leave."""
        for rid in seas.SEAS:
            z = Z(rid)
            riders = [p for p in self.players if p.get('ride') and p['region'] == z
                      and not self.steed_kind(p['ride'])]
            swim = [m for m in self.local[z].values() if m.get('water') and not m.get('hooked')]
            if not riders:
                if swim and self.sea_empty.setdefault(z, self.now+20) < self.now:
                    for m in swim:
                        if m['down'] <= self.now:
                            self.take(m)
                    self.sea_empty.pop(z)
                continue
            self.sea_empty.pop(z, None)
            for m in swim:
                # Day and night species change over, starting with those furthest from people.
                if (m['down'] <= self.now and m['hour'] != 'any'
                    and (m['hour'] == 'night') != self.life.night(self.now)
                    and min(math.dist(m['pos'], p['pos']) for p in riders) > 330):
                    self.take(m)
                    swim.remove(m)
                    break
            if len(swim) < LIFE_COUNT and self.sea_next.get(z, 0) <= self.now:
                # A few appear at once when someone enters the water, the rest gradually.
                if self.sea_spawn(z, riders, first=len(swim) < 5):
                    self.sea_next[z] = self.now+(.05 if len(swim) < 5 else self.eco.uniform(3, 7))
                else:
                    self.sea_next[z] = self.now+1

    def sea_spawn(self, z, riders, first=False):
        night = self.life.night(self.now)
        rows = [r for r in seas.LIFE[seas.sea(z)] if r[4] == 'any' or (r[4] == 'night') == night]
        form, _, (low, high), deep, hour, rank, manner = self.eco.choices(
            rows, [r[1] for r in rows])[0]
        field = sorted(seas.nodes(z)) if z not in _field else _field[z]
        _field[z] = field
        others = [m['pos'] for m in self.local[z].values() if m.get('water')]
        for _ in range(24):
            at = seas.node_pos(field[self.eco.randrange(len(field))])
            d = min(math.dist(at, p['pos']) for p in riders)
            if (not (170 if first else 250) < d < 900 or not roomy(z, at)
                or any(math.dist(at, o) < 90 for o in others)):
                continue
            far = seas.depth(z, at)
            if deep == 'deep' and far < 2 or deep == 'shallow' and far > 2:
                continue
            m = self.spawn(z, at, form)
            lead = max(self.books[i][self.players[i]['slot']]['level'] for i in range(2)
                       if self.players[i] in riders)
            # Partners in the water grow a little with a strong team, so that they are not
            # trivial.
            m.update(key=form, level=self.eco.randint(low, high)+min(6, max(0, (lead-high)//2)),
                     rank=rank, water=True, manner=manner, hour=hour, wind=6,
                     face=self.eco.randrange(8), next=self.now+self.eco.uniform(0, 2))
            return m
        return None

    def within(self, i, m):
        """Whether a partner is in reach: those in the water only for riders, others as usual by
        sight.
        """
        if m.get('water'):
            r = self.players[i].get('ride')
            return bool(r and r['ph'] == 'ride' and not self.steed_kind(r))
        return None

    def swim(self, m, near, dt):
        """Movement in the water: shy ones hide, curious ones follow, playful ones bump into you,
        jellyfish drift.
        """
        if m['down'] > self.now or m.get('hooked'):
            m['emote'] = 0
            m['velocity'] = (0, 0)
            return
        x, y = m['pos']
        r = None if self.steed_kind(near.get('ride')) else near.get('ride')
        dx, dy = near['pos'][0]-x, near['pos'][1]-y
        d = math.hypot(dx, dy) or 1
        if (m['next'] <= self.now or r and m['manner'] != 'drift' and d < 150
            and m['next']-self.now > .35):
            rng = self.eco
            m['emote'] = 0
            hold = rng.uniform(1.4, 3)
            if r and m['manner'] == 'shy' and d < 125 and m['wind'] > 0:
                # It cannot flee forever: once tired it stops for breath and can be caught.
                self.run(m, -dx, -dy, 104)
                m['wind'] -= 1
                m['emote'] = 3
                hold = .5
            elif r and m['manner'] == 'follow' and d < 250 and m['wind'] > 0:
                side = 1 if m['id'] % 2 else -1
                a = r['a']+side*2.2
                u, v = near['pos'][0]+math.cos(a)*66-x, near['pos'][1]+math.sin(a)*66-y
                gap = math.hypot(u, v)
                if gap > 14:
                    self.run(m, u, v, min(150, 26+gap*1.5))
                else:
                    m['velocity'] = (0, 0)
                    m['face'] = facing(r['a'])
                m['wind'] -= .06
                m['emote'] = 5 if gap < 40 and m['wind'] < 5.4 else 0
                hold = .25
            elif r and m['manner'] == 'bump' and d < 190 and m['wind'] > 0:
                self.run(m, dx, dy, 118)
                if d < 38:
                    r['hit'] += 1
                    m['wind'] = 0
                    m['rest'] = self.now+16
                    self.run(m, -dx, -dy, 90)
                hold = .22
            else:
                a = rng.uniform(-math.pi, math.pi)
                home = math.dist(m['pos'], m['home'])
                if home > 170:
                    a = math.atan2(m['home'][1]-y, m['home'][0]-x)
                self.run(m, math.cos(a), math.sin(a),
                         9 if m['manner'] == 'drift' else rng.uniform(14, 26))
                if m['wind'] < 6 and m.get('rest', 0) <= self.now:
                    m['wind'] = min(6, m['wind']+2)
            m.update(until=self.now+hold, next=self.now+hold)
        vx, vy = m['velocity']
        z = m['region']
        if r and d < ELBOW and m['manner'] != 'bump':
            # An approaching mount pushes it aside, so that the two never overlap.
            vx, vy = -dx/d*(40+r['v']), -dy/d*(40+r['v'])
        tight = not roomy(z, m['pos'])
        for u, v in ((vx, vy), (vx, 0), (0, vy)):
            dest = [x+u*dt, y+v*dt]
            if (u or v) and (roomy(z, dest) or tight and seas.open_water(z, dest)):
                m['pos'] = dest
                return
        m['velocity'] = (0, 0)

    def hook_afloat(self, i, key, level, rank):
        """A partner hooked from a mount floats on the water beside it instead of landing on the
        shore.
        """
        p = self.players[i]
        z = p['region']
        spots = [seas.node_pos(n) for n in seas.nodes(z)
                 if 40 < math.dist(seas.node_pos(n), p['pos']) < 66
                 and not seas.rough(z, seas.node_pos(n))]
        spot = max(spots, key=lambda s: (abs(s[0]-p['pos'][0]), s[1])) if spots else list(p['pos'])
        from field.wild import HOOK_STAY
        m = self.spawn(z, spot, key)
        m.update(key=key, level=level, rank=rank, hooked=self.now+HOOK_STAY, owner=i,
                 velocity=(0, 0), water=True, manner='drift', hour='any', wind=0, until=0,
                 next=self.now+HOOK_STAY,
                 face=facing(math.atan2(p['pos'][1]-spot[1], p['pos'][0]-spot[0])))
        self.hooked.add(m['id'])
        return m

    def mount_view(self, i):
        """Riding actions this player can take now, in order, and visible things floating in the
        water.
        """
        p = self.players[i]
        z = p['region']
        extra = self.reins_view(i)
        if z >= OUTDOORS or self.solo and i:
            return dict(mount=None, **extra)
        r = p.get('ride')
        do = []
        free = not self.mount_busy(i)
        find = self.find_near(i) if free else None
        if find:
            do.append(['find', find['id'], find['look']])
        if r and self.steed_kind(r):
            if free:
                do += self.steed_do(i)
        elif r and r['ph'] == 'ride' and free:
            if r['v'] < 130 and self.land_spot(i, r['at']):
                do.append(['off', '', ''])
            if r['v'] <= 20:
                do += [['fish', '', ''], ['pet', '', r['form']]]
            elif r['seat']:
                do.append(['wave', '', ''])
        elif not r:
            host = self.join_offer(i)
            if host is not None:
                do.append(['join', '', self.players[host]['ride']['form']])
            offer = self.mount_offer(i)
            if offer:
                do.append(['on', '', offer[1]['form']])
            moor = p.get('moor')
            # After one pet the button disappears, so that it does not take the place of fishing.
            pet = (moor and not moor['pet'] and moor['z'] == z
                   and math.dist(moor['at'], p['pos']) < MOOR_NEAR and free)
            steed = self.steed_offer(i)
            if steed:
                do.append(['on', 'land', steed[1]['form']])
            if pet:
                do.append(['pet', '', moor['form']])
        if z not in SHORE:
            return dict(mount=dict(do=do, finds=[], out=False), **extra)
        # out: Lapras is being ridden or waits at the shore, so the lake does not draw a second
        # one.
        out = any((q.get('ride') or q.get('moor') or {}).get('form') == 'lapras'
                  for q in self.players if q['region'] == z)
        return dict(mount=dict(do=do, finds=[f['id'] for f in self.sea_finds(i)], out=out), **extra)


_field = {}
_dry = {}
