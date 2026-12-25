"""How wild partners walk around, react to trainers and attack them."""
import math

from activities import shop
from activities.map_play import HERE as PLAY
from creatures.field_data import FORMS, ROAMING_AGGRESSIVE, SKITTISH
from creatures.temperament import EMOTE_CODES, Ctx, decide, temper
from field import spacing
from field.movement import direction
from field.population import calm_spot
from field.spacing import peaceful, roomy
from i18n import say
from stories import scenes
from world.regions import OUTDOORS, TILE, TOWN, ZONES, cell, center, clear, visible
from world.sky import RAIN


# Whoever has just come somewhere is not attacked for this many seconds. Their picture can stay dark
# for up to four while the ground is painted (web/world/arrival.js), after the map has loaded, then
# the title card tells where they are, and then they need a moment to look around.
ARRIVAL_GRACE = 20
DARK = 8  # seconds a scene waits for a picture that is still dark after an arrival
BATTLE_GRACE = 150  # the same for both trainers after a battle or a retreat of either
KIND_REST = 180  # a species that has attacked leaves everybody in peace for longer
KIND_TURN = 900  # and as long as another aggressive one lives on the map, that one is next
ARRIVAL_JUMP = 200  # world pixels: moved farther than this at once is an arrival as well
STANDS = 1.2  # seconds after which somebody who does not walk is left in peace: they read, look or wait
TURNED = 52  # pixels to somebody or something in front that a trainer is turned to
WIDE_BERTH = 120  # how far wild ones keep from whoever rides Suzuno's course
HANDS = 8  # seconds after a press at a thing to do in which nothing attacks


