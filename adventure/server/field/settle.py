"""When the two trainers cannot agree: after the second disagreement a duel settles who chooses.
The joint decisions themselves are in dialogue.py.
"""
from field.awake import dozes
from field.together import AWAY
from i18n import say

REST = 'rest_together'  # both go to sleep until the same hour
SETTLE = 'settle'  # both read it: let a duel decide
HOLD = 1.1  # seconds an answer is held (web/choices.js)
QUARRELS = 2  # disagreements before that


class Settling:
    """Mixed into Field."""

    def init_settle(self):
        self.split = [None, 0]  # the decision they disagree about, and how often so far
        self.let_go = [True, True]  # each disagreement needs a fresh press
        self.pressed = [-99, -99]  # last report of a held choice
        self.settling = None  # dict(key, host, hour, duel): the decision a duel is about
        self.decider = None  # (panel key, seat, whether the friend gave way): this one chooses alone

    def disagree(self):
        """Both bars are full, on different choices."""
        host = 1 if self.listen[0] is not None else 0
        key = self.panel[host][0]
        self.split = [key, self.split[1]+1 if self.split[0] == key else 1]
        self.pledges, self.let_go = [None, None], [False, False]
        if self.split[1] < QUARRELS or self.players[0].get('ride') or self.players[1].get('ride'):
            return
        self.settling = dict(key=key, host=host, hour=self.resting if key == REST else None, duel=None)
        self.listen, self.mirror = [None, None], [None, None]
        self.ticket += 1
        for i in range(2):
            self.stop(i)
            self.panel[i] = (SETTLE, self.ticket)
            self.changes[i] += 1
            self.offered[i] = self.ticket

    def settle_panel(self, i, ticket):
        a, b = self.partner_name(1), self.partner_name(0)
        return self.story_panel(dict(
            ticket=ticket, id=SETTLE, title='一决胜负', form='', level=0,
            text=self.tide_lines(((a, '咱俩想的还是不一样。'), (b, '那我们来决胜负吧，赢的人说了算！'))),
            buttons=[['go', '来，决胜负！'], ['yield', '听你的']]))

    def settle_act(self, i, value):
        """An answer to that: fight, or let the friend choose."""
        if (not self.settling or not isinstance(value, list) or len(value) != 2
            or value[0] != self.panel[i][1]):
            return
        if value[1] == 'yield':
            return self.choose_alone(1-i, True)
        # The duel needs both of them: "go" is held by both (tick_answers).

    def tick_answers(self):
        """Both hold "let us fight", or one gives way. Who has put the controller down holds nobody up."""
        held = [p and p[1] if p and self.now-p[2] >= HOLD else None for p in self.pledges]
        for i, cmd in enumerate(held):
            if cmd == 'yield':
                return self.choose_alone(1-i, True)
        for i, cmd in enumerate(held):
            if cmd == 'go' and (held[1-i] == 'go' or not self.pledges[1-i] and self.now-self.pressed_at[1-i] >= AWAY):
                return self.settle_duel(i)

    def settle_duel(self, i):
        if any(self.fights) or any(self.results) or any(self.offline):
            return
        gone = not self.pledges[1-i]
        self.pledges = [None, None]
        self.panel[0] = self.panel[1] = None
        self.begin_trial(i, 'duel', True)
        self.settling['duel'] = self.fights[i]
        # Who has put the controller down fights without orders; `idle` until they press something.
        self.settling['idle'] = (1-i, self.now) if gone else None
        if not self.fights[i]:
            self.settling, self.split = None, [None, 0]

    def duel_settled(self, trial, outcome):
        """The duel is over. Without a winner they talk it over again."""
        if not self.settling or self.settling['duel'] is not trial:
            return
        self.settling['duel'] = None
        if self.settling.get('idle'):
            self.settling['idle'] = (self.settling['idle'][0], self.now)  # the end counted as a press of both
        if outcome in ('A', 'B'):
            self.settling['winner'] = trial.host if outcome == 'A' else 1-trial.host
        elif outcome == 'error' and self.settling.get('idle'):
            self.settling['winner'] = None  # until the page of who is not there is closed (tick_settle)
        else:
            self.settling, self.split = None, [None, 0]

    def tick_settle(self):
        if not self.settling:
            return
        idle = self.settling.get('idle')
        if idle and self.pressed_at[idle[0]] > idle[1]:
            idle = self.settling['idle'] = None  # they are back, in the duel or on the page of its result
        if any(self.offline):
            self.drop_settle()
        elif 'winner' in self.settling:
            for i in range(2):  # nobody reads the result of who is not there
                if self.results[i] and not self.results[1-i] and (idle and idle[0] == i or dozes(self, i)):
                    self.close_result(i)
            winner = self.settling['winner']
            if winner is None:
                if not any(self.results):
                    self.settling, self.split = None, [None, 0]
            elif not any(self.results) and not any(self.fights) and not any(self.panel):
                absent = bool(idle and idle[0] == winner)  # they won, and are not there to choose
                self.choose_alone(1-winner if absent else winner, absent)
        elif not self.settling['duel'] and not all(p and p[0] == SETTLE for p in self.panel):
            self.drop_settle()  # one of them walked away from it

    def drop_settle(self):
        for i, panel in enumerate(self.panel):
            if panel and panel[0] == SETTLE:
                self.panel[i] = None
                self.changes[i] += 1
        self.settling, self.split = None, [None, 0]

    def choose_alone(self, seat, gave=False):
        """Open the decision again; only this trainer's hold counts now. Whoever stands at the place
        asks again, for the story measures from there; a winner who only listened listens again.
        """
        what, self.settling = self.settling, None
        self.split, self.let_go = [None, 0], [True, True]
        self.panel[0] = self.panel[1] = None
        self.decider = (what['key'], seat, gave)
        self.pledges = [None, None]
        self.notice(1-seat, say('这次听{name}的。', name=self.partner_name(1-seat)))
        if what['hour'] is not None:
            if not self.ask_rest(seat, what['hour']):
                self.decider = None
            return
        self.ticket += 1
        self.panel[what['host']] = (what['key'], self.ticket)
        self.changes[what['host']] += 1
