"""One referee and one authoritative outcome, even when two browsers are playing."""
from battle import comeback, scenery
from battle.bridge import ENDING, Match
from battle.encounter import member
from battle.formation import rating
from battle.readiness import BATTLE_SIZE, GOALS, up_to_it
from battle.trainers import opponents, rival_name
from creatures.field_data import unit, ROOT
from creatures.growth import REQUIREMENTS


# Health multiplier for the featured opponent of each challenge kind.
# A spot may override it with 'power'; balance_report.py --battles checks the result.
POWER = {'boss': 2.3, 'gym': 1.35, 'legend': 1.9, 'elite': 3.0, 'gym_staff': 1.0}

# Cooperative challenges (two trainers, or one with an AI companion or an AI stand-in) face a
# single boss without a bench or helper, because more partners made the arena too crowded. The
# boss is stronger instead:
# - Health: the budget is its own factor (power, after x0.75 for a read inscription and the like)
# plus, for each bench partner, 1 + the former helper's factor (ally_power, 1.4 by default), times
# COOP_HEALTH, or coop_health of the place.
# - Attack: one opponent replaces two or three, so its attack is multiplied by COOP_STRENGTH or
# coop_strength of the place.
# Tuned with balance_report.py --battles so that the cooperative win rate matches solo play (about
# 45% to 70%).
COOP_HEALTH = 1.5
COOP_STRENGTH = 1.3
ALLY_POWER = 1.4
# coop_health per place, used instead of COOP_HEALTH. One boss against two teams tips over
# quickly: with a single factor some places were always lost and others always won. Each value was
# picked from the grid of balance_report.py --battles for a win rate of roughly 50% to 70%.
COOP_TUNING = {
    'bay': 1.4, 'school': 1.1, 'bridge': 1.45, 'north_bird': 2.0, 'village': 1.8, 'road': 0.9,
    'tide': 1.55, 'wind': 1.7,
    'raikou': 1.9, 'entei': 1.5, 'suicune': 1.35, 'mew': 1.55, 'ho-oh': 1.6, 'maple': 0.55,
    'sandstone': 2.2, 'deepwood': 3.7,
    'stele': 2.2, 'elderheart': 1.85, 'fog_gym': 1.95, 'clocktower': 2.5, 'fog_swarm': 1.75,
    'canyon_gym': 1.2, 'no07': 2.35,
    'thundrel': 1.95, 'tower_owl': 8.0, 'switchyard': 5.5, 'hound': 2.6, 'tide_rematch': 1.55,
    'wind_rematch': 1.4,
}


# Arena rules of the gym leaders (scripts/battle/gym_rules.gd): rising tide, changing wind, stolen
# lunch. Only these battles have one.
GYM_RULES = {'tide': 'tide', 'tide_rematch': 'tide', 'wind': 'wind', 'wind_rematch': 'wind',
             'maple': 'bento'}
# A gym with two leaders: form and level of the second seat, and the share of the health budget
# and attack factor for each. The Maple twins send one partner each and feed each other. Tuned
# with balance_report.py --only=maple.
TWINS = {'maple': dict(form='mapleling', level=12, health=(.32, .32), strength=(1.0, 1.0))}


def coop_budget(spot, power):
    """Health budget of a cooperative boss before COOP_HEALTH: the boss, its bench and the former
    helper.
    """
    return power+len(spot.get('bench', []))+spot.get('ally_power', ALLY_POWER)


def opponent(form, level):
    return dict(member(ROOT[form], level, -1), form=form, rank=5)


def boss_unit(spot, power, coop):
    """The boss itself. In a cooperative battle COOP_HEALTH and COOP_STRENGTH make it stronger;
    solo play is unchanged.
    """
    foe = opponent(spot['form'], spot['level'])
    if not coop:
        return unit(foe, power)
    health = coop_budget(spot, power)*spot.get('coop_health',
                                               COOP_TUNING.get(spot.get('id'), COOP_HEALTH))
    return dict(unit(foe, health), strength=spot.get('coop_strength', COOP_STRENGTH))


