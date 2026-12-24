"""Release partners back into the wild in exchange for team experience.

A released partner is only marked `released: true` and never deleted: indexes into the book are
used by the team, the follower, running trials, the starter rule (index 0), saves and the journal,
and all of them would shift. Teams, the box and suggestions look at the partners that are left
(kept); species counts still use the whole book.

Rules (values in `release` of progression.json):
- The starter, partners already released, bonded bosses and legends (`bond`) and the last one in
the team cannot be released, and nothing can during a battle.
- A request holds at most max_per_call distinct valid indexes. It is dropped when the team changed
since the client sent it, or when any of its partners is already gone, so a resend never pays
twice.
- Each release gives every team member share * scaled_xp(species exp, its level, reference level).
The reference is the trainer's level cap, not the teammate's level, so that one by one and all at
once pay alike and a release never beats winning the battle.
- Releases in a row are worth less: the k-th is multiplied by decay^(fatigue+k), not below floor,
and one step of fatigue wears off every recover_seconds of game time. A batch is sorted from most
to least experience first, so it never pays less than any order one by one.
- Each amount is rounded on its own (at least 1). Only the badge cap limits it, not the
one-level-per-battle rule.
- coins is 0, because a direct throw at a high-tier partner can cost less than it would pay.

Old saves have no `bond`: clean_release gives it to one matching partner per boss or legend that
was befriended (stamp_bonds).
"""
import math

from battle.encounter import gain
from creatures.field_data import LINES, FORMS
from creatures.growth import PROGRESSION, SPECIES, scaled_xp
from field.rewards import cap_hint, growth_row
from i18n import say
from world.places import SPOTS
from world.regions import NAMES, OUTDOORS, Z

RULES = PROGRESSION['release']
SHARE = RULES['share']
DECAY = RULES['decay']
FLOOR = RULES['floor']
RECOVER = RULES['recover_seconds']
MAX_IDS = RULES['max_per_call']
COINS = RULES['coins']
CONFIRM_LEVEL = RULES['confirm_level']
assert 0 < SHARE <= 1 and 0 < DECAY <= 1 and 0 <= FLOOR <= 1 and RECOVER > 0 and MAX_IDS >= 1
# Wild species without an experience entry count like a rank 0 partner in encounter.reward.
DEFAULT_BASE = 50
# Up to this many releases get one journal line each.
LOG_EACH = 3
# Upper bound for fatigue when loading. decay^64 is far below the floor, so more is bad data.
MAX_FATIGUE = 64
LOCKED = {'away': '它还在外面送信，明天早上才回来。',
          'starter': '初始伙伴会一直陪着你，不能放生。', 'released': '已经放生了。',
          'legend': '传说的伙伴不能放生。', 'bond': '结缘的伙伴不能放生。'}


def worth(mon, cap):
    """Experience one teammate gets for releasing mon, before the decay. `cap` is the trainer's
    level cap.
    """
    base = SPECIES.get(mon.get('key'), (None, DEFAULT_BASE))[1]
    level = max(1, int(mon.get('level', 1)))
    return scaled_xp(base, level, max(level, cap))*SHARE


def amounts(values, fatigue):
    """Apply the decay to each value in order and round each one (at least 1)."""
    return [max(1, int(v*k)) for v, k in zip(values, multipliers(fatigue, len(values)))]


def multipliers(fatigue, count):
    """Decay for releases in a row: decay^(fatigue+k) for the k-th, not below floor."""
    return [max(FLOOR, DECAY**(fatigue+k)) for k in range(count)]


def farewell(mon):
    """Journal line about returning to its home zone."""
    area = mon.get('area')
    place = (say('{place}的原野', place=NAMES[area])
             if type(area) is int and 0 <= area < OUTDOORS else '原野')
    name = FORMS.get(mon.get('form'), '伙伴')
    if mon.get('shiny'):
        return say('异色 · {mon} 回到了 {place}。', mon=name, place=place)
    return say('{mon} 回到了 {place}。', mon=name, place=place)


_HEADS = None
# Places that no longer exist but gave a bond in old saves: the badger's tree hollow.
RETIRED = {'hollow': dict(kind='boss', form='cragbadger', level=10, z=Z('maple_wood'))}


