"""Field skills: a party partner clears small trees, cracked rocks and boulders.
- Obstacles only block side paths (shortcuts, corners with items, habitats of rare partners),
never the main road; see field_skills.json and test_skills.py.
- Obstacles belong to the map: what one player clears is cleared for both. Trees and rocks grow
back after a game day once nobody is in the zone; a pushed boulder stays in its new place.
- An item in a corner is found once, and both players receive one.
- The server checks skill and distance; web/skills.js only shows the result.
"""
import json
import logging
import math
from pathlib import Path

from activities.life import HOUR, ITEMS
from activities.shop import equipped, OUTFITS
from creatures.field_data import CATALOG, FORMS, POOLS, on_land
from field.movement import direction
from field.placing import length, way_to
from i18n import say
from world.regions import OUTDOORS, REGION_INDEX, SITES, center, cell
from world.seas import SWIMMERS

DATA = json.loads(
    (Path(__file__).resolve().parents[2]/'data/field_skills.json').read_text(encoding='utf-8'))
SKILLS = DATA['skills']
OBSTACLES = DATA['obstacles']
# Saves refer to obstacle ids, so only append them and never reuse one. They increase but may have
# gaps, since chapters reserve their own ranges.
assert all(a['id'] < b['id'] for a, b in zip(OBSTACLES, OBSTACLES[1:])) and OBSTACLES[0]['id'] == 0
BY_ID = {o['id']: o for o in OBSTACLES}


class _Ids:
    """Whether a loaded value is an existing obstacle id. Lists, booleans and strings are simply
    not, without raising.
    """

    def __contains__(self, k):
        return type(k) is int and k in BY_ID


# The zone of an obstacle may be a zone id ("mist_pines") or an outdoor index; convert it to the
# index.
for _o in OBSTACLES:
    if isinstance(_o['z'], str):
        _o['z'] = REGION_INDEX[_o['z']]
    assert 0 <= _o['z'] < OUTDOORS, _o
# One day is 24 game hours of life.HOUR seconds. It uses the monotonic clock, so sleeping does not
# regrow trees.
DAY = 24*HOUR*DATA['regrow_days']
# The skill works from the cells next to the obstacle, diagonals included.
REACH = DATA['reach']
ROUND = 240  # pixels of a way round to the other side of a hedge that still count as walking up to it
BY_ZONE = [[o for o in OBSTACLES if o['z'] == z] for z in range(OUTDOORS)]
DONE_TEXT = {'cut': '{name}用居合斩砍倒了小树！', 'smash': '{name}用碎岩打碎了岩石！',
             'strength': '{name}用怪力推开了大石头！'}
# The same with a boulder that is something else on its map: `thing` of the obstacle.
PUSHED_TEXT = '{name}用怪力推开了{thing}！'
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


