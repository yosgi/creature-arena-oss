"""Land mount: Rapidash. It shares p['ride'], p['moor'] and the action button with the water
mounts in mounts.py, which calls steed_* where kind is 'land'. This module covers what differs
on land: where it comes from, how it runs, low jumps, doors, and when it lets its rider down.

Extra fields of p['ride'] on land:
rear  number of times it reared after a hard stop; hop [number, x0, y0, x1, y1, duration] while
jumping; jumps on this ride
ball  1 when it came out of a ball, because there was no room to run up; lent borrowed from Suzuno
(1-3 step of the lesson, 4 free ride), see stories/reins.py. Both trainers can have one each.
It uses the same clear / walls as walking, so a rider reaches exactly what a walker can; the
landing cell of a jump has to be reachable too.
"""
from collections import deque
import math

from field.movement import round_corner, step_player
from world import map_detail, seas
from world.regions import (FENCES, GATES, HEIGHT, MAPS, OUTDOORS, SIGNS, TILE, TOWN, WIDTH, Z,
                           center, cell, clear, route, visible)

# Low things it can jump: rails (both directions) and fallen logs. High fences, hedges and rocks
# it cannot.
LOW = ('lowrail', 'siderail', 'fallen', 'jumprail', 'jumpside')
JUMPS = {}
for _rid, _props in map_detail.PROPS.items():
    for _kind, _x, _y, *_ in _props:
        if _kind in LOW:
            JUMPS.setdefault(Z(_rid), set()).update(map_detail.footprint(_kind, _x, _y))
JUMPS.setdefault(TOWN, set()).update((_x+_n, _y) for _x, _y, _k in FENCES for _n in range(_k))

ON_TIME, OFF_TIME = 1.35, .5
# distance it runs up from; without that much free ground it comes out of a ball
GLIDE, GLIDE_MIN = 180, 64
MOUNT_WIDE = 20  # nobody gets off this close to the middle of another mount
BERTH = 60  # how far from a person a mount stops beside them: the rider gets off in between
BERTH_NEAR = 74  # stopping this close to somebody means them
STOP_NEAR = 100  # ride there first when the target is further than this, then get off
WALK_HOME = 104  # speed at which a borrowed one walks home (same value in steeds.js)
# how long it stands while rearing, and the pause before it rears again
REAR_TIME, REAR_REST = .5, 2.2
LET_GO = 1.4  # how much harder it brakes from a gallop when the stick is let go: two cells, not three
GROUND = {'=': 1, '+': 1, '.': .94, ',': .86}  # fastest on roads, slower in tall grass
# Actions that work from the saddle.
SEATED = {'team', 'use', 'buy', 'bye', 'resolve', 'dismiss', 'reply', 'mark', 'share', 'lead', 'ok',
          'duel', 'gymReady'}


def wide(a, b, z, walls, half=7):
    """Whether both sides of the horse fit along the line from a to b."""
    d = math.dist(a, b) or 1
    u, v = (a[1]-b[1])/d*half, (b[0]-a[0])/d*half
    return all(visible((a[0]+u*k, a[1]+v*k), (b[0]+u*k, b[1]+v*k), z, walls) for k in (-1, 0, 1))


def smooth(way, z, walls):
    """Straighten a cell-by-cell route, keeping only the turns."""
    out, k = [way[0]], 0
    while k < len(way)-1:
        n = next((m for m in range(min(len(way)-1, k+40), k+1, -1)
                  if wide(way[k], way[m], z, walls, 6)), k+1)
        out.append([round(v, 1) for v in way[n]])
        k = n
    return out


