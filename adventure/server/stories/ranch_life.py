"""Everyday life on the ranch: three small optional stories, three huts and their residents.
- Granny Mian's blanket lacks three balls of wool, scattered over hedges and posts. The player
decides who gets the finished blanket.
- The old sheepdog Damai counts the sheep every day and always misses one, because old Baitang has
moved to the herbalist to rest her leg. Her old bell strap tells him where she is.
- Xiaodou's letter to the father at sea is told in ranch_letter.py.
They do not depend on each other or on the main story (stories/ranch.py). There are no villains
and no battles. Progress is shared in flags as strings, each player gets the thanks, and the
journal is per player.
"""
from math import dist

from i18n import listing, say
from field.dialogue import ALONE, JOINT
from stories.episode import Episode
from stories import ranch_lines, scenes
from stories.ranch_eggs import BIRD, COUNT_HOME, DOGS, ranch_eggs
from stories.ranch_letter import (DAIRYMAID, FLOWN, KITE, KITE_KID, LETTER, REPLY, RanchLetter,
                                  letter_broken_off, letter_open, letter_sent, letter_turns_back)
from stories.ranch_stage import SHOWS, perform, staged_panel, trail, trail_time
from world.places import SPOTS
from world.regions import Z, center

RANCH = Z('ranch')
SHED = Z('room.wool_shed')
KENNEL = Z('room.dog_house')
DAIRY = Z('room.cheese_house')

WEAVER, SHEPHERD = 'farm_weaver', 'farm_shepherd'
DOG, EWE, BOARD = 'farm_dog', 'farm_ewe', 'farm_board'
WOOL = ('farm_wool0', 'farm_wool1', 'farm_wool2')
SCENERY = ('farm_well', 'farm_hay', 'farm_trough', 'farm_scarecrow')
# Progress: who has the blanket on, the shepherd's story, the bell rope, he is on his way, and the
# full count ("day:morning" on which he arrived; '1' in older saves).
BLANKET, HEARD, ROPE, COUNTED = 'farm_blanket', 'farm_heard', 'farm_rope', 'farm_counted'
RUN = 'farm_run'
# The finished blanket on its way to the sheep both chose: "lamb:0", with the seat that led the talk.
CARRY = 'farm_carry'
LAMB = 'ranch_sheep'  # drawn and told by ranch.py
LETS_GO = 8  # pixels: a step away from the blanket, as walkedOff() in web/ranch_people.js
PATIENCE = 60  # seconds one waits at the sheep before the blanket is sent over
CALLS = 10  # seconds between two calls to the one with the blanket
SLEEPERS = {LAMB: 'lamb', EWE: 'ewe'}
COVERED = {'lamb': '小卷往毯子底下拱了拱，尾巴尖亮了一下，睡得更沉了。',
           'ewe': '白糖低头闻了闻毯子，把下巴搁在上面，慢慢闭上了眼睛。'}
# Who gets the blanket is decided by both.
JOINT[WEAVER] = ('lamb', 'ewe')
ALONE.add(WEAVER)
# With all sheep counted, Damai moves next to Baitang.
DOG_HOME = (45, 31)
DOG_POST = (13, 25)
# He sniffs the strap, listens, nods a twelfth time, and only then runs.
DOG_WAIT, DOG_SPEED = 6.4, 118
DOG_PATH = trail(DOG_POST, DOG_HOME)
DOG_TIME = DOG_WAIT + trail_time(DOG_PATH, DOG_SPEED)
QINGHE = '青禾'

# Looks of the residents: [look, outfit].
LOOKS = {WEAVER: (3, 'granny'), SHEPHERD: (0, 'explorer'), DAIRYMAID: (3, 'baker'),
         KITE_KID: (5, 'fisher')}

STORY = {WEAVER, SHEPHERD, DAIRYMAID, KITE_KID, DOG, EWE, KITE, BOARD, *WOOL, *SCENERY}

VERBS = {DOG: '陪它坐坐', EWE: '看看它', KITE: '够风筝', BOARD: '看告示'}

WOOL_LINES = {
    WOOL[0]: '一团白羊毛勾在树篱上，底下的草被踩出一条窄窄的小路。看来有只羊天天从这儿抄近道。',
    WOOL[1]: '旧木桩上缠着一团羊毛，还带着一点静电。桩子被蹭得油光发亮，正好是羊背那么高。',
    WOOL[2]: '草丛里有个圆圆的窝，还是温的。羊毛厚厚地铺了一层，像是谁特意给自己垫的。',
}
SCENERY_LINES = {
    'farm_well': '井沿上并排放着两只木桶，一只大，一只小。小的那只桶底写着「小豆专用，别装太满」。',
    'farm_hay': '干草垛背风的一面陷下去一个坑。你把手伸进去摸了摸，摸出来半块啃过的饼干。',
    'farm_trough': '水槽边的泥地上全是小蹄印。有一排蹄印旁边，跟着一排大大的狗爪印，一步也没落下。',
    'farm_scarecrow': '稻草人披着一件旧雨衣，胸口的口袋里插着一朵刚摘的花。看样子天天有人来换。',
}


