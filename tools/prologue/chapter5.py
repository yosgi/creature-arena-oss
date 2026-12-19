"""Chapter five story: two lines of inquiry kept apart, the third rival duel, number 07, the base incident and Thundrel.

第五章《分头行动》：雷鸣峡谷、断崖风道、废弃研究所外院。Field 混入这一组方法。
- 开放世界：三片区域挂在铁道旁荒地东边（第二入口，现在就能走）；钟楼区（第四章）接入后，断崖风道南口的
  雷雨栈桥也通。只靠等级带（野生 17–21）、场景技能和可选的徽章挡支线；剧情事件互不依赖，顺序随意。
- 峡谷道馆是第 7 枚徽章（按已获徽章数算的等级上限 23，首发 Lv22）。徽章少的人早到也能打，只是难。
- A 线「查失踪」：归巢会名册上走失的伙伴（峡谷鸟巢里的旧脚环、风道岩缝里的名册残页、研究所外院的空笼牌）。
  B 线「查联盟隐瞒的实验」：研究所的封条、拨款单和实验日志残页。只写到「实验存在」为止，不写失控经过。
  两条线的证据按人保存在本章自己的状态里（不写成 seen 里的 evidence: 记录），所以手记的「分享线索」带不走它们。
  单人模式：A 线查完时，AI 劲敌带回 B 线的摘要（算 B 线完成）。
- 第三次劲敌战：断崖铁索桥上，输赢平手都推进（撤退、断线不算）。只有从铁索桥发起的那一场算
  （Trial.rival3 标记，邀请 → begin_trial → Trial 一路带着，见 journey.request），不靠时间窗口。
  单人时劲敌换上在峡谷练出来的固定三只（RIVAL_TEAM），胜率可以用 balance_report 探针核对。
- 基地出事：两条线都完成后，在归巢会的峡谷营地把查到的事告诉小满时触发（只触发一次）。好友（单人是劲敌）
  带走研究所的资料；混乱里小满的蛋被人带走：第一章的 eggs.xiaoman 变成 taken，本章存档留下 incident.egg='taken'，
  第八章取回时校验。读档时两边互相对齐（以本章校验过的 incident 为准）。
- 编号 07：资料室里的涌雷鼠。打赢，或者在主楼拉下总闸，都能结束；拉闸后它以普通形态（电纹鼠）逃走，地点消失。
  有人正在和它对战时不能拉闸。
- 鸣霆：雷雨时出现在雷鸣峡谷顶，要有人查完 A 线；出现后至少留 LEGEND_STAY 秒、并留到这场雷雨结束后
  LEGEND_MARGIN 秒，打到一半雷雨停了也不会消失（窗口直接按天气循环算，不依赖有人在场，重开房间也一样）。
  挑战、邀请同行、接受邀请都按人：自己查完 A 线才行。
- 剧情状态整片世界共享（证据按人）。所有入口自己吞掉异常：tick / act / restore 不能因为这里抛错。
地点、文案登记在 register()，由 journey.py 在建表时调用（这里不在模块顶层导入 journey，免得循环导入）。
"""
import copy
import logging

from regions import GYM_ROOMS, Z

GYM = 'canyon_gym'
BOSS = 'no07'
LEGEND = 'thundrel'
A_CLUES = ('a_nest', 'a_ring', 'a_tag')
B_CLUES = ('b_seal', 'b_memo', 'b_log')
CLUES = A_CLUES + B_CLUES
# 剧情面板由这里接管的地点（道馆、精英、霸主、传说仍走 journey 的通用流程）。
STORY = {*CLUES, 'xm_camp', 'fusebox', 'rival3', 'lan'}
# 可见性由这里判断、面板仍走通用流程的地点：编号 07 拉闸逃走后就不在了。
VISIBLE = {BOSS}
# 第五章的故事目标：玩家在第五章的区域里时，路牌和红色感叹号优先指向这些（signs.goal）。
GOALS = [*A_CLUES, *B_CLUES, 'xm_camp', 'rival3', GYM, BOSS]
RIVAL_STATES = ('waiting', 'done')
RESULTS = (None, 'victory', 'loss', 'draw')
BOSS_STATES = (None, 'won', 'cut')
# 鸣霆出现后至少留这么久（秒），并且留到这场雷雨结束后再过 LEGEND_MARGIN 秒。
LEGEND_STAY = 360
LEGEND_MARGIN = 240
# 单人第三次劲敌战：劲敌在峡谷练出来的三只（形态, 等级）。按 balance_report 的 rival3 探针调过（约 79%；
# 把电击怪换成电击兽会掉到 35% 上下，等级只差一两级影响很小）。
RIVAL_TEAM = (('stormwolf', 23), ('stormcrest', 23), ('elekid', 22))


