"""What the two read around the sleeping Snorlax: the talks beside it, the hints, the result of each
way, and the cart at the ranch (stories/meadow.py). The words are in meadow_data.py.

A talk keeps its words while it is open: another talk, an hour or a change of the weather must not
exchange a page that someone is reading.
"""
from math import dist

from field.together import WITNESS
from i18n import say
from stories.meadow_folk import PU
from stories.meadow_data import (AGAIN, AGAIN_ALONE, FLUTE, FLUTE_EASY, FLUTE_PUSHED, HINTS, HINTS_ALONE, IDEAS, IDEAS_ALONE, LULLABY_ONE,
                                 MEADOW, NAPPING, NOTE, RESULT, RESULT_ALONE, SLEEPING, THINK, THINK_ALONE, THINK_FAR, THINK_FLUTE,
                                 THINK_FLUTE_ALONE,
                                 UP_LINES, WAITS_AT, XIAOSUI, XIAOSUI_AGAIN, swapped)
from stories.meadow_flour import SLEEPS, SLEEPS_HER, TROUBLE

CART_SPOT = 'mead_cart'  # the flour cart at the ranch, on the day it arrived
FED = 'mead_fed'


class MeadowWords:
    """Mixed into Field."""

    def init_words(self):
        self.mead_again = 0
        self.mead_pages = {}  # (ticket, part) -> the words of this talk

    # ---- Who is there to say it ----
    def mead_pair(self, i):
        """Whether the friend stands near enough to join in. A talk is read by both wherever they are on
        the meadow, but only who is there can point at something."""
        j = self.company(i)
        return self.solo or j is not None and dist(self.players[i]['pos'], self.players[j]['pos']) <= WITNESS

    def mead_cast(self, i, rows, alone=None, pair=None):
        """The rows for who is there. alone: other words for when the friend is not; without them the
        lines of the friend, who only asks and answers then, are spoken by this trainer."""
        if self.mead_pair(i) if pair is None else pair:
            return tuple(rows)
        me, mate = 'AB'[i], 'AB'[1-i]
        names = {'*': me, '~': mate, 'A': me, 'B': me}
        return tuple((names.get(who, who), say(line, mate=self.partner_name(i)) if '{mate}' in line else line)
                     for who, line in alone or rows)

    def untold(self, i, ticket, name, *same):
        """Whether this talk tells `name` in full (told_long in field/dialogue.py): somebody who reads it
        has not heard it to the last page. same: other talks in which one hears the same."""
        names = self.tells_long(ticket)  # one long talk at a time
        return (not names or name in names) and self.told_long(i, name, ticket, *same)

    def page(self, ticket, choose, part=''):
        """The words of this talk, chosen when it is read for the first time."""
        ticket = ticket, part
        if ticket not in self.mead_pages:
            rows = choose()
            # A few more than the open ones, since a friend may still turn to a page just closed.
            reading = {p[1] for p in self.panel if p}
            old = [t for t in self.mead_pages if t[0] not in reading][:-28]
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

    def road_intro(self, i, ticket):
        """The long talk of this page, or '': with Xiaosui, who tells her trouble, or with her note."""
        name = self.page(ticket, lambda: SLEEPS_HER if self.road_xiaosui_here() else SLEEPS, 'who')
        return name if self.untold(i, ticket, name, SLEEPS, SLEEPS_HER) else ''

    def road_rows(self, i, intro):
        if intro:
            told = all(self.heard_long(n, TROUBLE) for n in self.readers(i, intro))
            who = tuple(('小穗', line) for line in (XIAOSUI_AGAIN if told else XIAOSUI)) if intro == SLEEPS_HER else NOTE
            far = THINK_FAR if self.company(i) is not None and not self.fights[1-i] else ()
            return SLEEPING+who+self.mead_cast(i, THINK, far+THINK_ALONE)
        n = self.mead_again % len(AGAIN)
        return self.mead_cast(i, AGAIN[n], AGAIN_ALONE[n])

    def road_think(self, i, key):
        """Something else than a battle: the friend says what could wake it, one idea after the other."""
        if key != 'road' or 'road' in self.flags:
            return
        if self.flute_told():
            rows, alone = THINK_FLUTE, THINK_FLUTE_ALONE
        else:
            n = self.folk_next(i, 'ideas') % len(IDEAS)
            rows, alone = IDEAS[n], IDEAS_ALONE[n]
        self.tell(i, self.mead_cast(i, rows, alone), '卡比兽', both=self.mead_pair(i) and self.company(i) is not None)

    def road_step(self, i):
        """How much the two know about waking it (STEPS), or None before they have met it."""
        flags = self.flags
        if 'flute' in flags:
            if f'mead_news:{PU}:found' in flags:
                return 'play'
            if f'mead_news:{PU}:his' in flags:  # he knew it before they had met Snorlax
                return 'try' if 'meadow_met' in flags else None
            return 'his' if self.pu_known() else 'whose'
        if self.flute_told():
            return 'told'
        if 'meadow_met' not in flags:
            return None
        return 'crumbs' if self.team_has(i, 'bread') else 'met'

    def pu_known(self):
        return 'mead_met:'+PU in self.flags

    def road_hint(self, i, kind):
        """What the flute or the bread in a bag is good for."""
        mine = kind == 'flute' or self.life.bags[i].get('bread', 0) > 0
        if self.solo:
            return ('A' if kind == 'flute' else 'B', HINTS[kind])
        if self.mead_pair(i) or not mine:
            return ('AB'[1-i if mine else i], HINTS[kind])
        return ('AB'[i], HINTS_ALONE[kind])

    def road_dress(self, i, point):
        key = point['id']
        if not self.tide_story['active']:
            return point
        cmds = {cmd for cmd, _ in point['buttons']}
        if key == 'flute':
            point['text'] = self.tide_lines(FLUTE)
        elif key == 'road' and 'road' not in self.flags:
            intro = self.road_intro(i, point['ticket'])
            rows = self.page(point['ticket'], lambda: self.road_rows(i, intro), intro)
            if not intro:
                hint = self.road_hint(i, 'flute') if 'help' in cmds else self.road_hint(i, 'bread') if 'snack' in cmds else None
                rows += (hint,) if hint else ()
            point['text'] = self.tide_lines(rows)
            if not {'snack', 'help'} & cmds and len(point['buttons']) < 4:
                point['buttons'] = point['buttons']+[['mead_think', '先想想别的办法']]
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

    def result_rows(self, i):
        """What the three say once the road is free (panel meadow_result)."""
        way, rows = self.road_way(), RESULT[self.road_way()]
        seen = self.mead_watched
        if way in RESULT_ALONE and not (self.solo or (self.mead_pair(i) if seen is None else 1-i in seen)):
            return self.mead_cast(i, rows, RESULT_ALONE[way], False)
        if way == 'flute':
            pushed = self.flags.get('mead_tried', '')
            if not set('AB') & set(pushed):  # nobody, or an old save that does not say who
                return tuple((who, FLUTE_EASY if line == FLUTE_PUSHED else line) for who, line in rows)
            if 'A' not in pushed:
                return swapped(rows)
        drawn = [seat for seat in (0, 1) if self.hair(seat)]
        if way == 'lullaby' and len(drawn) == 1:
            return tuple(('AB'[drawn[0]] if who == '*' else who, line) for who, line in LULLABY_ONE)
        return rows

    def road_panel(self, i, key, ticket):
        if key == CART_SPOT:
            rows = (('旁白', '十二袋面粉，到了十一袋半。漏的那半袋，从草原一直画到这里。'),
                    ('B', '有一只麻雀跟着来了。它现在是白的。'))
            return self.story_panel(dict(ticket=ticket, id=key, title='面粉车', buttons=[], form='', level=0,
                                         text=self.tide_lines(self.mead_cast(i, rows))))
        return self.folk_panel(i, key, ticket)
