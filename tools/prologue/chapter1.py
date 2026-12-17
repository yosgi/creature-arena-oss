"""Chapter one story: the lost partner, the shelter egg, Xiaoman's own egg and the badger's hollow.

第一章《第一次离开家》的剧情状态。Field 混入这一组方法；地点数据（SPOTS）登记在 journey.py。
- 迷路的伙伴：枫树林里绕圈的枫铃鼠「小枫」→ 跟着脚印找到小满 → 送回归巢会帐篷。
  先遇到小满、先把小枫交给帐篷里的苇姨都可以，两件事都做完就算完成。
- 救助站的蛋：掉进岩爪獾守着的树洞。打赢它或用蜜果引开它（journey.STEPS['hollow']）都能救出来，
  救出后在帐篷的孵蛋箱旁见证孵化。孵出来的是救助站的蛋，**不是**小满的蛋。
- 小满的蛋：她一直随身带着，只在对白里提到。存档里和救助站的蛋分开存（eggs.shelter / eggs.xiaoman），
  第一章里它永远是「小满带着」，任何事件都不会改动它。
- 剧情状态整片世界共享（和 flags 一样），手记按人记录。每个事件都可选，不挡任何路。
- 所有入口自己吞掉异常：tick / act / restore 不能因为这里抛错。
"""
import copy
import logging
from math import atan2

from journey import SPOTS, heading
from regions import Z

TENT = Z('room.homing_tent')
PUP = 'mapleling'
PRINTS = ('lost_prints0', 'lost_prints1')
# 剧情面板由这里接管的地点（霸主、蜜味线索、道馆仍走 journey 的通用流程）。
STORY = {'lost_pup', *PRINTS, 'xiaoman', 'xiaoman_tent', 'tent_keeper', 'hatch_nest'}
# 第一章的故事目标：玩家在第一章的区域里时，路牌和红色感叹号优先指向这些（signs.goal）。
GOALS = ['lost_pup', 'hollow', 'hatch_nest', 'maple']

PUP_STATES = ('lost', 'escort', 'home')
SHELTER_STATES = ('lost', 'rescued', 'hatched')
# 小满的蛋到第五章才会被带走、终章才孵化。第一章只有一种状态。
# taken：第五章基地出事时被人带走（holder 为 None），第八章取回；和 chapter5 的 incident 互相对齐。
XIAOMAN_STATES = ('carried', 'taken')
HOW = (None, 'fight', 'lure')


def fresh_state():
    return dict(lost=dict(pup='lost', seat=None, met=False, done=False),
                eggs=dict(shelter=dict(state='lost', how=None, at=None),
                          xiaoman=dict(state='carried', holder='小满')))


# ---- 对白 ----
PUP_TEXT = ('一只枫铃鼠在落叶堆里一圈一圈地转，尾巴上的两片枫翅果转成了小风车。'
            '它脖子上系着一根褪色的红绳，绳头打着一个小小的结。\n'
            '地上全是它绕圈踩出来的小脚印，只有一串往东北边去了。')
PRINT_TEXT = '落叶上印着一串小脚印，和你脚边这只的一模一样。旁边还有一双布鞋踩过的痕迹，来来回回好几趟。'
XIAOMAN_FIND = ('一个背着布包的小姑娘蹲在树下，一棵一棵地往树洞里看。\n'
                '「你有没有看见一只枫铃鼠？尾巴像两片枫翅果，脖子上系着红绳。它叫小枫，昨天从帐篷里溜出来了。」\n'
                '「我叫小满，在归巢会帮忙。」她把布包往怀里拢了拢。「包里是我自己的蛋，我不敢走太快。」')
XIAOMAN_REUNION = ('一个背着布包的小姑娘蹲在树下，一棵一棵地往树洞里看。\n'
                   '「呀！」她一下子站起来，「小枫！你跑到哪里去了……」枫铃鼠从你脚边窜出去，绕着她转了三圈，又跑回你身边。\n'
                   '「谢谢你。我叫小满，在归巢会帮忙。它好像很喜欢你呢——能陪它一起回枫桥镇的帐篷吗？」'
                   '她把布包往怀里拢了拢。「我自己的蛋还在包里，我走前面，慢慢带路。」')
