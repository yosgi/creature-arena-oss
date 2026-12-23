"""Shipwreck bay: Gyarados burns the fishing village because its children were taken.
Progress is in the shared flags. Momentary things such as scenes, the beam or men walking off only
exist in memory; after loading or reconnecting the story continues from the last step in flags.
Every action carries a server time (at) and the client draws by the same clock, so both players
and anyone who reconnects see the same beam.
Each talk has at most three lines, and the rest is behind "talk more"; pictures and the goal are
enough to know where to go without reading.
"""
from collections import deque
from math import dist

from battle.encounter import member
from creatures.field_data import FORMS, ability
from world.regions import (Z, TOWN, TILE, VILLAGE_PIER, cell, center, clear, neighbours, visible,
                           near_gate)

BAY = Z('shipwreck_bay')
HOLD = Z('room.wreck_hold')
GYARADOS = 'bay'
WEST, MAST, EAST = SITES = ('bay_west', 'bay_mast', 'bay_east')
AUNT, MAN, ELDER = VILLAGERS = ('bay_aunt', 'bay_man', 'bay_elder')
FIRE, CARP = 'bay_fire', 'bay_carp'
HOUSES = tuple('bay_house%d' % n for n in range(5))
BOX, BELL = 'hold_box', 'hold_bell'
# Panels without a place on the map, which can open anywhere.
PANELS = INTRO, ASK, DOWN, RAINED, PARTING, FAREWELL, LAMP, LIZI, HOMECOMING = (
    'bay_intro', 'bay_ask', 'bay_down', 'bay_rained', 'bay_parting', 'bay_farewell', 'bay_lamp',
    'bay_lizi', 'bay_homecoming')
STORY = {GYARADOS, *SITES, *VILLAGERS, FIRE, CARP, *HOUSES, BOX, BELL, *PANELS}
# Things only looked at: no journal line, and no "something is nearby".
QUIET = {FIRE, *HOUSES}

# Saved progress (flags).
MET = 'bay_met'  # saw the arrival scene
TALK = 'bay_talk'  # heard the aunt
DAY = 'bay_day'  # the day it calmed down; saves solved under the older story do not have it
RAIN = 'bay_rain'  # the rain came and the fire is out
BYE = 'bay_bye'  # said goodbye
SENT = 'bay_sent'  # Gyarados watched them leave
# left for another map and came back: the roofs are mended and Gyarados waits by the pier
HOME = 'bay_home'
# Gyarados joined (one for the whole team); not set for one caught in an old save
JOINED = 'bay_gyarados'
DOUSED = 'bay_doused'  # the small fire at the crossroads is out
FED = 'bay_fed'  # fed the little Magikarp
PHOTO = 'bay_photo'  # the old photo from the wreck, shared by both
GIVEN = 'bay_photo_given'
WON = '_won'  # suffix: the man there is beaten but the Magikarp is still tied
BACK = 'bay_back'  # in seen: came back after the farewell

CARP_LEVEL = 8
# Afterwards the little Magikarp waits in the water west of the pier (WAIT in web/bay.js). It and
# Gyarados are in the water while people stand on the shore or the pier, so they can be reached
# from more than two cells. The Magikarp's range is a little larger and includes the first plank
# of the pier.
WAIT_AT, WATER_REACH, CARP_REACH = (45, 38), 66, 74

# Days until each house is repaired.
REPAIR = (2, 3, 4, 3, 2)
# Each rescue leaves the houses a little worse; the look changes the moment the beam passes.
BEFORE = ('whole', 'burning', 'charred', 'burning', 'whole')
DAMAGE = (('collapsed', 'burning', 'charred', 'burning', 'whole'),
          ('collapsed', 'burning', 'charred', 'collapsed', 'burning'),
          ('collapsed', 'collapsed', 'charred', 'collapsed', 'burning'),
          ('collapsed', 'collapsed', 'charred', 'collapsed', 'burning'))

