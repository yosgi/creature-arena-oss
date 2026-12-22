"""旧第一章只剩两样东西：枫桥道馆这个目标，和旧存档里的状态字段。

原来的故事（走失的伙伴、帐篷、树洞）已经撤掉，枫桥镇现在的内容在 maple_town.py。
存档里的 chapter1 字段原样读写：第五章还在读写 eggs.xiaoman（基地出事那一段），
等第五章重新设计时一起去掉。这里没有面板、没有对白，也不挡任何路。
"""
import copy

# 路牌和红色感叹号（signs.goal）：在第一章的区域里先指枫桥道馆。
GOALS = ['maple']
PUP_STATES = ('lost', 'escort', 'home')
SHELTER_STATES = ('lost', 'rescued', 'hatched')
XIAOMAN_STATES = ('carried', 'taken')
HOW = (None, 'fight', 'lure')


def fresh_state():
    return dict(lost=dict(pup='lost', seat=None, met=False, done=False),
                eggs=dict(shelter=dict(state='lost', how=None, at=None),
                          xiaoman=dict(state='carried', holder='小满')))


def _dict(v):
    return v if isinstance(v, dict) else {}


class ChapterOne:
    def init_ch1(self):
        self.ch1 = fresh_state()

    def ch1_goals(self, i):
        return [k for k in GOALS if self.seen[i].get(k) != '胜利']

    def ch1_state(self):
        return copy.deepcopy(self.ch1)

    def load_ch1(self, v):
        """旧存档没有这一段：保持初始状态。坏数据逐项丢回默认值。"""
        self.init_ch1()
        v = _dict(v)
        lost, mine = _dict(v.get('lost')), self.ch1['lost']
        if lost.get('pup') in PUP_STATES:
            mine['pup'] = lost['pup']
        mine['met'] = lost.get('met') is True
        mine['done'] = lost.get('done') is True and mine['met'] and mine['pup'] == 'home'
        # 跟随已经没有了：旧存档里正带着的也不再占随行位。
        if mine['pup'] == 'escort':
            mine['pup'] = 'home'
        eggs = _dict(v.get('eggs'))
        shelter, egg = _dict(eggs.get('shelter')), self.ch1['eggs']['shelter']
        if shelter.get('state') in SHELTER_STATES:
            egg['state'] = shelter['state']
        if egg['state'] != 'lost':
            egg['how'] = shelter.get('how') if shelter.get('how') in HOW else None
            at = shelter.get('at')
            egg['at'] = at if type(at) in (int, float) else None
        own = _dict(eggs.get('xiaoman'))
        if own.get('state') in XIAOMAN_STATES:
            self.ch1['eggs']['xiaoman']['state'] = own['state']
            if own['state'] == 'taken':
                self.ch1['eggs']['xiaoman']['holder'] = None