XIAOMAN_HOME = ('小满蹲在树下往树洞里看。「你有没有看见一只……」\n'
                '你告诉她小枫已经回帐篷了。她愣了一下，眼圈一下子红了。「真的？太好了……谢谢你！我这就回去。」')
TENT_WAIT = ('小满在帐篷里来回踱步，布包抱在怀里。\n'
             '「小枫还在枫树林里……它最喜欢绕着圈玩。你要是看见一只在原地打转的枫铃鼠，那就是它。」')
TENT_DELIVER = '小满在帐篷门口踮着脚张望。看见你脚边的小枫，她笑出了声，蹲下来张开手臂。'
TENT_CHAT = ('小满把布包放在膝盖上，轻轻拍着。「这是我自己的蛋。还不知道里面是谁，我想等它自己准备好。」',
             '「归巢会的帐篷晚上总留一盏灯。迷路的伙伴看见了，就知道往哪儿走。」',
             '小满把耳朵贴在布包上听了听，又笑着抬起头。「它今天很安静。我的蛋不着急，慢慢来就好。」')
TENT_HATCHED = '小满看着孵蛋箱里的小家伙，小声说：「那是救助站的蛋孵出来的。我的蛋还在包里睡着呢，它们可不一样哦。」'
# 第五章基地出事以后（eggs.xiaoman 是 taken）：小满的布包空了，帐篷和树林里的对白不再提「蛋还在包里」。
XIAOMAN_FIND_TAKEN = ('一个小姑娘蹲在树下，一棵一棵地往树洞里看，肩上挂着一只空空的布包。\n'
                      '「你有没有看见一只枫铃鼠？尾巴像两片枫翅果，脖子上系着红绳。它叫小枫，昨天从帐篷里溜出来了。」\n'
                      '「我叫小满，在归巢会帮忙。」她低头看了看空布包，声音轻了下去。「我不想再弄丢谁了。」')
XIAOMAN_REUNION_TAKEN = ('一个小姑娘蹲在树下，一棵一棵地往树洞里看，肩上挂着一只空空的布包。\n'
                         '「呀！」她一下子站起来，「小枫！你跑到哪里去了……」枫铃鼠从你脚边窜出去，绕着她转了三圈，又跑回你身边。\n'
                         '「谢谢你。它好像很喜欢你呢——能陪它一起回枫桥镇的帐篷吗？我走前面带路。」')
TENT_WAIT_TAKEN = ('小满在帐篷里来回踱步，手里攥着那只空布包。\n'
                   '「小枫还在枫树林里……它最喜欢绕着圈玩。你要是看见一只在原地打转的枫铃鼠，那就是它。」')
TENT_TAKEN = ('小满把空布包叠好放在膝盖上，手指一直按着布包的一角。「它被人带走了。我会把它找回来的。」',
              '「归巢会的帐篷晚上总留一盏灯。迷路的伙伴看见了，就知道往哪儿走。」小满把灯芯挑亮了一点。'
              '「被带走的，也该能找到回来的路吧。」',
              '小满坐在帐篷门口，看着峡谷那边的天。「那天营地里太乱了……我连是谁都没看清。」')