def register(places):
    spot = places.spot
    spot(WEAVER, SHED, 3, 5, '棉婆婆', 'story')
    spot(SHEPHERD, KENNEL, 3, 5, '老杜', 'story')
    spot(DAIRYMAID, DAIRY, 3, 5, '团嫂', 'story')
    spot(KITE_KID, RANCH, 39, 17, '小豆', 'story')
    spot(DOG, RANCH, *DOG_POST, '数羊的大麦', 'story', 'growlithe')
    spot(EWE, RANCH, 44, 29, '老羊白糖', 'story', 'mareep')
    spot(KITE, RANCH, 57, 32, '挂在树上的风筝', 'story')
    spot(BOARD, RANCH, 30, 21, '牧场告示板', 'story')
    spot(WOOL[0], RANCH, 7, 9, '树篱上的羊毛', 'story')
    spot(WOOL[1], RANCH, 36, 9, '木桩上的羊毛', 'story')
    spot(WOOL[2], RANCH, 22, 36, '草窝里的羊毛', 'story')
    spot('farm_well', RANCH, 24, 25, '牧场的水井', 'story')
    spot('farm_hay', RANCH, 41, 37, '干草垛', 'story')
    spot('farm_trough', RANCH, 10, 35, '饮水槽', 'story')
    spot('farm_scarecrow', RANCH, 56, 10, '稻草人', 'story')


def said(*rows):
    return tuple(rows)


