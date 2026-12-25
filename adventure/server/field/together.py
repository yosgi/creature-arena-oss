"""Two trainers explore the same map. Whoever leaves takes a friend nearby along, and turns back
while the friend is far away or busy.
"""
from math import dist

from i18n import say
from stories import scenes
from world.regions import OUTDOORS, TILE

NEAR = 10*TILE  # close enough to leave together
WITNESS = 7*TILE  # close enough to see and hear the same thing
CHAT = 3*TILE  # close enough to join in the small talk of a resident
IDLE = 1.5  # seconds without a press after which a trainer only stands there
HELP = 'help_friend'  # panel: what a trainer thinks while the friend fights
# Talks and battles wait while the friend fights: the story is for both, and one battle at a time
# is enough for the computer. Walking, gathering and fishing go on.
WAITS = ('site', 'challenge', 'duel', 'buy', 'rest', 'search')
WAITING_KINDS = ('spot', 'talk', 'counter', 'inspect', 'gym', 'sign')
AWAY = 60  # seconds without a press after which a friend has put the controller down
BACK_TIME = .9  # how long a trainer walks back on their own from an exit


class Together:
    """Mixed into Field."""

    def witnesses(self, i, far=WITNESS):
        """i and the friend standing close enough to see the same thing, unless in a battle."""
        j = self.company(i)
        if (j is None or self.fights[j] or self.results[j] or self.players[j].get('battling')
            or dist(self.players[i]['pos'], self.players[j]['pos']) > far):
            return [i]
        return [i, j]

    def beside_chat(self, i):
        """The friend who hears the small talk i has with a resident: only one who stands beside them
        and does nothing else. It stops nobody who is on their way or about to fish; a story does
        (tick_dialogue)."""
        for j in self.witnesses(i, CHAT)[1:]:
            if (not self.players[j].get('moving') and not self.walk_to[j]
                and self.now-self.pressed_at[j] >= IDLE):
                return j
        return None

    def share(self, i, text, cue=None):
        """A small find or remark for i and a friend beside them."""
        for seat in self.witnesses(i):
            self.notice(seat, text, cue)

    def company(self, i):
        """The friend who has to come along, or None: solo play moves the companion itself, and an
        absent friend, or one who is on another map already, holds nobody up.
        """
        j = 1-i
        if self.solo or self.offline[i] or self.offline[j]:
            return None
        return j if self.players[j]['region'] == self.players[i]['region'] else None

    def leaving(self, i, far=False):
        """Seats that leave this map with trainer i, or None when the friend cannot come now.
        Fast travel (far) picks the friend up wherever they are.
        """
        if self.solo:
            return [0, 1]
        j = self.company(i)
        if j is None:
            return [i]
        if not far and self.rider_mate(i) == j:
            return [i, j]  # both on one mount
        if self.listen[j] == i:
            self.hush(j)  # it was listening to the very talk that leads away
        p, q = self.players[i], self.players[j]
        if self.wake(j):
            return [i, j]
        if self.busy(j, include_walk=False) or self.held(j) or scenes.cuts(self, i):
            self.notice(i, say('{name}还在忙，等等再一起走吧。', name=self.partner_name(i)))
            return None
        if not far and p['region'] < OUTDOORS and dist(p['pos'], q['pos']) > NEAR:
            self.notice(i, say('{name}还在那边等我，回去叫上再一起走。', name=self.partner_name(i)))
            self.notice(j, say('{name}在出口等你，一起走吧。', name=self.partner_name(j)))
            return None
        return [i, j]

    def wake(self, j):
        """Whether a friend who has put the controller down comes along whatever they had open."""
        if (self.now-self.pressed_at[j] < AWAY or self.fights[j] or self.held(j)
            or self.players[j].get('battling')):
            return False
        if self.results[j]:
            self.close_result(j)
        if self.panel[j]:
            self.hush(j)
        return True

    # ---- The friend is fighting ----
    def mate_fights(self, i):
        """Whether the friend is in a battle this trainer has no part in."""
        j = 1-i
        return bool(not self.solo and not self.offline[i] and not self.offline[j]
                    and not self.fights[i] and not self.results[i]
                    and (self.fights[j] or self.results[j]
                         and self.now-self.pressed_at[j] < AWAY
                         and self.players[i]['region'] == self.players[j]['region']))

    def waits(self, i, action, value):
        """Whether this action has to wait for the friend's battle; the trainer says so then."""
        if (not self.mate_fights(i)
            or not (action in WAITS or action == 'interact'
                    and (value in ('inspect', 'counter')
                         or isinstance(value, dict) and 'talk' in value))):
            return False
        self.think_of_friend(i)
        return True

    def think_of_friend(self, i):
        if self.panel[i]:
            return
        self.stop(i)
        self.ticket += 1
        self.panel[i] = (HELP, self.ticket)
        self.changes[i] += 1

    def help_panel(self, i, ticket):
        name, me = self.partner_name(i), self.partner_name(1-i)
        if self.wild_fight(i):
            line, buttons = say('{name}还在战斗呢，我去帮忙吧！', name=name), [['help', '去帮忙']]
        elif self.fights[1-i]:
            line, buttons = say('{name}还在战斗呢，等打完再说吧。', name=name), []
        else:
            line, buttons = say('等{name}收拾好，再一起来吧。', name=name), []
        return self.story_panel(dict(
            ticket=ticket, id=HELP, title=me, form='', level=0,
            buttons=buttons, text=self.tide_lines(((me, line),))))

    def help_act(self, i, action, value):
        ticket, self.panel[i] = self.panel[i][1], None
        self.changes[i] += 1
        fight = self.wild_fight(i)
        if action == 'resolve' and fight and value == [ticket, 'help']:
            if not self.players[i].get('ride'):
                self.come_over(1-i)
            self.enter_wild(i, fight)

    def tick_help(self):
        for i, panel in enumerate(self.panel):
            if panel and panel[0] == HELP and not self.mate_fights(i):
                self.panel[i] = None
                self.changes[i] += 1

    def get_off(self, i):
        """Off any mount at once, before the trainer appears somewhere else."""
        ride = self.players[i].get('ride')
        if self.steed_kind(ride):
            self.steed_end(i, False)
        elif ride:
            self.players[i].pop('ride')

    def turn_back(self, i):
        """After a refused exit the trainer walks back to where they came from. The exit stays armed:
        whoever keeps pushing is turned back again instead of slipping past it.
        """
        start = self.exit_from[i]
        self.stop(i)
        self.exit_used[i] = self.players[i]['region']
        if start and not self.players[i].get('ride'):
            self.paths[i] = [list(start)]
            self.back_until[i] = self.now+BACK_TIME
