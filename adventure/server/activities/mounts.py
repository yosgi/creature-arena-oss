"""Riding: Lapras and Gyarados on water, Rapidash on land. Sea data is in seas.py, movement on
land in steeds.py.

The state is part of the player, so it is broadcast and saved with them:
p['ride'] while riding: form, seat 0 front (drives) / 1 back, z region, n index in the book of its
owner and of, the seat of that owner (both with the driver only; they stay with the reins when the
two riders swap seats),
at position, a heading (radians, 0 east, clockwise), v speed, ph on / ride / off, t start of this
phase, k progress 0..1, hit bumps, act [number, 'pet' | 'wave' | 'look']
p['moor'] just dismounted, the mount still waits: form, shiny, at, face, z, until
Old saves have neither and load as not riding.

Getting on and off, riding together and saving are shared. For kind='land', steeds.py decides
where one can ride, how it runs and where one lands (steed_*).
"""
import math

from activities import steeds
from activities.casting import dry
from activities.mount_rules import (AHEAD, BAY, CHUNK, GROUNDED, LAND_REACH, LEAVE_TIME, MOOR_NEAR,
                                    MOOR_TIME, MOUNT_TIME, REACH, RIDES, SHORE, SWAP_REST,
                                    TURN_BACK, _spots, facing, flood, no_further, ready, wrap)
from activities.sea_life import SeaLife, _dry
from i18n import say
from stories import scenes
from stories.episode import Episode
from world import seas
from world.regions import MAPS, OUTDOORS, TILE, WIDTH, cell, center, sign_landing


