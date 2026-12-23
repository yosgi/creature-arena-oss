"""沉船湾《烧起来的渔村》：暴鲤龙为了被抓走的孩子在烧渔村。剧本和实装记录见 story_shipwreck_bay.md。

进度全在共享的 flags 里，两位玩家共用；镜头、死光、黑衣人走开这些一时的动作只在内存里，
读档或重连后按 flags 从最近的一步接着走。所有动作都带服务器时刻（at），客户端按同一个钟画，
所以两位玩家、重连的人看到的是同一道光。

每段对话最多三句，说不完的放进「再聊聊」；不读字的人看画面和目标也知道下一步去哪。
"""
from collections import deque
from math import dist

from battle.encounter import member
from creatures.field_data import FORMS, ability
from world.regions import Z, TOWN, TILE, VILLAGE_PIER, cell, center, clear, neighbours, visible, near_gate

BAY = Z('shipwreck_bay')
HOLD = Z('room.wreck_hold')
GYARADOS = 'bay'
WEST, MAST, EAST = SITES = ('bay_west', 'bay_mast', 'bay_east')
AUNT, MAN, ELDER = VILLAGERS = ('bay_aunt', 'bay_man', 'bay_elder')
FIRE, CARP = 'bay_fire', 'bay_carp'
HOUSES = tuple('bay_house%d' % n for n in range(5))
BOX, BELL = 'hold_box', 'hold_bell'
# 不在地图上的面板（没有地点，随时能开）。
PANELS = INTRO, ASK, DOWN, RAINED, PARTING, FAREWELL, LAMP, LIZI, HOMECOMING = (
    'bay_intro', 'bay_ask', 'bay_down', 'bay_rained', 'bay_parting', 'bay_farewell', 'bay_lamp', 'bay_lizi', 'bay_homecoming')
STORY = {GYARADOS, *SITES, *VILLAGERS, FIRE, CARP, *HOUSES, BOX, BELL, *PANELS}
# 只是看一眼的东西：不进手记，也不算「附近有动静」。
QUIET = {FIRE, *HOUSES}

# ---- 存档里的进度（flags）----
MET = 'bay_met'          # 看过进湾那一幕
TALK = 'bay_talk'        # 听海生婶说完
DAY = 'bay_day'          # 平息那天是第几天；旧剧情解决的存档没有这一项
RAIN = 'bay_rain'        # 雨已经下过，火灭了
BYE = 'bay_bye'          # 告别过了
SENT = 'bay_sent'        # 暴鲤龙目送过了
HOME = 'bay_home'        # 去过别的地图又回来了：屋顶补好了，暴鲤龙等在栈桥边
JOINED = 'bay_gyarados'  # 暴鲤龙同行了（全队只有一只）；旧存档收服的那只没有这一项
DOUSED = 'bay_doused'    # 路口的小火灭了
FED = 'bay_fed'          # 喂过小鲤鱼王
PHOTO = 'bay_photo'      # 底舱的旧照（两人共有一张）
GIVEN = 'bay_photo_given'
WON = '_won'             # 某一处的黑衣人打赢了，小鲤鱼王还没解开
BACK = 'bay_back'        # seen：告别以后又回来过

CARP_LEVEL = 8
# 平息以后，小鲤鱼王等在栈桥西边的水里（和 web/bay.js 的 WAIT 是同一处）。
# 它和暴鲤龙都在水里，人只能站在岸上和栈桥上，所以隔着两格多也够得着。
# 小鲤鱼王的范围再大一点，栈桥靠岸的第一块木板也算在旁边。
WAIT_AT, WATER_REACH, CARP_REACH = (45, 38), 66, 74

# 平息以后每间屋子过几天修好。
REPAIR = (2, 3, 4, 3, 2)
# 每救出一处，屋子就再坏一点；换样子发生在死光扫到它的那一刻。
BEFORE = ('whole', 'burning', 'charred', 'burning', 'whole')
DAMAGE = (('collapsed', 'burning', 'charred', 'burning', 'whole'),
          ('collapsed', 'burning', 'charred', 'collapsed', 'burning'),
          ('collapsed', 'collapsed', 'charred', 'collapsed', 'burning'),
          ('collapsed', 'collapsed', 'charred', 'collapsed', 'burning'))

# ---- 死光 ----
# 每条路线：落点从哪扫到哪（格）、打在哪间屋子、放光时暴鲤龙在哪一列（侧着身子，嘴朝着落点）。
# 路线都离村民和能调查的东西一格半以上（test_bay_story 按这个量）。
LANES = {
    'house0': dict(a=(48.6, 30.6), b=(45.4, 27.4), house=0, gx=52.6),
    'house1': dict(a=(47.8, 30.4), b=(51.2, 27.2), house=1, gx=50.8),
    'house2': dict(a=(56.4, 30.4), b=(57.2, 27.2), house=2, gx=50.8),
    'house3': dict(a=(47.8, 34.4), b=(43.4, 33.4), house=3, gx=52.6),
    'house4': dict(a=(56.6, 30.2), b=(59.2, 32.4), house=4, gx=50.8),
    'pier': dict(a=(48.8, 37.7), b=(45.2, 37.7), house=None, gx=52.6),
}
CHARGE, SWEEP, COOL, REST = 2.2, 1.3, 1.0, 4.5
GUARD_CHARGE, GUARD_SWEEP = 1.2, .8
# 离落点这么近（像素）算扫到；推开以后至少离路线这么远。
HIT, SAFE = 22, 50
PUSH_TIME, PUSH_REST = .38, 1.2
PIER_HEAD = (47, 36)

# ---- 镜头 ----
# 时长（秒）。intro 里死光从 INTRO_BEAM 开始蓄力；rain 里雨从 RAIN_FALL 开始下。
SCENES = {'intro': 7.6, 'rain': 12.0, 'plank': 5.6, 'part': 3.0, 'sendoff': 4.4, 'home': 5.0}
INTRO_BEAM = 1.3
LEAVE = 1.6           # 答应同行以后，它化成一团光游过来要多久
RAIN_FALL = 3.2
# 只要有人看完一段话，最多再等另一位这么久。
WAIT = 25

# ---- 动手 ----
# 解绳子、撬笼子、搬石头、喷水都要按这么多下；两个人可以一起按。
TUGS = 3
TUG_REST = .3

