"""What the two read around the sleeping Snorlax: the talks beside it, the hints, the result of each
way, and the cart at the ranch (stories/meadow.py). The words are in meadow_data.py.

A talk keeps its words while it is open: another talk, an hour or a change of the weather must not
exchange a page that someone is reading.
"""
from stories.meadow_data import (AGAIN, FLUTE, FLUTE_EASY, FLUTE_PUSHED, HINTS, LULLABY_ONE, MEADOW,
                                 NAPPING, NOTE, RESULT, SLEEPING, THINK, UP_LINES, WAITS_AT, XIAOSUI)
from stories.meadow_flour import TOLD

CART_SPOT = 'mead_cart'  # the flour cart at the ranch, on the day it arrived
FED = 'mead_fed'


class MeadowWords:
    """Mixed into Field."""

    def init_words(self):
        self.mead_intro = None  # ticket of the talk that tells everything
        self.mead_again = 0
        self.mead_pages = {}  # ticket -> the words of this talk

    def page(self, ticket, choose):
        """The words of this talk, chosen when it is read for the first time."""
        if ticket not in self.mead_pages:
            rows = choose()
            # A few more than the open ones, since a friend may still turn to a page just closed.
            reading = {p[1] for p in self.panel if p}
            old = [t for t in self.mead_pages if t not in reading][:-7]
            self.mead_pages = {t: page for t, page in self.mead_pages.items() if t not in old}
            self.mead_pages[ticket] = rows
        return self.mead_pages[ticket]

    def road_xiaosui_here(self):
        return self.life.residents[WAITS_AT].z == MEADOW and not self.life.night(self.now)

    def road_clues(self, i, text, buttons, found):
        if self.team_has(i, 'bread') >= 1:
            buttons.append(['snack', '给它一份蜂蜜面包'])
        if found:
            buttons.append(['help', '吹响竹笛'])
        return text

    def road_rows(self, ticket):
        if self.mead_intro == ticket:
            who = ()
            if TOLD not in self.flags:
                who = NOTE
                if self.road_xiaosui_here():
                    who = tuple(('小穗', line) for line in XIAOSUI)
                    self.flags[TOLD] = '1'
                    self.want_save = True
            return SLEEPING+who+THINK
        return AGAIN[self.mead_again % len(AGAIN)]

    def road_dress(self, i, point):
        key = point['id']
        if not self.tide_story['active']:
            return point
        cmds = {cmd for cmd, _ in point['buttons']}
        if key == 'flute':
            point['text'] = self.tide_lines(FLUTE)
        elif key == 'road' and 'road' not in self.flags:
            rows = self.page(point['ticket'], lambda: self.road_rows(point['ticket']))
            if self.mead_intro != point['ticket']:
                hint = HINTS['flute'] if 'help' in cmds else HINTS['bread'] if 'snack' in cmds else None
                rows += (hint,) if hint else ()
            point['text'] = self.tide_lines(rows)
            # A talk has four keys at most (web/choices.js).
            if {'snack', 'help'} <= cmds or len(point['buttons']) > 4:
                keep = ('snack', 'help', 'coop') if not self.solo and not self.offline[1-i] else (
                    'snack', 'help', 'coop', 'fight')
                point['buttons'] = [b for b in point['buttons'] if b[0] in keep]
            if self.lullaby_on():
                point['buttons'] = []  # the song decides now: Snorlax is not woken twice
        elif key == 'road':
            way = self.road_way()
            point['text'] = self.tide_lines(self.page(
                point['ticket'], lambda: (UP_LINES if way in UP_LINES and self.road_awake() else NAPPING)[way]))
            if FED not in self.flags and self.team_has(i, 'bread'):
                point['buttons'] = ([['mead_snack', '给它带了面包']]
                                    + [b for b in point['buttons'] if b[0] != 'recommend'])
        return point

    def result_rows(self):
        """What the three say once the road is free (panel meadow_result)."""
        way, rows = self.road_way(), RESULT[self.road_way()]
        if way == 'flute' and 'mead_tried' not in self.flags:
            return tuple((who, FLUTE_EASY if line == FLUTE_PUSHED else line) for who, line in rows)
        drawn = [seat for seat in (0, 1) if self.hair(seat)]
        if way == 'lullaby' and len(drawn) == 1:
            return tuple(('AB'[drawn[0]] if who == '*' else who, line) for who, line in LULLABY_ONE)
        return rows

    def road_panel(self, i, key, ticket):
        if key == CART_SPOT:
            return self.story_panel(dict(
                ticket=ticket, id=key, title='面粉车', buttons=[], form='', level=0, text=self.tide_lines((
                    ('旁白', '十二袋面粉，到了十一袋半。漏的那半袋，从草原一直画到这里。'),
                    ('B', '有一只麻雀跟着来了。它现在是白的。')))))
        return self.folk_panel(i, key, ticket)
