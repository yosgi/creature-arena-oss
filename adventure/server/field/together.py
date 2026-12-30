"""Two trainers explore the same map. Whoever leaves takes a friend nearby along. One who
is further away or busy is told and answers with one press; until then the trainer turns back.
"""
from math import dist

from i18n import say
from stories import scenes
from world.places import place_name
from world.regions import TILE

NEAR = 6*TILE  # close enough to leave together
WAITING = 8*TILE  # so far may one who waits for the friend walk about
SAY_AGAIN = 5  # seconds between two remarks to a trainer who keeps pushing against an exit
ASK_AGAIN = 10  # seconds without the question after the friend asked to wait
TOLD = 8  # seconds that this may be asked again is on the screen
SILENT = 12  # seconds a friend has the question on the screen before the next press takes both along
AFRESH = 6  # of them, that many are left at least to a friend who was busy meanwhile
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
    following = None  # the trainer whose friend has just agreed to come along
    returning = None  # who came back last after a lost connection, until both are on one map
    promised = False  # whether that trainer has read that it takes a moment
    fetched = None  # a friend who is taken along asleep, so to speak

    def init_together(self):
        self.departing = [None, None]  # who stands at an exit and waits for the friend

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

    def leaving(self, i, to, go, far=False):
        """Seats that leave this map with trainer i, or None when the friend cannot come now. Every
        door, exit and journey has one rule: a friend beside them comes along; one further away is
        told first, and comes with one press (answer_departing) or on foot. go: (name of a method, its
        values) does it again then; no function, for the room is copied (rooms/rewind.py). far: fast
        travel, which leaves a shared mount behind.
        """
        if self.solo:
            return [0, 1]
        if self.gathers(i):
            self.stays[i] = self.now  # the line about the talk that waits says so (gather_view)
            return None
        j = self.company(i)
        if j is None:
            return [i]
        if not far and self.rider_mate(i) == j:
            return [i, j]  # both on one mount
        if self.listen[j] == i:
            self.hush(j)  # it was listening to the very talk that leads away
        both, name = [i, j], self.partner_name(i)
        self.fetched = None
        if self.wake(j):
            self.fetched = j
            return both
        busy = self.busy(j, include_walk=False) or self.held(j) or scenes.cuts(self, i)
        if self.following == i and not busy:
            return both
        asked, theirs = self.departing[i], self.departing[j]
        # Who asked to wait is waited for, and not asked again at every push against the exit.
        waits = asked and asked['to'] == to and self.now-asked.get('refused', -99) < ASK_AGAIN
        if asked and not waits and asked.pop('refused', None) is not None:
            asked.update(shown=0, at_time=self.now)  # asked anew, with the whole time to answer
        if not busy and asked and asked['to'] == to and self.unanswered(asked):
            self.fetched = j
            return both
        if not busy and (dist(self.players[i]['pos'], self.players[j]['pos']) <= NEAR
                         or theirs and theirs['to'] == to):  # they were about to go there themselves
            return both
        if not asked or asked['to'] != to:
            self.ticket += 1
            asked = dict(ticket=self.ticket, to=to, shown=0, at_time=self.now, said=-9)
        again = self.now-asked['said'] < SAY_AGAIN
        self.departing[i] = dict(asked, go=go, at=list(self.players[i]['pos']),
                                 said=asked['said'] if again else self.now)
        if not again:
            self.notice(i, say('{name}在钓鱼呢，等收了竿再一起走吧。' if self.life.lines[j] else
                               '{name}还在忙，等等再一起走吧。' if busy else
                               '{name}说等一下，过一会儿再喊吧。' if waits else '已经喊了{name}，跟上来就一起走。', name=name))
        return None

    @staticmethod
    def unanswered(asked):
        """Whether the friend had the question before them long enough: nobody waits for ever."""
        return 'refused' not in asked and asked['shown'] >= SILENT

    def tick_departing(self):
        """Nobody waits any more once the trainer has walked away from there or something else began."""
        for i, asked in enumerate(self.departing):
            if not asked:
                continue
            if self.company(i) is None or self.fights[i] or self.results[i]:
                self.departing[i] = None
            elif not self.still_there(i, asked):
                self.call_off(i, asked)
            else:
                if self.occupied(1-i):
                    # Whoever was busy reads it anew afterwards and gets some seconds to answer.
                    asked['shown'], asked['kept'] = min(asked['shown'], SILENT-AFRESH), True
                elif told := self.departing_view(1-i):
                    if asked.pop('kept', None):
                        self.notice(1-i, told['text'])
                    asked['shown'] += self.now-asked['at_time']
                asked['at_time'] = self.now

    def occupied(self, j):
        """Whether this trainer reads, fights or does something that must not be cut short."""
        return bool(self.busy(j, include_walk=False) or self.held(j))

    def still_there(self, i, asked):
        """Whether the trainer who waits for the friend is still where the journey begins."""
        name, *values = asked['go']
        if name == 'warp' and not values[-1]:
            return self.beside_sign(i)
        return dist(asked['at'], self.players[i]['pos']) <= WAITING

    def call_off(self, i, asked):
        """The trainer left the exit or the signpost: both read that nobody sets out now."""
        self.departing[i] = None
        if 'refused' not in asked:
            self.notice(i, '先不出发了，想走的时候再来吧。')
            self.notice(1-i, say('{name}先不出发了。', name=self.partner_name(1-i)))

    def departing_view(self, j):
        """What the friend is told and may answer with one press, or None."""
        i, asked = 1-j, self.departing[1-j]
        if (not asked or 'refused' in asked or self.panel[j] or self.fights[j] or self.results[j]
                or scenes.cuts(self, i)):
            return None
        return dict(ticket=asked['ticket'], text=say('{name}要出发去{place}了', name=self.partner_name(j),
                                                     place=place_name(asked['to'])))

    def waiting_view(self, i):
        """What the trainer who called the friend reads for as long as they stand there, or None."""
        asked, j = self.departing[i], 1-i
        if self.panel[i] or self.fights[i] or self.results[i]:
            return None
        if story := self.gather_view(i):
            return story
        if not asked:
            return None
        name = self.partner_name(i)
        if 'refused' in asked:
            if self.now-asked['refused'] < ASK_AGAIN:
                return dict(text=say('{name}说等一下。', name=name))
            if self.now-asked['refused'] < ASK_AGAIN+TOLD:
                return dict(text=say('可以再喊{name}一次了。', name=name))
            return None
        if self.occupied(j) or scenes.cuts(self, i):
            return dict(text=say('{name}还在忙，忙完就能一起走。', name=name))
        if not self.unanswered(asked):
            return dict(text=say('等{name}回应……', name=name))
        way, *values = asked['go']
        if way == 'cross' and values[-1].get('kind') == 'gate':
            return dict(ready=True, text=say('{name}没有回应。再往前走，就一起出发。', name=name))
        return dict(ready=True, text=say('{name}没有回应。再按一次，就一起走。', name=name))

    def answer_departing(self, j, value):
        """value: [ticket, whether this trainer comes along]"""
        i, asked = 1-j, self.departing[1-j]
        if (not asked or not isinstance(value, list) or len(value) != 2 or value[0] != asked['ticket']
                or type(value[1]) is not bool or self.company(i) != j):
            return
        if not self.still_there(i, asked):
            return self.call_off(i, asked)
        if not value[1]:
            asked['refused'] = self.now
            return self.notice(i, say('{name}：等我一下！', name=self.partner_name(i)))
        if self.busy(i, include_walk=False) or self.held(i) or scenes.cuts(self, j):
            return self.notice(j, say('{name}还在忙，等等再一起走吧。', name=self.partner_name(j)))
        self.stop(j)  # reels the line in
        self.following = i
        name, *values = asked['go']
        try:
            if name == 'cross' and self.steed_kind(self.players[i].get('ride')):
                self.steed_carry(i, lambda seat: getattr(self, name)(*values))
            else:
                getattr(self, name)(*values)
        finally:
            self.following = None

    def set_out(self, i, seats):
        """Trainer i left with those seats: nobody is waited for, and one who had put the controller
        down reads where they are now."""
        self.departing = [None, None]
        j, self.fetched = self.fetched, None
        if j is not None and j in seats and j != i:
            self.notice(j, say('{name}带着你来到了{place}。', name=self.partner_name(j),
                               place=place_name(self.players[j]['region'])))

    def came_back(self, i):
        """The page of trainer i is there again (set_presence)."""
        self.returning, self.promised = i, False

    def tick_returning(self):
        """Two trainers are never on two maps for long: while one had no connection the friend may
        have gone on. The one who is back first reads what is told only once (talk_back), which is lost
        on another map, and is brought to the friend as soon as neither is busy. On the water nobody
        reads: they are brought at once, and the talk comes along (keep_afloat).
        """
        i = self.returning
        if i is None or any(self.offline):
            return
        j = 1-i
        z = self.players[j]['region']
        if self.solo or self.players[i]['region'] == z:
            self.returning = None
            return
        ride = self.players[j].get('ride')
        afloat = ride and not self.steed_kind(ride)
        if self.owes(i) and not self.afloat(i) or afloat and ride['seat'] or any(
                self.busy(n, include_walk=False) or self.held(n) or self.mount_busy(n) or scenes.cuts(self, n)
                for n in (0, 1)):
            if not self.promised and not self.panel[i]:
                self.promised = True
                self.notice(i, say('{name}在{place}，等忙完就接你过去。', name=self.partner_name(i), place=place_name(z)))
            return
        self.returning = None
        self.brought_from[i] = self.players[i]['region']
        self.keep_afloat(i)
        if afloat:
            self.take_behind(j, i)
        else:
            self.stop(i)
            self.get_off(i)
            spot = self.companion_landing(self.players[j]['pos'], z, i)
            self.players[i].update(region=z, pos=self.with_a_way_back(i, spot, z), moving=False)
            self.set_apart(i)
        self.arrival(i)
        self.arrived[i], self.stood_clear[i] = self.now, False  # not out again by a door right there
        self.exit_from[i] = list(self.players[i]['pos'])  # a refused exit leads back here
        self.departing = [None, None]
        self.events[i] = None
        self.changes[i] += 1
        self.reach(i, z)
        self.want_save = True
        self.notice(i, say('你回到了{name}身边，这里是{place}。', name=self.partner_name(i), place=place_name(z)))
        self.notice(j, say('{name}回来了，就在你身边。', name=self.partner_name(j)))

    def wake(self, j):
        """Whether a friend who has put the controller down comes along whatever they had open."""
        if (self.now-self.pressed_at[j] < AWAY or self.fights[j] or self.held(j)
            or self.players[j].get('battling')):
            return False
        if self.results[j]:
            self.close_result(j)
        if self.open_once(j):
            self.talk_left(j)  # they have not read it: it comes back after the battle
            self.reading[j] = self.panel[j] = self.listen[j] = self.mirror[j] = self.leftover[j] = None
            self.changes[j] += 1
        elif self.panel[j]:
            self.hush(j)
        return True

    # ---- The friend is fighting ----
    def mate_fights(self, i):
        """Whether the friend is in a battle this trainer has no part in. Once it is over nobody waits, however long
        the friend looks at the result."""
        j = 1-i
        return bool(not self.solo and not self.offline[i] and not self.offline[j]
                    and not self.fights[i] and not self.results[i] and self.fights[j])

    def mate_looks(self, i):
        """Whether the friend here still looks at the result of a battle. What this trainer does goes on; only a page
        that would open by itself waits a little, so that both hear it."""
        j = 1-i
        return bool(not self.solo and not self.offline[i] and not self.offline[j] and not self.fights[i]
                    and not self.results[i] and self.results[j] and self.now-self.pressed_at[j] < AWAY
                    and self.players[i]['region'] == self.players[j]['region'])

    def mate_fight_view(self, i):
        """What the battle keys lead to while the friend fights: 'help', 'wait', or None as usual."""
        if not self.mate_fights(i):
            return None
        return 'help' if self.wild_fight(i) else 'wait'

    def waits(self, i, action, value):
        """Whether this action has to wait for the friend's battle; the trainer says so then."""
        if action == 'site' and self.mate_looks(i) and self.just_beaten(1-i, value):
            # Beaten just now: what follows there is told once the friend has seen the result.
            self.notice(i, say('等{name}看完战果，这里才接着往下讲。', name=self.partner_name(i)))
            return True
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
        else:
            line, buttons = say('{name}还在战斗呢，等打完再说吧。', name=name), []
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
