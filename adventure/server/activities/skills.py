"""Field skills: a party partner clears small trees, cracked rocks and boulders.

场景技能：队伍里有合适的伙伴，就能在野外用居合斩砍小树、碎岩打碎裂开的岩石、怪力推开大石头。
- 障碍只挡支线（近路、藏道具的角落、稀有伙伴的栖息地），不挡主线；见 field_skills.json 与 test_skills.py。
- 砍掉、打碎的状态按玩家各自保存，过一天（游戏内 24 小时）在玩家离开那片野外后重新长出。
- 推开的大石头永久停在新位置，双人共享。
- 服务端校验招式资格和距离，客户端（web/skills.js）只负责显示。
"""
import json
import logging
import math
from pathlib import Path

from world.regions import OUTDOORS, REGION_INDEX, SITES, center, cell
from creatures.field_data import CATALOG, FORMS, POOLS
from activities.life import HOUR, ITEMS
from activities.shop import equipped, OUTFITS

DATA = json.loads((Path(__file__).resolve().parents[2]/'data/field_skills.json').read_text(encoding='utf-8'))
SKILLS = DATA['skills']
OBSTACLES = DATA['obstacles']
# 障碍 id 只追加、不复用（存档按 id 记砍过的树、开过的宝箱）。id 递增、不重复，但允许空号：
# 各章并行开发时按章节分段（第四章 37–39，第五章 40–42），哪章先合并都不会让旧存档对错障碍。
assert all(a['id'] < b['id'] for a, b in zip(OBSTACLES, OBSTACLES[1:])) and OBSTACLES[0]['id'] == 0
BY_ID = {o['id']: o for o in OBSTACLES}


class _Ids:
    """读档用的「是不是现有障碍 id」：坏值（列表、布尔、字符串）一律不算，也不抛错。"""
    def __contains__(self, k):
        return type(k) is int and k in BY_ID
# 障碍所在区域：可以写区域 ID（如 "mist_pines"），也可以写野外下标（野外下标只追加，不会变）。
# 运行时统一换成下标。
for _o in OBSTACLES:
    if isinstance(_o['z'], str):
        _o['z'] = REGION_INDEX[_o['z']]
    assert 0 <= _o['z'] < OUTDOORS, _o
# 一天 = 24 个游戏小时（life.HOUR 秒一小时）。用单调的 now 计时，休息改钟点不会让树倒着长。
DAY = 24*HOUR*DATA['regrow_days']
# 站在障碍旁边一格（含斜角）以内才能用招式。
REACH = DATA['reach']
BY_ZONE = [[o for o in OBSTACLES if o['z'] == z] for z in range(OUTDOORS)]
VERBS = {'cut': '砍倒了小树', 'smash': '打碎了岩石', 'strength': '推开了大石头'}
CUES = {'cut': '居合斩', 'smash': '碎岩', 'strength': '怪力'}
ITEM_NAMES = {k: v[0] for k, v in ITEMS.items()}
ITEM_NAMES['coins'] = '金币'


def _cells():
    out = [set() for _ in range(OUTDOORS)]
    for o in OBSTACLES:
        out[o['z']].add((o['x'], o['y']))
        if 'to' in o:
            out[o['z']].add(tuple(o['to']))
    return out


# 野生伙伴不在障碍格（和大石头推过去的位置）上出生，免得一出生就卡在石头里。
for _z, _cs in enumerate(_cells()):
    SITES[_z][:] = [s for s in SITES[_z] if cell(s) not in _cs]


def types(form):
    entry = CATALOG.get(form)
    return {entry[0], entry[6]} - {''} if entry else set()


def able(form, kind):
    """Whether this form can use the field skill: by type, or by the species whitelist."""
    rule = SKILLS[kind]
    return bool(types(form) & set(rule['types'])) or form in rule['species']


def qualified(book, party, kind):
    """The first party member, in party order, that can use the skill."""
    for n in party:
        if 0 <= n < len(book):
            form = book[n].get('form', book[n]['key'])
            if able(form, kind):
                return form
    return None


