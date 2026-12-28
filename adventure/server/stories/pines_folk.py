"""Sister Shan, who looks after the Mist Pines: she waters the young trees, counts the rows and stacks wood. She has been
here for three years and does not know who counts along with her. By night and until the evening is over nobody else is
in the wood: the school is empty on purpose. Nothing here is needed for the main story.
"""
from math import dist

from stories.episode import Episode
from stories.pines_seek import EGGS
from stories.school import FOREST, FOUND, NORTH, STAY, TOGETHER
from world.regions import TILE, center
from world.sky import RAIN

SHAN, NAME = 'pines_shan', '杉姐'
LOOK = (7, 'explorer')
SIGHT = 15*TILE  # she never moves on while a trainer is nearer than this to where she is or goes
# (from this hour, cell, what she does), the last one also before the first hour. No cell: at home.
DAY = ((7, (49, 30), 'water'), (9, (13, 14), 'count'), (12, (43, 20), 'lunch'), (14, (27, 10), 'wood'),
       (17, (43, 20), 'sky'), (19, None, ''))
WET = ((43, 20), 'wet')

FIRST = (('杉姐', '小心脚下，松针滑。……你们也听见有人数数了？'), ('B', '听见了！数到九就停。'),
         ('杉姐', '我数树的时候，它也跟着数。回头一看，又没人。'))
FIRST_ALONE = (FIRST[0], ('*', '听见了，数到九就停。'), FIRST[2])
FIRST_LATER = (('杉姐', '小心脚下，松针滑。这片林子，我看了三年啦。'), ('A', '这么多树，都是谁种的？'),
               ('杉姐', '以前学校里的孩子，一年级种一排，二年级种一排。'))
LINES = {
    'water': ('一年级种的那排最矮，也最能喝水。', '别扶它。让它自己晃，根才站得稳。'),
    'count': ('一百零七，一百零八……你们一说话，我又得从头数。', '他们种得可齐了，隔着三步就是一棵。'),
    'lunch': ('坐吧。饭团分你一半，另一半是它的。', '它不抢，就这么看着你。谁受得了？'),
    'wood': ('只捡倒下来的。站着的，一棵都不动。', '后窗里老有响动。大概是风。……大概。'),
    'sky': ('云往雪山那边走，明天是个好天。', '箱子里那支笔又挪了地方。我明明放左边的。'),
    'wet': ('进来躲躲。这棚子不漏，就是挤。', '下雨天不用浇水，我最喜欢下雨天。'),
}
NEWS = {'found': '昨天没人跟我数了。怪冷清的。', TOGETHER: '今天有人数到了十。是你们吧？', STAY: '窗口有人冲我挥手。我也挥了挥。'}
NORTH_NEWS = '前阵子有个背包的人问过路，往坡上去了。走得很慢，老回头看。'
CARDS = {SHAN: dict(name=NAME, look=LOOK, zone=FOREST, line='一百零七，一百零八……你们一说话，又得从头数。',
                    moments=[('pines_shan_met', '在松林里，听她一棵一棵地数树。')])}


def register(places):
    places.spot(SHAN, FOREST, *DAY[0][1], NAME, 'story', verb='对话', transient=True)


class PinesFolk:
    """Mixed into Field."""

    def init_pines_folk(self):
        self.pines_post = None  # (cell or None, doing) where she is
        self.pines_said = {}  # seat -> how many lines they have heard
        self.pines_now = {}  # ticket -> line, so that the words of an open panel stay

    def pines_wanted(self):
        hour = self.life.hour(self.now)
        cell, doing = next((row[1:] for row in reversed(DAY) if hour >= row[0]), DAY[-1][1:])
        return WET if cell and self.sky in RAIN else (cell, doing)

    def pines_at(self):
        return self.pines_post or self.pines_wanted()

    def tick_pines_folk(self):
        want, now = self.pines_wanted(), self.pines_post
        if want == now:
            return
        near = [p['pos'] for i, p in enumerate(self.players) if p['region'] == FOREST and not self.offline[i]]
        ends = [center(*post[0]) for post in (want, now) if post and post[0]]
        if now is None or not any(dist(p, q) < SIGHT for p in near for q in ends):
            self.pines_post = want

    def pines_there(self):
        return bool(self.tide_story['active'] and self.pines_at()[0])

    def pines_point(self, point):
        (x, y), doing = self.pines_at()
        return dict(point, x=x, y=y, trainer=LOOK[0], outfit=LOOK[1], label='和杉姐说话', doing=doing)

    def pines_news(self):
        stage = self.school_stage()
        return [line for line in (NEWS.get('found' if stage in ('play', 'choice', 'last') else stage),
                                  NORTH in self.flags and NORTH_NEWS) if line]

    def pines_panel(self, i, ticket):
        if self.told_long(i, SHAN, ticket):
            rows, alone = (FIRST, FIRST_ALONE) if FOUND[2] not in self.flags and not self.school_over() else (FIRST_LATER, None)
        else:
            if ticket not in self.pines_now:
                lines = (*self.pines_news(), *LINES[self.pines_at()[1] or 'sky'])
                n = self.pines_said[i] = self.pines_said.get(i, -1)+1
                self.pines_now = dict(list(self.pines_now.items())[-7:])
                self.pines_now[ticket] = lines[n % len(lines)]
            rows, alone = ((NAME, self.pines_now[ticket]),), None
        return self.story_panel(dict(ticket=ticket, id=SHAN, title=NAME, text=self.tide_lines(self.cast_lines(i, rows, alone, ticket=ticket)),
                                     buttons=[], form='', level=0))

    def pines_met(self, i, key):
        if 'pines_shan_met' not in self.flags:
            self.flags['pines_shan_met'] = '1'
            self.want_save = True


EPISODE = Episode(
    'pines_folk', PinesFolk, register=register, places=frozenset({SHAN}), talks=frozenset({SHAN}),
    visible=lambda f, key: f.pines_there(),
    point=lambda f, point: f.pines_point(point),
    panel=lambda f, i, key, ticket: f.pines_panel(i, ticket),
    opened=lambda f, i, key: f.pines_met(i, key),
    start=lambda f: f.init_pines_folk(),
    tick=lambda f, dt: f.tick_pines_folk(),
    cards=CARDS, eggs=EGGS)
