"""Who speaks in a talk: one rule for every story.

The lines of a story belong to both trainers ('A' and 'B'). A friend who is not there says nothing: somebody
offline, on another map, too far away to hear it, or with the controller put down. Then the reader says other
words (`alone`), or, where there are none, the friend's lines as well.
"""
from math import dist

from field.awake import dozes
from field.together import WITNESS
from i18n import say


class Cast:
    """Mixed into Field."""

    def friend_joins(self, i, ticket=None, far=WITNESS):
        """Whether the friend takes part in what trainer i reads. ticket: of a page that stays as it was when
        it was opened, whoever comes or goes meanwhile."""
        if self.solo:
            return True
        kept = self.__dict__.setdefault('joined_talks', {})  # rooms from before have none
        if ticket is not None and (i, ticket) in kept:
            return kept[i, ticket]
        j = self.company(i)
        joins = (j is not None and not dozes(self, j)
                 and dist(self.players[i]['pos'], self.players[j]['pos']) <= far)
        if ticket is not None:
            for old in [k for k in kept if k[1] < ticket-8]:
                del kept[old]
            kept[i, ticket] = joins
        return joins

    def cast_lines(self, i, rows, alone=None, pair=None, ticket=None):
        """The rows for who is there. alone: other words for when the friend is not; '*' is the reader, '~' the
        friend, {mate} the friend's name. pair: whether the friend takes part, when the story knows better."""
        if self.friend_joins(i, ticket) if pair is None else pair:
            return tuple(rows)
        me, mate = 'AB'[i], 'AB'[1-i]
        names = {'*': me, '~': mate, 'A': me, 'B': me}
        return tuple((names.get(who, who), say(line, mate=self.partner_name(i)) if '{mate}' in line else line)
                     for who, line in alone or rows)
