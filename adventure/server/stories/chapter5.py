"""Chapter five story: two lines of inquiry kept apart, the third rival duel, number 07, the base
incident and Thundrel.
- Its three zones hang east of the railside waste and also connect to the clock district. Events
do not depend on each other and work in any order. The gorge gym is the seventh badge; coming
early with fewer is hard but possible.
- Trail A looks for missing partners (old ring in the nest, torn page in the pass, empty cage
tag). Trail B looks into a hidden experiment (seal, grant, log page); the story only says that it
existed. Evidence is per trainer and kept in this chapter's own state, not as evidence: entries in
`seen`, so that the journal cannot share it. In solo play the AI rival brings a summary of trail B
when trail A is done.
- The third rival duel on the iron bridge goes on whether won, lost or drawn; a retreat or
disconnect does not count. Only a duel started there counts: Trial.rival3 travels with the
invitation (Challenges.request). In solo play the rival uses three fixed partners (RIVAL_TEAM), so
balance_report can check the win rate.
- The base incident happens once, when both trails are done and Xiaoman hears about it at the
camp. The friend (or the rival) takes the documents, and Xiaoman's egg is taken: eggs.xiaoman of
chapter one becomes `taken` and this chapter saves incident.egg='taken' for a later chapter.
Loading aligns the two, trusting the checked incident.
- Number 07 is a Surgemouse in the archive. It ends by winning or by pulling the main switch in
the main building, after which it escapes in its normal form. The switch is locked while someone
is fighting it.
- Thundrel appears on top of the gorge in a thunderstorm once someone finished trail A. It stays
at least LEGEND_STAY seconds and LEGEND_MARGIN seconds beyond the storm, so it does not vanish
during a battle; this window comes from the weather cycle alone, so nobody has to be there.
Challenging, inviting and accepting need trail A per trainer.
- Story state is shared by the world, evidence is per trainer. Entry points catch their own
exceptions: tick, act and restore must not raise from here.
"""
import copy
import logging

from stories.episode import Episode
from world.places import SPOTS
from world.regions import GYM_ROOMS, Z
from world.sky import SKY, SKY_SPAN, SKY_START

GYM = 'canyon_gym'
BOSS = 'no07'
LEGEND = 'thundrel'
A_CLUES = ('a_nest', 'a_ring', 'a_tag')
B_CLUES = ('b_seal', 'b_memo', 'b_log')
CLUES = A_CLUES + B_CLUES
# Story panels handled here. Gyms, bosses and legends use the common flow.
STORY = {*CLUES, 'xm_camp', 'fusebox', 'rival3', 'lan'}
# Places with a common panel whose visibility is decided here: number 07 is gone after the switch
# was pulled.
VISIBLE = {BOSS}
# Story goals of chapter five: inside its zones, signposts and the red mark point here first
# (signs.goal).
GOALS = [*A_CLUES, *B_CLUES, 'xm_camp', 'rival3', GYM, BOSS]
RIVAL_STATES = ('waiting', 'done')
RESULTS = (None, 'victory', 'loss', 'draw')
BOSS_STATES = (None, 'won', 'cut')
# Thundrel stays at least this long, and until LEGEND_MARGIN seconds after the storm.
LEGEND_STAY = 360
LEGEND_MARGIN = 240
# The rival's three partners (form, level) in the solo version of the third duel. Tuned with the
# rival3 probe of balance_report to a win rate of about 79%; Electabuzz instead of Elekid drops it
# to about 35%, while a level or two hardly matters.
RIVAL_TEAM = (('stormwolf', 23), ('stormcrest', 23), ('elekid', 22))


def fresh_state():
    return dict(evidence=[[], []], summary=False, rival=dict(state='waiting', result=[None, None]),
                incident=None, boss=None)


# Dialogue.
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
# Solo: the rival brings the summary of trail B the moment trail A is done, so both can be taken
# to the camp together.
SOLO_SUMMARY = ('劲敌从研究所那边绕回来，看了一眼你手里的笼牌和脚环，把一个皱巴巴的本子塞给你。\n'
                '「失踪的事你查完了？我这边也是：我在主楼和档案室转了一圈，联盟拨过钱，做过伙伴的实验，'
                '后来贴了封条，细节都被撕掉了。两边对上了——去营地告诉小满吧。」')
