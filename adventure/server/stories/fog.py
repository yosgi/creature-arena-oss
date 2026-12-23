"""城外雾林《雾是谁的家》：两人在雾里走散，各听到一半的故事，重逢后一起选一条路。

- 救下拉普拉斯以后第一次走进城外雾林就开始。正在托球日追初始伙伴时先不开始，等那边结束。
- 走散：两段会面都谈完之前，同在雾林的两个人互相完全看不见（fog_apart，session.view 和 fog_mask 按它遮住对方）。
  只看眼前的状态，不另记「隐身」：离开雾林、掉线、读档都不会有人一直看不见。
- 会面：林中央的双弹瓦斯、林边的栖婆婆，一人一处，谁先走到算谁的。同伴不在（单人、掉线、不在雾林）时，
  另一处由走散的同伴去谈，谈的内容照样放给在场的人看，所以一个人也能走完。
- 重逢后的选择两人共用一份，谁选都算。打赢双弹瓦斯、或找到第一处脚印之前都可以改；打输了也可以改走远路。
- 结局只由选的路决定，和花了多久无关：走直路，领头的双弹瓦斯死去，栖婆婆等到了雾面狐，回会馆继续主持托球日；
  走远路，双弹瓦斯还在，栖婆婆已经去世，雾面狐留在桥头，托球日由槐叔接手（chapter4 按 fog_keeper_gone 换人）。
- 进度全在共享的 flags 里，随存档保存；旧存档没有这些键，就是还没开始。
地点由 journey.py 建表时调用 register() 登记（这里不在模块顶层导入 journey，免得循环导入）。
"""
from math import dist

from world.regions import OUTDOORS, Z, center

WOODS = Z('fog_woods')
HARBOR = Z('fog_harbor')
HALL = Z('room.homing_hall')

# 地点
LEAD = 'fog_lead'
GRANNY = 'fog_granny'
BRIDGE = 'fog_bridge'
HOLLOW = 'fog_hollow'
PRINTS = ('fog_print0', 'fog_print1')
DITCH = 'fog_ditch'
SPOT_KEYS = {LEAD, GRANNY, BRIDGE, HOLLOW, *PRINTS, DITCH}
# 只弹对话、不在地图上的段落
ENTER, ASIDE, THIN_TALK, FADE, GROOM, ENDING = (
    'fog_enter', 'fog_aside', 'fog_thin', 'fog_fade', 'fog_groom', 'fog_ending')
TALKS = {ENTER, ASIDE, THIN_TALK, FADE, GROOM, ENDING}
STORY = SPOT_KEYS | TALKS

# 共享进度（flags 的键）。HEARD 记的是谁去谈的（'0' / '1'）。
START = 'fog_started'
HEARD = {LEAD: 'fog_heard_lead', GRANNY: 'fog_heard_granny'}
THIN = 'fog_thinned'
ROUTE = 'fog_route'
WON = 'fog_lead_gone'
FOUND = ('fog_found0', 'fog_found1')
FOX = 'fog_fox'
COMBED = 'fog_combed'     # 给雾面狐梳了几下：'1' 到 '3'，不梳也能往下走
END = 'fog_end'
STRAIGHT, DETOUR = 'straight', 'detour'

LEVEL = 9
POWER = 2.3
# 同伴离开雾林或掉线这么久（秒）以后，另一处会面才替他放出来；刚过门、闪断的不算。
MATE_GRACE = 12
# 站在桥头谈的时候，同伴在这么近（像素）以内就一起听。
TOGETHER = 300
KEEPER_LOOK = 9
HOST_LOOK = 8
HOST = '槐叔'
TANGLES = 3