TENT_HATCHED_TAKEN = '小满看着孵蛋箱里的小家伙，轻轻摸了摸它的头。「救助站的蛋孵出来了。我的那颗……等找回来，也会有这一天的。」'
KEEPER = {
    'intro': '「欢迎来归巢会。」苇姨从药柜后面探出头。「我们照顾受伤的、走丢的伙伴，养好了就送它回家。」',
    'egg_lost': ('「前几天下大雨，孵蛋箱被风掀翻，一颗蛋滚进了枫树林。」苇姨叹了口气。'
                 '「听说林子深处有只岩爪獾守着一个树洞，谁也靠近不了……要是你路过，帮我们看一眼吧。」'),
    'egg_back': '「蛋回来了！放在孵蛋箱里了。它这两天动得厉害，就快了。去孵蛋箱那边守着看看吧。」',
    'pup': ('「哎呀，这不是小枫吗！」苇姨蹲下来摸了摸枫铃鼠的头。'
            '「小满一早就进枫树林找它去了，这孩子……要是碰见她，告诉她小枫回家了。」'),
    'done': '「有的伙伴没有家可回，那归巢会就是它的家。」苇姨把一碗甜树果放在门口。「你也是，累了就进来坐坐。」',
}
NEST = {
    'lost': '孵蛋箱里铺着软软的稻草，中间空着一个蛋的位置。旁边的木牌上写着：「救助站 · 第七颗」。',
    'rescued': '救回来的蛋躺在稻草中间。这是救助站走丢的那颗，壳上有一道细细的裂纹，里面传来轻轻的敲击声。',
    'hatched': '小孵巢鸟顶着半片蛋壳睡着了。苇姨说，等它能飞了，就让它自己选要不要留下。',
}
HATCH = '壳上的裂纹慢慢变长。咔嚓一声，一只湿漉漉的小孵巢鸟顶着半片蛋壳钻了出来，冲你「啾」地叫了一声。'