def bond_spots():
    """Bosses, elites and legends that can bond, {place: (kind, form)}. Read on first use, because
    SPOTS is only complete once every story has registered.
    """
    global _HEADS
    if _HEADS is None:
        from stories.lake import LAPRAS
        _HEADS = {k: (s['kind'], s['form']) for k, s in SPOTS.items()
                  if s.get('kind') in ('legend', 'boss', 'elite') and s.get('form')}
        _HEADS[LAPRAS] = ('boss', 'lapras')
        _HEADS.update((k, (s['kind'], s['form'])) for k, s in RETIRED.items())
        # The smallest Magikarp in shipwreck bay (stories.bay.CARP)
        _HEADS['bay_carp'] = ('boss', 'magikarp')
    return _HEADS


class Release:
    """Server rules for releasing partners, mixed into Field."""

    def init_release(self):
        # Fatigue per trainer: [steps, self.now when recorded].
        self.release_fatigue = [[0, 0], [0, 0]]
        # The latest quote per trainer, shown in the confirmation.
        self.quotes = [None, None]
        # The latest release per trainer, shown inside the box so that the next batch can follow
        # at once.
        self.releases = [None, None]

    def clean_release(self):
        """Clean loaded data: clamp fatigue, accept only True as a release mark, never on the
        starter, and keep `bond` only for known bosses and legends. Old saves get missing bonds
        from their catch records.
        """
        raw = getattr(self, 'release_fatigue', None)
        now = self.now if type(self.now) in (int, float) and math.isfinite(self.now) else 0
        out = []
        for row in (raw if isinstance(raw, list) else [])[:2]:
            ok = (isinstance(row, list) and len(row) == 2
                  and all(type(x) in (int, float) and math.isfinite(x) and x >= 0 for x in row))
            # A time in the future would keep the fatigue forever, so clamp it.
            out.append([min(row[0], MAX_FATIGUE), min(row[1], now)] if ok else [0, 0])
        self.release_fatigue = out + [[0, 0] for _ in range(2-len(out))]
        self.quotes = [None, None]
        self.releases = [None, None]
        heads = bond_spots()
        for book in self.books:
            for n, m in enumerate(book):
                if 'released' in m and (m['released'] is not True or n == 0):
                    m.pop('released')
                # A malformed bond would raise in every broadcast, so drop it.
                if 'bond' in m and not (type(m['bond']) is str and m['bond'] in heads):
                    m.pop('bond')
        for i in range(min(len(self.books), len(self.seen))):
            self.stamp_bonds(i)

    def stamp_bonds(self, i):
        """Give missing bonds to old saves. Each befriended boss or legend without a bonded
        partner marks one candidate: not released, not the starter, no bond yet, and of the
        boss's form or a later evolution.
        The best candidate has, in this order, the same form, the same catch zone, the nearest
        level, and the earliest position in the book. Book order alone would mark one caught in
        the wild before the bond.
        """
        from stories.lake import LAPRAS, SHORE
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
                if not (form in line and m.get('form') in line
                        and line.index(m['form']) >= line.index(form)):
                    continue
                area = m.get('area')
                lv = m.get('level')
                gap = abs(lv-level) if type(lv) in (int, float) and math.isfinite(lv) else math.inf
                ranked.append(((m.get('form') != form,
                                not (type(area) is int and area == spot.get('wild', spot.get('z'))),
                                gap, n), n))
            if ranked:
                book[min(ranked)[1]]['bond'] = k
                taken.add(k)

    def kept(self, i):
        """Indexes of partners still here (not released, not on an errand), in book order."""
        away = self.away(i)
        return [n for n, m in enumerate(self.books[i]) if not m.get('released') and n not in away]

    def fatigue(self, i):
        stacks, at = self.release_fatigue[i]
        return max(0.0, stacks - max(0, self.now-at)/RECOVER)

    def bonded(self, i, n):
        """Whether a partner came by a bond; old saves get this in stamp_bonds."""
        bond = self.books[i][n].get('bond')
        if type(bond) is not str or bond not in bond_spots():
            return ''
        return 'legend' if bond_spots()[bond][0] == 'legend' else 'bond'

    def lock_reason(self, i, n):
        """Why this partner cannot be released ('' if it can). Rules about the whole request, such
        as the last team member or a running battle, are checked elsewhere.
        """
        if n == 0:
            return LOCKED['starter']
        if self.books[i][n].get('released'):
            return LOCKED['released']
        if n in self.away(i):
            return LOCKED['away']
        kind = self.bonded(i, n)
        return LOCKED[kind] if kind else ''

    def release_busy(self, i):
        if self.fights[i] or self.players[i].get('battling'):
            return '对战中不能放生。'
        if self.results[i]:
            return '先看完结算。'
        # Finish fishing first, so that the lead does not change with a line in the water.
        if self.life.lines[i]:
            return '先收线。'
        return ''

    def release_plan(self, i, ids):
        """Compute the result of releasing ids without changing anything: (remaining team,
        [(index, before, after)], coins, fatigue afterwards).
        """
        book = self.books[i]
        team = [n for n in self.party[i] if n not in ids]
        cap = self.level_cap(i)
        fatigue = self.fatigue(i)
        # Decay from the largest amount down. The result does not depend on the order the client
        # sent, and a batch never pays less than single releases. Every teammate gets the same
        # points, because the reference level is the cap.
        values = sorted((worth(book[c], cap) for c in ids), reverse=True)
        amount = sum(amounts(values, fatigue))
        changes = []
        for n in team:
            before = book[n]
            changes.append((n, before,
                            gain(before, amount, LINES[before['key']], cap, one_level=False)))
        return team, changes, COINS*len(ids), fatigue+len(ids)

    def release_rows(self, team, changes):
        return [growth_row(n, b, a, False, n == team[0]) for n, b, a in changes]

    def release(self, i, v):
        """Team operations: ['release', [index...], (team as the client saw it)] releases
        partners, and ['quote', [index...], team, nonce] only computes the experience for the
        confirmation.
        A quote returns the client's nonce so that the dialog recognises its own. Invalid or
        outdated requests also get a quote, with `error`, so the dialog never waits forever.
        """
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
                # Echo only validated indexes. NaN or huge integers from a client would break
                # JSON.parse in every later broadcast to this seat.
                book = self.books[i]
                safe = (isinstance(ids, list) and len(ids) <= MAX_IDS
                        and all(type(n) is int and 0 <= n < len(book) for n in ids))
                self.quotes[i] = dict(ids=list(ids) if safe else None, nonce=nonce, error=reason)

        if len(v) not in (2, 3):
            return refuse('选择无效，请重新选择。')
        if not isinstance(ids, list) or not 1 <= len(ids) <= MAX_IDS:
            return refuse(say('一次最多放生 {n} 只。', n=MAX_IDS) if isinstance(ids, list) and ids
                          else '选择无效，请重新选择。')
        book = self.books[i]
        if not all(type(n) is int and 0 <= n < len(book) for n in ids) or len(set(ids)) != len(ids):
            return refuse('选择无效，请重新选择。')
        if len(v) == 3 and v[2] != self.party[i]:
            return refuse('队伍刚刚变了，请重新选择。')
        # A repeat for partners already released is a resend or double tap: do nothing and say
        # nothing. A quote still gives the reason.
        if any(book[n].get('released') for n in ids):
            return refuse(LOCKED['released'])
        reason = self.release_busy(i)
        for n in ids:
            if reason:
                break
            why = self.lock_reason(i, n)
            if why:
                reason = say('{mon}：{why}', mon=FORMS[book[n]['form']], why=why)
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
            self.quotes[i] = dict(ids=ids, nonce=nonce, growth=rows, coins=coins,
                                  capHint=cap_hint(rows, cap), fatigue=round(self.fatigue(i), 2))
            return
        for n in ids:
            book[n] = dict(book[n], released=True)
        self.party[i][:] = team
        self.sync_lead(i)
        for n, before, after_mon in changes:
            self.settle_growth(i, n, before, after_mon)
        self.life.coins[i] += coins
        self.release_fatigue[i] = [round(after, 4), self.now]
        self.stats[i]['released'] = self.stats[i].get('released', 0) + len(ids)
        # The journal keeps 100 lines, so a large batch becomes one sentence.
        if len(ids) <= LOG_EACH:
            for n in ids:
                self.record(i, farewell(book[n]))
        else:
            self.record(i, say('{count} 只伙伴回到了原野。', count=len(ids)))
        self.quotes[i] = None
        # Leave self.changes alone: it makes the client rebuild the field and closes the box.
        self.want_save = True
        # Send the result with the journal data. The id lets the client recognise the request it
        # just made.
        self.releases[i] = dict(ids=list(ids), coins=coins, **self.growth_result(i, rows, None))

    def release_view(self, i):
        """Release data for the journal: why each partner is locked, the latest quote and the
        rules to confirm.
        """
        locked = {}
        for n in {*self.kept(i), *self.away(i)}:
            why = self.lock_reason(i, n)
            if why:
                locked[str(n)] = why
        return dict(locked=locked, quote=self.quotes[i], released=self.releases[i],
                    releaseRules=dict(max=MAX_IDS, confirmLevel=CONFIRM_LEVEL))