# The beam.
# Each lane: from where to where it sweeps (cells), which house it hits, and the column of
# Gyarados while firing (sideways, mouth towards the target). Lanes stay more than one and a half
# cells away from villagers and things to inspect (test_bay_story checks this).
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
# This close to the point (pixels) counts as hit; a push ends at least this far from the lane.
HIT, SAFE = 22, 50
PUSH_TIME, PUSH_REST = .38, 1.2
PIER_HEAD = (47, 36)

# Scenes.
# Length in seconds. In intro the beam charges from INTRO_BEAM; in rain it starts raining at
# RAIN_FALL.
SCENES = {'intro': 7.6, 'rain': 12.0, 'plank': 5.6, 'part': 3.0, 'sendoff': 4.4, 'home': 5.0}
INTRO_BEAM = 1.3
LEAVE = 1.6  # how long it takes to swim over as a ball of light after agreeing to come along
RAIN_FALL = 3.2
# Once someone has read a talk, wait at most this long for the other one.
WAIT = 25

# Work by hand.
# Cutting ropes, opening the cage, moving stones and spraying water take this many presses; two
# players can press together.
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
# The man at the broken mast speaks differently when Lapras was not rescued yet (old saves, or
# another route).
MAST_STRANGER = (
    ('黑衣人', '哪来的小鬼？走走走，我们还没下班呢。'),
    ('A', '把笼子打开，放它们回去。'),
)
# The boss's first line only makes sense once the other two places are really lost.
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
# Action name, record after freeing, how many, and the reaction to each press.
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

# Villagers: look, outfit and where they stand in each stage (cells). Without an entry they stay
# at the registered place.
LOOKS = {AUNT: (3, 'baker'), MAN: (0, 'explorer'), ELDER: (4, 'fisher')}
HIDE = {MAN: (38, 31), ELDER: (42, 27)}  # hiding outside the entrance, watching from afar
AFTER = {ELDER: (51, 34)}  # after the rain the old boatman watches it from the inlet
# Where Aman stands while repairing: day -> cell.
MEND_AT = {0: (48, 30), 1: (48, 30), 2: (54, 30), 3: (54, 30)}

# Character cards (format in people.py).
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
    """Register the places. journey calls this once SPOTS exists; the positions follow
    regions.village.
    """
    spot(GYARADOS, BAY, *VILLAGE_PIER[-1], '暴鲤龙', 'boss', 'gyarados', 11, terrain='water',
         ally='cloyster', no_catch=True)
    spot(WEST, BAY, 19, 34, '西滩的渔网', 'gym_staff', 'houndour', 9, bench=['koffing'], bench_level=8,
         prize=0)
    spot(MAST, BAY, 39, 39, '断桅下的铁笼', 'gym_staff', 'golbat', 9, bench=['ekans'], bench_level=8,
         prize=0)
    spot(EAST, BAY, 59, 38, '东岸的木桶', 'gym_staff', 'houndoom', 10, bench=['weezing'], bench_level=9,
         prize=0)
    spot(AUNT, BAY, 42, 30, '海生婶', 'story')
    spot(MAN, BAY, 50, 33, '阿满', 'story')
    spot(ELDER, BAY, 54, 32, '老船工', 'story')
    spot(FIRE, BAY, 46, 32, '路口的小火', transient=True)
    spot(CARP, BAY, 46, 36, '小鲤鱼王', 'story', 'magikarp', CARP_LEVEL, transient=True)
    for key, name, at in zip(HOUSES, HOUSE_NAME,
                             ((45, 29), (51, 29), (57, 29), (43, 36), (59, 35))):
        spot(key, BAY, *at, name, transient=True)
    spot(BOX, HOLD, 1, 6, '木箱')
    spot(BELL, HOLD, 9, 6, '铜钟')


