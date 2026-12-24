"""Everyday life on the ranch: three small optional stories, three huts and their residents.
- Granny Mian's blanket lacks three balls of wool, scattered over hedges and posts. The player
decides who gets the finished blanket.
- The old sheepdog Damai counts the sheep every day and always misses one, because old Baitang has
moved to the herbalist to rest her leg. Her old bell strap tells him where she is.
- Xiaodou's letter to her father at sea flew away with her kite. The player lets it fly or takes
it to the lighthouse, and an answer comes the next day.
They do not depend on each other or on the main story (stories/ranch.py). There are no villains
and no battles. Progress is shared in flags as strings, each player gets the thanks, and the
journal is per player.
"""
from math import dist

from i18n import listing, say
from field.dialogue import ALONE, JOINT
from stories.episode import Episode
from stories import ranch_lines
from stories.ranch_eggs import BIRD, COUNT_HOME, DOGS, ranch_eggs
from stories.ranch_stage import perform, staged_panel, trail, trail_time
from world.places import SPOTS
from world.regions import Z, center

RANCH = Z('ranch')
SHED = Z('room.wool_shed')
KENNEL = Z('room.dog_house')
DAIRY = Z('room.cheese_house')

WEAVER, SHEPHERD, DAIRYMAID, KITE_KID = 'farm_weaver', 'farm_shepherd', 'farm_dairy', 'farm_kid'
DOG, EWE, KITE, BOARD = 'farm_dog', 'farm_ewe', 'farm_kite', 'farm_board'
WOOL = ('farm_wool0', 'farm_wool1', 'farm_wool2')
SCENERY = ('farm_well', 'farm_hay', 'farm_trough', 'farm_scarecrow')
# Progress: who got the blanket, the shepherd's story, the bell rope, the full count, how the
# letter was sent ("way:day"), and the answer.
BLANKET, HEARD, ROPE, COUNTED = 'farm_blanket', 'farm_heard', 'farm_rope', 'farm_counted'
LETTER, REPLY = 'farm_letter', 'farm_reply'
FLOWN = 'farm_bird'  # form of the partner that carried the letter
# Who gets the blanket and how the letter travels are decided by both.
JOINT.update({WEAVER: ('lamb', 'ewe'), KITE_KID: ('fly', 'mail')})
ALONE.update((WEAVER, KITE_KID))
# With all sheep counted, Damai moves next to Baitang.
DOG_HOME = (45, 31)
DOG_POST = (13, 25)
# He sniffs the strap, listens, nods a twelfth time, and only then runs.
DOG_WAIT, DOG_SPEED = 6.4, 118
DOG_PATH = trail(DOG_POST, DOG_HOME)
DOG_TIME = DOG_WAIT + trail_time(DOG_PATH, DOG_SPEED)
QINGHE = '青禾'