INTRO_LINES = (
    ('旁白', '一道光从海面扫过来，屋顶塌了半边，火一下子蹿了起来。'),
    ('B', '村子里还有人！'),
    ('A', '是暴鲤龙。我去拦住它！'),
)
ASK_LINES = (
    ('旁白', '又一道光打在栈桥前面，海水溅起来，谁也过不去。'),
    ('B', '先找人问问，它为什么要这样。'),
)
AUNT_LINES = (
    ('海生婶', '别过去！它从早上闹到现在，谁靠近海边它就打谁。'),
    ('海生婶', '昨天来了一伙穿黑衣服的人，在滩上撒网。我听见小鱼扑腾了一晚上。'),
    ('B', '是它的孩子。它在找它的孩子。'),
)
AUNT_MORE = (
    ('A', '它以前也这样吗？'),
    ('海生婶', '从来没有。它在这湾里住了好多年，还会帮我们把漂走的船推回来。'),
    ('A', '又是那伙黑衣人。'),
)
PLACE = {WEST: '西滩', MAST: '断桅下', EAST: '东岸'}
SITE_LINES = {
    WEST: (
        ('黑衣人', '看什么看？这是我们的宝可梦。'),
        ('B', '你们把它们绑成这样，还说是你们的？'),
        ('黑衣人', '上面交代的，抓到就算我们的。想要？自己来拿。'),
    ),
    MAST: (
        ('黑衣人', '你们就是在星落湖捣乱的那两个？'),
        ('A', '拉普拉斯我们救了，这几只也一样。'),
    ),
    EAST: (
        ('黑衣人头目', '前两处都丢了？没用的东西。'),
        ('黑衣人头目', '这只最小，它一叫，外面那只就听话。你们不能带走。'),
        ('A', '它没有听话，它把整个村子都烧了。'),
    ),
}
EAST_MORE = (('黑衣人头目', '那是村子的事，跟我有什么关系？'),)
# 还没救过拉普拉斯（旧存档、绕路过来的）时，断桅下的黑衣人换个说法。
MAST_STRANGER = (
    ('黑衣人', '哪来的小鬼？走走走，我们还没下班呢。'),
    ('A', '把笼子打开，放它们回去。'),
)
# 头目第一句只有前两处真的都丢了才说得通。
EAST_FIRST = ('黑衣人头目', '又是来找鱼的？西滩和断桅那边的人是干什么吃的。')
WON_LINES = {
    WEST: (('黑衣人', '行，行，这几只你拿走。反正大的那只我们也管不住了。'),),
    MAST: (
        ('黑衣人', '沉船里的东西太重，上面又催得紧……就想让那只大的帮忙拖一下。'),
        ('B', '所以你们抓了它的孩子？'),
        ('黑衣人', '上面可没说它会疯成这样……'),
    ),
    EAST: (('黑衣人头目', '东西不要了，走。'),),
}
# 动作名、解开以后的记录、几只、每按一下的反应。
FREE = {
    WEST: ('剪断绳子', '剪断了西滩的绳子，三只小鲤鱼王跳回了水里。', 3),
    MAST: ('撬开笼子', '撬开了断桅下的铁笼，两只小鲤鱼王游了出来。', 2),
    EAST: ('搬开石头', '搬开了桶口的石头。最小的那只游到一半，又回头看了看。', 1),
}
READY_LINES = (
    ('旁白', '小鲤鱼王一只一只游回来了。暴鲤龙低头看了看它们，又抬起头，眼睛还是红的。'),
    ('B', '它停不下来了。它闹得太久了。'),
    ('A', '那就陪它打一场，打到它冷静为止。'),
)
AGAIN_LINES = (('A', '再来一次。这次一定让它冷静下来。'),)
DOWN_LINES = (
    ('旁白', '暴鲤龙趴在浅滩上喘气。最小的那只鲤鱼王游过去，贴着它的下巴。'),
    ('旁白', '它慢慢抬起头，看见了身后烧着的村子。'),
)
RAINED_LINES = (
    ('海生婶', '下雨了……火灭了！'),
    ('老船工', '我就说，它心里清楚。'),
    ('海生婶', '房子还能再盖，人都在就好。它要是愿意，就还住在这湾里吧。'),
)
PARTING_LINES = (
    ('旁白', '暴鲤龙游到栈桥边，用头把漂走的木板推了回来。'),
    ('旁白', '最小的那只鲤鱼王没有回去。它在你脚边的水里打转。'),
    ('B', '你想跟我们走？'),
)
FAREWELL_LINES = (
    ('旁白', '暴鲤龙看了它很久，往后退了半步，让出了一条水路。'),
    ('A', '放心，饿不着它！'),
)
HOME_LINES = (
    ('海生婶', '你们可算来了！它天天往你们走的那边望，鱼都不好好吃。'),
    ('老船工', '村子我们自己守得住。当爹的，也该出去看看孩子长多大了。'),
    ('旁白', '暴鲤龙把头低下来，一直低到栈桥边，背正好和木板一样高。'),
)
BOX_LINES = (('旁白', '箱子后面铺着一条毯子，有人在这里躲了好几天。'),)
PHOTO_LINES = (
    ('旁白', '一个人抱着一只咩利羊，站在灯塔下面。脸被海水泡花了。'),
    ('A', '电龙的主人来过这里。他一直在盯着那伙黑衣人。'),
    ('旁白', '照片背面有一行字，墨水晕开了：「他们往北去了，我跟过去看看。」'),
)
PHOTO_MORE = (('B', '这张照片，灯塔里也有一张一样的。'),)
LAMP_LINES = (
    ('旁白', '电龙闻了闻照片，把它压在爪子下面，很久没有动。'),
    ('旁白', '天黑以后，灯塔台阶上亮起一道光，一直照着北边。'),
)
HOUSE_NAME = ('村口的木屋', '街边的木屋', '东头的木屋', '湾边的木屋', '岸上的木屋')
HOUSE_LINES = {
    'whole': '门从里面顶住了。屋里的人喊：别管我们，快离海边远一点！',
    'burning': '火已经烧到屋顶了，门口烫得站不住人，进不去。',
    'collapsed': '屋顶塌了半边，梁木还在烧。屋里的人早就跑出来了。',
    'charred': '只剩几根烧黑的柱子，灰还是烫的。',
    'out': '火灭了，木头上冒着白烟。雨水顺着焦黑的木板往下滴。',
    'mend': '新木板的味道很好闻。梯子靠在墙边，今天还要接着修。',
    'fixed': '门上换了新木板，窗台上晾着一排小鱼干。',
}

# 村民：外观号、衣服，和各个阶段站的地方（格）。没写的阶段就站在登记的位置。
LOOKS = {AUNT: (3, 'baker'), MAN: (0, 'explorer'), ELDER: (4, 'fisher')}
HIDE = {MAN: (38, 31), ELDER: (42, 27)}      # 躲到村口外面，远远地看
AFTER = {ELDER: (51, 34)}                    # 雨停以后，老船工到湾边看着它
# 阿满修房子站的地方：第几天 → 哪一格。
MEND_AT = {0: (48, 30), 1: (48, 30), 2: (54, 30), 3: (54, 30)}

# 手记的人物页（另一条分支做页面，合并时接上）。全部从 flags 推出来，不另存东西。
#   look     人：[外观号, 衣服]；宝可梦：形态名
#   moments  (flag, 文字)：有这个 flag 就写上；(flag, 值, 文字)：flag 等于这个值才写
CARDS = {
    GYARADOS: dict(name='暴鲤龙', look='gyarados', zone=BAY, line='在这湾里住了好多年，会把漂走的船推回来。', moments=[
        (MET, '它在烧渔村，谁靠近海边就打谁。'),
        (GYARADOS, '陪它打了一场，它终于安静下来。'),
        (RAIN, '它仰头长啸，叫来一场大雨，把火都浇灭了。'),
        (SENT, '你们离开的时候，它在栈桥外抬头看了很久。'),
        (JOINED, '它把背低到和栈桥一样高，跟你们出海去了。')]),
    CARP: dict(name='小鲤鱼王', look='magikarp', zone=BAY, line='六只里最小的一只，走到哪都要回头看看。', moments=[
        (EAST, '它被关在木桶里，你们搬开了桶口的石头。'),
        (FED, '在栈桥边喂它吃东西，它高兴得跳出水面。'),
        (CARP, '它跟着你们一起旅行了。')]),
    AUNT: dict(name='海生婶', look=list(LOOKS[AUNT]), zone=BAY, line='总举着一条白布巾，站在村口朝人挥。', moments=[
        (TALK, '她听见小鱼在滩上扑腾了一晚上。'),
        (RAIN, '雨落下来的时候，她说人都在就好。')]),
    MAN: dict(name='阿满', look=list(LOOKS[MAN]), zone=BAY, line='拎着水桶来回跑，一刻也停不下来。', moments=[
        (MET, '井水快打光了，他还在提。'),
        (DOUSED, '你们帮他浇灭了路口的火。')]),
    ELDER: dict(name='老船工', look=list(LOOKS[ELDER]), zone=BAY, line='叼着烟斗，掰着手指头数小鱼回来了几只。', moments=[
        (MET, '他说暴鲤龙从没往人身上打。'),
        (GYARADOS, '六只都回来了，一只不少。')]),
    EAST: dict(name='黑衣人头目', look=15, zone=BAY, line='一枚硬币抛起来又接住，从不看别人。', moments=[
        (EAST+WON, '输了以后坐小船走了，东西都没要。')]),
}