# Wild partners do not spawn on obstacles or where a boulder can be pushed, or they would be
# stuck.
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
    """Mixed into Field. Every public entry point swallows its own errors: tick and act must not
    raise.
    """

    def init_skills(self):
        self.cleared = {}  # obstacle id -> time it was cleared (self.now)
        self.pushed = {}  # shared: boulder id -> new position (x, y)
        self.caches = {}  # obstacle id of a corner item -> time it was taken
        self.habitats = {}  # habitat obstacle id -> last time it brought a rare partner
        self.skill_events = [None, None]

    def boulder(self, o):
        return tuple(self.pushed.get(o['id'], (o['x'], o['y'])))

    def under_boulder(self, o):
        """Whether the cell the boulder used to cover still has its item."""
        return o['kind'] == 'strength' and 'reward' in o and o['id'] not in self.caches

    def is_open(self, o):
        if o['kind'] == 'strength':
            return o['id'] in self.pushed
        return o['id'] in self.cleared

    def walls(self, i, z):
        """Obstacle cells that block players in region z (for clear/visible/route)."""
        if not 0 <= z < OUTDOORS or not BY_ZONE[z]:
            return ()
        out = set()
        for o in BY_ZONE[z]:
            if o['kind'] == 'strength':
                out.add(self.boulder(o))
            elif o['id'] not in self.cleared:
                out.add((o['x'], o['y']))
        return out

    def wild_walls(self, z):
        """Blocked for wild partners: trees and cracked rocks at their original place (stumps and
        rubble remain) and boulders where they are now.
        """
        if not 0 <= z < OUTDOORS or not BY_ZONE[z]:
            return ()
        return {self.boulder(o) if o['kind'] == 'strength' else (o['x'], o['y'])
                for o in BY_ZONE[z]}

    def skill_target(self, i, oid):
        """interact({skill: id}): the cell beside the obstacle to walk to before using the skill.
        Return (dest, target) or None.
        """
        if type(oid) is not int or oid not in BY_ID:
            return None
        o = BY_ID[oid]
        p = self.players[i]
        z = p['region']
        if o['z'] != z or self.is_open(o):
            return None
        from world.regions import clear, neighbours
        x, y = self.boulder(o)
        if math.dist(p['pos'], center(x, y)) > 530:
            return None
        walls = self.walls(i, z)
        # A boulder is pushed from the opposite side, so never stand on the cell it moves to.
        landing = tuple(o.get('to') or ())
        choices = [center(*q) for q in neighbours(x, y) if q != landing
                   and clear(center(*q), z, walls)]
        # Only from where one can walk to, without a long way round: through a hedge nobody cuts anything.
        ways = {tuple(q): way_to(p['pos'], q, z, walls) for q in choices}
        choices = [q for q in choices if q == p['pos'] or ways[tuple(q)] and length(p['pos'], ways[tuple(q)]) < math.dist(p['pos'], q)+ROUND]
        if not choices:
            self.notice(i, '从这边够不着，绕过去再试试。')
            return None
        never = [landing] if landing else ()
        return self.own_place(i, [center(x, y)], choices, reach=REACH-4, never=never), ('skill', oid)

    def use_skill(self, i, oid):
        try:
            return self._use_skill(i, oid)
        except Exception:
            logging.exception('Field skill failed')

    def skill_user(self, i, kind):
        return qualified(self.books[i], self.party[i], kind) or (
            'silver_sword' if kind == 'cut' and equipped(self, i, 'cut') else None)

    def _use_skill(self, i, oid):
        if type(oid) is not int or oid not in BY_ID:
            return
        if self.fights[i] or self.results[i]:
            return
        o = BY_ID[oid]
        p = self.players[i]
        if p['region'] != o['z'] or p.get('battling') or self.is_open(o):
            return
        x, y = self.boulder(o)
        u, v = center(x, y)
        if math.dist(p['pos'], (u, v)) > REACH:
            return self.notice(i, '再靠近一点。')
        kind = o['kind']
        rule, thing = SKILLS[kind], o.get('thing')
        form = self.skill_user(i, kind)
        if not form:
            self.notice(i, rule['hint'])
            # One journal hint is enough; do not fill the journal on repeated clicks.
            key = 'skilltip:'+kind
            if key not in self.seen[i]:
                self.seen[i][key] = 1
                self.record(i, rule['tip'])
            return
        if kind == 'strength':
            tx, ty = o['to']
            spot = center(tx, ty)
            if any(q['region'] == o['z'] and math.dist(q['pos'], spot) < 18 for q in self.players):
                return self.notice(i, say('{thing}那边有人，先让一让。', thing=thing) if thing
                                   else '石头那边有人，先让一让。')
            if any(m['region'] == o['z'] and math.dist(m['pos'], spot) < 18
                   for m in self.wild.values()):
                return self.notice(i, say('{thing}那边有野生伙伴，等它走开。', thing=thing) if thing
                                   else '石头那边有野生伙伴，等它走开。')
        self.stop(i)
        p['face'] = direction(u-p['pos'][0], v-p['pos'][1])
        name = OUTFITS[form][0] if form in OUTFITS else FORMS.get(form, form)
        if kind == 'strength':
            self.pushed[oid] = (tx, ty)
            if not self.solo:
                here = self.players[1-i]['region'] == o['z']
                self.notice(1-i, say('好友推开了{thing}。', thing=thing) if thing
                            else '好友推开了这里的一块大石头。' if here else '好友推开了一块大石头。')
            place = self.zone_name(o['z'])
            self.record(i, say('{name}用怪力推开了{place}的{thing}。', name=name, place=place, thing=thing) if thing
                        else say('{name}用怪力推开了{place}的大石头。', name=name, place=place))
        else:
            self.cleared[oid] = self.now
            if not self.solo and self.players[1-i]['region'] == o['z']:
                self.notice(1-i, '好友砍开了这里的一棵小树。' if kind == 'cut' else '好友打碎了这里的一块岩石。')
        self.skill_events[i] = [self.now, oid, kind, form, x, y, *(o.get('to') or (x, y))]
        self.notice(i, say('用{name}砍开了小树！', name=name) if form == 'silver_sword'
                    else (say(PUSHED_TEXT, name=name, thing=thing) if thing else say(DONE_TEXT[kind], name=name))
                    + ('下面好像压着什么东西。' if self.under_boulder(o) else ''))
        if o['purpose'] == 'habitat':
            self.call_habitat(o)

    def pocket_home(self, z, home):
        """Whether a wild partner's home lies on an obstacle or in a habitat; such ones (possible
        in old saves) are not replaced there.
        """
        if not 0 <= z < OUTDOORS:
            return False
        c = cell(home)
        return any(c in ((o['x'], o['y']), tuple(o.get('to') or ()), tuple(o.get('inside') or ()))
                   for o in BY_ZONE[z])

    def way_out(self, i, z):
        """Cells from which this trainer can walk out: outdoors to the signpost, in rooms to a door."""
        from activities.mount_rules import flood
        from world.regions import GATES, LAKE_ISLAND, OUTDOORS, Z, clear, sign_landing
        walls = self.walls(i, z)
        exits = [sign_landing(z)] if z < OUTDOORS else [(g['x'], g['y']) for g in GATES[z]]
        if z == Z('starfall_lake') and 'lake_lapras' in self.flags:
            exits.append(LAKE_ISLAND)  # deliberately not connected with the roads
        return set().union(*(flood(z, at, walls) for at in exits if clear(center(*at), z, walls)))

    def unstick(self):
        """On loading, outdoors and in rooms: whoever is where something stands now, or cannot walk out any more, goes
        to the nearest free cell that has a way out. Never both into one cell, and nobody into a doorway.
        """
        from world.regions import GATES
        for i, p in enumerate(self.players):
            z, ride = p['region'], p.get('ride')
            on_land = ride and self.steed_kind(ride)
            if not on_land and self.sea_safe(i):
                continue
            free = self.way_out(i, z)-self.people_cells(z)  # walls let one out of a cell somebody came into
            if not free or cell(p['pos']) in free:
                continue
            friend = self.players[1-i]
            taken = {(g['x'], g['y']) for g in GATES[z]}
            if friend['region'] == z:
                taken.add(cell(friend['pos']))
            p['pos'] = list(min((center(*q) for q in sorted(free-taken) or sorted(free)), key=lambda q: math.dist(q, p['pos'])))
            p['moving'] = False
            self.paths[i] = []
            if on_land:
                p.pop('ride')

    def zone_name(self, z):
        from world.regions import NAMES
        return NAMES[z]

    def call_habitat(self, o):
        """An opened habitat brings one rarer partner, at most once a day and never while the last
        one is still there.
        """
        oid = o['id']
        if self.now - self.habitats.get(oid, -DAY) < DAY:
            return
        x, y = o['inside']
        home = center(x, y)
        # Only the one this habitat called counts (marked with habitat). It is not replaced when
        # it leaves.
        if any(m.get('habitat') == oid for m in self.wild.values()):
            return
        self.habitats[oid] = self.now
        rare = POOLS[o['z']][4:6]
        key = self.rng.choice([k for k in rare if k not in SWIMMERS] or on_land(o['z'])[0][-2:])
        m = self.spawn(o['z'], home, key)
        if isinstance(m, dict):
            m['habitat'] = oid

    def tick_skills(self):
        try:
            self._tick_skills()
        except Exception:
            logging.exception('Field skill tick failed')

    def _tick_skills(self):
        here = {p['region'] for p in self.players}
        # Grow back only after everyone has left the zone, so that nobody gets locked into a corner.
        for oid in [k for k, t in self.cleared.items() if self.now-t >= DAY
                    and BY_ID[k]['z'] not in here]:
            del self.cleared[oid]
        # A corner item can be taken once and never comes back.
        for i, p in enumerate(self.players):
            if self.solo and i:
                continue
            z = p['region']
            if not 0 <= z < OUTDOORS or self.fights[i]:
                continue
            for o in BY_ZONE[z]:
                if 'reward' not in o or o['id'] in self.caches:
                    continue
                if cell(p['pos']) == tuple(o['inside']):
                    self.caches[o['id']] = self.now
                    self.give_cache(i, o['reward'], '角落里' if o['kind'] != 'strength' else
                                    say('{thing}下面', thing=o['thing']) if 'thing' in o else '大石头下面')
                    for j in self.team(i)[1:]:
                        self.share_cache(j, o['reward'])

    def give_cache(self, i, reward, where='角落里'):
        item, qty = reward
        if item == 'balls' and self.ch4_gain_balls(i, qty):
            from stories.chapter4 import HELD_GAIN
            return self.big(i, say('在{where}找到了精灵球 ×{qty}！', where=where, qty=qty)
                               + say(HELD_GAIN, n=qty))
        self.big(i, say('在{where}找到了{item}！', where=where, item=self.stow(i, item, qty)))

    def share_cache(self, i, reward):
        """The friend found something, and there was one for this player too."""
        item, qty = reward
        if item == 'balls' and self.ch4_gain_balls(i, qty):
            from stories.chapter4 import HELD_GAIN
            return self.big(i, say('好友找到了东西，也分给你：{item}。',
                                      item=say('{item} ×{qty}', item=ITEM_NAMES[item], qty=qty))
                               + say(HELD_GAIN, n=qty))
        self.big(i, say('好友找到了东西，也分给你：{item}。', item=self.stow(i, item, qty)))

    def stow(self, i, item, qty):
        """Put items into the bag; each one that does not fit becomes 5 coins (at least 10 in
        total). Return "name xcount" of what was received.
        """
        if item == 'coins':
            self.life.coins[i] += qty
        else:
            bag, limit = self.life.bags[i], ITEMS[item][1]
            have = bag.get(item, 0)  # the bag has no entry for a shop item that was never owned
            fits = max(0, min(qty, limit-have))
            if fits < qty:
                coins = max(10, 5*(qty-fits))
                self.life.coins[i] += coins
                if not fits:
                    return say('{item} ×{qty}', item=ITEM_NAMES['coins'], qty=coins)
                bag[item] = have+fits
                return say('{item} ×{qty}（装不下的换成 {coins} 金币）', item=ITEM_NAMES[item], qty=fits,
                           coins=coins)
            bag[item] = have+qty
        return say('{item} ×{qty}', item=ITEM_NAMES[item], qty=qty)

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
            opened = self.is_open(o)
            form = None if opened else self.skill_user(i, kind)
            out.append(dict(id=o['id'], kind=kind, x=x, y=y, open=opened,
                            who=OUTFITS[form][0] if form in OUTFITS else FORMS.get(form, form)
                            if form else '', move=SKILLS[kind]['move'],
                            # For a ball in a corner, tell the client which kind, so that it draws
                            # a visible ball.
                            ball=next((r for r in o.get('reward', [])[:1] if r.startswith('ball')),
                                      None),
                            # An item under a boulder only shows once the boulder is moved.
                            cache=o['inside'] if 'reward' in o and o['id'] not in self.caches
                            and (opened or kind != 'strength') else None))
        events = [e if e and self.now-e[0] < 1.4 and BY_ID[e[1]]['z'] == z else None
                  for e in self.skill_events]
        return dict(obstacles=out, skillEvents=events)

    def skill_state(self):
        # Two equal lists: the save format still has one per player.
        return dict(cleared=[sorted([k, t] for k, t in self.cleared.items()) for _ in range(2)],
                    pushed=sorted([k, list(v)] for k, v in self.pushed.items()),
                    caches=[sorted([k, t] for k, t in self.caches.items()) for _ in range(2)],
                    habitats=sorted([k, t] for k, t in self.habitats.items()))

    def load_skills(self, v):
        """Without this part (old saves) keep the defaults of init_skills: every obstacle in
        place.
        """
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
        def rows(name):
            return ([{k: t for k, t in d if k in valid} for d in (v.get(name) or [])[:2]]
                    + [{}, {}])[:2]
        # Older saves differ between the two players; what either of them cleared is cleared. In
        # solo play only the first list counts.
        seats = [0] if self.solo else [0, 1]
        cleared, caches = rows('cleared'), rows('caches')
        for i in seats:
            for k, t in cleared[i].items():
                self.cleared[k] = max(t, self.cleared.get(k, t))
            self.caches.update(caches[i])
        # An item only one of them had taken is handed to the other, since it is gone now.
        for i in seats:
            for k in self.caches.keys()-caches[i].keys():
                if 'reward' in BY_ID[k]:
                    self.stow(i, *BY_ID[k]['reward'])
        # What was pushed stays pushed, but it lies where the map of today has it: the cell in an old
        # save may be open ground, or a road, since the map was drawn again.
        self.pushed = {k: tuple(BY_ID[k]['to']) for k, _ in v.get('pushed') or []
                       if k in valid and BY_ID[k]['kind'] == 'strength'}
        self.habitats = {k: t for k, t in v.get('habitats') or [] if k in valid}
