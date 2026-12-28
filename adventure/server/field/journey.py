"""The adventure of two trainers in the shared field: the state of a new game, put together from
one module for each kind of rule. The stories themselves are in stories/.
"""
from random import Random

from creatures.field_data import FORMS
from field.challenges import Challenges
from field.gym_staff import GymStaff
from field.panels import Panels
from field.party import Party
from field.points import Points
from field.rewards import Rewards
from field.trails import Trails
from field.trip import Trip
from field.weather import Weather
from i18n import say


class Expedition(Weather, Trails, Points, Panels, Challenges, GymStaff, Rewards, Party, Trip):
    """Mixed into Field."""

    def init_journey(self, seed):
        self.eco = Random(seed)
        self.party = [[0], [0]]
        for p in self.players:
            p.update(shiny=False, scale=1)
        self.flags = {}
        self.seen = [{}, {}]
        self.log = [[say('在潮汐镇领到了{mon}。', mon=FORMS[b[0]['key']])] for b in self.books]
        self.stats = [dict(wins=0, losses=0, duels=0, coops=0, rescues=0, battles=0)
                      for _ in range(2)]
        self.panel = [None, None]
        self.offline = [False, False]
        self.invite = None
        self.asked_on = 0, (), 0  # the last invitation: ticket, the pages it was asked on, when
        self.refused = None  # (which battle, until when) the friend did not want to come along
        self.init_together()
        # After a rival invitation is declined or expires, a new one waits 30 seconds. The client
        # hides the action button by the same value (duelWait).
        self.duel_cool = 0
        self.markers = [None, None]
        self.next_ai = 120
        self.init_weather(seed)
        self.visited = [[9], [9]]
        self.busy_sites = set()
        self.tries = {}  # Place -> consecutive losses
        self.won_at = [None, None]  # (gym, where the trainer stood when they beat it), until they move
        self.ticket = 0
        self.ambush = {}
        # Only read from old saves: when the bridge would have been finished (north_load)
        self.build_at = 0
        self.next_search = [0, 0]
        self.lurk = [None, None]
        self.staff_approach = [None, None]
        self.staff_retry = [{}, {}]
        self.keepsakes = [[], []]
        self.init_release()
        self.start_weather()
        for m in self.wild.values():
            self.give_traits(m)