class RanchLife(RanchLetter):
    def init_farm(self):
        self.init_letter()
        self.farm_run_ends = 0  # not saved: after a restart he has arrived
        self.farm_story = None  # ticket of the talk in which Old Du tells it all
        self.farm_warm = 0  # when the sheep has settled under the blanket, 0: nothing to tell
        # What each has been told on the ranch about the blanket: (holds it, the sheep is awake), or None.
        self.farm_here = [None, None]
        self.farm_hands = {}  # seat -> where they stand, while they lay it on
        self.farm_waiter = None  # [seat, since when] of whoever called from the sheep and still waits there
        self.farm_calls = 0  # when the one with the blanket was last called to the sheep
        self.farm_woven = None  # ticket of the talk right after the choice about the blanket

    def tick_farm(self):
        if RUN in self.flags and COUNTED not in self.flags and self.now >= self.farm_run_ends:
            self.farm_arrived()
        self.tick_waiter()
        self.farm_reminds()
        self.tick_hands()
        self.tick_letter()

    def farm_arrived(self):
        """Damai lies down beside Baitang. Only now does anybody know, and only now the thanks."""
        self.flags[COUNTED] = f'day:{self.egg_morning()}'
        self.farm_note('大麦闻了铃绳，点了第十二下头，一路跑到白糖身边。')
        for seat in self.farm_seats():
            gift = listing(self.stow(seat, item, qty) for item, qty in (('charm', 1), ('bread', 1)))
            line = say('{who}的谢礼：{gift}。', who='老杜', gift=gift)
            self.record(seat, line)
            self.notice(seat, line)

    def farm_settled(self):
        """Whether a night has passed since the two found each other: news takes that long."""
        way, _, day = str(self.flags.get(COUNTED, '')).partition(':')
        return bool(way) and not (way == 'day' and day.isdigit() and int(day) >= self.egg_morning())

    def farm_time(self):
        """What the flock is doing: out on the pasture, coming home, or asleep in the fold."""
        hour = self.life.hour(self.now)
        return 'home' if 17 <= hour < 18.5 else 'day' if 6.5 <= hour < 17 else 'night'

    def farm_visible(self, key):
        if key in WOOL:
            return key not in self.flags and BLANKET not in self.flags and CARRY not in self.flags
        if key == KITE:
            return KITE not in self.flags
        return True

    def farm_calling(self, key):
        """Whether to show an exclamation mark: something new to tell."""
        if key == KITE_KID:
            if LETTER in self.flags:
                return self.farm_replied() and REPLY not in self.flags
            return KITE in self.flags or not any(KITE_KID in s for s in self.seen)
        if key == WEAVER:
            return (BLANKET not in self.flags and CARRY not in self.flags
                    and (all(k in self.flags for k in WOOL)
                         or not any(WEAVER in s for s in self.seen)))
        if key == SHEPHERD:
            return HEARD not in self.flags
        if key == DOG:
            return ROPE in self.flags and RUN not in self.flags and COUNTED not in self.flags
        return False

    def farm_point(self, point):
        """A place for the client: look and position of a person, and the progress needed for
        drawing.
        """
        k = point['id']
        if k in LOOKS:
            look, outfit = LOOKS[k]
            point.update(trainer=look, outfit=outfit, verb='聊两句')
        elif k in VERBS:
            point['verb'] = VERBS[k]
        if self.farm_calling(k):
            point['call'] = True
        home = COUNTED in self.flags or RUN in self.flags  # the client shows the run itself
        if k == DOG and home:
            point.update(x=DOG_HOME[0], y=DOG_HOME[1], name='趴着的大麦')
            if COUNTED not in self.flags:
                point['flee'] = True  # on the run: nothing to press until he lies there
        if k in (DOG, KITE_KID):
            point['rain'] = ranch_lines.rains(self)  # somebody has put up an umbrella
        if k == EWE:
            self.farm_waits(point)
            point['blanket'] = self.flags.get(BLANKET) == 'ewe'
            point['rope'] = ROPE not in self.flags
        if k in (DOG, EWE):
            point['state'] = ('together' if home else
                              'strap' if ROPE in self.flags else 'waiting')
        if k == KITE_KID:
            self.letter_point(point)
        return point

    def farm_seats(self):
        return [0] if self.solo else [0, 1]

    def farm_note(self, text):
        for seat in self.farm_seats():
            self.record(seat, text)
        self.want_save = True

    def farm_gift(self, who, *items):
        """Each player gets the thanks; what does not fit into the bag becomes coins (stow)."""
        for seat in self.farm_seats():
            gift = listing(self.stow(seat, item, qty) for item, qty in items)
            self.record(seat, say('{who}的谢礼：{gift}。', who=who, gift=gift))
            self.big(seat, say('{who}的谢礼：{gift}', who=who, gift=gift))

    def farm_panel(self, i, key, ticket):
        name = SPOTS[key]['name']
        buttons = []
        if key in WOOL:
            rows, buttons = said(('旁白', WOOL_LINES[key])), [['take', '把羊毛收好']]
        elif key in SCENERY_LINES:
            rows = said(('旁白', SCENERY_LINES[key]))
        elif key == BOARD:
            rows = self.farm_board()
        elif key == WEAVER:
            rows, buttons = self.farm_weaver(ticket)
        elif key == SHEPHERD:
            rows = self.farm_shepherd(ticket)
        elif key == DOG:
            rows, buttons = self.farm_dog()
        elif key == EWE:
            rows, buttons = self.farm_ewe()
        elif key == KITE:
            rows = said(('旁白', '一只蓝风筝挂在树枝上，断了的线垂下来，尾巴上绑着一张折好的纸。'),
                        ('旁白', '纸上的字歪歪扭扭，「爸爸，牧场今天刮南风。小羊会站了。你那边刮什么风？」'),
                        ('B', '是写给爸爸的信。它本来要飞去哪儿呢？'))
            buttons = [['take', '把风筝取下来']]
        elif key == DAIRYMAID:
            rows = self.farm_dairy()
        else:
            rows, buttons = self.farm_kid(i, ticket)
        # The registered name of the place is descriptive; the panel uses the plain name.
        title = {DOG: '大麦', EWE: '白糖'}.get(key, name)
        return staged_panel(self, dict(ticket=ticket, id=key, title=title, buttons=buttons,
                                       form=SPOTS[key]['form'], level=0), rows)

    def farm_board(self):
        rows = []
        if BLANKET not in self.flags and CARRY not in self.flags:
            rows.append(('旁白', '一张纸条写着「捡到羊毛的，请送到西边羊毛棚。棉婆婆」。'))
        if COUNTED not in self.flags:
            rows.append(('旁白', '另一张写着「大麦要是坐在西边路口不肯回来，别赶它，来东边小屋叫我。老杜」。'))
        if KITE in self.flags and LETTER not in self.flags:
            rows.append(('旁白', '最低的那张上，蜡笔写的「找风筝」划掉了，旁边画了三个牵着手的小人。'))
        elif LETTER not in self.flags:
            rows.append(('旁白', '最低的那张是蜡笔写的，「找风筝！！蓝色的！！小豆，在奶酪坊附近」。'))
        if not rows:
            rows.append(('旁白', '旧的纸条都揭掉了，只留下一张新的，「谢谢路过的训练家。奶酪坊随时有热牛奶」。'))
        return tuple(rows)

    def farm_weaver(self, ticket):
        have = sum(k in self.flags for k in WOOL)
        given = self.flags.get(BLANKET)
        if given:
            whose = '小卷' if given == 'lamb' else '白糖'
            return said(('棉婆婆', say('毯子盖在{whose}身上，正合适。我织了四十年，就数这条最软。', whose=whose)),
                        ('棉婆婆', '剩下的线头我没扔，留着给你们补袖口。')), []
        whom = self.farm_carried()
        if whom:
            if ticket == self.farm_woven:
                return said(('棉婆婆', say('给{whose}，好。我腿脚慢，你们替我盖上去吧，手轻一点。',
                                       whose='小卷' if whom == 'lamb' else '白糖')),
                            ('旁白', '毯子抱在怀里，比看着还要沉一点，也暖一点。'),
                            ('棉婆婆', self.farm_where(whom))), []
            return said(('棉婆婆', '毯子还抱着呢？抱着吧，不急。' if whom == 'lamb' and self.farm_awake() else
                         '毯子还抱着呢？不急，小卷睡得沉，你们轻轻盖上就好。' if whom == 'lamb' else
                         '毯子还抱着呢？不急，白糖总在那儿歇腿，你们轻轻盖上就好。'),
                        ('棉婆婆', self.farm_where(whom))), []
        if have == len(WOOL):
            return said(('棉婆婆', '三团都齐了！坐炉子边上去，暖暖脚，这边角几针就好。'),
                        ('旁白', '梭子来来回回，窗口的光挪了一小格。棉婆婆咬断线头，把毯子抖开。'),
                        ('棉婆婆', '好了。这里头一共十二团毛，全牧场的羊都有份。'),
                        ('棉婆婆', '小卷老在外头睡着，白糖的腿又怕凉。毯子只有一条，你们说，给谁？')), [
                            ['lamb', '给爱打盹的小卷'], ['ewe', '给腿怕凉的白糖']]
        if have:
            return said(('棉婆婆', '收到一团了，还差两团。' if have == 1 else '收到两团了，还差一团。'),
                        ('棉婆婆', '羊爱往哪儿蹭，毛就掉在哪儿。西北的树篱、北边的旧木桩、南边的草窝，都去瞧瞧。')), []
        return said(('棉婆婆', '哎呀，淋着了没有？羊毛堆里钻一钻，比什么毛巾都管用。' if ranch_lines.rains(self)
                     else '哎呀，手这么凉！快进来，把门带上，别让风把毛吹跑了。'),
                    ('棉婆婆', '我在织一条毯子，每只羊出一团毛，攒了九团。剩下那三只啊，见了我的剪子就跑。'),
                    ('A', '那它们的毛怎么办？'),
                    ('棉婆婆', '不剪。它们自己会蹭掉的。西北的树篱、北边的旧木桩、南边的草窝，路过时帮我瞧一眼吧。')), []

    def farm_shepherd(self, ticket):
        if self.farm_settled():
            return said(('老杜', '哼。路口不坐了，家也不回了。'),
                        ('老杜', '……饭我端过去了。两只碗。那只老羊看着它吃，它才肯吃。'),
                        ('老杜', '呼噜还是那么响。隔着半个牧场，我都听得见。……睡得着，挺好。'))
        if COUNTED in self.flags or RUN in self.flags:
            return said(('老杜', '我在窗口看见了。那条傻狗，尾巴都跑直了。它多少年没这么跑过了。'),
                        ('老杜', '……碗。我得找两只碗。'))
        if ROPE in self.flags:
            return said(('老杜', '这是白糖的铃绳！我怎么没想到呢。'),
                        ('老杜', '话它听不懂，味道它认得。快拿去给大麦闻闻。'))
        if HEARD in self.flags and ticket != self.farm_story:
            return said(('老杜', '还能怎么样。它坐它的路口，白糖在草药房后头养它的腿。'),
                        ('老杜', '你们要是过去，替我看看那只老羊。……我就问问，没别的。'))
        if ranch_lines.rains(self):
            return said(('老杜', '这么大的雨，它还坐在路口数羊？……数得完才怪，白糖在草药房养腿呢，回不来的。'),
                        ('老杜', '伞是我插在它边上的。你们可别说是我。'),
                        ('B', '它好像知道。'),
                        ('老杜', '……去去去。你们要是路过草药房，替我看看那只老羊。'))
        return said(('老杜', '从西边来的？准看见我家那条傻狗了。是不是又坐在路口数羊？'),
                    ('A', '它数到一半就停了，好像少了一只。' if any(DOG in row for row in self.seen)
                     else '路口那只？我们还以为它在等人。'),
                    ('老杜', '没少。白糖老了，腿走不动，青禾接去草药房后头养着了。原来十二只，现在回棚的就十一只。'),
                    ('老杜', '我跟它说了八百遍，还指给它看。它摇摇尾巴，第二天照样去等。你说傻不傻。'),
                    ('B', '它不是没听懂，是还没见到白糖。'),
                    ('老杜', '……去去去，小孩子懂什么。你们要是路过草药房，替我看看那只老羊。'))

    def farm_dog(self):
        if COUNTED in self.flags:
            extra = '毯子的一角搭在大麦背上。' if self.flags.get(BLANKET) == 'ewe' else ''
            return said(('旁白', listing(['大麦趴在白糖旁边，下巴搁在爪子上。', extra], '')),
                        ('旁白', '有羊从坡上走过去，它抬一下眼皮，点点头，又闭上了。')), []
        if ROPE in self.flags:
            return said(('旁白', '大麦还坐在路口。你一走近，它的鼻子忽然动了动，盯住了你的口袋。')), [['give', '把铃绳给它闻闻']]
        if ranch_lines.rains(self):
            first = '下着雨，不知道谁在路口插了把伞。老卡蒂狗坐在伞底下，点一下头，又点一下。'
            return said(('旁白', first), ('旁白', '点到第十一下，它停住了，伸出头去朝路上望了望，鼻子湿了，又缩回来。'),
                        ('B', '它在数羊。还差一只没回来。')), []
        first = {'home': '一只老卡蒂狗坐在路口，看着羊群往回走。每过去一只，它就点一下头。',
                 'day': '一只老卡蒂狗坐在路口，望着坡下吃草的羊。望一只，点一下头。',
                 'night': '羊都进圈睡了。老卡蒂狗还坐在路口，对着羊圈，一下一下地点头。'}
        return said(('旁白', first[self.farm_time()]),
                    ('旁白', '点到第十一下，它停住了，站起来朝路上望了望，又坐下。'),
                    ('B', '它在数羊。还差一只没回来。')), []

    def farm_ewe(self):
        if COUNTED in self.flags:
            return said(('旁白', '白糖嚼着干草，隔一会儿就往旁边蹭一蹭，看看大麦还在不在。')), []
        warm = self.flags.get(BLANKET) == 'ewe'
        if ROPE in self.flags:
            return said(('旁白', '白糖身上盖着棉婆婆织的毯子，一直朝西边的路口看。' if warm
                         else '白糖一直朝西边的路口看。')), []
        rows = [('旁白', '一只老咩利羊卧在干草上，身上盖着棉婆婆织的毯子，后腿缠着青禾包的布条。' if warm
                 else '一只老咩利羊卧在干草上，后腿缠着青禾包的布条。')]
        if HEARD not in self.flags:
            return tuple(rows)+(('旁白', '它脖子上系着一截旧铃绳，铃铛早就掉了。'),), []
        rows += [('A', '你就是白糖吧？大麦还在路口等你呢。'),
                 ('旁白', '听见「大麦」两个字，它一下抬起了头。', 'ewe:up'),
                 ('旁白', '它低头蹭了又蹭，把脖子上的旧铃绳蹭了下来，推到你脚边。', 'ewe:rope')]
        return tuple(rows), [['take', '收下铃绳，带给大麦']]

    def farm_resolve(self, i, key, cmd):
        s = self.nearest(i, key)
        if not s or dist(self.players[i]['pos'], center(s['x'], s['y'])) > 46:
            return
        if key in WOOL and cmd == 'take' and key not in self.flags:
            self.flags[key] = '1'
            left = sum(k not in self.flags for k in WOOL)
            for seat in self.farm_seats():
                self.notice(seat, say('收好一团羊毛，还差 {left} 团', left=left) if left
                            else '三团羊毛都齐了，去羊毛棚找棉婆婆吧')
            self.farm_note('捡到一团羊毛。' if left else '三团羊毛都齐了，可以交给棉婆婆。')
        elif (key == WEAVER and cmd in ('lamb', 'ewe') and BLANKET not in self.flags
              and CARRY not in self.flags and all(k in self.flags for k in WOOL)):
            self.flags[CARRY] = f'{cmd}:{i}'
            self.farm_note('棉婆婆织好了毯子，我们说好送给小卷。得亲手替它盖上。' if cmd == 'lamb'
                           else '棉婆婆织好了毯子，我们说好送给白糖。得亲手替它盖上。')
            self.farm_woven = self.ticket+1  # the panel opened next
            self.tide_open(i, key)
            self.farm_gift('棉婆婆', ('snack', 2))
        elif key == EWE and cmd == 'take' and HEARD in self.flags and ROPE not in self.flags:
            self.flags[ROPE] = '1'
            self.farm_note('白糖把旧铃绳给了我们，带去给路口的大麦。')
            self.share(i, '收下了白糖的旧铃绳')
        elif key == DOG and cmd == 'give' and ROPE in self.flags and RUN not in self.flags and COUNTED not in self.flags:
            # No words here: the strap, one more nod, and he runs. It counts when he is there.
            self.flags[RUN] = '1'
            self.farm_run_ends = self.now+DOG_TIME+1
            self.want_save = True
            perform(self, 'strap', path=DOG_PATH, wait=DOG_WAIT, speed=DOG_SPEED, seat=i)
        elif key == KITE and cmd == 'take' and KITE not in self.flags:
            self.flags[KITE] = '1'
            self.farm_note('在东南边的树上找到了小豆的风筝，信还绑在上面。')
            perform(self, 'kite', seat=i)
            self.share(i, '取下了小豆的风筝')
        elif key == KITE_KID:
            self.letter_resolve(i, cmd)

    def farm_met(self, i, key):
        """Progress recorded when a panel opens."""
        if key == SHEPHERD and HEARD not in self.flags:
            self.flags[HEARD] = '1'
            self.farm_story = self.ticket
            self.farm_note('老杜说，大麦在等老羊白糖。白糖在草药房旁边养腿。')
        elif key == KITE_KID:
            self.letter_met()

    # ---- The blanket on its way ----
    def farm_carried(self):
        """For whom the blanket is that the two carry, or None."""
        whom = str(self.flags.get(CARRY, '')).partition(':')[0]
        return whom if whom in COVERED and BLANKET not in self.flags else None

    def farm_bearer(self):
        """The seat that has it in its arms, or None. Whoever led the talk; the friend while that one is
        offline, or away from the ranch where the friend is."""
        if not self.farm_carried():
            return None
        i = int(self.flags[CARRY].endswith(':1') and not self.solo)
        here = [not self.offline[n] and self.players[n]['region'] in (RANCH, SHED) for n in (0, 1)]
        return 1-i if not self.solo and here[1-i] and not here[i] else i

    def farm_awake(self):
        """Whether Xiaojuan is up, until Amu has it back."""
        return 'ranch_lost' in self.flags and 'ranch_fraud' not in self.flags

    def farm_where(self, whom):
        if whom == 'ewe':
            return '白糖在草药房后头，躺在干草上的那只就是。'
        if self.farm_awake():
            return '小卷这会儿醒着呢。等阿牧领它回了家，它打起盹来，再替它盖上。'
        return ('小卷在牧人小屋边上打盹，跟着阿牧就找着了。' if 'ranch_fraud' in self.flags else
                '小卷在南边草地上打盹，头顶撑着小纸伞的那只就是。')

    def farm_waits(self, point):
        """The sheep the blanket is for shows it."""
        if SLEEPERS[point['id']] == self.farm_carried() and not point.get('awake'):
            point.update(call=True, verb='盖上毯子')

    def farm_decorate(self, i, spots):
        """Whoever stands at the sheep without the blanket reads what is missing."""
        bearer = self.farm_bearer()
        for s in spots:
            if (bearer not in (None, i) and SLEEPERS.get(s['id']) == self.farm_carried() and not s.get('awake')
                    and not self.farm_near(bearer, s)):
                s['verb'] = '等好友抱毯子来'

    def farm_near(self, seat, s):
        p = self.players[seat]
        return (p['region'] == RANCH and not self.offline[seat]
                and dist(p['pos'], center(s['x'], s['y'])) < 80)

    def farm_free(self, seat):
        """Whether this trainer has both hands for the blanket."""
        return not (self.fights[seat] or self.results[seat] or self.panel[seat] or self.rest[seat]
                    or self.life.lines[seat] or self.life.talk[seat] or self.players[seat].get('ride'))

    def farm_calls_over(self, i, bearer, s):
        """The blanket is not here yet: says so to both, so that nobody waits without knowing."""
        if not self.farm_waiter or self.farm_waiter[0] != i:
            self.farm_waiter = [i, self.now]
        who, whose = self.players[i]['name'], '小卷' if s['id'] == LAMB else '白糖'
        if self.farm_near(bearer, s):
            self.notice(i, scenes.BUSY)
            line = (say('{who}在等你呢。下马来，一起盖上吧。', who=who) if self.players[bearer].get('ride') else
                    say('{who}在等你呢。收了鱼竿，一起盖上吧。', who=who) if self.life.lines[bearer] else
                    say('{who}在等你呢。起来吧，一起把毯子盖上。', who=who) if self.rest[bearer] else
                    say('{who}在等你呢。这边说完了，就一起盖上吧。', who=who))
        else:
            self.notice(i, say('毯子在{who}怀里呢。等{who}抱过来，再一起盖上。', who=self.players[bearer]['name']))
            line = say('{who}在{whose}身边等着，把毯子抱过去吧。', who=who, whose=whose)
        if self.now >= self.farm_calls and not (self.fights[bearer] or self.results[bearer]):
            self.farm_calls = self.now+CALLS
            self.notice(bearer, line)

    def tick_waiter(self):
        """Nobody waits for ever for a friend who is away from the keys or does not come: their partner
        brings the blanket over."""
        if not self.farm_waiter:
            return
        i, since = self.farm_waiter
        whom, bearer = self.farm_carried(), self.farm_bearer()
        s = next((s for s in self.locations(RANCH) if SLEEPERS.get(s['id']) == whom), None) if whom else None
        if (not s or s.get('awake') or bearer == i or not self.farm_near(i, s)
                or self.farm_near(bearer, s) and self.farm_free(bearer)):
            self.farm_waiter = None
            return
        if self.now-since < PATIENCE or not self.farm_free(i):
            return
        self.farm_waiter = None
        self.flags[CARRY] = f'{whom}:{i}'
        self.want_save = True
        whose = '小卷' if whom == 'lamb' else '白糖'
        self.notice(i, say('{who}的伙伴把毯子驮过来了。{whose}等着呢，替它盖上吧。',
                           who=self.players[bearer]['name'], whose=whose))
        self.notice(bearer, say('你的伙伴把毯子给{who}送过去了。忙完了，也来看看{whose}吧。',
                                who=self.players[i]['name'], whose=whose))
        # Both have just heard who has it.
        self.farm_here = [(seat == i, False) for seat in (0, 1)]

    def farm_cover(self, i, key):
        """Laid over the sheep: no words, only the hands and the sheep. Either of the two begins it, but
        whoever has the blanket must be there. True when handled here."""
        whom, s = SLEEPERS.get(key), self.nearest(i, key)
        if not whom or whom != self.farm_carried() or not s or s.get('awake'):
            return False
        seats = [seat for seat in self.farm_seats()
                 if seat == i or self.farm_near(seat, s) and self.farm_free(seat)]
        bearer = self.farm_bearer()
        if bearer not in seats:
            self.farm_calls_over(i, bearer, s)
            return True
        for seat in seats:
            self.stop(seat)
            self.farm_hands[seat] = list(self.players[seat]['pos'])
        self.flags[BLANKET] = whom
        self.flags.pop(CARRY)
        self.farm_note('毯子轻轻盖在了小卷身上。它没醒，往里头拱了拱。' if whom == 'lamb' else
                       '毯子轻轻盖在了白糖身上。它闻了闻，把下巴搁了上去。')
        perform(self, 'blanket', id=key, spot=[s['x'], s['y']],
                seats=[seat in seats for seat in (0, 1)])
        self.farm_warm = self.now+SHOWS['blanket']
        return True

    def farm_holds(self, i):
        """Both hands are at the blanket, until it lies well or they take a step."""
        return '嘘，先等它睡稳。' if i in self.farm_hands and self.now < self.farm_warm else ''

    def tick_hands(self):
        for seat, pos in list(self.farm_hands.items()):
            p = self.players[seat]
            if (self.now >= self.farm_warm or self.offline[seat] or p['region'] != RANCH
                    or dist(p['pos'], pos) > LETS_GO):
                del self.farm_hands[seat]

    def farm_reminds(self):
        """Whoever is on the ranch hears once who has the blanket and where it goes, and again when that
        changes; the words about it come when it lies there."""
        if self.farm_warm and self.now >= self.farm_warm:
            self.farm_warm = 0
            for seat in self.farm_seats():
                self.notice(seat, COVERED[self.flags[BLANKET]])
        whom, bearer = self.farm_carried(), self.farm_bearer()
        for seat in self.farm_seats():
            here = self.players[seat]['region'] == RANCH and not self.offline[seat]
            news = (seat == bearer, whom == 'lamb' and self.farm_awake()) if whom and here else None
            if news and news != self.farm_here[seat]:
                if self.panel[seat] or self.busy(seat):
                    continue  # after the talk
                holds = '毯子抱好了。' if seat == bearer else say(
                    '毯子在{who}怀里。', who=self.players[bearer]['name'])
                self.notice(seat, listing([holds, self.farm_where(whom)], ''))
            self.farm_here[seat] = news

    def farm_visit(self, i, key):
        """Nobody can sit down with a dog on the run."""
        if key != DOG or RUN not in self.flags or COUNTED in self.flags:
            return False
        self.notice(i, '大麦跑起来了！')
        return True

    def farm_talk(self, i, resident):
        """Qinghe looks after Baitang, and tells once how the two old friends are doing."""
        from activities.life import PEOPLE  # which imports the world this module registers in
        if PEOPLE[resident][0] != QINGHE or not self.farm_settled() or 'farm_nurse' in self.seen[i]:
            return False
        self.seen[i]['farm_nurse'] = 1
        self.tell(i, ((QINGHE, '白糖今天自己走了七步。七步！昨天才五步呢。'),
                      (QINGHE, '大麦在前头走两步，回头等一等，再走两步。我那些药，还没它管用。')), QINGHE, both=False)
        return True


