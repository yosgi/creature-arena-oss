"""Chapter four story: the city without trainers, the ball-handover day, the volunteer battle and
the stopped clock tower.
- Its three zones hang on the east side of the lake and need no earlier chapter. All events are
optional and work in any order.
- The harbour gym is a ball-free gym: a trainer first accepts its rules, and its free partners
cannot be invited after a win (no_catch).
- Held day: a trainer leaves all balls with the homing society. Until then they cannot throw,
invite, or keep a hooked partner; the server refuses. The starter runs off into the misty woods
and is found by following its marks. With two trainers each starter goes its own way, and each
sees only their own marks; they meet deep in the woods.
- The Koffing swarm there is the volunteer battle: only the starters fight (starter_only takes
index 0 of the book), and the team itself never changes, so a retreat, a disconnect or an error
leaves it intact. In solo play the AI rival brings her own starter. Only the battle started there
counts (the id of trial.site). Its real result is recorded and every held ball goes back once; a
retreat or a disconnect does not count. After HOLD seconds the balls come back by themselves, and
they can be fetched at any time.
- The stopped clock tower can be fought at once. Finding both gears, having them repaired and
turning the hand back first gives a calmer arena (STEPS['clocktower']).
- The boatbuilder Ashore: whoever finished the lighthouse story sees him notice the old rescue
badge, but he explains nothing, and no real name appears.
- The faceless figure only shows from afar in mist or at night, at a different place each day, and
leaves after one look. It cannot be fought or invited.
- Held days, rules and sightings are per trainer; the gears and the clock are shared flags. Entry
points catch their own exceptions.
"""
import copy
import logging
import math

from i18n import listing, say
from stories.episode import Episode
from world.places import SPOTS
from world.regions import GYM_ROOMS, Z

GYM = 'fog_gym'
SWARM = 'fog_swarm'
GEARS = ('gear0', 'gear1')
# Where the starter of each seat runs: seat 0 (also solo) north, seat 1 south. The marks are found
# in order.
MARKS = (('chase_a0', 'chase_a1'), ('chase_b0', 'chase_b1'))
ALL_MARKS = MARKS[0]+MARKS[1]
FACELESS = ('faceless0', 'faceless1', 'faceless2')
# Story panels handled here. The gym, the boss and the gears use the common flow.
STORY = {'hall_keeper', 'roster', 'ashore', 'wujian', SWARM, *ALL_MARKS, *FACELESS}
# Places only one trainer sees: their own marks and a faceless figure they have not looked at; see
# ch4_seat_visible.
SEAT_SPOTS = {*ALL_MARKS, *FACELESS}
# Leftovers of an earlier version of this chapter in the misty woods. They stay hidden while the
# chapter is closed for roadworks.
LEFTOVERS = {'gear1', SWARM, *ALL_MARKS, *FACELESS}
# Story goals of chapter four: inside its zones, signposts and the red mark point here first
# (signs.goal).
GOALS = [GYM, 'hall_keeper', 'clocktower', 'roster', 'ashore']
STATES = (None, 'chasing', 'done')
RESULTS = (None, 'victory', 'loss', 'draw')
# How long balls are held, in seconds of Field.now: two game days.
HOLD = 960
# Thanks of the homing society after the Koffing battle.
THANKS = 30
MAX_BALLS = 30
# Key set once Ashore has repaired the gears: the last step of STEPS['clocktower']. It has to be a
# place in SPOTS, because signposts point there.
FIXED = 'ashore'


def fresh_hold():
    return dict(state=None, balls=0, until=0, marks=[], result=None)


def fresh_state():
    return dict(hold=[fresh_hold(), fresh_hold()], code=[False, False], rescue=[False, False],
                faceless=[0, 0])


# Dialogue.
KEEPER = ('会馆里坐着一位系围裙的老婆婆，大家叫她栖婆婆。墙边的木柜里一格一格放着精灵球，每格都贴着名字。\n'
          '「今天是托球日。把精灵球交给会馆保管两天，伙伴们不在球里，想去哪儿就去哪儿。」'
          '她往窗外看了一眼，「雾林里来了一群瓦斯弹，堵住了小路。会馆的伙伴们正要过去，人手不太够呢。」')
KEEPER_CHASING = ('栖婆婆把你的精灵球放进写着你名字的那一格。\n'
                  '「{starter}跟着会馆的伙伴们跑进雾林去了。顺着它留下的记号找吧，它不会走远的。」')
KEEPER_DONE = {
    'victory': '栖婆婆把精灵球一个一个放回你手里。「雾林的小路通了。{starter}是自己要去的，你要好好夸夸它。」',
    'loss': '栖婆婆把精灵球一个一个放回你手里。「瓦斯弹散了一些，剩下的会馆的伙伴们会慢慢劝走。{starter}已经很勇敢了。」',
    'draw': '栖婆婆把精灵球一个一个放回你手里。「不分胜负也好，大家都平平安安回来了。」',
}
# When the old host has died in the long-way ending of the misty woods (stories/fog.py), Uncle
# Huai takes over the held day. Earlier entries in the book remain, and he returns balls still
# held.
HOST_KEEPER = ('会馆里坐着一位戴眼镜的老人，大家叫他槐叔。墙边的木柜里一格一格放着精灵球，每格都贴着名字，都是栖婆婆的字。\n'
               '「往后托球日由我来办。把精灵球交给会馆保管两天，伙伴们不在球里，想去哪儿就去哪儿。」'
               '他往窗外看了一眼，「雾林南边的洼地来了一群瓦斯弹，堵住了小路。会馆的伙伴们正要过去，人手不太够呢。」')