SPLIT_NOTE = '（这一章的线索只记在自己的笔记里，没法通过手记分享给好友。）'
CAMP = ('峡谷背风处搭着归巢会的临时营地。小满抱着布包坐在火边，布包里是那颗一直没孵出来的蛋。\n'
        '「名册上有好几个孩子，送去复查以后就再也没回来。」她说，「我们一路找到了这里。」')
CAMP_PROGRESS = '\nA 线（查失踪）：{a} / 3　B 线（查实验）：{b} / 3'
# Two players can take one trail each, so show the progress per player to match "both trails are
# done".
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
# Back at the iron bridge after the incident: nobody mentions that day at the camp, and the
# challenge sounds different.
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


def register(places):
    """Register places and texts of chapter five in the shared tables."""
    spot = places.spot
    # The gorge gym. rec is the recommended level used by balance_report.py.
    spot(GYM, Z('room.gorge_gym'), *GYM_ROOMS['room.gorge_gym']['stage'], '峡谷道馆', 'gym',
         'stormfang', 22, terrain='electric', ally='stormcrest', bench=['dodrio', 'electrode'],
         bench_level=20, power=0.85, badge='峡谷徽章', rec=22)
    places.AFTER.update({
        GYM: ('岚把峡谷徽章放进你手心。「雷声停了，可雷还会再来。'
              '峡谷顶上那只伙伴，下次打雷的时候去看看吧。」'),
        BOSS: '涌雷鼠身上的电光暗了下去。它缩在档案柜旁边喘气，颈上那圈旧金属环磕在地上叮的一响。',
        LEGEND: '鸣霆仰头一声长鸣，雷光从角上散开。等你睁开眼，它已经站在了远处的山脊上。',
    })
    places.DETAIL.update({
        GYM: '馆主岚放下望远镜。「雷雨天的峡谷，什么都听不清。三只轮流上，让我看看你们在雷声里能不能站稳。」',
        BOSS: ('档案室深处，一只浑身电光的涌雷鼠缩在柜子中间，颈上套着一圈写着「07」的旧金属环。\n'
               '它一见人就炸起电来。墙上的电线一直通到主楼的总闸。'),
    })
    # Number 07 can be fought at once, or the main switch (fusebox) turns it back into a Voltmouse
    # that escapes.
    spot(BOSS, Z('room.lab_archive'), 6, 5, '编号 07', 'boss', 'surgemouse', 22, terrain='electric',
         ally='labmouse', power=2.3, rec=22)
    # Thundrel appears on top of the gorge in a thunderstorm (Field.ch5_legend_ready) once someone
    # finished trail A.
    places.LEGENDS[LEGEND] = ('雷雨中的峡谷顶', '雨帘里站着一只高原羚似的伙伴，角上挂着一圈雷环，翅膀像两片雷云。')
    spot(LEGEND, Z('thunder_gorge'), 56, 11, places.LEGENDS[LEGEND][0], 'legend', LEGEND, 24,
         terrain='electric', ally='stormcrest', power=2.0, rec=24)
    # Story places.
    spot('xm_camp', Z('thunder_gorge'), 22, 20, '归巢会的峡谷营地', 'story')
    spot('a_nest', Z('thunder_gorge'), 12, 33, '岩架上的空鸟巢', 'story')
    spot('a_ring', Z('cliff_wind'), 52, 40, '岩缝里的旧纸', 'story')
    spot('a_tag', Z('lab_yard'), 10, 30, '草里的笼牌', 'story')
    spot('b_seal', Z('lab_yard'), 36, 17, '铁门上的封条', 'story')
    spot('b_memo', Z('room.lab_main'), 6, 5, '主楼的抽屉', 'story')
    spot('b_log', Z('room.lab_archive'), 3, 4, '卡住的档案柜', 'story')
    spot('fusebox', Z('room.lab_main'), 3, 4, '总闸柜', 'story')
    spot('rival3', Z('cliff_wind'), 10, 20, '断崖铁索桥', 'story')
    x, y = GYM_ROOMS['room.gorge_gym']['stage']
    spot('lan', Z('room.gorge_gym'), x+3, y, '馆主岚', 'story', trainer=9)
    places.GYM_DIALOGUE.update({
        'canyon_gym': [('岚', '我曾经为了追一道闪电，把观测本落在崖顶。回来一看，搭档还在原地替我压着纸。'),
                   ('岚', '我要把峡谷里每条安全的路都记下来。今天先看看雷声响起来时，你会不会留心身边的伙伴。')],
    })
    places.gym_staff('canyon_gym', 'room.gorge_gym', 'electric', [
         ('岳听', 'electrode', 19,
          '雷到之前会先起风。对战也一样，总有人先露出一点破绽。'),
         ('飞砾', 'dodrio', 21,
          '我的嘟嘟利有三个主意。要不你来看看，今天是谁说了算？')])