def register(spot):
    """登记地点。由 journey.py 在 SPOTS 建好以后调用。位置见 regions.village。"""
    spot(GYARADOS, BAY, *VILLAGE_PIER[-1], '暴鲤龙', 'boss', 'gyarados', 11, terrain='water', ally='cloyster', no_catch=True)
    spot(WEST, BAY, 19, 34, '西滩的渔网', 'gym_staff', 'houndour', 9, bench=['koffing'], bench_level=8, prize=0)
    spot(MAST, BAY, 39, 39, '断桅下的铁笼', 'gym_staff', 'golbat', 9, bench=['ekans'], bench_level=8, prize=0)
    spot(EAST, BAY, 59, 38, '东岸的木桶', 'gym_staff', 'houndoom', 10, bench=['weezing'], bench_level=9, prize=0)
    spot(AUNT, BAY, 42, 30, '海生婶', 'story')
    spot(MAN, BAY, 50, 33, '阿满', 'story')
    spot(ELDER, BAY, 54, 32, '老船工', 'story')
    spot(FIRE, BAY, 46, 32, '路口的小火', transient=True)
    spot(CARP, BAY, 46, 36, '小鲤鱼王', 'story', 'magikarp', CARP_LEVEL, transient=True)
    for key, name, at in zip(HOUSES, HOUSE_NAME, ((45, 29), (51, 29), (57, 29), (43, 36), (59, 35))):
        spot(key, BAY, *at, name, transient=True)
    spot(BOX, HOLD, 1, 6, '木箱')
    spot(BELL, HOLD, 9, 6, '铜钟')


