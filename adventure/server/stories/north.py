"""The broken bridge: together with Machamp, rebuild the bridge between an old carpenter and his
granddaughter.
- Three households, each with its own game, in any order or split between two players: Aunt Qiu's
sheep pen (herd and work the gate) gives the rope, Uncle Tie's forge (follow bitten things to
Aron) the nails, and Granny Nuan's tea stall (bring Hoppip home against the gusts) the beam.
- With all materials the bridge is built in three steps: throw the rope, hold the beam, hammer it.
After the rope Skarmory comes to steal it; a lost battle can be repeated.
- Then Mubo walks across, timed by the server so that both devices show the same scene. In the
evening everyone eats soup at the stall, and both players decide together whether Machamp comes
along.
- The games only use walking and the action button through inspect and the action point north_act,
so pad, keyboard, touch, split screen and online play share one path.
- With only one trainer present (solo, or the friend is away), the lead partner is the second pair
of hands.
- A game in progress is not saved: after leaving, loading or disconnecting it restarts at that
household. Talks, materials and finished steps are in flags.
- The cliff path in the west is always open, so nobody waits for the bridge to reach the maple
wood.
"""
from math import dist
from random import Random

from i18n import say
from stories.episode import Episode, Once
from stories.north_data import (ACT, ARON, BIRD, CARDS, CARVE, CHOICE, DAY, DEN, DEN_MID, EASE,
                                ENDING, FIELD_MID, FLOOR, FOUND, GATE, GIFT, GO, HOME, LEVEL,
                                LOGS, MACHAMP, MACHAMP_LEVEL, MATERIALS, MEET, MUBO, NEED, NEST,
                                NOOKS, NUAN, ORDER, PETS, POWER, QIU, SHEEP, SLOPE_MID, SNATCH,
                                SNOW, SOUP, SPOT_KEYS, STAY, STEP, STORY, TANG, TIE, TRAIL,
                                TUFTS, TUFT_START, WIND)
from stories.north_games import NorthGames
from stories.north_talks import NorthTalks
from world import north_map as nm
from world.places import SPOTS
from world.regions import cell, center


def register(places):
    """Register the places. Those that only appear during a game are transient, so they do not
    count as exploration on signposts.
    """
    spot = places.spot
    spot(MACHAMP, WIND, 30, 15, '怪力', 'boss', 'machamp', MACHAMP_LEVEL, terrain='sand',
         ally='machoke', power=2.6)
    spot(MUBO, WIND, 36, 16, '木伯', 'story')
    spot(TANG, WIND, 36, 8, '小棠', 'story')
    spot(QIU, WIND, 20, 20, '秋嫂', 'story')
    spot(TIE, WIND, 55, 18, '铁叔', 'story')
    spot(NUAN, WIND, 28, 31, '暖婆婆', 'story')
    spot(CARVE, WIND, 30, 8, '桥柱上的刻痕', 'story')
    spot(BIRD, WIND, 32, 19, '盔甲鸟', 'boss', 'skarmory', LEVEL, terrain='neutral', power=POWER,
         no_catch=True, rec=LEVEL, transient=True)
    for key, x, y, name in ((GATE, 19, 16, '羊圈的门'), (SHEEP, 15, 21, '圈里的咩利羊'),
                            (TRAIL[0], 46, 20, '一排小脚印'), (TRAIL[1], 49, 24, '半个马蹄铁'),
                            (TRAIL[2], 45, 27, '缺了口的铁锅'), (TRAIL[3], 49, 29, '只剩柄的铲子'),
                            (DEN, *NOOKS[0], '岩石堆里的动静'), (ARON, 49, 18, '可可多拉'),
                            *((k, *at, '毽子草') for k, at in zip(TUFTS, TUFT_START)),
                            (PETS, 22, 34, '茶棚的毽子草'), (NEST, 33, 15, '柱顶的窝'), (SNOW, 46, 8, '一排雪人'),
                            (SOUP, 25, 35, '热汤'), (ACT, 36, 20, '')):
        spot(key, WIND, x, y, name, 'story', transient=True)
    places.STEPS[MACHAMP] = ['north_rope', 'stone', 'timber']