class WildMoves:
    """Mixed into Field."""

    def occupied(self, i):
        """Whether this trainer is busy with something, sits, does something with their hands, or a
        story shows something in their region."""
        return bool(self.busy(i) or self.rest[i] or self.reins_course(i) or self.players[i]['region'] in scenes.playing(self)
                    or any(self.now-at < HANDS and self.play_near(i, key) for key, at in self.play_at.items()))

    def left_alone(self, i):
        """Whether nothing wild may chase or attack this trainer now: occupied, on a quiet cell, or
        the friend is occupied: a battle would tear both out of it. (An AI companion and a friend who
        is offline count as busy all the time.)"""
        p = self.players[i]
        return bool(self.occupied(i) or peaceful(p['region'], p['pos'])
                    or not self.solo and not self.offline[1-i] and self.occupied(1-i))

    def at_rest(self, i):
        """Whether this trainer stands still, as with the journal or the map open, or has turned to somebody
        or something close by. Nothing starts a chase then, and one that has begun is given up."""
        p, (at, since) = self.players[i], self.stood[i]
        if at == p['pos'] and self.now-since >= STANDS:
            return True
        z, (x, y), turn = p['region'], p['pos'], p.get('face', 0)*math.pi/4
        points = [r.pos for r in self.life.residents if r.z == z]
        points += [center(s['x'], s['y']) for s in self.spots_for(i, z)]
        points += [[u, v-TILE] for u, v in (center(*s['at']) for s in PLAY.get(z, ()))]
        return any(0 < math.dist(q, (x, y)) <= TURNED and
                   (y-q[1])*-math.cos(turn)-(q[0]-x)*math.sin(turn) >= .64*math.dist(q, (x, y)) for q in points)

    def after_battle(self):
        """A battle is over, or its result closed: a long quiet time for both."""
        self.grace = [max(at, self.now+BATTLE_GRACE) for at in self.grace]

    def its_turn(self, m):
        """Whether this species may attack: not the same one again and again on a map."""
        key, at = self.attacked.get(m['region'], (None, 0))
        if m['key'] != key or self.now-at >= KIND_TURN:
            return True
        return self.now-at >= KIND_REST and not any(
            temper(o['key']) == 'aggressive' and o['key'] != key and o['down'] <= self.now and not o.get('water')
            for o in self.local[m['region']].values())

    def hushed(self, i):
        """What to say when this trainer wants a wild battle in the middle of a scene, else ''."""
        return scenes.hushed(self, i)

    def arrival(self, i):
        self.grace[i] = max(self.grace[i], self.now+ARRIVAL_GRACE)
        # The page says when it sees the place (web/field.js); one that never does is not waited for.
        self.unseen[i] = self.now+DARK

    def notice_arrivals(self):
        """Doors, roads, stones, flights, boats and stories all move trainers in their own way; what
        counts is that they now stand somewhere else.
        """
        for i, p in enumerate(self.players):
            was, self.last_seen[i] = self.last_seen[i], (p['region'], *p['pos'])
            if not was or was[0] != p['region'] or math.dist(was[1:], p['pos']) > ARRIVAL_JUMP:
                self.arrival(i)

    def tick_wild(self, step):
        self.notice_arrivals()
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

    def run(self, m, dx, dy, speed):
        scale = speed/max(.01, math.hypot(dx, dy))
        m.update(velocity=(dx*scale, dy*scale), face=direction(dx, dy))

    def temperament(self, m, near, dt, i):
        z = m['region']
        a = decide(m, near, Ctx(now=self.now, rng=self.rng, sky=self.sky,
                                zone_is_town=z == TOWN
                                or (z < OUTDOORS and bool(ZONES[z].get('town'))),
                                indoor=z >= OUTDOORS,
                                player_busy=self.left_alone(i) or not self.its_turn(m),
                                grace_until=math.inf if temper(m['key']) == 'aggressive' and self.at_rest(i)
                                else max(self.grace[i], self.cooldown[i]),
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
        if self.left_alone(i) or self.at_rest(i) or self.now < max(self.grace[i], self.cooldown[i]):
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
        self.attacked[m['region']] = (m['key'], self.now)
        self.notice(i, say('{mon}扑了过来！', mon=FORMS[m['key']]))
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
        (spacing.roomy). A charge is only stopped by a quiet place.
        """
        z = m['region']
        if m.get('temper_state', {}).get('mode') == 'charge':
            return not peaceful(z, dest) or peaceful(z, m['pos'])
        shelter = self.sheltering(m)
        return roomy(z, m['pos'], dest, dest if shelter else m['home'],
                     [o['pos'] for o in self.local[z].values() if o is not m],
                     [r.pos for r in self.life.residents if r.z == z], quiet=not shelter)

    def sheltering(self, m):
        """Whether this one is a Pichu on its way to the shelter of its zone in the rain, which may lie
        among the houses."""
        return (m['key'] == 'pichu' and self.sky in RAIN and m['region'] < OUTDOORS
                and bool(ZONES[m['region']].get('rain_pichu')))

    def shelter_step(self, m):
        """Where it walks next: some steps along the way round the houses, or straight on."""
        z, goal = m['region'], ZONES[m['region']]['rain_pichu']
        walls = frozenset(self.wild_walls(z))
        ways, q, turn = spacing.ways_to(z, goal, walls), cell(m['pos']), None
        at = center(*goal)
        for _ in range(4):  # up to the next corner, or it would cut through a doorway
            old, q = q, ways.get(q)
            if not q or turn not in (None, (q[0]-old[0], q[1]-old[1])) or not visible(m['pos'], center(*q), z, walls):
                break
            at, turn = center(*q), (q[0]-old[0], q[1]-old[1])
        return at

    def wander(self, m, near, dt):
        if m['down'] > self.now or m.get('hooked'):
            # Partners lying down or just pulled ashore stay where they are.
            m['emote'] = 0
            return
        if m.get('water'):
            return self.swim(m, near, dt)
        x, y = m['pos']
        rider = next((p['pos'] for n, p in enumerate(self.players) if p['region'] == m['region']
                      and self.reins_course(n) and math.dist(p['pos'], m['pos']) < WIDE_BERTH), None)
        if rider:
            # Out of the way of the horse.
            self.run(m, x-rider[0], y-rider[1], 90)
            m.update(emote=0, until=self.now+.4, next=self.now+.4)
        elif m['next'] <= self.now:
            dx, dy = x-near['pos'][0], y-near['pos'][1]
            d = math.hypot(dx, dy)
            if m['key'] == 'ditto' and d > 90:
                m['velocity'] = (0, 0)
                return
            seat = next((n for n, p in enumerate(self.players) if p is near), None)
            if m['key'] == 'weedle' and self.ambush.get(m['region'], 0) > self.now and d < 240:
                self.run(m, -dx, -dy, min(72, d))
            elif self.sheltering(m):
                u, v = self.shelter_step(m)
                self.run(m, u-x, v-y, min(65, math.hypot(u-x, v-y)))
            elif seat is not None:
                # The temperament of each species is in temperament.py.
                return self.temperament(m, near, dt, seat)
            else:
                self.run(m, self.rng.uniform(-1, 1), self.rng.uniform(-1, 1), 12)
            m['emote'] = 0
            m.update(until=self.now+self.rng.uniform(.6, 1.4), next=self.now+self.rng.uniform(2, 4))
        self.step_wild(m, dt)
