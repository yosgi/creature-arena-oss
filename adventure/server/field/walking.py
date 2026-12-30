"""How the two trainers walk: by stick or path, following each other, and stopping."""
import math

from activities import shop
from field.movement import (INDOOR_COMPANION_GAP, OUTDOOR_COMPANION_GAP, direction, round_corner,
                            step_player, walk_speed)
from field.placing import length
from field.roads import inward
from stories.registry import hooks
from world.regions import GATES, OUTDOORS, TILE, center, route, visible

# Pixels from the middle of an exit: the road there is about two cells wide.
EXIT_REACH = 27
EXIT_CLEAR = 46
LAST_STEP = .6  # seconds the button counts more than the stick
ABSENT_GAP = 56  # how far an absent friend stays behind
EXIT_REST = 1.2  # seconds in which no exit counts for a friend who was brought along
# Exits whose road runs along the edge of the map; elsewhere only a step outwards leaves.
ALONGSIDE = {'雾林小火车', '旧电缆沟'}
MAT = 5  # pixels past the middle of a door mat; its wall stops a trainer after 7


class Walking:
    """Mixed into Field."""

    def held(self, i):
        """Whether a story keeps this trainer from acting and walking."""
        return any(holds(self, i) for holds in hooks('holds'))

    def stop(self, i):
        line = self.life.lines[i]
        if line and line['phase'] == 'fight':
            # Story transfers and duel starts interrupt a fishing line: say so and give no catch.
            self.notice(i, '钓线断了，它游走了。')
        self.panel[i] = None
        self.life.talk[i] = self.life.lines[i] = None
        self.walk_to[i] = self.errand[i] = None
        self.tracking[i] = None
        self.axis[i] = None
        self.dash[i] = False
        self.paths[i].clear()
        self.finishing[i] = None
        self.players[i]['moving'] = False

    def last_step(self, i):
        """Whether this trainer is a step or two away from what the button was pressed for: that counts more than
        a stick still held, but only for a moment, or it would do nothing while the way is blocked."""
        if not (self.walk_to[i] and len(self.paths[i]) <= 3
                and math.dist(self.players[i]['pos'], self.walk_to[i][0]) <= 1.6*TILE):
            return False
        what, since, last = self.finishing[i] or (None, 0, 0)
        if what != self.walk_to[i][1] or self.now-last > LAST_STEP:
            what, since = self.walk_to[i][1], self.now
        self.finishing[i] = what, since, self.now
        return self.now-since < LAST_STEP

    def tick_players(self, dt):
        for i, p in enumerate(self.players):
            self.watch_stick(i, p['region'])
            self.read_first(i)
            if self.held(i) or any(sits(self, i) for sits in hooks('seated')) or p.get('ride'):
                continue
            x, y = p['pos']
            z = p['region']
            walls = self.walls(i, z)
            if self.walk_to[i] and not self.paths[i]:
                self.arrive(i)
                self.make_room(i)
                continue
            # The solo companion follows the player's run setting, so that she is not left behind.
            run = (p.get('run', False) or self.dash[i]
                   or bool(self.solo and i and self.players[0].get('run', False)))
            speed = walk_speed(p['sneak'], run, self.life.sprint[i] > self.now)
            if not p['sneak']:
                speed *= shop.equipped(self, 0 if self.solo and i else i, 'speed', 1)
            if self.racing():
                speed = walk_speed(False, True)
            if self.tracking[i] is not None:
                m = self.wild.get(self.tracking[i])
                if not m or (math.dist(m['pos'], p['pos']) < 62 and visible(m['pos'], p['pos'], z)):
                    self.stop(i)
                elif not self.paths[i]:
                    self.tracking[i] = None
            path = self.paths[i]
            if self.turn[i] or self.egg_aside(i) or self.follows(i) and self.stays_beside(i):
                pass  # one step to the side, placing.py, or room for a scene, stories/egg_scene.py and beside.py
            elif self.follows(i) and self.waiting(i) and not self.bond_goal():
                path.clear()  # they stepped aside and wait there
            elif self.solo and i and (self.bond_goal() or self.mate_seat):
                pass  # comes closer or races (activities/bond.py), or walks to a seat (map_play.py)
            elif self.solo and i:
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
                        path = route(p['pos'], target, z, True, walls)
                        # On the other side of somebody she is there already, and need not come round.
                        if distance <= INDOOR_COMPANION_GAP+2 and length(p['pos'], path) <= 5.5*TILE:
                            path = []
                        self.paths[i] = path
            elif (self.offline[i] and not self.fights[i] and not self.results[i]
                  and (path or self.now >= self.brain)):
                partner = self.players[1-i]
                if math.dist(p['pos'], partner['pos']) <= ABSENT_GAP and visible(p['pos'], partner['pos'], z, walls):
                    path.clear()  # behind them, not in the very same place
                elif z == partner['region'] and self.now >= self.brain:
                    self.brain = self.now+.5
                    self.paths[i] = path = route(p['pos'], partner['pos'].copy(), z, True, walls)
            steering = bool(self.axis[i] and self.axis[i][2] > self.now
                            and self.now >= self.back_until[i])
            if path and not steering:
                self.keep_way(i, walls)
                path = self.paths[i]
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
                p['moving'] = self.mat_tried[i] = False
                continue
            slip = round_corner(x, y, dx, dy, z, walls) if steering else 0
            x, y = step_player(x, y, dx, dy, z, walls, slip, steering)
            if path and not steering and math.dist(p['pos'], (x, y)) < .2*math.hypot(dx, dy):
                self.keep_way(i, walls, blocked=True)
                if not self.paths[i]:
                    p['moving'] = False
                    continue
            self.moved[i] = bool(self.turn[i])
            p.update(pos=[x, y], face=self.eyes(i, [x, y]) if self.turn[i] else direction(dx, dy), moving=True)
            if z >= OUTDOORS:
                self.push_out(i, z, p['pos'])
                continue
            exit_ = self.stepped_out(i, z, p['pos'])
            if exit_ and self.cross(i, exit_) is False:
                self.turn_back(i)

    # ---- A stick that is still held from the last map ----
    def feel_stick(self, i, value):
        """What the page says about the stick, also when it does not walk now. [0, 0, 1]: it stands still
        because the picture is dark, but the stick is held as before (web/game/walking.js)."""
        if (isinstance(value, list) and len(value) in (2, 3) and value != [0, 0, 1]
                and all(type(n) in (int, float) and -1 <= n <= 1 for n in value)):
            if not self.stick[i]:
                self.push_ticket[i] = self.ticket
            self.stick[i] = value[:2] if any(value[:2]) else None

    def read_first(self, i):
        """A talk began by itself: whoever was on the way to something reads it first."""
        if self.panel[i] and (self.walk_to[i] or self.tracking[i] is not None):
            self.walk_to[i] = self.errand[i] = self.tracking[i] = None
            self.paths[i].clear()

    def watch_stick(self, i, z):
        """Remembers the direction held on coming to this map until it was let go or turned aside."""
        if self.held_in[i] != z:
            self.held_in[i], self.held_way[i] = z, self.stick[i]
        now, way = self.stick[i], self.held_way[i]
        if way and (not now or now[0]*way[0]+now[1]*way[1] < .01):
            self.held_way[i] = None

    def still_holds(self, i):
        """Whether the direction held on coming here was never let go: it leads out of no door or exit."""
        return self.held_way[i] is not None

    def was_brought(self, i, z):
        """Whether this trainer came here from map z, by themselves or with the friend."""
        return self.brought_from[i] == z

    def push_out(self, i, z, pos):
        """In a room, walking on outwards over the door mat leads out as the button does. Once for each
        push: after a refusal the trainer is set back into the room and has to step onto it again. Who came
        in with the stick held stays until it was let go (watch_stick), a friend brought in also rests."""
        stick = self.axis[i]
        mat = next((g for g in GATES[z] if g['kind'] == 'exit'), None)
        if not mat or not stick or stick[2] <= self.now or stick[1] < .5 or abs(stick[0]) > stick[1]:
            self.mat_tried[i] = False
            return
        x, y = center(mat['x'], mat['y'])
        if abs(pos[0]-x) > 12 or pos[1] < y+MAT:
            self.mat_tried[i] = False
            return
        if (self.mat_tried[i] or self.still_holds(i) or self.solo and i or self.offline[i]
                or self.turn[i] or self.panel[i] or self.life.talk[i]
                or self.now < self.back_until[i] or self.now-self.arrived[i] <= EXIT_REST
                or not self.gate_open(z, mat['to'])):
            return
        self.mat_tried[i] = True
        if self.cross(i, mat) is False:
            self.exit_from[i] = center(mat['x'], mat['y']-1)
            self.turn_back(i)

    def stepped_out(self, i, z, pos):
        """The map exit this trainer just walked across, or None. Walking past its signpost is
        enough; boats still wait to be boarded. An exit counts once: people arrive on the exit
        that leads back, so they have to step away from it first. Nobody leaves in the middle of a talk:
        it would be gone for both.
        """
        if self.panel[i] or self.life.talk[i]:
            return None
        if (z >= OUTDOORS or self.solo and i or self.offline[i] or self.now < self.back_until[i]
            or self.turn[i]):  # nobody leaves by stepping aside
            return None
        near = min((g for g in GATES[z] if g['kind'] == 'gate' and not g['ferry']),
                   key=lambda g: math.dist(center(g['x'], g['y']), pos), default=None)
        if not near:
            return None
        if self.was_brought(i, near['to']) and self.still_holds(i):
            return None  # it would take both straight back
        spot = center(near['x'], near['y'])
        gap = math.dist(spot, pos)
        path, steering = self.paths[i], self.axis[i] and self.axis[i][2] > self.now
        out = (0, 0) if near['name'] in ALONGSIDE else inward(z, (near['x'], near['y']))
        # Whoever turns round on arriving and goes on past the exit leaves by it, armed or not, also a
        # little beside it: a mount needs a curve to turn round. Away from the signpost only a stick held
        # nearly straight outwards counts, or strolling along the trees at the edge would lead away.
        beyond = -(pos[0]-spot[0])*out[0]-(pos[1]-spot[1])*out[1]
        beside = abs((pos[0]-spot[0])*out[1])+abs((pos[1]-spot[1])*out[0])
        outwards = -self.axis[i][0]*out[0]-self.axis[i][1]*out[1] if steering else 0
        past = (steering and self.now-self.arrived[i] > EXIT_REST and beside < EXIT_CLEAR
                and 6 < beyond < 3*TILE and outwards > .3
                and (gap <= EXIT_REACH or outwards >= .8*math.hypot(*self.axis[i][:2])))
        if self.exit_used[i] != z and not past:
            # Newly on this map (door, exit, fast travel, loading): only armed when standing clear.
            # A friend is set down beside the exit, so a first sidestep must not lead back either.
            if gap > EXIT_CLEAR:
                self.stood_clear[i] = True
            if self.stood_clear[i] and self.now-self.arrived[i] > EXIT_REST:
                self.exit_used[i] = z
                self.stood_clear[i] = False  # used up, or a refused exit would try again at once
                return self.stepped_out(i, z, pos)
            return None
        if gap > EXIT_REACH and not past:
            if gap > EXIT_CLEAR:
                self.exit_from[i] = list(pos)
            return None
        if not steering and path and math.dist(path[0], spot) > EXIT_REACH:
            return None  # a clicked route that only passes by
        if not steering and self.walk_to[i]:
            return None  # on the way to use something beside the road; the exit itself is used on arrival
        if steering and out != (0, 0) and self.axis[i][0]*out[0]+self.axis[i][1]*out[1] > -.3:
            return None  # walking along the edge or back into the map
        if not (self.gate_open(z, near['to']) or self.road_blocked(z, near['to'])):
            return None
        self.exit_used[i] = None
        return near