class NorthStory(NorthGames, NorthTalks):
    @property
    def n_losses(self):
        """Losses against Skarmory, kept in tries with those of other bosses and saved."""
        return self.tries.get(BIRD, 0)

    @n_losses.setter
    def n_losses(self, n):
        self.tries[BIRD] = n

    def init_north(self):
        """Runtime only; nothing here is saved."""
        self.n_rng = Random(20)
        self.n_fx = []  # brief effects: [number, kind, x, y, time]
        self.n_fx_id = 0
        self.n_send = False  # with both trainers on this side, send the lead partner across
        self.n_away = 0
        self.n_votes = {}
        self.north_reset()

    def north_seats(self):
        return [0] if self.solo else [0, 1]

    def north_step(self):
        at = self.flags.get(STEP)
        return at if at in ORDER else 'gather'

    def north_past(self, name):
        return ORDER.index(self.north_step()) >= ORDER.index(name)

    def north_missing(self):
        return [k for k in MATERIALS if k not in self.flags]

    def north_crew(self, at=None, reach=0):
        """Connected trainers on the north mountain without a battle; with `at` only those near
        it.
        """
        return [i for i in self.north_seats() if self.players[i]['region'] == WIND
                and not self.offline[i] and not self.fights[i] and not self.results[i]
                and (at is None or dist(self.players[i]['pos'], at) <= reach)]

    def north_gone(self):
        """Whether Machamp already travels with someone."""
        return self.flags.get(CHOICE) == GO or self.shared_story_claimed(MACHAMP)

    def north_scarf(self):
        """Whether Machamp wears Mubo's old scarf (drawn on every map)."""
        return self.flags.get(CHOICE) == GO

    def north_days(self):
        since = self.flags.get(DAY)
        return max(0, self.life.day(self.now)-since) if type(since) is int else 0

    def north_snowmen(self):
        return (9 if not self.north_past('walk') else 10 if self.north_step() != 'done'
                else 11+self.north_days())

    def north_trail(self):
        """0 not started, 1-4 clues found, 5 at the rocks, 6 all nails, it follows, 7 lives at the
        forge.
        """
        n = self.flags.get(FOUND)
        return 7 if TIE in self.flags else n if type(n) is int and 0 <= n <= 6 else 0

    def north_homed(self):
        got = self.flags.get(HOME)
        return {int(c) for c in got if c in '012'} if isinstance(got, str) else set()

    def north_record(self, text):
        for i in self.north_seats():
            self.record(i, text)
        self.want_save = True

    def north_go(self, name):
        self.flags[STEP] = name
        self.want_save = True
        for i in range(2):
            self.changes[i] += 1

    def north_pop(self, kind, pos):
        self.n_fx_id += 1
        self.n_fx = [e for e in self.n_fx if self.now-e[4] < 3][-11:]+[
            [self.n_fx_id, kind, round(pos[0]), round(pos[1]), self.now]]

    def north_free(self, i):
        return self.players[i]['region'] == WIND and not self.busy(i, False) and not self.owes(i)

    def north_tell(self, i, key):
        self.stop(i)
        self.tide_open(i, key)

    def north_load(self):
        """After loading: map old saves to the matching stage, and move anyone on the gorge, the
        bridge or in the pen to safety.
        """
        flags = self.flags
        if STEP not in flags and (MACHAMP in flags or self.shared_story_claimed(MACHAMP)):
            flags.setdefault(MACHAMP, '山脊石桥已连通。')
            flags.update({k: flags.get(k, say('{item}已经用在桥上了。', item=NEED[k])) for k in MATERIALS})
            flags.update({STEP: 'done', 'north_met': 1, 'north_nest': 1, HOME: '012',
                          CHOICE: GO if self.shared_story_claimed(MACHAMP) else STAY,
                          DAY: self.life.day(self.now)})
        elif self.build_at:
            # An older version was laying the last planks: count all materials and return to the
            # bridge to continue.
            flags.update({k: flags.get(k, say('{item}已经备齐了。', item=NEED[k])) for k in MATERIALS})
            flags['north_met'] = 1
        elif any(k in flags for k in MATERIALS):
            flags.setdefault('north_met', 1)
        self.build_at = 0
        if self.north_step() == 'done' and flags.get(CHOICE) not in (GO, STAY):
            flags[CHOICE] = GO if self.shared_story_claimed(MACHAMP) else STAY
        self.north_reset()
        blocked = self.north_walls(WIND)
        x0, y0, x1, y1 = nm.PEN
        for p in self.players:
            if p['region'] != WIND:
                continue
            x, y = cell(p['pos'])
            if (x, y) in blocked or x0 <= x <= x1 and y0 <= y <= y1:
                p['pos'] = center(32, 16) if (x, y) in nm.BRIDGE else center(19, 18)

    def north_walls(self, z):
        if z != WIND:
            return ()
        gate = set(nm.PEN_GATE)  # the low gate for sheep; people cannot pass
        return gate if self.north_past('soup') else gate | nm.BRIDGE

    def north_visible(self, k):
        at, trail = self.north_step(), self.north_trail()
        done = at == 'done'
        if k == ACT:
            return False  # per trainer, see north_acts
        if k == MACHAMP:
            return (at in ('gather', 'rope', 'bird', 'beam', 'nail') or done
                    and not self.north_gone())
        if k in (MUBO, TANG):
            return at not in ('walk', 'soup')
        if k == GATE:
            return QIU not in self.flags
        if k == SHEEP:
            return QIU in self.flags
        if k in (QIU, TIE, NUAN):
            return at != 'soup'
        if k in TRAIL:
            n = TRAIL.index(k)
            return n <= max(0, trail-1) if trail < 5 else False
        if k == DEN:
            return trail == 5 and self.n_aron['mode'] == 'hide'
        if k == ARON:
            return trail == 7 and at != 'soup'
        if k in TUFTS:
            n = TUFTS.index(k)
            return (NUAN not in self.flags and n not in self.north_homed()
                    and self.n_tufts[n]['mode'] == 'roam')
        if k == PETS:
            return NUAN in self.flags and at != 'soup'
        if k == BIRD:
            return at == 'bird'
        if k == NEST:
            return self.north_past('beam') and at != 'walk'
        if k == SOUP:
            return at == 'soup'
        return True

    def north_point(self, point):
        k = point['id']
        done = self.north_step() == 'done'
        point['north'] = True
        if k == MACHAMP and not done:
            point.update(kind='story')
        elif k == MUBO and done:
            point.update(x=39, y=8)
        elif k == DEN:
            x, y = self.n_aron['pos']
            point.update(x=(x-12)/24, y=(y-12)/24)
        elif k in TUFTS:
            x, y = self.n_tufts[TUFTS.index(k)]['pos']
            point.update(x=(x-12)/24, y=(y-12)/24)
        return point

    def north_acts(self, i, z):
        """Action points for this trainer right now; they lie at their feet, so the button works
        anywhere.
        """
        verb = self.north_verb(i) if z == WIND else ''
        if not verb:
            return []
        x, y = self.players[i]['pos']
        return [dict(SPOTS[ACT], x=(x-12)/24, y=(y-12)/24, name=verb, label=verb, north=True,
                     hidden=True)]

    NORTH_LABELS = {MACHAMP: '看看怪力', MUBO: '和木伯说话', TANG: '和小棠说话', QIU: '和秋嫂说话', TIE: '和铁叔说话',
              NUAN: '和暖婆婆说话', SHEEP: '摸摸咩利羊', DEN: '抓住它', ARON: '看看可可多拉', PETS: '摸摸毽子草',
              BIRD: '拿回绳子', NEST: '看看鸟窝', CARVE: '看看桥柱', SNOW: '看看雪人', SOUP: '坐下喝汤',
              TRAIL[0]: '看看脚印', TRAIL[1]: '捡起来看看', TRAIL[2]: '拿起铁锅', TRAIL[3]: '看看铲子'}

    def north_decorate(self, i, spots):
        for s in spots:
            k = s['id']
            if k not in SPOT_KEYS:
                continue
            s['quiet'] = True
            # no ordinary search mark; the exclamation mark of `call` tells whom to visit
            s['done'] = True
            s['call'] = self.north_calling(k)
            s['label'] = (('关门' if self.n_gate else '开门') if k == GATE else '跟我走' if k in TUFTS
                          else s.get('label') if k == ACT else self.NORTH_LABELS.get(k))
            if k == ACT or k == DEN:
                s['offer'] = dict(verb=s['label'], front=True, **({'d': 0} if k == ACT else {}))

    def north_calling(self, k):
        at = self.north_step()
        if k == MUBO:
            return at == 'gather' and 'north_met' not in self.flags
        if k == MACHAMP:
            return (at == 'gather' and not self.north_missing() or at in ('rope', 'beam', 'nail')
                    and self.north_stuck())
        if k in (QIU, NUAN):
            return at == 'gather' and k not in self.flags and k+'_met' not in self.flags
        if k == TIE:
            return k not in self.flags and self.north_trail() in (0, 6)
        return k in (BIRD, SOUP)

    def north_verb(self, i):
        """Text of the action button at this trainer's feet, or ''."""
        if i not in self.north_crew() or self.panel[i]:
            return ''
        pos = self.players[i]['pos']
        at = self.north_step()
        if QIU not in self.flags and self.north_shouter() == i:
            return '喊关门' if self.n_gate else '喊开门'
        if self.north_trail() == 5 and dist(pos, DEN_MID) < 250:
            mode = self.n_aron['mode']
            if self.n_pot and mode in ('hide', 'dash') and dist(pos, self.n_pot) < 40:
                return '拿起铁锅'
            if not self.n_pot and mode == 'hide' and dist(pos, self.n_aron['pos']) > 46:
                return '放下铁锅'
        side = self.north_side(i)
        if side is None or not self.north_ready():
            return ''
        if at == 'rope':
            mode = self.n_rope['mode']
            if side == 0:
                return '抛绳' if mode == 'ready' else ''
            return '接住' if mode in ('fly', 'catch') else ''
        if at == 'beam':
            return '扶一把'
        if at == 'nail':
            return '敲一下'
        return ''

    def north_touch(self, i, key):
        """Things done with one press without a panel. Return True when handled."""
        if key == ACT:
            verb = self.north_verb(i)
            if verb in ('喊开门', '喊关门'):
                self.north_gate()
            elif verb == '放下铁锅':
                self.n_pot = list(self.players[i]['pos'])
                self.north_pop('clank', self.n_pot)
                self.notice(i, '铁锅放好了。退远一点，等它自己过来。')
            elif verb == '拿起铁锅':
                self.n_pot = None
            elif verb:
                self.north_press(i)
            return True
        if key == GATE:
            self.north_gate()
            return True
        if key in TUFTS:
            t = self.n_tufts[TUFTS.index(key)]
            for other in self.n_tufts:
                if other['seat'] == i and other['mode'] in ('follow', 'cling'):
                    other.update(mode='roam', seat=None)
            t.update(mode='follow', seat=i, t=self.now)
            self.north_pop('twirl', t['pos'])
            return True
        if key == DEN:
            self.north_dash()
            self.notice(i, '它嗖的一下跑了！硬抓不行。它好像一直在闻你手里的铁锅。')
            return True
        if key in TRAIL:
            n = TRAIL.index(key)
            if self.north_trail() <= n+1:
                self.flags[FOUND] = 5 if n == 3 else n+2
                self.north_record(('脚印从铁匠铺出来，往南去了。', '半个马蹄铁，剩下的半个……被吃了？',
                                   '缺了口的铁锅，上面全是小牙印。先带上。', '铲子只剩个柄。岩石堆里有动静！')[n])
                self.north_den_reset()
            for j in self.north_crew(center(48, 25), 420):
                self.notice(j, ('一排小脚印，往南去了。', '半个马蹄铁，断口上全是小牙印。脚印接着往西南走。',
                                '缺了口的铁锅，还能用。先带上吧。', '铲子只剩个柄。岩石堆里，有什么打了个嗝。')[n])
            return True
        return False

    def north_give(self, key, at, reach):
        """A household is done: take the material, and those present hear the owner."""
        if key in self.flags:
            return
        self.flags[key] = LOGS[key]
        self.north_record(LOGS[key])
        for i in self.north_seats():
            if i in self.north_crew(at, reach) and self.north_free(i):
                self.north_tell(i, key)
            else:
                self.notice(i, LOGS[key])

    def north_site(self, site):
        """Skarmory eases off with every loss, so repeated attempts get through."""
        if site.get('id') != BIRD or not self.n_losses:
            return site
        return dict(site, power=max(FLOOR, round(POWER*EASE**self.n_losses, 2)))

    def north_after_trial(self, trial, outcome):
        key = trial.site.get('id')
        if key != BIRD or outcome in ('retreat', 'error'):
            return
        if outcome != 'A':
            self.n_losses += 1
            return
        if self.north_step() == 'bird':
            self.n_beam = dict(tilt=.7, grow=0, t=self.now, help=0)
            self.flags['north_nest'] = 1
            self.north_go('beam')
            self.north_record(LOGS[BIRD])
            self.north_pop('gift', center(33, 14))
        for i in trial.seats:
            if self.results[i]:
                self.results[i]['northStory'] = GIFT
        for i in self.north_seats():
            if i not in trial.seats:
                if self.north_free(i):
                    self.north_tell(i, GIFT)
                else:
                    self.notice(i, LOGS[BIRD])

    def north_goal(self, i, home):
        """On the north mountain, point at the next step here first."""
        at = self.north_step()
        if home != WIND or at == 'done' or MACHAMP in self.flags and at != 'soup':
            return None
        if at == 'gather':
            if 'north_met' not in self.flags:
                return MUBO
            left = self.north_missing()
            if not left:
                return MACHAMP
            here = self.players[i]['pos']
            k = min(left, key=lambda k: dist(here, center(SPOTS[k]['x'], SPOTS[k]['y'])))
            n = self.north_trail()
            return TRAIL[n-1] if k == TIE and 1 <= n <= 4 else DEN if k == TIE and n == 5 else k
        return {'bird': BIRD, 'soup': SOUP}.get(at, MACHAMP)

    def tick_north(self, dt):
        crew = self.north_crew()
        if not crew:
            if any(self.players[i]['region'] == WIND and not self.offline[i]
                   for i in self.north_seats()):
                # someone is still here, but in a battle or reading a result: pause and go on
                # afterwards
                return
            self.n_away += dt
            if self.n_away > 10:
                self.n_away = -1e9  # everyone left: set the games up again, once
                self.n_send = False
                self.north_reset()
            return
        self.n_away = 0
        at = self.north_step()
        if at != 'done':
            for i in crew:
                # While herding, escorting or building, aggressive wild partners do not attack;
                # players can still start battles.
                self.grace[i] = max(self.grace[i], self.now+1)
        if at == 'gather':
            for i in crew:
                pos = self.players[i]['pos']
                if (MEET not in self.seen[i] and dist(pos, center(32, 16)) < 150
                    and self.north_free(i)):
                    if 'north_met' not in self.flags:
                        self.flags['north_met'] = 1
                        self.north_record(LOGS[MEET])
                    self.tell_team(i, MEET, self.north_free, self.north_tell)
        if QIU not in self.flags:
            self.tick_north_sheep(dt)
        self.tick_north_den(dt)
        self.tick_north_tufts(dt)
        self.tick_north_build(dt)
        self.tick_north_walk(dt)

    def north_inspected(self, i, key):
        """After a panel opened: whoever was met shows no exclamation mark any more."""
        if key in (QIU, NUAN) and key+'_met' not in self.flags:
            self.flags[key+'_met'] = 1
            self.want_save = True
        if key == TIE and not self.north_trail():
            self.flags[FOUND] = 1
            self.want_save = True

    def north_helper(self):
        """Where the partner that lends a second pair of hands is and what it does: (seat, form,
        x, y, action).
        """
        shout = self.north_shouter()
        if shout is not None:
            return shout, center(19, 19), 'gate'
        south, north = self.north_hands()
        if self.north_step() in ('rope', 'beam', 'nail') and self.north_ready() and not north:
            return south[0], center(33, 8), 'build'
        return None

    def north_view(self, i):
        if self.players[i]['region'] != WIND:
            return {}
        at = self.north_step()
        phase, dx, dy, force, since = self.north_wind()
        out = dict(step=at, mats=[k for k in MATERIALS if k in self.flags], day=self.north_days(),
                   snowmen=self.north_snowmen(), choice=self.flags.get(CHOICE) if at == 'done'
                   else None, gone=at == 'done' and self.north_gone(), nest=self.north_past('beam'),
                   met='north_met' in self.flags,
                   wind=[phase, round(dx, 3), round(dy, 3), force, round(since, 2)],
                   trail=self.north_trail(), homed=sorted(self.north_homed())
                   if NUAN not in self.flags else [0, 1, 2],
                   fx=[[n, k, x, y, round(self.now-t, 2)] for n, k, x, y, t in self.n_fx
                       if self.now-t < 3])
        near = lambda at, reach: dist(self.players[i]['pos'], at) < reach
        if QIU not in self.flags and near(FIELD_MID, 620):
            out['sheep'] = [[round(s['pos'][0]), round(s['pos'][1]), s['face'], int(s['moving']),
                             int(self.north_penned(s['pos']))] for s in self.n_sheep]
            out['gate'] = self.n_gate
        if NUAN not in self.flags and near(SLOPE_MID, 760):
            out['tufts'] = [[round(t['pos'][0]), round(t['pos'][1]), t['mode'],
                             round(self.now-t['t'], 2)] for t in self.n_tufts]
        if self.north_trail() == 5 and near(DEN_MID, 620):
            a = self.n_aron
            out['aron'] = [round(a['pos'][0]), round(a['pos'][1]), a['mode'], a['face'],
                           int(a['moving'])]
            out['pot'] = self.n_pot and [round(v) for v in self.n_pot]
            out['nails'] = [[round(x), round(y), round(self.now-t, 2)] for x, y, t in self.n_loot]
            out['got'] = self.n_got
        if at in ('rope', 'beam', 'nail'):
            out['ready'] = self.north_ready()
            out['side'] = self.north_side(i)
        if at == 'rope':
            r = self.n_rope
            out['rope'] = [r['mode'], round(self.now-r['t'], 2), round(self.north_mark(), 2),
                           int(r['good'])]
        elif at == 'beam':
            out['beam'] = [round(self.n_beam['tilt'], 2), round(min(1, self.n_beam['grow']), 2)]
        elif at == 'nail':
            out['studs'] = self.n_nail['done']
        elif at == 'walk':
            out['walk'] = round(self.n_walk, 2)
        # Which household is playing: switch to lively music.
        if (QIU not in self.flags and near(FIELD_MID, 260) or NUAN not in self.flags
            and near(SLOPE_MID, 260) or TIE not in self.flags and self.north_trail() == 5
            and near(DEN_MID, 220)):
            out['play'] = True
        helper = self.north_helper()
        if helper:
            seat, pos, act = helper
            out['helper'] = [seat, self.players[seat]['lead'], *map(round, pos), act]
        return dict(north=out)