def valid_evidence(raw):
    """Evidence of one trainer: only clue ids of this chapter, unique and in order."""
    out = []
    for k in raw if isinstance(raw, list) else []:
        if isinstance(k, str) and k in CLUES and k not in out:
            out.append(k)
    return out


class ChapterFive:
    """Mixed into Field. Public entry points never raise."""

    def init_ch5(self):
        self.ch5 = fresh_state()

    def ch5_seats(self):
        return [0] if self.solo else [0, 1]

    def ch5_line(self, i, clues):
        return sum(k in self.ch5['evidence'][i] for k in clues)

    def ch5_a_done(self, i):
        """Whether this trainer finished trail A (all three in their own notes)."""
        return self.ch5_line(i, A_CLUES) == len(A_CLUES)

    def ch5_b_done(self, i):
        """Whether this trainer finished trail B; the rival's summary in solo play counts."""
        return (self.ch5_line(i, B_CLUES) == len(B_CLUES)
                or (self.solo and i == 0 and self.ch5['summary']))

    def ch5_lines_done(self):
        """Whether both trails were finished by anyone (two players may take one each)."""
        seats = self.ch5_seats()
        return any(self.ch5_a_done(i) for i in seats) and any(self.ch5_b_done(i) for i in seats)

    def ch5_visible(self, k):
        if k == BOSS:
            return self.ch5['boss'] != 'cut'
        return k in STORY

    def ch5_done(self, i, k):
        """Whether this place needs no hint any more."""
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
        """The camp needs both trails; until then point at a missing clue, first at one in the
        current zone (rooms included).
        """
        if k in CLUES or (k == 'xm_camp' and not self.ch5_lines_done()):
            ev = self.ch5['evidence'][i]
            missing = [c for c in CLUES if c not in ev]
            if k in CLUES:
                missing = [c for c in missing if not self.ch5_goal_done(i, c)] or missing
            room = [c for c in missing if SPOTS[c]['z'] == self.players[i]['region']]
            here = [c for c in missing if self.ch5_home(c) == self.ch5_home_of(i)]
            return (room or here or missing or [k])[0]
        return k

    def ch5_home(self, key):
        """Outdoor zone of a place; for a room, the zone in front of its door."""
        from world.regions import OUTDOORS, ROOMS
        z = SPOTS[key]['z']
        return z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]

    def ch5_home_of(self, i):
        from world.regions import OUTDOORS, ROOMS
        z = self.players[i]['region']
        return z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]

    def ch5_legend_end(self, t=None):
        """When the appearance of Thundrel at time t (now by default) ends, or 0 outside one.
        Computed from the weather cycle (world/sky.py, as in sky_at): for a storm from
        s to e it stays from s to max(e + LEGEND_MARGIN, s + LEGEND_STAY). No recorded time is
        involved, so the window is the same when nobody watches, after reopening the room or after
        loading.
        """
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
        """Whether Thundrel is on top of the gorge, once for the whole world: someone finished
        trail A and a storm window is open (ch5_legend_end). Who may challenge it is checked
        per trainer (ch5_gate and Challenges.reply).
        """
        try:
            if not any(self.ch5_a_done(i) for i in self.ch5_seats()):
                return False
            return self.ch5_legend_end() > 0
        except Exception:
            logging.exception('Chapter five legend check failed')
            return False

    def ch5_gate(self, i, key, ticket):
        """Places blocked per trainer: Thundrel needs one's own trail A for a challenge or an
        invitation. None when nothing is blocked.
        """
        try:
            if key == LEGEND and not self.ch5_a_done(i):
                s = SPOTS[key]
                return dict(ticket=ticket, id=key, title=s['name'], text=LEGEND_WAIT, buttons=[],
                            form=s['form'], level=self.spot_level(i, s))
        except Exception:
            logging.exception('Chapter five gate failed')
        return None

    def ch5_partner_blocked(self, host, key):
        """Whether the second seat has not finished trail A, so that they cannot challenge
        Thundrel together. An error counts as blocked.
        """
        try:
            return key == LEGEND and not self.solo and not self.ch5_a_done(1-host)
        except Exception:
            logging.exception('Chapter five partner check failed')
            return key == LEGEND

    def ch5_panel(self, i, key, ticket):
        try:
            text, buttons, form = self._ch5_panel(i, key)
        except Exception:
            logging.exception('Chapter five panel failed')
            text, buttons, form = '', [], ''
        return dict(ticket=ticket, id=key, title=SPOTS[key]['name'], text=text, buttons=buttons,
                    form=form, level=0)

    def ch5_rival_word(self):
        return '劲敌' if self.solo else '好友'

    def ch5_word(self, text):
        """The word "friend" in dialogues; in solo play it is the AI rival."""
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
                                                   b=3 if self.ch5_b_done(i)
                                                   else self.ch5_line(i, B_CLUES))
            else:
                j = 1-i
                text = CAMP + CAMP_PROGRESS_DUO.format(a=self.ch5_line(i, A_CLUES),
                                                       fa=self.ch5_line(j, A_CLUES),
                                                       b=self.ch5_line(i, B_CLUES),
                                                       fb=self.ch5_line(j, B_CLUES))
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
            # The mark travels with the invitation into the Trial, so a refused or expired
            # invitation simply leaves no story duel.
            return self.request(i, 'duel', rival3=True)

    def ch5_boss_busy(self):
        """Whether someone is fighting number 07 or an invitation to it is open; the switch is
        locked then.
        """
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
        """Solo: once trail A is done and trail B is not, the rival brings the summary of trail B
        (once).
        """
        ch = self.ch5
        if self.solo and not ch['summary'] and self.ch5_a_done(0) and not self.ch5_b_done(0):
            ch['summary'] = True
            self.record(0, SOLO_SUMMARY)
            self.notice(0, SOLO_SUMMARY)

    def ch5_incident(self, i):
        """The incident at the camp (once): the documents are taken, and so is Xiaoman's egg."""
        ch = self.ch5
        seats = self.ch5_seats()
        if self.solo:
            files = 1
        else:
            # The documents go to whoever finished trail B, or to the one who did not speak when
            # both did.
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
        """Align Xiaoman's egg with the incident: `taken` after it, never `taken` before."""
        egg = self.ch1['eggs']['xiaoman']
        if self.ch5['incident']:
            egg.update(state='taken', holder=None)
        elif egg.get('state') == 'taken':
            egg.update(state='carried', holder='小满')

    def ch5_rival_team(self, trial):
        """Solo third duel: the rival brings the three partners from the canyon, since her normal
        team is too low for a story battle.
        """
        try:
            from creatures.field_data import unit
            from battle.trials import opponent, set_parties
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
        """After a battle: a duel started on the iron bridge (trial.rival3) counts as the third
        rival duel whatever its result, and winning against number 07 ends that story. A
        retreat or disconnect does not count.
        """
        try:
            if outcome in ('retreat', 'error'):
                return
            ch = self.ch5
            if (trial.site.get('id') == BOSS and not trial.duel and outcome == 'A'
                and ch['boss'] is None):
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
                rival['result'][seat] = ('draw' if outcome == 'draw' else 'victory' if won
                                         else 'loss')
            for seat in self.ch5_seats():
                self.record(seat, self.ch5_word(RIVAL_RESULT[rival['result'][seat] or 'draw']))
                self.record(seat, self.ch5_word(RIVAL_AFTER))
            self.want_save = True
        except Exception:
            logging.exception('Chapter five trial result failed')

    def ch5_check(self):
        """Repair a damaged state by the same rules as when loading."""
        try:
            ch = self.ch5
            r = ch['rival']
            inc = ch['incident']
            if (len(ch['evidence']) == 2 and all(valid_evidence(e) == e for e in ch['evidence'])
                and type(ch['summary']) is bool and r['state'] in RIVAL_STATES
                and len(r['result']) == 2 and all(x in RESULTS for x in r['result'])
                and ch['boss'] in BOSS_STATES
                and (inc is None or (inc.get('egg') == 'taken' and inc.get('files') in (0, 1)))):
                return
        except Exception:
            pass
        logging.warning('Chapter five state repaired')
        self.load_ch5(getattr(self, 'ch5', None))

    def tick_ch5(self):
        self.ch5_check()
        try:
            self.ch5_solo_summary()
            egg = self.ch1['eggs']['xiaoman']
            if self.ch5['incident'] and egg.get('state') != 'taken':
                self.ch5_sync_egg()
        except Exception:
            logging.exception('Chapter five tick failed')

    def ch5_view(self, i):
        self.ch5_check()
        try:
            ch = self.ch5
            return dict(chapter5=dict(a=self.ch5_line(i, A_CLUES),
                                      b=3 if self.ch5_b_done(i) else self.ch5_line(i, B_CLUES),
                                      summary=bool(self.solo and ch['summary']),
                                      rival=ch['rival']['state'], result=ch['rival']['result'][i],
                                      incident=ch['incident'] is not None, boss=ch['boss']))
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

    def ch5_state(self):
        return copy.deepcopy(self.ch5)

    def load_ch5(self, v):
        """Without this part (old saves) keep the initial state; bad entries fall back to their
        defaults one by one. Finally align Xiaoman's egg from chapter one.
        """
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
                    ch['rival']['result'] = [x if x in RESULTS else None
                                             for x in (res+[None, None])[:2]]
                if v.get('boss') in BOSS_STATES:
                    ch['boss'] = v.get('boss')
                inc = v.get('incident')
                # The incident only counts once both trails are done, and the one who took the
                # documents has to be 0 or 1.
                if (isinstance(inc, dict) and inc.get('egg') == 'taken'
                    and type(inc.get('files')) is int and inc['files'] in (0, 1)
                    and self.ch5_lines_done()):
                    ch['incident'] = dict(egg='taken', files=inc['files'])
        except Exception:
            logging.exception('Bad chapter five save data; story reset')
            self.init_ch5()
        try:
            self.ch5_sync_egg()
        except Exception:
            logging.exception('Chapter five egg sync failed')


EPISODE = Episode(
    'chapter5', ChapterFive,
    register=register,
    places=frozenset(STORY | VISIBLE),
    talks=frozenset(STORY),
    visible=lambda f, key: f.ch5_visible(key),
    gate=lambda f, i, key, ticket: f.ch5_gate(i, key, ticket),
    legends={LEGEND: lambda f: f.ch5_legend_ready()},
    after_battle=lambda f, trial, outcome: f.ch5_after_trial(trial, outcome),
    beside=True,
    panel=lambda f, i, key, ticket: f.ch5_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.ch5_resolve(i, key, cmd),
    start=lambda f: f.init_ch5(),
    tick=lambda f, dt: f.tick_ch5(),
    view=lambda f, i, z: f.ch5_view(i),
    decorate=lambda f, i, spots: f.ch5_decorate(i, spots),
    chapter=5,
    chapter_goals=lambda f, i: [f.ch5_goal_spot(i, k) for k in f.ch5_goals(i)],
    save_key='chapter5',
    save=lambda f: f.ch5_state(),
    load=lambda f, value: f.load_ch5(value))
