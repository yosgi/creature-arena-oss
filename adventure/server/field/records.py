"""What the two trainers have done, kept as one story.

The team plays one adventure: a place one of them settled is settled for both, and what a story
needs may lie in either bag. The records are still stored once per trainer (saves keep their
format), so everything that belongs to the story is written through the helpers here. In solo play
the second seat is the AI companion; it keeps its own record.
"""
from activities.life import ITEMS
from battle.trainers import rival_name
from field.interact import CLUE_HALVES
from i18n import say
from world import seas
from world.places import AFTER, SPOTS

# Entries of `seen` that stay with one trainer: their own partners, talks, tips and presents.
PERSONAL = {'firstDuel', 'evolution', 'shared', 'chestnut', 'north_more', 'north_ball',
            'valley_flower', 'valley_stroked'}
PERSONAL_KINDS = ('caught:', 'card:', 'skilltip:', 'evidence:', 'sea:', 'told:', 'met:', 'spoke:')
WON = '胜利'


def personal(key):
    return key in PERSONAL or key.startswith(PERSONAL_KINDS)


class Records:
    """Mixed into Field."""

    def team(self, i):
        """The seats that share the story with trainer i, i first."""
        return [i] if self.solo else [i, 1-i]

    def mark(self, i, key, value):
        """Write a step of the story down for the whole team."""
        for seat in self.team(i):
            if value == WON or self.seen[seat].get(key) != WON:
                self.seen[seat][key] = value

    def find(self, i, room):
        """Trainer i searched a room."""
        for seat in self.team(i):
            self.finds[seat].add(room)

    def reach(self, i, z):
        """Trainer i set foot in a zone, which puts it on the map of both."""
        for seat in self.team(i):
            if z not in self.visited[seat]:
                self.visited[seat].append(z)

    def tell_team(self, i, key, free, tell):
        """A scene that plays once: for trainer i and, on the same map, for the friend as well.
        A friend who is busy right there sees it a moment later; one who is elsewhere does not get
        it replayed on arrival.
        """
        self.seen[i][key] = 1
        self.want_save = True
        tell(i, key)
        for j in self.team(i)[1:]:
            here = not self.offline[j] and self.players[j]['region'] == self.players[i]['region']
            if key in self.seen[j] or here and not free(j):
                continue
            self.seen[j][key] = 1
            if here:
                tell(j, key)

    # Things in the bags.
    def team_has(self, i, item):
        """How many of an item the team carries together."""
        return sum(self.life.bags[seat].get(item, 0) for seat in self.team(i))

    def team_take(self, i, item, count, told=''):
        """Use up items, the trainer's own first, then the friend's. False when both together do
        not have enough; then nothing is taken. told: what a friend whose things were used hears, for a
        moment that a count would spoil.
        """
        if self.team_has(i, item) < count:
            return False
        if self.pressing is not None and not self.solo:
            i = self.pressing  # who gives it, in a talk that the friend began
        for seat in self.team(i):
            used = min(count, self.life.bags[seat].get(item, 0))
            if used:
                self.life.bags[seat][item] -= used
                count -= used
                if seat != i:  # whoever stands beside sees it; the others have to be told
                    tell = self.notice if seat in self.witnesses(i) else self.big
                    tell(seat, told or say('好友用了你背包里的{item} ×{qty}。', item=ITEMS[item][0], qty=used))
        self.want_save = True
        return True

    def share_win(self, trial):
        """A win at a place counts for a friend who was not in that battle, badge included. The
        prize and the experience stay with those who fought.
        """
        key = trial.site['id']
        for j in self.team(trial.host)[1:]:
            if (j in trial.seats or self.seen[j].get(key) == WON
                or self.ch5_partner_blocked(trial.host, key)):
                continue
            self.seen[j][key] = WON
            name, badge = rival_name(trial.site), trial.site.get('badge')
            line = (say('好友赢下了{name}，{badge}也有你一枚。', name=name, badge=badge) if badge
                    else say('好友打赢了{name}。', name=name))
            if badge:
                self.refresh_caps(j)
            self.record(j, line)
            self.notice(j, line)
            if key in AFTER:
                self.record(j, AFTER[key])
            self.want_save = True

    def settle_records(self):
        """Older saves kept two separate stories. Join them once: nobody loses anything, and
        presents and partners of the story only one of the two had are given to the other.
        """
        if self.solo:
            return
        a, b = self.seen
        badges = [self.badge_count(i) for i in (0, 1)]
        for mine, other in ((a, b), (b, a)):
            for key, value in list(other.items()):
                if key.startswith('sea:') and key not in mine:
                    find = seas.FIND.get(key[4:])
                    seat = 0 if mine is a else 1
                    mine[key] = value
                    if find:
                        self.stow(seat, find['item'], find['count'])
                        if find['page']:
                            self.keep(seat, 'sea_'+find['id'], find['page'], find['text'])
                elif key.startswith('evidence:') and key not in mine:
                    halves = CLUE_HALVES.get(key[9:])
                    if halves:
                        mine[key] = halves[0 if mine is a else 1]
                elif key.startswith('trail:'):
                    mine[key] = max(value, mine.get(key, 0))
                elif not personal(key) and (key not in mine or value == WON):
                    mine[key] = value
        for rows in (self.finds, self.signs):
            rows[0] |= rows[1]
            rows[1] |= rows[0]
        for i in (0, 1):
            self.visited[i] += [z for z in self.visited[1-i] if z not in self.visited[i]]
            if self.badge_count(i) > badges[i]:
                self.refresh_caps(i)
        self.settle_partners()


assert not any(personal(key) for key in SPOTS)