HOST_CHASING = ('槐叔翻开托球名册，指给你看写着你名字的那一格，精灵球都在里面。\n'
                '「{starter}跟着会馆的伙伴们跑进雾林去了。顺着它留下的记号找吧，它不会走远的。」')
HOST_DONE = {
    'victory': '槐叔翻开托球名册，找到写着你名字的那一页。「雾林的小路通了。{starter}是自己要去的，你要好好夸夸它。」',
    'loss': '槐叔翻开托球名册，找到写着你名字的那一页。「剩下的瓦斯弹，会馆的伙伴们会慢慢劝走。{starter}已经很勇敢了。」',
    'draw': '槐叔翻开托球名册，找到写着你名字的那一页。「不分胜负也好，大家都平平安安回来了。」',
}
HOST_ROSTER = '\n名册前面那些字，都是栖婆婆一笔一笔写的。'
# After the direct ending the mist fox came home with the old host.
KEEPER_FOX = '\n雾面狐趴在她脚边打盹，听见你的脚步声，耳朵动了动。'
# Where this Koffing swarm came from, once the story of the misty woods is over.
SWARM_AFTER = {
    'straight': '\n领头的双弹瓦斯不在了，这几只跑散了，挤在这片洼地里不肯走。',
    'detour': '\n它们是新来的，还没找到林子中央的双弹瓦斯。',
}
KEEPER_LOST = '\n「洼地里的瓦斯弹还在。不着急，{starter}缓过来了还能再去。」'
HANDOVER_LOG = '托球日：把精灵球交给归巢会会馆保管。初始伙伴跟着会馆的伙伴们跑进了城外雾林。'
CANCEL_NOTE = '{host}把精灵球还给你。「不急，什么时候想好了再来。」'
EXPIRE_NOTE = '托球日过去了。归巢会把精灵球送了回来，初始伙伴也自己跑回了你身边。'
RETURN_NOTE = '归巢会把保管的精灵球还给了你（{n} 个）。'
HOLDING = '精灵球在归巢会会馆保管着，托球日不能收服伙伴。'
SHOP_HOLDING = '你的精灵球在归巢会那里保管着，等取回来再买吧。'
HELD_GAIN = '捡到的 {n} 个精灵球先寄到归巢会，和你的那份放在一起。'
# The society may hold more balls than the bag limit. What does not fit on return is paid in coins
# at the shop price, so nothing is lost.
MAX_HELD = 99
BALL_PRICE = 5
SWARM_RETRY = '瓦斯弹还没散。{starter}喘了口气，又站回洼地边上。休息一下，可以再试一次。'
MARK_TEXT = {
    'chase_a0': '泥地上有一串熟悉的小脚印，旁边落着一片会馆伙伴的羽毛。脚印往雾更浓的地方去了。',
    'chase_a1': '一截树枝被咬断了，断口还是新的。地上的脚印和几只别的伙伴的脚印混在一起，往雾林深处去了。',
    'chase_b0': '水边的软泥上有一串熟悉的小脚印，绕过一块石头，往南边去了。',
    'chase_b1': '一丛灌木上挂着一小撮毛。再往前，雾里传来一阵咳嗽似的怪声。',
}
MARK_LOG = '在城外雾林找到了初始伙伴留下的记号。'
MARKS_DONE = '记号都找到了：它们都往雾林深处的那片洼地去了。'
SWARM_IDLE = '雾林深处的洼地里飘着一股怪味。路边插着一块会馆的木牌：「托球日清理，请勿靠近。」'
SWARM_WAIT = '洼地里的雾太浓了，看不清里面有什么。先顺着记号找到你的伙伴吧。'
SWARM_READY = ('雾里蹲着一群瓦斯弹，鼓着身子往外喷气。{starter}站在洼地边上，回头看了你一眼，又转过去，挡在会馆的小伙伴们前面。\n'
               '你的精灵球不在身边。这一场，是它自己要上的。')
SWARM_DONE = '洼地里的雾散了一半，瓦斯弹都不见了。地上留着几串小小的脚印，往古城的方向去了。'
SWARM_RESULT = {'victory': '托球日 · 伙伴自愿出战 · 赢了', 'loss': '托球日 · 伙伴自愿出战 · 没能赶走它们',
                'draw': '托球日 · 伙伴自愿出战 · 平手'}
ROSTER = ('会馆角落的架子上放着一本厚厚的名册，封面写着「认不出训练家的伙伴」。\n'
          '每一页都画着一只伙伴：提灯魂、旧伞妖、钟摆猫……旁边记着它们在城里的什么地方被看见，'
          '「认人」那一栏全是空的。有几页写着同一句话：「它好像在等人，又好像忘了在等谁。」')
