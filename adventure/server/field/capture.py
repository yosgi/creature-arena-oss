"""Throwing a ball at a wild partner, or challenging it."""
import math
from typing import NamedTuple

from activities import shop
from battle.encounter import member
from creatures.field_data import (CATCH_BASE, CRUSH_GAP, DOWN_BONUS, FORMS, SNEAK_RADIUS,
                                  partner_rarity)
from field.movement import direction
from field.party import traits
from i18n import say
from stories.chapter4 import HOLDING
from world.regions import visible


class Capture(NamedTuple):
    rate: int
    reason: str
    quiet: int
    behind: int
    down: bool


BALL_RESTS = 1.0  # seconds from the throw until the page shows whether it was caught (web/field.js)


class Captures:
    """Mixed into Field."""
    caught_news = (None, None)  # by seat: (when, text) of a catch the friend is told in a moment

    def tick_caught(self):
        for seat, news in enumerate(self.caught_news):
            if news and self.now >= news[0]:
                self.caught_news[seat] = None
                if not self.offline[seat]:
                    self.notice(seat, news[1])

    def capture(self, i, m):
        """Return the field throw rate, why a throw is not allowed, and active bonuses, or None
        out of reach.
        A direct throw needs either a level advantage of CRUSH_GAP for the lead partner, or a
        partner one of you has just knocked down. Anything else has to be fought first.
        """
        p = self.players[i]
        a, b = p['pos'], m['pos']
        d = math.dist(a, b)
        afloat = self.within(i, m)
        if (m['region'] != p['region'] or d > 102
            or not (visible(a, b, p['region']) if afloat is None else afloat)):
            return None
        gap = m['level'] - self.books[i][p['slot']]['level']
        if m['down'] > self.now:
            # A partner lying down ignores sneaking, facing and distance; only rarity and level
            # gap count.
            rate = CATCH_BASE[m['rank']] + DOWN_BONUS - (5*gap if gap > 0
                                                         else 0) + shop.ball_bonus(self, i, True)
            return Capture(max(25, min(95, rate)), '', 0, 0, True)
        angle = m['face']*math.pi/4
        behind = -(a[0]-b[0])*math.sin(angle)+(a[1]-b[1])*math.cos(angle) < -d*.55
        quiet = p['sneak'] and d <= SNEAK_RADIUS and self.now >= self.quiet_at[i]
        reason = ''
        if m.get('hooked'):
            # A hooked partner always has to be beaten first, whatever the level gap.
            reason = '先对战'
        elif m['wary'] & (1<<i):
            reason = '警觉'
        elif m['rank'] >= 5:
            reason = '稀有'
        elif -gap < CRUSH_GAP:
            reason = '先对战'
        # The bigger the advantage, the easier the catch: +15 at exactly 3 levels, +3 for each
        # further level, at most +30.
        crush = min(30, 15 + 3*(-gap-CRUSH_GAP))
        penalty = round(max(0, d-SNEAK_RADIUS)*.32)
        rate = 0
        if not reason:
            rate = (CATCH_BASE[m['rank']] + crush + 14*quiet + 8*behind - penalty
                    + shop.ball_bonus(self, i, False))
            rate = max(2, min(85, rate))
        return Capture(rate, reason, 14*quiet, 8*behind, False)

    def chance(self, i, m):
        info = self.capture(i, m)
        return info.rate if info else 0

    def remove(self, i, m, caught, coins=True):
        coins = 3+m["rank"] if coins else 0
        self.life.coins[i] += coins
        if caught:
            # The client shows this reward from the throw animation (events), so it is not
            # recorded again here.
            self.add_mon(i, dict(member(m['key'], m['level'], m['region']), **traits(m)),
                         source='throw')
        return coins

    def try_wild(self, i, action, value):
        """action is 'throw' or 'challenge', value the id of a wild partner."""
        p = self.players[i]
        m = self.local[p['region']].get(value)
        info = self.capture(i, m) if m else None
        if not info:
            return
        if action == 'challenge' and info.down:
            return self.notice(i, '它已经趴下了。')
        if action == 'throw' and info.reason:
            return self.notice(i, info.reason if info.down else '先对战')
        if action == 'throw' and self.ch4_holding(i):
            # On a held day the balls are kept at the homing society (chapter four), so the
            # server refuses here.
            return self.notice(i, HOLDING)
        bag = self.life.bags[i]
        if action == 'throw':
            # Spend the selected ball. When it runs out, the next kind in stock is selected
            # and saved.
            kind = shop.ball_kind(self.life, i)
            if not bag.get(kind):
                return self.notice(i, '精灵球用完了。击败野生伙伴可补 1 个。')
            bag[kind] -= 1
            bag['ballPick'] = kind
            bag['ballPick'] = shop.ball_kind(self.life, i)
        self.stop(i)
        x, y = p['pos']
        u, v = m['pos']
        p['face'] = direction(u-x, v-y)
        if action == 'challenge':
            return self.start(i, m)
        coins = 0
        level, shiny, fresh = m['level'], bool(m.get('shiny')), False
        if self.rng.randrange(100) < info.rate:
            result = 'caught'
            self.take(m)  # from here on the friend's ball finds nothing: one catch for each
            if info.down and len(self.team(i)) > 1:
                # Once the ball lies still, or it would tell the end before the thrower sees it.
                self.caught_news[1-i] = (self.now+BALL_RESTS,
                                         say('{name}收服了{mon}。', name=self.partner_name(1-i), mon=FORMS[m['key']]))
            self.downed.discard(m['id'])
            # Coins were already paid when it was knocked down, so the catch does not pay them
            # again.
            coins = self.remove(i, m, True, coins=not info.down)
            # First time this species is in the book: the client shows the large reward.
            fresh = sum(b['key'] == m['key'] for b in self.books[i]) == 1
        elif info.down:
            # It broke free but still lies there, and its countdown goes on.
            result = 'escaped'
        else:
            result = 'escaped'
            self.run(m, u-x, v-y, 44)
            # One field attempt per trainer per spawn, even after switching partners.
            m['wary'] |= 1<<i
            m.update(until=self.now+1.1, next=self.now+1.6)
        self.cooldown[i] = self.now + 1.25
        self.events[i] = [self.now, result, m['key'], x, y, u, v, value, coins,
                          result == 'caught' and len(self.books[i])-1 not in self.party[i],
                          # 10 new species, 11 level, 12 shiny, 13 book size (2 = first own
                          # catch)
                          fresh, level, shiny, len(self.books[i]),
                          # 14 rare (a rare hooked partner or species): the client celebrates
                          # more
                          m['rank'] >= 5, partner_rarity(m['key'], m['rank'])]
