"""放生：把电脑箱（或队伍里）的伙伴送回原野，留在队伍里的每只伙伴各拿一点经验。

做法（为什么不直接从伙伴册里删）：
- 伙伴册的编号到处都在用：队伍、随行（slot）、挑战的出战名单（trial.slots / used）、第四章「初始伙伴 = 第 0 只」、
  存档、手记里的收服记录、路牌的「物种 x/y」。真删一只，后面所有编号都要跟着挪，旧存档、进行中的对战都会错位。
- 所以只在那一条上标 released: true。伙伴册还是原来那么长，编号不动；
  队伍、电脑箱、自动编队、推荐编队、「设为随行」、对战名单都只看没放生的（kept）。
  「收服过哪些物种」（路牌的物种进度、收服时的「新物种」判断）照旧按整本伙伴册算，放生不会抹掉。

规则（数值在 progression.json 的 release）：
- 不能放生：初始伙伴（第 0 只，第四章伙伴自愿战只认它）、已经放生的、结缘来的首领和传说（bond，或形态是传说）、
  队伍里最后一只（放生后队伍不能空）。对战中整条操作都不收。
- 一次最多 max_per_call 只；编号必须是整数、在册、不重复。客户端带上发出时看到的队伍，和现在不一样就整条丢掉。
- 重放安全：同一条再发一次，里面的伙伴已经放生了，整条不生效（不会重复发经验和金币）。
- 联机：每位训练家只动自己的伙伴册（i 是服务端认定的座位，不从客户端读）。
- 经验：每放生一只，队伍里每只拿 share × 打赢它时的全额经验（scaled_xp，按放生那只的物种和等级）；
  同一次、短时间里连着放生的，第 k 只再乘 decay^(疲劳+k)，不低于 floor；疲劳每 recover_seconds 游戏秒恢复一层。
  一次操作每只最多升一级，受徽章上限约束，进化门槛和打赢时一样（encounter.gain）。
- 每放生一只给 coins 金币，比一个精灵球便宜：抓了放不赚钱，也比不上直接打。
"""
from growth import PROGRESSION, SPECIES, scaled_xp
from encounter import gain
from field_data import LINES, FORMS
from regions import NAMES, OUTDOORS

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
LOCKED = {'starter': '初始伙伴会一直陪着你，不能放生。', 'released': '已经放生了。',
          'legend': '传说的伙伴不能放生。', 'bond': '结缘的伙伴不能放生。'}


def worth(mon, level):
    """放生 mon 时，一只 level 级的队友拿到的经验（还没乘连放的衰减）。"""
    base = SPECIES.get(mon.get('key'), (None, DEFAULT_BASE))[1]
    return scaled_xp(base, max(1, int(mon.get('level', 1))), level)*SHARE


def multipliers(fatigue, count):
    """连着放生的衰减：第 k 只乘 decay^(疲劳+k)，不低于 floor。"""
    return [max(FLOOR, DECAY**(fatigue+k)) for k in range(count)]


def farewell(mon):
    """「○○ 回到了 XX 的原野。」"""
    area = mon.get('area')
    place = NAMES[area] + '的原野' if type(area) is int and 0 <= area < OUTDOORS else '原野'
    return ('异色 · ' if mon.get('shiny') else '') + FORMS.get(mon.get('form'), '伙伴') + ' 回到了 ' + place + '。'


_HEADS = None


def bond_spots():
    """能「邀请同行」的首领和传说：{地点: (kind, 形态)}。SPOTS 在 journey 里各章节追加完才齐，所以第一次用时再取。"""
    global _HEADS
    if _HEADS is None:
        from journey import SPOTS
        _HEADS = {k: (s['kind'], s['form']) for k, s in SPOTS.items()
                  if s.get('kind') in ('legend', 'boss') and s.get('form')}
    return _HEADS


