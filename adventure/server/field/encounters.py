"""Battles against wild partners, from the first step to the result."""
import math

from activities import shop
from activities.fishing import HOOK_STAY
from battle import comeback, timing
from battle.encounter import Encounter
from battle.trials import Trial, active_slots, set_parties
from creatures.field_data import DOWN_HOLD, DOWN_SECONDS, FORMS, unit
from field.rewards import NO_XP, share_rule
from i18n import say
from stories.registry import RESULTS
from world.regions import visible
from world.sky import RAIN

# Wild health grows with the number of partners that can fight; a single starter keeps the
# original protection.
WILD_HEALTH_BY_TEAM = (.75, .90, 1.0)
# The very first battles: one partner below level 3. Without this, Charmander lost seven of its
# first ten battles.
FIRST_STEPS_LEVEL, FIRST_STEPS_HEALTH = 2, .55
# Wild health and strength when the AI companion joins in solo play. Tuned with balance_report.py
# --battles --only=wild so that a battle lasts as long as fighting alone (about 25 s) and is never
# harder, even when the companion is behind.
WILD_ALLY_HEALTH, WILD_ALLY_STRENGTH = 1.7, 1.2


def wild_health(team_size, level=99):
    if team_size == 1 and level <= FIRST_STEPS_LEVEL:
        return FIRST_STEPS_HEALTH
    return WILD_HEALTH_BY_TEAM[team_size - 1]


def ally_foe(m, team_size, level=99):
    """A wild opponent when the AI companion joins: more health and strength."""
    return dict(unit(m, wild_health(team_size, level)*WILD_ALLY_HEALTH),
                strength=WILD_ALLY_STRENGTH)


