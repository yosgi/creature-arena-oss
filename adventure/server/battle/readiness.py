"""Whether a team is up to a gym leader: one judgement for everybody who speaks about it.

The label at the gym (trials.py), the journal and the wild ones to practise with (stories/gym_practice.py),
the leader after the battle (activities/gyms.py) and Coraline (stories/tide.py) all ask here, so that
they never contradict each other. Nothing here makes a battle easier or harder.
"""
from collections import namedtuple

# Like the arena, a battle uses three: the lead and the next two in the party order.
# The rest of the six travel along but sit out, so choosing who goes first matters.
BATTLE_SIZE = 3

# The level each of the three who fight should have. alone, together: with two or more trainers it is
# their average. helper: a wild partner that does well against this leader; without one among them
# the levels of bare apply (alone, together).
Goal = namedtuple('Goal', 'alone together helper bare', defaults=('', None))
# Measured with the battles of tools/balance_report.py. See the test for the levels before you change them.
GOALS = {
    'tide': Goal(4, 4),
    # Bellamy has nothing but Electric partners at level 9, and no Ground type can be reached before her.
    'wind': Goal(8, 7, 'hoppip', (10, 9)),
}

# What a team still lacks. what: 'few' (another one has to be caught), 'bring' (one waits at home),
# 'find' (no helper yet), 'helper' (it does not fight), 'swap' (those on the bench would do) or
# 'levels'. who: the partners concerned.
Lack = namedtuple('Lack', 'what level who', defaults=((),))


def has_helper(team, goal):
    return any(m['key'] == goal.helper for m in team)


def level_for(team, gym, together=False):
    """The level that this team should have."""
    goal = GOALS[gym]
    levels = goal[:2] if not goal.helper or has_helper(team, goal) else goal.bare
    return levels[together]


def up_to_it(team, gym, places=BATTLE_SIZE):
    """Whether these partners are up to the leader. An empty place counts as level 0."""
    if places == BATTLE_SIZE:
        return len(team) == BATTLE_SIZE and all(m['level'] >= level_for(team, gym) for m in team)
    return sum(m['level'] for m in team) >= level_for(team, gym, True)*places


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
    level = goal.alone  # the goal that is told: with the helper, where there is one
    party, kept = [book[n] for n in field.party[i]], [book[n] for n in field.kept(i)]
    if up_to_it(best_three(party, gym), gym):
        return Lack('swap', level, tuple(m for m in best_three(party, gym) if not any(m is t for t in team)))
    if goal.helper and not has_helper(team, goal):
        own = [m for m in kept if m['key'] == goal.helper]
        return Lack('helper', level, (max(own, key=lambda m: m['level']),)) if own else Lack('find', level)
    if len(team) < BATTLE_SIZE:
        return Lack('few' if len(kept) <= len(party) else 'bring', level)
    return Lack('levels', level, tuple(m for m in team if m['level'] < level))
