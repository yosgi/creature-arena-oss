"""Three people who live from the mist of the woods, from the moment it opens again: before that the wood is
empty on purpose.

Uncle Wick looks after lamps and bells, Auntie Dewy combs water out of the mist, and little Ear listens to
everything. Each has a post by the hour and the weather, and moves on only while nobody could see it. What they
say changes with the way the two chose. Nothing here is needed for the main story.
"""
from math import dist

from stories.episode import Episode
from stories.fog_data import DETOUR, END, EVENING, FOX, FRONT, STRAIGHT, THIN, WOODS
from world.places import SPOTS
from world.regions import TILE, center
from world.sky import RAIN

WICK, DEWY, EAR = 'fog_wick', 'fog_dewy', 'fog_ear'
FOLK = (WICK, DEWY, EAR)
NAMES = {WICK: '芯伯', DEWY: '珠姨', EAR: '阿耳'}
LABELS = {WICK: '和芯伯说话', DEWY: '和珠姨说话', EAR: '和阿耳说话'}
LOOKS = {WICK: 20, DEWY: 13, EAR: 6}
SIGHT = 15*TILE  # nobody moves on while a trainer is nearer than this to where they are or go
# (from this hour, cell, what they do), the last one also before the first hour. No cell: at home.
DAYS = {
    WICK: ((6, (21, 25), 'bell'), (17, (13, 22), 'lamp'), (22, (17, 6), 'night')),
    DEWY: ((5, (26, 11), 'net'), (11, (20, 7), 'noon'), (15, (30, 11), 'jar'), (20, None, '')),
    EAR: ((8, (27, 16), 'stump'), (12, (16, 36), 'echo'), (17, (50, 13), 'tree'), (20, (19, 7), 'night')),
}
WET = {WICK: (17, 6), DEWY: (19, 6), EAR: (18, 7)}  # all three under the roof of the halt
AWAY = (21, 25)  # of Uncle Wick while the bridge belongs to the old woman and her fox

FIRST = {
    WICK: (('芯伯', '雾里走路，别信眼睛。听着铃走，丢不了。'), ('B', '那要是两只一起响呢？'),
           ('芯伯', '那就是我在偷懒，一手敲一只。')),
    DEWY: (('珠姨', '来得正好，帮我看看，这罐雾满了没有？'), ('A', '……这不是水吗？'), ('珠姨', '睡醒了叫水，没睡醒叫雾。')),
    EAR: (('阿耳', '嘘——你听！'), ('B', '……什么也没有呀？'), ('阿耳', '对呀！刚才还有的！')),
}
# Auntie Dewy where she has neither net nor jar beside her.
FIRST_ELSE = {
    'wet': (('珠姨', '来，往里站，别淋着。'), ('A', '您也在躲雨？'), ('珠姨', '我来收雾的。雾没来，雨倒来了。')),
    'noon': (('珠姨', '坐会儿吧，雾还睡着呢。'), ('A', '雾也要睡觉？'), ('珠姨', '中午最爱睡。我呀，就等它醒。')),
}
LINES = {
    WICK: {'bell': ('这只铃三天没上油，嗓子就哑了。跟我一样。', '雾一薄，铃声反倒走不远。它得有东西托着。'),
           'lamp': ('灯我擦三遍。一遍给路人，一遍给飞虫，一遍给我自己看。',),
           'night': ('末班车早开走了。灯还是得亮着，万一谁走得慢呢。',),
           'wet': ('下雨天不用点雾灯，可以偷个懒。……别告诉阿耳。',)},
    DEWY: {'net': ('以前一早上能收六罐，现在两罐。网没变，是雾瘦了。', '别弹！……算了，弹吧，挺好听的。'),
           'noon': ('中午雾歇着，我也歇着。', '给你倒一杯？喝着有点松树味。'),
           'jar': ('这几罐送到雾港去。那边的人说，拿它泡茶，茶会打哈欠。',),
           'wet': ('下雨天最气人。水全从天上来了，要我的网干什么？',)},
    EAR: {'stump': ('蘑菇长大的时候会说「啵」。真的，你得等。', '树桩里还有声音。芯爷爷说，那是它在做梦。'),
          'echo': ('我跟石头说了个秘密。它马上就说出去了。', '石头今天只回了半句。它是不是嗓子疼？'),
          'tree': ('小树喝水的声音比大树急。跟我一样。',),
          'night': ('我没睡。我在听小火车。……呼。',),
          'wet': ('每滴雨的声音都不一样！这滴胖，这滴瘦。',)},
}
NEWS = {
    STRAIGHT: {WICK: '栖婆婆带着狐狸过桥了。她走得慢，我的灯就多亮了一会儿。',
               DEWY: '林子中间静下来了。那几只小的，会自己排着队来喝露水了。',
               EAR: '有一只小瓦斯弹学得可像了！就是一鼓气，会「噗」一声。'},
    DETOUR: {WICK: '栖婆婆每回路过，都敲两下灯柱。……往后我替她敲。',
             DEWY: '双弹瓦斯刚来过，后面跟着一串。一只喝一口，它数着呢。',
             EAR: '桥那边有敲梳子的声音，嗒，嗒。敲一下，狐狸的耳朵就转一下。'},
}
# On the day the old woman died nobody has anything else to say.
QUIET = {WICK: '灯我都点上了。……今天早点亮。', DEWY: '……坐会儿吧。不用说话。', EAR: '我今天不听了。……就在这儿待一会儿。'}
# From the next day on, first of all.
FAREWELL = {**NEWS[DETOUR], DEWY: '她的茶杯还在我这儿。……我洗好了，收着呢。'}
# Easter egg 6, from the one who hears everything: who brings the evening back, and where (fog_dream.py).
EVENING_HINT = {
    DETOUR: '桥上的雾有一回是倒着流的！有只绿色的小家伙停在桥栏上，我就听见了昨天的脚步声。',
    STRAIGHT: '林子中间的雾有一回是倒着流的！有只绿色的小家伙一转圈，我就听见了昨天的嗡嗡声。'}