# 每段最多三句，其余的收在「再聊聊」里（MORE）：不看字也能靠画面和手记的目标往下走。
ENTER_LINES = (
    ('A', '跟紧我。过了这座桥，应该就能看见路了。'),
    ('B', '等等，你的声音——'),
    ('旁白', '雾从桥底涌上来。等两人再开口时，谁也没有听见回答。'),
)
# me：去谈的人。
LEAD_LINES = (
    ('双弹瓦斯', '这儿是我们的家。——对，我们的。小家伙们一出浓雾，气都喘不匀。'),
    ('me', '我朋友走丢了。你们熟悉这里，能不能帮我找找？'),
    ('双弹瓦斯', '有人在桥那边叫。——叫得可急了。桥边的雾我们先收一收，你快去。'),
)
GRANNY_LINES = (
    ('栖婆婆', '雾面狐跟了我好多年。这次我喊了半天，连脚步声都听不见。'),
    ('me', '我去找它。您别一直站着，先到桥边歇一会儿。'),
    ('栖婆婆', '你带上这把梳子。它眼睛不好了，听见我拿指甲敲两下梳背，就知道是我来了。'),
)
# 同伴那边的会面，接在「另一边」那一句后面。
ASIDE_LINES = {
    LEAD: (('旁白', '另一边，{who}在林子中央遇见了双弹瓦斯，请它帮忙找你。'), LEAD_LINES[0], LEAD_LINES[2]),
    GRANNY: (('旁白', '另一边，{who}在林边遇见了栖婆婆，答应替她找雾面狐。'), GRANNY_LINES[0], GRANNY_LINES[2]),
}
THIN_LINE = '桥边的雾开始变薄。树与树之间，慢慢露出了一条路。'
# lead：见过双弹瓦斯的人；comb：见过栖婆婆、拿着梳子的人。
ARGUE_LINES = (
    ('comb', '她刚才连梳子都握不住了。只要双弹瓦斯肯把路让开，我们就能从这里直着过去找雾面狐。'),
    ('lead', '再往里就是幼崽待的地方。那些孩子刚换了窝，今晚经不起再搬一次。'),
)
FADE_LINES = (
    ('双弹瓦斯', '我们守到这儿了。——往里躲，一个跟一个，别落下。'),
    ('旁白', '它把最小的一只瓦斯弹推到同伴身边，和最后一团雾一起不见了。往南的路露了出来。'),
)
HOLLOW_LINES = (
    ('旁白', '雾面狐缩在背风的树根下，竖着耳朵，一动不动。'),
    ('comb', '是婆婆让我们来的。你听。'),
)
PRINT0_LINES = (
    ('旁白', '水边的软泥上有一串小脚印，走到水里就断了。'),
    ('lead', '它下水了，多半在下游上的岸。得从桥的另一头绕过去。'),
)
PRINT1_LINES = (
    ('旁白', '下游的岸边又有了脚印，三深一浅，往南边去了。'),
    ('comb', '有一条腿使不上劲。它走不远了。'),
)
DITCH_LINES = (
    ('旁白', '雾面狐的一条后腿陷在浅沟里。有人走近，它就往后缩。'),
    ('comb', '它看不清我们。给，用指甲敲两下梳背。'),
)
# 找到以后蹲下来给它梳毛：每梳一下掉一簇泥和枯叶（画面上 followFox）。
GROOM_LINES = {
    0: (('旁白', '两声轻响，它不躲了。它身上缠着泥和枯叶。'),),
    1: (('旁白', '一团湿泥掉了下来。它抖了抖耳朵，往你这边挪了半步。'),),
    2: (('旁白', '枯叶也梳掉了。它眯起眼睛，把下巴搁在你的鞋上。'),),
    3: (('旁白', '毛都梳顺了。它站起来，等着你带路。'), ('lead', '走吧。婆婆在桥边等你。')),
}
STRAIGHT_END = (
    ('comb', '婆婆，它回来了。梳子也还给您。'),
    ('栖婆婆', '你今天走了好远吧。来，靠一会儿。这回不用赶路了。'),
    ('旁白', '雾面狐把头搁在她的膝上。没过多久，栖婆婆也靠着桥栏睡着了，轻轻打着呼噜。'),
)
DETOUR_END = (
    ('旁白', '回到桥边时，栖婆婆已经去世了。'),
    ('旁白', '雾面狐走到她脚边，低下头，像每次回来那样，等她敲两下梳背。桥上一直很安静。'),
    ('旁白', '{lead}把梳子递了过去。两下轻响以后，它趴到婆婆脚边，把下巴搁在她的鞋上。'),
)
MORE = {
    LEAD: (
        ('me', '那雾为什么一直漫到桥上？'),
        ('双弹瓦斯', '林子砍开了。——水也放干了。以前的雾能睡一整天，现在天一亮就没了。'),
        ('双弹瓦斯', '回来的孩子，一年比一年少。——我们每天数，数得可快了。'),
    ),
    GRANNY: (
        ('me', '您最后一次看见它，是在哪儿？'),
        ('栖婆婆', '就在水边。它年轻的时候，一进林子就跑得没影。这几年走到桥上，就要停下来喘一阵。'),
        ('栖婆婆', '昨晚它头一回没跟我回家。'),
    ),
    BRIDGE: (
        ('comb', '那你先回桥上看看她。看完了，再跟我说绕远路来得及。'),
        ('lead', '那你也跟我进去看看。它老挡在最前头，后面那几只小的，还不会飞呢。'),
        ('lead', '我问过它。桥上的雾已经是它让开的了。'),
    ),
    STRAIGHT: (
        ('comb', '让她睡吧。等她醒了，会带它回会馆的。'),
        ('lead', '……我想再去看看那几只小的。'),
    ),
    DETOUR: (
        ('comb', '她说，它现在看不清了。每次隔得远，她就敲给它听。'),
        ('旁白', '两个人在桥上陪它待了一会儿。'),
    ),
}
LOGS = {
    START: '过了湖东雾桥，两个人在雾里走散了。',
    STRAIGHT: '决定从雾林中间过去，挑战双弹瓦斯。',
    DETOUR: '决定让双弹瓦斯守着幼崽，沿脚印绕过去找雾面狐。',
    WON: '双弹瓦斯把最小的瓦斯弹推到同伴身边，和最后一团雾一起不见了。',
    FOX: '找到了雾面狐，带它回湖东雾桥。',
}
END_LOGS = {
    STRAIGHT: '雾面狐回到了栖婆婆身边。她靠着桥栏睡着了，手搭在它背上。林子中央，领头的双弹瓦斯不在了。',
    DETOUR: '带雾面狐回到桥边时，栖婆婆已经去世了。雾面狐趴在她脚边，等着那两下梳子声。',
}
FAR = '雾太浓，看不见同伴在哪儿。'
# 手记的人物页用：moments 是 (flags 的键, 经历)，或者 (键, 值, 经历)，只看已有的 flags，不另存东西。
# look 是数字时是人物外观，是文字时是伙伴的形态。栖婆婆的画像是单独画的（web/fog_art.js 的 grannyPortrait）。
CARDS = {
    'qi_popo': dict(name='栖婆婆', look=KEEPER_LOOK, zone='fog_harbor', line='敲两下梳背，它就知道是我来了。', moments=[
        (HEARD[GRANNY], '在雾林边上喊了雾面狐半天，把旧梳子交给了你们。'),
        (END, STRAIGHT, '靠着桥栏睡着了，雾面狐枕着她的膝盖。醒来后，它跟她一起回了会馆。'),
        (END, DETOUR, '没能等到雾面狐回来。会馆的名册上，都是她一笔一笔写的字。'),
    ]),
    'fog_weezing': dict(name='双弹瓦斯', look='weezing', zone='fog_woods', line='往里躲，跟紧前面的。', moments=[
        (HEARD[LEAD], '总有小的往外飘，它每次都绕过去，把它们拢回身后。'),
        (WON, '把最小的瓦斯弹推到同伴身边，和最后一团雾一起不见了。'),
        (END, DETOUR, '还守在林子中央。它认得你们了，不再往前挡。'),
    ]),
    'fog_hazefox': dict(name='雾面狐', look='hazefox', zone='fog_woods', line='眼睛不好，喜欢把下巴搁在熟人的鞋上。', moments=[
        (FOX, '听见两下梳背声，跟着你们走了。'),
        (COMBED, str(TANGLES), '你们蹲下来，把它身上的泥和枯叶都梳掉了。'),
        (END, STRAIGHT, '回到了栖婆婆身边，在会馆里趴在她脚边打盹。'),
        (END, DETOUR, '守在湖东雾桥的桥头。听见你的脚步，会过来把下巴搁在你的鞋上。'),
    ]),
    'huai_shu': dict(name=HOST, look=HOST_LOOK, zone='fog_harbor', line='往后托球日由我来办。', moments=[
        (END, DETOUR, '替栖婆婆接着办托球日，木柜上的名字一个也没有换。'),
    ]),
}