def opposing_side(spot, power, coop):
    """The opposing team: boss and bench in solo play, only the stronger boss in a cooperative
    battle.
    """
    out = [boss_unit(spot, power, coop)]
    if not coop:
        for form in spot.get('bench', []):
            out.append(unit(opponent(form, spot.get('bench_level', spot['level']))))
    return out


def opposing_teams(spot, power, coop):
    """Every opposing seat: normally one; the twin gym has two in a cooperative battle, with one
    partner each.
    """
    twin = TWINS.get(spot.get('id')) if coop else None
    if not twin:
        return [opposing_side(spot, power, coop)]
    budget = coop_budget(spot, power)
    return [[dict(unit(opponent(form, level), budget*twin['health'][n]),
                  strength=twin['strength'][n])]
            for n, (form, level) in enumerate(((spot['form'], spot['level']),
                                               (twin['form'], twin['level'])))]


def set_parties(game, parties):
    game.spec['parties'] = parties
    game.spec['picks'] = [[m['family'] for m in team] for team in parties[:2]]
    game.spec['opponents'] = [[m['family'] for m in team] for team in parties[2:]]
    game.spec['gates'] = [list(REQUIREMENTS) for _ in parties]


def active_slots(field, i):
    first = field.players[i]['slot']
    return ([first]+[n for n in field.party[i] if n != first])[:BATTLE_SIZE]


def starter_slot(field, i):
    """The starter, or another one for a friend who is offline while the starter is on an errand."""
    return [0] if 0 not in field.away(i) else field.kept(i)[:1] or [0]


def gym_difficulty(teams, level, places):
    """The gyms have rules and an endurance of their own, for which the estimate below does not hold: it called
    battles weak that were always lost. Measured with tools/balance_report.py, the levels decide: teams two
    levels below the leader mostly lose, even ones win narrowly, and only half as many levels again make it
    easy. An empty place counts as a partner of level 0.
    """
    mean = sum(mon['level'] for mon in teams)/places
    return 'strong' if mean < level-1.5 else 'weak' if mean > level*1.45 else 'medium'


ABOVE = 5  # levels above the best of a team from which nothing wild is called weak


def told(label, own, form, level, site, places):
    """The estimate, held to what levels alone promise. Measured with run_battles of tools/balance_report.py, teams of
    three, nine battles each. Suicune at level 10 was called weak: teams up to one level above it won 0 to 5, three
    levels above 5 or 6. Snorlax was called weak to two trainers: below its level they won 3 or 4. A single wild
    partner nine levels higher lost all 72 battles, but nobody believes "weak" of it. The men of a story as well: two
    partners below his level lost to a "weak" one in half a minute. An empty place counts as nothing.
    """
    mean = sum(mon['level'] for mon in own)/places
    if form == 'suicune' or site and site['kind'] == 'legend':
        return 'strong' if mean < level+2 else 'medium' if label == 'weak' else label
    if label == 'weak' and (mean < level if site and site['kind'] in ('boss', 'gym_staff')
                            else level >= max(mon['level'] for mon in own)+ABOVE):
        return 'medium'
    return label


def difficulty(field, i, form, level, *, health=1, strength=1, site=None, coop=False, ally=False):
    """Estimate matchup danger using the active three, type matchups, and opponent health. A battle for two has one
    word for both: whose partner is counted first must not change it, so the harder of the two answers is told."""
    ask = dict(health=health, strength=strength, site=site, coop=coop, ally=ally)
    words = [estimate(field, i, form, level, **ask)]
    if coop and not field.solo and not field.offline[1-i]:
        words.append(estimate(field, 1-i, form, level, **ask))
    return max(words, key=('weak', 'medium', 'strong').index)