ROSTER_LOG = '在归巢会会馆读了「认不出训练家的伙伴」名册。'
ASHORE = ('修船坊里很暖和。一位头发花白的老师傅站在工具墙下磨刨刃，大家都叫他阿岸。\n屋子另一头的船台上架着他刚补好船底的小渔船。\n'
          '「城里的伙伴？它们不归谁，也不躲谁。」他用刨子推了一下木板，「你对它们好，它们记得。」')
ASHORE_GEARS = '\n你把两枚旧齿轮摆在工作台上。阿岸拿起来看了看：「钟楼里的。锈住了，磨一磨还能用。」'
ASHORE_FIXED = '\n阿岸修好的两枚齿轮擦得发亮。「装回去的时候，指针要往回拨一格。」'
ASHORE_RESCUE = '\n阿岸的目光在你背包上那枚旧徽章上停了一下，手里的刨子也停了。'
RESCUE_DONE = ('阿岸看了那枚徽章一眼，没有伸手去接。过了一会儿，他低头接着刨木板。'
               '「……今天雾大，回去的路上看着点脚下。」他说起了明天的潮水，没再提徽章。')
RESCUE_LOG = '修船坊的阿岸看见了那枚旧徽章，沉默了一会儿，说起了别的事。'
FIX_NOTE = '阿岸修好了钟楼的两枚旧齿轮。'
WUJIAN = {
    'before': ('馆主雾见坐在一排钟下面，每一只钟走的时间都不一样。「这里的伙伴都是自己来的，没有谁的球。'
               '想比赛，先记住雾港的规矩。」'),
    'after': '雾见替每一只出过场的伙伴梳了梳毛。「它们回去以后，会跟别的伙伴讲起你。在这座城里，这比徽章还难得。」',
}
CODE = ('墙上的木牌写着雾港规矩：\n「一、这里的伙伴不归任何人。二、赢了也不带走谁。三、输赢都要好好道别。」\n'
        '雾见看着你：「答应了，我们就开始。」')
CODE_LOG = '在雾港道馆立下了雾港规矩：伙伴不归任何人，赢了也不带走谁。'
NO_CATCH = '这里的伙伴不跟任何人走。'
FACE_TEXT = (
    '雾里站着一个小小的身影，披着雾色的斗篷。它好像在看你，可兜帽下面什么也没有——没有眼睛，没有嘴。',
    '又是那个没有脸的小小身影。它歪了歪头，像是认出了你。',
    '它离你比上次近了一点。雾一动，它就不见了，原地只剩一圈慢慢散开的雾。',
)
FACE_LOG = '在雾里远远看见了一个没有脸的小小身影。'
GEAR_NOTE = {'gear0': '从运河边捞起一枚生锈的旧齿轮。', 'gear1': '在雾林的树根下找到一枚旧齿轮，齿上缠着青苔。'}
CLOCK_NOTE = '指针往回拨了一格，停了很久的钟楼「当」地响了一声。雾散开一些，钟里的灯火晃得没那么急了。'


