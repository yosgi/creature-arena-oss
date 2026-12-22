"""放生：把电脑箱（或队伍里）的伙伴送回原野，留在队伍里的每只伙伴各拿一点经验。

做法（为什么不直接从伙伴册里删）：
- 伙伴册的编号到处都在用：队伍、随行（slot）、挑战的出战名单（trial.slots / used）、第四章「初始伙伴 = 第 0 只」、
  存档、手记里的收服记录、路牌的「物种 x/y」。真删一只，后面所有编号都要跟着挪，旧存档、进行中的对战都会错位。
- 所以只在那一条上标 released: true。伙伴册还是原来那么长，编号不动；
  队伍、电脑箱、自动编队、推荐编队、「设为随行」、对战名单都只看没放生的（kept）。
  「收服过哪些物种」（路牌的物种进度、收服时的「新物种」判断）照旧按整本伙伴册算，放生不会抹掉。

规则（数值在 progression.json 的 release）：
- 不能放生：初始伙伴（第 0 只，第四章伙伴自愿战只认它）、已经放生的、结缘来的首领和传说（只看 bond）、
  队伍里最后一只（放生后队伍不能空）。对战中整条操作都不收。
  旧存档没有 bond：读档时（clean_release）每个收服过的首领 / 传说地点只给一只形态对得上的伙伴补上 bond
  （先看形态完全一致、再看收服区域、再看等级远近，最后才按收服先后，见 stamp_bonds），
  之后同一条进化线上野外抓的照样可以放生（评审 L2）。
- 一次最多 max_per_call 只；编号必须是整数、在册、不重复。客户端带上发出时看到的队伍，和现在不一样就整条丢掉。
- 重放安全：同一条再发一次，里面的伙伴已经放生了，整条不生效（不会重复发经验和金币）。
- 联机：每位训练家只动自己的伙伴册（i 是服务端认定的座位，不从客户端读）。
- 经验：每放生一只，队伍里每只拿 share × scaled_xp(放生那只的物种经验, 它的等级, 参考等级)，
  参考等级取这位训练家的等级上限（不低于放生那只的等级）。不按队友各自的等级算：放生一次就升级的话，
  一只一只放会和一次放多只拿得不一样；按上限算也保证不会比打赢它（按队友等级、跟队一半）更划算。
  同一次、短时间里连着放生的，第 k 只再乘 decay^(疲劳+k)，不低于 floor；疲劳每 recover_seconds 游戏秒恢复一层。
  每只放生的经验单独取整（至少 1 点）再相加；只受徽章上限约束，不做「一次最多升一级」。
  一次放多只时服务端先按经验从大到小排好再吃衰减（和客户端发来的顺序无关，评审 N2），
  所以一次放多只拿到的经验总是不少于同一时刻按任意顺序一只一只放（评审 L1）。进化门槛和打赢时一样（encounter.gain）。
- 金币：coins 目前是 0，放生只换队伍经验。碾压直投高阶伙伴时球的成本可能低于收益，所以不发金币（评审 L5）。
"""
import math

from growth import PROGRESSION, SPECIES, scaled_xp
from encounter import gain
from field_data import LINES, FORMS
from regions import NAMES, OUTDOORS, Z

RULES = PROGRESSION['release']
SHARE = RULES['share']
DECAY = RULES['decay']
FLOOR = RULES['floor']
RECOVER = RULES['recover_seconds']
MAX_IDS = RULES['max_per_call']
COINS = RULES['coins']
CONFIRM_LEVEL = RULES['confirm_level']
assert 0 < SHARE <= 1 and 0 < DECAY <= 1 and 0 <= FLOOR <= 1 and RECOVER > 0 and MAX_IDS >= 1
# 没有经验表的野外物种：和 encounter.reward 里 rank 0 的野生伙伴一样。
DEFAULT_BASE = 50
RULE = '放生时，留在队伍里的伙伴各拿一点经验。一次放得越多、放得越勤，每只给的越少；歇一会儿就恢复。'
# 读档时疲劳层数的上限：decay^64 早就到 floor 了，再大只是坏数据。
MAX_FATIGUE = 64
LOCKED = {'starter': '初始伙伴会一直陪着你，不能放生。', 'released': '已经放生了。',
          'legend': '传说的伙伴不能放生。', 'bond': '结缘的伙伴不能放生。'}