def estimate(field, i, form, level, *, health, strength, site, coop, ally):
    slots = [0] if site and site.get('starter_only') else active_slots(field, i)
    teams = [field.books[i][n] for n in slots]
    each = [teams]  # by trainer
    lead = teams[0]['form']
    if ally:
        # In solo play the AI companion joins this wild battle.
        teams += [field.books[1-i][n] for n in active_slots(field, 1-i)]
    foes = [(form, level, health)]
    if site:
        power = site.get('power', POWER[site['kind']])
        if field.helped(site['id']):
            power *= .75
        if coop:
            others = [field.books[1-i][n] for n in active_slots(field, 1-i)]
            if not field.solo and not field.offline[1-i]:  # see battle/readiness.py
                each.append(others)
            teams = teams+others
            health = coop_budget(site, power) * site.get('coop_health',
                                                         COOP_TUNING.get(site['id'], COOP_HEALTH))
            strength = site.get('coop_strength', COOP_STRENGTH)
            foes = [(form, level, health)]
            twin = TWINS.get(site['id'])
            if twin:
                budget = coop_budget(site, power)
                strength = max(twin['strength'])
                foes = [(form, level, budget*twin['health'][0]),
                        (twin['form'], twin['level'], budget*twin['health'][1])]
        else:
            foes = [(form, level, power)] + [(m, site.get('bench_level', level), 1)
                                             for m in site.get('bench', [])]
    if site and site['kind'] == 'gym':
        places = len(teams) if site.get('starter_only') else BATTLE_SIZE*(2 if coop else 1)
        label = gym_difficulty(teams, level, places)
        if site['id'] in GOALS:  # the same judgement as the journal and the leader
            return 'strong' if not all(up_to_it(team, site['id']) for team in each) else 'weak' if label == 'weak' else 'medium'
        return label
    own = sum(rating(mon, form) * (1 if n == 0 else .55) for n, mon in enumerate(teams))
    enemy = sum(rating(dict(form=m, level=lv), lead) * hp ** .5 * strength ** .5
                for m, lv, hp in foes)
    ratio = enemy / max(own, .01)
    label = 'weak' if ratio < .72 else 'strong' if ratio > 1.18 else 'medium'
    places = len(teams) if site and site.get('starter_only') else BATTLE_SIZE*(2 if coop or ally else 1)
    return told(label, teams, form, level, site, places)