def fresh_state():
    return dict(evidence=[[], []], summary=False, rival=dict(state='waiting', result=[None, None]),
                incident=None, boss=None)


# ---- 对白 ----
CLUE_TEXT = {
    'a_nest': ('峡谷的岩架上有一个空鸟巢，巢底压着一只褪色的脚环，上面刻着归巢会的编号。\n'
               '编号后面写着一个名字：「小翎」。归巢会的名册上，它被记成了失踪。'),
    'a_ring': ('风道的岩缝里卡着一页被雨泡皱的纸，是归巢会名册的一页。\n'
               '这一页上的名字，后面都画着同一个记号：「送去复查，未归。」'),
    'a_tag': ('研究所外院的草里埋着一块小小的笼牌，铁丝都锈了。\n'
              '笼牌上的编号，和峡谷鸟巢里那只脚环上的一模一样。'),
    'b_seal': ('研究所的铁门上贴着一张封条，盖着联盟的章。\n'
               '封条底下还压着一张更旧的，被人撕掉了一半，只剩「……实验，暂停」几个字。'),
    'b_memo': ('主楼的抽屉里有一张拨款单，抬头印着联盟的徽记。\n'
               '用途一栏写着「伙伴进化观察实验」，经手人的名字被涂黑了。'),
    'b_log': ('档案室的柜子最底下卡着一页实验日志，前后都被撕掉了。\n'
              '这一页上只有日期、编号和一行字：「07 号状态稳定，继续观察。」'),
}
CLUE_LABEL = {'a_nest': '收好脚环', 'a_ring': '收好名册残页', 'a_tag': '收好笼牌',
              'b_seal': '拍下封条', 'b_memo': '抄下拨款单', 'b_log': '收好日志残页'}
CLUE_LOG = {
    'a_nest': 'A 线 · 在雷鸣峡谷的空鸟巢里找到归巢会的脚环，名字叫小翎，名册上记着失踪。',
    'a_ring': 'A 线 · 在断崖风道捡到归巢会名册的一页：好几个名字后面写着「送去复查，未归」。',
    'a_tag': 'A 线 · 在研究所外院找到一块笼牌，编号和小翎的脚环一样。',
    'b_seal': 'B 线 · 研究所铁门上有联盟的封条，底下压着一张写着「实验，暂停」的旧封条。',
    'b_memo': 'B 线 · 主楼抽屉里有一张联盟的拨款单：伙伴进化观察实验，经手人被涂黑了。',
    'b_log': 'B 线 · 档案室里的一页实验日志：「07 号状态稳定，继续观察。」',
}
CLUE_KEPT = '这样东西已经收在你的笔记里了。'
A_DONE = 'A 线查完了：归巢会名册上走失的伙伴，最后都被送到了这座研究所。'
B_DONE = 'B 线查完了：联盟在这里做过伙伴的实验，后来把这件事封了起来。'
# 单人模式：A 线查完的那一刻劲敌带回 B 线的摘要（这时失踪的事刚查完，两条线一起拿去营地）。
SOLO_SUMMARY = ('劲敌从研究所那边绕回来，看了一眼你手里的笼牌和脚环，把一个皱巴巴的本子塞给你。\n'
                '「失踪的事你查完了？我这边也是：我在主楼和档案室转了一圈，联盟拨过钱，做过伙伴的实验，'
                '后来贴了封条，细节都被撕掉了。两边对上了——去营地告诉小满吧。」')
SPLIT_NOTE = '（这一章的线索只记在自己的笔记里，没法通过手记分享给好友。）'
CAMP = ('峡谷背风处搭着归巢会的临时营地。小满抱着布包坐在火边，布包里是那颗一直没孵出来的蛋。\n'
        '「名册上有好几个孩子，送去复查以后就再也没回来。」她说，「我们一路找到了这里。」')
CAMP_PROGRESS = '\nA 线（查失踪）：{a} / 3　B 线（查实验）：{b} / 3'
# 双人：两条线可以一人一条，所以按人分别显示，和「两条线都查完了」对得上。
CAMP_PROGRESS_DUO = '\nA 线（查失踪）：你 {a} / 3，好友 {fa} / 3　B 线（查实验）：你 {b} / 3，好友 {fb} / 3'
CAMP_READY = '\n两条线都查完了。小满看着你，等你开口。'
CAMP_LABEL = '把查到的事告诉小满'
INCIDENT_MINE = ('你刚说到研究所，营地外面突然乱成一团。你把研究所的资料塞进背包，先跑了出去——\n'
                 '等你回到火边，小满的布包空了。那颗蛋不见了。')