def egg_open(egg):
    """When an easter egg may begin. The counting comes back every evening once it has been seen."""
    def count(f):
        # With the strap in the bag, giving it to him comes first. At night no sheep goes by.
        home, when = COUNTED in f.flags, f.farm_time()
        if home != (egg == COUNT_HOME) or not home and ROPE in f.flags or when == 'night':
            return False
        takes = {'any'} if home else {DOGS[p['lead']] for p in f.players
                                      if p['region'] == RANCH and p['lead'] in DOGS}
        fresh = not f.egg_seen(egg) or any(not f.egg_seen(egg, take) for take in takes)
        return fresh or when == 'home'
    return letter_open if egg == BIRD else count


EGGS = ranch_eggs(DOG, EWE, KITE_KID, DOG_HOME, egg_open, letter_sent, letter_turns_back,
                   letter_broken_off)

# Character cards (format in people.py).
CARDS = {
    WEAVER: dict(name='棉婆婆', look=LOOKS[WEAVER], zone=RANCH, line='不剪。它们自己会蹭掉的。', moments=[
        (BLANKET, 'lamb', '用我们捡来的羊毛织好毯子，盖在了小卷身上。'),
        (BLANKET, 'ewe', '用我们捡来的羊毛织好毯子，盖在了白糖身上。'),
    ]),
    SHEPHERD: dict(name='老杜', look=LOOKS[SHEPHERD], zone=RANCH, line='话它听不懂，味道它认得。', moments=[
        (HEARD, '跟我们讲了大麦每天在路口等谁。'),
        (COUNTED, '嘴上说那条狗真傻，转身就翻出两只碗，给它和白糖送饭去了。'),
    ]),
    DOG: dict(name='大麦', look='growlithe', zone=RANCH, line='（点一下头，数一只羊）', moments=[
        (HEARD, '每天数到第十一只就停下，坐在路口等。'),
        (COUNTED, '闻了闻铃绳，点了第十二下头，跑去找白糖了。'),
    ]),
    EWE: dict(name='白糖', look='mareep', zone=RANCH, line='（往旁边蹭一蹭，看看大麦在不在）', moments=[
        (ROPE, '听见大麦的名字，把旧铃绳推到了我们脚边。'),
        (COUNTED, '大麦找来了，两个老朋友又趴在一起。'),
        (BLANKET, 'ewe', '腿怕凉，现在有毯子盖了。'),
    ]),
    KITE_KID: dict(name='小豆', look=LOOKS[KITE_KID], zone=RANCH, line='亮三下，就是“看见了”！', moments=[
        (KITE, '写给爸爸的信飞上了树，我们帮忙取了下来。'),
        (LETTER, 'fly', '和我们一起接上长线，把信放上了天。'),
        (LETTER, 'mail', '把信交给我们，托乔叔捎上了邮船。'),
        (LETTER, 'bird', '问我们会飞的伙伴认不认识他爸爸，把信交给了它。'),
        (REPLY, '收到了爸爸的回音。'),
    ]),
    DAIRYMAID: dict(name='团嫂', look=LOOKS[DAIRYMAID], zone=RANCH, line='杯子在架子上，别用最小的那只。', moments=[
        (LETTER, '谢谢我们帮小豆寄信，锅里总给我们留着热牛奶。'),
    ]),
}


EPISODE = Episode(
    'ranch_life', RanchLife,
    start=lambda f: f.init_farm(),
    tick=lambda f, dt: f.tick_farm(),
    talk=lambda f, i, resident: f.farm_talk(i, resident),
    line=ranch_lines.line,
    register=register,
    places=frozenset(STORY),
    talks=frozenset(STORY),
    visible=lambda f, key: f.farm_visible(key),
    visit=lambda f, i, key, s: f.farm_visit(i, key),
    touch=lambda f, i, key: f.farm_cover(i, key),
    decorate=lambda f, i, spots: f.farm_decorate(i, spots),
    hands=lambda f, i: f.farm_holds(i),
    busy=lambda f, i: bool(f.farm_holds(i)),
    away=lambda f, i: f.letter_away(i),
    point=lambda f, point: f.farm_point(point),
    opened=lambda f, i, key: f.farm_met(i, key),
    panel=lambda f, i, key, ticket: f.farm_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.farm_resolve(i, key, cmd),
    eggs=EGGS,
    cards=CARDS)
