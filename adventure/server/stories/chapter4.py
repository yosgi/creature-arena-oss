"""Chapter four story: the city without trainers, the ball-handover day, the volunteer battle and the stopped clock tower.

第四章《没有训练家的城市》：雾港古城、钟楼区、城外雾林。Field 混入这一组方法（方法名以 ch4_ 开头）。
- 三片区域挂在星落湖东边（湖东雾桥），枫桥站另有一趟雾林小火车直达雾林小站。不需要先打第一、二、三章；
  只靠等级带（野生 14–18）挡支线，不挡任何主路。剧情事件都是可选的，顺序随意。
- 雾港道馆（第 6 枚徽章，按已获徽章数算）是「无球道馆」：先立下雾港规矩（按人记录）才能挑战，
  馆方伙伴都是自由伙伴，赢了也不能邀请同行（地点带 no_catch，服务端拦）。
- 托球日：在归巢会会馆把背包里的精灵球交给会馆保管（按人）。保管期间不能投球、钓上来的伙伴会跳回水里、
  不能邀请同行（服务端拦）。初始伙伴跟着会馆的伙伴跑进城外雾林，玩家顺着它留下的记号追过去：
  双人时两只初始伙伴各跑一个方向（各自的记号只有自己看得见），最后在雾林深处碰头。
- 雾林深处的瓦斯弹群：「伙伴自愿」的合作战。只有初始伙伴出战（trials.Trial 按 starter_only 只取伙伴册第 0 只，
  队伍本身从来不改，所以撤退、断线、出错后队伍原样在），不能投球。单人时 AI 劲敌带它自己的初始伙伴接第二席。
  只有从雾林深处发起的这一场算（按 trial.site 的 id 判断，不看时间窗）；胜负照实记录，
  打完给每个正在托球的人把球如数还回去（只还一次），撤退、断线不算，可以再来。
  保管一天（HOLD 秒）没打完会自动还球、回到初始状态；也可以随时回会馆先取回。
- 钟楼停摆（进化故事霸主）：可以直接打；先在古城运河和雾林里找到两枚旧齿轮，交给修船坊的阿岸修好，
  再到钟楼下拨回指针，战斗就换成平静的场地（STEPS['clocktower']，和第三章的碑王一样）。
- 修船坊的阿岸：一位话不多的老船匠。做过灯塔那件事的人（seen['lamplight']=='done'）会看到他留意那枚旧救援徽章，
  但他什么也不解释。本章不揭晓任何过去的事，文案不出现人物的真名。
- 无名者：只在薄雾天或夜里远远出现，每天换一个地方，看一眼就走；不能挑战，也不能邀请同行。
- 剧情状态按人记录（托球、规矩、目击），旧齿轮和修好的钟是整片世界共享的 flags。所有入口自己吞掉异常。
地点、文案登记在 register()，由 journey.py 在建表时调用（这里不在模块顶层导入 journey，免得循环导入）。
"""
import copy
import logging
import math

from world.regions import GYM_ROOMS, Z

GYM = 'fog_gym'
SWARM = 'fog_swarm'
GEARS = ('gear0', 'gear1')
# 每个座位的初始伙伴往哪个方向跑：0 号（单人也是 0 号）往北，1 号往南。记号按顺序找。
MARKS = (('chase_a0', 'chase_a1'), ('chase_b0', 'chase_b1'))
ALL_MARKS = MARKS[0]+MARKS[1]
FACELESS = ('faceless0', 'faceless1', 'faceless2')
# 剧情面板由这里接管的地点（道馆、霸主、齿轮仍走 journey 的通用流程）。
STORY = {'hall_keeper', 'roster', 'ashore', 'wujian', SWARM, *ALL_MARKS, *FACELESS}
# 只对某一位训练家显示的地点（自己的记号、自己还没看过的无名者），见 journey.spots_for。
SEAT_SPOTS = {*ALL_MARKS, *FACELESS}
# 第四章的故事目标：玩家在第四章的区域里时，路牌和红色感叹号优先指向这些（signs.goal）。
GOALS = [GYM, 'hall_keeper', 'clocktower', 'roster', 'ashore']
STATES = (None, 'chasing', 'done')
RESULTS = (None, 'victory', 'loss', 'draw')
# 托球保管多久（秒，Field.now 的口径）：游戏里的两天。
HOLD = 960
# 打完瓦斯弹群时归巢会的谢礼。
THANKS = 30
MAX_BALLS = 30
# 阿岸修好齿轮后记在 flags 里的键：就是 STEPS['clocktower'] 的最后一步（必须是 SPOTS 里的地点，路牌会指过去）。
FIXED = 'ashore'