INCIDENT_FRIEND = ('你刚说到研究所，营地外面突然乱成一团。{who}一把抱起研究所的资料，头也不回地跑了。\n'
                   '等你回过神来，小满的布包空了。那颗蛋不见了。')
INCIDENT_LOG = '基地出事：{files}，混乱里小满的蛋被人带走了。'
AFTER_CAMP = ('营地的火已经灭了。小满抱着空布包坐在原地，一句话也没说。\n'
              '地上留着几个陌生的脚印，往峡谷外面去了。')
FUSEBOX = ('总闸柜里一排大闸刀，最上面那把贴着「档案室」。闸刀还是热的。\n'
           '档案室里那个东西靠这条线供电。拉下来，它就再也撑不住那副样子了。')
FUSEBOX_BUSY = '档案室里正在对战。等这一场结束再说。'
FUSEBOX_CUT = '总闸已经拉下了。主楼里一片安静，只有雨打在窗户上。'
FUSEBOX_WON = '总闸还开着。档案室里的那只伙伴已经不用再靠它撑着了。'
CUT_NOTE = ('你拉下了总闸。档案室里的电光一下子灭了，一只灰白的电纹鼠从门缝里钻出来，'
            '回头看了你一眼，顺着电缆沟跑远了。')
CUT_LOG = '编号 07 · 拉下总闸，它变回普通的电纹鼠逃走了。'
WON_LOG = '编号 07 · 对战结束，它不再发狂了。'
RIVAL_READY = ('好友站在铁索桥中间，桥在风里晃。\n'
               '「我在峡谷练了一阵。你那边查到什么了？……算了，先比一场。输赢都不要紧，我只想看看你现在的样子。」')
# 基地出事以后再来铁索桥：营地那天的事谁都没提，约战的语气也变了。
RIVAL_READY_AFTER = ('好友站在铁索桥中间，背包的带子勒得很紧。营地那天的事，谁都没先开口。\n'
                     '「……先比一场吧。有些话，打完再说。」')
RIVAL_AWAY = '铁索桥上空荡荡的，风把桥吹得一晃一晃。劲敌还没从别处回来。'
RIVAL_RESULT = {'victory': '第三次劲敌战 · 你赢了', 'loss': '第三次劲敌战 · 好友赢了', 'draw': '第三次劲敌战 · 平手'}
RIVAL_AFTER = '好友把一枚在峡谷捡到的雷纹石放在桥栏上。「不管谁赢，接下来的路都得往前走。」'
LAN = {
    'before': '馆主岚趴在观测窗前记雷声的间隔。「我是避雷站的观测员。雷从哪儿来、到哪儿去，我比谁都清楚。」',
    'after': ('岚把记录本合上。「峡谷顶上那只伙伴，雷雨天总会来。'
              '它不怕人，只是不喜欢被打扰。你要是查完了那些走失的孩子的事，它大概会愿意见你。」'),
}
PARTNER_WAIT = '同伴还没把走失的伙伴查过一遍，鸣霆不肯让两个人一起上。可以一个人挑战。'
LEGEND_WAIT = ('雨帘里有一道影子站在峡谷最高的石头上，角上挂着一圈雷光。它看了你一眼，又转开了。\n'
               '它好像在等一个把走失的伙伴都找过一遍的人。')