class FieldSkills:
    """Mixed into wild.Field. Every public entry point swallows its own errors: tick/act must not raise."""

    def init_skills(self):
        self.cleared = [{}, {}]    # 每位玩家：障碍 id -> 清掉的时刻（self.now）
        self.pushed = {}           # 双人共享：大石头 id -> 新位置 (x, y)
        self.caches = [{}, {}]     # 每位玩家：角落道具的障碍 id -> 捡到的时刻
        self.habitats = {}         # 栖息地障碍 id -> 上次招来稀有伙伴的时刻
        self.skill_events = [None, None]

    # ---- 状态 ----
    def skill_seat(self, i):
        # 单人时 AI 同伴跟着主角走，用主角的砍树记录，免得被挡在树后面。
        return 0 if self.solo else i

    def boulder(self, o):
        return tuple(self.pushed.get(o['id'], (o['x'], o['y'])))

    def under_boulder(self, i, o):
        """大石头原来压着的那一格有这位玩家还没拿过的道具（每人一份，只能拿一次）。"""
        return o['kind'] == 'strength' and 'reward' in o and o['id'] not in self.caches[i]

    def is_open(self, i, o):
        if o['kind'] == 'strength':
            return o['id'] in self.pushed
        return o['id'] in self.cleared[self.skill_seat(i)]

    def walls(self, i, z):
        """Obstacle cells that block player i in region z (for clear/visible/route)."""
        if not 0 <= z < OUTDOORS or not BY_ZONE[z]:
            return ()
        done = self.cleared[self.skill_seat(i)]
        out = set()
        for o in BY_ZONE[z]:
            if o['kind'] == 'strength':
                out.add(self.boulder(o))
            elif o['id'] not in done:
                out.add((o['x'], o['y']))
        return out

    def wild_walls(self, z):
        """野生伙伴：小树、裂岩的原位（砍掉后留下树桩和碎石）和大石头当前位置都过不去。"""
        if not 0 <= z < OUTDOORS or not BY_ZONE[z]:
            return ()
        return {self.boulder(o) if o['kind'] == 'strength' else (o['x'], o['y']) for o in BY_ZONE[z]}

    # ---- 使用招式 ----
    def skill_target(self, i, oid):
        """interact({skill: id})：走到障碍旁边那一格，到了再用招式。返回 (dest, target) 或 None。"""
        if type(oid) is not int or oid not in BY_ID:
            return None
        o = BY_ID[oid]
        p = self.players[i]
        z = p['region']
        if o['z'] != z or self.is_open(i, o):
            return None
        from world.regions import clear, neighbours
        x, y = self.boulder(o)
        if math.dist(p['pos'], center(x, y)) > 530:
            return None
        walls = self.walls(i, z)
        # 推石头要站在推的反方向：不能站到石头要去的那一格。
        landing = tuple(o.get('to') or ())
        choices = [center(*q) for q in neighbours(x, y) if q != landing and clear(center(*q), z, walls)]
        if not choices:
            return None
        dest = min(choices, key=lambda q: math.dist(p['pos'], q))
        return dest, ('skill', oid)

    def use_skill(self, i, oid):
        try:
            return self._use_skill(i, oid)
        except Exception:
            logging.exception('Field skill failed')

    def skill_user(self,i,kind):
        return qualified(self.books[i],self.party[i],kind) or (
            'silver_sword' if kind=='cut' and equipped(self,i,'cut') else None)

    def _use_skill(self, i, oid):
        if type(oid) is not int or oid not in BY_ID:
            return
        if self.fights[i] or self.results[i]:
            return
        o = BY_ID[oid]
        p = self.players[i]
        if p['region'] != o['z'] or p.get('battling') or self.is_open(i, o):
            return
        x, y = self.boulder(o)
        u, v = center(x, y)
        if math.dist(p['pos'], (u, v)) > REACH:
            return self.notice(i, '再靠近一点。')
        kind = o['kind']
        rule = SKILLS[kind]
        form = self.skill_user(i,kind)
        if not form:
            self.notice(i, rule['hint'])
            # 手记里只留一次提示，免得反复点刷屏。
            key = 'skilltip:'+kind
            if key not in self.seen[i]:
                self.seen[i][key] = 1
                self.record(i, rule['tip'])
            return
        if kind == 'strength':
            tx, ty = o['to']
            spot = center(tx, ty)
            if any(q['region'] == o['z'] and math.dist(q['pos'], spot) < 18 for q in self.players):
                return self.notice(i, '石头那边有人，先让一让。')
            if any(m['region'] == o['z'] and math.dist(m['pos'], spot) < 18 for m in self.wild.values()):
                return self.notice(i, '石头那边有野生伙伴，等它走开。')
        self.stop(i)
        from field.wild import direction
        p['face'] = direction(u-p['pos'][0], v-p['pos'][1])
        name = OUTFITS[form][0] if form in OUTFITS else FORMS.get(form, form)
        if kind == 'strength':
            self.pushed[oid] = (tx, ty)
            if not self.solo:
                self.notice(1-i, '好友推开了'+('这里的' if self.players[1-i]['region'] == o['z'] else '')+'一块大石头。')
            self.record(i, name+'用怪力推开了'+self.zone_name(o['z'])+'的大石头。')
        else:
            self.cleared[self.skill_seat(i)][oid] = self.now
        self.skill_events[i] = [self.now, oid, kind, form, x, y, *(o.get('to') or (x, y))]
        self.notice(i, '用'+name+'砍开了小树！' if form=='silver_sword' else name+'用'+rule['move']+VERBS[kind]+'！'
                    + ('下面好像压着什么东西。' if self.under_boulder(i, o) else ''))
        if o['purpose'] == 'habitat':
            self.call_habitat(o)

    def pocket_home(self, z, home):
        """野生伙伴的出生点落在障碍格或栖息地里：这类不再原地补位（旧存档里可能有）。"""
        if not 0 <= z < OUTDOORS:
            return False
        c = cell(home)
        return any(c in ((o['x'], o['y']), tuple(o.get('to') or ()), tuple(o.get('inside') or ())) for o in BY_ZONE[z])

    def unstick(self):
        """读档时：旧存档的人可能正站在现在的障碍格上，或被关在障碍后面的角落里，挪到本区路牌旁。"""
        from world.regions import clear, route, sign_landing, LAKE_ISLAND, Z
        for i, p in enumerate(self.players):
            z = p['region']
            if not 0 <= z < OUTDOORS or not BY_ZONE[z]:
                continue
            if self.sea_safe(i):
                continue
            walls = self.walls(i, z)
            dest = center(*sign_landing(z))
            if z == Z('starfall_lake') and 'lake_lapras' in self.flags:
                island = center(*LAKE_ISLAND)
                if cell(p['pos']) not in walls and route(p['pos'], island, z, travel=True, blocked=walls):
                    # The island is deliberately disconnected from the road network.
                    continue
            stuck = not clear(p['pos'], z, walls) or (math.dist(p['pos'], dest) > 24 and
                                                not route(p['pos'], dest, z, travel=True, blocked=walls))
            if stuck:
                p['pos'] = list(dest)
                self.paths[i] = []

    def zone_name(self, z):
        from world.regions import NAMES
        return NAMES[z]

    def call_habitat(self, o):
        """栖息地打开时，里面来了一只稀有一点的伙伴。一天最多一次，上一只还在就不再来。"""
        oid = o['id']
        if self.now - self.habitats.get(oid, -DAY) < DAY:
            return
        x, y = o['inside']
        home = center(x, y)
        # 只认栖息地自己叫来的那一只（带 habitat 标记）；它走了不补位（见 wild.requeue），下次开门再叫。
        if any(m.get('habitat') == oid for m in self.wild.values()):
            return
        self.habitats[oid] = self.now
        key = self.rng.choice(POOLS[o['z']][4:6])
        m = self.spawn(o['z'], home, key)
        if isinstance(m, dict):
            m['habitat'] = oid

    # ---- 每帧 ----
    def tick_skills(self):
        try:
            self._tick_skills()
        except Exception:
            logging.exception('Field skill tick failed')

    def _tick_skills(self):
        here = {p['region'] for p in self.players}
        for seat in (0, 1):
            done = self.cleared[seat]
            if done:
                # 离开那片野外以后才重新长出来，免得把人关在角落里。
                zones = here if self.solo else {self.players[seat]['region']}
                for oid in [k for k, t in done.items() if self.now-t >= DAY and BY_ID[k]['z'] not in zones]:
                    del done[oid]
            # 角落里的道具每人只能拿一次，不会每天刷新（免得反复刷金币和球）。
        for i, p in enumerate(self.players):
            if self.solo and i:
                continue
            z = p['region']
            if not 0 <= z < OUTDOORS or self.fights[i]:
                continue
            for o in BY_ZONE[z]:
                if 'reward' not in o or o['id'] in self.caches[i]:
                    continue
                if cell(p['pos']) == tuple(o['inside']):
                    self.caches[i][o['id']] = self.now
                    self.give_cache(i, o['reward'], '大石头下面' if o['kind'] == 'strength' else '角落里')

    def give_cache(self, i, reward, where='角落里'):
        item, qty = reward
        if item == 'balls' and self.ch4_gain_balls(i, qty):
            from stories.chapter4 import HELD_GAIN
            return self.notice(i, '在'+where+'找到了精灵球 ×'+str(qty)+'！'+HELD_GAIN.format(n=qty))
        self.notice(i, '在'+where+'找到了'+self.stow(i, item, qty)+'！')

    def stow(self, i, item, qty):
        """把道具放进背包，放不下的每件换成 5 金币（至少 10）。返回实际拿到的「名字 ×数量」。"""
        if item == 'coins':
            self.life.coins[i] += qty
        else:
            bag, limit = self.life.bags[i], ITEMS[item][1]
            have = bag.get(item, 0)     # 商店道具没拿过时背包里没有这一栏
            fits = max(0, min(qty, limit-have))
            if fits < qty:
                coins = max(10, 5*(qty-fits))
                self.life.coins[i] += coins
                if not fits:
                    return ITEM_NAMES['coins']+' ×'+str(coins)
                bag[item] = have+fits
                return f'{ITEM_NAMES[item]} ×{fits}（装不下的换成 {coins} 金币）'
            bag[item] = have+qty
        return ITEM_NAMES[item]+' ×'+str(qty)

    # ---- 给客户端 ----
    def skills_view(self, i):
        try:
            return self._skills_view(i)
        except Exception:
            logging.exception('Field skill view failed')
            return dict(obstacles=[], skillEvents=[None, None])

    def _skills_view(self, i):
        z = self.players[i]['region']
        if not 0 <= z < OUTDOORS:
            return dict(obstacles=[], skillEvents=[None, None])
        out = []
        for o in BY_ZONE[z]:
            kind = o['kind']
            x, y = self.boulder(o)
            opened = self.is_open(i, o)
            form = None if opened else self.skill_user(i,kind)
            out.append(dict(id=o['id'], kind=kind, x=x, y=y, open=opened,
                            who=OUTFITS[form][0] if form in OUTFITS else FORMS.get(form, form) if form else '', move=SKILLS[kind]['move'],
                            hint=SKILLS[kind]['hint'],
                            # 角落里放的是球时告诉客户端是哪种，画成看得见的球。
                            ball=next((r for r in o.get('reward', [])[:1] if r.startswith('ball')), None),
                            # 压在大石头下面的道具，推开以后才看得见。
                            cache=o['inside'] if 'reward' in o and o['id'] not in self.caches[i]
                            and (opened or kind != 'strength') else None))
        events = [e if e and self.now-e[0] < 1.4 and BY_ID[e[1]]['z'] == z else None
                  for e in self.skill_events]
        return dict(obstacles=out, skillEvents=events)

    # ---- 存档 ----
    def skill_state(self):
        return dict(cleared=[sorted([k, t] for k, t in d.items()) for d in self.cleared],
                    pushed=sorted([k, list(v)] for k, v in self.pushed.items()),
                    caches=[sorted([k, t] for k, t in d.items()) for d in self.caches],
                    habitats=sorted([k, t] for k, t in self.habitats.items()))

    def load_skills(self, v):
        """旧存档没有这一段：保持 init_skills 的默认值（障碍都在原位）。"""
        self.init_skills()
        if not isinstance(v, dict):
            return
        try:
            self._load_skills(v)
        except (TypeError, ValueError, KeyError, IndexError):
            logging.exception('Bad field skill save data; obstacles reset')
            self.init_skills()

    def _load_skills(self, v):
        valid = _Ids()
        self.cleared = [{k: t for k, t in d if k in valid} for d in (v.get('cleared') or [[], []])[:2]]
        self.caches = [{k: t for k, t in d if k in valid} for d in (v.get('caches') or [[], []])[:2]]
        while len(self.cleared) < 2: self.cleared.append({})
        while len(self.caches) < 2: self.caches.append({})
        self.pushed = {k: tuple(xy) for k, xy in v.get('pushed') or []
                       if k in valid and BY_ID[k]['kind'] == 'strength'}
        self.habitats = {k: t for k, t in v.get('habitats') or [] if k in valid}
