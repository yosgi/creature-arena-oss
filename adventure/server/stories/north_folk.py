"""The six people of North Wind Mountain and their days.

Four households live on both sides of the gorge: old Mubo with his workshop in the south, his daughter Arong and his
granddaughter Tang in the north, Aunt Qiu with the sheep, Uncle Tie at the forge, Granny Nuan with her tea. While the
bridge is down nobody keeps their hours: each has a light and waits for the borrowed things to come back. Then they
all come to the bridge, walk over it to the soup, and from the next morning on each has a day again. Indoors, at
night, one meets them in the workshop and in Tang's house (world/rooms/north_wind.py).
"""
from math import atan2, dist, pi

from field.awake import waits_for
from field.movement import direction
from i18n import say
from stories.north_data import MOM, MUBO, NUAN, QIU, STEP, TANG, TIE, TOLD, WIND
from world import north_map as nm
from world.regions import Z, cell, center
from world.sky import RAIN

PEOPLE = {MUBO: '木伯', TANG: '小棠', QIU: '秋嫂', TIE: '铁叔', NUAN: '暖婆婆', MOM: '阿绒'}
# Where they wait while the bridge is down.
PLACES = {MUBO: (36, 17), TANG: (35, 8), QIU: (20, 21), TIE: (55, 18), NUAN: (28, 31), MOM: (38, 5)}
SNOWS = (44, 5)  # where Tang rolls her snowmen, beside the way to the wind gap
# While the last nails go in all of them watch, and in the evening they sit round one table.
CROWD = {QIU: ((28, 18), 4), TIE: ((38, 20), 4), NUAN: ((27, 20), 4)}
SUPPER = {MUBO: ((45, 4), 0), TANG: ((46, 4), 0), MOM: ((47, 4), 0), NUAN: ((44, 5), 6), QIU: ((48, 5), 2), TIE: ((48, 4), 2)}
AFTER = {MUBO: (38, 6), TANG: (39, 6)}  # where they are when they have come over the bridge together
# Seconds after the last words at which each gets up from the table. Old Mubo goes first: he waits at the post.
LEAVES = {MUBO: 8, QIU: 24, TANG: 38, MOM: 39, TIE: 54, NUAN: 70}
SPEED = {TANG: 66}
WALK = 40
# (from this hour, cell, what they do, which way they look). The last row also holds for the hours before the first.
DAYS = {
    MUBO: ((8, (36, 5), 'carve', 0), (14, (26, 18), 'stump', 0), (20, (39, 19), 'home', 4)),
    TANG: ((6, SNOWS, 'snow', 0), (9, (37, 5), 'grandpa', 2), (14, (34, 16), 'south', 4), (16, (35, 8), 'north', 0), (18, (41, 6), 'home', 4)),
    MOM: ((7, (37, 20), 'lunch', 4), (8, (41, 6), 'home', 4), (11, (38, 5), 'gloves', 0), (14, (41, 6), 'home', 4)),
    QIU: ((6, (20, 21), 'sheep', 2), (18, (9, 21), 'evening', 0), (21, (7, 19), 'home', 4)),
    TIE: ((6, (55, 18), 'forge', 0), (20, (26, 33), 'tea', 0), (22, (52, 17), 'home', 4)),
    NUAN: ((6, (28, 31), 'tea', 0), (22, (25, 32), 'home', 4)),
}
SNOWED = {MUBO: ((39, 20), 'wet', 0), TANG: ((41, 6), 'home', 4), MOM: ((41, 6), 'home', 4), QIU: ((8, 20), 'wet', 0)}
LINES = {
    MUBO: {
        'carve': ('每年给小棠刻一只。今年这只，腿上多留了点木头，结实。', '刀要顺着木头走。你一急，它就裂。'),
        'stump': ('坐这儿看桥，看一下午都不腻。', '桥板响一声，是大人。响两声，是小棠，她用跑的。'),
        'wet': ('雪大，桥上滑。我等它小一点再过去。', '不急。桥在那儿呢，又不会跑。'),
        'walk': ('走着说，走着说。腿这东西，越走越听话。',),
        'supper': ('孩子，坐下喝一碗。今天的汤，是走着过来喝的。',),
        'home': ('回屋暖暖。窗子对着北边，灯亮着，她就看得见。',),
        'post': ('你们也过来看看这根老桥柱。',),
    },
    TANG: {
        'snow': ('你帮我看看，这个鼻子歪不歪？', '它们晚上会不会说话呀？我睡着了，听不见。'),
        'grandpa': ('爷爷在刻我！他叫我别动，可是我鼻子痒。', '爷爷的手现在是热的！'),
        'south': ('我从那边跑到这边，一共一百零四步！', '爷爷屋里有一整架的小动物，都是我的！'),
        'north': ('再跑一趟！桥会唱歌的，你听！', '这头是我家，那头是爷爷家，中间也是我的！'),
        'walk': ('等会儿等会儿，我先跑完！',),
        'supper': ('爷爷坐我旁边！', '第十一个最大！是爷爷滚的身子，我滚的头！'),
        'home': ('晚上我也堆，用被子堆。',),
    },
    MOM: {
        'wait': ('那条路我走得，背着孩子走不得，更别说爹了。', '她一早就出来堆雪人。手都红了，叫也叫不回来。'),
        'gloves': ('手套晾在风口，一会儿就干。就是总少一只。', '她爹在枫桥镇的车站上班，月底回来。这回能走桥了。'),
        'lunch': ('给爹送饭。以前绕一个钟头，现在汤到了还烫嘴。',),
        'walk': ('趁热，趁热，边走边说。',),
        'supper': ('九天没坐在一块儿吃饭了。',),
        'home': ('雪人的围巾都是我织的。明天又得开一团新线。', '她睡觉都抱着爷爷刻的那只小狗。'),
    },
    QIU: {
        'sheep': ('桥上那根绳子还结实吧？它们仨现在一听见你的脚步声，就挤到栅栏边上来。', '剪下来的毛，一半搓绳子，一半给阿绒织围巾。'),
        'evening': ('羊都数过了，三只。……我再数一遍。',),
        'wet': ('下雪天它们最高兴。谁叫它们自己带着被子。',),
        'walk': ('走，回去看看羊。',),
        'crowd': ('加把劲！那根绳子可是我搓的！',),
        'supper': ('羊都喂过了，今晚不急着回去。',),
    },
    TIE: {
        'forge': ('它啃过的铁，都是好铁。没啃的，我得回炉。', '你听这声音，叮，不是当。叮就对了。'),
        'tea': ('来一壶烫的。……别告诉可可多拉，我带了勺子。',),
        'walk': ('歇会儿去。炉子有它看着。',),
        'crowd': ('钉子敲直喽！歪了我给你们重打！',),
        'supper': ('这桥，五百斤压上去都不怕。',),
    },
    NUAN: {
        'tea': ('今天的汤里有你们爱吃的。坐，坐。', '雪停了喝茶，下雪了更要喝茶。'),
        'walk': ('慢点走，锅端着呢。',),
        'crowd': ('慢慢来，锅里热着呢。',),
        'supper': ('坐，坐。碗不够，我让铁叔现打。',),
    },
}
# At night in their rooms: key -> (who, room, cell, face).
SHED, HOUSE = Z('room.north_shed'), Z('room.north_home')
INDOORS = {'north_in_mubo': (MUBO, SHED, (6, 4), 0), 'north_in_tang': (TANG, HOUSE, (7, 5), 0), 'north_in_mom': (MOM, HOUSE, (4, 5), 0)}
FACES = {MUBO: (20, ''), TANG: (3, 'rose_dress'), MOM: (5, '')}