def goal_location(field, i, key):
    return field.north_point(dict(SPOTS[key])) if key in SPOT_KEYS else None


EPISODE = Episode(
    'north', NorthStory,
    register=register,
    places=frozenset(SPOT_KEYS),
    talks=frozenset(STORY),
    once={
        MEET: Once(still=lambda f, i: f.north_step() == 'gather'),
        SNATCH: Once(still=lambda f, i: f.north_step() == 'bird'),
        GIFT: Once(still=lambda f, i: f.north_step() != 'done', mark='northStory'),
        ENDING: Once(),
    },
    again={
        QIU: 'she says it again at the fence',
        TIE: 'he says it again at the forge',
        NUAN: 'she says it again at the tea house',
    },
    visible=lambda f, key: f.north_visible(key),
    point=lambda f, point: f.north_point(point),
    actions_here=lambda f, i, z: f.north_acts(i, z),
    # The action button works underfoot and at once, without stopping the walk.
    visit=lambda f, i, key, s: key == ACT and (f.north_touch(i, key) or True),
    touch=lambda f, i, key: f.north_touch(i, key),
    opened=lambda f, i, key: f.north_inspected(i, key),
    panel=lambda f, i, key, ticket: f.north_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.north_resolve(i, key, cmd),
    start=lambda f: f.init_north(),
    tick=lambda f, dt: f.tick_north(dt),
    foes={BIRD: lambda f, site: f.north_site(site)},
    after_battle=lambda f, trial, outcome: f.north_after_trial(trial, outcome),
    results={'northStory': lambda f, i, key: f.tide_open(i, key)},
    walls=lambda f, z: f.north_walls(z),
    wild_walls=lambda f, z: set(nm.PEN_GATE) | nm.BRIDGE if z == WIND else (),
    view=lambda f, i, z: dict(f.north_view(i), north_scarf=f.north_scarf()),
    decorate=lambda f, i, spots: f.north_decorate(i, spots),
    escort=lambda f: None if f.north_follow() is None else ['aron', f.north_follow()],
    # Old saves can hold the win while the last planks are still missing.
    goals_over={MACHAMP: lambda f, i: MACHAMP in f.flags},
    goal=lambda f, i, home: f.north_goal(i, home),
    goal_location=goal_location,
    # Map old saves to the matching stage of the broken bridge, and move anyone standing in the
    # new gorge.
    settle=lambda f, save: f.north_load(),
    cards=CARDS)
