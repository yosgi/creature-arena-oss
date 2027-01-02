"""Battles against wild partners, from the first step to the result."""
import math

from activities import shop
from activities.fishing import HOOK_STAY
from battle import comeback, scenery, timing
from battle.encounter import Encounter
from battle.trials import Trial, active_slots, set_parties
from creatures.field_data import DOWN_HOLD, DOWN_SECONDS, FORMS, unit
from field.movement import direction
from field.rewards import NO_XP, share_rule
from field.together import AWAY, HELP
from i18n import say
from stories.registry import RESULTS
from world.regions import TILE, center, clear, visible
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
# A beaten partner lies this far from everybody's feet, not with its middle right behind somebody, and
# near enough to be noticed (pixels).
APART, WIDE, TALL, SEEN = 28, 20, 44, 70
JOIN_NEAR = 210  # a friend this close can join a wild battle (pixels)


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
        fight.game.look = scenery.at(self, i, water=bool(m.get('water')))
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
        f = self.wild_fight(i)
        if (not f or self.panel[i]
            or math.dist(self.players[i]['pos'], self.players[1-i]['pos']) > JOIN_NEAR):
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

    def knock_down(self, i, m):
        """The battle is won: the partner lies there in plain view and either trainer may throw. After a
        while it gets up and runs.
        """
        p = self.players[i]
        if p['region'] == m['region'] and not p.get('ride'):
            if not m.get('water'):
                m['pos'] = self.open_ground(i, m)
            p['face'] = direction(m['pos'][0]-p['pos'][0], m['pos'][1]-p['pos'][1])
        # Hold it longer while the result is still open (DOWN_HOLD); the 20 second countdown
        # starts when the player continues. It also gets up after DOWN_HOLD if nobody ever closes
        # the result.
        m.update(down=self.now+DOWN_HOLD, down_by=i, velocity=(0, 0), until=0,
                  next=self.now+DOWN_HOLD)
        self.wild[m['id']] = self.local[m['region']][m['id']] = m
        self.downed.add(m['id'])

    def open_ground(self, i, m):
        """Where a beaten partner lies: where it is if that can be seen, else at the side of the trainer who
        won, clear of everybody's feet and not behind anything."""
        z, pos, walls = m['region'], self.players[i]['pos'], self.walls(i, m['region'])
        folk = [q['pos'] for q in self.players if q['region'] == z]
        folk += [r.pos for r in self.life.residents if r.z == z]
        folk += [center(s['x'], s['y']) for s in self.spots_for(i, z)]

        def fits(at):
            x, y = at
            return (clear(at, z, walls) and visible(pos, at, z, walls)
                    # What stands south of it would hide it, and so would somebody in front of it.
                    and all(clear([x, y+n], z, walls) for n in (TILE*.75, TILE*1.5))
                    and all(math.dist(at, q) >= APART and not (abs(x-q[0]) < WIDE and 0 < q[1]-y < TALL)
                            for q in folk))
        if math.dist(m['pos'], pos) <= SEEN and fits(m['pos']):
            return m['pos']
        ring = [[pos[0]+r*math.cos(k*math.pi/8), pos[1]+r*math.sin(k*math.pi/8)]
                for r in (36, 46, 60) for k in range(16)]
        # Rather straight to the side, and not far from where it fell.
        best = min(filter(fits, ring), default=None,
                   key=lambda q: abs(q[1]-pos[1])+math.dist(q, m['pos'])*.3+math.dist(q, pos)*.5)
        return best or m['pos']

    def close_result(self, i):
        """Close the result: a partner knocked down in that battle starts its 20 second countdown now.
        Clearing a result after a disconnect goes through here too.
        """
        done = self.results[i]
        m = self.wild.get(done.get('downId')) if done and done.get('down') else None
        if m and m['down'] > self.now:
            m['down'] = m['next'] = min(m['down'], self.now+DOWN_SECONDS)
        # The quiet time counts from closing the result, however long the player looked at it.
        self.after_battle()
        self.changes[i] += 1
        self.results[i] = None
        if done and done.get('joinedCard'):
            # The card for a partner won in this battle waits until the result is closed.
            self.gains[i] = done['joinedCard']
            self.gains[i][1] = self.now
        # One that still waits, because its trainer went straight into the next battle, is not lost.
        self.closed[i] = {**(self.closed[i] or {}), **(done or {})}
        self.go_on_after_battle()

    def looks_at_result(self, j, i):
        """Whether the friend j still looks at the result, or at a partner evolving, of the battle
        whose result i has closed."""
        mine, theirs = self.closed[i], self.results[j]
        return bool(theirs and not self.solo and not self.offline[j] and not self.offline[i]
                    and self.now-self.pressed_at[j] < AWAY
                    and (self.gym_after[i] and self.gym_after[j] and self.gym_after[i][0] == self.gym_after[j][0]
                         or any(mine.get(mark) and theirs.get(mark) for mark in RESULTS)))

    def just_beaten(self, i, key):
        """Whether trainer i looks at the victory over this opponent, and the story goes on there afterwards."""
        done = self.results[i]
        return bool(done and done.get('site') == key and done['result'] == 'victory' and any(done.get(mark) for mark in RESULTS))

    def go_on_after_battle(self):
        """What the story does after a battle, when nobody misses the beginning of it: one of the two
        may close the result while the other still watches a partner evolve. A talk one of them has
        opened meanwhile is read to its end first."""
        ready = [i for i in range(2) if self.closed[i] is not None and not self.fights[i]
                 and not self.results[i] and not self.life.talk[i]
                 and (not self.panel[i] or self.panel[i][0] == HELP) and not self.looks_at_result(1-i, i)]
        due = [self.closed[i] for i in ready]
        for i in ready:
            self.closed[i] = None  # all of them first: from now on they can hear each other's talk
        for i, done in zip(ready, due):
            self.gym_result(i)
            for mark, closed in RESULTS.items():
                if done.get(mark):
                    closed(self, i, done[mark])
        if len(ready) == 2:
            self.share_talk()

    def finish(self, i, outcome):
        fight = self.fights[i]
        if not fight:
            return
        self.after_battle()
        if isinstance(fight, Trial):
            return self.finish_trial(fight, outcome)
        fight.game.close()
        host = fight.host
        m = fight.target
        joined = fight.game.joined
        participants = fight.seats if joined else [host]
        if outcome == 'victory':
            self.knock_down(host, m)
        else:
            self.wild[m['id']] = self.local[m['region']][m['id']] = m
            if m.get('hooked'):
                m['hooked'] = self.now+HOOK_STAY
        for seat in fight.seats:
            p = self.players[seat]
            p['battling'] = False
            self.changes[seat] += 1
            self.fights[seat] = None
            self.pressed_at[seat] = self.now  # a battle needs no press: nobody has gone for having watched it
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
                                          down=DOWN_SECONDS if outcome == 'victory' else 0,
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
        if isinstance(fight, Trial) and fight.outcome and fight.away is None:
            fight.away = list(self.offline)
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