# Looks of the residents: [look, outfit].
LOOKS = {WEAVER: (7, 'purple_dress'), SHEPHERD: (0, 'explorer'), DAIRYMAID: (3, 'baker'),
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


class RanchLife:
    def init_farm(self):
        self.farm_tale = None
        self.farm_later = []  # [time, seat, line]: thanks that wait until a scene is over

    def tick_farm(self):
        for row in [r for r in self.farm_later if r[0] <= self.now]:
            self.farm_later.remove(row)
            self.notice(row[1], row[2])

    def farm_time(self):
        """What the flock is doing: out on the pasture, coming home, or asleep in the fold."""
        hour = self.life.hour(self.now)
        return 'home' if 17 <= hour < 18.5 else 'day' if 6.5 <= hour < 17 else 'night'

    def farm_visible(self, key):
        if key in WOOL:
            return key not in self.flags and BLANKET not in self.flags
        if key == KITE:
            return KITE not in self.flags
        return True

    def farm_letter(self):
        """How and on which day the letter was sent, or (None, 0)."""
        how, _, day = str(self.flags.get(LETTER, '')).partition(':')
        return (how, int(day)) if how and day.isdigit() else (None, 0)

    def farm_replied(self):
        how, day = self.farm_letter()
        return bool(how) and self.life.day(self.now) > day

    def farm_calling(self, key):
        """Whether to show an exclamation mark: something new to tell."""
        if key == KITE_KID:
            if LETTER in self.flags:
                return self.farm_replied() and REPLY not in self.flags
            return KITE in self.flags or not any(KITE_KID in s for s in self.seen)
        if key == WEAVER:
            return (BLANKET not in self.flags
                    and (all(k in self.flags for k in WOOL)
                         or not any(WEAVER in s for s in self.seen)))
        if key == SHEPHERD:
            return HEARD not in self.flags
        if key == DOG:
            return ROPE in self.flags and COUNTED not in self.flags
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
        if k == DOG and COUNTED in self.flags:
            point.update(x=DOG_HOME[0], y=DOG_HOME[1], name='趴着的大麦')
        if k in (DOG, KITE_KID):
            point['rain'] = ranch_lines.rains(self)  # somebody has put up an umbrella
        if k == EWE:
            point['blanket'] = self.flags.get(BLANKET) == 'ewe'
            point['rope'] = ROPE not in self.flags
        if k in (DOG, EWE):
            point['state'] = ('together' if COUNTED in self.flags else
                              'strap' if ROPE in self.flags else 'waiting')
        if k == KITE_KID:
            how = self.farm_letter()[0]
            point['kite'] = how == 'fly' and not self.farm_replied()
            if how == 'bird':
                point['button'] = REPLY in self.flags
                form = self.flags.get(FLOWN)
                if (self.farm_replied() and (REPLY not in self.flags or self.farm_tale in
                                             [p[1] for p in self.panel if p])
                    and form not in [p.get('lead') for p in self.players]):
                    point['bird'] = form
            # Waiting for the kite, holding it, or done with it.
            point['state'] = 'sent' if how else 'found' if KITE in self.flags else 'waiting'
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

    def farm_quiet_gift(self, who, wait, *items):
        """The same, but said at the edge of the screen, and only when the scene is over."""
        for seat in self.farm_seats():
            gift = listing(self.stow(seat, item, qty) for item, qty in items)
            line = say('{who}的谢礼：{gift}。', who=who, gift=gift)
            self.record(seat, line)
            self.farm_later.append([self.now+wait, seat, line])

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
            rows, buttons = self.farm_weaver()
        elif key == SHEPHERD:
            rows = self.farm_shepherd()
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
            rows, buttons = self.farm_kid(ticket)
        # The registered name of the place is descriptive; the panel uses the plain name.
        title = {DOG: '大麦', EWE: '白糖'}.get(key, name)
        return staged_panel(self, dict(ticket=ticket, id=key, title=title, buttons=buttons,
                                       form=SPOTS[key]['form'], level=0), rows)

    def farm_board(self):
        rows = []
        if BLANKET not in self.flags:
            rows.append(('旁白', '一张纸条写着「捡到羊毛的，请送到西边羊毛棚。棉婆婆」。'))
        if COUNTED not in self.flags:
            rows.append(('旁白', '另一张写着「大麦要是坐在西边路口不肯回来，别赶它，来东边小屋叫我。老杜」。'))
        if LETTER not in self.flags:
            rows.append(('旁白', '最低的那张是蜡笔写的，「找风筝！！蓝色的！！小豆，在奶酪坊附近」。'))
        if not rows:
            rows.append(('旁白', '旧的纸条都揭掉了，只留下一张新的，「谢谢路过的训练家。奶酪坊随时有热牛奶」。'))
        return tuple(rows)

    def farm_weaver(self):
        have = sum(k in self.flags for k in WOOL)
        given = self.flags.get(BLANKET)
        if given:
            whose = '小卷' if given == 'lamb' else '白糖'
            return said(('棉婆婆', say('毯子盖在{whose}身上，正合适。我织了四十年，就数这条最软。', whose=whose)),
                        ('棉婆婆', '剩下的线头我没扔，留着给你们补袖口。')), []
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

    def farm_shepherd(self):
        if COUNTED in self.flags:
            return said(('老杜', '哼。路口不坐了，家也不回了。'),
                        ('老杜', '……饭我端过去了。两只碗。那只老羊看着它吃，它才肯吃。'),
                        ('老杜', '呼噜还是那么响。隔着半个牧场，我都听得见。……睡得着，挺好。'))
        if ROPE in self.flags:
            return said(('老杜', '这是白糖的铃绳！我怎么没想到呢。'),
                        ('老杜', '话它听不懂，味道它认得。快拿去给大麦闻闻。'))
        if ranch_lines.rains(self):
            return said(('老杜', '这么大的雨，它还坐在路口数羊？……数得完才怪，白糖在草药房养腿呢，回不来的。'),
                        ('老杜', '伞是我插在它边上的。你们可别说是我。'),
                        ('B', '它好像知道。'),
                        ('老杜', '……去去去。你们要是路过草药房，替我看看那只老羊。'))
        return said(('老杜', '从西边来的？准看见我家那条傻狗了。是不是又坐在路口数羊？'),
                    ('A', '它数到一半就停了，好像少了一只。'),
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

    def farm_dairy(self):
        how, _ = self.farm_letter()
        if how == 'bird' and self.farm_replied():
            if REPLY not in self.flags:
                return said(('团嫂', '窖门口那只飞累的，我给它盖了块擦奶酪的布。脚上系着东西呢，快叫小豆去看。'))
            return said(('团嫂', '小豆让我把那颗扣子缝在他袖子上。左边，跟他爸爸少的那颗一边。'),
                        ('团嫂', '锅里有热牛奶，自己倒。杯子在架子上，别用最小的那只，那是小豆的。'))
        if self.farm_replied():
            return said(('团嫂', '小豆今天多吃了一碗饭。说要快点长高，下次自己爬树取风筝。'),
                        ('团嫂', '锅里有热牛奶，自己倒。杯子在架子上，别用最小的那只，那是小豆的。'))
        if how:
            return said(('团嫂', '信送出去了？谢谢你们。这孩子一晚上跑出去看了三回天。'))
        return said(('团嫂', '鞋底蹭一蹭再进来。……算了算了，先进来，喝口热牛奶。' if ranch_lines.rains(self)
                     else '小心脚下，刚拖过地。奶酪还要再放两个月，现在只有热牛奶。'),
                    ('团嫂', '门口那个是我家小豆。他爸爸跟船出海了，他一刮南风就写信，绑在风筝上。'),
                    ('团嫂', '昨天线断了，风筝往东南飞了。他站在那儿等它自己飞回来，怎么叫都不进屋。'))

    def farm_kid(self, ticket):
        how, _ = self.farm_letter()
        if how == 'bird':
            if not self.farm_replied():
                return said(('小豆', '它飞得比风筝还高！！它认得路的，我看出来了！', 'kid:look')), []
            if ticket == self.farm_tale:
                return said(('旁白', '奶酪窖门口，它累得睡着了。脚上系着一颗船员的扣子。'),
                            ('小豆', '是爸爸的！！他左边袖子老是少一颗！！', 'kid:jump')), []
            return said(('小豆', '扣子缝在我袖子上啦！等爸爸回来，我还给他。', 'kid:point')), []
        if how and self.farm_replied():
            if how == 'fly':
                return said(('小豆', '昨天晚上海那边有盏灯，亮了三下！妈妈说是船灯。'),
                            ('小豆', '三下就是「看见了」。我跟爸爸说好的！')), []
            return said(('小豆', '乔叔托人捎信回来了！你看你看！'),
                        ('旁白', '信纸上有一圈水渍，字写得很大，「这边刮北风。告诉小羊站稳一点，爸爸回来要跟它比高。」'),
                        ('小豆', '我已经跟小卷说了。它睡着了，不过它肯定听见了。')), []
        if how == 'fly':
            return said(('小豆', '嘘！它正往上飞呢！再高一点点，爸爸就看得见啦！')), []
        if how == 'mail':
            return said(('小豆', '乔叔说晚班船会带上我的信。那爸爸明天就能看到啦！')), []
        if KITE in self.flags:
            return said(('小豆', '我的风筝！你们在哪儿找到的？', 'kid:jump'), ('A', '东南边的树上。信也在，一个字都没湿。'),
                        ('小豆', '线太短了，它飞不到海上。你们说，怎么才能让爸爸看见呀？', 'kid:look')), [
                            ['fly', '接上长线，放得高高的'], ['mail', '把信交给灯塔的乔叔']]
        if ranch_lines.rains(self):
            return said(('小豆', '下雨了！我的风筝要淋湿啦！它是蓝色的，你们看见没有？', 'kid:jump'),
                        ('小豆', '尾巴上绑着给爸爸的信。昨天线「啪」地断了，它往那边飞走了。', 'kid:point'),
                        ('B', '东南边有几棵树，树底下淋不着。我们去看看。'),
                        ('小豆', '那我在这儿给它打着伞！')), []
        if self.farm_time() == 'night':
            return said(('旁白', '小豆披着毯子，提着一盏小灯，还仰着头。', 'kid:look'),
                        ('小豆', '妈妈说风筝晚上也要睡觉。那它睡在哪儿呀？', 'kid:look'),
                        ('B', '蓝色的，尾巴上绑着信，对吧？东南边有几棵树，我们去看看。'),
                        ('小豆', '找到了要叫我！我没睡！我就是闭一下眼睛！', 'kid:jump')), []
        return said(('小豆', '你们看见一只蓝色的风筝没有？尾巴上绑着信的！', 'kid:jump'),
                    ('小豆', '昨天刮大风，线「啪」地断了，它往那边飞走了。'),
                    ('旁白', '小豆伸手指了指东南边。', 'kid:point'),
                    ('B', '那边有几棵树。我们去看看，说不定挂在上头。')), []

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
              and all(k in self.flags for k in WOOL)):
            self.flags[BLANKET] = cmd
            self.farm_note('棉婆婆织好了毯子，我们把它送给了小卷。' if cmd == 'lamb'
                           else '棉婆婆织好了毯子，我们把它送给了白糖。')
            self.tide_open(i, key)
            self.farm_gift('棉婆婆', ('snack', 2))
        elif key == EWE and cmd == 'take' and HEARD in self.flags and ROPE not in self.flags:
            self.flags[ROPE] = '1'
            self.farm_note('白糖把旧铃绳给了我们，带去给路口的大麦。')
            self.share(i, '收下了白糖的旧铃绳')
        elif key == DOG and cmd == 'give' and ROPE in self.flags and COUNTED not in self.flags:
            self.flags[COUNTED] = '1'
            self.farm_note('大麦闻了铃绳，数到了第十二下。它去找白糖了。')
            # No words here: the strap, one more nod, and he runs.
            perform(self, 'strap', path=DOG_PATH, wait=DOG_WAIT, speed=DOG_SPEED, seat=i)
            self.farm_quiet_gift('老杜', DOG_TIME+3, ('charm', 1), ('bread', 1))
        elif key == KITE and cmd == 'take' and KITE not in self.flags:
            self.flags[KITE] = '1'
            self.farm_note('在东南边的树上找到了小豆的风筝，信还绑在上面。')
            perform(self, 'kite', seat=i)
            self.share(i, '取下了小豆的风筝')
        elif (key == KITE_KID and cmd in ('fly', 'mail') and KITE in self.flags
              and LETTER not in self.flags):
            self.flags[LETTER] = f'{cmd}:{self.life.day(self.now)}'
            self.farm_note('我们接上长线，把小豆的信放上了天。' if cmd == 'fly' else '我们托乔叔把小豆的信捎上了船。')
            self.tide_open(i, key)
            perform(self, 'letter', way=cmd, seat=i)
            self.farm_gift('小豆', ('bait', 3))

    def farm_met(self, i, key):
        """Progress recorded when a panel opens."""
        if key == SHEPHERD and HEARD not in self.flags:
            self.flags[HEARD] = '1'
            self.farm_note('老杜说，大麦在等老羊白糖。白糖在草药房旁边养腿。')
        elif key == KITE_KID and self.farm_replied() and REPLY not in self.flags:
            self.flags[REPLY] = '1'
            self.farm_tale = self.ticket  # this one talk is about the answer
            self.farm_note('小豆收到爸爸的回音了。')

    def farm_talk(self, i, resident):
        """Qinghe looks after Baitang, and tells once how the two old friends are doing."""
        from activities.life import PEOPLE  # which imports the world this module registers in
        if PEOPLE[resident][0] != QINGHE or COUNTED not in self.flags or 'farm_nurse' in self.seen[i]:
            return False
        self.seen[i]['farm_nurse'] = 1
        self.tell(i, ((QINGHE, '白糖今天自己走了七步。七步！昨天才五步呢。'),
                      (QINGHE, '大麦在前头走两步，回头等一等，再走两步。我那些药，还没它管用。')), QINGHE, both=False)
        return True


def egg_open(egg):
    """When an easter egg may begin. The counting comes back every evening once it has been seen."""
    def bird(f):
        # Bean goes on writing: once the kite or the boat has brought an answer, there is a next letter.
        return KITE in f.flags and (LETTER not in f.flags or REPLY in f.flags and f.farm_letter()[0] != 'bird')

    def count(f):
        # With the strap in the bag, giving it to him comes first.
        home = COUNTED in f.flags
        if home != (egg == COUNT_HOME) or not home and ROPE in f.flags:
            return False
        takes = {'any'} if home else {DOGS[p['lead']] for p in f.players if p['lead'] in DOGS}
        fresh = not f.egg_seen(egg) or any(not f.egg_seen(egg, take) for take in takes)
        return fresh or f.farm_time() == 'home'
    return bird if egg == BIRD else count


def letter_sent(f, seats):
    """A partner carries the letter: the same step as the kite or the boat."""
    if f.farm_letter()[0] == 'bird':
        return
    f.flags.pop(REPLY, None)  # the answer to this letter is still to come
    f.flags[LETTER] = f'bird:{f.life.day(f.now)}'
    f.flags[FLOWN] = f.egg_scene['cast']['partner']['form']
    f.farm_note('它叼着小豆的信飞走了，天黑也没回来。')


EGGS = ranch_eggs(DOG, EWE, KITE_KID, DOG_HOME, egg_open, letter_sent)

# Character cards (format in people.py).
CARDS = {
    WEAVER: dict(name='棉婆婆', look=LOOKS[WEAVER], zone=RANCH, line='不剪。它们自己会蹭掉的。', moments=[
        (BLANKET, 'lamb', '用我们捡来的羊毛织好毯子，盖在了小卷身上。'),
        (BLANKET, 'ewe', '用我们捡来的羊毛织好毯子，盖在了白糖身上。'),
    ]),
    SHEPHERD: dict(name='老杜', look=LOOKS[SHEPHERD], zone=RANCH, line='话它听不懂，味道它认得。', moments=[
        (HEARD, '跟我们讲了大麦每天在路口等谁。'),
        (COUNTED, '大麦终于肯回家吃饭了，老杜也睡了个好觉。'),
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
        (LETTER, 'mail', '把信交给我们，托乔叔捎上了船。'),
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
    point=lambda f, point: f.farm_point(point),
    opened=lambda f, i, key: f.farm_met(i, key),
    panel=lambda f, i, key, ticket: f.farm_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.farm_resolve(i, key, cmd),
    eggs=EGGS,
    cards=CARDS)
