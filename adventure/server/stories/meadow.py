"""Snorlax sleeps on the road from the windmill meadow to the ranch. It can be fought, lured away
with honey bread or woken with the bamboo flute, and then it walks to the side of the road.
"""
from field.dialogue import ALONE, JOINT
from stories.episode import Episode
from world.places import CLUES, SPOTS
from world.regions import Z

MEADOW, RANCH = Z('windmill_meadow'), Z('ranch')
# Where Snorlax moves once awake, and how long it walks, in seconds.
ROAD_AWAKE = (58, 27)
ROAD_WALK_TIME = 2.4
# Bread or flute, when the team has both, is for both to decide.
JOINT['road'] = ('snack', 'help')
ALONE.add('road')
# Said before the first fight. The rows of a scene are (speaker, line).
SLEEPING = (
    ('A', '穿过这片草原，应该就能到下一座道馆了。'),
    ('B', '等等，前面好像有什么东西。'),
    ('旁白', '一只卡比兽躺在麦田小径的入口，呼呼大睡。'),
    ('A', '这么大一只宝可梦？正好检验一下我们最近的训练成果！'),
    ('B', '可它又没有攻击我们。能不能想办法叫醒它？'),
)


def register(places):
    places.spot('road', MEADOW, 59, 24, '山路上的鼾声', 'boss', 'snorlax', 5, terrain='grass',
                ally='teddiursa', power=1.4)
    places.spot('flute', MEADOW, 33, 19, '磨坊外的竹笛')
    places.STEPS['road'] = ['flute']
    places.DETAIL.update({
        'road': '它在山口睡熟了。磨坊方向传来一声短笛。',
    })
    places.CLUES.update({
        'flute': '吹一下，山路那边的鼾声就停一阵。',
    })
    places.VERBS['flute'] = '拾起竹笛'


