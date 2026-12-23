"""灯塔下的电龙：和它的合照、灯塔里的旧照片，还有它的招呼和摸摸头。

乔叔给两位主角和电龙拍一张合照，收进手记；灯塔里还摆着主人和小咩利羊的旧照片。

以后的章节要用这张合照：
- 拍过没有：flags[PHOTO_FLAG]（全队共用，存在 flags 里）；
- 照片内容：dragon_photo()，没拍过是 None。两人的样子定格在拍照那一刻，之后换衣服不会变。
"""
from math import dist

from world.regions import OUTDOORS, TOWN, center

PHOTO_FLAG = 'tide_photo'
# 沉船底舱捡到的那张旧照（bay_story.PHOTO；这里不导入，免得绕圈）。
BAY_PHOTO = 'bay_photo'
LEAD, PRINT, OLD = 'dragon_photo', 'dragon_print', 'old_photo'
# 只有面板、不占地图格子的两段；OLD 是灯塔里的真实地点（journey.SPOTS）。
PHOTO_PANELS = {LEAD, PRINT}
DRAGON_SPOTS = {'lamplight', OLD}
NOTE = '乔叔在灯塔下给我们和电龙拍了一张合照。'
# 好友在这个距离以内（像素）、手上没事时，一起看刚拍好的照片。
NEARBY = 200
# 电龙的动作和各自的时长（秒，和 web/dragon.js 一致）；走多近算见到、走多远算离开；两次招呼至少隔多久。
GREET, WELCOME, PET = 'greet', 'welcome', 'pet'
ACT_TIME = {GREET: 1.8, WELCOME: 2.8, PET: 2.8}
GREET_NEAR, GREET_FAR, GREET_REST = 110, 240, 60

LEAD_FED = (
    ('乔叔', '它肯吃东西了！都别动，我上楼拿相机。'),
    ('A', '要拍照吗？'),
    ('B', '一起拍吧。电龙也来！'),
    ('旁白', '电龙看了看你们，挪了两步，挤到中间坐下。'),
    ('乔叔', '再靠近一点，灯塔也要拍进去。好，看这边！'),
)
LEAD_KEPT = (
    ('乔叔', '它肯让你们陪着坐，可不容易。等着，我上楼拿相机。'),
    ('B', '我们和电龙一起拍一张吧。'),
    ('旁白', '电龙还望着海面。过了一会儿，它往你们这边挪了挪，转过头来。'),
    ('乔叔', '对，就这样。看这边！'),
)
PRINT_LINES = (
    ('旁白', '咔嚓。'),
    ('B', '你怎么没看镜头呀？'),
    ('A', '是它的尾巴太亮了。'),
    ('乔叔', '这张你们带走。我再洗一张摆在灯塔里，跟那张旧照片放在一块儿。'),
    ('A', '等找到它的主人，就拿这张给他看。'),
)
OLD_LINES = (
    ('旁白', '小桌上立着一张旧照片，边角都磨白了。一个人站在灯塔下，背对着镜头，怀里抱着一只小小的咩利羊。'),
    ('旁白', '相框背面写着一行铅笔字：「今天它肯跟我回家了。」'),
)
OLD_LINK = (
    ('旁白', '旁边摆着你们和电龙的合照，相框还是新的。'),
    ('B', '你看这只咩利羊，尾巴尖上也亮着一点光。'),
    ('A', '是电龙小时候。那这个人，就是它在等的人。'),
    ('B', '只拍到了背影……没关系，电龙认得他。'),
)


def clean_photo(raw):
    """存档里的照片：两人各一份样子。坏数据返回 None。"""
    looks = raw.get('looks') if isinstance(raw, dict) else None
    if not isinstance(looks, list) or len(looks) != 2:
        return None
    out = []
    for p in looks:
        if not isinstance(p, dict) or type(p.get('look')) is not int or not 0 <= p['look'] <= 7:
            return None
        worn = p.get('accessories')
        out.append(dict(look=p['look'], outfit=p['outfit'] if isinstance(p.get('outfit'), str) else '',
                        accessories={k: v for k, v in (worn if isinstance(worn, dict) else {}).items()
                                     if isinstance(k, str) and isinstance(v, str)}))
    return dict(looks=out, fed=raw.get('fed') is True)