# ---- 地点登记（journey.py 建表时调用）----
def register(j):
    """把第五章的地点、精英足迹和文案登记进 journey 的表。j 是 journey 模块。"""
    spot = j.spot
    # 峡谷道馆：阵容见 docs/content_expansion_plan.md M5；rec 是 balance_report.py 用的推荐等级。
    spot(GYM, Z('room.gorge_gym'), *GYM_ROOMS['room.gorge_gym']['stage'], '峡谷道馆', 'gym', 'stormfang', 22, terrain='electric',
         ally='stormcrest', bench=['dodrio', 'electrode'], bench_level=20, power=0.85, badge='峡谷徽章', rec=22)
    # 精英 3 只（每片野外一只）。power 按 balance_report.py --battles 调过（单人 50–84%）。
    for key, zid, form, x, y, lv, land, power, hint in [
            ('elite_gorge', 'thunder_gorge', 'stormfang', 10, 38, 22, 'electric', 1.25,
             '岩壁上有几道很深的爪痕，焦黑的边上还冒着细细的烟。'),
            ('elite_cliff', 'cliff_wind', 'stormray', 48, 12, 21, 'electric', 1.8,
             '风道里飘着一小团低低的乌云，云下的石头是湿的。'),
            ('elite_lab', 'lab_yard', 'electrode', 52, 36, 21, 'electric', 3.6,
             '断墙根下滚着几颗烧焦的小螺丝，地上有一圈圈被电过的印子。')]:
        z = Z(zid)
        spot(key, z, x, y, '隐秘足迹', 'elite', form, lv, terrain=land, ally=j.POOLS[z][1], hint=hint, power=power, rec=lv)
    j.TRAIL_TEXT.update({
        'elite_gorge': ('爪痕越来越密，一块岩石被整个劈开了。', '地上有一圈烧焦的草，像有什么东西在这儿嚎过。',
                        '岩壁下的阴影里，有一对发亮的眼睛一闪。', '雷光一闪，雷暴狼头领从岩壁上跃下来，鬃毛噼啪作响。', ''),
        'elite_cliff': ('乌云往风道深处飘，云下的石头上长出了一层青苔。', '风停了一下，头顶传来低低的雷声。',
                        '风道最窄的地方，一大团乌云贴着地面不动。', '乌云猛地张开，雷云鳐从云里滑了出来。', ''),
        'elite_lab': ('螺丝一路滚到断墙后面，墙上有一道新的焦痕。', '空气里有一股烧焦的味道，地上的水洼在嗡嗡响。',
                      '一堆废零件中间，有个圆滚滚的东西在发光。', '零件堆哗地散开，顽皮雷弹蹦了出来，浑身噼啪冒火花。', ''),
    })
    j.TRAIL_COVER.update({'elite_gorge': 'R', 'elite_cliff': 'R', 'elite_lab': 'R'})
    j.AFTER.update({
        'elite_gorge': '雷暴狼头领低吼一声，鬃毛慢慢伏下去，带着狼群消失在雨里。',
        'elite_cliff': '雷云鳐绕着你飞了一圈，云里落下几滴雨，又滑回了风道深处。',
        'elite_lab': '顽皮雷弹的火花一点点熄了，它滚回零件堆里，像是累了。',
        GYM: ('岚把峡谷徽章放进你手心。「雷声停了，可雷还会再来。'
              '峡谷顶上那只伙伴，下次打雷的时候去看看吧。」'),
        BOSS: '涌雷鼠身上的电光暗了下去。它缩在档案柜旁边喘气，颈上那圈旧金属环磕在地上叮的一响。',
        LEGEND: '鸣霆仰头一声长鸣，雷光从角上散开。等你睁开眼，它已经站在了远处的山脊上。',
    })
    j.DETAIL.update({
        GYM: '馆主岚放下望远镜。「雷雨天的峡谷，什么都听不清。三只轮流上，让我看看你们在雷声里能不能站稳。」',
        BOSS: ('档案室深处，一只浑身电光的涌雷鼠缩在柜子中间，颈上套着一圈写着「07」的旧金属环。\n'
               '它一见人就炸起电来。墙上的电线一直通到主楼的总闸。'),
    })
    # 进化故事霸主「编号 07」：可以直接打；也可以去主楼拉下总闸（fusebox），它会变回电纹鼠逃走。
    spot(BOSS, Z('room.lab_archive'), 6, 5, '编号 07', 'boss', 'surgemouse', 22, terrain='electric', ally='labmouse',
         power=2.3, rec=22)
    # 传说「鸣霆」：雷雨时出现在雷鸣峡谷顶（Field.ch5_legend_ready），要有人查完 A 线。
    j.LEGENDS[LEGEND] = ('雷雨中的峡谷顶', '雨帘里站着一只高原羚似的伙伴，角上挂着一圈雷环，翅膀像两片雷云。')
    spot(LEGEND, Z('thunder_gorge'), 56, 11, j.LEGENDS[LEGEND][0], 'legend', LEGEND, 24,
         terrain='electric', ally='stormcrest', power=2.0, rec=24)
    # 剧情地点。
    spot('xm_camp', Z('thunder_gorge'), 22, 20, '归巢会的峡谷营地', 'story')
    spot('a_nest', Z('thunder_gorge'), 12, 33, '岩架上的空鸟巢', 'story')
    spot('a_ring', Z('cliff_wind'), 52, 40, '岩缝里的旧纸', 'story')
    spot('a_tag', Z('lab_yard'), 10, 30, '草里的笼牌', 'story')
    spot('b_seal', Z('lab_yard'), 36, 17, '铁门上的封条', 'story')
    spot('b_memo', Z('room.lab_main'), 6, 5, '主楼的抽屉', 'story')
    spot('b_log', Z('room.lab_archive'), 3, 4, '卡住的档案柜', 'story')
    spot('fusebox', Z('room.lab_main'), 3, 4, '总闸柜', 'story')
    spot('rival3', Z('cliff_wind'), 10, 20, '断崖铁索桥', 'story')
    x,y=GYM_ROOMS['room.gorge_gym']['stage']
    spot('lan', Z('room.gorge_gym'), x+3, y, '馆主岚', 'story', trainer=9)
    for k in ('elite_gorge', 'elite_cliff', 'elite_lab'):
        j.TRAILS[k] = j.plan_trail(k)