def register(places):
    """Register places, gear clues and texts of chapter four in the shared tables."""
    spot = places.spot
    # The harbour gym. rec is the recommended level used by balance_report.py.
    # code: each trainer accepts the rules first; no_catch: no invitation after a win.
    spot(GYM, Z('room.fog_gym'), *GYM_ROOMS['room.fog_gym']['stage'], '雾港道馆', 'gym', 'horolynx', 19,
         ally='lanternshade', bench=['lanternshade', 'xatu'], bench_level=17, power=2.1,
         badge='雾港徽章', rec=19, code=True, no_catch=True)
    places.AFTER.update({
        GYM: '雾见把雾港徽章放进你手心。「它们是自己来的，也会自己回去。谢谢你好好跟它们道别。」',
        'clocktower': '宫灯魂的火慢慢暗下来，飘回钟楼顶上，天然鸟跟在后面。过了一会儿，整座城的钟都「当」地响了一声。',
        SWARM: '瓦斯弹们散开了，雾林的小路又能走了。会馆的伙伴们围着你的初始伙伴转圈。',
    })
    places.DETAIL.update({
        GYM: '馆主雾见站在一排钟下面。「这里的伙伴都是自愿来的。三只轮流上，赢了也不带走谁。」',
        'clocktower': ('钟楼的大钟停在一个奇怪的时刻。钟面后面亮着一盏宫灯似的火，一闪一闪，像在等指针再走起来；'
                       '旁边蹲着一只天然鸟，一只眼睛看着过去，一只看着以后。'),
    })
    # The boss at the stopped clock tower can be fought at once; both gears, repaired by Ashore,
    # give a calmer arena.
    spot('clocktower', Z('clock_district'), 16, 18, '钟楼停摆', 'boss', 'lanternshade', 19,
         terrain='electric', ally='lanternwisp', bench=['xatu'], bench_level=19, power=4.0,
         calm='neutral', rec=19, foe='宫灯魂')
    spot('gear0', Z('fog_harbor'), 20, 30, '运河边的旧齿轮')
    spot('gear1', Z('fog_woods'), 24, 38, '树根下的旧齿轮')
    places.CLUES.update({
        'gear0': '运河边的石缝里卡着一样东西，锈得发红，边上一圈细细的齿。',
        'gear1': '一棵老树的树根缠着一样圆圆的铁东西，青苔下面露出几个齿。',
    })
    places.STEPS['clocktower'] = [*GEARS, FIXED]
    # The volunteer battle: starters only, invitation only (in solo play the AI rival takes the
    # second seat), no throwing and no inviting.
    spot(SWARM, Z('fog_woods'), 30, 40, '雾林深处的瓦斯弹群', 'boss', 'koffing', 17, terrain='neutral',
         ally='koffing', bench=['koffing'], bench_level=16, power=1.3, ally_power=1.0,
         coop_only=True, starter_only=True, no_catch=True, rec=17)
    # Story places.
    spot('hall_keeper', Z('room.homing_hall'), 2, 6, '栖婆婆', 'story')
    spot('roster', Z('room.homing_hall'), 8, 4, '认不出训练家的伙伴名册', 'story')
    # Ashore stands under the tool wall, 3 cells away from the counter (5,3) and from the door
    # (test_layout). ASHORE describes that place.
    spot('ashore', Z('room.shipwright'), 8, 6, '老船匠阿岸', 'story')
    x, y = GYM_ROOMS['room.fog_gym']['stage']
    spot('wujian', Z('room.fog_gym'), x+3, y, '馆主雾见', 'story', trainer=10)
    for key, (x, y) in zip(ALL_MARKS, [(20, 12), (24, 32), (52, 14), (48, 30)]):
        spot(key, Z('fog_woods'), x, y, '熟悉的小脚印', 'story')
    for key, (zid, x, y) in zip(FACELESS,
                                [('fog_harbor', 40, 8), ('clock_district', 20, 12),
                                 ('fog_woods', 34, 16)]):
        spot(key, Z(zid), x, y, '雾里的小小身影', 'story', 'faceless')
    places.GYM_DIALOGUE.update({
        'fog_gym': [('雾见', '小时候我以为钟走得准，就能让该回来的人都赶上最后一班船。后来修了半辈子钟，才知道有些等待没法催。'),
                ('雾见', '这里的伙伴都是自己走进来的。我想让它们随时也能自己走出去。对战时，你会替谁做决定？')],
    })
    places.gym_staff('fog_gym', 'room.fog_gym', '', [
         ('乌白', 'xatu', 16,
          '我守门也修钟。今天钟慢两分，但我出手可没跟着慢。'),
         ('阿檐', 'lanternshade', 18,
          '钟台陪练阿檐。要是听见铃响了，就当是我给你加油。')])
    places.SETTLED.update(GEAR_NOTE, clocktower=CLOCK_NOTE)
    places.VERBS.update(dict.fromkeys(GEARS, '捡起齿轮'))