class Release:
    """混入 journey.Expedition：放生的服务端规则。"""

    def init_release(self):
        # 每人一份连放疲劳：[层数, 记下层数时的 self.now]。
        self.release_fatigue = [[0, 0], [0, 0]]
        # 每人最近一次「先看看能拿多少经验」的报价，确认框用。
        self.quotes = [None, None]

    def clean_release(self):
        """读档：疲劳坏数据归零；放生标记只认 True；初始伙伴不可能是放生了的。"""
        raw = getattr(self, 'release_fatigue', None)
        out = []
        for row in (raw if isinstance(raw, list) else [])[:2]:
            ok = isinstance(row, list) and len(row) == 2 and all(type(x) in (int, float) and x >= 0 for x in row)
            out.append(list(row) if ok else [0, 0])
        self.release_fatigue = out + [[0, 0] for _ in range(2-len(out))]
        self.quotes = [None, None]
        for book in self.books:
            for n, m in enumerate(book):
                if 'released' in m and (m['released'] is not True or n == 0):
                    m.pop('released')

    def kept(self, i):
        """还在身边（没放生）的伙伴编号，按伙伴册顺序。"""
        return [n for n, m in enumerate(self.books[i]) if not m.get('released')]

    def fatigue(self, i):
        stacks, at = self.release_fatigue[i]
        return max(0.0, stacks - max(0, self.now-at)/RECOVER)

    def bonded(self, i, n):
        """结缘来的伙伴：新存档有 bond；旧存档按「收服过这个首领 / 传说，形态在它那条进化线上不早于首领」认。"""
        m = self.books[i][n]
        heads = bond_spots()
        if m.get('bond'):
            return 'legend' if heads.get(m['bond'], ('', ''))[0] == 'legend' else 'bond'
        line = LINES.get(m.get('key'), [m.get('form')])
        for k, (kind, form) in heads.items():
            if kind == 'legend' and m.get('form') == form:
                return 'legend'
            if 'caught:'+k in self.seen[i] and form in line and m.get('form') in line \
                    and line.index(m['form']) >= line.index(form):
                return 'legend' if kind == 'legend' else 'bond'
        return ''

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
        return ''

    def release_plan(self, i, ids):
        """算出放生 ids 以后的结果，不改任何状态。返回 (留下的队伍, [(编号, 之前, 之后)], 金币, 之后的疲劳层数)。"""
        book = self.books[i]
        team = [n for n in self.party[i] if n not in ids]
        cap = self.level_cap(i)
        fatigue = self.fatigue(i)
        changes = []
        for n in team:
            before = book[n]
            # 给这只队友最多的放在前面，吃到衰减最少的那一档。
            values = sorted((worth(book[c], before['level']) for c in ids), reverse=True)
            total = sum(v*k for v, k in zip(values, multipliers(fatigue, len(ids))))
            amount = max(1, int(total)) if total > 0 else 0
            changes.append((n, before, gain(before, amount, LINES[before['key']], cap)))
        return team, changes, COINS*len(ids), fatigue+len(ids)

    def release_rows(self, team, changes):
        from journey import growth_row
        lead = team[0]
        rows = [dict(growth_row(n, b, a, False, n == lead), release=True) for n, b, a in changes]
        return rows

    def release(self, i, v):
        """team 操作 ['release', [编号…], (发出时看到的队伍)]：放生。
        ['quote', [编号…]]：只算一下会拿多少经验，结果放在手记数据的 quote 里给确认框用，不改任何东西。"""
        op = v[0]
        if len(v) not in (2, 3):
            return
        ids = v[1]
        if not isinstance(ids, list) or not 1 <= len(ids) <= MAX_IDS:
            return
        book = self.books[i]
        if not all(type(n) is int and 0 <= n < len(book) for n in ids) or len(set(ids)) != len(ids):
            return
        if len(v) == 3 and v[2] != self.party[i]:
            return
        quote = op == 'quote'
        # 已经放生的又来一次：多半是重发 / 连点。整条不生效，也不提示（报价照常写明原因）。
        if any(book[n].get('released') for n in ids):
            if quote:
                self.quotes[i] = dict(ids=ids, error=LOCKED['released'])
            return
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
                self.quotes[i] = dict(ids=ids, error=reason)
                return
            return self.notice(i, reason)
        team, changes, coins, after = self.release_plan(i, ids)
        rows = self.release_rows(team, changes)
        if quote:
            cap = self.level_cap(i)
            from journey import cap_hint
            self.quotes[i] = dict(ids=ids, growth=rows, coins=coins, capHint=cap_hint(rows, cap),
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