class BayStory:
    def init_bay(self):
        self.bay_scene = None                 # 镜头：dict(kind, at, seats)
        self.bay_beam = None                  # 当前这道死光：dict(n, at, lane, charge, sweep, px)
        self.bay_beams = 0
        self.bay_houses = None                # 屋子现在的样子；None = 按进度重新算
        self.bay_house_at = [0]*5
        self.bay_push = [None, None]          # 被推开：(开始时刻, 从, 到)
        self.bay_safe = [0, 0]                # 这个时刻之前不会再被推
        self.bay_hit = [None, None]           # 最近一次被扫到的时刻（客户端画水花）
        self.bay_guarded = [0, 0]             # 栈桥提示的冷却
        self.bay_leave = {}                   # 打输的黑衣人：None = 还站着说话，数字 = 开始走的时刻
        self.bay_freed = {}                   # 刚解开的那一处：时刻
        self.bay_work = {}                    # 动手的进度：{地点: [按了几下, 最近一下的时刻]}
        self.bay_mode = [None, None]          # 这一页是 first（头一回）/ more（再聊聊）/ None
        self.bay_feed = self.bay_pet = None   # 最近一次喂鱼、摸暴鲤龙的时刻
        self.bay_step = None                  # 告别走到第几步（见 tick_bay_after）
        self.bay_since = None                 # 等两位玩家都看完，从什么时候等起
        self.bay_shower = 0                   # 雨下到什么时候
        self.bay_ask = 0                      # 第二道光打完以后再开 ASK 这一页
        self.bay_away = [False, False]        # 告别以后离开过海湾
        self.bay_empty = False                # 告别以后大家都去过别的地图
        self.bay_left = None                  # 暴鲤龙刚答应同行的时刻
        self.bay_gain = None                  # 「得到了暴鲤龙」的弹窗：等它游过来以后再弹

    # ---- 进度 ----
    def bay_rescued(self):
        return sum(k in self.flags for k in SITES)

    def bay_cleared(self):
        return self.bay_rescued() == len(SITES)

    def bay_calm(self):
        return GYARADOS in self.flags

    def bay_legacy(self):
        """旧剧情解决过的存档：渔村直接是修好的样子，不补放镜头。"""
        return self.bay_calm() and DAY not in self.flags

    def bay_phase(self):
        """before 还没进村 / burn 救鱼途中 / ready 三处都救出 / rain 打赢了还没告别 / calm 平息以后。"""
        if self.bay_calm():
            return 'calm' if self.bay_legacy() or BYE in self.flags else 'rain'
        if self.bay_cleared():
            return 'ready'
        return 'burn' if MET in self.flags else 'before'

    def bay_seats(self):
        return [0] if self.solo else [0, 1]

    def bay_here(self):
        return [i for i in self.bay_seats() if self.players[i]['region'] == BAY and not self.offline[i]]

    def bay_occupied(self, i):
        # 骑在水上时也不打断：等上了岸再放镜头。
        return bool(self.fights[i] or self.results[i] or self.panel[i] or self.life.talk[i] or self.life.lines[i] or
                    self.players[i].get('ride'))

    def bay_note(self, text):
        for seat in self.bay_seats():
            self.record(seat, text)
        self.want_save = True

    def bay_days(self):
        """平息以后过了几天。旧剧情解决的算很多天；大家出过门再回来，屋子就都修好了。"""
        if self.bay_legacy():
            return 99
        try:
            days = max(0, self.life.day(self.now)-int(self.flags.get(DAY, 0)))
            return max(days, max(REPAIR)+1) if HOME in self.flags else days
        except (TypeError, ValueError):
            return 99

    def bay_offer(self):
        """暴鲤龙等在栈桥边，愿意同行：一直有效，直到有人答应。"""
        return HOME in self.flags and self.bay_phase() == 'calm' and not self.shared_story_claimed(GYARADOS)

    def bay_child(self):
        """跟着队伍走的那只小鲤鱼王现在是什么形态；没有就是空。"""
        return next((m['form'] for book in self.books for m in book if m.get('bond') == CARP), '')

    def migrate_bay(self):
        """旧存档：打赢过或收服过暴鲤龙的都算解决了。解过几张旧渔网但没解决的，从新剧情开头玩起。"""
        if GYARADOS in self.flags or MET in self.flags:
            return
        if any(row.get(GYARADOS) == '胜利' or 'caught:'+GYARADOS in row for row in self.seen) or any(
                m.get('bond') == GYARADOS for book in self.books for m in book):
            self.flags[GYARADOS] = '暴鲤龙让开航道。小鱼跟在它身后。'

    # ---- 屋子 ----
    def bay_target(self):
        """按进度，屋子应该是什么样子。"""
        if self.bay_phase() == 'before':
            return list(BEFORE)
        if self.bay_calm() and (RAIN in self.flags or self.bay_legacy()):
            day = self.bay_days()
            return ['fixed' if day >= n else 'mend' if day and day >= n-1 else 'out' for n in REPAIR]
        return list(DAMAGE[self.bay_rescued()])

    def bay_state(self, n):
        if self.bay_houses is None:
            self.bay_houses = self.bay_target()
        return self.bay_houses[n]

    def bay_set_house(self, n, state):
        if self.bay_state(n) != state:
            self.bay_houses[n] = state
            self.bay_house_at[n] = self.now

    def bay_burning(self):
        """还有明火：进村以后、下雨之前。"""
        return self.bay_phase() in ('burn', 'ready') or (
            self.bay_calm() and not self.bay_legacy() and RAIN not in self.flags)

    # ---- 地点 ----
    def bay_visible(self, key):
        phase = self.bay_phase()
        if key == GYARADOS:
            # 没救齐之前靠不近它；被旧存档的玩家收服了，海里就没有它了。
            return phase in ('ready', 'calm') and not self.shared_story_claimed(GYARADOS)
        if key in SITES:
            return key not in self.flags and not self.bay_calm()
        if key == FIRE:
            return self.bay_burning() and DOUSED not in self.flags
        if key == CARP:
            return phase == 'calm'
        return True

    def bay_stand(self, key):
        """村民在这个阶段站哪一格；None = 登记的位置。"""
        phase = self.bay_phase()
        if phase == 'ready' or phase == 'rain' and RAIN not in self.flags:
            return HIDE.get(key)
        if self.bay_calm():
            if key == MAN:
                return MEND_AT.get(self.bay_days())
            return AFTER.get(key)
        return None

    def bay_point(self, point):
        """给客户端的地点：村民的样子和位置、谁头上有感叹号、动手的地方按钮写什么。"""
        k = point['id']
        if k in VILLAGERS:
            look, outfit = LOOKS[k]
            point.update(trainer=look, outfit=outfit, verb='对话')
            at = self.bay_stand(k)
            if at:
                point.update(x=at[0], y=at[1])
            if self.bay_phase() == 'burn' and (
                    TALK not in self.flags if k == AUNT else not any(k in row for row in self.seen)):
                point['call'] = True
        elif k in SITES:
            point['label'] = PLACE[k]
            if k+WON in self.flags:
                point.update(kind='story', name=FREE[k][0], verb=FREE[k][0][:2], label=FREE[k][0][2:])
                for f in ('bench', 'bench_level', 'prize'):
                    point.pop(f, None)
        elif k == GYARADOS and self.bay_calm():
            # 平静以后不再是要打的首领。
            point.update(kind='story', label='暴鲤龙', verb='邀请' if self.bay_offer() else '摸摸', reach=WATER_REACH)
        elif k == CARP:
            point.update(label='小鲤鱼王', verb='邀请', x=WAIT_AT[0], y=WAIT_AT[1], reach=CARP_REACH)
            if self.shared_story_claimed(CARP):
                point['verb'] = '喂'
        if k in QUIET:
            point.update(hidden=True, quiet=True)
        return point

    def bay_walls(self, z):
        """三处没救齐之前栈桥走不上去；还烧着的小火踩不进去。"""
        if z != BAY or self.bay_calm():
            return set()
        out = set() if self.bay_cleared() else {(x, y) for x, y in VILLAGE_PIER if y > PIER_HEAD[1]}
        if self.bay_visible(FIRE):
            from field.journey import SPOTS
            out.add((SPOTS[FIRE]['x'], SPOTS[FIRE]['y']))
        return out

    def bay_hold_shut(self, z):
        return z == HOLD and not self.bay_calm() and not self.bay_cleared()

    # ---- 走过去按一下 ----
    def bay_inspect(self, i, key):
        """能动手的直接动手，不弹对话；其余打开对话。"""
        self.bay_mode[i] = None
        if key in SITES and key+WON in self.flags and key not in self.flags:
            return self.bay_tug(i, key)
        if key == FIRE and ability(self.players[i]['lead']) == '渡水':
            return self.bay_tug(i, key)
        if key == CARP and self.shared_story_claimed(CARP):
            return self.bay_feed_carp(i)
        if key == AUNT and TALK not in self.flags and self.bay_phase() in ('before', 'burn'):
            self.flags[TALK] = '黑衣人抓走了暴鲤龙的孩子，关在西滩、断桅下和东岸。'
            self.bay_mode[i] = 'first'
            self.bay_note(self.flags[TALK])
        if key == GYARADOS and self.bay_calm():
            self.bay_pet = self.now
        self.tide_open(i, key)

    def bay_tug(self, i, key):
        """剪绳子、撬笼子、搬石头、喷水：按一下动一下，按满 TUGS 下就成。两个人可以一起按。"""
        count, at = self.bay_work.get(key, (0, -9))
        if self.now-at < TUG_REST:
            return
        count += 1
        self.bay_work[key] = [count, self.now]
        self.changes[i] += 1
        if count < TUGS:
            return
        if key == FIRE:
            self.flags[DOUSED] = '扑灭了路口的小火。'
            self.stats[i]['rescues'] += 1
            self.bay_note(self.flags[DOUSED])
            return self.announce('%s把路口的小火浇灭了。' % FORMS[self.players[i]['lead']])
        _, text, n = FREE[key]
        self.flags[key] = text
        self.bay_freed[key] = self.now
        if key in self.bay_leave and self.bay_leave[key] is None:
            self.bay_leave[key] = self.now
        self.stats[i]['rescues'] += n
        self.bay_note(text)
        left = len(SITES)-self.bay_rescued()
        self.announce(text+('还剩 %d 处。' % left if left else '死光停了，去栈桥看看暴鲤龙吧。'))

    def bay_feed_carp(self, i):
        self.bay_feed = self.now
        if FED not in self.flags:
            self.flags[FED] = '在栈桥边喂了小鲤鱼王。'
            self.bay_note(self.flags[FED])
        self.changes[i] += 1

    # ---- 对话 ----
    def bay_panel(self, i, key, ticket):
        from field.journey import SPOTS
        title = SPOTS[key]['name'] if key in SPOTS else '沉船湾'
        rows, buttons, more, level = (), [], (), 0
        form = SPOTS[key]['form'] if key in (GYARADOS, CARP) else ''
        if key in (INTRO, ASK):
            title, rows = '烧起来的渔村', INTRO_LINES if key == INTRO else ASK_LINES
        elif key == AUNT:
            rows = self.bay_aunt(i)
            more = AUNT_MORE if rows is AUNT_LINES else ()
        elif key == MAN:
            rows = self.bay_man(i)
        elif key == ELDER:
            rows = self.bay_elder(i)
        elif key in SITES:
            title = '黑衣人头目' if key == EAST else '黑衣人'
            if key+WON in self.flags:
                rows = WON_LINES[key]
            elif key in self.busy_sites:
                rows = (('旁白', '同伴正在这里对战。'),)
            else:
                rows = self.bay_guard(key)
                more = EAST_MORE if key == EAST else ()
                buttons = [['fight', '挑战'+title]]
        elif key == GYARADOS:
            if self.bay_offer():
                rows = (('旁白', '暴鲤龙一直等在栈桥边。它把背低下来，回头看着你。'),)
                buttons = [['join', '一起走吧'], ['later', '再陪陪村子']]
            elif self.bay_calm():
                grown = self.bay_child() == 'gyarados'
                rows = (('旁白', '暴鲤龙低下头，用鼻子碰了碰你。它看见你身边长大的孩子，轻轻叫了一声。' if grown else
                         '暴鲤龙游到栈桥边，低下头，用鼻子轻轻碰了碰你的手。'),)
            elif key in self.busy_sites:
                rows = (('旁白', '同伴正在和暴鲤龙对战。'),)
            else:
                level = SPOTS[key]['level']
                rows = AGAIN_LINES if 'bay_tried' in self.seen[i] else READY_LINES
                buttons = [['fight', '让它冷静下来'],
                           ['coop', '和同伴一起上' if self.solo or self.offline[1-i] else '邀请好友一起上'],
                           ['later', '再准备一下']]
        elif key == HOMECOMING:
            title, rows = '栈桥边', HOME_LINES
            if self.bay_offer():
                buttons = [['join', '一起走吧'], ['later', '再陪陪村子']]
        elif key == DOWN:
            title, rows = '暴鲤龙', DOWN_LINES
        elif key == RAINED:
            title, rows = '雨', RAINED_LINES
        elif key == PARTING:
            title, rows = '栈桥边', PARTING_LINES
        elif key in (FAREWELL, CARP):
            title = '小鲤鱼王'
            rows = FAREWELL_LINES if key == FAREWELL else (
                ('旁白', '最小的那只鲤鱼王还在栈桥边等着，一看见你就跳了起来。'),)
            if not self.shared_story_claimed(CARP):
                buttons = [['join', '邀请小鲤鱼王同行'], ['later', '以后再说']]
                if key == CARP:
                    buttons.insert(1, ['feed', '喂它吃点东西'])
        elif key == FIRE:
            rows = (('旁白', '路口的草垛烧着了。让水系的伙伴走在最前面，也许能把它浇灭。'),)
        elif key in HOUSES:
            rows = (('旁白', HOUSE_LINES[self.bay_state(HOUSES.index(key))]),)
        elif key == BELL:
            rows = (('旁白', '钟舌用布裹住了，布还是新的。有人不想让它响。'),)
        elif key == BOX:
            found = PHOTO in self.flags
            rows, more = (PHOTO_LINES, PHOTO_MORE) if found else (BOX_LINES, ())
            if not found:
                buttons = [['lift', '掀开毯子']]
        elif key == LAMP:
            title, rows = '电龙', LAMP_LINES
        elif key == LIZI:
            title = '砾子'
            rows = (('砾子', '那伙人走得急，舱门都没关。里面好像还有别人待过。'),)
        if more and self.bay_mode[i] == 'more':
            rows = more
        elif more:
            buttons = [*buttons, ['more', '再聊聊' if key in (AUNT, EAST) else '再看看']]
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.tide_lines(rows),
                                     buttons=buttons, form=form, level=level))

    def bay_guard(self, key):
        from stories.lake import NET
        if key == MAST and NET not in self.flags:
            return MAST_STRANGER
        rows = SITE_LINES[key]
        if key == EAST and not all(k+WON in self.flags for k in (WEST, MAST)):
            rows = (EAST_FIRST, *rows[1:])
        return rows

    def bay_back(self, i):
        return BACK in self.seen[i]

    def bay_aunt(self, i):
        phase = self.bay_phase()
        if phase in ('before', 'burn'):
            if self.bay_mode[i] in ('first', 'more'):
                return AUNT_LINES
            left = '、'.join(PLACE[k] for k in SITES if k not in self.flags)
            return (('海生婶', '那伙人还在%s。夜里那边一直有扑腾的声音。' % left),
                    ('海生婶', '千万别走栈桥，它盯着那儿呢。'))
        if phase == 'ready':
            return (('海生婶', '那道光停了，小鱼都回去了吧？它就在栈桥外头，你们去看看它。'),)
        if self.bay_burning():
            return (('海生婶', '它不动了……它没事吧？'),)
        if self.shared_story_claimed(GYARADOS):
            return (('海生婶', '回来啦！它在外头吃得惯吗？瘦了我可要说你们的。'),)
        if self.bay_offer():
            return (('海生婶', '汤一直温着，先喝一碗。它？还在栈桥那头等你们呢。'),)
        if self.bay_days() >= max(REPAIR):
            return (('海生婶', '你们回来啦！屋子都修好了，进来坐坐，汤一直温着。' if self.bay_back(i) else
                     '屋子都修好了。它天天在栈桥外头转，孩子们喂它小鱼干。'),)
        if self.bay_back(i):
            return (('海生婶', '你们回来啦！早上它又推回来两块木板，正好拿来补屋顶。'),)
        return (('海生婶', '房子还能再盖，人都在就好。谢谢你们。'),)

    def bay_man(self, i):
        phase = self.bay_phase()
        if phase in ('before', 'burn'):
            return (('阿满', '井水快打光了，火还是压不下去。'),)
        if phase == 'ready' or self.bay_burning():
            return (('阿满', '它不往屋子上打了。你们是怎么做到的？'),)
        if self.shared_story_claimed(GYARADOS):
            return (('阿满', '它不在，漂走的船得我自己追。嗨，正好练练腿！'),)
        if self.bay_offer():
            return (('阿满', '屋顶全补好了！它驮木板，我钉钉子，没几天就干完了。'),)
        if self.bay_days() >= max(REPAIR):
            return (('阿满', '井水又满了。上回路口那堆火是你们浇灭的，我都记着呢。' if DOUSED in self.flags else
                     '井水又满了。下回真着了火，我可不怕。'),)
        return (('阿满', '又来帮忙啦？这块板子钉好，今晚就能住人了。' if self.bay_back(i) else
                 '火灭了，剩下的就是力气活。'),)

    def bay_elder(self, i):
        phase = self.bay_phase()
        if phase in ('before', 'burn'):
            return (('老船工', '它每次都打在屋子上，没往人身上打。它心里还是清楚的。'),)
        if phase == 'ready' or self.bay_burning():
            return (('老船工', '它在数呢。一只，两只……六只，都回来了。'),)
        if self.shared_story_claimed(GYARADOS):
            return (('老船工', '湾里一下空了一块。小的们倒精神，一听见你们的脚步就往栈桥游。'),)
        if self.bay_offer():
            return (('老船工', '去吧，去跟它说一声。它脸皮薄，不会先开口。'),)
        if self.shared_story_claimed(CARP) and self.bay_back(i):
            return (('老船工', '最小的那只跟着你们，长高了没有？那只大的天天朝你们走的那条路看。'),)
        if self.bay_back(i):
            return (('老船工', '昨天我的船没拴牢，又是它推回来的。跟从前一样。'),)
        return (('老船工', '我就说，它心里清楚。'),)

    # ---- 选项 ----
    def bay_resolve(self, i, key, cmd):
        if cmd == 'more':
            self.bay_mode[i] = 'more'
            return self.tide_open(i, key)
        p = self.players[i]
        if key == FAREWELL:
            if p['region'] == BAY:
                self.bay_farewell(i, cmd)
            return
        if key == HOMECOMING:
            return self.bay_ride_along(i) if cmd == 'join' else None
        s = self.nearest(i, key)
        if not s or dist(p['pos'], center(s['x'], s['y'])) > s.get('reach', 46) or cmd == 'later':
            return
        if cmd == 'fight' and key in SITES and key+WON not in self.flags:
            self.request(i, key, team=False)
        elif cmd in ('fight', 'coop') and key == GYARADOS and self.bay_phase() == 'ready':
            self.seen[i]['bay_tried'] = 1
            self.request(i, key, cmd == 'coop')
        elif cmd == 'join':
            self.bay_ride_along(i) if key == GYARADOS else self.bay_join(i)
        elif cmd == 'feed':
            self.bay_feed_carp(i)
        elif cmd == 'lift' and key == BOX:
            self.tide_open(i, BOX) if PHOTO in self.flags else self.bay_find_photo(i)

    def bay_join(self, i):
        """全队只有这一只，谁先邀请就跟谁走。"""
        if self.players[i]['region'] != BAY or self.bay_phase() not in ('calm', 'rain') or self.shared_story_claimed(CARP):
            return
        self.seen[i]['caught:'+CARP] = True
        self.flags[CARP] = '最小的那只鲤鱼王跟着我们一起旅行了。'
        self.add_mon(i, dict(member('magikarp', CARP_LEVEL, BAY), bond=CARP), source='gift', rare=True)
        self.bay_note(self.flags[CARP])

    def bay_ride_along(self, i):
        """暴鲤龙同行：不用再打、不用球，全队一只，谁先答应就跟谁走（和拉普拉斯一样）。
        等级是对战时的等级，不超过这位玩家现在的等级上限。带 bond，不能放生。"""
        from creatures.field_data import ROOT
        from field.journey import SPOTS
        if self.players[i]['region'] != BAY or not self.bay_offer():
            return
        shown = self.gains[i]
        level = min(SPOTS[GYARADOS]['level'], self.level_cap(i))
        self.seen[i]['caught:'+GYARADOS] = True
        self.flags[JOINED] = '暴鲤龙离开沉船湾，跟着我们一起旅行了。'
        self.add_mon(i, dict(member(ROOT['gyarados'], level, BAY), form='gyarados', bond=GYARADOS), source='gift', rare=True)
        self.bay_left = self.now
        self.bay_gain = (i, self.gains[i])
        self.gains[i] = shown
        self.bay_note(self.flags[JOINED])
        for n in range(2):
            self.changes[n] += 1

    def bay_farewell(self, i, cmd):
        if cmd == 'join':
            self.bay_join(i)
        if BYE not in self.flags:
            self.flags[BYE] = '暴鲤龙留在沉船湾，守着渔村。'
            self.bay_note(self.flags[BYE])
            self.bay_shower = self.now+6

    def bay_dismiss(self, i):
        """不选就收起告别那一页，和「以后再说」一样：小鲤鱼王在栈桥边等着。"""
        if self.panel[i] and self.panel[i][0] == FAREWELL:
            self.bay_farewell(i, 'later')

    def bay_find_photo(self, i):
        self.flags[PHOTO] = '沉船底舱的旧照：有人抱着一只咩利羊，站在灯塔下面。'
        self.bay_note(self.flags[PHOTO])
        self.bay_keep_photo()
        self.notice(i, '旧照收进了纪念册。')
        self.bay_mode[i] = None
        self.tide_open(i, BOX)

    def bay_keep_photo(self):
        text = '一个人抱着一只咩利羊，站在灯塔下面。脸被海水泡花了。背面写着：「他们往北去了，我跟过去看看。」'
        if GIVEN in self.flags:
            text += '原件留给了电龙，这一页是临下来的。'
        # 合并点 tide_photo（feat/ampharos-photo）：拍过灯塔下的合照，就写明两张夹在同一页。
        # 合照要是在旧照之后才拍，由那边拍完时再调一次 bay_keep_photo()。
        if 'tide_photo' in self.flags:
            text += '旁边夹着你们和电龙的合照。'
        for seat in self.bay_seats():
            self.keep(seat, 'bay_photo', '毯子下的旧照', text)

    def bay_lamp_button(self, point):
        """灯塔下的电龙：手里有旧照时多一个选项。两种旅程（新开场 / 旧存档）的电龙面板都过这里。"""
        if PHOTO in self.flags and GIVEN not in self.flags:
            point['buttons'] = [*point['buttons'], ['give_photo', '把旧照拿给电龙看']]
        return point

    def bay_give_photo(self, i):
        if PHOTO not in self.flags:
            return
        if GIVEN in self.flags:
            return self.tide_open(i, LAMP)     # 两人一起看的时候，后按的那位也看到这一段
        self.flags[GIVEN] = '把旧照交给了电龙。天黑以后，灯塔台阶上有一道光照着北边。'
        self.bay_note(self.flags[GIVEN])
        self.bay_keep_photo()
        self.tide_open(i, LAMP)

    def bay_talk_to(self, i, n):
        """砾子：那伙人走了以后，在外面碰到他会提一句底舱。看过旧照就不提了。"""
        from activities.life import PEOPLE
        if PEOPLE[n][0] != '砾子' or self.players[i]['region'] != BAY or PHOTO in self.flags:
            return False
        if not (self.bay_calm() or self.bay_cleared()):
            return False
        self.tide_open(i, LIZI)
        return True

    # ---- 对战结果 ----
    def bay_trial_result(self, trial, key, outcome):
        if outcome != 'A':
            return
        if key in SITES and key+WON not in self.flags:
            self.flags[key+WON] = '打败了%s的黑衣人。' % PLACE[key]
            self.bay_leave[key] = None
            self.bay_note(self.flags[key+WON])
            if self.results[trial.host]:
                self.results[trial.host]['bayStory'] = key
        elif key == GYARADOS and not self.bay_calm():
            self.flags[GYARADOS] = '暴鲤龙安静下来了，小鲤鱼王都回到了它身边。'
            self.flags[DAY] = str(self.life.day(self.now))
            self.bay_step, self.bay_since = 0, self.now
            self.bay_note(self.flags[GYARADOS])

    def bay_after_result(self, i, key):
        """关掉结算画面后，让输了的黑衣人把话说完。"""
        if self.players[i]['region'] == BAY and key not in self.flags:
            self.tide_open(i, key)

    # ---- 下一步指哪 ----
    def bay_goal_here(self, home):
        """人在海湾里、事情还没了结，就先指海湾这边的下一步。"""
        return GYARADOS if home == BAY and not self.bay_calm() else None

    def bay_goal(self):
        """还没问过人时指着村口的海生婶，之后是还没救的那一处，救齐了指着暴鲤龙。"""
        if self.bay_phase() in ('before', 'burn') and TALK not in self.flags and not self.bay_rescued():
            return dict(id=AUNT, name='着火的渔村')
        key = next((k for k in SITES if k not in self.flags), None)
        if key:
            return dict(id=key, name=FREE[key][0]+' · '+PLACE[key] if key+WON in self.flags else '救出小鲤鱼王 · '+PLACE[key])
        return dict(id=GYARADOS, name='让暴鲤龙冷静下来')

    # ---- 每一帧 ----
    def bay_held(self, i):
        """镜头正在播，这位玩家先别动；正被死光推开的也一样。"""
        if self.fights[i] or self.results[i]:
            return False
        return bool(self.bay_push[i] or self.bay_scene and i in self.bay_scene['seats'])

    def bay_start(self, kind, seats):
        if self.solo:
            seats = [0, 1]
        for i in seats:
            self.stop(i)
            self.bay_push[i] = None
            self.players[i]['moving'] = False
            self.grace[i] = max(self.grace[i], self.now+SCENES[kind]+4)
            self.changes[i] += 1
        self.bay_scene = dict(kind=kind, at=self.now, seats=seats)
        if kind == 'intro':
            self.bay_beam_start('house0', self.now+INTRO_BEAM)
        elif kind == 'rain':
            self.bay_beam = None
            self.bay_shower = self.now+1e9

    def bay_tell(self, key):
        """给在场、手上空着、还没看过这一页的玩家打开它。"""
        for i in self.bay_here():
            if not self.bay_occupied(i) and key not in self.seen[i]:
                self.seen[i][key] = 1
                self.tide_open(i, key)

    def tick_bay(self):
        self.tick_bay_push()
        if self.bay_gain and self.now >= self.bay_left+LEAVE:
            i, gain = self.bay_gain
            gain[1] = self.now
            self.gains[i], self.bay_gain = gain, None
            self.changes[i] += 1
        for key, at in self.bay_leave.items():
            # 黑衣人把话说完、玩家收起对话以后才走。
            if at is None and not any((self.panel[i] and self.panel[i][0] == key) or self.fights[i] or
                                      (self.results[i] or {}).get('bayStory') == key for i in self.bay_seats()):
                self.bay_leave[key] = self.now
        for i in self.bay_seats():
            if BYE in self.flags or self.bay_legacy():
                if self.players[i]['region'] not in (BAY, HOLD):      # 下到底舱不算出门
                    self.bay_away[i] = True
                elif self.bay_away[i] and BACK not in self.seen[i]:
                    self.seen[i][BACK] = 1
        self.tick_bay_home()
        if self.bay_scene:
            return self.tick_bay_scene()
        here = self.bay_here()
        if not here:
            # 没人在湾里：光停着，屋子按进度算，下次进来就是现在该有的样子。
            self.bay_beam = self.bay_houses = None
            return
        phase = self.bay_phase()
        if phase == 'before':
            seats = [i for i in here if not self.bay_occupied(i)]
            if any(self.bay_in_village(i) for i in seats):
                self.bay_start('intro', seats)
            return
        if phase == 'burn':
            if 0 < self.bay_ask <= self.now:
                self.bay_ask = 0
                self.bay_tell(ASK)
            return self.tick_bay_beam(here)
        self.bay_beam = None
        for n, state in enumerate(self.bay_target()):
            self.bay_set_house(n, state)
        if phase == 'rain':
            self.tick_bay_after(here)
        elif phase == 'calm':
            if self.bay_offer():
                self.tick_bay_wait(here)
            elif not self.bay_legacy() and SENT not in self.flags and HOME not in self.flags:
                self.tick_bay_sendoff(here)

    def tick_bay_home(self):
        """告别以后，在线的人都去过别的地图、再有人回来：屋顶补好了，暴鲤龙等在栈桥边。
        有人一直留在湾里就先不变，免得屋子当着他的面一下子修好。旧剧情解决、没收服它的存档，进湾就算。"""
        if HOME in self.flags or self.bay_phase() != 'calm' or self.shared_story_claimed(GYARADOS):
            return
        online = [i for i in self.bay_seats() if not self.offline[i]]
        if online and all(self.players[i]['region'] not in (BAY, HOLD) for i in online):
            self.bay_empty = True
        elif self.bay_here() and (self.bay_empty or self.bay_legacy()):
            self.flags[HOME] = '沉船湾的屋顶补好了。暴鲤龙早早等在栈桥边。'
            self.bay_note(self.flags[HOME])
            self.bay_houses = None

    def tick_bay_wait(self, here):
        """回来的人第一次走近渔村，看一眼栈桥边的暴鲤龙。两位不一起来就各看各的。"""
        seats = [i for i in here if not self.bay_occupied(i) and HOMECOMING not in self.seen[i]]
        if any(self.bay_in_village(i) for i in seats):
            self.bay_start('home', seats)

    def bay_in_village(self, i):
        x, y = cell(self.players[i]['pos'])
        return x > 40 and 25 <= y <= 40

    def tick_bay_scene(self):
        scene = self.bay_scene
        kind, age = scene['kind'], self.now-scene['at']
        if kind == 'intro' and MET not in self.flags and age >= INTRO_BEAM+CHARGE+SWEEP*.85:
            self.bay_state(0)
            self.flags[MET] = '暴鲤龙在烧沉船湾的渔村。'
            self.bay_note(self.flags[MET])
            for n, state in enumerate(DAMAGE[self.bay_rescued()]):
                self.bay_set_house(n, state)
        if age < SCENES[kind]:
            return
        self.bay_scene = None
        self.bay_since = self.now
        for i in scene['seats']:
            self.changes[i] += 1
        if kind == 'intro':
            self.bay_tell(INTRO)
            # 收起第一段话以后，第二道光打在栈桥前面，再接下一段。
            self.bay_ask = -1
        elif kind == 'rain':
            self.flags[RAIN] = '暴鲤龙叫来了一场大雨，屋子上的火都灭了。'
            self.bay_note(self.flags[RAIN])
            self.bay_step = 1
        elif kind == 'plank':
            self.bay_step = 2
        elif kind == 'part':
            self.bay_step = 3
        elif kind == 'home':
            self.bay_tell(HOMECOMING)

    def tick_bay_after(self, here):
        """打赢以后一步一步走：趴下喘气 → 大雨 → 村民出来 → 推木板 → 想跟你走 → 让开水路 → 告别。
        每一步先让在场的人看完那段话，再放镜头。中途掉线、读档、离开再回来，都从没走完的那一步接着走。"""
        if self.bay_since is None:
            self.bay_since = self.now
        if self.bay_step is None:
            self.bay_step = 1 if RAIN in self.flags else 0
        idle = [i for i in here if not self.bay_occupied(i)]
        if not idle:
            return
        if self.bay_step == 3:
            if not any(self.panel[i] and self.panel[i][0] == FAREWELL for i in here):
                for i in idle:
                    self.tide_open(i, FAREWELL)
            return
        page, scene = ((DOWN, 'rain'), (RAINED, 'plank'), (PARTING, 'part'))[self.bay_step]
        if any(page not in self.seen[i] for i in idle):
            return self.bay_tell(page)
        if len(idle) == len(here) or self.now-self.bay_since > WAIT:
            self.bay_start(scene, idle)

    def tick_bay_sendoff(self, here):
        """第一次离开渔村：暴鲤龙在栈桥外抬头目送。"""
        if self.shared_story_claimed(GYARADOS):
            return
        for i in here:
            x, y = cell(self.players[i]['pos'])
            if 30 < x < 39 and 24 < y < 41 and not self.bay_occupied(i):
                self.flags[SENT] = '离开海湾时，暴鲤龙在栈桥外抬起头，一直看着你们。'
                self.bay_note(self.flags[SENT])
                return self.bay_start('sendoff', [i])

    # ---- 死光 ----
    def bay_beam_start(self, name, at=None, guard=False):
        last = self.bay_beam
        self.bay_beams += 1
        self.bay_beam = dict(n=self.bay_beams, at=self.now if at is None else at, lane=name,
                             charge=GUARD_CHARGE if guard else CHARGE, sweep=GUARD_SWEEP if guard else SWEEP,
                             px=LANES[last['lane']]['gx'] if last else 51.4)

    def bay_beam_point(self, now):
        """落点现在在哪（像素）；还没开始扫或已经收了就是 None。"""
        beam = self.bay_beam
        t = (now-beam['at']-beam['charge'])/beam['sweep']
        if not 0 <= t <= 1:
            return None
        lane = LANES[beam['lane']]
        return [(a+(b-a)*t)*TILE+TILE/2 for a, b in zip(lane['a'], lane['b'])]

    def tick_bay_beam(self, here):
        beam = self.bay_beam
        if self.bay_ask == -1:
            # 第一段话还开着：等它收起来。
            if any(self.panel[i] and self.panel[i][0] == INTRO for i in here):
                return
            self.bay_beam_start('pier', guard=True)
            self.bay_ask = self.now+GUARD_CHARGE+GUARD_SWEEP+.3
            return
        near = [i for i in here if not self.bay_occupied(i) and
                dist(self.players[i]['pos'], center(*PIER_HEAD)) < 40]
        if beam:
            end = beam['at']+beam['charge']+beam['sweep']
            house = LANES[beam['lane']]['house']
            if house is not None and self.now >= end-beam['sweep']*.2:
                self.bay_set_house(house, DAMAGE[self.bay_rescued()][house])
            if self.now < end+COOL:
                return self.bay_strike(here)
            # 靠近栈桥就再来一道；离得远照常歇一会儿。
            if not near and self.now < end+COOL+REST:
                return
        if near:
            self.bay_beam_start('pier', guard=True)
            for i in near:
                if self.now >= self.bay_guarded[i]:
                    self.bay_guarded[i] = self.now+12
                    self.notice(i, '死光打在栈桥前面，过不去。先把小鲤鱼王救出来吧。')
            return
        target = DAMAGE[self.bay_rescued()]
        todo = [n for n in range(5) if self.bay_state(n) != target[n]]
        choices = ['house%d' % n for n in todo] or [
            k for k in LANES if k != 'pier' and not (beam and k == beam['lane'])]
        self.bay_beam_start(choices[self.bay_beams % len(choices)])

    def bay_strike(self, here):
        spot = self.bay_beam_point(self.now)
        if not spot:
            return
        for i in [0, 1] if self.solo else here:
            p = self.players[i]
            if (self.now < self.bay_safe[i] or self.bay_push[i] or p['region'] != BAY or self.bay_occupied(i)
                    or dist(p['pos'], spot) > HIT):
                continue
            self.bay_safe[i] = self.now+PUSH_TIME+PUSH_REST
            dest = self.bay_escape(i)
            if dest:
                self.stop(i)
                self.bay_push[i] = (self.now, list(p['pos']), dest)
                self.bay_hit[i] = self.now
                self.changes[i] += 1

    def bay_escape(self, i):
        """推到最近的安全格：走得到、直线过去不碰墙和水、不在光的路线上。找不到就不推。"""
        pos = self.players[i]['pos']
        walls = self.walls(i, BAY)
        lane = LANES[self.bay_beam['lane']]
        a, b = center(*lane['a']), center(*lane['b'])
        start = cell(pos)
        todo, seen = deque([(start, 0)]), {start}
        while todo:
            q, n = todo.popleft()
            at = center(*q)
            if n and off_lane(at, a, b) >= SAFE and visible(pos, at, BAY, walls) and not near_gate(BAY, *q, 1):
                return list(at)
            if n < 6:
                for m in neighbours(*q):
                    if m not in seen and clear(center(*m), BAY, walls):
                        seen.add(m)
                        todo.append((m, n+1))
        return None

    def tick_bay_push(self):
        for i, push in enumerate(self.bay_push):
            if not push:
                continue
            at, a, b = push
            if self.fights[i] or self.players[i]['region'] != BAY:
                self.bay_push[i] = None
                continue
            t = min(1, (self.now-at)/PUSH_TIME)
            ease = 1-(1-t)**2
            self.players[i].update(pos=[u+(v-u)*ease for u, v in zip(a, b)], moving=False)
            if t >= 1:
                self.bay_push[i] = None
                self.changes[i] += 1

    # ---- 给客户端 ----
    def bay_sky(self, z):
        """暴鲤龙叫来的雨只下在湾里。"""
        if z != BAY or self.now >= self.bay_shower:
            return None
        scene = self.bay_scene
        return None if scene and scene['kind'] == 'rain' and self.now < scene['at']+RAIN_FALL else '阵雨'

    def bay_view(self, i, z):
        if z == HOLD:
            return dict(bay=dict(photo=PHOTO in self.flags))
        if z == TOWN:
            return dict(lampNorth=True) if GIVEN in self.flags else {}
        if z != BAY:
            return {}
        scene, beam = self.bay_scene, self.bay_beam
        out = dict(phase=self.bay_phase(), now=round(self.now, 2), houses=[self.bay_state(n) for n in range(5)],
                   houseAt=[round(t, 2) for t in self.bay_house_at], sites={k: self.bay_site(k) for k in SITES},
                   day=min(99, self.bay_days()) if self.bay_calm() else 0,
                   fire=self.bay_visible(FIRE), rained=RAIN in self.flags or self.bay_legacy(), step=self.bay_step or 0,
                   gone=self.shared_story_claimed(GYARADOS), wait=self.bay_offer(),
                   ask=any(p and p[0] == HOMECOMING for p in self.panel), child=self.bay_child(), carp=self.shared_story_claimed(CARP),
                   hold=self.bay_hold_shut(HOLD), back=self.bay_back(i))
        if FIRE in self.bay_work:
            out['fireWork'] = [self.bay_work[FIRE][0], round(self.bay_work[FIRE][1], 2)]
        if scene:
            out['scene'] = dict(kind=scene['kind'], at=round(scene['at'], 2), seats=scene['seats'],
                                span=SCENES[scene['kind']])
        if beam:
            lane = LANES[beam['lane']]
            out['beam'] = dict(n=beam['n'], at=round(beam['at'], 2), charge=beam['charge'], sweep=beam['sweep'],
                               cool=COOL, a=lane['a'], b=lane['b'], gx=lane['gx'], px=beam['px'], house=lane['house'])
        for name, at in (('feed', self.bay_feed), ('pet', self.bay_pet), ('left', self.bay_left)):
            if at is not None and self.now-at < 6:
                out[name] = round(at, 2)
        if any(t is not None and self.now-t < 2 for t in self.bay_hit):
            out['hits'] = [None if t is None or self.now-t >= 2 else round(t, 2) for t in self.bay_hit]
        return dict(bay=out)

    def bay_site(self, key):
        """guard 有人看守 / held 打赢了还绑着 / free 解开了 / gone 痕迹也收走了；work 动手按了几下。
        leave 是黑衣人开始走开的时刻（-1 = 还站着说话），freed 是解开的时刻（都只在刚发生时有）。"""
        won, free = key+WON in self.flags, key in self.flags
        if self.bay_calm() and self.bay_days() >= 1:
            return dict(state='gone')
        out = dict(state='free' if free or self.bay_calm() else 'held' if won else 'guard')
        if won and key in self.bay_leave:
            at = self.bay_leave[key]
            out['leave'] = -1 if at is None else round(at, 2)
        if key in self.bay_work:
            out['work'] = [self.bay_work[key][0], round(self.bay_work[key][1], 2)]
        if key in self.bay_freed:
            out['freed'] = round(self.bay_freed[key], 2)
        return out


def off_lane(p, a, b):
    """点到落点路线的距离（像素）。"""
    dx, dy = b[0]-a[0], b[1]-a[1]
    t = max(0, min(1, ((p[0]-a[0])*dx+(p[1]-a[1])*dy)/(dx*dx+dy*dy)))
    return dist(p, (a[0]+dx*t, a[1]+dy*t))