class ChapterFour:
    """Mixed into Field. Public entry points never raise."""

    def init_ch4(self):
        self.ch4 = fresh_state()

    def ch4_seats(self):
        return [0] if self.solo else [0, 1]

    def ch4_holding(self, i):
        """Whether this trainer's balls are held by the society: no throwing, no inviting, and
        hooked partners fall back into the water.
        """
        try:
            return self.ch4['hold'][i]['state'] == 'chasing'
        except Exception:
            logging.exception('Chapter four hold check failed')
            return False

    def ch4_marks(self, i):
        return MARKS[i] if i in (0, 1) else ()

    def ch4_marks_done(self, i):
        return list(self.ch4['hold'][i]['marks']) == list(self.ch4_marks(i))

    def ch4_face_now(self):
        """Where the faceless figure is today: only in mist or at night, at a different place each
        day.
        """
        from activities.life import HOUR
        if self.sky != '薄雾' and not self.life.night(self.now):
            return None
        day = int((self.life.offset+self.now)//(24*HOUR))
        return FACELESS[day % len(FACELESS)]

    def ch4_visible(self, k):
        """Visibility for the whole world. Marks and faceless figures are filtered per trainer in
        ch4_seat_visible.
        """
        if k in FACELESS:
            return self.ch4_face_now() == k
        return k in STORY

    def ch4_seat_visible(self, i, k):
        """Places for one trainer only: the next mark they are following, and a faceless figure
        not seen today.
        """
        try:
            if k in ALL_MARKS:
                h = self.ch4['hold'][i]
                mine = self.ch4_marks(i)
                if h['state'] != 'chasing' or k not in mine or (self.solo and i):
                    return False
                # Marks already found stay (as done), and only the next one appears.
                return mine.index(k) <= len(h['marks'])
            if k in FACELESS:
                return not self.ch4['faceless'][i] & (1 << FACELESS.index(k))
            return True
        except Exception:
            logging.exception('Chapter four seat visibility failed')
            return False

    def ch4_done(self, i, k):
        """Whether this place needs no hint any more."""
        h = self.ch4['hold'][i]
        if k == 'hall_keeper':
            return h['state'] is not None
        if k == SWARM:
            return h['state'] != 'chasing' or not self.ch4_marks_done(i)
        if k in ALL_MARKS:
            return k in h['marks']
        if k == 'ashore':
            return ('ashore' in self.seen[i] and not self.ch4_rescue_open(i)
                    and not self.ch4_fix_open())
        return k in self.seen[i]

    def ch4_rescue_open(self, i):
        return self.seen[i].get('lamplight') == 'done' and not self.ch4['rescue'][i]

    def ch4_fix_open(self):
        return all(g in self.flags for g in GEARS) and FIXED not in self.flags

    def ch4_goals(self, i):
        self.ch4_check()
        try:
            return [k for k in GOALS if not self.ch4_goal_done(i, k)]
        except Exception:
            logging.exception('Chapter four goals failed')
            return []

    def ch4_goal_done(self, i, k):
        if k in (GYM, 'clocktower'):
            return self.seen[i].get(k) == '胜利'
        if k == 'hall_keeper':
            return self.ch4['hold'][i]['state'] == 'done'
        return k in self.seen[i]

    def ch4_goal_spot(self, i, k):
        """During a held day point at the next mark, and at the deep woods once all are found."""
        if k == 'hall_keeper' and self.ch4['hold'][i]['state'] == 'chasing':
            left = [m for m in self.ch4_marks(i) if m not in self.ch4['hold'][i]['marks']]
            return left[0] if left else SWARM
        return k

    def ch4_code_ok(self, i):
        return bool(self.ch4['code'][i])

    def ch4_return(self, i):
        """Return the held balls to the bag. The count is cleared first, so they are returned only
        once. What does not fit (the limit is 30) is paid in coins at the shop price.
        """
        h = self.ch4['hold'][i]
        n, h['balls'] = h['balls'], 0
        bag = self.life.bags[i]
        room = max(0, MAX_BALLS-bag['balls'])
        bag['balls'] += min(n, room)
        extra = max(0, n-room)
        if extra:
            self.life.coins[i] += extra*BALL_PRICE
            self.big(i,
                        say('背包装不下的 {extra} 个精灵球，归巢会按 {price} 金币一个折给了你。', extra=extra,
                            price=BALL_PRICE))
        return n

    def ch4_gain_balls(self, i, n):
        """Balls received on a held day are sent to the society and come back with the others.
        Return True when they were stored, so the caller must not add them to the bag.
        """
        try:
            if not self.ch4_holding(i) or type(n) is not int or n <= 0:
                return False
            h = self.ch4['hold'][i]
            h['balls'] = min(MAX_HELD, h['balls']+n)
            return True
        except Exception:
            logging.exception('Chapter four ball deposit failed')
            return False

    def ch4_shop_ok(self, i, item):
        """No balls are sold on a held day, because the bag limit would cut them off."""
        return item != 'balls' or not self.ch4_holding(i)

    def ch4_finish_hold(self, i, state, result=None):
        n = self.ch4_return(i)
        self.ch4['hold'][i].update(state=state, until=0, marks=[], result=result)
        v = getattr(self, 'invite', None)
        if isinstance(v, dict) and v.get('id') == SWARM and v.get('host') == i:
            self.invite = None
        return n

    def ch4_release(self):
        """The road to the homing society is closed until this chapter is rebuilt, so an old save
        with held balls gets them back at once.
        """
        if not self.roadworks:
            return
        for i in self.ch4_seats():
            if self.ch4_holding(i):
                self.ch4_finish_hold(i, None)

    def ch4_host(self):
        """The host at the society: the old host, or Uncle Huai after her death. Returns the
        fields for the map and the signpost.
        """
        from stories.fog import HOST, HOST_LOOK, KEEPER_LOOK, END, STRAIGHT
        if self.fog_keeper_gone():
            out = dict(name=HOST, trainer=HOST_LOOK)
            if self.fog_dreamt():  # after its evening at the bridge the fox has moved in here
                out['pet'] = 'hazefox'
            return out
        out = dict(name='栖婆婆', trainer=KEEPER_LOOK, pose='stand', tool=True)
        if self.flags.get(END) == STRAIGHT:
            out['pet'] = 'hazefox'
        return out

    def ch4_swarm_note(self):
        from stories.fog import END
        return SWARM_AFTER.get(self.flags.get(END), '')

    def ch4_panel(self, i, key, ticket):
        try:
            text, buttons, form = self._ch4_panel(i, key)
        except Exception:
            logging.exception('Chapter four panel failed')
            text, buttons, form = '', [], ''
        title = self.ch4_host()['name'] if key == 'hall_keeper' else SPOTS[key]['name']
        return dict(ticket=ticket, id=key, title=title, text=text, buttons=buttons, form=form,
                    level=0)

    def ch4_starter(self, i):
        from creatures.field_data import FORMS
        try:
            return FORMS[self.books[i][0]['form']]
        except Exception:
            return '初始伙伴'

    def _ch4_panel(self, i, key):
        ch = self.ch4
        h = ch['hold'][i]
        starter = self.ch4_starter(i)
        if key == 'hall_keeper':
            gone = self.fog_keeper_gone()
            fox = KEEPER_FOX if self.ch4_host().get('pet') else ''
            if h['state'] == 'chasing':
                found = len(h['marks'])
                text = (say(HOST_CHASING if gone else KEEPER_CHASING, starter=starter)
                        + say('\n记号 {found} / {count}', found=found, count=len(self.ch4_marks(i))))
                if h['result'] == 'loss':
                    text += say(KEEPER_LOST, starter=starter)
                return text, [['cancel', '先取回精灵球']], ''
            if h['state'] == 'done':
                lines = HOST_DONE if gone else KEEPER_DONE
                return (say(lines.get(h['result'] or 'draw', lines['draw']), starter=starter)
                        + (HOST_ROSTER if gone else fox)), [], ''
            return (listing([HOST_KEEPER if gone else KEEPER, fox], '')
                    + say('\n背包里的精灵球：{n} 个', n=self.life.bags[i]['balls'])), [
                        ['handover', '把精灵球交给会馆']], ''
        if key == 'roster':
            return ROSTER, [], ''
        if key == 'ashore':
            text, buttons = ASHORE, []
            if FIXED in self.flags:
                text += ASHORE_FIXED
            elif self.ch4_fix_open():
                text += ASHORE_GEARS
                buttons.append(['repair', '请阿岸修好齿轮'])
            if ch['rescue'][i]:
                text += '\n'+RESCUE_DONE
            elif self.ch4_rescue_open(i):
                text += ASHORE_RESCUE
                buttons.append(['badge', '问他怎么了'])
            return text, buttons, ''
        if key == 'wujian':
            if self.seen[i].get(GYM) == '胜利':
                return WUJIAN['after'], [], ''
            return WUJIAN['before'], [], ''
        if key in ALL_MARKS:
            if key in h['marks']:
                return MARK_TEXT[key]+'\n（已经找过这里了。）', [], ''
            return MARK_TEXT[key], [['follow', '顺着记号追']], ''
        if key == SWARM:
            if h['state'] == 'chasing' and self.ch4_marks_done(i):
                if SWARM in self.busy_sites:
                    return '这里已经有人在挑战了。', [], 'koffing'
                text = SWARM_RETRY if h['result'] == 'loss' else SWARM_READY
                return say(text, starter=starter)+self.ch4_swarm_note(), [
                    ['volunteer', say('让{starter}上场', starter=starter)]], 'koffing'
            if h['state'] == 'chasing':
                return SWARM_WAIT, [], ''
            if h['state'] == 'done':
                return SWARM_DONE, [], ''
            return SWARM_IDLE+self.ch4_swarm_note(), [], ''
        if key in FACELESS:
            n = bin(ch['faceless'][i]).count('1')
            return FACE_TEXT[min(n, len(FACE_TEXT)-1)], [['watch', '静静地看着它']], 'faceless'
        return '', [], ''

    def ch4_code_panel(self, i, key, ticket):
        """The harbour gym: until the rules are accepted, that button replaces the challenge."""
        s = SPOTS[key]
        return dict(ticket=ticket, id=key, title=s['name'], text=CODE, buttons=[['code', '答应雾港规矩']],
                    form=s['form'], level=s['level'])

    def ch4_resolve(self, i, key, cmd):
        try:
            self._ch4_resolve(i, key, cmd)
        except Exception:
            logging.exception('Chapter four action failed')

    def _ch4_resolve(self, i, key, cmd):
        ch = self.ch4
        h = ch['hold'][i]
        if key == GYM and cmd == 'code' and not ch['code'][i]:
            ch['code'][i] = True
            self.record(i, CODE_LOG)
            self.notice(i, '雾见点点头。「那我们开始吧。」')
            return self.inspect(i, key)
        if key == 'hall_keeper' and cmd == 'handover' and h['state'] is None:
            bag = self.life.bags[i]
            n = max(0, min(MAX_BALLS, int(bag['balls'])))
            bag['balls'] = 0
            h.update(state='chasing', balls=n, until=self.now+HOLD, marks=[], result=None)
            self.record(i, HANDOVER_LOG)
            return self.notice(i,
                               say('交出了 {n} 个精灵球。{starter}跑出会馆，往城外雾林去了。', n=n,
                                   starter=self.ch4_starter(i)))
        if (key == 'hall_keeper' and cmd == 'cancel' and h['state'] == 'chasing'
            and not self.fights[i]):
            self.ch4_finish_hold(i, None)
            return self.notice(i, say(CANCEL_NOTE, host=self.ch4_host()['name']))
        if key == 'roster':
            return
        if key in ALL_MARKS and cmd == 'follow' and h['state'] == 'chasing':
            mine = self.ch4_marks(i)
            if key in mine and key not in h['marks'] and mine.index(key) == len(h['marks']):
                h['marks'].append(key)
                self.record(i, MARK_LOG)
                return self.notice(i, MARKS_DONE if self.ch4_marks_done(i) else MARK_TEXT[key])
            return
        if (key == SWARM and cmd == 'volunteer' and h['state'] == 'chasing'
            and self.ch4_marks_done(i)):
            # No extra mark is needed: only a battle started here has the site id fog_swarm
            # (ch4_after_trial).
            return self.request(i, SWARM, True)
        if key == 'ashore' and cmd == 'repair' and self.ch4_fix_open():
            self.flags[FIXED] = FIX_NOTE
            self.record(i, FIX_NOTE)
            return self.announce(listing([FIX_NOTE, '「装回去的时候，指针要往回拨一格。」'], ''))
        if key == 'ashore' and cmd == 'badge' and self.ch4_rescue_open(i):
            ch['rescue'][i] = True
            self.record(i, RESCUE_LOG)
            return self.notice(i, RESCUE_DONE)
        if key in FACELESS and cmd == 'watch':
            bit = 1 << FACELESS.index(key)
            if not ch['faceless'][i] & bit:
                ch['faceless'][i] |= bit
                self.record(i, FACE_LOG)
                self.seen[i].setdefault('faceless', '目击')
                return self.notice(i, '它转过身，走进雾里不见了。')

    def ch4_request_ok(self, i, key):
        """Server check before a request: the gym needs its rules accepted, and the volunteer
        battle a trainer on a held day who found every mark.
        """
        try:
            s = SPOTS.get(key, {})
            if s.get('code') and not self.ch4_code_ok(i):
                self.notice(i, '先答应雾港的规矩吧。')
                return False
            if key == SWARM and not (self.ch4_holding(i) and self.ch4_marks_done(i)):
                return False
            return key != SWARM or self.ch4_starter_here(i)
        except Exception:
            logging.exception('Chapter four request check failed')
            return False

    def ch4_starter_here(self, i):
        """The starters fight here, but another story may have sent one on an errand."""
        why = self.away_why(i, 0)
        if why:
            self.notice(i, say('{mon}：{why}', mon=self.ch4_starter(i), why=why))
        return not why

    def ch4_team_ok(self, host, key, partner):
        """Checked when inviting and again when accepting: the host as in ch4_request_ok, and for
        the harbour gym every human seat must have accepted the rules (the AI companion is
        exempt).
        """
        try:
            if not self.ch4_request_ok(host, key):
                return False
            if (key == SWARM and partner is not None and not self.solo and not self.offline[partner]
                and not self.ch4_starter_here(partner)):
                self.notice(host, '同伴的初始伙伴还没回来，等一等它吧。')
                return False
            if (partner is not None and not self.solo and SPOTS.get(key, {}).get('code')
                and not self.ch4_code_ok(partner)):
                self.notice(host, '同伴还没答应雾港的规矩。')
                self.notice(partner, '先答应雾港的规矩吧。')
                return False
            return True
        except Exception:
            logging.exception('Chapter four team check failed')
            return False

    def ch4_after_trial(self, trial, outcome):
        """The end of the volunteer battle, recognised by the id of trial.site. Record the real
        result, return the balls of every trainer on a held day (once) and thank them. A
        retreat, disconnect or error does not count.
        """
        try:
            if trial.site.get('id') != SWARM or outcome in ('retreat', 'error'):
                return
            for seat in trial.seats:
                if self.solo and seat == 1:
                    continue
                h = self.ch4['hold'][seat]
                if h['state'] != 'chasing':
                    continue
                result = 'draw' if outcome == 'draw' else 'victory' if outcome == 'A' else 'loss'
                if result == 'loss':
                    # A loss is not the end: the balls stay longer, the marks stay found, and it
                    # can be tried again.
                    h.update(result='loss', until=max(h['until'], self.now+HOLD))
                    self.record(seat, SWARM_RESULT[result])
                    self.notice(seat, say(SWARM_RETRY, starter=self.ch4_starter(seat)))
                    continue
                n = self.ch4_finish_hold(seat, 'done', result)
                self.life.coins[seat] += THANKS
                self.record(seat, SWARM_RESULT[result])
                self.big(seat, say(RETURN_NOTE, n=n)
                            + say('归巢会的谢礼：金币 +{coins}', coins=THANKS))
            self.want_save = True
        except Exception:
            logging.exception('Chapter four volunteer result failed')

    def ch4_check(self):
        """Repair a damaged state by the same rules as when loading."""
        try:
            ch = self.ch4
            ok = (len(ch['hold']) == 2 and len(ch['code']) == 2 and len(ch['rescue']) == 2
                  and len(ch['faceless']) == 2)
            for h in ch['hold']:
                ok = (ok and h['state'] in STATES and type(h['balls']) is int
                      and 0 <= h['balls'] <= MAX_HELD and type(h['until']) in (int, float)
                      and math.isfinite(h['until']) and isinstance(h['marks'], list)
                      and h['result'] in RESULTS)
            ok = ok and all(type(n) is int and 0 <= n < 8 for n in ch['faceless'])
            if ok:
                return
        except Exception:
            pass
        logging.warning('Chapter four state repaired')
        self.load_ch4(getattr(self, 'ch4', None))

    def tick_ch4(self):
        self.ch4_check()
        try:
            for i, h in enumerate(self.ch4['hold']):
                if h['state'] == 'chasing':
                    # It does not expire during the battle.
                    if h['until'] <= self.now and not self.fights[i]:
                        self.ch4_finish_hold(i, None)
                        self.record(i, EXPIRE_NOTE)
                        self.notice(i, EXPIRE_NOTE)
                elif h['balls']:
                    # Balls still held without a held day (an edited save): return them.
                    self.ch4_return(i)
        except Exception:
            logging.exception('Chapter four tick failed')

    def ch4_view(self, i):
        self.ch4_check()
        try:
            h = self.ch4['hold'][i]
            return dict(chapter4=dict(hold=h['state'], held=h['balls'],
                                      left=max(0, round(h['until']-self.now))
                                      if h['state'] == 'chasing' else 0, marks=len(h['marks']),
                                      result=h['result'], code=bool(self.ch4['code'][i]),
                                      faceless=bin(self.ch4['faceless'][i]).count('1'),
                                      fog=self.sky == '薄雾'))
        except Exception:
            logging.exception('Chapter four view failed')
            return dict(chapter4=None)

    def ch4_decorate(self, i, spots):
        try:
            for s in spots:
                k = s['id']
                if k in STORY:
                    s['done'] = self.ch4_done(i, k)
                if k == 'hall_keeper':
                    s['label'] = say('和{name}说话', name=self.ch4_host()['name'])
                elif k == 'ashore':
                    s['label'] = '和阿岸说话'
                elif k == 'wujian':
                    s['label'] = '和雾见说话'
                elif k in ALL_MARKS:
                    s['label'] = '看看脚印'
                elif k in FACELESS:
                    s['label'] = '看看雾里'
        except Exception:
            logging.exception('Chapter four decorate failed')

    def ch4_state(self):
        return copy.deepcopy(self.ch4)

    def load_ch4(self, v):
        """Without this part (old saves) keep the initial state; bad entries fall back to their
        defaults one by one.
        """
        self.init_ch4()
        if not isinstance(v, dict):
            return
        try:
            ch = self.ch4
            holds = v.get('hold') if isinstance(v.get('hold'), list) else []
            for i, raw in enumerate((holds+[None, None])[:2]):
                ch['hold'][i] = self._load_hold(i, raw)
            for name in ('code', 'rescue'):
                raw = v.get(name)
                if isinstance(raw, list):
                    ch[name] = [x is True for x in (raw+[False, False])[:2]]
            raw = v.get('faceless')
            if isinstance(raw, list):
                ch['faceless'] = [n if type(n) is int and 0 <= n < 8 else 0
                                  for n in (raw+[0, 0])[:2]]
        except Exception:
            logging.exception('Bad chapter four save data; story reset')
            self.init_ch4()

    def _load_hold(self, i, raw):
        h = fresh_hold()
        if not isinstance(raw, dict):
            return h
        state = raw.get('state')
        h['state'] = state if state in STATES else None
        balls = raw.get('balls')
        h['balls'] = max(0, min(MAX_HELD, balls)) if type(balls) is int else 0
        if h['state'] == 'chasing':
            until = raw.get('until')
            ok = type(until) in (int, float) and math.isfinite(until) and until > 0
            # Accept only a finite positive number up to now + HOLD, so that an edited save cannot
            # keep the balls forever.
            h['until'] = min(until, self.now+HOLD) if ok else self.now+HOLD
            marks = raw.get('marks') if isinstance(raw.get('marks'), list) else []
            mine = list(MARKS[i])
            n = 0
            while n < len(mine) and n < len(marks) and marks[n] == mine[n]:
                n += 1
            h['marks'] = mine[:n]
            # After one lost volunteer battle keep `loss`: it only changes the text, and another
            # try is possible.
            h['result'] = 'loss' if raw.get('result') == 'loss' else None
        if h['state'] == 'done':
            result = raw.get('result')
            h['result'] = result if result in RESULTS[1:] else 'draw'
        return h


def visible(field, key):
    if field.roadworks and key in LEFTOVERS:
        return False
    return field.ch4_visible(key) if key in STORY else None


def point(field, point):
    if point['id'] == 'hall_keeper':
        point.update(field.ch4_host())
    return None if field.settled(point) else point


def code_gate(field, i, key, ticket):
    if not SPOTS[key].get('code') or field.ch4_code_ok(i):
        return None
    return field.ch4_code_panel(i, key, ticket)


def clues(field, i, key, text, buttons, found):
    # The clock hand needs both gears and the repaired keeper, but the battle is always available.
    if found == len(GEARS)+1:
        buttons.append(['help', '把指针往回拨一格'])
        return text
    if all(gear in field.flags for gear in GEARS):
        return text+'\n两枚旧齿轮都找到了。修船坊的阿岸也许修得好。'
    if found:
        return text+say('　齿轮 {found} / 2', found=found)
    return text+'\n钟面后面少了两枚齿轮。听说一枚掉进了运河，一枚被雾林里的伙伴叼走了。'


def goal_location(field, i, key):
    return dict(SPOTS[key], **field.ch4_host()) if key == 'hall_keeper' else None


EPISODE = Episode(
    'chapter4', ChapterFour,
    register=register,
    places=frozenset(STORY | {'clocktower', *GEARS}),
    talks=frozenset(STORY),
    visible=visible,
    visible_to=lambda f, i, key: key not in SEAT_SPOTS or f.ch4_seat_visible(i, key),
    point=point,
    gate=code_gate,
    clues=clues,
    commands={'code': lambda f, i, key: f.ch4_resolve(i, key, 'code')},
    after_battle=lambda f, trial, outcome: f.ch4_after_trial(trial, outcome),
    goal_location=goal_location,
    settle=lambda f, save: f.ch4_release(),
    beside=True,
    panel=lambda f, i, key, ticket: f.ch4_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.ch4_resolve(i, key, cmd),
    start=lambda f: f.init_ch4(),
    tick=lambda f, dt: f.tick_ch4(),
    view=lambda f, i, z: f.ch4_view(i),
    decorate=lambda f, i, spots: f.ch4_decorate(i, spots),
    chapter=4,
    chapter_goals=lambda f, i: [f.ch4_goal_spot(i, k) for k in f.ch4_goals(i)],
    save_key='chapter4',
    save=lambda f: f.ch4_state(),
    load=lambda f, value: f.load_ch4(value))