class BayStory:
    def init_bay(self):
        self.bay_scene = None  # scene: dict(kind, at, seats)
        self.bay_beam = None  # the current beam: dict(n, at, lane, charge, sweep, px)
        self.bay_beams = 0
        self.bay_houses = None  # how the houses look now; None = derive from progress
        self.bay_house_at = [0]*5
        self.bay_push = [None, None]  # being pushed: (start time, from, to)
        self.bay_safe = [0, 0]  # no further push before this time
        self.bay_hit = [None, None]  # last time hit (the client draws the splash)
        self.bay_guarded = [0, 0]  # cooldown of the hint at the pier
        # beaten men: None = still standing and talking, a number = when they started to walk off
        self.bay_leave = {}
        self.bay_freed = {}  # places just freed: time
        self.bay_work = {}  # progress of the work: {place: [presses, time of the last one]}
        self.bay_mode = [None, None]  # this page is first / more ("talk more") / None
        self.bay_feed = self.bay_pet = None  # last time the Magikarp was fed / Gyarados was petted
        self.bay_step = None  # step of the farewell (see tick_bay_after)
        self.bay_since = None  # waiting for both players to finish reading, since when
        self.bay_shower = 0  # rain until
        self.bay_ask = 0  # open the ASK page after the second beam
        self.bay_away = [False, False]  # left the bay since the farewell
        self.bay_empty = False  # everyone has been on another map since the farewell
        self.bay_left = None  # when Gyarados agreed to come along
        self.bay_gain = None  # the "you got Gyarados" dialog, shown after it swam over

    def bay_rescued(self):
        return sum(k in self.flags for k in SITES)

    def bay_cleared(self):
        return self.bay_rescued() == len(SITES)

    def bay_calm(self):
        return GYARADOS in self.flags

    def bay_legacy(self):
        """A save solved under the older story: the village is simply repaired, and no scenes are
        replayed.
        """
        return self.bay_calm() and DAY not in self.flags

    def bay_phase(self):
        """before (not entered), burn (rescuing), ready (all three rescued), rain (won, no
        farewell yet), calm (afterwards).
        """
        if self.bay_calm():
            return 'calm' if self.bay_legacy() or BYE in self.flags else 'rain'
        if self.bay_cleared():
            return 'ready'
        return 'burn' if MET in self.flags else 'before'

    def bay_seats(self):
        return [0] if self.solo else [0, 1]

    def bay_here(self):
        return [i for i in self.bay_seats() if self.players[i]['region'] == BAY
                and not self.offline[i]]

    def bay_occupied(self, i):
        # Do not interrupt someone riding on the water; the scene waits until they are ashore.
        return bool(self.fights[i] or self.results[i] or self.panel[i] or self.life.talk[i]
                    or self.life.lines[i] or self.players[i].get('ride'))

    def bay_note(self, text):
        for seat in self.bay_seats():
            self.record(seat, text)
        self.want_save = True

    def bay_days(self):
        """Days since it calmed down. Saves solved under the older story count as many; once
        everyone has left and returned, all houses are repaired.
        """
        if self.bay_legacy():
            return 99
        try:
            days = max(0, self.life.day(self.now)-int(self.flags.get(DAY, 0)))
            return max(days, max(REPAIR)+1) if HOME in self.flags else days
        except (TypeError, ValueError):
            return 99

    def bay_offer(self):
        """Gyarados waits by the pier and is willing to come along, until someone accepts."""
        return (HOME in self.flags and self.bay_phase() == 'calm'
                and not self.shared_story_claimed(GYARADOS))

    def bay_child(self):
        """Current form of the little Magikarp travelling with the team, or '' without one."""
        return next((m['form'] for book in self.books for m in book if m.get('bond') == CARP), '')

    def migrate_bay(self):
        """Old saves: Gyarados beaten or caught counts as solved. With only a few nets untied, the
        new story starts from the beginning.
        """
        if GYARADOS in self.flags or MET in self.flags:
            return
        if any(row.get(GYARADOS) == '胜利' or 'caught:'+GYARADOS in row for row in self.seen) or any(
                m.get('bond') == GYARADOS for book in self.books for m in book):
            self.flags[GYARADOS] = '暴鲤龙让开航道。小鱼跟在它身后。'

    def bay_target(self):
        """How the houses should look for the current progress."""
        if self.bay_phase() == 'before':
            return list(BEFORE)
        if self.bay_calm() and (RAIN in self.flags or self.bay_legacy()):
            day = self.bay_days()
            return ['fixed' if day >= n else 'mend' if day and day >= n-1 else 'out'
                    for n in REPAIR]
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
        """Whether fires burn: from entering the village until the rain."""
        return self.bay_phase() in ('burn', 'ready') or (
            self.bay_calm() and not self.bay_legacy() and RAIN not in self.flags)

    def bay_visible(self, key):
        phase = self.bay_phase()
        if key == GYARADOS:
            # Nobody can get near it before all rescues; and once a player of an old save caught
            # it, it is no longer in the sea.
            return phase in ('ready', 'calm') and not self.shared_story_claimed(GYARADOS)
        if key in SITES:
            return key not in self.flags and not self.bay_calm()
        if key == FIRE:
            return self.bay_burning() and DOUSED not in self.flags
        if key == CARP:
            return phase == 'calm'
        return True

    def bay_stand(self, key):
        """Cell of a villager in this stage, or None for the registered place."""
        phase = self.bay_phase()
        if phase == 'ready' or phase == 'rain' and RAIN not in self.flags:
            return HIDE.get(key)
        if self.bay_calm():
            if key == MAN:
                return MEND_AT.get(self.bay_days())
            return AFTER.get(key)
        return None

    def bay_point(self, point):
        """A place for the client: look and position of villagers, exclamation marks, and the
        button text where there is work to do.
        """
        k = point['id']
        if k in VILLAGERS:
            look, outfit = LOOKS[k]
            point.update(trainer=look, outfit=outfit, verb='对话')
            at = self.bay_stand(k)
            if at:
                point.update(x=at[0], y=at[1])
            if self.bay_phase() == 'burn' and (
                    TALK not in self.flags if k == AUNT
                    else not any(k in row for row in self.seen)):
                point['call'] = True
        elif k in SITES:
            point['label'] = PLACE[k]
            if k+WON in self.flags:
                point.update(kind='story', name=FREE[k][0], verb=FREE[k][0][:2],
                             label=FREE[k][0][2:])
                for f in ('bench', 'bench_level', 'prize'):
                    point.pop(f, None)
        elif k == GYARADOS and self.bay_calm():
            # No longer a boss to fight after it calmed down.
            point.update(kind='story', label='暴鲤龙', verb='邀请' if self.bay_offer() else '摸摸',
                         reach=WATER_REACH)
        elif k == CARP:
            point.update(label='小鲤鱼王', verb='邀请', x=WAIT_AT[0], y=WAIT_AT[1], reach=CARP_REACH)
            if self.shared_story_claimed(CARP):
                point['verb'] = '喂'
        if k in QUIET:
            point.update(hidden=True, quiet=True)
        return point

    def bay_walls(self, z):
        """The pier is closed before all three rescues, and nobody can step into a burning fire."""
        if z != BAY or self.bay_calm():
            return set()
        out = set() if self.bay_cleared() else {(x, y) for x, y in VILLAGE_PIER if y > PIER_HEAD[1]}
        if self.bay_visible(FIRE):
            from field.journey import SPOTS
            out.add((SPOTS[FIRE]['x'], SPOTS[FIRE]['y']))
        return out

    def bay_hold_shut(self, z):
        return z == HOLD and not self.bay_calm() and not self.bay_cleared()

    def bay_inspect(self, i, key):
        """Work by hand starts at once without a dialogue; everything else opens one."""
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
        """Cut ropes, open the cage, move stones, spray water: each press shows, and TUGS presses
        finish it. Two players can press together.
        """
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
        """One for the whole team: it goes with whoever invites it first."""
        if (self.players[i]['region'] != BAY or self.bay_phase() not in ('calm', 'rain')
            or self.shared_story_claimed(CARP)):
            return
        self.seen[i]['caught:'+CARP] = True
        self.flags[CARP] = '最小的那只鲤鱼王跟着我们一起旅行了。'
        self.add_mon(i, dict(member('magikarp', CARP_LEVEL, BAY), bond=CARP), source='gift',
                     rare=True)
        self.bay_note(self.flags[CARP])

    def bay_ride_along(self, i):
        """Gyarados comes along without a battle or a ball, one per team, with whoever agrees
        first (like Lapras). Its level is that of the battle, not above the player's current
        cap. The bond means that it cannot be released.
        """
        from creatures.field_data import ROOT
        from field.journey import SPOTS
        if self.players[i]['region'] != BAY or not self.bay_offer():
            return
        shown = self.gains[i]
        level = min(SPOTS[GYARADOS]['level'], self.level_cap(i))
        self.seen[i]['caught:'+GYARADOS] = True
        self.flags[JOINED] = '暴鲤龙离开沉船湾，跟着我们一起旅行了。'
        self.add_mon(i, dict(member(ROOT['gyarados'], level, BAY), form='gyarados', bond=GYARADOS),
                     source='gift', rare=True)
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
        """Leaving the farewell without choosing equals "later": the little Magikarp waits by the
        pier.
        """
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
        # With the lighthouse photo already taken, say that both are kept on one page. If that
        # photo comes later, dragon_photo calls bay_keep_photo() again.
        if 'tide_photo' in self.flags:
            text += '旁边夹着你们和电龙的合照。'
        for seat in self.bay_seats():
            self.keep(seat, 'bay_photo', '毯子下的旧照', text)

    def bay_lamp_button(self, point):
        """Ampharos at the lighthouse: one more option for whoever holds the old photo. The panels
        of both kinds of journeys pass through here.
        """
        if PHOTO in self.flags and GIVEN not in self.flags:
            point['buttons'] = [*point['buttons'], ['give_photo', '把旧照拿给电龙看']]
        return point

    def bay_give_photo(self, i):
        if PHOTO not in self.flags:
            return
        if GIVEN in self.flags:
            # when both look together, the one who presses second sees this part too
            return self.tide_open(i, LAMP)
        self.flags[GIVEN] = '把旧照交给了电龙。天黑以后，灯塔台阶上有一道光照着北边。'
        self.bay_note(self.flags[GIVEN])
        self.bay_keep_photo()
        self.tide_open(i, LAMP)

    def bay_talk_to(self, i, n):
        """Lizi mentions the wreck when met outside after the men left, unless the old photo was
        already seen.
        """
        from activities.life import PEOPLE
        if PEOPLE[n][0] != '砾子' or self.players[i]['region'] != BAY or PHOTO in self.flags:
            return False
        if not (self.bay_calm() or self.bay_cleared()):
            return False
        self.tide_open(i, LIZI)
        return True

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
        """After the result is closed, let the beaten man finish talking."""
        if self.players[i]['region'] == BAY and key not in self.flags:
            self.tide_open(i, key)

    def bay_goal_here(self, home):
        """In the bay, while things are not settled, point at the next step here first."""
        return GYARADOS if home == BAY and not self.bay_calm() else None

    def bay_goal(self):
        """The aunt at the entrance before anyone asked, then the place still to rescue, then
        Gyarados.
        """
        if (self.bay_phase() in ('before', 'burn') and TALK not in self.flags
            and not self.bay_rescued()):
            return dict(id=AUNT, name='着火的渔村')
        key = next((k for k in SITES if k not in self.flags), None)
        if key:
            return dict(id=key, name=FREE[key][0]+' · '+PLACE[key] if key+WON in self.flags
                        else '救出小鲤鱼王 · '+PLACE[key])
        return dict(id=GYARADOS, name='让暴鲤龙冷静下来')

    def bay_held(self, i):
        """During a scene this player stands still, and also while pushed by the beam."""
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
        """Open this page for everyone here with free hands who has not read it."""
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
            # He only walks off once he has finished and the player closed the dialogue.
            if (at is None
                and not any((self.panel[i] and self.panel[i][0] == key) or self.fights[i]
                            or (self.results[i] or {}).get('bayStory') == key
                            for i in self.bay_seats())):
                self.bay_leave[key] = self.now
        for i in self.bay_seats():
            if BYE in self.flags or self.bay_legacy():
                # going down into the wreck does not count as leaving
                if self.players[i]['region'] not in (BAY, HOLD):
                    self.bay_away[i] = True
                elif self.bay_away[i] and BACK not in self.seen[i]:
                    self.seen[i][BACK] = 1
        self.tick_bay_home()
        if self.bay_scene:
            return self.tick_bay_scene()
        here = self.bay_here()
        if not here:
            # Nobody is in the bay: the beam stops and the houses follow the progress, so the next
            # visit shows the right state.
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
        """After the farewell, once every connected player was on another map and someone returns:
        the roofs are mended and Gyarados waits by the pier.
        While someone stays in the bay nothing changes, so that no house is repaired before their
        eyes. A save solved under the older story without catching it counts on entering.
        """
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
        """The first time a returning player comes near the village, look at Gyarados by the pier.
        Two players who come separately each see it.
        """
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
            # After the first talk is closed, the second beam hits in front of the pier, and then
            # the next talk follows.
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
        """The steps after the win: it lies exhausted, heavy rain, the villagers come out, the
        plank, it wants to come along, it clears the water, farewell.
        Each step waits until those present have read the talk before the next scene. After a
        disconnect, a load or an absence it continues at the unfinished step.
        """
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
        """Leaving the village for the first time: Gyarados watches from beyond the pier."""
        if self.shared_story_claimed(GYARADOS):
            return
        for i in here:
            x, y = cell(self.players[i]['pos'])
            if 30 < x < 39 and 24 < y < 41 and not self.bay_occupied(i):
                self.flags[SENT] = '离开海湾时，暴鲤龙在栈桥外抬起头，一直看着你们。'
                self.bay_note(self.flags[SENT])
                return self.bay_start('sendoff', [i])

    def bay_beam_start(self, name, at=None, guard=False):
        last = self.bay_beam
        self.bay_beams += 1
        self.bay_beam = dict(n=self.bay_beams, at=self.now if at is None else at, lane=name,
                             charge=GUARD_CHARGE if guard else CHARGE,
                             sweep=GUARD_SWEEP if guard else SWEEP,
                             px=LANES[last['lane']]['gx'] if last else 51.4)

    def bay_beam_point(self, now):
        """Where the beam hits now (pixels), or None before the sweep or after the end."""
        beam = self.bay_beam
        t = (now-beam['at']-beam['charge'])/beam['sweep']
        if not 0 <= t <= 1:
            return None
        lane = LANES[beam['lane']]
        return [(a+(b-a)*t)*TILE+TILE/2 for a, b in zip(lane['a'], lane['b'])]

    def tick_bay_beam(self, here):
        beam = self.bay_beam
        if self.bay_ask == -1:
            # The first talk is still open: wait for it.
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
            # Near the pier another beam follows; further away it rests as usual.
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
            if (self.now < self.bay_safe[i] or self.bay_push[i] or p['region'] != BAY
                or self.bay_occupied(i) or dist(p['pos'], spot) > HIT):
                continue
            self.bay_safe[i] = self.now+PUSH_TIME+PUSH_REST
            dest = self.bay_escape(i)
            if dest:
                self.stop(i)
                self.bay_push[i] = (self.now, list(p['pos']), dest)
                self.bay_hit[i] = self.now
                self.changes[i] += 1

    def bay_escape(self, i):
        """Push to the nearest safe cell: reachable, in a straight line without walls or water,
        and off the lane. No push when there is none.
        """
        pos = self.players[i]['pos']
        walls = self.walls(i, BAY)
        lane = LANES[self.bay_beam['lane']]
        a, b = center(*lane['a']), center(*lane['b'])
        start = cell(pos)
        todo, seen = deque([(start, 0)]), {start}
        while todo:
            q, n = todo.popleft()
            at = center(*q)
            if (n and off_lane(at, a, b) >= SAFE and visible(pos, at, BAY, walls)
                and not near_gate(BAY, *q, 1)):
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

    def bay_sky(self, z):
        """The rain Gyarados calls only falls in the bay."""
        if z != BAY or self.now >= self.bay_shower:
            return None
        scene = self.bay_scene
        return (None if scene and scene['kind'] == 'rain' and self.now < scene['at']+RAIN_FALL
                else '阵雨')

    def bay_view(self, i, z):
        if z == HOLD:
            return dict(bay=dict(photo=PHOTO in self.flags))
        if z == TOWN:
            return dict(lampNorth=True) if GIVEN in self.flags else {}
        if z != BAY:
            return {}
        scene, beam = self.bay_scene, self.bay_beam
        out = dict(phase=self.bay_phase(), now=round(self.now, 2),
                   houses=[self.bay_state(n) for n in range(5)],
                   houseAt=[round(t, 2) for t in self.bay_house_at],
                   sites={k: self.bay_site(k) for k in SITES},
                   day=min(99, self.bay_days()) if self.bay_calm() else 0,
                   fire=self.bay_visible(FIRE), rained=RAIN in self.flags or self.bay_legacy(),
                   step=self.bay_step or 0, gone=self.shared_story_claimed(GYARADOS),
                   wait=self.bay_offer(), ask=any(p and p[0] == HOMECOMING for p in self.panel),
                   child=self.bay_child(), carp=self.shared_story_claimed(CARP),
                   hold=self.bay_hold_shut(HOLD), back=self.bay_back(i))
        if FIRE in self.bay_work:
            out['fireWork'] = [self.bay_work[FIRE][0], round(self.bay_work[FIRE][1], 2)]
        if scene:
            out['scene'] = dict(kind=scene['kind'], at=round(scene['at'], 2), seats=scene['seats'],
                                span=SCENES[scene['kind']])
        if beam:
            lane = LANES[beam['lane']]
            out['beam'] = dict(n=beam['n'], at=round(beam['at'], 2), charge=beam['charge'],
                               sweep=beam['sweep'], cool=COOL, a=lane['a'], b=lane['b'],
                               gx=lane['gx'], px=beam['px'], house=lane['house'])
        for name, at in (('feed', self.bay_feed), ('pet', self.bay_pet), ('left', self.bay_left)):
            if at is not None and self.now-at < 6:
                out[name] = round(at, 2)
        if any(t is not None and self.now-t < 2 for t in self.bay_hit):
            out['hits'] = [None if t is None or self.now-t >= 2 else round(t, 2)
                           for t in self.bay_hit]
        return dict(bay=out)

    def bay_site(self, key):
        """guard (someone on guard), held (beaten but still tied), free (freed), gone (traces
        removed); work counts the presses.
        leave is when the man started to walk off (-1 = still talking), freed when it was freed;
        both only exist right after it happened.
        """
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
    """Distance in pixels from a point to the lane."""
    dx, dy = b[0]-a[0], b[1]-a[1]
    t = max(0, min(1, ((p[0]-a[0])*dx+(p[1]-a[1])*dy)/(dx*dx+dy*dy)))
    return dist(p, (a[0]+dx*t, a[1]+dy*t))