class ChapterOne:
    """Mixed into wild.Field after Expedition. Public entry points never raise."""

    def init_ch1(self):
        self.ch1 = fresh_state()

    # ---- 状态 ----
    def ch1_visible(self, k):
        lost = self.ch1['lost']
        if k == 'lost_pup':
            return lost['pup'] == 'lost'
        if k in PRINTS:
            return lost['pup'] == 'escort' and not lost['met']
        if k == 'xiaoman':
            return not lost['met']
        if k == 'xiaoman_tent':
            return lost['met']
        return True

    def ch1_done(self, i, k):
        """地点上还要不要挂提示：做完的、只是闲聊的不再挂。"""
        lost, egg = self.ch1['lost'], self.ch1['eggs']['shelter']
        if k == 'lost_pup':
            return lost['pup'] != 'lost'
        if k == 'xiaoman':
            return lost['met']
        if k == 'xiaoman_tent':
            return lost['done']
        if k == 'tent_keeper':
            return k in self.seen[i] and not (lost['pup'] == 'escort' and not lost['met'])
        if k == 'hatch_nest':
            return egg['state'] != 'rescued' and k in self.seen[i]
        if k in PRINTS:
            return k in self.seen[i]
        return False

    def ch1_goals(self, i):
        """还没完成的第一章故事目标。"""
        self.ch1_check()
        try:
            return [k for k in GOALS if not self.ch1_goal_done(i, k)]
        except Exception:
            logging.exception('Chapter one goals failed')
            return []

    def ch1_goal_done(self, i, k):
        if k == 'lost_pup':
            return self.ch1['lost']['done']
        if k == 'hatch_nest':
            return self.ch1['eggs']['shelter']['state'] == 'hatched'
        if k == 'maple':
            return self.seen[i].get(k) == '胜利'
        return k in self.flags or self.seen[i].get(k) == '胜利'

    def ch1_goal_spot(self, i, k):
        """故事目标指向的地点：迷路伙伴这条线按进度指向小枫、小满或帐篷；蛋还没救回来时先指向树洞。"""
        lost = self.ch1['lost']
        if k == 'lost_pup':
            if lost['pup'] == 'lost':
                return 'lost_pup'
            if not lost['met']:
                return 'xiaoman'
            return 'xiaoman_tent'
        if k == 'hatch_nest' and self.ch1['eggs']['shelter']['state'] == 'lost':
            return 'hollow'
        return k

    # ---- 调查面板 ----
    def ch1_panel(self, i, key, ticket):
        try:
            text, buttons, form = self._ch1_panel(i, key)
        except Exception:
            logging.exception('Chapter one panel failed')
            text, buttons, form = '', [], ''
        s = SPOTS[key]
        return dict(ticket=ticket, id=key, title=s['name'], text=text, buttons=buttons, form=form, level=0)

    def _ch1_panel(self, i, key):
        lost, egg = self.ch1['lost'], self.ch1['eggs']['shelter']
        mine = lost['seat'] == i or self.solo
        if key == 'lost_pup':
            return PUP_TEXT, [['follow', '跟着它的脚印走']] if lost['pup'] == 'lost' else [], PUP
        if key in PRINTS:
            n = PRINTS.index(key)
            nxt = SPOTS[PRINTS[n+1]] if n+1 < len(PRINTS) else SPOTS['xiaoman']
            here = SPOTS[key]
            return PRINT_TEXT+'　脚印往'+heading((here['x'], here['y']), (nxt['x'], nxt['y']))+'去了。', [], ''
        taken = self.ch1['eggs']['xiaoman'].get('state') == 'taken'
        if key == 'xiaoman':
            if lost['pup'] == 'escort' and mine:
                return XIAOMAN_REUNION_TAKEN if taken else XIAOMAN_REUNION, [['meet', '陪它们回帐篷']], ''
            if lost['pup'] == 'home':
                return XIAOMAN_HOME, [['meet', '一起回去']], ''
            if lost['pup'] == 'escort':
                return (XIAOMAN_FIND_TAKEN if taken else XIAOMAN_FIND)+'\n你告诉她，小枫正跟在好友身边。', [['meet', '请她回帐篷等']], ''
            return XIAOMAN_FIND_TAKEN if taken else XIAOMAN_FIND, [['meet', '答应帮她找']], ''
        if key == 'xiaoman_tent':
            if lost['pup'] == 'escort' and mine:
                return TENT_DELIVER, [['deliver', '把小枫交给小满']], ''
            if lost['pup'] != 'home':
                return TENT_WAIT_TAKEN if taken else TENT_WAIT, [], ''
            if egg['state'] == 'hatched':
                return TENT_HATCHED_TAKEN if taken else TENT_HATCHED, [], ''
            chat = TENT_TAKEN if taken else TENT_CHAT
            return chat[int(self.now//60) % len(chat)], [], ''
        if key == 'tent_keeper':
            if lost['pup'] == 'escort' and mine and not lost['met']:
                return KEEPER['pup'], [['deliver', '把小枫交给苇姨']], ''
            if egg['state'] == 'lost':
                return KEEPER['intro']+'\n'+KEEPER['egg_lost'], [], ''
            if egg['state'] == 'rescued':
                return KEEPER['egg_back'], [], ''
            return KEEPER['done'], [], ''
        if key == 'hatch_nest':
            if egg['state'] == 'rescued':
                return NEST['rescued'], [['hatch', '守着它']], ''
            return NEST[egg['state']], [], 'nestkeeper' if egg['state'] == 'hatched' else ''
        return '', [], ''

    def ch1_resolve(self, i, key, cmd):
        try:
            self._ch1_resolve(i, key, cmd)
        except Exception:
            logging.exception('Chapter one action failed')

    def _ch1_resolve(self, i, key, cmd):
        lost, egg = self.ch1['lost'], self.ch1['eggs']['shelter']
        mine = lost['seat'] == i or self.solo
        if key == 'lost_pup' and cmd == 'follow' and lost['pup'] == 'lost':
            lost.update(pup='escort', seat=i)
            self.record(i, '在枫树林遇到一只走丢的枫铃鼠，它脖子上系着红绳。它跟在了你脚边。')
            return self.notice(i, '枫铃鼠犹豫了一下，跟在了你脚边。地上的小脚印一直通往东北。')
        if key == 'xiaoman' and cmd == 'meet' and not lost['met']:
            lost['met'] = True
            if lost['pup'] == 'home':
                self.record(i, '在枫树林遇到了归巢会的小满，告诉她小枫已经回家了。')
                taken = self.ch1['eggs']['xiaoman'].get('state') == 'taken'
                self.notice(i, '小满抹了抹眼睛，往枫桥镇跑去。' if taken else '小满抹了抹眼睛，抱着布包往枫桥镇跑去。')
                return self.ch1_finish(i)
            if lost['pup'] == 'escort':
                self.record(i, '在枫树林认识了归巢会的小满。走丢的枫铃鼠叫小枫，要送它回枫桥镇的帐篷。')
                return self.notice(i, '小满先回帐篷烧水去了。小枫还黏着你，带它去枫桥镇的归巢会帐篷吧。')
            self.record(i, '在枫树林认识了归巢会的小满。她在找走丢的枫铃鼠小枫，它最喜欢原地绕圈。')
            return self.notice(i, '小满说她先回帐篷等消息。找到小枫的话，就带它去枫桥镇的归巢会帐篷。')
        if key in ('xiaoman_tent', 'tent_keeper') and cmd == 'deliver' and lost['pup'] == 'escort' and mine:
            if key == 'tent_keeper' and lost['met']:
                return
            lost.update(pup='home', seat=None)
            if key == 'xiaoman_tent':
                self.record(i, '把小枫送回了归巢会帐篷。小满说，帐篷晚上总给迷路的伙伴留一盏灯。')
                self.notice(i, '小枫钻进小满怀里，尾巴转成了小风车。')
                return self.ch1_finish(i)
            self.record(i, '把小枫交给了归巢会的苇姨。小满还在枫树林里找它。')
            return self.notice(i, '苇姨抱起小枫。「快去告诉小满吧，她还在林子里找呢。」')
        if key == 'hatch_nest' and cmd == 'hatch' and egg['state'] == 'rescued':
            egg.update(state='hatched', at=self.now)
            line = '在归巢会帐篷第一次见证了孵化：救助站的蛋孵出了一只小孵巢鸟。'
            for seat, p in enumerate(self.players):
                if seat == i or (not self.solo and p['region'] == TENT):
                    self.record(seat, line)
                    self.notice(seat, HATCH)
            self.seen[i]['firstHatch'] = line
            return

    def ch1_finish(self, i):
        lost = self.ch1['lost']
        if lost['done'] or not lost['met'] or lost['pup'] != 'home':
            return
        lost['done'] = True
        self.life.coins[i] += 15
        self.notice(i, '迷路的伙伴回家了。小满塞给你一包甜树果钱 · 金币 +15')
        line = '迷路的伙伴 · 小枫回到了归巢会帐篷。'
        for seat in ([0] if self.solo else [0, 1]):
            self.record(seat, line)

    def ch1_rescue(self, i, how):
        """救出树洞里的蛋：打赢岩爪獾（fight）或用蜜果引开它（lure）。只改救助站的蛋。"""
        try:
            egg = self.ch1['eggs']['shelter']
            if egg['state'] != 'lost':
                return
            egg.update(state='rescued', how=how if how in HOW else None, at=self.now)
            line = '从岩爪獾守着的树洞里救出了归巢会走丢的蛋，用围巾包好送回了帐篷的孵蛋箱。'
            for seat in ([i] if self.solo else [0, 1]):
                self.record(seat, line)
        except Exception:
            logging.exception('Chapter one rescue failed')

    def ch1_check(self):
        """状态被意外改坏时按读档的规则修回来（tick 和视图都先调这个）。"""
        try:
            lost, eggs = self.ch1['lost'], self.ch1['eggs']
            if (lost['pup'] in PUP_STATES and eggs['shelter']['state'] in SHELTER_STATES
                    and eggs['xiaoman']['state'] in XIAOMAN_STATES
                    and (lost['seat'] in (0, 1) if lost['pup'] == 'escort' else lost['seat'] is None)):
                return
        except Exception:
            pass
        logging.warning('Chapter one state repaired')
        self.load_ch1(self.ch1)

    # ---- 每帧 ----
    def tick_ch1(self):
        self.ch1_check()
        try:
            lost = self.ch1['lost']
            # 带着小枫的人掉线了：小枫跟到在线的那位身边，免得剧情卡住。
            if lost['pup'] == 'escort' and not self.solo:
                seat = lost['seat']
                if seat in (0, 1) and self.offline[seat] and not self.offline[1-seat]:
                    lost['seat'] = 1-seat
                    self.notice(1-seat, '小枫跑到了你脚边。')
        except Exception:
            logging.exception('Chapter one tick failed')

    # ---- 给客户端 ----
    def ch1_view(self, i):
        self.ch1_check()
        try:
            lost, eggs = self.ch1['lost'], self.ch1['eggs']
            escort = [PUP, lost['seat'] if not self.solo else 0] if lost['pup'] == 'escort' else None
            return dict(escort=escort, eggs=dict(shelter=eggs['shelter']['state'], xiaoman=eggs['xiaoman']['state']))
        except Exception:
            logging.exception('Chapter one view failed')
            return dict(escort=None, eggs=None)

    def ch1_decorate(self, i, spots):
        """trip_view 里的地点：补上 done 和脚印朝向。"""
        try:
            for s in spots:
                k = s['id']
                if k in STORY:
                    s['done'] = self.ch1_done(i, k)
                if k in PRINTS:
                    n = PRINTS.index(k)
                    nxt = SPOTS[PRINTS[n+1]] if n+1 < len(PRINTS) else SPOTS['xiaoman']
                    s['angle'] = round(atan2(nxt['y']-s['y'], nxt['x']-s['x']), 2)
                    s['label'] = '查看脚印'
                if k in ('xiaoman', 'xiaoman_tent', 'tent_keeper'):
                    s['label'] = '和'+s['name'].replace('归巢会的', '')+'说话'
        except Exception:
            logging.exception('Chapter one decorate failed')

    # ---- 存档 ----
    def ch1_state(self):
        return copy.deepcopy(self.ch1)

    def load_ch1(self, v):
        """旧存档没有这一段：保持初始状态。坏数据逐项丢回默认值，两颗蛋各读各的字段，绝不互相顶替。"""
        self.init_ch1()
        if not isinstance(v, dict):
            return
        try:
            lost = v.get('lost') if isinstance(v.get('lost'), dict) else {}
            mine = self.ch1['lost']
            if lost.get('pup') in PUP_STATES:
                mine['pup'] = lost['pup']
            mine['met'] = lost.get('met') is True
            seat = lost.get('seat')
            mine['seat'] = seat if mine['pup'] == 'escort' and seat in (0, 1) and type(seat) is int else None
            if mine['pup'] == 'escort' and mine['seat'] is None:
                mine['seat'] = 0
            mine['done'] = lost.get('done') is True and mine['met'] and mine['pup'] == 'home'
            eggs = v.get('eggs') if isinstance(v.get('eggs'), dict) else {}
            shelter = eggs.get('shelter') if isinstance(eggs.get('shelter'), dict) else {}
            egg = self.ch1['eggs']['shelter']
            if shelter.get('state') in SHELTER_STATES:
                egg['state'] = shelter['state']
            egg['how'] = shelter.get('how') if shelter.get('how') in HOW and egg['state'] != 'lost' else None
            at = shelter.get('at')
            egg['at'] = at if type(at) in (int, float) and egg['state'] != 'lost' else None
            own = eggs.get('xiaoman') if isinstance(eggs.get('xiaoman'), dict) else {}
            if own.get('state') in XIAOMAN_STATES:
                self.ch1['eggs']['xiaoman']['state'] = own['state']
                if own['state'] == 'taken':
                    self.ch1['eggs']['xiaoman']['holder'] = None
        except Exception:
            logging.exception('Bad chapter one save data; story reset')
            self.init_ch1()