class NorthFolk:
    """Mixed into NorthStory."""

    def init_north_folk(self):
        self.n_folk = {}  # key -> dict(pos, goal, path, doing, face, moving)
        self.n_turn = {}  # (seat, key, doing) -> lines heard, so that nobody repeats at once

    def north_plan(self, key):
        at = self.north_step()
        if at in ('nail', 'walk') and key in CROWD:
            goal, face = CROWD[key]
            return goal, 'crowd', face
        if self.north_supper() or self.north_evening() and self.now-self.n_home_at < LEAVES[key]:
            goal, face = SUPPER[key]
            return goal, 'supper', face
        if at != 'done':
            if key == TANG and 'north_met' not in self.flags and not self.n_show:
                return SNOWS, 'snow', 0
            return PLACES[key], 'wait', 0
        if key == MUBO and (TOLD not in self.flags or any(
                self.attends(i, TOLD) and waits_for(self, i) for i in self.north_seats())):
            return nm.POST_MUBO, 'post', 2  # he looks at the old post until he has told them about it
        if self.sky in RAIN and key in SNOWED:
            return SNOWED[key]
        hour, day = self.life.hour(self.now), DAYS[key]
        return next((row for row in reversed(day) if hour >= row[0]), day[-1])[1:]

    def north_folk_of(self, key):
        if key not in self.n_folk:
            goal, doing, face = self.north_plan(key)
            self.n_folk[key] = dict(pos=center(*goal), goal=goal, path=[], doing=doing, face=face, moving=False)
        return self.n_folk[key]

    def north_folk_arrive(self):
        """After the walk over the bridge they are where the page has just drawn them."""
        for key, at in AFTER.items():
            self.north_folk_of(key).update(pos=center(*at), goal=at, path=[], doing='supper', face=0, moving=False)

    def north_outside(self, key):
        if key in (MUBO, TANG) and self.north_step() == 'walk':
            return False  # the page draws them on their way
        return self.north_folk_of(key)['doing'] != 'home'

    def north_people(self, z):
        """Nobody walks through them (field/somebody.py)."""
        if z == WIND:
            return [self.n_folk[k]['pos'] for k in self.n_folk if self.north_outside(k) and not self.n_folk[k]['moving']]
        return [center(*at) for who, room, at, _ in INDOORS.values() if room == z and not self.north_outside(who)]

    def north_folk_held(self, key):
        """Somebody talks to them, or is on the way to them."""
        return any(p and p[0] == key for p in self.panel) or any(
            w and tuple(w[1][:2]) == ('spot', key) for w in self.walk_to)

    def tick_north_folk(self, dt):
        """True while somebody sees one of them walk."""
        from activities.life import stroll_route
        seen = any(p['region'] == WIND and not self.offline[i] for i, p in enumerate(self.players))
        for key in PLACES:
            goal, doing, face = self.north_plan(key)
            who = self.north_folk_of(key)
            who['moving'] = False
            if goal != who['goal']:
                who['goal'], who['path'] = goal, None
            if who['path'] is None:
                who['path'] = (stroll_route(who['pos'], *goal, WIND) or []) if seen else []
                if not who['path']:
                    who['pos'] = center(*goal)
            if not who['path']:
                if doing != 'home' or not self.north_folk_held(key):
                    who.update(doing=doing, face=face)
                continue
            who['doing'] = 'walk'
            if self.north_folk_held(key):
                continue
            left = SPEED.get(key, WALK)*dt
            while who['path'] and left > 0:
                (u, v), (x, y) = who['path'][-1], who['pos']
                far = dist((x, y), (u, v))
                if far:
                    who['face'], who['moving'] = round(atan2(x-u, v-y)*4/pi) % 8, True
                if far <= left:
                    who['pos'] = who['path'].pop()
                    left -= far
                else:
                    who['pos'] = [x+(u-x)*left/far, y+(v-y)*left/far]
                    left = 0
        return seen and any(who['moving'] for who in self.n_folk.values())

    def north_folk_point(self, point):
        who = self.north_folk_of(point['id'])
        x, y = cell(who['pos'])
        point.update(x=x, y=y)
        return point

    def north_folk_view(self):
        """[who, x, y, face, whether they walk, what they do] of everybody outdoors."""
        out = []
        for key in PLACES:
            if key in self.north_egg_cast():
                if key == MUBO:
                    who = self.egg_scene['cast'][key]
                    out.append([key, round(who['pos'][0], 1), round(who['pos'][1], 1), who['face'], int(who['moving']), 'egg', 0])
            elif self.north_outside(key):
                who = self.north_folk_of(key)
                face = who['face']
                talks = next((p for i, p in enumerate(self.players) if self.panel[i] and self.panel[i][0] == key
                              and p['region'] == WIND), None)
                if talks:
                    face = direction(talks['pos'][0]-who['pos'][0], talks['pos'][1]-who['pos'][1])
                out.append([key, round(who['pos'][0], 1), round(who['pos'][1], 1), face, int(who['moving']), who['doing'], int(bool(talks))])
        return out

    def north_machamp(self):
        """The cell of Machamp: beside Mubo, on the side where he spends these hours, when it has stayed."""
        if self.north_evening():
            return 50, 6
        if self.north_step() == 'walk' and self.n_rest:
            return self.n_rest
        if self.north_step() != 'done' or STEP not in self.flags:
            return 30, 15
        return (34, 8) if 8 <= self.life.hour(self.now) < 14 and self.sky not in RAIN else (30, 15)

    def north_says(self, i, key):
        """What this person says now: the next of the lines for what they do."""
        doing = self.north_folk_of(key)['doing']
        lines = LINES[key].get(doing) or next(iter(LINES[key].values()))
        n = self.n_turn.get((i, key, doing), 0)
        self.n_turn[i, key, doing] = n+1
        return ((PEOPLE[key], lines[n % len(lines)]),)

    def north_indoor_panel(self, i, key, ticket):
        who = INDOORS[key][0]
        rows = self.page(ticket, lambda: ((PEOPLE[who], self.north_night(i, who)),))
        return self.story_panel(dict(ticket=ticket, id=key, title=PEOPLE[who], buttons=[], form='', level=0, text=self.tide_lines(rows)))

    def north_night(self, i, who):
        rows = NIGHT[who]
        n = self.n_turn[i, who, 'night'] = self.n_turn.get((i, who, 'night'), -1)+1
        line = rows[n % len(rows)]
        return say(line, n=self.north_snowmen()) if '{n}' in line else line


NIGHT = {
    MUBO: ('坐，坐。架子上都是给小棠刻的，一年一只，今年是第八只。', '那座小桥也是我做的。外头的断一次，我就在里头修一次。', '窗子对着北边。她熄了灯，我才睡。'),
    TANG: ('窗台上的纸爷爷都是我剪的！现在不用剪了，真的爷爷会走过来。', '外面一共{n}个雪人。睡觉前我要跟每一个说晚安。'),
    MOM: ('坐炉子边上。这条织完，给最大的那个围。', '她刚才还说不困，这会儿眼睛都睁不开了。'),
}