class Trial:
    def __init__(self, field, host, spot, team):
        self.site = spot
        self.locked_gym = spot['kind'] == 'gym'
        self.host = host
        self.duel = spot['kind'] == 'duel'
        self.coop = not self.duel and team
        self.seats = [host, 1-host] if team else [host]
        # Side of each entry in seats, and the people behind the other sides (battle/trainers.py).
        self.sides = ('a1', 'a2') if self.coop else ('player', 'opponent')
        self.foes = {} if self.duel else dict(zip(('b1', 'b2') if self.coop else ('opponent',),
                                                  opponents(spot)))
        # Only the starter, index 0 of the book, fights in the starter-only battle. The team
        # itself does not change.
        self.slots = {i: starter_slot(field, i) if spot.get('starter_only') else active_slots(field, i)
                      for i in self.seats}
        parties = [[unit(self.member(field, i, n)) for n in self.slots[i]] for i in self.seats]
        if self.duel:
            self.foe = field.books[1-host][self.slots[1-host][0]]
            # The invited trainer faces the host's lead. Only the intro uses this; the result
            # still uses foe.
            self.challenger = field.books[host][self.slots[host][0]]
        else:
            self.foe = opponent(spot['form'], spot['level'])
            power = spot.get('power', POWER[spot['kind']])
            if field.helped(spot['id']):
                power *= .75
            # A cooperative battle has only this boss (2v1), except in the twin gym, where each
            # leader sends one partner (2v2).
            parties.extend(opposing_teams(spot, power, self.coop))
        self.game = Match([], field.solo or not team, opponents=['coop'] if self.coop else [],
                          gates=[])
        self.game.look = scenery.at(field, host, spot)
        set_parties(self.game, parties)
        if self.coop:
            # Two trainers already support each other: no partner cards, one active partner each,
            # and switching works as usual.
            self.game.spec['partner_cards'] = False
        if spot['id'] in GYM_RULES:
            self.game.spec['gym'] = GYM_RULES[spot['id']]
        if spot.get('stand'):
            # A story battle that cannot be won: hold out until help comes and drives the opponent
            # off (scripts/battle/story_stand.gd). The helper joins nobody's team.
            form, level = spot['stand']
            self.game.spec['stand'] = unit(opponent(form, level))
        if not self.duel:
            if spot.get('terrain') and not field.helped(spot['id']):
                self.game.spec['terrain'] = spot['terrain']
            if spot['kind'] in ('boss', 'legend') and not spot.get('stand'):
                self.game.spec['phase'] = spot['terrain']
                # After the inscription is read (helped), the second half of the battle uses the
                # `calm` weather instead of a new sandstorm.
                if spot.get('calm') and field.helped(spot['id']):
                    self.game.spec['phase'] = spot['calm']
        # See battle/comeback.py: chances by (side, party index), and what evolved, by seat.
        self.comebacks = {}
        self.evolved = {}
        for i, party in zip(self.seats, parties):
            if self.pays(field, i):
                comeback.prepare(field, self, i, self.slots[i], party, self.foe)
        self.game.meta['count'] = 2
        self.loading = 0
        self.outcome = None
        self.delay = 0
        self.away = None  # field.offline when it was decided: who leaves during the ending was there
        self.retreated = None
        self.used = {i: {self.slots[i][0]} for i in self.seats}

    def pays(self, field, i):
        """Whether winning gives this seat experience (Rewards.grow_team in finish_trial)."""
        need = self.site.get('after')
        return not (self.duel or self.site.get('stand')
                    or need and field.seen[i].get(need) != '胜利')

    def member(self, field, i, n):
        """The partner sent out. In the solo version of the starter-only battle the AI rival has
        the second seat, and her starter is at least as strong as the player's; only a copy for
        this battle changes.
        """
        mon = field.books[i][n]
        if self.site.get('starter_only') and field.solo and i != self.host:
            level = max(mon['level'], field.books[self.host][0]['level'])
            if level != mon['level']:
                mon = dict(mon, level=level)
        return mon

    def meta(self, i):
        m = self.game.meta.copy()
        if i != self.host:
            m.update(loaded=m['loaded'][::-1], mounted=m['mounted'][::-1])
        return m

    def scene(self, i):
        foe = self.challenger if self.duel and i != self.host else self.foe
        return dict(kind='wildFight', trial=rival_name(self.site), site=self.site.get('id'),
                    key=foe['form'], duel=self.duel, met=self.met(), **scenery.opening(self.game.look),
                    phase=self.game.phase, coop=self.coop, ending=self.outcome,
                    canRetreat=self.may_leave())

    def met(self):
        """Who stands on the other side, for the opening picture (introLine in web/battle_intro.js):
        nobody in a trial hides in the grass like a wild partner."""
        if self.duel:
            return 'duel'
        if self.locked_gym:
            return 'gym'
        return 'person' if self.site['kind'] == 'gym_staff' or self.foes else 'story'

    def may_leave(self):
        """A gym match has to be finished, but it only begins with the first picture."""
        return not self.locked_gym or not self.game.frames

    def act(self, i, action, value):
        if self.outcome or self.retreated is not None or self.game.winner:
            return
        if action == 'retreat' and self.may_leave():
            self.retreated = i
            self.game.abandon()
        elif action in ('card', 'next', 'pass', 'load', 'mount'):
            self.game.action(self.seats.index(i), action, value)

    async def tick(self, rng):
        # First of all: a retreat may come in during the very step that decides the battle.
        if self.outcome:
            self.delay -= .075
            return self.outcome if self.delay <= 0 else None
        if self.retreated is not None:
            return 'retreat'
        if not all(self.game.meta['mounted']):
            self.loading += .075
            if self.loading > 90:
                return 'error'
        else:
            self.loading = 0
        await self.game.tick()
        for j, i in enumerate(self.seats):
            frame = self.game.frame(j)
            if frame:
                uid = frame['state']['active'].get(frame['side'])
                if uid:
                    self.used[i].add(self.slots[i][frame['state']['units'][uid]['slot']])
        if self.game.winner:
            self.outcome = self.game.winner
            self.delay = ENDING if self.game.knocked_out else 0
            return None if self.delay else self.outcome