class Steeds:
    def init_steeds(self):
        self.steed_then = [None, None]  # what to do after getting off
        self.steed_halt = [False, False]  # braking hard
        self.steed_reared = [-9, -9]  # last time it reared
        self.steed_landed = [-9, -9]  # when the rider last got off
        self.steed_push = [0, 0]  # how long it has pushed against a fence
        self.steed_stuck = [0, 0]  # how long it has been stuck while following a route
        self.steed_hop_at = [0, 0]  # time of the jump
        self.steed_retry = [None, None]  # goal for which a new route was already searched
        self.steed_checked = [None, None]  # goal already checked for a straight run
        self.steed_parked = [False, False]  # it has already looked for its place at this stop
        self.steed_far = {}  # (seat, index) -> cells ridden but not yet written to the book

    def set_place(self, i, pos):
        """Put a trainer somewhere on the same map, with the mount and whoever else sits on it: a ride
        keeps its own place and would carry them back. Where the mount cannot be, a swimmer on land or a
        horse in the water or in a wall, nobody is moved, and the answer is False. Also for a save that was
        not checked yet: a ride that cannot be right does not count, load_mounts takes it away."""
        from activities.mount_rules import RIDES
        rides = [p['ride'] if self.known_ride(p) else {} for p in self.players]
        same = [r and p['region'] == r.get('z') for p, r in zip(self.players, rides)]
        both = all(same) and (rides[0].get('form') == rides[1].get('form')
                              and rides[0].get('seat') != rides[1].get('seat'))
        if same[i]:
            z = self.players[i]['region']
            if not (clear(pos, z) if RIDES[rides[i]['form']]['kind'] == 'land' else seas.open_water(z, pos)):
                return False
        for k in (0, 1) if both else (i,):
            self.players[k]['pos'] = list(pos)
            if same[k]:
                rides[k].update({key: list(pos) for key in ('from', 'at', 'to') if key in rides[k]}, v=0)
                rides[k].pop('hop', None)
        return True

    def known_ride(self, p):
        """Whether the ride of this trainer, perhaps from a damaged save, is one at all."""
        from activities.mount_rules import RIDES
        r = p.get('ride')
        return isinstance(r, dict) and isinstance(r.get('form'), str) and r['form'] in RIDES

    def swims(self, i):
        """Whether this trainer sits on a mount in the water."""
        p = self.players[i]
        return self.known_ride(p) and not self.steed_kind(p['ride'])

    def stands_on(self, i):
        """The cells where a trainer is and comes down: a rider who gets on or off or jumps, too."""
        p = self.players[i]
        r = p['ride'] if isinstance(p.get('ride'), dict) else {}
        # A save is asked about before load_mounts has checked the ride: broken points do not count.
        hop = r.get('hop')
        points = [p['pos'], r.get('at'), r.get('to'), hop[3:5] if isinstance(hop, list) else None]
        return [cell(q) for q in points
                if isinstance(q, (list, tuple)) and len(q) == 2 and all(type(v) in (int, float) and math.isfinite(v) for v in q)]

    def steed_country(self, i, z):
        """Whether this place suits riding: not indoors, and not while a story here needs
        darkness, careful steps or herding.
        """
        if not 0 <= z < OUTDOORS:
            return False
        from stories.bay_data import BAY
        from stories.fog import WOODS
        from stories.north_data import WIND
        if z == BAY and not self.bay_calm():
            return False
        if z == WOODS and self.fog_on() and not self.fog_done():
            return False
        return z != WIND or self.north_trail() in (0, 7)

    def steed_offer(self, i):
        """Whether it can be called now: (index, partner)."""
        p = self.players[i]
        if (p.get('ride') or self.solo and i or self.mount_busy(i) or self.gym_held(i)
            or self.valley_watching(i) or not self.steed_country(i, p['region'])):
            return None
        found = self.mount_ready(i, kind='land')
        return found if found and cell(p['pos']) in self.dry_land(i, p['region']) else None

    def steed_beside(self, i, at, skip=(), far=26, off=False):
        """A place to stand beside `at`: left or right, then above or below, else the same place.
        off: for a rider who gets off: not in somebody, not before the friend or in the friend's mount,
        and near the person they stopped at.
        """
        from field.placing import clash  # which imports the stories, and those import this
        z = self.players[i]['region']
        walls = self.walls(i, z)
        free = []
        for gap in (far, far-9):
            for dx, dy in ((-1, 0), (1, 0), (0, 1), (0, -1), (-.7, .7), (.7, .7), (-.7, -.7),
                           (.7, -.7)):
                spot = [round(at[0]+dx*gap, 1), round(at[1]+dy*gap, 1)]
                if (clear(spot, z, walls) and visible(at, spot, z, walls)
                    and all(math.dist(spot, s) > 16 for s in skip)):
                    free.append(spot)
        if off:
            friend, person, mount = self.steed_friend(i), self.steed_person(z, at), self.steed_mate(i)
            alone = [s for s in free if not self.hides(s, z)]
            alone = [s for s in alone if not mount or math.dist(s, mount) > MOUNT_WIDE] or alone
            free = [s for s in alone if not friend or not clash(s, friend, False)] or alone or free
            if person:
                free.sort(key=lambda s: abs(math.dist(s, person)-(BERTH-26)))
        return free[0] if free else list(at)

    def steed_person(self, z, at):
        """Whom somebody means who stops here, or None."""
        near = min(self.people(z), key=lambda q: math.dist(q, at), default=None)
        return near if near and math.dist(near, at) < BERTH_NEAR else None

    def steed_friend(self, i):
        """Where the friend stands, or lands, or None. Not whoever sits on the same mount."""
        q = self.players[1-i]
        if q['region'] != self.players[i]['region'] or self.rider_mate(i) is not None:
            return None
        r = q.get('ride')
        return r.get('to') or r['at'] if r else q['pos']

    def steed_mate(self, i):
        """Where the friend's own mount is, ridden, just left or waiting, or None."""
        q, z = self.players[1-i], self.players[i]['region']
        if self.rider_mate(i) is not None:
            return None
        r = q.get('ride') or q.get('moor')
        # A borrowed one is on its way home already.
        return r['at'] if r and r['z'] == z and not (r.get('lent') and 'way' in r) else None

    def steed_park(self, i, r, walls):
        """Whoever lets go near a person is taken to a place beside them, the friend to the other
        side. True while on the way there."""
        if self.steed_parked[i]:
            return bool(self.paths[i])
        z, at = r['z'], r['at']
        person = self.steed_person(z, at)
        if not person or r['v'] > 45:
            return bool(person)
        self.steed_parked[i] = True
        friend = self.steed_friend(i)
        side = 1 if at[0] > person[0] else -1
        if friend and math.dist(friend, person) < STOP_NEAR:
            # Both on one side: whoever stopped first keeps it, else the nearer to it does.
            other = friend[0]-person[0]
            nearer = (at[0]-person[0])*side > abs(other)
            if other*side > 0 and (self.steed_parked[1-i] or not self.players[1-i].get('ride') or not nearer):
                side = -side
        for turn in (side, -side):
            spot = [person[0]+turn*BERTH, person[1]]
            if friend and turn != side and math.dist(friend, spot) < BERTH:
                continue
            if clear(spot, z, walls):
                way = self.steed_way(at, spot, z, walls) if math.dist(at, spot) > 12 else []
                if way and sum(math.dist(a, b) for a, b in zip([at, *way[::-1]], way[::-1])) < 320:
                    self.paths[i] = way
                return bool(way)
        return False

    def steed_from(self, i, at):
        """Where it runs up from: the longest straight line of visible free ground, sideways first
        because that looks best. None when there is too little room.
        """
        z = self.players[i]['region']
        walls = self.walls(i, z)
        best = None
        for n in range(16):
            a = n*math.pi/8
            c, s = math.cos(a), math.sin(a)
            run = 0
            def spot(run):
                return [round(at[0]+c*run, 1), round(at[1]+s*run, 1)]
            while run < GLIDE and clear(spot(run+12), z, walls):
                run += 12
            score = run*(.6+.4*abs(c))
            if run >= GLIDE_MIN and (best is None or score > best[0]):
                best = score, spot(run)
        return best and best[1]

    def steed_up(self, i):
        offer = self.steed_offer(i)
        if offer:
            n, mon = offer
            self.steed_mount(i, mon['form'], n, mon)

    def steed_mount(self, i, form, n, mon=None, start=None, lent=0):
        p = self.players[i]
        self.stop(i)
        p['sneak'] = False
        spot = self.steed_beside(i, p['pos'])
        moor = p.pop('moor', None)
        if (start is None and moor and moor['form'] == form and moor['z'] == p['region']
            and math.dist(moor['at'], spot) < 260):
            start = moor['at']
        start = start or self.steed_from(i, spot)
        a = (math.atan2(spot[1]-start[1], spot[0]-start[0]) if start and math.dist(start, spot) > 8
             else 0)
        p['ride'] = self.seat(p, form, n, 0, spot, round(a, 2), mon)
        p['ride'].update(rear=0, jumps=0)
        if lent or 'reins' in self.seen[i]:
            p['ride']['rein'] = 1  # wearing Suzuno's reins
        if start:
            p['ride']['glide'] = [round(v, 1) for v in start]
        else:
            p['ride']['ball'] = 1
        if lent:
            p['ride']['lent'] = lent
        self.steed_then[i] = None
        self.steed_halt[i] = False
        if self.solo:
            # The solo companion sits behind the player instead of running after them.
            q = self.players[1]
            if q['region'] == p['region'] and not self.fights[1]:
                self.stop(1)
                if math.dist(q['pos'], p['pos']) > 100:
                    q['pos'] = self.companion_landing(p['pos'], p['region'], 1)
                q.pop('moor', None)
                q['ride'] = self.seat(q, form, None, 1, spot, p['ride']['a'], mon)
        self.want_save = True

    def steed_crew(self, i):
        """Who gets off with i: the rear rider when the front one does. The rear rider may get off
        alone.
        """
        mate = self.rider_mate(i)
        return [i]+([mate] if mate is not None and self.players[i]['ride']['seat'] == 0 else [])

    def steed_at(self, r):
        """Firm ground under the mount; during a jump that is the landing place."""
        return list(r['hop'][3:5]) if r.get('hop') else list(r['at'])

    def steed_leave(self, i):
        """Jump off. An open panel or an unfinished walk is kept and goes on after landing."""
        r = self.players[i]['ride']
        at, taken = self.steed_at(r), []
        for seat in self.steed_crew(i):
            q = self.players[seat]
            spot = self.steed_beside(seat, at, taken, off=True)
            taken.append(spot)
            q['ride'].pop('hop', None)
            q['ride'].update(ph='off', t=self.now, k=0, v=0, at=at, to=spot)
            q['moving'] = False
        self.want_save = True

    def steed_end(self, i, moor=True):
        """Get off at once (attack, disconnect, warp), without an animation; the mount waits where
        it is.
        """
        r = self.players[i]['ride']
        at, taken = self.steed_at(r), []
        for seat in self.steed_crew(i):
            q = self.players[seat]
            gone = q.pop('ride')
            q.update(pos=self.steed_beside(seat, at, taken, off=True), moving=False)
            taken.append(q['pos'])
            self.steed_then[seat] = None
            if moor and gone['seat'] == 0:
                self.moor_owner(seat, gone)['moor'] = self.steed_wait(gone, at, q['pos'])
        self.want_save = True

    def steed_wait(self, r, at, pos):
        """After the rider gets off it waits there. A borrowed one walks back to Suzuno."""
        from activities.mount_rules import MOOR_TIME, facing
        out = dict(form=r['form'], shiny=r['shiny'], at=list(at), a=r['a'], z=r['z'],
                   until=self.now+MOOR_TIME, pet=0,
                   look=facing(math.atan2(pos[1]-at[1], pos[0]-at[0])), **{'from': list(at)})
        if r.get('rein'):
            out['rein'] = 1
        if r.get('lent'):
            # A borrowed one trots home along walkable ground, and the one at home takes over when
            # it arrives.
            home = self.reins_home()
            way = self.steed_way(at, home, r['z'], self.walls(0, r['z']))[::-1] or [home]
            out.update(lent=1, at=home,
                       way=smooth([list(at)]+way, r['z'], self.walls(0, r['z']))[1:])
            out['until'] = self.now+1.5+sum(math.dist(u, v)
                                            for u, v in zip([at]+out['way'], out['way']))/WALK_HOME
        return out

    def steed_down(self, i):
        """Feet on the ground: do what was planned, or finish the walk."""
        then, self.steed_then[i] = self.steed_then[i], None
        self.steed_landed[i] = self.now
        if then and then[0]:
            return self.act(i, *then)
        if self.walk_to[i]:
            p, dest = self.players[i], self.walk_to[i][0]
            self.paths[i] = route(p['pos'], dest, p['region'], True, self.walls(i, p['region']))
        else:
            self.make_room(i)  # getting off is an arrival

    def steed_act(self, i, r, action, value):
        """Actions while riding. Return True when done, False to treat it as if walking (the mount
        then follows that route).
        """
        if action in SEATED:
            return False
        if action in ('axis', 'move', 'approach'):
            if r['ph'] != 'ride' or r['seat'] and action != 'axis' or action == 'approach' and self.reins_course(i):
                return True
            if action == 'axis' and isinstance(value, list) and any(value[:2]):
                self.steed_then[i] = None
            return False
        if r['ph'] == 'on':
            return True
        if (self.reins_course(i) and r['ph'] == 'ride' and action not in ('warp', 'fly', 'meet', 'shortcut')
                and not (action == 'interact' and type(value) is int)):
            # A door, a tuft of wool or a wild partner on the way must not end the round.
            self.sea_say(i, 'course', '先跑完这一圈。', 5)
            return True
        if action == 'throw' and r['ph'] == 'ride':
            r['act'] = [r['act'][0]+1, 'wave']
            return False
        if r['ph'] == 'ride' and action in ('warp', 'fly'):
            # The same for both seats: when a warp is refused, keep riding and only say why.
            why = self.warp_refusal(i, value, action == 'fly')
            if why is None:
                # Getting off moves the rider a little, so do not measure the distance to the
                # signpost again.
                self.warp_go(i, value, action == 'fly')
            elif why:
                self.notice(i, why)
            return True
        if r['ph'] == 'ride' and not r['seat']:
            if action == 'shortcut' and r.get('lent'):
                self.sea_say(i, 'lent', '它回头朝铃野那边看了看，不肯走远。', 5)
                return True
            if action == 'shortcut':
                self.steed_carry(i, lambda seat: self.travel_track(seat, value))
                return True
            there = self.steed_target(i, action, value)
            gate = (action == 'interact' and type(value) is int and 0 <= value < len(GATES[r['z']])
                    and GATES[r['z']][value]['kind'] == 'gate')
            if (gate or action == 'interact' and self.reins_course(i)) and r.get('lent'):
                self.sea_say(i, 'lent', '它回头朝铃野那边看了看，不肯走远。', 5)
                return True
            if action == 'meet' or gate or there and math.dist(there, r['at']) > STOP_NEAR:
                return False
        self.steed_then[i] = (action, value)
        if r['seat'] and r['ph'] == 'ride':
            self.steed_leave(i)
        return True

    def steed_target(self, i, action, value):
        """Where to go for this action, or None when that is unclear (get off here and do it)."""
        z = self.players[i]['region']
        if action == 'site':
            s = self.nearest(i, value)
            return s and center(s['x'], s['y'])
        if action == 'sign':
            return center(*SIGNS[z][1:3])
        if action != 'interact':
            return None
        if type(value) is int and 0 <= value < len(GATES[z]):
            return center(GATES[z][value]['x'], GATES[z][value]['y'])
        if (isinstance(value, dict) and type(value.get('talk')) is int
            and 0 <= value['talk'] < len(self.life.residents)):
            here, x, y = self.life.post(value['talk'])
            return center(x, y) if here == z else None
        if (isinstance(value, list) and len(value) == 2 and type(value[0]) is int
            and type(value[1]) is int and 0 <= value[0] < WIDTH and 0 <= value[1] < HEIGHT):
            return center(*value)
        return None

    def steed_carry(self, i, go):
        """Ride through a door: the rider passes by the walking rules, and the mount comes along
        and keeps running.
        """
        p = self.players[i]
        r, mate, old = p['ride'], self.rider_mate(i), p['region']
        go(i)
        if p['region'] == old:
            r['v'] = 0
            self.exit_used[i] = None
            return
        z = p['region']
        door = next((g for g in GATES[z] if g['to'] == old
                     and math.dist(center(g['x'], g['y']), p['pos']) < 130), None)
        a = (math.atan2(p['pos'][1]-center(0, door['y'])[1], p['pos'][0]-center(door['x'], 0)[0])
             if door else r['a'])
        r.update(z=z, at=list(p['pos']), a=round(a, 3))
        r.pop('hop', None)
        if mate is not None:
            q = self.players[mate]
            if not self.solo and q['region'] != z:  # an exit takes both along by itself
                go(mate)
            if q['region'] == z:
                q['ride'].update(z=z, at=list(r['at']), a=r['a'])
                q['ride'].pop('hop', None)
                q['pos'] = list(p['pos'])
            else:
                q.pop('ride')
        from activities.mount_rules import facing
        p['face'] = facing(a)
        if not self.steed_country(i, z):
            self.steed_leave(i)

    def tick_steeds(self):
        """While its rider is indoors or in a battle, the mount waits at the door."""
        for i, p in enumerate(self.players):
            moor = p.get('moor')
            if moor and self.steed_kind(moor) and (p['region'] >= OUTDOORS or p.get('battling')):
                moor['until'] = max(moor['until'], self.now+4)

    def steed_kind(self, r):
        from activities.mount_rules import RIDES
        return bool(r) and RIDES[r['form']]['kind'] == 'land'

    def steed_mine(self, i):
        """Whether this seat is riding a land mount now."""
        return self.steed_kind(self.players[i].get('ride'))

    def steed_fighting(self, i):
        return bool(self.fights[i] or self.results[i] or self.players[i].get('battling')
                    or self.lake_rides[i] or self.bay_held(i))

    def tick_steed(self, i, dt):
        from activities.mount_rules import RIDES, TURN_BACK, facing, wrap
        p = self.players[i]
        r = p['ride']
        if self.steed_fighting(i):
            return self.steed_end(i)
        if self.ride_phase(i, r):
            return
        mate = self.rider_mate(i)
        if self.mount_busy(i) or self.valley_watching(i) or not self.steed_country(i, r['z']):
            return self.steed_leave(i)
        if self.offline[i] and mate is None and r.get('lent'):
            return self.steed_end(i)  # a borrowed one goes home, so that the friend can use it
        if self.offline[i] and mate is None:
            # after a disconnect or reload it stops and waits, and the ride goes on afterwards
            self.stop(i)
        if r.get('hop'):
            return self.steed_fly(i, r)
        spec = RIDES[r['form']]
        z, at = r['z'], r['at']
        walls = self.walls(i, z)
        held = (mate is not None and self.players[mate]['ride']['ph'] != 'ride'
                or self.now-self.steed_reared[i] < REAR_TIME)
        # If the front rider disconnects, the rear one takes over.
        pilot = mate if self.offline[i] and mate is not None and not self.solo else i
        axis = self.axis[pilot]
        want = None
        if self.steed_then[i]:
            self.paths[i].clear()
            if r['v'] < 45:
                return self.steed_leave(i)
        elif held:
            pass
        elif axis and axis[2] > self.now:
            want = axis[0], axis[1]
            self.steed_parked[i] = False
        elif (self.paths[i] or self.walk_to[i]
              or not self.steed_halt[i] and self.steed_park(i, r, walls) and self.paths[i]):
            want = self.steed_follow(i, r, walls, dt)
            if (not self.players[i].get('ride') or r['ph'] != 'ride' or r['z'] != z
                or r['at'] is not at):
                return
        a, v = r['a'], r['v']
        speed = spec['speed']*GROUND.get(MAPS[z]['rows'][cell(at)[1]][cell(at)[0]], 1)
        if want:
            aim = self.steed_dodge(z, at, math.atan2(want[1], want[0]), a, v, walls)
            diff = wrap(aim-a)
            top = speed*min(1, math.hypot(*want))*max(.25, math.cos(min(abs(diff), 1.3)))
            self.steed_halt[i] = (abs(diff) > TURN_BACK and v > speed*.5 or self.steed_halt[i]
                                  and v > 60 and abs(diff) > 1)
            if self.steed_halt[i]:
                top = 0
            # It turns on the spot when standing and needs a curve when running.
            rate = spec['turn']*(1.9-1.05*min(1, v/spec['speed']))
            a = wrap(a+max(-rate*dt, min(rate*dt, diff)))
            v += max(-spec['brake']*dt, min(spec['accel']*dt, top-v))
        else:
            if v > spec['speed']*.72:
                self.steed_halt[i] = True
            if self.steed_halt[i] or held or self.steed_then[i]:
                v -= spec['brake']*LET_GO*dt
            else:
                v *= math.exp(-spec['glide']*dt)
            if v < 8:
                v = 0
        if self.steed_halt[i] and v < 48:
            # Braking from a gallop: it rears.
            self.steed_halt[i] = False
            if self.now-self.steed_reared[i] > REAR_REST and not self.steed_then[i]:
                self.steed_reared[i] = self.now
                r['rear'] = r.get('rear', 0)+1
                v = 0
        r['a'] = round(a, 3)
        if v:
            v = self.steed_step(i, r, a, v, walls, dt, want)
        r['v'] = round(v, 1)
        p.update(pos=list(r['at']), face=facing(a), moving=v > 6)
        door = v and self.stepped_out(i, z, p['pos'])
        if door:
            if r.get('lent'):
                self.sea_say(i, 'lent', '它回头朝铃野那边看了看，不肯走远。', 5)
            else:
                self.steed_carry(i, lambda seat: self.cross(seat, door))
            return
        self.reins_tick(i, r)

    def steed_follow(self, i, r, walls, dt):
        """Run by itself to a clicked point, person or door. Return the direction to run; on
        arrival get off, or go through the door.
        """
        z, at, path = r['z'], r['at'], self.paths[i]
        if self.tracking[i] is not None:
            m = self.wild.get(self.tracking[i])
            if not m or math.dist(m['pos'], at) < 62 and visible(m['pos'], at, z, walls):
                self.stop(i)
                return None
        if len(path) > 1 and self.steed_over(i, z, at, path[0]):
            path[:] = [path[0]]  # only a low fence in between: jump it instead of going around
        while len(path) > 1 and (math.dist(at, path[-1]) < 16 or wide(at, path[-2], z, walls)):
            path.pop()
        aim = self.walk_to[i]
        gate = aim and aim[1][0] == 'gate' and aim[1][1]['kind'] == 'gate'
        if not path:
            if gate and math.dist(at, aim[0]) < 14:
                door = aim[1][1]
                self.walk_to[i] = None
                self.steed_carry(i, lambda seat: self.cross(seat, door))
            elif aim:
                self.steed_leave(i)
            return None
        if (len(path) == 1 and math.dist(at, path[0]) > 60
            and self.steed_checked[i] != tuple(path[0])):
            # Only a straight line is left. If the horse is too wide for it, switch to a
            # cell-by-cell route.
            self.steed_checked[i] = tuple(path[0])
            if not wide(at, path[0], z, walls) and not self.steed_over(i, z, at, path[0]):
                path[:] = self.steed_way(at, path[0], z, walls) or path
        u, v = path[-1]
        d = math.dist(at, (u, v))
        last = len(path) == 1
        if last and aim and not gate and d < 52:
            self.steed_leave(i)
            return None
        if d < 12 and last:
            path.pop()
            return None
        # Stuck: search once more, then give up.
        self.steed_stuck[i] = self.steed_stuck[i]+dt if r['v'] < 12 else 0
        if self.steed_stuck[i] > 1.6:
            self.steed_stuck[i] = 0
            again = self.steed_way(at, path[0], z, walls)
            if not again or self.steed_retry[i] == tuple(path[0]):
                self.steed_retry[i] = None
                self.stop(i)
                return None
            self.steed_retry[i] = tuple(path[0])
            path[:] = again
        k = min(1, max(.3, d/(70 if gate else 110))) if last else 1
        return (u-at[0])/d*k, (v-at[1])/d*k

    def steed_step(self, i, r, a, v, walls, dt, want):
        """One running step, judged like walking, including corners; a low fence straight ahead is
        jumped. Return the new speed.
        """
        z, (x, y) = r['z'], r['at']
        dx, dy = math.cos(a)*v*dt, math.sin(a)*v*dt
        if want and v > 95 and self.steed_jump(i, r, a, v, 27):
            return v
        slip = round_corner(x, y, dx, dy, z, walls, 2) if want else 0
        u, w = step_player(x, y, dx, dy, z, walls, slip, True, 2)
        r['at'] = [round(u, 2), round(w, 2)]
        gone, full = math.hypot(u-x, w-y), math.hypot(dx, dy)
        self.steed_walked(i, r, gone)
        if gone > full*.55:
            self.steed_push[i] = 0
            return v if gone > full*.9 else max(v*.97, v*gone/full)
        if v > 120:
            # A head-on collision startles it, and it steps back.
            r['hit'] += 1
            if self.now-self.steed_reared[i] > REAR_REST:
                self.steed_reared[i] = self.now
                r['rear'] = r.get('rear', 0)+1
            return 0
        if want:
            self.steed_push[i] += dt
            if self.steed_push[i] > .3 and self.steed_jump(i, r, a, 130, 40):
                return v
        return min(v, 44) if gone > full*.2 else min(v*.6, 30)

    def steed_jump(self, i, r, a, v, reach):
        """Jump when a low rail or fallen log is within reach pixels straight ahead and the other
        side can be stood on and reached.
        """
        z, (x, y) = r['z'], r['at']
        c, s = math.cos(a), math.sin(a)
        low = JUMPS.get(z)
        if not low or max(abs(c), abs(s)) < .86:
            return False
        dx, dy = (int(math.copysign(1, c)), 0) if abs(c) > abs(s) else (0, int(math.copysign(1, s)))
        cx, cy = cell((x, y))
        gap = (((cx+1)*TILE-x if dx > 0 else x-cx*TILE) if dx
               else ((cy+1)*TILE-y if dy > 0 else y-cy*TILE))
        land = cx+2*dx, cy+2*dy
        if gap > reach or (cx+dx, cy+dy) not in low or land not in self.dry_land(i, z):
            return False
        to = [center(land[0], 0)[0], y] if dx else [x, center(0, land[1])[1]]
        if not clear(to, z, self.walls(i, z)):
            return False
        length = round(max(.36, min(.52, math.dist((x, y), to)/max(v, 125))), 2)
        r['jumps'] = r.get('jumps', 0)+1
        r['hop'] = [r['jumps'], round(x, 1), round(y, 1), *to, length]
        r['v'] = max(r['v'], 120)
        self.steed_push[i] = 0
        self.steed_hop_at[i] = self.now
        return True

    def steed_over(self, i, z, a, b):
        """Whether the line from a to b is free except for one low fence straight across."""
        low, d = JUMPS.get(z), math.dist(a, b)
        if not low or not 40 < d < 560 or max(abs(b[0]-a[0]), abs(b[1]-a[1])) < d*.9:
            return False
        walls, crossed = self.walls(i, z), set()
        for k in range(1, int(d//5)+1):
            c = cell([u+(v-u)*k*5/d for u, v in zip(a, b)])
            if c in low:
                crossed.add(c)
            elif not clear(center(*c), z, walls):
                return False
        return len(crossed) == 1 and cell(b) in self.dry_land(i, z)

    def steed_way(self, a, b, z, walls):
        """Cell-by-cell route. route() cuts corners, but the horse is too wide to pass diagonally
        between two trees. Like route(), it lists the goal first.
        """
        first, goal = cell(a), cell(b)
        back, todo = {first: None}, deque([first])
        while todo:
            c = todo.popleft()
            if c == goal:
                out = [list(b)]
                while back[c]:
                    c = back[c]
                    out.append(center(*c))
                return out[:-1] or out
            for n in ((c[0]+1, c[1]), (c[0]-1, c[1]), (c[0], c[1]+1), (c[0], c[1]-1)):
                if n not in back and clear(center(*n), z, walls):
                    back[n] = c
                    todo.append(n)
        return []

    def steed_dodge(self, z, at, aim, a, v, walls):
        """A running horse avoids a single tree or corner straight ahead when a small swerve is
        enough. It stops at a full wall, and a low fence is left for jumping.
        """
        low, far = JUMPS.get(z, ()), 16+v*.17
        def free(turn):
            c, s = math.cos(aim+turn), math.sin(aim+turn)
            for k in range(1, int(far//6)+1):
                spot = [at[0]+c*k*6, at[1]+s*k*6]
                if not clear(spot, z, walls) and cell(spot) not in low:
                    return False
            return True
        if free(0):
            return aim
        near = 1 if math.sin(a-aim) >= 0 else -1
        for turn in (.24, .48, .74):
            for side in (near, -near):
                if free(side*turn):
                    return aim+side*(turn+.08)
        return aim

    def steed_fly(self, i, r):
        """In the air: move along the line and keep running after landing."""
        p = self.players[i]
        _, x0, y0, x1, y1, length = r['hop']
        k = min(1, (self.now-self.steed_hop_at[i])/length)
        r['at'] = [round(x0+(x1-x0)*k, 2), round(y0+(y1-y0)*k, 2)]
        if k >= 1:
            r.pop('hop')
            self.steed_walked(i, r, math.dist((x0, y0), (x1, y1)))
        p.update(pos=list(r['at']), moving=True)

    def steed_walked(self, i, r, d):
        """Distance ridden together, stored on the partner for the journal. Written every 10
        cells, so that the book does not change every frame.
        """
        n = r.get('n')
        if type(n) is not int:
            return
        of = r.get('of', i)
        total = self.steed_far.get((of, n), 0)+d/TILE
        if total >= 10:
            mon = self.books[of][n]
            mon['ridden'] = mon.get('ridden', 0)+10
            total -= 10
        self.steed_far[of, n] = total

    def steed_load(self, i, r):
        """Loading a save made on horseback: stay mounted at the same place if it still fits; a
        jump ends on the far side. Return whether the ride goes on.
        """
        p = self.players[i]
        hop = r.get('hop')
        if (isinstance(hop, list) and len(hop) == 6
            and all(type(v) in (int, float) and math.isfinite(v) for v in hop)):
            r['at'] = p['pos'] = [float(v) for v in hop[3:5]]
        z = p['region']
        return (self.steed_country(i, z) and not r.get('lent')
                and clear(r['at'], z, self.walls(i, z)) and cell(r['at']) in self.dry_land(i, z))

    def steed_do(self, i):
        """What the action button can do while riding."""
        r = self.players[i]['ride']
        if r['ph'] != 'ride' or self.steed_then[i] or r.get('hop'):
            return []
        # On Suzuno's course the big key never lets the rider down (web/mounts.js: pickRide).
        out = [['off', '', 'land', 'course'] if self.reins_course(i) else ['off', '', 'land']]
        if self.swap_offer(i):
            out.append(['swap', '', 'land'])
        if r['v'] <= 20:
            out.append(['pet', '', r['form']])
        elif r['seat']:
            out.insert(0, ['wave', '', 'land'])
        return out