def fresh_hold():
    return dict(state=None, balls=0, until=0, marks=[], result=None)


def fresh_state():
    return dict(hold=[fresh_hold(), fresh_hold()], code=[False, False], rescue=[False, False], faceless=[0, 0])


# ---- 对白 ----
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
# 栖婆婆在城外雾林的远路结局里去世以后（fog_story），由槐叔接着办托球日。
# 之前已经在婆婆手里托过球的，名册上的那一页还在；正托着的，球由槐叔还。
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
# 走直路的结局以后，雾面狐跟着栖婆婆回了会馆。
KEEPER_FOX = '\n雾面狐趴在她脚边打盹，听见你的脚步声，耳朵动了动。'
# 雾林的故事有了结局以后，南边洼地的这群瓦斯弹是从哪儿来的。
SWARM_AFTER = {
    'straight': '\n领头的双弹瓦斯不在了，这几只跑散了，挤在这片洼地里不肯走。',
    'detour': '\n它们是新来的，还没找到林子中央的双弹瓦斯。',
}
KEEPER_LOST = '\n「洼地里的瓦斯弹还在。不着急，{starter}缓过来了还能再去。」'
HANDOVER_LOG = '托球日：把精灵球交给归巢会会馆保管。初始伙伴跟着会馆的伙伴们跑进了城外雾林。'
CANCEL_NOTE = '栖婆婆把精灵球还给你。「不急，什么时候想好了再来。」'
EXPIRE_NOTE = '托球日过去了。归巢会把精灵球送了回来，初始伙伴也自己跑回了你身边。'
RETURN_NOTE = '归巢会把保管的精灵球还给了你（{n} 个）。'
HOLDING = '精灵球在归巢会会馆保管着，托球日不能收服伙伴。'
SHOP_HOLDING = '你的精灵球在归巢会那里保管着，等取回来再买吧。'
HELD_GAIN = '捡到的 {n} 个精灵球先寄到归巢会，和你的那份放在一起。'
# 托球期间寄到会馆的球可以超过背包上限；还的时候背包装不下的部分按商店价折成金币，一个也不丢。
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