class MeadowRoad:
    """Mixed into Field."""

    def init_road(self):
        # {'start': when it began to walk or None, 'deadline': ..., 'seats': who sees the talk}
        self.road_move = None

    def road_ready(self):
        """Whether the road to the ranch is free."""
        return 'road' in self.flags and self.road_move is None

    def road_blocked(self, source, dest):
        return (self.tide_story['active'] and {source, dest} == {MEADOW, RANCH}
                and not self.road_ready())

    def road_walls(self, z):
        if not self.tide_story['active'] or z != MEADOW or self.road_ready():
            return ()
        return [(SPOTS['road']['x'], SPOTS['road']['y'])]

    def start_road_move(self, i=None, wait_for_result=False):
        if self.road_move is None:
            self.road_move = dict(start=None if wait_for_result else self.now,
                                  deadline=self.now+10, seats=[])
        move = self.road_move
        if i is not None and i not in move['seats']:
            move['seats'].append(i)
        if move['start'] is None and not wait_for_result:
            move['start'] = self.now

    def close_road_result(self, i):
        if self.road_move is None:
            self.tide_open(i, 'meadow_result')
        else:
            self.start_road_move(i)

    def tick_road_move(self):
        move = self.road_move
        if move is None:
            return
        if move['start'] is None:
            if self.now >= move['deadline']:
                move['start'] = self.now
            return
        if self.now-move['start'] < ROAD_WALK_TIME:
            return
        self.road_move = None
        self.flags['road'] = '卡比兽走到路边睡着了。'
        self.want_save = True
        self.big_all('卡比兽在路边睡着了，通往牧场的道路开放了。')
        for i in move['seats']:
            if (self.players[i]['region'] == Z('windmill_meadow') and not self.fights[i]
                and not self.results[i]):
                self.tide_open(i, 'meadow_result')

    def road_point(self, point):
        if point['id'] != 'road' or 'road' not in self.flags:
            return None if self.settled(point) else point
        if self.road_move is None:
            point.update(x=ROAD_AWAKE[0], y=ROAD_AWAKE[1])
            return point
        start = self.road_move['start']
        progress = 0 if start is None else min(1, (self.now-start)/ROAD_WALK_TIME)
        x, y = point['x'], point['y']
        point.update(x=x+(ROAD_AWAKE[0]-x)*progress, y=y+(ROAD_AWAKE[1]-y)*progress,
                     roadMoving=True, roadWalking=start is not None)
        return point

    def road_visit(self, i, s):
        if not s or not s.get('roadMoving'):
            return False
        self.notice(i, '卡比兽正在让开道路。')
        return True

    def road_touch(self, key):
        if key == 'road' and self.tide_story['active'] and 'meadow_met' not in self.flags:
            self.flags['meadow_met'] = '发现卡比兽挡住去牧场的路。'
            self.want_save = True

    def road_clues(self, i, text, buttons, found):
        if self.team_has(i, 'bread') >= 1:
            buttons.append(['snack', '引开它 · 蜂蜜面包 ×1'])
        if found:
            buttons.append(['help', '吹响竹笛'])
        return text

    def road_dress(self, i, point):
        key = point['id']
        if not self.tide_story['active']:
            return point
        if key == 'flute':
            point['text'] = CLUES['flute']
        elif 'road' not in self.flags:
            point['text'] = self.tide_lines(SLEEPING)+'\n'+point['text']
        if key == 'road' and not self.solo and not self.offline[1-i]:
            # A talk has four keys at most (web/choices.js): bread, flute and the shared battle.
            shown = {cmd for cmd, _ in point['buttons']}
            if shown.issuperset(JOINT['road']):
                point['buttons'] = [b for b in point['buttons'] if b[0] in ('snack', 'help', 'coop')]
        return point

    def road_solve(self, i, key, cmd):
        if key != 'road':
            return False
        if cmd == 'snack':
            if not self.team_take(i, 'bread', 1):
                return True
        if not self.tide_story['active']:
            self.settle_clue(i, key, '它翻了个身，挪到路边睡着了。')
            return True
        note = '卡比兽慢慢站起身，开始往路边走。'
        self.flags[key] = note
        self.flags['road_method'] = 'bread' if cmd == 'snack' else 'flute'
        self.want_save = True
        self.start_road_move(i)
        self.settle_clue(i, key, note)
        return True

    def road_after_trial(self, trial, outcome):
        if trial.site['id'] != 'road' or outcome != 'A' or 'road' in self.flags:
            return
        self.flags['road'] = '山路已经让开了。'
        if not self.tide_story['active']:
            return
        self.flags['road_method'] = 'fight'
        self.want_save = True
        self.start_road_move(wait_for_result=True)
        for seat in trial.seats:
            if self.results[seat]:
                self.results[seat]['meadowStory'] = True

    def road_goal_location(self, key):
        """Until Snorlax was seen, point at it and not yet at the flute."""
        if key == 'road' and self.tide_story['active'] and 'meadow_met' not in self.flags:
            return dict(SPOTS['road'], exact=True)
        return None


EPISODE = Episode(
    'meadow', MeadowRoad,
    register=register,
    places=frozenset({'road', 'flute'}),
    start=lambda f: f.init_road(),
    tick_first=lambda f: f.tick_road_move(),
    point=lambda f, point: f.road_point(point),
    visit=lambda f, i, key, s: f.road_visit(i, s),
    touch=lambda f, i, key: f.road_touch(key),
    clues=lambda f, i, key, text, buttons, found: f.road_clues(i, text, buttons, found),
    dress=lambda f, i, point: f.road_dress(i, point),
    solve=lambda f, i, key, cmd: f.road_solve(i, key, cmd),
    refuses=lambda f, i, key: key == 'road' and f.road_move is not None,
    after_battle=lambda f, trial, outcome: f.road_after_trial(trial, outcome),
    results={'meadowStory': lambda f, i, value: f.close_road_result(i)},
    walls=lambda f, z: f.road_walls(z),
    opens=lambda f: {MEADOW, RANCH} if f.road_ready() else set(),
    goal_location=lambda f, i, key: f.road_goal_location(key))
