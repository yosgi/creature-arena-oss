"""What a rider meets at sea: finds, islets, and wild partners swimming beside the mount."""
import math

from activities.casting import hidden
from activities.fishing import HOOK_STAY
from activities.mount_rules import ELBOW, LIFE_COUNT, RIDES, SHORE, facing, roomy
from i18n import say
from world import seas
from world.regions import MAPS, TILE, Z, cell, center

_field = {}
_dry = {}


def called(m):
    """Whether somebody brought this one here, by a habitat or the moonlight scent: it stays, also in the water."""
    return bool(m.get('lured')) or m.get('habitat') is not None


class SeaLife:
    """Mixed into Mounts."""

    def fish_spot(self, r):
        """Where to cast from the mount: straight ahead, or the nearest direction with water."""
        x, y = cell(r['at'])
        rows = MAPS[r['z']]['rows']
        for turn in (0, 1, -1, 2, -2, 3, -3, 4):
            a = r['a']+turn*math.pi/4
            for far in (3, 2):
                u, v = x+round(math.cos(a)*far), y+round(math.sin(a)*far)
                if 0 <= v < len(rows) and 0 <= u < len(rows[0]) and rows[v][u] == '~' and not hidden(r['z'], r['at'], u, v):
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
        for j in self.team(i)[1:]:
            # It is gone from the water for both, so the friend gets the same.
            if 'sea:'+f['id'] not in self.seen[j]:
                self.seen[j]['sea:'+f['id']] = '找到了'
                if f['page']:
                    self.keep(j, 'sea_'+f['id'], f['page'], f['text'])
                self.share_cache(j, (f['item'], f['count']))
        left = max(0, bag.get(f['item'], 0)+f['count']-cap)
        bag[f['item']] = min(cap, bag.get(f['item'], 0)+f['count'])
        got = f['count']-left
        text = say('{item} +{qty}', item=name, qty=got) if got else ''
        if left:
            # What does not fit into the bag becomes coins, as with fishing.
            self.life.coins[i] += left*3
            text = (say('{item} +{qty}，装不下的换成金币 +{coins}', item=name, qty=got, coins=left*3)
                    if got else say('装不下的换成金币 +{coins}', coins=left*3))
        self.life.hauls_serial += 1
        self.life.hauls[i] = [self.life.hauls_serial, self.now, 'found', f['item'], f['count'], text]
        if f['page']:
            self.keep(i, 'sea_'+f['id'], f['page'], f['text'])
        self.record(i, f['page'] or say('在水上找到了{name}', name=name))
        self.notice(i, f['text'])
        self.want_save = True

    def tick_islets(self):
        """Someone on an islet no longer has a partner to ride: take them back to the shore."""
        for i, p in enumerate(self.players):
            if p.get('ride') or p['region'] not in SHORE or self.solo and i or self.mount_busy(i):
                continue
            spot = cell(p['pos'])
            shore = SHORE[p['region']]
            wet = (spot not in shore['isle']
                   and MAPS[p['region']]['rows'][spot[1]][spot[0]] == '~')
            apart = spot in shore['isle'] or spot in shore['story'] and self.lake_island_open()
            if (wet or apart and not self.mount_ready(i)
                and self.join_offer(i) is None and not self.mate_afloat(i)):
                self.mount_drop(i, '' if wet else '能下水的伙伴不在队伍里。路过的渔船把你捎回了岸边。', True)
                if self.solo:
                    self.players[1].pop('ride', None)
                    self.players[1]['pos'] = self.companion_landing(p['pos'], p['region'], 1)

    def mate_afloat(self, i):
        """The friend is riding Lapras nearby, or landed here as well and can call it again, so
        wait to be picked up.
        """
        p, q = self.players[i], self.players[1-i]
        r = q.get('ride')
        if (not self.solo and not r and not self.offline[1-i] and q['region'] == p['region']
            and math.dist(p['pos'], q['pos']) < 9*TILE and self.mount_ready(1-i, False)):
            return cell(q['pos']) not in self.dry_land(1-i, q['region'])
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
                        if m['down'] <= self.now and not called(m):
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

    def sea_awaits(self, rid, key):
        """Whether the story keeps this species out of this sea for now."""
        return (rid, key) in seas.AWAITED and not getattr(self, seas.AWAITED[rid, key])()

    def into_the_water(self, m):
        """Move a partner that only swims from the land to the nearest free water of its map. False when there is
        no such place, or when the story keeps it out."""
        z = m['region']
        rid = seas.sea(z)
        if rid is None or self.sea_awaits(rid, m['key']):
            return False
        others = [q['pos'] for q in self.local[z].values() if q.get('water')]
        free = [p for p in map(seas.node_pos, sorted(seas.nodes(z)))
                if roomy(z, p) and all(math.dist(p, q) >= 90 for q in others)]
        if not free:
            return False
        at = min(free, key=lambda p: math.dist(p, m['pos']))
        manner = next((row[6] for row in seas.LIFE[rid] if row[0] == m['key']), 'drift')
        m.update(pos=at, home=list(at), water=True, manner=manner, hour='any', wind=6, velocity=(0, 0))
        return True

    def sea_spawn(self, z, riders, first=False):
        night = self.life.night(self.now)
        rid = seas.sea(z)
        rows = [r for r in seas.LIFE[rid] if (r[4] == 'any' or (r[4] == 'night') == night)
                and not self.sea_awaits(rid, r[0])]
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
        spots = [s for s in spots if seas.clear_water(z, s)] or spots
        spot = max(spots, key=lambda s: (abs(s[0]-p['pos'][0]), s[1])) if spots else list(p['pos'])
        m = self.spawn(z, spot, key)
        m.update(key=key, level=level, rank=rank, hooked=self.now+HOOK_STAY, owner=i,
                 velocity=(0, 0), water=True, manner='drift', hour='any', wind=0, until=0,
                 next=self.now+HOOK_STAY,
                 face=facing(math.atan2(p['pos'][1]-spot[1], p['pos'][0]-spot[0])))
        self.hooked.add(m['id'])
        return m