def register(places):
    for key in FOLK:
        places.spot(key, WOODS, *DAYS[key][0][1], NAMES[key], 'story', verb='对话', transient=True)


class FogFolk:
    """Mixed into Field."""

    def init_fog_folk(self):
        self.fog_posts = {}  # key -> (cell or None, doing)
        self.fog_said = {}  # (seat, key) -> how many lines they have heard
        self.fog_said_now = {}  # ticket -> line, so that the words of an open panel stay

    def fog_post(self, key):
        """Where this person should be now."""
        hour = self.life.hour(self.now)
        day = DAYS[key]
        cell, doing = next((row[1:] for row in reversed(day) if hour >= row[0]), day[-1][1:])
        if cell and self.sky in RAIN:
            return WET[key], 'wet'
        if key == WICK and doing == 'lamp' and (self.fog_stay or self.fog_dream or FOX in self.flags and not self.fog_done()):
            return AWAY, 'bell'
        return cell, doing

    def tick_fog_folk(self):
        near = [p['pos'] for i, p in enumerate(self.players) if p['region'] == WOODS and not self.offline[i]]
        for key in FOLK:
            want, now = self.fog_post(key), self.fog_posts.get(key)
            if want == now:
                continue
            spots = [center(*post[0]) for post in (want, now) if post and post[0]]
            if now is None or not any(dist(p, q) < SIGHT for p in near for q in spots):
                self.fog_posts[key] = want

    def fog_folk_there(self, key):
        if THIN not in self.flags or not self.tide_story['active']:
            return False
        return bool(self.fog_posts.get(key, self.fog_post(key))[0])

    def fog_folk_point(self, point):
        x, y = self.fog_posts.get(point['id'], self.fog_post(point['id']))[0]
        return dict(point, x=x, y=y, trainer=LOOKS[point['id']], label=LABELS[point['id']])

    def fog_folk_panel(self, i, key, ticket):
        end = None if self.fog_stay else self.flags.get(END)
        if self.fog_mourns():
            rows = ((NAMES[key], QUIET[key]),)
        elif end == DETOUR and self.told_long(i, 'farewell:'+key, ticket):
            rows = ((NAMES[key], FAREWELL[key]),)
        elif self.told_long(i, key, ticket):
            doing = self.fog_posts.get(key, self.fog_post(key))[1]
            rows = FIRST_ELSE.get(doing, FIRST[key]) if key == DEWY else FIRST[key]
        else:
            if ticket not in self.fog_said_now:
                doing = self.fog_posts.get(key, self.fog_post(key))[1]
                news = NEWS.get(end, {}).get(key)
                if end == DETOUR and news == FAREWELL[key]:
                    news = None  # already said, first of all
                hint = key == EAR and end and not self.egg_seen(EVENING if end == DETOUR else FRONT) and EVENING_HINT[end]
                lines = (*((news,) if news else ()), *((hint,) if hint else ()), *LINES[key][doing])
                n = self.fog_said[i, key] = self.fog_said.get((i, key), -1)+1
                self.fog_said_now = dict(list(self.fog_said_now.items())[-7:])
                self.fog_said_now[ticket] = lines[n % len(lines)]
            rows = ((NAMES[key], self.fog_said_now[ticket]),)
        return self.story_panel(dict(ticket=ticket, id=key, title=NAMES[key], text=self.fog_lines(rows, i, self.fog_both(i, ticket)),
                                     buttons=[], form='', level=0))


EPISODE = Episode(
    'fog_folk', FogFolk, register=register, places=frozenset(FOLK), talks=frozenset(FOLK),
    visible=lambda f, key: f.fog_folk_there(key),
    point=lambda f, point: f.fog_folk_point(point),
    panel=lambda f, i, key, ticket: f.fog_folk_panel(i, key, ticket),
    start=lambda f: f.init_fog_folk(),
    tick=lambda f, dt: f.tick_fog_folk())