class DragonPhoto:
    def dragon_photo(self):
        return self.tide_story.get('photo') if PHOTO_FLAG in self.flags else None

    def load_dragon_photo(self, value):
        """照片和 flag 要么都在，要么都不在：缺一样就当没拍过，下次去看电龙还能拍。"""
        photo = clean_photo(value.get('photo')) if PHOTO_FLAG in self.flags else None
        self.tide_story['photo'] = photo
        if photo is None:
            self.flags.pop(PHOTO_FLAG, None)

    def near_dragon(self, i, reach):
        from field.journey import SPOTS
        p, s = self.players[i], SPOTS['lamplight']
        return p['region'] == TOWN and dist(p['pos'], center(s['x'], s['y'])) <= reach

    def dragon_greeting(self):
        """再回来看它时的招呼，跟着旅途变。只说「你」：另一位不一定在旁边。"""
        from stories.lake import NET
        from stories.ranch import FRAUD
        if any(row.get('maple') == '胜利' for row in self.seen[:1 if self.solo else 2]):
            return '电龙的尾巴亮了两下。它往你身后看了一会儿，没有别人，就把头靠了过来。'
        if NET in self.flags:
            return '电龙的尾巴亮了两下。它绕着你闻了一圈，好像在看有没有受伤。'
        if FRAUD in self.flags:
            return '电龙的尾巴亮了两下。它闻到你身上的羊毛味，学咩利羊叫了一声。'
        return '电龙认出了你，尾巴上的灯亮了两下。'

    def photo_panel(self, i, key):
        """返回 (标题, 正文, 按钮, 要展示的照片)。"""
        if key == LEAD:
            lines = LEAD_FED if 'give' in self.tide_story['choice'] else LEAD_KEPT
            return '灯塔下的合照', self.tide_lines(lines), [['shoot', '看镜头！']], None
        if key == PRINT:
            return '灯塔下的合照', self.tide_lines(PRINT_LINES), [['continue', '收进手记']], 'new'
        lines = OLD_LINES + (OLD_LINK if self.dragon_photo() else ())
        return '灯塔里的旧照片', self.tide_lines(lines), [['continue', '放回原处']], 'old'

    def photo_resolve(self, i, key, cmd):
        if key == LEAD and cmd == 'shoot' and self.near_dragon(i, NEARBY):
            self.take_photo(i)
        elif key == OLD and self.dragon_photo():
            self.seen[i][OLD] = 'done'

    def offer_photo(self, i):
        """看完面包那段就拍。走开了、或已经拍过，就不打扰；以后去看电龙还能拍。"""
        if PHOTO_FLAG not in self.flags and self.near_dragon(i, NEARBY):
            self.tide_open(i, LEAD)

    def take_photo(self, i):
        if PHOTO_FLAG not in self.flags:
            self.flags[PHOTO_FLAG] = NOTE
            self.tide_story['photo'] = clean_photo(dict(
                looks=[dict(look=p.get('look', n), outfit=p.get('outfit'), accessories=p.get('accessories'))
                       for n, p in enumerate(self.players[:2])],
                fed='give' in self.tide_story['choice']))
            for seat in ([0] if self.solo else [0, 1]):
                self.record(seat, NOTE)
            if BAY_PHOTO in self.flags:
                self.bay_keep_photo()       # 先捡到底舱的旧照、后拍合照：补上「夹在同一页」
            self.want_save = True
            j = 1-i
            if not self.solo:
                waiting = self.panel[j] and self.panel[j][0] == LEAD
                if self.near_dragon(j, NEARBY) and (waiting or not self.busy(j)):
                    self.tide_open(j, PRINT)
                else:
                    if waiting:
                        self.panel[j] = None
                        self.changes[j] += 1
                    self.notice(j, '乔叔拍了一张灯塔下的合照 · 收进手记')
        self.tide_open(i, PRINT)

    # ---- 打招呼和摸摸头 ----
    # 走近时甩甩尾巴、亮一下灯（GREET）；拍过合照后，从别处回镇上再见到，会高兴得跳起来（WELCOME）。
    # 只有动作，不存档；客户端按 dragon_moment 给的种类和时刻画（web/dragon.js）。
    def init_dragon(self):
        self.dragon_act = None              # {'kind', 'at'}
        self.dragon_armed = [True, True]    # 走远过，下次走近才算
        self.dragon_away = [False, False]   # 拍照以后离开过潮汐镇
        self.dragon_rest = 0                # 这之前不再打一般的招呼

    def dragon_play(self, kind):
        self.dragon_act = dict(kind=kind, at=self.now)
        self.dragon_rest = self.now+GREET_REST

    def dragon_moment(self):
        act = self.dragon_act
        return dict(kind=act['kind'], at=round(act['at'], 2), age=round(self.now-act['at'], 2)) if act else None

    def tick_dragon(self):
        act = self.dragon_act
        if act and self.now-act['at'] >= ACT_TIME[act['kind']]:
            self.dragon_act = act = None
        # 还没送面包、也没陪它坐过：它只望着海，不理人。
        if not self.tide_story['active'] or not any(self.tide_story['choice']):
            return
        seats = [0] if self.solo else [0, 1]
        # 旁边有人正在看剧情：不打招呼，正打着的也停下。
        talking = any(self.panel[i] and self.near_dragon(i, GREET_FAR) for i in seats)
        if talking and act and act['kind'] != PET:
            self.dragon_act = act = None
        for i in seats:
            if self.players[i]['region'] < OUTDOORS and self.players[i]['region'] != TOWN:
                self.dragon_away[i] = True
            if not self.near_dragon(i, GREET_FAR):
                self.dragon_armed[i] = True
            elif self.dragon_armed[i] and self.near_dragon(i, GREET_NEAR) and not talking \
                    and not self.busy(i, include_walk=False):
                self.dragon_armed[i] = False
                welcome = bool(self.dragon_photo()) and self.dragon_away[i]
                self.dragon_away[i] = False
                if not self.dragon_act and (welcome or self.now >= self.dragon_rest):
                    self.dragon_play(WELCOME if welcome else GREET)

    def pet_dragon(self, i):
        self.dragon_play(PET)
        self.notice(i, '电龙闭上眼睛，尾巴一下一下轻轻拍着地。' if self.dragon_photo() else
                    '电龙眯起眼睛，把头往你手心里蹭了蹭。')