def worth(mon, cap):
    """放生 mon 时队友拿到的经验（还没乘连放的衰减）。参考等级是训练家的等级上限 cap，和队友自己的等级无关。"""
    base = SPECIES.get(mon.get('key'), (None, DEFAULT_BASE))[1]
    level = max(1, int(mon.get('level', 1)))
    return scaled_xp(base, level, max(level, cap))*SHARE


def amounts(values, fatigue):
    """按顺序给每只放生的伙伴乘上连放衰减，各自取整（至少 1 点）。"""
    return [max(1, int(v*k)) for v, k in zip(values, multipliers(fatigue, len(values)))]


def multipliers(fatigue, count):
    """连着放生的衰减：第 k 只乘 decay^(疲劳+k)，不低于 floor。"""
    return [max(FLOOR, DECAY**(fatigue+k)) for k in range(count)]


def farewell(mon):
    """「○○ 回到了 XX 的原野。」"""
    area = mon.get('area')
    place = NAMES[area] + '的原野' if type(area) is int and 0 <= area < OUTDOORS else '原野'
    return ('异色 · ' if mon.get('shiny') else '') + FORMS.get(mon.get('form'), '伙伴') + ' 回到了 ' + place + '。'


_HEADS = None
# 已经撤掉、但旧存档里还有人在那里结缘的地点：枫叶林的树洞（岩爪獾）。
RETIRED = {'hollow': dict(kind='boss', form='cragbadger', level=10, z=Z('maple_wood'))}


def bond_spots():
    """可成为结缘伙伴的首领、精英和传说：{地点: (kind, 形态)}。SPOTS 在 journey 里各章节追加完才齐，所以第一次用时再取。"""
    global _HEADS
    if _HEADS is None:
        from journey import SPOTS
        from lake_story import LAPRAS
        _HEADS = {k: (s['kind'], s['form']) for k, s in SPOTS.items()
                  if s.get('kind') in ('legend', 'boss', 'elite') and s.get('form')}
        _HEADS[LAPRAS] = ('boss','lapras')
        _HEADS.update((k, (s['kind'], s['form'])) for k, s in RETIRED.items())
        _HEADS['bay_carp'] = ('boss','magikarp')   # 沉船湾最小的那只小鲤鱼王（bay_story.CARP）
    return _HEADS


