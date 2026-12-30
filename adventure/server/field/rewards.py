"""What a battle gives: experience for the team, level caps and the lines under a result."""
import secrets

from battle.encounter import capped, curve, gain, reward
from battle.trials import active_slots
from creatures.field_data import FORMS, LINES
from creatures.growth import BENCH_SHARE, CHAMPION_CAP
from i18n import say

SHARE_WORD = {0.5: '一半'}


def share_rule():
    """The rule printed under the battle result."""
    if not BENCH_SHARE:
        return '只有上场的伙伴拿经验，没上场的不加。'
    part = SHARE_WORD.get(BENCH_SHARE, '%d%%'%round(BENCH_SHARE*100))
    return say('上场的伙伴拿全额经验，队伍里没上场的拿{part}「跟队经验」。', part=part)




NO_XP = {'loss': '没有打赢，这场不加经验。', 'draw': '平手，这场不加经验。', 'error': '连接中断，这场不算，金币没扣。',
         'repelled': '水君自己退走了，没有分出胜负，这场不加经验。',
         'duel': '劲敌对战是切磋，不加经验。', 'rematch': '先赢下原道馆，这场复赛才算数，不加经验。'}
# Result rule for the battle that only the starter fights (chapter four).
STARTER_ONLY_RULE = '这一战只有初始伙伴上场，经验只给它。'


def growth_row(n, before, after, fought, lead):
    """What one battle did to a partner. bar = [exp, level start, level need] before and after;
    the client draws the experience bar from it.
    """
    def mark(m):
        return [m.get('xp', 0), m.get('floor', m.get('xp', 0)), m.get('next')]
    return dict(slot=n, key=after.get('key'), old=before['form'], form=after['form'],
                prior=before['level'], level=after['level'], gained=after['xp']-before['xp'],
                fought=fought, lead=lead, levelled=after['level'] > before['level'],
                evolved=after['form'] != before['form'], capped=after.get('next') is None,
                shiny=bool(after.get('shiny')), bar=mark(before)+mark(after))


def cap_hint(rows, cap):
    """A note shown when a partner is held back by the level cap."""
    if not any(r['capped'] for r in rows):
        return ''
    if cap >= CHAMPION_CAP:
        return say('已到最高等级 Lv.{cap}。', cap=cap)
    return say('已到等级上限 Lv.{cap}：再拿一枚徽章（或通过四天王）才能继续升级。', cap=cap)


def result_id():
    """Result id. The client plays each evolution ceremony once per id, even after a reconnect. It
    never touches the random stream used by battles.
    """
    return secrets.token_hex(6)


class Rewards:
    """Mixed into Expedition."""

    def grow_team(self, i, used, target, lead=None, bench=True):
        """Give the team its experience after a win. Partners that fought (used) get all of it;
        the rest of the team gets BENCH_SHARE.
        lead defaults to the partner that walks along; the starter-only battle passes the starter,
        which may not be in the team.
        Return (teammates, growth): teammates is the old format with the other fighters only,
        growth lists every partner with the lead first.
        """
        rows = []
        growth = []
        lead = self.players[i]['slot'] if lead is None else lead
        party = self.party[i]
        for n in sorted(set(party)|set(used),
                        key=lambda n: (n != lead, n not in party,
                                       party.index(n) if n in party else n)):
            fought = n in used
            if not fought and not bench:
                continue
            before = self.books[i][n]
            after = self.grow(i, n, target, 1 if fought else BENCH_SHARE)
            growth.append(growth_row(n, before, after, fought, n == lead))
            if fought and n != lead:
                rows.append(dict(form=after['form'], old=before['form'], level=after['level'],
                                 prior=before['level'], gained=after['xp']-before['xp']))
        return rows, growth

    def growth_result(self, i, growth, rule):
        """Growth fields of a battle result. Without a win `growth` is empty and `rule` explains
        why.
        """
        cap = self.level_cap(i)
        return dict(id=result_id(), growth=growth, rule=rule, cap=cap,
                    capHint=cap_hint(growth, cap))

    def mate_keeps_pace(self):
        """In solo play the AI companion grows with the player: the partners she sends out are at
        least your team's average level minus one, and evolve when due, or she would make
        cooperative battles harder.
        """
        if not self.solo or not self.books[0] or not self.books[1] or self.ch3_rival_away():
            return
        mine = [self.books[0][n]['level'] for n in active_slots(self, 0)]
        level = min(self.level_cap(0), sum(mine)//len(mine)-1)
        for n in active_slots(self, 1):
            before = self.books[1][n]
            if before['level'] >= level:
                continue
            need = curve(before['key'])[level-1]-before['xp']
            self.settle_growth(1, n, before,
                               gain(before, need, LINES[before['key']], self.level_cap(0),
                                    one_level=False))

    def mate_top(self):
        """The solo companion is never ahead of the player's strongest fighter."""
        return max(self.books[0][n]['level'] for n in active_slots(self, 0))

    def grow(self, i, n, target, share=1):
        if share <= 0:
            return self.books[i][n]
        before, cap = self.books[i][n], self.level_cap(i)
        top = min(cap, self.mate_top()) if self.solo and i else cap
        after = capped(reward(before, target, LINES[before['key']], top, share), cap)
        return self.settle_growth(i, n, before, after)

    def settle_growth(self, i, n, before, after):
        """Store a partner after it grew. The follower's form changes with it and an evolution
        goes into the journal. Shared by battle wins and release.py.
        """
        self.books[i][n] = after
        if self.players[i]['slot'] == n:
            self.players[i]['lead'] = after['form']
        if before['form'] != after['form']:
            line = say('{mon}进化成了{mon2}！', mon=FORMS[before['form']], mon2=FORMS[after['form']])
            self.seen[i].setdefault('evolution', line)
            self.record(i, line)
            if self.solo and i:
                self.mate_grew(before['form'], after['form'])
        return after
