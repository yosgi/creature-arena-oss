"""Whether a team is up to a gym leader: one judgement for everybody who speaks about it.

The label at the gym (trials.py), the journal and the wild ones to practise with (stories/gym_practice.py),
the leader after the battle (activities/gyms.py) and Coraline (stories/tide.py) all ask here, so that
they never contradict each other. Nothing here makes a battle easier or harder.
"""
from collections import namedtuple

# Like the arena, a battle uses three: the lead and the next two in the party order.
# The rest of the six travel along but sit out, so choosing who goes first matters.
BATTLE_SIZE = 3

# level: what each of the three who fight should have, alone and in a battle together. helper: a wild
# partner that does well against this leader; without one among the three it takes the level of bare.
Goal = namedtuple('Goal', 'level helper bare', defaults=('', 0))
GOALS = {
    # Coraline's partners have level 5 and 3. Won alone, four starters with Sentret and Psyduck or with
    # Marill and Mareep, twelve battles each: all three at level 3, 52 of 96; at 4, 71 of 96 (Charmander
    # with Marill and Mareep 1 of 12); at 5, 96 of 96.
    'tide': Goal(5),
    # Bellamy has nothing but Electric partners at level 9, and no Ground type can be reached before her.
    # Won alone (balance_report.run_battles with these teams): with a Hoppip among three of level 7, 65 of
    # 96; of level 8, 85 of 96; of level 9, 44 of 48. At 9, 8 and Hoppip 4 only 5 of 48. Without one 15 of
    # 32 at level 9, and 24 of 32 at level 10, the cap at that time.
    'wind': Goal(8, 'hoppip', 10),
    # The twins, always two against two (the cap is 13 then). Four starters with three plain pairs, eight seeds, the
    # companion a level lower or a friend at the same: 117 of 192 at level 10, 130 at 11, 145 at 12, 145 at 13 (76 %,
    # give or take 6). With a Fire type among the three 187 of 192 at 11 already
    # (Crimsonhart, Ponyta and Houndour did alike), so that no single helper is named here.
    'maple': Goal(12),
    # Ninetales, level 11, stands alone. The same teams, two seeds, 72 battles at each level (alone, with the companion
    # a level lower, with a friend): 63 won at level 5 (17 of 24 with the companion), all 72 at 6, 71 at 7, all at 8.
    'village': Goal(6),
}

# What a team still lacks. what: 'few' (another one has to be caught), 'bring' (one waits at home),
# 'find' (no helper yet), 'helper' (it does not fight), 'swap' (others of theirs would do) or
# 'levels'. who: the partners concerned.
Lack = namedtuple('Lack', 'what level who', defaults=((),))


def has_helper(team, goal):
    return any(m['key'] == goal.helper for m in team)


def level_for(team, gym):
    """The level that these partners should have."""
    goal = GOALS[gym]
    return goal.level if not goal.helper or has_helper(team, goal) else goal.bare


# In solo play only the team of the player is judged, also for a battle together with the companion: hers
# follows a level behind (field/rewards.py) and nobody can train it. With the player at the goal and her at
# one level less, without a helper, they won 32 of 32 at the Wind gym and 32 of 32 at the Tide gym.
# A friend who is offline is not waited for either.
def gap(team, gym):
    """How many levels these partners still lack, together. An empty place counts as level 0."""
    level = level_for(team, gym)
    return (BATTLE_SIZE-len(team))*level + sum(max(0, level-m['level']) for m in team)


def up_to_it(team, gym):
    """Whether the three of one trainer are up to the leader. Together, both teams have to be."""
    return not gap(team, gym)


def best_three(team, gym):
    """The three of a trainer who come closest to the goal: with the helper, if there is one."""
    goal = GOALS[gym]
    best = sorted(team, key=lambda m: -m['level'])
    if goal.helper and not up_to_it(best[:BATTLE_SIZE], gym):
        first = next((m for m in best if m['key'] == goal.helper), None)
        if first:
            best = [first]+[m for m in best if m is not first]
    return best[:BATTLE_SIZE]


def lack(field, i, gym, team):
    """What keeps trainer i, with these three, from being up to the leader; None if nothing does."""
    if up_to_it(team, gym):
        return None
    goal, book = GOALS[gym], field.books[i]
    level = goal.level  # the goal that is told: with the helper, where there is one
    party, kept = [book[n] for n in field.party[i]], [book[n] for n in field.kept(i)]
    for some in (party, kept):  # those along first, then those at home
        best = best_three(some, gym)
        if up_to_it(best, gym):
            return Lack('swap', level, tuple(m for m in best if not any(m is t for t in team)))
    if goal.helper and not has_helper(team, goal):
        own = [m for m in kept if m['key'] == goal.helper]
        return Lack('helper', level, (max(own, key=lambda m: m['level']),)) if own else Lack('find', level)
    if len(team) < BATTLE_SIZE:
        return Lack('few' if len(kept) <= len(party) else 'bring', level)
    return Lack('levels', level, tuple(m for m in team if m['level'] < level))