def valid_evidence(raw):
    """一位训练家的证据：只留本章的线索 ID，去重，保持顺序。"""
    out = []
    for k in raw if isinstance(raw, list) else []:
        if isinstance(k, str) and k in CLUES and k not in out:
            out.append(k)
    return out


class ChapterFive:
    """Mixed into wild.Field after ChapterThree. Public entry points never raise."""

    def init_ch5(self):
        self.ch5 = fresh_state()

    # ---- 状态 ----
    def ch5_seats(self):
        return [0] if self.solo else [0, 1]

    def ch5_line(self, i, clues):
        return sum(k in self.ch5['evidence'][i] for k in clues)

    def ch5_a_done(self, i):
        """这位训练家查完了 A 线（三样都在自己的笔记里）。"""
        return self.ch5_line(i, A_CLUES) == len(A_CLUES)

    def ch5_b_done(self, i):
        """这位训练家查完了 B 线；单人模式劲敌带回的摘要也算。"""
        return self.ch5_line(i, B_CLUES) == len(B_CLUES) or (self.solo and i == 0 and self.ch5['summary'])

    def ch5_lines_done(self):
        """两条线都有人查完了（双人可以一人一条）。"""
        seats = self.ch5_seats()
        return any(self.ch5_a_done(i) for i in seats) and any(self.ch5_b_done(i) for i in seats)

    def ch5_visible(self, k):
        if k == BOSS:
            return self.ch5['boss'] != 'cut'
        return k in STORY

    def ch5_done(self, i, k):
        """地点上还要不要挂提示。"""
        ch = self.ch5
        if k in CLUES:
            return k in ch['evidence'][i]
        if k == 'xm_camp':
            return ch['incident'] is not None or not self.ch5_lines_done()
        if k == 'fusebox':
            return ch['boss'] is not None
        if k == 'rival3':
            return ch['rival']['state'] == 'done'
        return k in self.seen[i]

    def ch5_goals(self, i):
        self.ch5_check()
        try:
            return [k for k in GOALS if not self.ch5_goal_done(i, k)]
        except Exception:
            logging.exception('Chapter five goals failed')
            return []

    def ch5_goal_done(self, i, k):
        ch = self.ch5
        if k in A_CLUES:
            return k in ch['evidence'][i] or self.ch5_a_done(i)
        if k in B_CLUES:
            return k in ch['evidence'][i] or self.ch5_b_done(i)
        if k == 'xm_camp':
            return ch['incident'] is not None
        if k == 'rival3':
            return ch['rival']['state'] == 'done'
        if k == BOSS:
            return ch['boss'] is not None or self.seen[i].get(k) == '胜利'
        return self.seen[i].get(k) == '胜利'

    def ch5_goal_spot(self, i, k):
        """营地要两条线都查完：还没查完时指向自己缺的线索。指线索时先指本片野外（含屋子）里缺的那条。"""
        if k in CLUES or (k == 'xm_camp' and not self.ch5_lines_done()):
            ev = self.ch5['evidence'][i]
            missing = [c for c in CLUES if c not in ev]
            if k in CLUES:
                missing = [c for c in missing if not self.ch5_goal_done(i, c)] or missing
            from journey import SPOTS
            room = [c for c in missing if SPOTS[c]['z'] == self.players[i]['region']]
            here = [c for c in missing if self.ch5_home(c) == self.ch5_home_of(i)]
            return (room or here or missing or [k])[0]
        return k

    def ch5_home(self, key):
        """地点所在的野外（屋子算它门口的那片）。"""
        from journey import SPOTS
        from regions import OUTDOORS, ROOMS
        z = SPOTS[key]['z']
        return z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]

    def ch5_home_of(self, i):
        from regions import OUTDOORS, ROOMS
        z = self.players[i]['region']
        return z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]

    # ---- 鸣霆 ----
    def ch5_legend_end(self, t=None):
        """t 时刻（默认现在）鸣霆这次出现到什么时候走；不在出现窗口里返回 0。
        直接按天气循环（journey.SKY / SKY_SPAN，和 sky_at 同一套）算：一场雷雨从 s 下到 e，
        鸣霆从 s 待到 max(e + LEGEND_MARGIN, s + LEGEND_STAY)。不靠有人在场时记下的时刻，
        所以没人看着、重开房间、读档以后窗口都一样。"""
        from journey import SKY, SKY_SPAN, SKY_START
        t = self.now if t is None else t
        cycle = sum(SKY_SPAN)
        pos = (self.life.offset+t-SKY_START) % cycle
        base = t-pos
        best = 0
        for back in (0, cycle):
            start = base-back
            for kind, span in zip(SKY, SKY_SPAN):
                if kind == '雷雨':
                    end = max(start+span+LEGEND_MARGIN, start+LEGEND_STAY)
                    if start <= t < end:
                        best = max(best, end)
                start += span
        return best

    def ch5_legend_ready(self):
        """鸣霆在不在峡谷顶（整片世界一份）：有人查完 A 线，并且在某场雷雨的出现窗口里（ch5_legend_end）。
        能不能挑战按人另判（journey.actions / reply）。"""
        try:
            if not any(self.ch5_a_done(i) for i in self.ch5_seats()):
                return False
            return self.ch5_legend_end() > 0
        except Exception:
            logging.exception('Chapter five legend check failed')
            return False

    def ch5_gate(self, i, key, ticket):
        """按人挡住的通用地点：鸣霆要自己查完 A 线才能挑战、邀请同行。没挡住时返回 None。"""
        from journey import SPOTS
        try:
            if key == LEGEND and not self.ch5_a_done(i):
                s = SPOTS[key]
                return dict(ticket=ticket, id=key, title=s['name'], text=LEGEND_WAIT, buttons=[], form=s['form'],
                            level=self.spot_level(i, s))
        except Exception:
            logging.exception('Chapter five gate failed')
        return None

    def ch5_partner_blocked(self, host, key):
        """双人挑战鸣霆时，第二席（host 的同伴）自己没查完 A 线：不能一起挑战。出错时按挡住算。"""
        try:
            return key == LEGEND and not self.solo and not self.ch5_a_done(1-host)
        except Exception:
            logging.exception('Chapter five partner check failed')
            return key == LEGEND

    # ---- 调查面板 ----
    def ch5_panel(self, i, key, ticket):
        from journey import SPOTS
        try:
            text, buttons, form = self._ch5_panel(i, key)
        except Exception:
            logging.exception('Chapter five panel failed')
            text, buttons, form = '', [], ''
        return dict(ticket=ticket, id=key, title=SPOTS[key]['name'], text=text, buttons=buttons, form=form, level=0)

    def ch5_rival_word(self):
        return '劲敌' if self.solo else '好友'

    def ch5_word(self, text):
        """对白里的「好友」：单人时是 AI 劲敌。"""
        return text.replace('好友', self.ch5_rival_word())

    def _ch5_panel(self, i, key):
        ch = self.ch5
        if key in CLUES:
            if key in ch['evidence'][i]:
                return CLUE_TEXT[key] + '\n' + CLUE_KEPT, [], ''
            return CLUE_TEXT[key], [['take', CLUE_LABEL[key]]], ''
        if key == 'xm_camp':
            if ch['incident']:
                return AFTER_CAMP, [], ''
            if self.solo:
                text = CAMP + CAMP_PROGRESS.format(a=self.ch5_line(i, A_CLUES),
                                                   b=3 if self.ch5_b_done(i) else self.ch5_line(i, B_CLUES))
            else:
                j = 1-i
                text = CAMP + CAMP_PROGRESS_DUO.format(a=self.ch5_line(i, A_CLUES), fa=self.ch5_line(j, A_CLUES),
                                                       b=self.ch5_line(i, B_CLUES), fb=self.ch5_line(j, B_CLUES))
            if self.ch5_lines_done():
                return text + CAMP_READY, [['tell', CAMP_LABEL]], ''
            return text, [], ''
        if key == 'fusebox':
            if ch['boss'] == 'cut':
                return FUSEBOX_CUT, [], ''
            if ch['boss'] == 'won':
                return FUSEBOX_WON, [], ''
            if self.ch5_boss_busy():
                return FUSEBOX_BUSY, [], ''
            return FUSEBOX, [['cut', '拉下总闸']], ''
        if key == 'rival3':
            rival = ch['rival']
            if rival['state'] == 'done':
                line = RIVAL_RESULT.get(rival['result'][i] or '', '第三次劲敌战已经结束了。')
                return self.ch5_word(line + '\n' + RIVAL_AFTER), [], ''
            if self.ch3_rival_away():
                return RIVAL_AWAY, [], ''
            ready = RIVAL_READY_AFTER if ch['incident'] else RIVAL_READY
            return self.ch5_word(ready), [['duel', '接受约战']], ''
        if key == 'lan':
            return LAN['after' if self.seen[i].get(GYM) == '胜利' else 'before'], [], ''
        return '', [], ''

    def ch5_resolve(self, i, key, cmd):
        try:
            self._ch5_resolve(i, key, cmd)
        except Exception:
            logging.exception('Chapter five action failed')

    def _ch5_resolve(self, i, key, cmd):
        ch = self.ch5
        if key in CLUES and cmd == 'take' and key not in ch['evidence'][i]:
            return self.ch5_take(i, key)
        if key == 'xm_camp' and cmd == 'tell' and ch['incident'] is None and self.ch5_lines_done():
            return self.ch5_incident(i)
        if key == 'fusebox' and cmd == 'cut' and ch['boss'] is None and not self.ch5_boss_busy():
            ch['boss'] = 'cut'
            for seat in self.ch5_seats():
                self.record(seat, CUT_LOG)
            self.want_save = True
            return self.announce(CUT_NOTE)
        if key == 'rival3' and cmd == 'duel' and ch['rival']['state'] != 'done':
            # 标记跟着邀请走到 Trial 上：拒绝、过期、被挡下时自然就没有这场对战。
            return self.request(i, 'duel', rival3=True)

    def ch5_boss_busy(self):
        """有人正在和编号 07 对战，或者约编号 07 的邀请还没回复：这时不能拉闸。"""
        invite = self.invite
        return BOSS in self.busy_sites or (isinstance(invite, dict) and invite.get('id') == BOSS)

    def ch5_take(self, i, key):
        ev = self.ch5['evidence'][i]
        a_before, b_before = self.ch5_a_done(i), self.ch5_b_done(i)
        ev.append(key)
        self.want_save = True
        self.record(i, CLUE_LOG[key])
        self.notice(i, CLUE_LOG[key] + '\n' + SPLIT_NOTE)
        if self.ch5_a_done(i) and not a_before:
            self.record(i, A_DONE)
            self.notice(i, A_DONE)
        if self.ch5_b_done(i) and not b_before:
            self.record(i, B_DONE)
            self.notice(i, B_DONE)
        self.ch5_solo_summary()

    def ch5_solo_summary(self):
        """单人：A 线查完、B 线还没查完时，劲敌带回 B 线的摘要（只一次）。"""
        ch = self.ch5
        if self.solo and not ch['summary'] and self.ch5_a_done(0) and not self.ch5_b_done(0):
            ch['summary'] = True
            self.record(0, SOLO_SUMMARY)
            self.notice(0, SOLO_SUMMARY)

    def ch5_incident(self, i):
        """基地出事（只一次）：资料被带走，小满的蛋被人带走。"""
        ch = self.ch5
        seats = self.ch5_seats()
        if self.solo:
            files = 1
        else:
            # 带走资料的是查完 B 线的那位；两人都查完时是没开口的那位。
            done = [s for s in seats if self.ch5_b_done(s)]
            files = 1-i if (1-i) in done else done[0]
        ch['incident'] = dict(egg='taken', files=files)
        self.ch5_sync_egg()
        who = self.ch5_rival_word()
        for seat in seats:
            mine = seat == files
            self.record(seat, INCIDENT_LOG.format(files='你带走了研究所的资料' if mine else who+'带走了研究所的资料'))
            self.notice(seat, INCIDENT_MINE if mine else INCIDENT_FRIEND.format(who=who))
        self.want_save = True

    def ch5_sync_egg(self):
        """小满的蛋和本章的基地事件对齐：出过事就是 taken（没人拿着），没出过事就不能是 taken。"""
        egg = self.ch1['eggs']['xiaoman']
        if self.ch5['incident']:
            egg.update(state='taken', holder=None)
        elif egg.get('state') == 'taken':
            egg.update(state='carried', holder='小满')

    def ch5_rival_team(self, trial):
        """单人第三次劲敌战：劲敌一方换成在峡谷练出来的三只（AI 劲敌平时的队伍等级太低，没法当剧情战）。"""
        try:
            from field_data import unit
            from trials import opponent, set_parties
            team = [opponent(form, lv) for form, lv in RIVAL_TEAM]
            side = trial.seats.index(1-trial.host)
            parties = trial.game.spec['parties']
            parties[side] = [unit(m) for m in team]
            set_parties(trial.game, parties)
            trial.foe = team[0]
            trial.slots[1-trial.host] = list(range(len(team)))
        except Exception:
            logging.exception('Chapter five rival team failed')

    def ch5_after_trial(self, trial, outcome):
        """对战结束：铁索桥上发起的那一场（trial.rival3）记成第三次劲敌战，输赢平手都推进；
        编号 07 被打赢就算结束。撤退、断线都不算。"""
        try:
            if outcome in ('retreat', 'error'):
                return
            ch = self.ch5
            if trial.site.get('id') == BOSS and not trial.duel and outcome == 'A' and ch['boss'] is None:
                ch['boss'] = 'won'
                for seat in self.ch5_seats():
                    self.record(seat, WON_LOG)
                self.want_save = True
            rival = ch['rival']
            if not getattr(trial, 'rival3', False) or rival['state'] == 'done':
                return
            rival['state'] = 'done'
            for seat in trial.seats:
                won = outcome == ('B' if seat != trial.host else 'A')
                rival['result'][seat] = 'draw' if outcome == 'draw' else 'victory' if won else 'loss'
            for seat in self.ch5_seats():
                self.record(seat, self.ch5_word(RIVAL_RESULT[rival['result'][seat] or 'draw']))
                self.record(seat, self.ch5_word(RIVAL_AFTER))
            self.want_save = True
        except Exception:
            logging.exception('Chapter five trial result failed')

    def ch5_check(self):
        """状态被意外改坏时按读档的规则修回来。"""
        try:
            ch = self.ch5
            r = ch['rival']
            inc = ch['incident']
            if (len(ch['evidence']) == 2 and all(valid_evidence(e) == e for e in ch['evidence'])
                    and type(ch['summary']) is bool and r['state'] in RIVAL_STATES and len(r['result']) == 2
                    and all(x in RESULTS for x in r['result']) and ch['boss'] in BOSS_STATES
                    and (inc is None or (inc.get('egg') == 'taken' and inc.get('files') in (0, 1)))):
                return
        except Exception:
            pass
        logging.warning('Chapter five state repaired')
        self.load_ch5(getattr(self, 'ch5', None))

    # ---- 每帧 ----
    def tick_ch5(self):
        self.ch5_check()
        try:
            self.ch5_solo_summary()
            egg = self.ch1['eggs']['xiaoman']
            if self.ch5['incident'] and egg.get('state') != 'taken':
                self.ch5_sync_egg()
        except Exception:
            logging.exception('Chapter five tick failed')

    # ---- 给客户端 ----
    def ch5_view(self, i):
        self.ch5_check()
        try:
            ch = self.ch5
            return dict(chapter5=dict(a=self.ch5_line(i, A_CLUES), b=3 if self.ch5_b_done(i) else self.ch5_line(i, B_CLUES),
                                      summary=bool(self.solo and ch['summary']), rival=ch['rival']['state'],
                                      result=ch['rival']['result'][i], incident=ch['incident'] is not None,
                                      boss=ch['boss']))
        except Exception:
            logging.exception('Chapter five view failed')
            return dict(chapter5=None)

    def ch5_decorate(self, i, spots):
        try:
            for s in spots:
                k = s['id']
                if k in STORY:
                    s['done'] = self.ch5_done(i, k)
                if k == 'lan':
                    s['label'] = '和岚说话'
                if k == 'xm_camp':
                    s['label'] = '去营地看看'
        except Exception:
            logging.exception('Chapter five decorate failed')

    # ---- 存档 ----
    def ch5_state(self):
        return copy.deepcopy(self.ch5)

    def load_ch5(self, v):
        """旧存档没有这一段：保持初始状态。坏数据逐项丢回默认值。最后和第一章小满的蛋对齐。"""
        self.init_ch5()
        try:
            if isinstance(v, dict):
                ch = self.ch5
                ev = v.get('evidence')
                if isinstance(ev, list):
                    ch['evidence'] = [valid_evidence(e) for e in (ev+[[], []])[:2]]
                if self.solo:
                    ch['evidence'][1] = []
                ch['summary'] = v.get('summary') is True and self.solo and self.ch5_a_done(0)
                r = v.get('rival') if isinstance(v.get('rival'), dict) else {}
                if r.get('state') in RIVAL_STATES:
                    ch['rival']['state'] = r['state']
                if ch['rival']['state'] == 'done':
                    res = r.get('result') if isinstance(r.get('result'), list) else []
                    ch['rival']['result'] = [x if x in RESULTS else None for x in (res+[None, None])[:2]]
                if v.get('boss') in BOSS_STATES:
                    ch['boss'] = v.get('boss')
                inc = v.get('incident')
                # 基地事件只认两条线都查完以后的；带走资料的人必须是 0 或 1。
                if (isinstance(inc, dict) and inc.get('egg') == 'taken' and type(inc.get('files')) is int
                        and inc['files'] in (0, 1) and self.ch5_lines_done()):
                    ch['incident'] = dict(egg='taken', files=inc['files'])
        except Exception:
            logging.exception('Bad chapter five save data; story reset')
            self.init_ch5()
        try:
            self.ch5_sync_egg()
        except Exception:
            logging.exception('Chapter five egg sync failed')
