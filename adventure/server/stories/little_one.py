"""A partner that stays as it is until its trainer says yes.

The smallest Magikarp of Shipwreck Bay comes along because it is small, and would be a Gyarados after its
first battle. So it carries a mark, `stays`, in the trainer's book: while that is there it gains
experience and levels as every other partner does, but keeps its form (battle/encounter.py, gain). The
mark belongs to this one creature, not to its species: a Magikarp that was caught grows as usual.

Once it has gained a level and would have grown, it asks, at a quiet moment on any road, whether it walks in
front or travels in its ball. Whoever says "a while longer" is answered, and asked again after its next level,
or at the highest level on another day. As long as it is small, its easter egg at the lake (lake_carp.py) is
possible.
"""
from battle.encounter import gain
from creatures.field_data import LINES
from field.awake import awake
from field.rewards import growth_row, result_id
from world.regions import OUTDOORS

ASKS = 'little_one'  # the talk
SMALL = {'bay_carp': 'magikarp'}  # {the story it comes from: its form while it is small}
MARK = 'stays'  # [level, day] when it came along or last asked
STILL = 1.5  # seconds the trainer has stood still before it asks
NAME = '小鲤鱼王'
# What it does when it may stay small, and when it comes back to ask.
LATER = '它好像也不急，还在你身边待着。', '精灵球安静下来，它好像也不急。'
NEXT, TOMORROW = '等它再长一级，会再来问你。', '过一天，它会再来问你。'
SHOWN = 30  # seconds for which the browser may still show how it grows


class LittleOne:
    """Mixed into LakeStory."""

    def init_little_one(self):
        self.little_still = [None, None]  # by seat: (place, since when)
        self.little_grown = [None, None]  # by seat: dict(id, growth), and until when: how it grew just now

    def little_wants(self, i, n):
        """The form this partner would have by now, or None when it is not one that asks."""
        m = self.books[i][n]
        if m.get(MARK) is None:
            return None
        grown = gain({k: v for k, v in m.items() if k != MARK}, 0, LINES[m['key']], self.level_cap(i))['form']
        return grown if grown != m['form'] else None

    def little_due(self, m):
        level, day = m[MARK]
        return m['level'] > level or m.get('next') is None and self.egg_morning() != day

    def little_quiet(self, i):
        """Whether nothing else goes on around this trainer."""
        p = self.players[i]
        was = self.little_still[i]
        if not was or was[0] != p['pos']:
            self.little_still[i] = (list(p['pos']), self.now)
            return False
        from stories.registry import hooks  # which imports the stories
        z = p['region']
        return bool(self.now-was[1] >= STILL and z < OUTDOORS and awake(self, i) and self.egg_free(i) and self.egg_calm()
                    and not self.in_menu(i) and self.unseen[i] <= self.now and not self.rest[i] and not self.invite
                    and not any(self.fights) and not any(self.results) and not self.hushed(i)
                    and not any(tense(self, z) for tense in hooks('tense')))

    def little_asks(self, i):
        """The place in the book of the partner that asks this trainer now, or None: first the one in front."""
        front = self.players[i]['slot']
        return next((n for n in (front, *(n for n in self.party[i] if n != front))
                     if self.books[i][n].get(MARK) is not None and self.little_due(self.books[i][n])
                     and self.little_wants(i, n)), None)

    def tick_little_one(self):
        for i in range(1 if self.solo else 2):
            for m in self.books[i]:
                # Also in rooms from before there was a mark.
                if SMALL.get(m.get('bond')) == m['form'] and MARK not in m:
                    m[MARK] = [m['level'], self.egg_morning()]
                    self.want_save = True
            n = self.little_asks(i)
            if n is None:
                self.little_still[i] = None
            elif self.little_quiet(i):
                self.open_talk(i, ASKS)
                # Between the two of them: the friend is not drawn in (tick_dialogue in field/dialogue.py).
                self.heard.add((ASKS, str(self.little_point(i, self.ticket)['text'])))

    def little_point(self, i, ticket):
        # While the page is open nothing changes in the party, so it is still the same one.
        front = self.page(ticket, lambda: self.little_asks(i) in (None, self.players[i]['slot']), 'little')
        return self.story_panel(dict(ticket=ticket, id=ASKS, title=NAME, text=self.tide_lines([
            (NAME, '（扑腾）'), ('旁白', '小鲤鱼王一直抬头看着你。它好像想长大了。' if front else
                                 '小鲤鱼王的精灵球晃个不停。它好像想长大了。')]),
            buttons=[['grow', '好，长大吧'], ['stay', '再小一阵子']], form='', level=0))

    def little_answers(self, i, cmd):
        if self.pressing not in (None, i):
            return  # a friend who listens does not decide it: it asks again
        n = self.little_asks(i)
        if n is None:
            return
        before, form = self.books[i][n], self.little_wants(i, n)
        self.want_save = True
        if cmd != 'grow':
            before[MARK] = [before['level'], self.egg_morning()]
            self.tell(i, ((NAME, '（扑腾扑腾）'), ('旁白', LATER[n != self.players[i]['slot']]),
                          ('旁白', TOMORROW if before.get('next') is None else NEXT)), NAME, both=False)
            return
        after = {k: v for k, v in dict(before, form=form).items() if k != MARK}
        self.settle_growth(i, n, before, after)
        self.little_grown[i] = dict(id=result_id(), growth=[growth_row(n, before, after, False, True)]), self.now+SHOWN
        self.changes[i] += 1

    def little_put_off(self, i):
        """The page was closed without an answer: the same as "a while longer"."""
        if self.panel[i] and self.panel[i][0] == ASKS and self.listen[i] is None:
            self.little_answers(i, 'stay')

    def little_view(self, i):
        """What the browser shows once (evolve in web/field/crew.js)."""
        grown = self.little_grown[i]
        return grown[0] if grown and self.now < grown[1] else None