class Encounters:
    """Mixed into Field."""

    def start(self, i, m):
        p = self.players[i]
        partner = self.books[i][p['slot']]
        slots = active_slots(self, i)
        ally = self.companion_joins(i)
        if ally:
            self.mate_keeps_pace()
        lineup = [unit(partner), ally_foe(m, len(slots), partner['level']) if ally
                  else unit(m, wild_health(len(slots), partner['level']))]
        fight = self.fights[i] = Encounter(partner, m, lineup)
        fight.host = i
        fight.seats = [i]
        fight.slots = slots
        fight.used = {p['slot']}
        party = [unit(self.books[i][n]) for n in slots]
        comeback.prepare(self, fight, i, slots, party, m)
        set_parties(fight.game, [party, [lineup[1]]])
        if self.sky in RAIN:
            fight.game.spec['terrain'] = 'electric' if self.sky == '雷雨' else 'water'
        if m.get('water'):
            fight.game.spec['terrain'] = 'water'
        shop.boost_battle(self, i, fight)
        if ally:
            self.enter_wild(1-i, fight, ai=True)
        self.changes[i] += 1
        p['battling'] = True
        # Reserve by removing it from the shared field in the same server action.
        self.take(m)

    def companion_joins(self, i):
        """In solo play the AI companion joins a wild battle from the start when she is in the
        same zone and free.
        """
        j = 1-i
        return bool(self.solo and i == 0 and self.books[j] and not self.fights[j]
                    and not self.ch3_rival_away() and not self.fog_apart()
                    and self.players[j]['region'] == self.players[i]['region'])

    def nearby_wild_fight(self, i):
        """The friend's wild battle, when this trainer is free and near enough to join at once."""
        f, p, other = self.wild_fight(i), self.players[i], self.players[1-i]
        if (not f or self.panel[i] or math.dist(p['pos'], other['pos']) > 110
            or not (p.get('ride') and other.get('ride')
                    or visible(p['pos'], other['pos'], p['region']))):
            return None
        return f

    def wild_fight(self, i):
        """The friend's wild battle, when a second trainer on the same map can still join it."""
        j = 1-i
        f = self.fights[j]
        p, other = self.players[i], self.players[j]
        if (self.solo or self.offline[i] or self.offline[j] or self.fights[i] or self.results[i]
            or self.staff_approach[i] or self.life.talk[i] or self.life.lines[i]
            or self.invite or not isinstance(f, Encounter) or len(f.seats) != 1 or f.retreating
            or f.outcome or f.game.winner or p['region'] != other['region'] or self.fog_apart()
            or bool(p.get('ride')) != bool(other.get('ride'))):
            return None
        return f

    def join_wild(self, i, ident):
        f = self.nearby_wild_fight(i)
        if not f or ident != f.game.id:
            return
        self.enter_wild(i, f)

    def enter_wild(self, i, f, ai=False):
        """The second trainer (a player, or the AI companion in solo play) enters this wild battle
        with their own team.
        """
        slots = active_slots(self, i)
        party = [unit(self.books[i][n]) for n in slots]
        if shop.active(self.life, i, 'tonic', self.now):
            f.ally_tonic = self.life.effects[i].pop('tonic')
            for mon in party:
                mon['mult'] = round(mon.get('mult', 1)*shop.TONIC_RATE, 6)
        self.stop(i)
        f.join(i, slots, party, ai)
        comeback.prepare(self, f, i, slots, party, f.target)
        self.fights[i] = f
        self.players[i]['battling'] = True
        self.changes[i] += 1

    def knock_down(self, i, m, team=None):
        """The battle is won: the partner lies where it is and only the winner may throw. After a
        while it gets up and runs.
        """
        # Hold it longer while the result is still open (DOWN_HOLD); the 20 second countdown
        # starts when the player continues. It also gets up after DOWN_HOLD if nobody ever closes
        # the result.
        m.update(down=self.now+DOWN_HOLD, down_by=i, down_team=list(team or [i]), velocity=(0, 0),
                 until=0, next=self.now+DOWN_HOLD)
        self.wild[m['id']] = self.local[m['region']][m['id']] = m
        self.downed.add(m['id'])

    def close_result(self, i):
        """Close the result: partners this seat knocked down start their 20 second countdown now.
        Clearing a result after a disconnect goes through here too.
        """
        done = self.results[i]
        m = self.wild.get(done.get('downId')) if done and done.get('down') else None
        if m and i in m.get('down_team', [m['down_by']]) and m['down'] > self.now:
            m['down'] = m['next'] = min(m['down'], self.now+DOWN_SECONDS)
        # The protection after a battle counts from closing the result, however long the player
        # looked at it.
        self.grace[i] = max(self.grace[i], self.now + 10)
        self.changes[i] += 1
        self.results[i] = None
        self.gym_result(i)
        if done and done.get('joinedCard'):
            # The card for a partner won in this battle waits until the result is closed.
            self.gains[i] = done['joinedCard']
            self.gains[i][1] = self.now
        if done:
            for mark, closed in RESULTS.items():
                if done.get(mark):
                    closed(self, i, done[mark])

    def finish(self, i, outcome):
        fight = self.fights[i]
        if not fight:
            return
        self.grace[i] = self.now + 10
        if isinstance(fight, Trial):
            return self.finish_trial(fight, outcome)
        fight.game.close()
        host = fight.host
        m = fight.target
        joined = fight.game.joined
        participants = fight.seats if joined else [host]
        if outcome == 'victory':
            # The AI companion never throws; knocked-down partners are left for the player.
            capture_seats = [host] if m.get('hooked') or self.solo else participants
            self.knock_down(host, m, capture_seats)
        else:
            self.wild[m['id']] = self.local[m['region']][m['id']] = m
            if m.get('hooked'):
                m['hooked'] = self.now+HOOK_STAY
        for seat in fight.seats:
            p = self.players[seat]
            self.grace[seat] = self.now+10
            p['battling'] = False
            self.changes[seat] += 1
            self.fights[seat] = None
            if seat not in participants:
                if fight.ally_tonic is not None and fight.ally_tonic > self.now:
                    self.life.effects[seat]['tonic'] = fight.ally_tonic
                self.notice(seat, '战斗已结束。')
                continue
            before = fight.partner if seat == host else self.books[seat][p['slot']]
            after = before
            coins = refill = 0
            teammates, growth = [], []
            if outcome == 'victory':
                used = fight.used if seat == host else fight.ally_used
                teammates, growth = self.grow_team(seat, used, m)
                after = self.books[seat][p['slot']]
                self.stats[seat]['battles'] += 1
                self.record(seat, say('击败了{mon}', mon=FORMS[m['key']]))
                coins = 3+m['rank']
                self.life.coins[seat] += coins
                if not self.life.bags[seat]['balls'] and not self.ch4_holding(seat):
                    refill = self.life.bags[seat]['balls'] = 1
            # The AI companion gets experience, but nobody closes a result for it. Keep none, or
            # it would count as still in battle forever.
            if self.solo and seat == 1:
                continue
            if outcome != 'retreat':
                self.results[seat] = dict(kind='wildResult', result=outcome, key=m['key'],
                                          level=m['level'], before=before, after=after,
                                          gained=after['xp']-before['xp'], coins=coins,
                                          refill=refill, teammates=teammates,
                                          braved=fight.evolved.get(seat, []),
                                          down=DOWN_SECONDS if outcome == 'victory'
                                          and seat in m['down_team'] else 0,
                                          afloat=bool(m.get('water')), downId=m['id'],
                                          **self.growth_result(seat, growth,
                                                               share_rule() if outcome == 'victory'
                                                               else NO_XP.get(outcome, '')))

    async def advance(self, i):
        fight = self.fights[i]
        if not fight or fight.host != i:
            return
        timing.prepare(self, fight)
        outcome = await fight.tick(self.rng)
        comeback.settle(self, fight)
        timing.settle(self, fight)
        if isinstance(fight, Encounter):
            for n, slots, used in ((0, fight.slots, fight.used),
                                   (1, fight.ally_slots, fight.ally_used)):
                if not slots:
                    continue
                frame = fight.game.frame(n)
                if frame:
                    uid = frame['state'].get('active', {}).get(frame['side'])
                    if uid:
                        used.add(slots[frame['state']['units'][uid]['slot']])
        if self.fights[i] is fight and outcome:
            self.finish(i, outcome)