class Release:
    """混入 journey.Expedition：放生的服务端规则。"""

    def init_release(self):
        # 每人一份连放疲劳：[层数, 记下层数时的 self.now]。
        self.release_fatigue = [[0, 0], [0, 0]]
        # 每人最近一次「先看看能拿多少经验」的报价，确认框用。
        self.quotes = [None, None]

    def clean_release(self):
        """读档：疲劳坏数据归零、夹到合理范围；放生标记只认 True；初始伙伴不可能是放生了的；
        bond 只认 SPOTS 里的首领 / 传说地点；旧存档按收服记录补 bond。"""
        raw = getattr(self, 'release_fatigue', None)
        now = self.now if type(self.now) in (int, float) and math.isfinite(self.now) else 0
        out = []
        for row in (raw if isinstance(raw, list) else [])[:2]:
            ok = isinstance(row, list) and len(row) == 2 and \
                all(type(x) in (int, float) and math.isfinite(x) and x >= 0 for x in row)
            # 记下的时刻不能在「现在」之后（否则疲劳永远不恢复）；层数封顶（评审 L4）。
            out.append([min(row[0], MAX_FATIGUE), min(row[1], now)] if ok else [0, 0])
        self.release_fatigue = out + [[0, 0] for _ in range(2-len(out))]
        self.quotes = [None, None]
        heads = bond_spots()
        for book in self.books:
            for n, m in enumerate(book):
                if 'released' in m and (m['released'] is not True or n == 0):
                    m.pop('released')
                # 坏的 bond（不是字符串、不是首领 / 传说地点）会让每次广播出错，直接去掉（评审 L3）。
                if 'bond' in m and not (type(m['bond']) is str and m['bond'] in heads):
                    m.pop('bond')
        for i in range(min(len(self.books), len(self.seen))):
            self.stamp_bonds(i)

    def stamp_bonds(self, i):
        """旧存档补 bond：收服过的首领 / 传说地点，如果伙伴册里还没有谁带着它的 bond，就从候选里挑一只补上。
        候选：没放生的、不是初始伙伴、还没有 bond、形态是首领形态或更后面的进化形态。每个地点最多一只。
        挑哪只（评审 N1，旧版只按伙伴册顺序，结缘前在野外抓的同种会抢走 bond）：
          1. 形态和首领一模一样的优先（结缘后还没进化的那只）；
          2. 再看收服区域：记了 area、而且等于地点所在区域的优先；
          3. 再看等级：离地点等级（spot_level）最近的优先；
          4. 最后才按伙伴册顺序（先收服的优先）。"""
        from journey import SPOTS
        from lake_story import LAPRAS, SHORE
        book = self.books[i]
        seen = self.seen[i] if isinstance(self.seen[i], dict) else {}
        taken = {m.get('bond') for m in book}
        for k, (kind, form) in bond_spots().items():
            if 'caught:'+k not in seen or k in taken:
                continue
            spot = SPOTS[SHORE] if k == LAPRAS else RETIRED.get(k) or SPOTS[k]
            try:
                level = 7 if k == LAPRAS else self.spot_level(i, spot)
            except Exception:
                level = spot.get('level', 1)
            ranked = []
            for n, m in enumerate(book):
                if n == 0 or m.get('released') or m.get('bond'):
                    continue
                line = LINES.get(m.get('key'), [m.get('form')])
                if not (form in line and m.get('form') in line and line.index(m['form']) >= line.index(form)):
                    continue
                area = m.get('area')
                lv = m.get('level')
                gap = abs(lv-level) if type(lv) in (int, float) and math.isfinite(lv) else math.inf
                ranked.append(((m.get('form') != form, not (type(area) is int and area == spot.get('wild', spot.get('z'))), gap, n), n))
            if ranked:
                book[min(ranked)[1]]['bond'] = k
                taken.add(k)

    def kept(self, i):
        """还在身边（没放生）的伙伴编号，按伙伴册顺序。"""
        return [n for n, m in enumerate(self.books[i]) if not m.get('released')]

    def fatigue(self, i):
        stacks, at = self.release_fatigue[i]
        return max(0.0, stacks - max(0, self.now-at)/RECOVER)

    def bonded(self, i, n):
        """结缘来的伙伴只看 bond（旧存档读档时已经补好，见 stamp_bonds）。"""
        bond = self.books[i][n].get('bond')
        if type(bond) is not str or bond not in bond_spots():
            return ''
        return 'legend' if bond_spots()[bond][0] == 'legend' else 'bond'

    def lock_reason(self, i, n):
        """这一只为什么不能放生（空字符串 = 可以）。不含「队伍最后一只」「对战中」这种看整条操作的规则。"""
        if n == 0:
            return LOCKED['starter']
        if self.books[i][n].get('released'):
            return LOCKED['released']
        kind = self.bonded(i, n)
        return LOCKED[kind] if kind else ''

    def release_busy(self, i):
        if self.fights[i] or self.players[i].get('battling'):
            return '对战中不能放生。'
        if self.results[i]:
            return '先看完结算。'
        # 钓线还在（等咬钩或拉线中）：放生会弹结算卡，下一个 tick 就把线悄悄收掉、香饵白扔（评审 E6）。
        if self.life.lines[i]:
            return '先收线。'
        return ''

    def release_plan(self, i, ids):
        """算出放生 ids 以后的结果，不改任何状态。返回 (留下的队伍, [(编号, 之前, 之后)], 金币, 之后的疲劳层数)。"""
        book = self.books[i]
        team = [n for n in self.party[i] if n not in ids]
        cap = self.level_cap(i)
        fatigue = self.fatigue(i)
        # 衰减按经验从大到小吃（评审 N2）：结果和客户端发来的编号顺序无关，而且衰减系数递减，
        # 大的先乘大系数，一次放多只拿到的总是不少于按任意顺序一只一只放。参考等级是上限，所以每个队友拿到的点数一样。
        values = sorted((worth(book[c], cap) for c in ids), reverse=True)
        amount = sum(amounts(values, fatigue))
        changes = []
        for n in team:
            before = book[n]
            changes.append((n, before, gain(before, amount, LINES[before['key']], cap, one_level=False)))
        return team, changes, COINS*len(ids), fatigue+len(ids)

    def release_rows(self, team, changes):
        from journey import growth_row
        lead = team[0]
        rows = [dict(growth_row(n, b, a, False, n == lead), release=True) for n, b, a in changes]
        return rows

    def release(self, i, v):
        """team 操作 ['release', [编号…], (发出时看到的队伍)]：放生。
        ['quote', [编号…], 队伍, 编号 nonce]：只算一下会拿多少经验，结果放在手记数据的 quote 里给确认框用，不改任何东西。
        报价带回客户端发来的 nonce，确认框只认自己这一次的报价；参数不对、队伍变了也回一份带 error 的报价，
        确认框不会一直停在「正在估算」（评审 L6）。"""
        op = v[0]
        quote = op == 'quote'
        nonce = None
        if quote and len(v) == 4:
            nonce = v[3]
            if type(nonce) is not int or not 0 <= nonce < 2**31:
                return
            v = v[:3]
        ids = v[1] if len(v) > 1 else None

        def refuse(reason):
            if quote:
                # 只回显校验得过的编号（整数、在伙伴册范围内、不超过上限）：客户端发来的原样回显会把 NaN、
                # 超大整数之类带进这个座位以后的每一次广播，浏览器的 JSON.parse 直接报错（评审 E2）。
                book = self.books[i]
                safe = isinstance(ids, list) and len(ids) <= MAX_IDS and all(type(n) is int and 0 <= n < len(book) for n in ids)
                self.quotes[i] = dict(ids=list(ids) if safe else None, nonce=nonce, error=reason)

        if len(v) not in (2, 3):
            return refuse('选择无效，请重新选择。')
        if not isinstance(ids, list) or not 1 <= len(ids) <= MAX_IDS:
            return refuse('一次最多放生 %d 只。' % MAX_IDS if isinstance(ids, list) and ids else '选择无效，请重新选择。')
        book = self.books[i]
        if not all(type(n) is int and 0 <= n < len(book) for n in ids) or len(set(ids)) != len(ids):
            return refuse('选择无效，请重新选择。')
        if len(v) == 3 and v[2] != self.party[i]:
            return refuse('队伍刚刚变了，请重新选择。')
        # 已经放生的又来一次：多半是重发 / 连点。整条不生效，也不提示（报价照常写明原因）。
        if any(book[n].get('released') for n in ids):
            return refuse(LOCKED['released'])
        reason = self.release_busy(i)
        for n in ids:
            if reason:
                break
            why = self.lock_reason(i, n)
            if why:
                reason = FORMS[book[n]['form']] + '：' + why
        if not reason and not [n for n in self.party[i] if n not in ids]:
            reason = '队伍里至少要留一只伙伴。'
        if reason:
            if quote:
                return refuse(reason)
            return self.notice(i, reason)
        team, changes, coins, after = self.release_plan(i, ids)
        rows = self.release_rows(team, changes)
        if quote:
            cap = self.level_cap(i)
            from journey import cap_hint
            self.quotes[i] = dict(ids=ids, nonce=nonce, growth=rows, coins=coins, capHint=cap_hint(rows, cap),
                                  fatigue=round(self.fatigue(i), 2))
            return
        # ---- 真的放生 ----
        lines = []
        for n in ids:
            book[n] = dict(book[n], released=True)
            lines.append(farewell(book[n]))
        self.party[i][:] = team
        self.sync_lead(i)
        for n, before, after_mon in changes:
            self.settle_growth(i, n, before, after_mon)
        self.life.coins[i] += coins
        self.release_fatigue[i] = [round(after, 4), self.now]
        self.stats[i]['released'] = self.stats[i].get('released', 0) + len(ids)
        for line in lines:
            self.record(i, line)
        self.quotes[i] = None
        self.want_save = True
        self.changes[i] += 1
        first = book[ids[0]]
        self.results[i] = dict(kind='wildResult', result='release', key=first['form'],
                               trial='放生 · ' + (FORMS[first['form']] if len(ids) == 1 else '%d 只伙伴' % len(ids)),
                               farewell=lines, coins=coins,
                               released=[dict(slot=n, form=book[n]['form'], level=book[n]['level'],
                                              shiny=bool(book[n].get('shiny'))) for n in ids],
                               **self.growth_result(i, rows, RULE))

    def release_view(self, i):
        """手记数据里和放生有关的：每只不能放生的原因、最近一次报价、确认规则。"""
        locked = {}
        for n in self.kept(i):
            why = self.lock_reason(i, n)
            if why:
                locked[str(n)] = why
        return dict(locked=locked, quote=self.quotes[i],
                    releaseRules=dict(max=MAX_IDS, confirmLevel=CONFIRM_LEVEL))