class Mounts(SeaLife):
    def init_mounts(self):
        self.mount_walk = {}  # (seat, index) -> cells walked but not yet written to the book
        self.mount_last = [None, None]  # previous position, to count steps
        self.sea_goal = [[], []]  # points to visit after a click on the water, last one first
        self.sea_said = [{}, {}]  # repeat the same hint only after a while
        self.sea_next = {}  # zone -> when the next wild partner appears in the water
        self.sea_empty = {}  # zone -> how long nobody has been on the water
        self.swapped = -9  # when the two riders last changed seats
        self.init_steeds()
        self.init_reins()

    def mount_ready(self, i, wild=None, kind='water'):
        """First partner that can be ridden now, on water by default: (index, partner) or None.
        The team comes first. A story partner also comes when called from the box: with a full
        team Lapras lands there, and nobody could reach the island.
        """
        boxed = [n for n in range(len(self.books[i])) if n not in self.party[i]]
        for n in filter(lambda n: self.on_call(i, n), [*self.party[i], *boxed]):
            mon = self.books[i][n]
            ride = RIDES.get(mon.get('form'))
            if (ride and ride['kind'] == kind and not mon.get('released') and ready(mon)
                and (wild is None or ride['wild'] == wild)):
                return n, mon
        return None

    def on_call(self, i, n):
        """Whether this partner comes when a mount is wanted."""
        return (type(n) is int and 0 <= n < len(self.books[i])
                and (n in self.party[i] or bool(self.books[i][n].get('bond')) and n not in self.away(i)))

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
        # On the first crossing the island is where they want to go, even if the bank is nearer.
        first = self.lake_first_crossing()
        best = None
        for a in range(x-2, x+3):
            for b in range(y-2, y+3):
                if (a, b) in skip or not ((a, b) in main or (a, b) in shore['isle'] or
                                          (a, b) in shore['story'] and self.lake_island_open()):
                    continue
                d = math.dist(center(a, b), at)
                rank = (not (first and (a, b) in shore['story']), d)
                if d <= LAND_REACH and (best is None or rank < best[0]):
                    best = rank, (a, b)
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
        return dict(form=form, n=n, of=int(p is self.players[1]), shiny=bool(mon and mon.get('shiny')), seat=seat, z=p['region'],
                    at=[round(v, 1) for v in at], a=a, v=0, ph='on', t=self.now, k=0, hit=0,
                    act=[0, ''], swim=0, **{'from': [round(v, 1) for v in p['pos']]})

    def mount_join(self, i):
        """Get on behind the friend."""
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
            or r.get('lent') in (1, 2, 3) and self.reins_learns(i) or self.mount_busy(i)
            or math.dist(r['at'], p['pos']) > 74):
            return None
        return 1-i

    def rider_mate(self, i):
        """The other rider on the same mount as i, or None."""
        r, o = self.players[i].get('ride'), self.players[1-i].get('ride')
        return (1-i if r and o and r['seat'] != o['seat'] and r['z'] == o['z']
                and r['form'] == o['form'] else None)

    def swap_offer(self, i):
        """Whether the rear rider can take the reins now: the mount stands still and both are
        free. In the riding lesson the pupil keeps the reins.
        """
        r, mate = self.players[i].get('ride'), self.rider_mate(i)
        if self.solo or mate is None or not r['seat'] or self.now-self.swapped < SWAP_REST:
            return False
        o = self.players[mate]['ride']
        return (r['ph'] == o['ph'] == 'ride' and o['v'] < 8 and not o.get('hop')
                and not self.offline[mate] and not self.steed_then[mate]
                and o.get('lent') not in (1, 2, 3)
                and not self.mount_busy(i) and not self.mount_busy(mate))

    def mount_swap(self, i):
        """The rear rider moves to the front and drives. Pressing twice changes seats once
        (SWAP_REST).
        """
        if not self.swap_offer(i):
            return
        mate = self.rider_mate(i)
        p, q = self.players[i], self.players[mate]
        p['ride'], q['ride'] = q['ride'], p['ride']
        p['ride']['act'], q['ride']['act'] = q['ride']['act'], p['ride']['act']  # own gestures
        self.swapped = self.now
        for seat in (i, mate):
            self.stop(seat)
            self.sea_goal[seat] = []
            self.players[seat]['ride']['v'] = 0
        self.notice(i, '你坐到了前面，现在由你来带路。')
        self.notice(mate, say('{name}坐到了前面，你可以歇一会儿了。', name=self.partner_name(mate)))
        self.want_save = True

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
                # Out of reach of any other ground: jump past the first one instead of into them.
                spot = self.land_spot(seat, center(*taken[0]), taken) or taken[0]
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
        n, of = r['n'], r.get('of', i)
        ok = (self.on_call(of, n) and not self.books[of][n].get('released')
              and self.books[of][n]['form'] == r['form'])
        if land and (ok or r.get('lent')):
            return True
        if r['ph'] != 'off' and (not ok or self.bay_held(i) or self.lake_rides[i]):
            mate = self.rider_mate(i)
            name = self.mount_name(r['form'])
            bye = say('{name}停下来让你下了马，才去休息。', name=name) if land else say('{name}先把你送回岸边，才去休息。',
                                                                          name=name)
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
        if action in ('site', 'sign', 'interact'):  # a place chosen in the journal
            self.notice(i, '还在水上呢。先靠岸，再走过去。')
            return True
        return action in GROUNDED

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
        if what == 'swap':
            return self.mount_swap(i)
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
        if what == 'fish' and r['v'] <= 30 and not self.steed_kind(r) and not dry(self, r['z']):
            spot = self.fish_spot(r)
            if spot:
                self.stop(i)
                self.life.cast(self, i, r['z'], *spot)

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
                    self.notice(i, say('{name}伏低身子看着你。', name=self.mount_name(mon['form']))+where)
                    self.record(i, say('{name}肯让我骑了', name=self.mount_name(mon['form'])))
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
                self.moor_owner(i, r)['moor'] = self.steed_wait(r, r['at'], p['pos'])
            self.steed_down(i)
        elif r['seat'] == 0:
            back = math.atan2(p['pos'][1]-r['at'][1], p['pos'][0]-r['at'][0])
            self.moor_owner(i, r)['moor'] = dict(
                form=r['form'], shiny=r['shiny'], at=self.moor_spot(r, p['pos']), a=r['a'],
                look=facing(back), z=r['z'], until=self.now+MOOR_TIME, pet=0, **{'from': r['at']})
        self.want_save = True
        return True

    def moor_owner(self, i, r):
        """The player beside whom the mount waits: its owner, unless they are on another map."""
        owner = self.players[r.get('of', i)]
        return owner if owner['region'] == r['z'] and not self.solo else self.players[i]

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
        if not seas.floats(r['z'], r['at']):  # an old save or a mistake: never stay on the bank
            r['at'] = seas.nearest(r['z'], r['at'], spec['wild'])
        self.ride_aim(r, want, dt)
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
            v = self.ride_step(i, r, dx, dy, v, spec, want)
            if r['z'] == p['region'] and math.dist((x, y), r['at']) < 60:
                self.steed_walked(i, r, math.dist((x, y), r['at']))
        r.update(a=round(a, 3), v=round(v, 1))
        p.update(pos=list(r['at']), face=facing(a), moving=v > 6)

    def ride_step(self, i, r, dx, dy, v, spec, want):
        """One step on the water. Whatever ride_move decides, a mount only ends where it floats."""
        z, at = r['z'], r['at']
        v = self.ride_move(i, r, dx, dy, v, spec, want)
        if seas.floats(r['z'], r['at']):
            return v
        r['at'] = at if r['z'] == z else seas.nearest(r['z'], r['at'], spec['wild'])
        return 0

    def ride_move(self, i, r, dx, dy, v, spec, want):
        """One step on the water: slide along the shore, stop at rapids it cannot enter, and pass
        into the next sea at the edge of the map. want: where the stick points, or None. Return the
        new speed.
        """
        pushing, z = bool(want), r['z']
        x, y = r['at']
        side = 1 if x+dx > 64*TILE-16 else -1 if x+dx < 16 else 0
        if side and dx*side > 0:
            if self.sea_cross(i, r, side):
                return v
            r['at'] = [x, y]
            return 0
        def free(a, b):
            a, b = round(a, 2), round(b, 2)  # as it is kept: rounding may put it on the bank
            if not seas.floats(z, (a, b)):
                return False
            if not spec['wild'] and seas.rough(z, (a, b)) and not seas.rough(z, (x, y)):
                if pushing:
                    name = self.mount_name(r['form'])
                    tip = '让暴鲤龙来试试？' if self.mount_ready(i, True) else '要是有不怕急流的伙伴就好了。'
                    self.sea_say(i, 'rough', say('{name}停住了，朝急流摇摇头。', name=name)+tip, 9)
                return False
            return True
        if free(x+dx, y+dy):
            r['at'] = [round(x+dx, 2), round(y+dy, 2)]
            return v
        if y+dy > 46*TILE+14 and pushing and dy > .3:
            self.sea_say(i, 'deep',
                         say('再往外就是看不到边的深海了。{name}回头看看你，没有往前。', name=self.mount_name(r['form'])),
                         25)
        def calm(a, b):  # the same without a word about rapids
            a, b = round(a, 2), round(b, 2)
            return seas.floats(z, (a, b)) and (
                spec['wild'] or seas.rough(z, (x, y)) or not seas.rough(z, (a, b)))
        to = self.round_shore(r, calm, x, y, math.hypot(dx, dy)) if pushing else None
        if to:
            r['at'] = [round(q, 2) for q in to]
            return v
        for a, b in ((dx, 0), (0, dy)) if abs(dx) > abs(dy) else ((0, dy), (dx, 0)):
            if (abs(a) > .01 or abs(b) > .01) and free(x+a, y+b):
                r['at'] = [round(x+a, 2), round(y+b, 2)]
                # Scraping along the shore leaves only the speed parallel to it.
                part = (abs(a)+abs(b))/max(.01, math.hypot(dx, dy))
                return min(v, max(v*.965, v*part))
        if pushing:
            # The lip of a corner: a few pixels to either side and on it goes.
            at, way, lean, _ = self.shore_ahead(r['hand'], x, y)
            off = self.way_round(calm, at, way, (lean, -lean) if lean else (1, -1), TILE//2)
            if off:
                r['at'] = [round(q, 2) for q in at(0, no_further(max(1.5, math.hypot(dx, dy)), off))]
                return max(min(v, 60), 40)
        if v > 60:
            r['hit'] += 1
        return v*.35 if v > 60 else 0

    def ride_aim(self, r, want, dt):
        """Where the stick has pointed lately, as r['hand']: the mean direction a, how far single
        steps stray from it (shake), the last moments (now), and the mark from which progress counts.
        Letting go or turning forgets it, together with the way round a shore."""
        hand = r.get('hand')
        a = math.atan2(want[1], want[0]) if want else 0
        if not want or not hand or abs(wrap(a-hand['a'])) > 1.2:
            r.pop('round', None)
            r.pop('hand', None)
            if want:
                r['hand'] = dict(a=a, now=a, shake=0, mark=None, idle=0)
            return
        hand['idle'] += dt  # since it last got on, see round_shore
        k, off = 1-math.exp(-dt/.8), wrap(a-hand['a'])
        hand['a'] = wrap(hand['a']+k*off)
        hand['now'] = wrap(hand['now']+(1-math.exp(-dt/.15))*wrap(a-hand['now']))
        hand['shake'] += k*(abs(off)-hand['shake'])

    def round_shore(self, r, free, x, y, step):
        """Round a corner or an islet, but only when sliding along the shore gets nowhere. Returns
        the next position, or None to slide as usual.

        Getting on means further ahead, or further than before along the shore to the side the stick
        leans to; sliding to and fro in front of an islet is neither. After .3 s without it, look for
        open water beside: only on the side of the lean if there is one, even if that means to stop,
        else on the nearer one. That side is kept until the way ahead is free or the hand turns.
        """
        hand = r['hand']
        at, way, lean, side = self.shore_ahead(hand, x, y)
        go, off = (x*way, y) if side else (y*way, x)
        turn = 0
        if r.get('round'):
            was, turn = r['round']
            # The other side for a moment is a shaky hand, a third of a right angle is not.
            now = (math.sin if side else math.cos)(hand['now'])*turn
            if was != (side, way) or hand['idle'] > .5 or now < -.5 or (
                    lean == -turn and hand['shake'] < .07):
                turn = 0
                r.pop('round')
                hand['mark'] = None
        if not turn:
            mark = hand['mark']
            if not mark or mark[0] != (side, way) or go > mark[1]+3:
                mark = hand['mark'] = [(side, way), go, off, off]
                hand['idle'] = 0
            if off < mark[2]-3 or off > mark[3]+3:
                if lean and (off-mark[2])*lean > 0:
                    hand['idle'] = 0
                mark[2], mark[3] = min(off, mark[2]), max(off, mark[3])
            if hand['idle'] < .3:
                return None
            off = self.way_round(free, at, way, (lean,) if lean else (1, -1), 7*TILE if lean else 56)
            if not off:
                # Creeping along a shore whose end is a few pixels the other way, see ride_move.
                off = self.way_round(free, at, way, (-lean,), TILE//2) if lean else 0
                return at(0, no_further(max(1.5, step), off)) if off else None
            turn = math.copysign(1, off)
        # Not past a narrow opening: a long step ends where way_round saw one.
        aside = max(1.5, step)
        off = self.way_round(free, at, way, (turn,), int(aside)) or turn*aside
        for to in (at(way*min(step, AHEAD), 0), at(0, no_further(aside, off))):
            if free(*to):
                r['round'], hand['idle'] = ((side, way), turn), 0
                return to
        r.pop('round', None)
        return None

    @staticmethod
    def shore_ahead(hand, x, y):
        """How the hand meets the shore: at(go, off), a position from (x, y) by the way ahead and
        along the shore; way, the sign of go; lean, the side it leans to for certain (1 or -1) or 0;
        side, whether ahead is left or right."""
        c, d = math.cos(hand['a']), math.sin(hand['a'])
        side = abs(c) > abs(d)
        ahead, along = (c, d) if side else (d, c)
        firm = math.atan2(abs(along), abs(ahead)) > .01+1.3*hand['shake']
        at = (lambda go, off: (x+go, y+off)) if side else (lambda go, off: (x+off, y+go))
        return at, math.copysign(1, ahead), math.copysign(1, along) if firm else 0, side

    @staticmethod
    def way_round(free, at, way, sides, reach):
        """How far aside, to one of the sides (1, -1), the nearest open water ahead is: with that sign
        and at most reach pixels, or 0. The way there is open as well."""
        open_ = dict.fromkeys(sides, True)
        for k in range(4, reach+1, 4):
            for sign in sides:
                open_[sign] = open_[sign] and free(*at(0, sign*k))
                if open_[sign] and free(*at(way*AHEAD, sign*k)):
                    return sign*k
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
            self.sea_say(i, 'shut', say('{name}停住了，不肯再往前。那边现在还去不了，以后再来吧。', name=name), 9)
            return False
        if to == BAY and not self.bay_calm():
            self.sea_say(i, 'shut', say('沉船湾那边翻着大浪，{name}往回退了退。先从断桅栈道走过去看看吧。', name=name), 9)
            return False
        x = 17 if side > 0 else 64*TILE-17
        mate = self.rider_mate(i)
        friend = self.company(i)
        if mate is None and friend is not None:
            # On a mount of their own beside this one, the friend swims along.
            o = self.players[friend].get('ride')
            if not (o and o['ph'] == 'ride' and not self.steed_kind(o)
                    and math.dist(o['at'], r['at']) < 10*TILE and not self.mount_busy(friend)):
                # The rule of every exit (Together.leaving); who comes along rides behind.
                if self.leaving(i, to, ('sea_set_out', i, side)) is None:
                    return False
                self.take_behind(i, friend)
            mate = friend
        for seat in [i]+([mate] if mate is not None else []):
            q = self.players[seat]
            y = q['ride']['at'][1] if seat != i and q['ride']['seat'] == 0 else r['at'][1]
            q['region'] = q['ride']['z'] = to
            q['ride']['at'] = [x, y]
            q['pos'] = [x, y]
            self.sea_goal[seat] = []
            self.events[seat] = self.notices[seat] = None
            self.changes[seat] += 1
            self.reach(seat, to)
        r['at'] = [x, r['at'][1]]
        self.set_out(i, [i]+([mate] if mate is not None else []))
        self.ensure_wild_day(to)
        self.want_save = True
        return True

    def sea_set_out(self, i, side):
        """The friend has agreed to come along into the next sea."""
        r = self.players[i].get('ride')
        if r and r['ph'] == 'ride' and not self.steed_kind(r):
            self.sea_cross(i, r, side)

    def take_behind(self, i, friend):
        """The friend, wherever they are, sits behind trainer i on the water."""
        r, q = self.players[i]['ride'], self.players[friend]
        self.stop(friend)
        self.get_off(friend)
        q.pop('moor', None)
        q.update(sneak=False, region=r['z'], pos=list(r['at']), moving=False)
        q['ride'] = dict(self.seat(q, r['form'], None, 1, r['at'], r['a']), ph='ride', shiny=r['shiny'])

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
            known = self.known_ride(p)
            land = known and self.steed_kind(r)
            good = (known
                    and (land or p['region'] in SHORE) and r.get('seat') in (0, 1)
                    and isinstance(r.get('at'), list) and len(r['at']) == 2
                    and all(map(number, r['at'])) and number(r.get('a'))
                    and (self.steed_load(i, r) if land else seas.open_water(p['region'], r['at'])))
            if good and r['seat'] == 0:
                n, of = r.get('n'), r.get('of', i)
                good = (of in (0, 1) and self.on_call(of, n)
                        and self.books[of][n].get('form') == r['form'] and ready(self.books[of][n]))
            if not good:
                p.pop('ride')
                continue
            p['ride'] = self.seat(p, r['form'], r.get('n') if r['seat'] == 0 else None, r['seat'],
                                  r['at'], r['a'], r)
            p['ride'].update(ph='ride', k=1, of=r.get('of', i))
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
            if self.swap_offer(i):
                do.append(['swap', '', r['form']])
            if r['v'] <= 20:
                do += [*([] if dry(self, r['z']) else [['fish', '', '']]), ['pet', '', r['form']]]
            elif r['seat']:
                do.append(['wave', '', ''])
        elif not r:
            host = self.join_offer(i)
            if host is not None:
                do.append(['join', '', self.players[host]['ride']['form']])
            offer = self.mount_offer(i)
            if offer and not self.mount_shut(i):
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
        # The key shows only what a press would do: no getting on in the middle of a scene (stories/scenes.py).
        do = [d for d in do if d[0] not in ('on', 'join') or not scenes.refuses(self, i, 'interact', {'ride': d[0]})]
        if z not in SHORE:
            return dict(mount=dict(do=do, finds=[], out=False), **extra)
        # out: Lapras is being ridden or waits at the shore, so the lake does not draw a second
        # one.
        out = any((q.get('ride') or q.get('moor') or {}).get('form') == 'lapras'
                  for q in self.players if q['region'] == z)
        return dict(mount=dict(do=do, finds=[f['id'] for f in self.sea_finds(i)], out=out), **extra)


EPISODE = Episode(
    'mounts',
    start=lambda f: f.init_mounts(),
    tick=lambda f, dt: f.tick_mounts(dt),
    # Whoever can still ride stays on the water; the others are brought ashore after loading.
    settle=lambda f, save: f.load_mounts())