def register(j):
    """登记地点。都是 transient：不算进路牌上的调查进度。"""
    spot = j.spot
    spot(LEAD, WOODS, 30, 18, '双弹瓦斯', 'boss', 'weezing', LEVEL, terrain='neutral', power=POWER,
         no_catch=True, rec=LEVEL, transient=True)
    for key, x, y, name in ((GRANNY, 8, 11, '林边的老婆婆'), (BRIDGE, 7, 22, '湖东雾桥的桥头'),
                            (HOLLOW, 32, 27, '树根下的雾面狐'), (PRINTS[0], 38, 12, '水边的脚印'),
                            (PRINTS[1], 48, 35, '下游的脚印'), (DITCH, 43, 43, '陷在浅沟里的雾面狐')):
        spot(key, WOODS, x, y, name, 'story', transient=True)


class FogStory:
    def init_fog(self):
        # 只在运行时用，不存档：各自上次有同伴在雾林的时刻（读档后从头数）；结局后婆婆是不是还在桥头。
        self.fog_mate_at = None
        self.fog_stay = False
        self.fog_more = [None, None]      # 正在看「再聊聊」的那一段
        self.fog_stroke = -9              # 上一次梳毛的时刻，画面用

    # ---- 状态 ----
    def fog_seats(self):
        return [0] if self.solo else [0, 1]

    def fog_on(self):
        return self.tide_story['active'] and START in self.flags

    def fog_done(self):
        return self.flags.get(END) in (STRAIGHT, DETOUR)

    def fog_route(self):
        route = self.flags.get(ROUTE)
        return route if route in (STRAIGHT, DETOUR) else None

    def fog_locked(self):
        """已经不能改主意了：双弹瓦斯倒下了，或者找到了第一处脚印。"""
        return WON in self.flags or FOUND[0] in self.flags

    def fog_keeper_gone(self):
        return self.flags.get(END) == DETOUR

    def fog_waiting(self):
        """故事该开始了还没开始。托球日追到一半时先让人追完，单人时同伴暂时离队也先等等。"""
        return (self.tide_story['active'] and START not in self.flags and self.lake_roads_open()
                and not self.ch3_rival_away()
                and not any(self.ch4_holding(i) for i in self.fog_seats()))

    def fog_apart(self):
        """两个人在雾里互相看不见：故事开始、两处会面还没都谈完，而且都在雾林。"""
        return (self.fog_on() and THIN not in self.flags
                and all(p['region'] == WOODS for p in self.players))

    def fog_met(self, i):
        """这位训练家谈的是哪一处。"""
        return next((k for k, flag in HEARD.items() if self.flags.get(flag) == str(i)), None)

    def fog_cast(self):
        """(见过双弹瓦斯的座位, 见过栖婆婆的座位)。"""
        lead = 1 if self.flags.get(HEARD[LEAD]) == '1' else 0
        return lead, 1-lead

    def fog_lines(self, rows, me=0):
        lead, comb = self.fog_cast()
        seat = {'me': 'AB'[me], 'lead': 'AB'[lead], 'comb': 'AB'[comb]}
        name = self.players[lead].get('name') or '同伴'
        who = self.players[me].get('name') or '同伴'
        return self.tide_lines([(seat.get(s, s), line.replace('{lead}', name).replace('{who}', who)) for s, line in rows])

    def fog_record(self, text):
        for i in self.fog_seats():
            self.record(i, text)
        self.want_save = True

    def fog_free(self, i):
        """这位训练家在雾林里，手上没事，可以弹一段对话。"""
        return self.players[i]['region'] == WOODS and not self.busy(i)

    def fog_tell(self, i, key):
        self.stop(i)
        self.fog_more[i] = None
        self.tide_open(i, key)

    def fog_follow(self):
        """雾面狐现在跟着谁：先跟找到它的人，那个人不在雾林或掉线了就跟另一位。"""
        if FOX not in self.flags or self.fog_done() or not self.fog_on():
            return None
        first = 1 if self.flags[FOX] == '1' and not self.solo else 0
        here = [i for i in ([0] if self.solo else [first, 1-first]) if self.players[i]['region'] == WOODS]
        return next((i for i in here if not self.offline[i]), here[0] if here else None)

    # ---- 地图上的样子 ----
    def fog_visible(self, k):
        if not self.fog_on():
            return False
        if k == LEAD:
            return True
        if k == GRANNY:
            return THIN not in self.flags
        if k == BRIDGE:
            # 走直路的结局里，婆婆睡醒后带着雾面狐回会馆，桥头就空了。
            return THIN in self.flags and (self.flags.get(END) != STRAIGHT or self.fog_stay)
        if k == HOLLOW:
            return WON in self.flags and FOX not in self.flags
        if self.fog_route() != DETOUR or FOX in self.flags:
            return False
        return k == PRINTS[0] or FOUND[0] in self.flags and (k == PRINTS[1] or FOUND[1] in self.flags)

    def fog_seat_visible(self, i, k):
        """走散的时候一人只去一处：别人谈着的、自己已经谈过另一处的，都找不到。"""
        if k not in HEARD or THIN in self.flags:
            return True
        met = self.fog_met(i)
        if self.fog_aside(i) == k:
            return True  # 镜头正放着同伴那一处
        return met == k or met is None and HEARD[k] not in self.flags

    def fog_aside(self, i):
        """正在看「另一边」：镜头该放的是哪一处（同伴谈的那一处）。"""
        if not self.panel[i] or self.panel[i][0] != ASIDE:
            return None
        return LEAD if self.fog_met(i) == GRANNY else GRANNY

    def fog_spot(self, point):
        k = point['id']
        end = self.flags.get(END)
        if k == LEAD:
            fight = self.fog_route() == STRAIGHT and WON not in self.flags
            if not fight:
                point.update(kind='story')
            if WON in self.flags:
                point.update(form='', name='年幼的瓦斯弹')
            point['young'] = True
            # 守着 → 认得你们了；或者它不在了 → 再来时，最小的那只学着它挡在前面。
            if WON in self.flags:
                point['mood'] = 'brave' if end and not self.fog_stay else 'left'
            else:
                point['mood'] = 'calm' if end and not self.fog_stay else 'guard'
        elif k == GRANNY:
            point.update(trainer=KEEPER_LOOK, pose='stand', tool=HEARD[GRANNY] not in self.flags)
        elif k == BRIDGE:
            if not end or self.fog_stay:
                point.update(trainer=KEEPER_LOOK, pose={STRAIGHT: 'sleep', DETOUR: 'gone'}.get(end, 'rest'))
            else:
                point['known'] = True
            if end:
                point['pet'] = 'hazefox'
            point['name'] = '桥头的雾面狐' if end == DETOUR else '栖婆婆'
        elif k in (HOLLOW, DITCH):
            point['form'] = 'hazefox'
        elif k in PRINTS:
            point['angle'] = 1.2 if k == PRINTS[0] else 2.0
        return point

    def fog_decorate(self, i, spots):
        for s in spots:
            k = s['id']
            if k not in SPOT_KEYS:
                continue
            target = self.fog_target(i)
            s['done'] = k != target
            s['call'] = k == target and self.fog_ready(i, k)
            s['quiet'] = True      # 做完一步不响「任务完成」的短音
            s['label'] = {LEAD: '看看幼崽' if WON in self.flags else '和双弹瓦斯说话', GRANNY: '和老婆婆说话',
                          HOLLOW: '看看雾面狐', DITCH: '看看雾面狐',
                          BRIDGE: '看看雾面狐' if self.fog_keeper_gone() else '和栖婆婆说话'}.get(k, '看看脚印')

    def fog_ready(self, i, k):
        """头上要不要跳感叹号：现在过去就有事做的才跳。桥头还在等人的时候不跳。"""
        if k != BRIDGE:
            return True
        if FOX in self.flags:
            who = self.fog_follow()
            return who is not None and self.fog_near_bridge(who)
        return THIN in self.flags

    def fog_level(self, z):
        """画面上故事里的雾有多浓：2 走散时，1 双弹瓦斯还守着，0 没有。"""
        if z != WOODS or not self.fog_on() or WON in self.flags:
            return 0
        return 1 if THIN in self.flags else 2

    def fog_view(self, i):
        z = self.players[i]['region']
        out = dict(apart=self.fog_apart(), fog=self.fog_level(z))
        aside = self.fog_aside(i)
        if aside and z == WOODS:
            from field.journey import SPOTS
            out['aside'] = [SPOTS[aside]['x'], SPOTS[aside]['y']]
        if self.fog_follow() is not None:
            out['fox'] = dict(left=TANGLES-self.fog_combs(), stroke=self.now-self.fog_stroke < 1.2)
        return out

    def fog_combs(self):
        n = self.flags.get(COMBED)
        return int(n) if n in ('1', '2', '3') else 0

    def fog_mask(self, i, scene):
        """走散时，场景里和同伴有关的东西也一起遮住：投球、钓线、标记。人本身由 session.view 遮。"""
        if not self.fog_apart():
            return scene
        j = 1-i
        for key in ('events', 'lines'):
            scene[key] = [None if n == j else v for n, v in enumerate(scene[key])]
        scene['trip']['marks'] = [None if n == j else v for n, v in enumerate(scene['trip']['marks'])]
        return scene

    # ---- 路牌目标 ----
    def fog_target(self, i):
        """这位训练家在雾林里的下一步。"""
        if not self.fog_on() or self.fog_done():
            return None
        if THIN not in self.flags:
            if self.fog_met(i):
                return BRIDGE
            left = [k for k in HEARD if HEARD[k] not in self.flags]
            return (left[-1] if i else left[0]) if left else BRIDGE
        route = self.fog_route()
        if not route or FOX in self.flags:
            return BRIDGE
        if route == STRAIGHT:
            return HOLLOW if WON in self.flags else LEAD
        return next((k for k, flag in zip(PRINTS, FOUND) if flag not in self.flags), DITCH)

    def fog_goal(self, i):
        """救下拉普拉斯以后，下一段主线就是雾林。已经走进别的章节区域时不抢那边的目标（signs.goal）。"""
        if self.fog_waiting():
            return ENTER
        if self.fog_on() and not self.fog_done():
            return self.fog_target(i)
        return None

    def fog_goal_location(self, key):
        if key == ENTER:
            return dict(id=ENTER, name='湖东雾桥那头的雾林', z=WOODS, x=5, y=24)
        if key not in SPOT_KEYS:
            return None
        from field.journey import SPOTS
        s = self.fog_spot(dict(SPOTS[key]))
        # 只看手记这一行也知道去做什么。
        name = {LEAD: '守在林子中央的双弹瓦斯', GRANNY: '在林边喊伙伴的老婆婆', HOLLOW: '树根下的雾面狐，敲两下梳背',
                PRINTS[0]: '水边的脚印，沿着它找雾面狐', PRINTS[1]: '下游的脚印，沿着它找雾面狐',
                DITCH: '陷在浅沟里的雾面狐，把它救出来'}.get(key, s['name'])
        if key == LEAD and self.fog_route() == STRAIGHT:
            name += '，向它挑战'
        if key == BRIDGE:
            name = ('桥边，等同伴过来' if THIN not in self.flags else '桥边，把雾面狐带给栖婆婆' if FOX in self.flags
                    else '桥边，和同伴商量走哪条路')
        return dict(id=key, name=name, z=s['z'], x=s['x'], y=s['y'])

    # ---- 对话 ----
    def fog_met_spot(self, i, key):
        """inspect 之后：第一次走到双弹瓦斯或栖婆婆跟前，这处会面就算这个人的。"""
        if THIN in self.flags or key not in HEARD or HEARD[key] in self.flags or self.fog_met(i):
            return
        self.flags[HEARD[key]] = str(i)
        self.want_save = True

    def fog_talking(self):
        """还有人在听会面的内容，先不散雾。"""
        return any(self.panel[i] and self.panel[i][0] in (*HEARD, ASIDE) and self.players[i]['region'] == WOODS
                   and not self.offline[i] for i in self.fog_seats())

    def fog_switch(self, i):
        """改走另一条路的按钮；已经定下来、或者正打着的时候没有。"""
        if self.fog_locked() or LEAD in self.busy_sites:
            return []
        return [[DETOUR, '算了，沿脚印绕过去']] if self.fog_route() == STRAIGHT else [[STRAIGHT, '还是从中间过去']]

    def fog_point(self, i, key, ticket):
        title, rows, buttons, form = '城外雾林', (), [], ''
        more = None
        route, end = self.fog_route(), self.flags.get(END)
        me = i
        if key == ENTER:
            title, rows = '湖东雾桥', ENTER_LINES
        elif key == THIN_TALK:
            rows = (('旁白', THIN_LINE),)
        elif key == ASIDE:
            # 走散的同伴那边：谈的是我没去的那一处。
            me = 1-i
            other = self.fog_aside(i) or (LEAD if self.fog_met(i) == GRANNY else GRANNY)
            rows, more = ASIDE_LINES[other], other
        elif key == GRANNY:
            title, rows, more = '栖婆婆', GRANNY_LINES, GRANNY
        elif key == LEAD:
            title, form = '双弹瓦斯', 'weezing'
            if WON in self.flags:
                title, form = '年幼的瓦斯弹', 'koffing'
                rows = ((('旁白', '最小的那只瓦斯弹飘到了最前面，学着它的样子鼓起身子，把别的几只挡在后面。'),)
                        if end and not self.fog_stay else (('旁白', '几只年幼的瓦斯弹挤在一起。最前面的那个位置空着。'),))
            elif THIN not in self.flags:
                rows, more = LEAD_LINES, LEAD
            elif end:
                rows = (('旁白', '双弹瓦斯认出了你，没有再把小家伙们往身后拢。几只小的飘过来，绕着你转了一圈。'),)
            elif route == STRAIGHT:
                if LEAD in self.busy_sites:
                    rows = (('旁白', '%s正在和双弹瓦斯对战。' % self.players[1-i].get('name', '同伴')),)
                else:
                    rows = (('旁白', '双弹瓦斯把年幼的瓦斯弹护到身后。'),
                            ('双弹瓦斯', '冲我们来。——后面的，不许碰。'))
                    buttons = [['fight', '挑战双弹瓦斯'], *self.fog_switch(i)]
            elif route == DETOUR:
                rows = (('双弹瓦斯', '狐狸往上游的水边去了。——绕着走，嘘，刚睡着。'),)
                buttons = self.fog_switch(i)
            else:
                rows = (('双弹瓦斯', '桥边的雾让给你们了。——再往里不行，里头是孩子。'),)
        elif key == BRIDGE:
            title = '栖婆婆'
            if end == DETOUR:
                title, form = '雾面狐', 'hazefox'
                buttons = [['tap', '敲两下梳背']]
                if self.fog_stay:
                    rows, buttons = (('旁白', '雾面狐趴在婆婆脚边，下巴搁在她的鞋上。'),), []
                else:
                    rows = (('旁白', '雾面狐听出了你的脚步，走过来，把下巴搁在你的鞋上。'),)
            elif end:
                rows = (('旁白', '栖婆婆靠着桥栏睡得正香，雾面狐枕着她的膝盖，耳朵动了动。'),)
            elif not route:
                title, rows, more = '桥边', ARGUE_LINES, BRIDGE
                buttons = [[STRAIGHT, '从中间过去。双弹瓦斯，我要挑战你。'], [DETOUR, '让它守着幼崽。我们沿脚印绕过去。']]
            elif FOX in self.flags:
                who = self.fog_follow()
                rows = (('旁白', '雾面狐还没到。等%s把它带过来吧。' % (
                    self.players[who].get('name') or '同伴' if who is not None else '同伴')),)
            else:
                rows = (('旁白', '栖婆婆靠着桥栏，闭着眼睛歇着。你没有叫醒她。'),)
                buttons = self.fog_switch(i)
        elif key == FADE:
            title, rows = '双弹瓦斯', FADE_LINES
        elif key == HOLLOW:
            title, rows, form = '雾面狐', HOLLOW_LINES, 'hazefox'
            buttons = [['tap', '敲两下梳背']]
        elif key == PRINTS[0]:
            title, rows = '水边的脚印', PRINT0_LINES
            if FOUND[0] not in self.flags:
                buttons = [['follow', '绕到下游去找']]
        elif key == PRINTS[1]:
            title, rows = '下游的脚印', PRINT1_LINES
            if FOUND[1] not in self.flags:
                buttons = [['follow', '顺着脚印往南找']]
        elif key == DITCH:
            title, rows, form = '雾面狐', DITCH_LINES, 'hazefox'
            buttons = [['tap', '敲两下梳背']]
        elif key == GROOM:
            n = self.fog_combs()
            title, rows, form = '雾面狐', GROOM_LINES[n], 'hazefox'
            buttons = [['comb', '梳一下毛' if n == 0 else '再梳一下']] if n < TANGLES else []
        elif key == ENDING:
            title = '湖东雾桥'
            rows, more = (DETOUR_END, DETOUR) if end == DETOUR else (STRAIGHT_END, STRAIGHT)
        if more and self.fog_more[i] == key:
            rows = MORE[more]
        elif more:
            buttons = [*buttons, ['more', '再待一会儿' if more == DETOUR else '再聊聊']]
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.fog_lines(rows, me),
                                     buttons=buttons, form=form, level=0))

    def fog_resolve(self, i, key, cmd):
        from field.journey import SPOTS
        p = self.players[i]
        if p['region'] != WOODS:
            return
        if cmd == 'more':
            self.fog_more[i] = key
            return self.tide_open(i, key)
        if key == GROOM and cmd == 'comb':
            return self.fog_groom(i)
        if key not in SPOT_KEYS:
            return
        s = SPOTS[key]
        reach = TOGETHER if key == BRIDGE else 46
        if not self.fog_visible(key) or dist(p['pos'], center(s['x'], s['y'])) > reach:
            return
        if cmd in (STRAIGHT, DETOUR):
            return self.fog_choose(cmd)
        if cmd == 'fight':
            return self.request(i, LEAD, team=False)
        if key in PRINTS and cmd == 'follow':
            flag = FOUND[PRINTS.index(key)]
            self.flags[flag] = '1'
            self.fog_record('脚印在水边断了，得去下游接上。' if key == PRINTS[0] else '脚印往南边的浅沟去了。')
        elif key in (HOLLOW, DITCH) and FOX not in self.flags:
            self.flags[FOX] = str(i)
            self.fog_record(LOGS[FOX])
            for j in self.fog_seats():
                same = self.panel[j] and self.panel[j][0] == key
                if j == i or same or self.fog_free(j) and dist(self.players[j]['pos'], p['pos']) <= TOGETHER:
                    self.fog_tell(j, GROOM)
        elif key == BRIDGE and cmd == 'tap':
            self.notice(i, '两声轻响。雾面狐抬起头，往声音这边挪了挪，又趴下了。')

    def fog_groom(self, i):
        """给雾面狐梳一下：两个人开着的面板一起往下走。"""
        if self.fog_follow() is None or self.fog_combs() >= TANGLES:
            return
        self.flags[COMBED] = str(self.fog_combs()+1)
        self.fog_stroke = self.now
        self.want_save = True
        for j in self.fog_seats():
            if j == i or self.panel[j] and self.panel[j][0] == GROOM:
                self.tide_open(j, GROOM)

    def fog_choose(self, route):
        """两人共用一次决定：谁选都算，另一个人开着的同一段也收起来。"""
        if self.fog_locked() or LEAD in self.busy_sites or self.fog_route() == route or THIN not in self.flags:
            return
        self.flags[ROUTE] = route
        self.fog_record(LOGS[route])
        self.announce(LOGS[route])
        for i in self.fog_seats():
            if self.panel[i] and self.panel[i][0] in (BRIDGE, LEAD):
                self.panel[i] = None
                self.changes[i] += 1

    def fog_after_trial(self, trial, outcome):
        if trial.site.get('id') != LEAD or outcome in ('retreat', 'error'):
            return
        done = self.results[trial.host]
        if outcome != 'A':
            if done:
                done['fogStory'] = LEAD
            return
        if WON not in self.flags:
            self.flags[WON] = '1'
            self.fog_record(LOGS[WON])
            if not self.solo:
                self.notice(1-trial.host, LOGS[WON])
        if done:
            done['fogStory'] = FADE

    def fog_finish(self):
        """带着雾面狐回到桥头：结局只看选的路，只结算一次。"""
        end = DETOUR if self.fog_route() == DETOUR else STRAIGHT
        self.flags[END] = end
        self.fog_stay = True
        self.fog_record(END_LOGS[end])
        for i in self.fog_seats():
            if self.fog_near_bridge(i) and not self.fights[i] and not self.results[i]:
                self.fog_tell(i, ENDING)
            else:
                self.notice(i, END_LOGS[end])

    def fog_near_bridge(self, i):
        from field.journey import SPOTS
        s, p = SPOTS[BRIDGE], self.players[i]
        return p['region'] == WOODS and dist(p['pos'], center(s['x'], s['y'])) <= TOGETHER

    def fog_inspected(self, i, key):
        """inspect 打开面板之后的后续。"""
        self.fog_more[i] = None
        self.fog_met_spot(i, key)
        if key != BRIDGE or self.fog_done():
            return
        if FOX in self.flags:
            who = self.fog_follow()
            if who is not None and self.fog_near_bridge(who):
                self.fog_finish()
        elif not self.fog_route():
            # 重逢：同伴就在附近、手上没事，就一起听。
            for j in self.fog_seats():
                if j != i and self.fog_near_bridge(j) and self.fog_free(j):
                    self.fog_tell(j, BRIDGE)

    # ---- 每帧 ----
    def tick_fog(self):
        here = [i for i in self.fog_seats() if self.players[i]['region'] == WOODS and not self.offline[i]]
        if self.fog_stay and (not here or any(self.players[i]['region'] in (HARBOR, HALL) for i in self.fog_seats())):
            self.fog_stay = False
        if not here:
            return
        if self.fog_waiting():
            self.flags[START] = '1'
            self.fog_record(LOGS[START])
        if not self.fog_on() or self.fog_done():
            return
        # 这段故事走到哪儿都要停下来说话，好斗的野生伙伴先不扑人；想打的照样可以自己找它们打。
        for i in here:
            self.grace[i] = max(self.grace[i], self.now+1)
        if THIN in self.flags:
            return
        if self.fog_apart() and self.invite:
            self.invite = None
        if self.fog_mate_at is None:
            self.fog_mate_at = [self.now, self.now]
        for i in here:
            self.fog_mate_at[1-i] = self.now
            if ENTER not in self.seen[i] and self.fog_free(i):
                self.seen[i][ENTER] = 1
                self.want_save = True
                self.fog_tell(i, ENTER)
        if self.fog_talking():
            return
        if all(flag in self.flags for flag in HEARD.values()):
            self.flags[THIN] = '1'
            self.fog_record(THIN_LINE)
            for i in self.fog_seats():
                self.changes[i] += 1
                if self.fog_free(i):
                    self.fog_tell(i, THIN_TALK)
                else:
                    self.notice(i, THIN_LINE)
            return
        for i in here:
            # 自己谈完了，同伴又不在：把同伴那一处也放出来。单人时同伴本来就走散在雾里，不用等。
            if self.fog_met(i) and self.fog_free(i) and (
                    self.solo or 1-i not in here and self.now-self.fog_mate_at[i] > MATE_GRACE):
                left = next(k for k in HEARD if HEARD[k] not in self.flags)
                self.fog_tell(i, ASIDE)
                self.flags[HEARD[left]] = str(1-i)
                self.want_save = True
                return