# ---- 地点登记（journey.py 建表时调用）----
def register(j):
    """把第四章的地点、齿轮线索和文案登记进 journey 的表。j 是 journey 模块。"""
    spot = j.spot
    # 雾港道馆：阵容见 docs/content_expansion_plan.md M4；rec 是 balance_report.py 用的推荐等级。
    # code：先立下规矩才能挑战（按人）；no_catch：赢了也不能邀请同行。
    spot(GYM, Z('room.fog_gym'), *GYM_ROOMS['room.fog_gym']['stage'], '雾港道馆', 'gym', 'horolynx', 19, ally='lanternshade',
         bench=['lanternshade', 'xatu'], bench_level=17, power=2.1, badge='雾港徽章', rec=19,
         code=True, no_catch=True)
    j.AFTER.update({
        GYM: '雾见把雾港徽章放进你手心。「它们是自己来的，也会自己回去。谢谢你好好跟它们道别。」',
        'clocktower': '宫灯魂的火慢慢暗下来，飘回钟楼顶上，天然鸟跟在后面。过了一会儿，整座城的钟都「当」地响了一声。',
        SWARM: '瓦斯弹们散开了，雾林的小路又能走了。会馆的伙伴们围着你的初始伙伴转圈。',
    })
    j.DETAIL.update({
        GYM: '馆主雾见站在一排钟下面。「这里的伙伴都是自愿来的。三只轮流上，赢了也不带走谁。」',
        'clocktower': ('钟楼的大钟停在一个奇怪的时刻。钟面后面亮着一盏宫灯似的火，一闪一闪，像在等指针再走起来；'
                       '旁边蹲着一只天然鸟，一只眼睛看着过去，一只看着以后。'),
    })
    # 进化故事霸主「钟楼停摆」：可以直接打；找回两枚旧齿轮、请阿岸修好再拨回指针，战斗换成平静的场地。
    spot('clocktower', Z('clock_district'), 16, 18, '钟楼停摆', 'boss', 'lanternshade', 19, terrain='electric',
         ally='lanternwisp', bench=['xatu'], bench_level=19, power=4.0, calm='neutral', rec=19)
    spot('gear0', Z('fog_harbor'), 20, 30, '运河边的旧齿轮')
    spot('gear1', Z('fog_woods'), 24, 38, '树根下的旧齿轮')
    j.CLUES.update({
        'gear0': '运河边的石缝里卡着一样东西，锈得发红，边上一圈细细的齿。',
        'gear1': '一棵老树的树根缠着一样圆圆的铁东西，青苔下面露出几个齿。',
    })
    j.STEPS['clocktower'] = [*GEARS, FIXED]
    # 伙伴自愿出战：只有初始伙伴，只能邀请同伴（单人时 AI 劲敌接第二席），不能投球、不能邀请同行。
    spot(SWARM, Z('fog_woods'), 30, 40, '雾林深处的瓦斯弹群', 'boss', 'koffing', 17, terrain='neutral', ally='koffing',
         bench=['koffing'], bench_level=16, power=1.3, ally_power=1.0, coop_only=True, starter_only=True, no_catch=True, rec=17)
    # 剧情地点。
    spot('hall_keeper', Z('room.homing_hall'), 2, 6, '栖婆婆', 'story')
    spot('roster', Z('room.homing_hall'), 8, 4, '认不出训练家的伙伴名册', 'story')
    # 修船坊的自助柜台在 (5, 3)（shop.py）：老船匠站到东南角，和柜台、门都隔 3 格（test_layout）。
    # 阿岸站在工具墙下（8..9,3..4），离柜台 (5,3) 和门口都留 3 格；ASHORE 的文字跟着写在工具墙边。
    spot('ashore', Z('room.shipwright'), 8, 6, '老船匠阿岸', 'story')
    x,y=GYM_ROOMS['room.fog_gym']['stage']
    spot('wujian', Z('room.fog_gym'), x+3, y, '馆主雾见', 'story', trainer=10)
    for key, (x, y) in zip(ALL_MARKS, [(20, 12), (24, 32), (52, 14), (48, 30)]):
        spot(key, Z('fog_woods'), x, y, '熟悉的小脚印', 'story')
    for key, (zid, x, y) in zip(FACELESS, [('fog_harbor', 40, 8), ('clock_district', 20, 12), ('fog_woods', 34, 16)]):
        spot(key, Z(zid), x, y, '雾里的小小身影', 'story', 'faceless')


