"""进地图时的小标题，像动画片每一集开头那样。Field 混入 MapTitles；画面在 web/titles.js。

- 有故事的地图，每人第一次到时出一张标题卡：「第 N 话」、标题、一句提示和一张小图。
  N 按这个世界走到各张故事地图的先后数，两人共用，不管走哪条路都是连着的。
- 以后再来，或没有故事的地图，只出一个小名牌（客户端自己画，不用服务端管）。
- 故事已经做完的地图不再出标题卡，所以旧存档不会补放。

加一张地图：在 TITLES 里加一行。done 是「这里的故事做完了」的旗标（flags 的键，写几个就是任何一个都算），
没有这样的旗标就写空。art 是 web/titles.js 里 SCENES 的键，没有那张图时只出文字。

开场对话不用自己等：标题卡在时客户端先不显示对话，卡收起后再出来。服务端这边只有一件事要管：
平时一走动就会收起打开的对话，标题卡在时可以走动，所以 stroll() 把等着的那段对话留住。
"""
from world.regions import OUTDOORS, REGION_IDS, TOWN, Z

TITLES = {
    'tide_town': dict(title='等待归来的电龙', hint='灯塔下面，有谁一直望着海。', art='lighthouse', done=()),
    'windmill_meadow': dict(title='挡路的大家伙', hint='路中间睡着一座小山。', art='sleeper', done=('road',)),
    'ranch': dict(title='叫不醒的小羊', hint='小卷怎么也不醒，真的是生病了吗？', art='lamb', done=('ranch_fraud',)),
    'starfall_lake': dict(title='湖心的水君', hint='湖水脏了，湖的主人很生气。', art='lake', done=('lake_lapras',)),
    'fog_woods': dict(title='雾是谁的家', hint='过桥以后，别松开同伴的手。', art='fog', done=('fog_end',)),
    'shipwreck_bay': dict(title='烧起来的渔村', hint='暴鲤龙为什么这么生气？', art='fire', done=('bay',)),
    'red_rock_valley': dict(title='没有影子的村庄', hint='这里的傍晚，好像特别长。', art='village', done=('village',)),
    'mist_pines': dict(title='数到十', hint='旧校舍里，有谁还躲着没出来。', art='school', done=('school',)),
    'maple_bridge': dict(title='红叶列车', hint='呜——下一站，想去哪儿玩？', art='train', done=()),
    'north_wind': dict(title='断桥', hint='对岸的雪人，一天比一天多。', art='bridge', done=('bridge',)),
}
# 刚到时先替客户端留住对话这么久（秒），等它报「标题卡在了」；它在期间每隔一会儿再报一次，断线了就自然过期。
ARRIVE_HOLD, CARD_HOLD = 2, 6


def public():
    """给客户端的表，键是区域的运行时下标。"""
    return {Z(k): {f: v[f] for f in ('title', 'hint', 'art')} for k, v in TITLES.items()}


class MapTitles:
    def init_titles(self):
        self.title_order = []           # 走到过的故事地图（区域 ID），按先后
        self.title_seen = [set(), set()]  # 每人看过标题卡的地图
        self.title_at = [None, None]
        self.title_until = [0, 0]

    def title_first(self, i, key):
        """这个人在这里还该看标题卡。"""
        return key in TITLES and key not in self.title_seen[i] and not any(k in self.flags for k in TITLES[key]['done'])

    def tick_title(self, i):
        z = self.players[i]['region']
        if z == self.title_at[i] or z >= OUTDOORS:
            return
        self.title_at[i] = z
        key = REGION_IDS[z]
        if key in TITLES and key not in self.title_order:
            self.title_order.append(key)
            self.want_save = True
        if self.title_first(i, key):
            self.title_until[i] = self.now+ARRIVE_HOLD

    def title_view(self, i):
        """[第几话, 要不要出标题卡]；没有故事的地图是 None。"""
        z = self.players[i]['region']
        key = REGION_IDS[z] if z < OUTDOORS else None
        if key not in TITLES:
            return None
        n = self.title_order.index(key)+1 if key in self.title_order else len(self.title_order)+1
        return [n, self.title_first(i, key)]

    def title_report(self, i, value):
        """客户端报来：['hold', 区域 ID] 标题卡在或正要出；['seen', 区域 ID] 放完了。"""
        if not isinstance(value, list) or len(value) != 2:
            return
        what, key = value
        if not isinstance(key, str) or key not in TITLES:
            return
        if what == 'hold' and REGION_IDS[self.players[i]['region']] == key and self.title_first(i, key):
            self.title_until[i] = self.now+CARD_HOLD
        elif what == 'seen' and Z(key) in (self.players[i]['region'], *self.visited[i]):
            self.title_until[i] = 0
            if key not in self.title_seen[i]:
                self.title_seen[i].add(key)
                self.want_save = True

    def stroll(self, i):
        """走动时停下手上的事；标题卡在时，等着的开场对话留着。"""
        panel = self.panel[i] if self.now < self.title_until[i] else None
        self.stop(i)
        self.panel[i] = panel

    def title_state(self):
        return dict(order=self.title_order.copy(), seen=[sorted(s) for s in self.title_seen])

    def load_titles(self, value):
        self.init_titles()
        old = not isinstance(value, dict)
        value = {} if old else value
        reached = [REGION_IDS[z] for row in self.visited[:2] for z in row if type(z) is int and 0 <= z < OUTDOORS]
        order = value.get('order')
        for key in order if isinstance(order, list) else reached:
            if isinstance(key, str) and key in TITLES and key not in self.title_order:
                self.title_order.append(key)
        seen = value.get('seen')
        for i, row in enumerate(seen[:2] if isinstance(seen, list) else []):
            self.title_seen[i] = {k for k in row if isinstance(k, str) and k in TITLES} if isinstance(row, list) else set()
        for i, p in enumerate(self.players[:2]):
            z = p['region']
            if old:
                # 没有这一项的旧存档：老家和现在站着的地方不补放。别处故事没做完的，下次到了再放。
                self.title_seen[i] |= {REGION_IDS[TOWN]} | ({REGION_IDS[z]} & TITLES.keys() if z < OUTDOORS else set())
