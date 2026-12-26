"""Walking up to something and using it: doors, people, furniture, water, trees and rocks."""
import math

from activities import casting
from activities.life import GOODS, PASSAGES, PIERS
from creatures.field_data import FORMS
from field.movement import direction
from field.together import WAITING_KINDS
from i18n import say
from stories.registry import hooks
from world.regions import (FURNITURE, GATES, HEIGHT, MAPS, OUTDOORS, REGION_IDS, ROOMS, TILE, WIDTH,
                           ZONES, Z, center, clear, counter_cell, keeper_cell, neighbours, route,
                           visible)
from world.rooms import words

# Evidence in two halves, one for each trainer, by room id.
CLUE_HALVES = {
    'room.lighthouse': ('合照里的救援船，船头有一道白漆。', '灯塔值班表上，最后一班没有签退。'),
    'room.wreck_hold': ('船头的白漆下刻着救援队的编号。', '航海钟停在六点十分，和灯塔的日志一致。'),
    'room.photo_studio': ('底片上还有一只年迈的伙伴。', '相机背面写着「电龙」。'),
}


class Interactions:
    """Mixed into Field."""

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
                self.play_use(i, target[1])
                x, y = self.play_part(i, target[1])
                return self.make_room(i, [x, y-TILE])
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
            dest = self.own_place(i, [center(x, y)], [center(x, y+1)])
            target = ('inspect', z)
        elif value == 'counter' and z-OUTDOORS in GOODS:
            dest = self.own_place(i, [center(*keeper_cell(z))], [center(*counter_cell(z))])
            target = ('counter', z-OUTDOORS)
        elif isinstance(value, dict) and type(value.get('talk')) is int:
            n = value['talk']
            if not 0 <= n < len(self.life.residents):
                return
            r, x, y = self.life.post(n)
            if r != z:
                return
            # Someone behind a counter is spoken to across it.
            choices = ([center(*self.life.desk(n))] if self.life.serving(n) else
                       [center(*pt) for pt in neighbours(x, y) if clear(center(*pt), z, walls)])
            if not choices:
                return
            dest = self.own_place(i, [self.life.residents[n].pos], choices)
            target = ('talk', n)
        elif isinstance(value, dict) and type(value.get('prop')) is int:
            n = value['prop']
            if z < OUTDOORS or not 0 <= n < len(FURNITURE[z-OUTDOORS]):
                return
            name, x, y, w, h, note = FURNITURE[z-OUTDOORS][n]
            note = words(REGION_IDS[z], n, note, self.sky, self.life.night(self.now))
            choices = [center(*pt) for a in range(x, x+w) for b in range(y, y+h)
                       for pt in neighbours(a, b) if clear(center(*pt), z, walls)]
            if not choices:
                return  # somebody stands on the only place
            things = [center(a, b) for a in range(x, x+w) for b in range(y, y+h)]
            dest = self.own_place(i, things, choices)
            target = ('prop', (n, name+' · '+note))
        elif value == 'cast':
            # The button to fish: from where one stands, or not at all.
            spot = casting.landing(self, i)
            if spot:
                self.stop(i)
                self.throw_line(i, z, *spot)
            return
        elif value == 'pier' and z in PIERS:
            x, y = PIERS[z]
            dest = self.own_place(i, [center(x, y)], [center(x, y-1)])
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
            hidden = any((z, x, y) in ends for _, *ends, _ in PASSAGES)
            if kind not in 'TR~' and not hidden or math.dist(p['pos'], center(x, y)) > 530:
                return
            choices = [center(*pt) for pt in neighbours(x, y) if clear(center(*pt), z, walls)]
            if not choices:
                return self.notice(i, '从边上靠近试试')
            dest = self.own_place(i, [center(x, y)], choices)
            target = (kind, (z, x, y))
        else:
            return
        self.stop(i)
        self.paths[i] = route(p['pos'], dest, z, travel=True, blocked=walls)
        if self.paths[i]:
            self.errand[i] = (self.interact, value)
            self.walk_to[i] = (dest, target)

    def throw_line(self, i, z, x, y):
        p, (u, v) = self.players[i], center(x, y)
        p['face'] = direction(u-p['pos'][0], v-p['pos'][1])
        self.life.cast(self, i, z, x, y)

    def find_clue(self, i, room, note, clue):
        """Two trainers each hold half of the evidence, and one of them finds it for both. In the
        same room they tell each other; a friend elsewhere gets their half on its own. Alone, you
        read both halves.
        """
        # The key holds the stable room id; saves.py migrates older numeric keys such as
        # evidence:16.
        known = 'evidence:'+room
        beside = self.witnesses(i)
        new = [seat for seat in beside if seat == i or known not in self.seen[seat]]
        for seat in self.team(i):
            if seat != i and known in self.seen[seat]:
                continue
            half = '\n'.join(clue) if self.solo else clue[seat]
            self.seen[seat][known] = half
            self.record(seat, half)
            if seat not in beside:
                self.big(seat, half)
        rows = (tuple(('旁白', half) for half in clue) if self.solo
                else tuple(('AB'[seat], clue[seat]) for seat in beside))
        for seat in new:
            self.tell(seat, (('旁白', note), *rows), '旁白', both=False)
        self.want_save = True

    def arrive(self, i):
        p = self.players[i]
        dest, (kind, obj) = self.walk_to[i]
        self.stop(i)
        if math.dist(p['pos'], dest) > 2:
            return
        self.by_hand = True  # it was pressed before the way there
        try:
            return self.arrive_at(i, kind, obj, dest)
        finally:
            self.by_hand = False

    def arrive_at(self, i, kind, obj, dest):
        p = self.players[i]
        if kind != 'gate':
            self.end_way(i)  # they are there; a door is on the way
        if kind in WAITING_KINDS and self.mate_fights(i):
            return self.think_of_friend(i)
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
            # Counters face north. The harbour ones have no resident in the room, so the position
            # cannot come from a resident number.
            _, x, y = (obj+OUTDOORS, *self.life.desk(obj)) if kind == 'counter' else self.life.post(obj)
            p['face'] = 4 if kind == 'counter' else direction(x*TILE+12-dest[0], y*TILE+12-dest[1])
            return self.life.speak(self, i, obj, kind == 'counter')
        if kind == 'prop':
            n, text = obj
            if 'room' in MAPS[p['region']]:
                self.life.touch(p['region'], n, self.now)
            return self.share(i, text)
        if kind == 'inspect':
            self.find(i, obj)
            p['face'] = 4
            if any(search(self, i, obj) for search in hooks('search')):
                return
            note = ROOMS[obj-OUTDOORS][6]
            clue = CLUE_HALVES.get(REGION_IDS[obj])
            if clue:
                return self.find_clue(i, REGION_IDS[obj], note, clue)
            return self.share(i, note)
        z, x, y = obj
        u, v = center(x, y)
        p['face'] = direction(u-dest[0], v-dest[1])
        if self.life.passage(self, i, obj):
            return
        if kind == '~' and not ZONES[z].get('lava'):
            spot = casting.landing(self, i, (x, y))
            return self.throw_line(i, z, *spot) if spot else self.notice(i, '从边上靠近试试')
        self.shakes[obj] = self.now
        if self.harvest.get(obj, 0) > self.now:
            return self.notice(i, '刚刚找过了')
        self.harvest[obj] = self.now+45
        # Shaking a tree, turning a stone or splashing startles one nearby wild partner, which
        # walks towards you.
        nearby = [m for m in self.local[z].values() if m['down'] <= self.now and
                  math.dist(m['pos'], dest) < 285 and visible(m['pos'], dest, z)]
        if not nearby:
            return self.share(i, {'T': '树叶沙沙响，什么也没掉下来。',
                                  'R': '石头下有一道浅浅的爪印。'}.get(kind, '水下闪过一道银光。'))
        m = min(nearby, key=lambda m: math.dist(m['pos'], dest))
        a, b = m['pos']
        self.run(m, dest[0]-a, dest[1]-b, 68)
        m.update(until=self.now+max(0, math.dist(m['pos'], dest)-28)/68, next=self.now+5)
        self.share(i, say('{mon}听到了动静！', mon=FORMS[m['key']]))