class ChapterFour:
    """Mixed into wild.Field after ChapterThree. Public entry points never raise."""

    def init_ch4(self):
        self.ch4 = fresh_state()

    # ---- 状态 ----
    def ch4_seats(self):
        return [0] if self.solo else [0, 1]

    def ch4_holding(self, i):
        """这位训练家的精灵球正在归巢会保管（托球日）：不能投球、不能邀请同行，钓上来的伙伴会跳回水里。"""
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
        """今天无名者在哪儿：薄雾天或夜里才出现，每天换一个地方。"""
        from activities.life import HOUR
        if self.sky != '薄雾' and not self.life.night(self.now):
            return None
        day = int((self.life.offset+self.now)//(24*HOUR))
        return FACELESS[day % len(FACELESS)]

    def ch4_visible(self, k):
        """整片世界层面的可见性：记号和无名者再按人过滤（ch4_seat_visible）。"""
        if k in FACELESS:
            return self.ch4_face_now() == k
        return k in STORY

    def ch4_seat_visible(self, i, k):
        """只给某一位训练家看的地点：自己正在追的下一个记号；今天还没看过的无名者。"""
        try:
            if k in ALL_MARKS:
                h = self.ch4['hold'][i]
                mine = self.ch4_marks(i)
                if h['state'] != 'chasing' or k not in mine or (self.solo and i):
                    return False
                # 已经找到的记号留在原地（标成已完成），下一个才出现。
                return mine.index(k) <= len(h['marks'])
            if k in FACELESS:
                return not self.ch4['faceless'][i] & (1 << FACELESS.index(k))
            return True
        except Exception:
            logging.exception('Chapter four seat visibility failed')
            return False

    def ch4_done(self, i, k):
        """地点上还要不要挂提示。"""
        h = self.ch4['hold'][i]
        if k == 'hall_keeper':
            return h['state'] is not None
        if k == SWARM:
            return h['state'] != 'chasing' or not self.ch4_marks_done(i)
        if k in ALL_MARKS:
            return k in h['marks']
        if k == 'ashore':
            return 'ashore' in self.seen[i] and not self.ch4_rescue_open(i) and not self.ch4_fix_open()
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
        """托球日进行中：指向下一个记号，记号都找到了就指向雾林深处。"""
        if k == 'hall_keeper' and self.ch4['hold'][i]['state'] == 'chasing':
            left = [m for m in self.ch4_marks(i) if m not in self.ch4['hold'][i]['marks']]
            return left[0] if left else SWARM
        return k

    def ch4_code_ok(self, i):
        return bool(self.ch4['code'][i])

    # ---- 精灵球保管 ----
    def ch4_return(self, i):
        """把会馆保管的精灵球如数还回背包。保管数先清零，所以同一批球只会还一次。
        背包装不下的部分（上限 30）按商店价折成金币还给你，一个也不丢。"""
        h = self.ch4['hold'][i]
        n, h['balls'] = h['balls'], 0
        bag = self.life.bags[i]
        room = max(0, MAX_BALLS-bag['balls'])
        bag['balls'] += min(n, room)
        extra = max(0, n-room)
        if extra:
            self.life.coins[i] += extra*BALL_PRICE
            self.notice(i, '背包装不下的 %d 个精灵球，归巢会按 %d 金币一个折给了你。' % (extra, BALL_PRICE))
        return n

    def ch4_gain_balls(self, i, n):
        """托球期间得到的精灵球（芦苇、灯塔谢礼、角落里的补给）先寄到会馆，取回时一起还。
        返回 True 表示已经替你寄存了，调用方不要再往背包里放。"""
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
        """托球日不能买精灵球（会被背包上限截掉）。"""
        return item != 'balls' or not self.ch4_holding(i)

    def ch4_finish_hold(self, i, state, result=None):
        n = self.ch4_return(i)
        self.ch4['hold'][i].update(state=state, until=0, marks=[], result=result)
        v = getattr(self, 'invite', None)
        if isinstance(v, dict) and v.get('id') == SWARM and v.get('host') == i:
            self.invite = None
        return n

    def ch4_release(self):
        """那一章重做以前，去归巢会的路封着：读到球还寄存在会馆的旧存档，当场如数还给玩家。"""
        if not self.roadworks:
            return
        for i in self.ch4_seats():
            if self.ch4_holding(i):
                self.ch4_finish_hold(i, None)

    # ---- 谁在主持托球日 ----
    def ch4_host(self):
        """会馆里的主持人：栖婆婆去世以后换成槐叔。返回地图和路牌用的字段。"""
        from stories.fog import HOST, HOST_LOOK, KEEPER_LOOK, END, STRAIGHT
        if self.fog_keeper_gone():
            return dict(name=HOST, trainer=HOST_LOOK)
        out = dict(name='栖婆婆', trainer=KEEPER_LOOK, pose='stand', tool=True)
        if self.flags.get(END) == STRAIGHT:
            out['pet'] = 'hazefox'
        return out

    def ch4_swarm_note(self):
        from stories.fog import END
        return SWARM_AFTER.get(self.flags.get(END), '')

    # ---- 调查面板 ----
    def ch4_panel(self, i, key, ticket):
        from field.journey import SPOTS
        try:
            text, buttons, form = self._ch4_panel(i, key)
        except Exception:
            logging.exception('Chapter four panel failed')
            text, buttons, form = '', [], ''
        title = self.ch4_host()['name'] if key == 'hall_keeper' else SPOTS[key]['name']
        return dict(ticket=ticket, id=key, title=title, text=text, buttons=buttons, form=form, level=0)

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
                text = (HOST_CHASING if gone else KEEPER_CHASING).format(starter=starter)+'\n记号 %d / %d' % (found, len(self.ch4_marks(i)))
                if h['result'] == 'loss':
                    text += KEEPER_LOST.format(starter=starter)
                return text, [['cancel', '先取回精灵球']], ''
            if h['state'] == 'done':
                lines = HOST_DONE if gone else KEEPER_DONE
                return (lines.get(h['result'] or 'draw', lines['draw']).format(starter=starter)
                        + (HOST_ROSTER if gone else fox)), [], ''
            return (HOST_KEEPER if gone else KEEPER)+fox+'\n背包里的精灵球：%d 个' % self.life.bags[i]['balls'], [['handover', '把精灵球交给会馆']], ''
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
                return text.format(starter=starter)+self.ch4_swarm_note(), [['volunteer', '让%s上场' % starter]], 'koffing'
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
        """雾港道馆：还没立下规矩时，挑战按钮换成「答应雾港规矩」。"""
        from field.journey import SPOTS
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
            return self.notice(i, '交出了 %d 个精灵球。%s跑出会馆，往城外雾林去了。' % (n, self.ch4_starter(i)))
        if key == 'hall_keeper' and cmd == 'cancel' and h['state'] == 'chasing' and not self.fights[i]:
            self.ch4_finish_hold(i, None)
            return self.notice(i, CANCEL_NOTE.replace('栖婆婆', self.ch4_host()['name']))
        if key == 'roster':
            return
        if key in ALL_MARKS and cmd == 'follow' and h['state'] == 'chasing':
            mine = self.ch4_marks(i)
            if key in mine and key not in h['marks'] and mine.index(key) == len(h['marks']):
                h['marks'].append(key)
                self.record(i, MARK_LOG)
                return self.notice(i, MARKS_DONE if self.ch4_marks_done(i) else MARK_TEXT[key])
            return
        if key == SWARM and cmd == 'volunteer' and h['state'] == 'chasing' and self.ch4_marks_done(i):
            # 标记不用另记：只有从这里发起、site id 是 fog_swarm 的那一场才算（ch4_after_trial）。
            return self.request(i, SWARM, True)
        if key == 'ashore' and cmd == 'repair' and self.ch4_fix_open():
            self.flags[FIXED] = FIX_NOTE
            self.record(i, FIX_NOTE)
            return self.announce(FIX_NOTE+'「装回去的时候，指针要往回拨一格。」')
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
        """request 之前的服务端检查：道馆要先立规矩；伙伴自愿战只能由正在托球、记号都找到的人发起。"""
        try:
            from field.journey import SPOTS
            s = SPOTS.get(key, {})
            if s.get('code') and not self.ch4_code_ok(i):
                self.notice(i, '先答应雾港的规矩吧。')
                return False
            if key == SWARM and not (self.ch4_holding(i) and self.ch4_marks_done(i)):
                return False
            return True
        except Exception:
            logging.exception('Chapter four request check failed')
            return False

    def ch4_team_ok(self, host, key, partner):
        """共同挑战开打前（发邀请时、对方接受时都查）：发起人照 ch4_request_ok；
        雾港道馆要每个真人席位都答应过规矩（单人模式的 AI 同伴不算）。"""
        try:
            from field.journey import SPOTS
            if not self.ch4_request_ok(host, key):
                return False
            if partner is not None and not self.solo and SPOTS.get(key, {}).get('code') and not self.ch4_code_ok(partner):
                self.notice(host, '同伴还没答应雾港的规矩。')
                self.notice(partner, '先答应雾港的规矩吧。')
                return False
            return True
        except Exception:
            logging.exception('Chapter four team check failed')
            return False

    def ch4_after_trial(self, trial, outcome):
        """伙伴自愿战结束：从雾林深处发起的那一场（trial.site 的 id）才算。胜负照实记录；
        给这场里每个正在托球的人还球（只还一次）、发谢礼。撤退、断线、出错不算，可以再来。"""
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
                    # 输了不算结束：球继续保管（期限重新算），记号也不用再找，可以再上一次。
                    h.update(result='loss', until=max(h['until'], self.now+HOLD))
                    self.record(seat, SWARM_RESULT[result])
                    self.notice(seat, SWARM_RETRY.format(starter=self.ch4_starter(seat)))
                    continue
                n = self.ch4_finish_hold(seat, 'done', result)
                self.life.coins[seat] += THANKS
                self.record(seat, SWARM_RESULT[result])
                self.notice(seat, RETURN_NOTE.format(n=n)+'归巢会的谢礼：金币 +%d' % THANKS)
            self.want_save = True
        except Exception:
            logging.exception('Chapter four volunteer result failed')

    def ch4_check(self):
        """状态被意外改坏时按读档的规则修回来。"""
        try:
            ch = self.ch4
            ok = len(ch['hold']) == 2 and len(ch['code']) == 2 and len(ch['rescue']) == 2 and len(ch['faceless']) == 2
            for h in ch['hold']:
                ok = (ok and h['state'] in STATES and type(h['balls']) is int and 0 <= h['balls'] <= MAX_HELD
                      and type(h['until']) in (int, float) and math.isfinite(h['until'])
                      and isinstance(h['marks'], list) and h['result'] in RESULTS)
            ok = ok and all(type(n) is int and 0 <= n < 8 for n in ch['faceless'])
            if ok:
                return
        except Exception:
            pass
        logging.warning('Chapter four state repaired')
        self.load_ch4(getattr(self, 'ch4', None))

    # ---- 每帧 ----
    def tick_ch4(self):
        self.ch4_check()
        try:
            for i, h in enumerate(self.ch4['hold']):
                if h['state'] == 'chasing':
                    # 正在打伙伴自愿战时不过期：打完再说。
                    if h['until'] <= self.now and not self.fights[i]:
                        self.ch4_finish_hold(i, None)
                        self.record(i, EXPIRE_NOTE)
                        self.notice(i, EXPIRE_NOTE)
                elif h['balls']:
                    # 不在托球却还有保管的球（改坏的存档）：直接还回去。
                    self.ch4_return(i)
        except Exception:
            logging.exception('Chapter four tick failed')

    # ---- 给客户端 ----
    def ch4_view(self, i):
        self.ch4_check()
        try:
            h = self.ch4['hold'][i]
            return dict(chapter4=dict(hold=h['state'], held=h['balls'], left=max(0, round(h['until']-self.now)) if h['state'] == 'chasing' else 0,
                                      marks=len(h['marks']), result=h['result'], code=bool(self.ch4['code'][i]),
                                      faceless=bin(self.ch4['faceless'][i]).count('1'), fog=self.sky == '薄雾'))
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
                    s['label'] = '和%s说话' % self.ch4_host()['name']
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

    # ---- 存档 ----
    def ch4_state(self):
        return copy.deepcopy(self.ch4)

    def load_ch4(self, v):
        """旧存档没有这一段：保持初始状态。坏数据逐项丢回默认值。"""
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
                ch['faceless'] = [n if type(n) is int and 0 <= n < 8 else 0 for n in (raw+[0, 0])[:2]]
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
            # 只收有限的正数，并且不超过「现在 + HOLD」（改坏的存档不能让球永远不还）。
            h['until'] = min(until, self.now+HOLD) if ok else self.now+HOLD
            marks = raw.get('marks') if isinstance(raw.get('marks'), list) else []
            mine = list(MARKS[i])
            n = 0
            while n < len(mine) and n < len(marks) and marks[n] == mine[n]:
                n += 1
            h['marks'] = mine[:n]
            # 输过一次的伙伴自愿战：保留 loss，只影响面板文字（还能再试）。
            h['result'] = 'loss' if raw.get('result') == 'loss' else None
        if h['state'] == 'done':
            result = raw.get('result')
            h['result'] = result if result in RESULTS[1:] else 'draw'
        return h
