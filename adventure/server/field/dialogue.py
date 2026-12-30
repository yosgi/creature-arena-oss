"""Story talks are heard by both trainers.

When one trainer opens a talk whose words are new, a friend on the same map who is not in a battle
stops and listens. The listener sees the speaker's own panel, follows it from page to page, and may
answer too: an answer counts for the speaker, who started the talk.
"""
import logging
from math import dist
from zlib import crc32

from field.awake import dozes, has_a_say
from field.settle import HOLD, REST, SETTLE
from field.together import AWAY, HELP, NEAR
from i18n import say
from stories import scenes
from world.places import SPOTS
from world.regions import TILE, region_index

WORD = 'word'  # panel of a short scene without a place of its own (tell)
UNKNOWN = '？？？'  # a voice nobody can place yet; the client draws a shadow
FRESH = 1.6  # a client that stops reporting has let go

PLAY = 'play_together'  # one wants to play a small game: together, or alone?
# Choices the two trainers make together, by panel: the stories add theirs. A panel that asks
# different questions in turn has a tuple of pairs.
JOINT = {REST: ('sleep', 'awake'), PLAY: ('join', 'alone'), SETTLE: ('go', 'yield')}
# Those that one trainer settles alone while the friend is on another map; the others wait. On the
# same map a plain press by one trainer does not decide them (Panels.resolve).
ALONE = set()
VOTES = set()  # of those, the ones where the friend elsewhere is still asked, and comes to answer
SPENDING = {'pay'}  # answers that cost both trainers coins
# Pages on which each trainer answers for themselves: a friend beside the place gets a page of their own.
EACH = set()
# Answers that only leave. Whoever holds one of them loses nothing when the friend's answer closes the page.
LEAVES = {'later', 'dismiss', 'awake', 'leave', 'no', 'bye'}
PRESS = 3  # seconds after which an answer reported as held no longer counts: a row is full much sooner
# So often a talk said only once comes back without being closed. Whatever is wrong with it, a save
# can always be opened and played on.
RETURNS = 5
EARSHOT = 14, 9  # cells to the side and up or down, a little more than half a screen
STUCK = 60  # seconds after which one can walk out of a page of the story that was not read to its end


def once_talks():
    from stories.registry import ONCE  # the stories import this module
    return ONCE


def asked(hook, *args):
    """The answer of a story about such a talk. One that fails never keeps a trainer out."""
    try:
        return hook(*args)
    except Exception:
        logging.exception('A talk said only once: its story failed')
        return False


class Dialogue:
    """Mixed into Field."""

    def init_dialogue(self):
        self.listen = [None, None]  # seat whose talk this trainer listens to
        self.mirror = [None, None]  # the panel copied from there
        self.leftover = [None, None]  # last page set, when the speaker closed the talk first
        self.offered = [None, None]  # ticket of the last talk offered to the friend
        self.passed = [None, None]  # ticket of the talk this listener walked out of
        self.answered = [False, False]
        self.pressing = None  # seat whose answer is carried out now, for a talk the friend began
        self.heard = set()
        self.wording = {}  # ticket: {name of a long talk: whether that panel tells it in full}
        self.sat_in = [set(), set()]  # (place, long talk) both had open at once
        self.long_page = False  # whether the panel being built tells one
        self.at_end = [None, None]  # (ticket, names) of the open long talk whose last page was shown
        self.answer_rows = {}  # ticket -> the answers to a battle, in the places they had first (challenges.py)
        self.last_line = [None, None]  # ticket of the page whose last line was on the screen
        self.pledges = [None, None]  # [ticket, cmd, held since, last report]
        self.pressing_on = [None, None]  # [ticket, cmd, since, its words] of an answer this trainer holds for themselves
        self.gave = None  # the answer carried out now or last
        self.through = [None, None]  # (ticket, seat): a page kept from a talk that seat began
        self.agreed = False  # while a decision of both is carried out
        self.decided = [[], []]  # what the friend settled without this trainer (awake.tell_overruled), kept in the save
        self.once_more = [None, None]  # a question a trainer has to answer again (awake.ask_once_more)
        self.resting = None  # the hour asked for
        self.asking = None  # a small game offered: (seat, title, start)
        self.words = [[], []]  # scenes that wait until the trainer is free
        # Talks said only once whose reader lost the connection: [key, region, ticket], oldest first.
        self.unread = [[], []]
        self.at_sea = [None, None]  # region where they were on the water with such a talk unread
        self.returned = [{}, {}]  # talk said only once -> how often it came back and was not closed
        self.counted = [None, None]  # ticket of the open panel that number belongs to
        self.read = [{}, {}]  # talk said only once -> ticket of the panel the trainer closed

    # ---- Long talks ----
    # What matters is told in full to each trainer until they have heard it: its last page was on their
    # screen and the talk was closed, not by a lost connection. `seen` keeps it as 'told:<name>'.
    def told_long(self, i, name, ticket, *same):
        """Whether the talk `name` is told in full in this panel of trainer i: somebody who reads it
        has not heard it yet. The words are settled when the panel is first read and stay so while it
        is open, also when a friend joins later. same: names of other talks in which one hears the same.
        """
        told = self.told_in(ticket)
        if name not in told:
            told[name] = any(not any(self.heard_long(n, one) for one in (name, *same))
                             for n in self.readers(i, name))
        self.long_page |= told[name]
        return told[name]

    def told_in(self, ticket):
        """{name: whether it is told in full} of this panel."""
        if ticket not in self.wording:
            open_ = {panel[1] for panel in self.panel if panel}
            for old in [t for t in self.wording if t not in open_][:-7]:
                del self.wording[old]
            self.wording[ticket] = {}
        return self.wording[ticket]

    def readers(self, i, name):
        """Trainer i, and the friend who listens or is about to (tick_dialogue). Who had this
        talk open together with the friend before is not asked to it a second time at that place; what
        they missed may be told at another one."""
        j, place = 1-i, self.panel[i] and self.panel[i][0]
        along = self.listen[j] == i or (self.listen[i] is None and (place, name) not in self.sat_in[j]
                                        and self.can_listen(j, i) and (self.for_both(place) or self.in_earshot(j, i)))
        return (i, j) if along else (i,)

    def tells_long(self, ticket):
        """The names of what is told in full in this panel, such as for `first` of Once."""
        return tuple(name for name, full in self.wording.get(ticket, {}).items() if full)

    def heard_long(self, i, name):
        """Whether this trainer has heard the talk `name` to its end and closed it."""
        end = self.at_end[i]
        return 'told:'+name in self.seen[i] or bool(
            end and name in end[1] and not (self.panel[i] and self.panel[i][1] == end[0]))

    # ---- Closed in the middle ----
    @staticmethod
    def read_until(rows, line):
        words = '\n'.join(str(row['speaker'])+'\t'+str(row['text']) for row in rows[:line+1])
        return '%d:%d' % (line, crc32(words.encode()))

    def bookmark(self, i, action, value):
        """Closing a talk says at which line ([ticket, line]): it goes on there the next time, for this trainer
        and as long as the words before are the same. To close it at its last line is to have read it.
        Returns what is to be done."""
        panel = self.panel[i]
        if action == 'resolve' and panel:
            for seat in range(2):
                if self.panel[seat] == panel:
                    self.seen[seat].pop('at:'+panel[0], None)
        if action != 'dismiss' or not (isinstance(value, list) and len(value) == 2 and all(type(n) is int for n in value)):
            return action, value
        ticket, line = value
        if not panel or panel[1] != ticket or panel[0] in (WORD, SETTLE, HELP, REST, PLAY):
            return action, ticket
        point = self.point_of(i)
        rows, buttons = point.get('dialogue') or [], [cmd for cmd, _ in point['buttons']]
        if not 0 <= line < len(rows):
            return action, ticket
        self.seen[i].pop('at:'+panel[0], None)
        if line == len(rows)-1 and buttons in ([], ['continue'], ['more']):
            # Whoever only listens closes their own page, not that of the speaker.
            return ('resolve', [ticket, 'continue']) if buttons == ['continue'] and self.listen[i] is None else (action, ticket)
        if line:
            self.seen[i]['at:'+panel[0]] = self.read_until(rows, line)
        self.want_save = True
        return action, ticket

    def left_at(self, i, point):
        """The point with the line where this trainer left it the last time (`at`)."""
        mark, rows = self.seen[i].get('at:'+self.panel[i][0]), point and point.get('dialogue')
        if not mark or not rows:
            return point
        line = int(mark.split(':')[0])
        return dict(point, at=line) if line < len(rows) and mark == self.read_until(rows, line) else point

    def heard_out(self, i, ticket):
        """This trainer has the last page of a long talk on the screen. It counts for them alone: a
        friend who reads along reports their own page, also on one screen.
        """
        if type(ticket) is int and self.panel[i] and self.panel[i][1] == ticket:
            self.last_line[i] = ticket
        names = self.tells_long(ticket) if type(ticket) is int else None
        if names and self.panel[i] and self.panel[i][1] == ticket:
            self.count_heard()
            self.at_end[i] = (ticket, names)

    def count_heard(self):
        """Write down the long talks that were closed after their last page."""
        for i, end in enumerate(self.at_end):
            if end and not (self.panel[i] and self.panel[i][1] == end[0]):
                self.seen[i].update({'told:'+name: '1' for name in end[1]})
                self.at_end[i] = None
                self.want_save = True

    def long_talks(self):
        """For the save: the long talks this server can tell that an old save knows nothing about."""
        from stories.registry import TOLD
        return sorted(TOLD)

    def load_long(self, saved):
        """A save from before a talk was told to each trainer: its story says who has heard it."""
        from stories.registry import TOLD
        known = saved if isinstance(saved, list) else []
        for name, heard in TOLD.items():
            for i in range(2):
                if name not in known and asked(heard, self, i):
                    self.seen[i]['told:'+name] = '1'

    # ---- Scenes without a place ----
    def tell(self, i, rows, title='', both=True, cue=None):
        """A short scene as a dialogue: rows of (speaker, line). Use it for results that matter,
        such as money or items changing hands. A trainer in a battle gets it afterwards.
        """
        # Playing alone, what happens to the companion is told to the player.
        for seat in [0] if self.solo else self.team(i) if both else [i]:
            self.words[seat].append((title or rows[0][0], tuple(rows)))
            if cue:
                self.notices[seat] = [self.now, '', cue, True]
        self.tick_words()

    def big(self, i, text, who='旁白', cue=None):
        """News that must not be missed (money, gifts, a road opening): said in a dialogue rather
        than at the edge of the screen. who may be UNKNOWN for a voice nobody can place.
        """
        if self.solo and i == 1:
            return  # the player hears the same news
        self.notice(i, text, cue)
        self.notices[i].append(True)  # told: the client only plays its sound
        self.tell(i, ((who, text),), who, both=False)

    def big_all(self, text, who='旁白'):
        for seat in self.team(0):
            self.big(seat, text, who)

    def talk_coming(self, i):
        """The friend has just opened a talk that this trainer is about to hear: scenes of their
        own wait, so that both read the same box.
        """
        j = self.company(i)
        return bool(j is not None and self.panel[j] and self.panel[j][0] not in (WORD, HELP)
                    and self.listen[j] is None and self.offered[j] != self.panel[j][1])

    def can_read(self, i):
        """Whether nothing else is going on with this trainer, so that a page may open by itself."""
        p = self.players[i]
        return self.may_read(i) and not (p.get('ride') or p.get('moving'))

    def may_read(self, i, late=False):
        """The same for a trainer who may still be riding or walking. late: they waited long enough for the friend."""
        return not (self.talk_coming(i) or self.panel[i] or self.fights[i] or self.results[i]
                    or self.players[i].get('battling') or self.held(i) or self.offline[i] or self.town_busy(i)
                    or not late and (self.mate_fights(i) or self.mate_looks(i)) or self.bond_choosing(i) or scenes.star(self, i))

    def tick_words(self):
        for i in range(2):
            # Not into what a resident says, and what follows a battle comes before its gifts.
            if self.life.talk[i] or self.closed[i] is not None:
                continue
            if self.words[i] and not self.owes(i) and self.can_read(i) and not self.may_throw(i):
                self.stop(i)
                self.ticket += 1
                self.panel[i] = (WORD, self.ticket)
                self.changes[i] += 1

    def word_panel(self, i, ticket):
        title, rows = self.words[i][0]
        return self.story_panel(dict(ticket=ticket, id=WORD, title=title, buttons=[], form='',
                                     level=0, text=self.tide_lines(rows)))

    # ---- Talks said only once ----
    # A story counts such a talk as told when it opens. When the connection of its reader breaks, it
    # comes back from its first line (stories/episode.py, once). The page shows it only when the
    # picture is there, as everything after an arrival (web/world/arrival.js).
    def open_once(self, i):
        """The talk said only once that this trainer is reading, or None."""
        once = once_talks().get(self.panel[i][0]) if self.panel[i] else None
        host = i if self.listen[i] is None else self.listen[i]
        return self.panel[i][0] if once and (
            not once.first or asked(once.first, self, host, self.panel[i][1])) else None

    def talk_left(self, i):
        """The connection of this trainer broke: called before the panel closes."""
        self.count_heard()
        self.at_end[i] = None  # they did not close it: a long talk is told from its start again
        key = self.open_once(i)
        if key:
            self.returned[i][key] = self.returns(i, key)
            self.owe_talk(i, key, self.panel[i][1])

    def returns(self, i, key):
        """How often this talk came back. One that the story opened anew starts at 0."""
        if self.panel[i] and self.panel[i][0] == key and self.panel[i][1] != self.counted[i]:
            return 0
        return self.returned[i].get(key, 0)

    def owe_talk(self, i, key, ticket=0):
        """This trainer has yet to read a talk said only once."""
        self.unread[i] = [row for row in self.unread[i] if row[0] != key]
        if self.returned[i].get(key, 0) < RETURNS:
            self.unread[i].append([key, self.players[i]['region'], ticket])
        else:
            self.returned[i].pop(key)

    def drop_talk(self, i, key):
        """Something is wrong while this talk is open: it does not come back."""
        if key in once_talks():
            self.unread[i] = [row for row in self.unread[i] if row[0] != key]
            self.returned[i].pop(key, None)
            self.want_save = True

    def last_return(self, i, key):
        """This page may be broken: if its reader leaves with it open, it stays away."""
        if key in once_talks():
            self.returned[i][key] = RETURNS
            self.counted[i] = self.panel[i] and self.panel[i][1]
            self.want_save = True

    def talk_back(self, i):
        """This trainer is connected again. The talk opens before the story takes its next step."""
        talks = once_talks()
        still = lambda key: not talks[key].still or asked(talks[key].still, self, i)
        self.keep_afloat(i)
        # Not when the story went on, and not twice when it opened it again. One of another map waits there.
        waiting = [row[0] for row in self.unread[i]]
        self.unread[i] = [row for row in self.unread[i] if still(row[0])
                          and (not self.panel[i] or self.panel[i][0] != row[0])]
        for key in waiting:
            if not self.reads(i, key):
                self.returned[i].pop(key, None)
        key = next((row[0] for row in self.unread[i] if row[1] == self.players[i]['region']
                    and self.is_near(i, row[0])), None)
        if key is None:
            return
        # What is for both begins for both, unless the friend takes too long.
        j = self.mate_for(i, key) if self.for_both(key) else None
        joins = j is not None and not self.has_read(j, key) and self.free_for(j, i)
        late = j is not None and self.owes(j, key) and self.waited_enough(key, j)
        if not joins and not late and j is not None and self.owes(j, key):
            return
        waited = key in self.gathering
        if not self.hands_free(i):
            return
        if self.steed_mine(i):
            # Off the horse to read; one that gallops stops first.
            if self.players[i]['ride']['ph'] == 'ride' and asked(self.may_read, i):
                self.mount_off(i)
        elif asked(self.can_read, i) or waited and asked(self.may_read, i, late) and not self.players[i].get('ride'):
            self.unread[i] = [row for row in self.unread[i] if row[0] != key]
            self.stop(i)
            self.ticket += 1
            self.panel[i] = (key, self.ticket)
            self.offered[i] = self.ticket  # the friend heard it, or is still reading
            self.changes[i] += 1
            if talks[key].ready:
                asked(talks[key].ready, self, i)
            if not waited:
                self.returned[i][key] = self.returned[i].get(key, 0)+1
            self.counted[i] = self.ticket
            self.want_save = True  # the save knows how often
            if not asked(self.actions, i):  # the page cannot be written
                self.panel[i] = None
                self.drop_talk(i, key)
            else:
                if not waited:
                    self.make_room(i)  # both may come back to the very same place
                if joins:
                    self.unread[j] = [row for row in self.unread[j] if row[0] != key]
                    self.join_in(j, i)

    def afloat(self, i):
        ride = self.players[i].get('ride')
        return bool(ride and not self.steed_kind(ride))

    def keep_afloat(self, i):
        """Nobody can read on the water, so what is unread goes along to the shore, on whichever map."""
        z = self.players[i]['region']
        for row in self.unread[i] if self.at_sea[i] is not None else ():
            if row[1] == self.at_sea[i] and not once_talks()[row[0]].near:  # that one belongs to its place
                row[1] = z
        self.at_sea[i] = z if self.owes(i) and self.afloat(i) else None

    def reads(self, i, key):
        """Whether this trainer has the talk open or still has to read it."""
        return bool(self.panel[i] and self.panel[i][0] == key
                    or any(row[0] == key for row in self.unread[i]))

    def talk_read(self, i, panel):
        """This trainer closed the panel: not again, also when the room goes back a moment."""
        if panel and panel[0] in once_talks():
            self.read[i][panel[0]] = panel[1]
            if self.reading[i] == panel:
                self.reading[i] = None
                self.note_read(i, panel[0])
            self.returned[i].pop(panel[0], None)
            self.want_save = True

    def keep_read(self, old):
        """The room went back to this field from a later one (rooms/rewind.py). What was read there
        stays read: a page that is open again closes in the way the trainer would close it.
        """
        from stories.registry import hooks
        old.count_heard()
        for i in range(2):
            self.seen[i].update({k: v for k, v in old.seen[i].items() if k.startswith(('told:', 'once:'))})
            self.read[i].update(old.read[i])
            done = lambda key, ticket: ticket <= self.read[i].get(key, -1)
            self.unread[i] = [row for row in self.unread[i] if not done(row[0], row[2])]
            if not self.panel[i] or not done(*self.panel[i]):
                continue
            if self.listen[i] is not None:
                self.hush(i)
                continue
            for dismiss in hooks('dismiss'):
                asked(dismiss, self, i)
            self.panel[i] = None
            self.changes[i] += 1

    def unread_talks(self):
        """For the save: (key, region, how often it came back) of the talks each trainer has not read
        to the end, with the one that is open and the one that follows the result on the screen."""
        out = []
        for i in range(2):
            z, done = self.players[i]['region'], self.results[i] or self.closed[i] or {}
            row = {key: at for key, at, _ in self.unread[i]}
            row.update({key: z for key in [self.open_once(i)] if key})
            row.update({key: z for key, once in once_talks().items()
                        if once.mark and done.get(once.mark) in (True, key)})
            out.append([] if self.solo and i else [
                (key, at, self.returns(i, key)) for key, at in row.items()])
        return out

    def load_unread(self, saved):
        """Rows of a save that are damaged or that nobody knows are left out."""
        for i, row in enumerate(saved[:2] if isinstance(saved, list) else []):
            for item in row if isinstance(row, list) else []:
                if not isinstance(item, list) or len(item) not in (2, 3):
                    continue
                key, region, times = (*item, 0)[:3]
                if (isinstance(key, str) and key in once_talks() and isinstance(region, str)
                    and region_index(region) is not None and type(times) is int and 0 <= times < RETURNS
                    and not any(old[0] == key for old in self.unread[i]) and not (self.solo and i)):
                    self.unread[i].append([key, region_index(region), 0])
                    self.returned[i][key] = times

    def untold_decisions(self):
        """For the save: what was settled without each trainer and still waits to be read."""
        return [[text for text in self.decided[i] if any(rows == (('旁白', text),) for _, rows in self.words[i])]
                for i in (0, 1)]

    def load_decided(self, saved):
        """Saves from before this existed, and damaged ones, have nothing to tell."""
        for i, row in enumerate(saved[:2] if isinstance(saved, list) else []):
            for text in (row if isinstance(row, list) else [])[:5]:
                if isinstance(text, str) and text and not (self.solo and i):
                    self.decided[i].append(text)
                    self.words[i].append(('旁白', (('旁白', text),)))

    # ---- Listening ----
    def share_talk(self):
        """The same talk has just opened for both of them: the second reads along from the first page
        instead of turning pages of their own."""
        i, j = 0, 1
        if not self.panel[i] or not self.panel[j] or self.panel[i][0] != self.panel[j][0]:
            return
        own, self.panel[j] = self.panel[j], None
        if not self.can_listen(j, i):
            self.panel[j] = own
            return
        point = self.actions(i)
        self.heard.discard((self.panel[i][0], str(point.get('news', point.get('text')))))

    def can_listen(self, j, i):
        """Whether the friend j can hear or decide something with i now. Whoever is in a scene of
        their own stays in it, and the talk stays with i. So does whoever has yet to hear what follows
        their battle (go_on_after_battle): they get it from the first page."""
        p = self.players[j]
        if (p.get('ride') or {}).get('lent') in (1, 2, 3):
            return False  # in the riding lesson: a talk would let them down
        return bool(self.company(i) == j and not self.panel[j] and not self.fights[j]
                    and self.closed[j] is None
                    and not self.results[j] and not p.get('battling') and not self.invite
                    and (p.get('ride') or {}).get('ph') not in ('on', 'off')
                    and not self.held(j) and not self.town_busy(j) and not self.fog_apart()
                    and not self.bond_choosing(j) and not scenes.cuts(self, i))

    def tick_dialogue(self):
        self.count_heard()
        for i in range(2):
            if self.unread[i] and not self.offline[i]:
                self.talk_back(i)
            else:
                self.keep_afloat(i)
        self.tick_words()
        self.tick_settle()
        self.drop_questions()
        self.tick_help()
        self.tick_pledges()
        for j in range(2):
            if self.listen[j] is not None:
                self.follow(j, self.listen[j])
        for i in range(2):
            panel = self.panel[i]
            if not panel or self.listen[i] is not None:
                continue
            # A decision of both waits for a friend who was busy when it came up.
            if self.offered[i] == panel[1] and (self.passed[1-i] == panel[1] or self.panel[1-i]
                                                or not self.joint(i)):
                continue
            self.offered[i] = panel[1]
            if panel[0] in (WORD, HELP):
                continue  # told to each of them already, or a trainer's own thought
            point = self.actions(i)
            words = (panel[0], str(point.get('news', point.get('text'))))
            if not point.get('dialogue') or words in self.heard and not self.joint(i):
                continue
            j = 1-i
            if self.can_listen(j, i) and self.wants_to_hear(j, i, point['buttons']) and not self.walks_past(j, i):
                self.join_in(j, i)
            if self.panel[j] and self.panel[j][0] == panel[0]:
                # Together or each in a panel of their own: neither is asked to it again.
                self.heard.add(words)
                for seat in range(2):
                    self.sat_in[seat].update((panel[0], name) for name in self.tells_long(panel[1]))
        self.answered = [False, False]
        self.tick_reading()
        self.tick_way()

    def in_earshot(self, j, i):
        """Whether j stands about one screen from i. Small talk by the road stops nobody further away, who would
        also be drawn as speaking from there; the story is for both wherever they are."""
        a, b = self.players[i], self.players[j]
        return a['region'] == b['region'] and all(
            abs(p-q) <= most*TILE for p, q, most in zip(a['pos'], b['pos'], EARSHOT))

    def wants_to_hear(self, j, i, buttons=()):
        """What is said only once is not told again to a friend who has read it, nor does it pull them away
        from what they do (both.py). What both decide needs both."""
        if self.in_menu(j):
            return False  # not over the journal they read; a decision of both waits for them
        key, ticket = self.panel[i]
        if self.joint(i) or {'fight', 'coop'} & {cmd for cmd, _ in buttons}:
            return True
        if not self.for_both(key) or not self.says_once(i, key, ticket):
            return self.in_earshot(j, i)
        return not self.has_read(j, key) and self.hands_free(j) and self.is_near(j, key)

    def join_in(self, j, i):
        """The friend stops and reads along."""
        way = self.halt(j)
        if self.panel[i][0] in EACH and self.beside(j, self.panel[i][0]):
            self.ticket += 1
            self.panel[j], self.offered[j] = (self.panel[i][0], self.ticket), self.ticket
        else:
            self.listen[j], self.mirror[j], self.leftover[j] = i, self.panel[i], None
            self.panel[j] = self.panel[i]
        self.finish_step(j, way)
        self.changes[j] += 1

    def drop_questions(self):
        """Forget the hour asked for, and who may decide, once that question is closed."""
        open_ = {panel[0] for panel in self.panel if panel}
        if REST not in open_ and not self.settling:
            self.resting = None
        if self.decider and self.decider[0] not in open_:
            self.decider = None

    def follow(self, j, i):
        """Keep the listener on the speaker's page."""
        if self.panel[j] != self.mirror[j]:
            self.listen[j] = self.mirror[j] = self.leftover[j] = None
        elif self.leftover[j]:
            pass  # reading the end alone
        elif self.panel[i] and (self.panel[i] == self.mirror[j] or self.panel[i][0] not in (WORD, HELP)):
            if self.panel[i] != self.mirror[j]:
                if self.answered[i]:
                    self.say_lost(j, self.mirror[j])
                self.mirror[j] = self.panel[j] = self.panel[i]
                self.offered[i] = self.panel[i][1]
                self.changes[j] += 1
        elif self.answered[i] or self.fights[j]:
            if not self.keep_page(j, self.mirror[j], i):
                self.hush(j)
        elif self.keep_page(j, self.mirror[j], i):
            pass  # the speaker left while this one was about to answer
        else:
            # The speaker closed it first: the listener finishes reading, without choices. A short
            # word the speaker has next is theirs; what concerns both waits for each of them (tell).
            # With the ticket of now, or the page could not be closed.
            last = self.last_point[j]
            self.leftover[j] = last and dict(last, ticket=self.panel[j][1])
            if not self.leftover[j]:
                self.hush(j)

    def keep_page(self, j, page, host=None):
        """The friend's answer has just counted while this trainer holds another one: the page stays until theirs is
        given as well, unless it no longer goes or something else has begun, such as a battle. host: who began the talk j reads along."""
        held, p = self.pressing_on[j], self.players[j]
        if (not held or held[0] != page[1] or held[1] == self.gave or self.gave in ('fight', 'coop') or held[1] in LEAVES or self.now-held[2] > PRESS
                or self.fights[j] or self.results[j] or p.get('battling') or self.invite or self.held(j) or self.town_busy(j)
                or self.panel[j] not in (None, page)):
            self.say_lost(j, page)
            return False
        before = self.panel[j], self.listen[j], self.mirror[j], self.leftover[j]
        self.panel[j], self.listen[j], self.mirror[j], self.leftover[j] = page, None, None, None
        try:
            goes = any(cmd == held[1] for cmd, _ in self.actions(j)['buttons'])
        except (KeyError, TypeError):  # the page belonged to a step that is over
            goes = False
        if not goes:
            self.panel[j], self.listen[j], self.mirror[j], self.leftover[j] = before
            self.say_lost(j, page)
            return False
        self.offered[j], self.through[j] = page[1], host is not None and (page[1], host) or None
        self.changes[j] += 1
        return True

    def say_lost(self, j, page):
        """The friend's answer took the page away while this trainer held down another one: they read that theirs did
        not count. Not where they see for themselves what came of it: a battle, or being asked to one."""
        held = self.pressing_on[j]
        if (not held or held[0] != page[1] or held[1] in LEAVES or held[1] == self.gave or self.gave in ('fight', 'coop')
                or self.now-held[2] > PRESS or self.fights[j] or self.invite or not held[3]):
            return
        self.pressing_on[j] = None
        self.notice(j, say('{name}先选好了，你选的「{choice}」这次没算上。', name=self.partner_name(j), choice=held[3]))

    def reaches(self, i, key):
        """Whether this trainer can still answer the talk `key`: beside its place, if it has one, or where it sent them."""
        return not SPOTS.get(key) or bool(self.beside(i, key)) or self.led_by(i, key)

    def answer_kept(self, i, value):
        """The answer on a page kept from the friend's talk counts where the friend began it, as it would have a
        moment before. True when done."""
        kept, page = self.through[i], self.panel[i]
        if (not kept or kept[0] != page[1] or self.panel[kept[1]] or self.fights[kept[1]]
                or not isinstance(value, list) or len(value) != 2 or value[0] != page[1]
                or not any(cmd == value[1] for cmd, _ in self.actions(i)['buttons'])):
            return False
        host, self.through[i] = kept[1], None
        if self.players[host]['region'] != self.players[i]['region'] or not self.reaches(host, page[0]):
            # Who began the talk has gone away meanwhile: whoever stands there answers it for themselves.
            if self.reaches(i, page[0]):
                return False
            self.talk_read(i, page)
            self.panel[i] = None
            self.changes[i] += 1
            self.notice(i, say('{name}已经走开了，走近一点再选吧。', name=self.partner_name(i)))
            return True
        self.talk_read(i, page)
        self.panel[i], self.panel[host] = None, page
        self.changes[i] += 1
        self.pressing = i
        try:
            self.resolve(host, value)
        finally:
            self.pressing = None
        return True

    last_point = (None, None)

    def hush(self, j):
        self.talk_read(j, self.panel[j])
        self.panel[j] = self.listen[j] = self.mirror[j] = self.leftover[j] = None
        self.changes[j] += 1

    def point_of(self, i):
        """The panel to show to this trainer, their own or the one they listen to."""
        point = self.point_now(i)
        return dict(point, keep=True) if point and self.unheard(i) else point

    def unheard(self, i):
        """Whether the page of this trainer holds words of the story they have not read yet: it is left only
        after its last line. `keep` on the page: "back" shows only there (web/field/dialogue.js)."""
        panel = self.panel[i]
        if not panel:
            return False
        if panel[0] == WORD:
            return bool(self.words[i]) and len(self.words[i][0][1]) > 1
        if panel[0] not in once_talks() or self.for_both(panel[0]) and self.has_read(i, panel[0]):
            return False
        return bool(self.says_once(i if self.listen[i] is None else self.listen[i], *panel))

    def cuts_short(self, i, action, value):
        """Whether this press would close such a page before its last line was on the screen. Nobody is held for
        ever by a page that does not come: after STUCK seconds one can walk away."""
        panel = self.panel[i]
        if not panel or self.last_line[i] == panel[1]:
            return False
        if action == 'dismiss':
            return (isinstance(value, list) and len(value) == 2 and value[0] == panel[1] and type(value[1]) is int
                    and value[1] < len((self.point_now(i) or {}).get('dialogue') or ())-1 and self.unheard(i))
        if action == 'axis' and isinstance(value, list) and not any(value[:2]):
            return self.unheard(i)  # the stick let go as the page came: that closes nothing
        walks = action in ('move', 'approach') or action == 'axis' and isinstance(value, list)
        return bool(walks and self.now >= self.title_until[i] and self.page_open[i] and self.page_open[i][0] == panel
                    and self.now-self.page_open[i][1] < STUCK and self.unheard(i))

    def point_now(self, i):
        if not self.panel[i]:
            return None
        host = self.listen[i]
        if host is None or self.panel[i] != self.mirror[i]:
            return self.left_at(i, self.actions(i))
        if self.leftover[i]:
            return self.leftover[i]
        if self.panel[host] != self.mirror[i]:
            return dict(self.last_point[i] or self.actions(i), buttons=[])
        point = dict(self.left_at(i, self.actions(host)), mirror=True)  # from where they left it, not the speaker
        keep = list(self.last_point)
        keep[i] = dict(point, buttons=[])
        self.last_point = tuple(keep)
        return point

    def meet_speakers(self, i):
        """The journal knows whoever spoke in the talk that is ending, for all who read it."""
        try:
            point = self.point_of(i) or {}
        except KeyError:  # the other one has just closed it, and the step of the story it belonged to is over
            return
        who = {str(row.get('speaker') or '') for row in point.get('dialogue') or []}
        for seat in (0, 1):
            if self.panel[seat] == self.panel[i]:
                for name in who-{''}:
                    self.seen[seat].setdefault('spoke:'+name, 1)

    def dialogue_act(self, i, action, value):
        """Answers in a shared talk. Return True when done."""
        if action == 'pledge':
            self.pledge(i, value)
            return True
        if action not in ('resolve', 'dismiss') or not self.panel[i]:
            return False
        if action == 'dismiss' and type(value) is int and value != self.panel[i][1]:
            return True  # meant for the page before, which is gone
        self.meet_speakers(i)
        if action == 'dismiss':
            self.gave = None
        if self.panel[i][0] == SETTLE:
            if action == 'dismiss':
                self.drop_settle()
            else:
                self.settle_act(i, value)
            return True
        if self.panel[i][0] == HELP:
            self.help_act(i, action, value)
            return True
        if self.panel[i][0] == REST:
            if action == 'dismiss':
                self.hush(i)
            return True
        if self.panel[i][0] == PLAY:
            if action == 'dismiss':
                self.drop_asking()
            return True
        host = self.listen[i]
        if host is not None and self.panel[i] == self.mirror[i]:
            if action == 'dismiss':
                self.passed[i] = self.panel[i][1]
                self.hush(i)
            elif not self.leftover[i] and self.panel[host] == self.mirror[i]:
                # Only what this page still shows: a late press may neither close the speaker's page
                # nor choose something for them that the listener never saw.
                shown = self.one_way(i, self.point_of(i))
                if (not isinstance(value, list) or len(value) != 2 or value[0] != self.panel[i][1]
                    or not any(cmd == value[1] for cmd, _ in shown['buttons'])):
                    return True
                self.answered[host] = True
                self.gave, self.pressing_on[i] = value[1], None
                page = self.panel[host]
                self.pressing = i
                try:
                    self.resolve(host, value)
                finally:
                    self.pressing = None
                if not self.panel[host]:
                    self.keep_page(host, page)
                elif self.panel[host] != page:
                    self.say_lost(host, page)  # the talk goes on with what was chosen
                self.tick_dialogue()
            elif (not self.leftover[i] and self.answered[host] and isinstance(value, list) and len(value) == 2
                    and self.pressing_on[i] and value == self.pressing_on[i][:2]
                    and self.keep_page(i, self.mirror[i], host)):
                # Both rows were full in the same moment, and the speaker's answer came in first.
                self.pressing_on[i] = None
                return self.answer_kept(i, value)
            return True
        if self.panel[i][0] == WORD:
            if action == 'dismiss':
                self.words[i].pop(0)
                self.panel[i] = None
                self.tick_words()
            return True
        if action == 'resolve':
            self.answered[i] = True
            self.gave, self.pressing_on[i] = value[1] if isinstance(value, list) and len(value) == 2 else None, None
            return self.answer_kept(i, value)
        return False

    # ---- Deciding together ----
    def joint(self, i):
        """The two commands both have to hold in this trainer's panel, or None."""
        pairs = JOINT.get(self.panel[i][0]) if self.panel[i] else None
        if not pairs or self.solo or any(self.offline):
            return None
        if self.panel[i][0] in ALONE and self.company(i) is None:
            return None
        host = i if self.listen[i] is None else self.listen[i]
        if not self.panel[host] or self.leftover[i]:
            return None
        open_ = {cmd for cmd, _ in self.actions(host)['buttons']}
        return next((pair for pair in (pairs if isinstance(pairs[0], tuple) else (pairs,))
                     if open_.issuperset(pair)), None)

    def joint_view(self, i):
        pair = self.joint(i)
        if not pair:
            return None
        chief = self.chief(self.panel[i][0])
        return dict(cmds=list(pair), mate=self.partner_name(i), chief=chief, gave=chief is not None and self.decider[2],
                    gone=self.decider[3] if chief is not None and dozes(self, 1-chief) else '',
                    settle=self.panel[i][0] == SETTLE,
                    host=self.asking[0] if self.asking and self.panel[i][0] == PLAY else None,
                    split=self.split[1] if self.split[0] == self.panel[i][0] else 0,
                    here=self.reads_along(i))

    def own_choice(self, i, buttons):
        """The name of the friend who is not there, when this trainer alone answers a question for both: the page
        says so before anything is chosen."""
        key = self.panel[i][0]
        cmds, pairs = {cmd for cmd, _ in buttons}, JOINT.get(key, ())
        if self.solo or not any(cmds.issuperset(p) for p in (pairs if pairs and isinstance(pairs[0], tuple) else (pairs,)) if p):
            return None
        pair = self.joint(i)
        alone = self.decides_alone(i, pair) if pair else key not in VOTES or not has_a_say(self, i)
        return self.partner_name(i) if alone else None

    def costs(self, key):
        """Whether an answer to this question costs both trainers coins."""
        pairs = JOINT.get(key, ())
        return any(SPENDING & set(pair) for pair in (pairs if pairs and isinstance(pairs[0], tuple) else (pairs,)))

    def decides_alone(self, i, pair):
        """Whether one press is enough here, because the friend has put the controller down (tick_pledges)."""
        return (not SPENDING & set(pair) and not self.fights[1-i] and self.now-self.pressed_at[1-i] >= AWAY
                and self.chief(self.panel[i][0]) != 1-i)

    def reads_along(self, i):
        """Whether the friend has the same dialogue open; the camera then makes room for both."""
        mine, theirs = self.panel[i], self.panel[1-i]
        if not mine or not theirs or mine[0] != theirs[0] or mine[0] == HELP:
            return False  # HELP is what one of them thinks
        return mine[0] != WORD or self.words[i][:1] == self.words[1-i][:1]

    def chief(self, key):
        """The trainer who won the right to decide this, or None."""
        return self.decider[1] if self.decider and self.decider[0] == key and not dozes(self, self.decider[1]) else None

    def pledge_view(self):
        rows = [p and [p[1], round(self.now-p[2], 2)] for p in self.pledges]
        if self.asking and rows[self.asking[0]] is None:
            rows[self.asking[0]] = ['join', HOLD]  # who asked is waiting for the friend
        return rows

    def pledge(self, i, value):
        """This trainer holds a choice ([ticket, cmd]) or lets go ([ticket, None])."""
        old, self.pledges[i], self.pressing_on[i] = self.pledges[i], None, None
        if (isinstance(value, list) and len(value) == 2 and self.panel[i] and value[0] == self.panel[i][1]
                and isinstance(value[1], str) and value[1] not in (self.joint(i) or ())):
            label = dict(map(tuple, (self.point_now(i) or {}).get('buttons') or ())).get(value[1])
            self.pressing_on[i] = [*value, self.now, label]  # an answer of their own: see keep_page
        if (not isinstance(value, list) or len(value) != 2 or not self.panel[i]
            or value[0] != self.panel[i][1] or value[1] not in (self.joint(i) or ())):
            self.let_go[i] = True
            return
        # A held choice is reported about twice a second (web/field/dialogue.js); a longer gap means
        # it was let go in between.
        self.let_go[i] |= self.now-self.pressed[i] > .8
        self.pressed[i] = self.now
        if not self.let_go[i] or self.chief(self.panel[i][0]) == 1-i:
            return
        since = old[2] if old and old[:2] == value else self.now
        self.pledges[i] = [*value, since, self.now]

    def tick_pledges(self):
        for i, p in enumerate(self.pledges):
            if p and (not self.panel[i] or self.panel[i][1] != p[0] or self.now-p[3] > FRESH
                      or not self.joint(i)):
                self.pledges[i] = None
        if self.asking:
            return self.tick_asking()
        if self.settling and all(panel and panel[0] == SETTLE for panel in self.panel):
            return self.tick_answers()
        for i, p in enumerate(self.pledges):
            if p and self.chief(self.panel[i][0]) == i and self.now-p[2] >= HOLD:
                return self.agree(i if self.listen[i] is None else self.listen[i], p[1])
        a, b = self.pledges
        for i, p in enumerate(self.pledges):
            # A friend who has put the controller down does not hold up the decision for ever, but
            # their coins are not spent without them.
            if (p and p[1] not in SPENDING and not self.fights[1-i] and not self.pledges[1-i] and self.now-p[2] >= HOLD
                and self.now-self.pressed_at[1-i] >= AWAY and self.chief(self.panel[i][0]) != 1-i):
                return self.agree(i if self.listen[i] is None else self.listen[i], p[1])
        if (not a or not b or self.panel[0][0] != self.panel[1][0]
            or self.now-max(a[2], b[2]) < HOLD):
            return
        if a[1] != b[1]:
            return self.disagree()
        host = 1 if self.listen[0] is not None else 0
        self.agree(host, a[1])

    def agree(self, host, cmd):
        self.pledges, self.decider, self.split = [None, None], None, [None, 0]
        key, ticket = self.panel[host]
        self.panel[1-host] = None
        self.listen, self.mirror = [None, None], [None, None]
        if key == REST:
            hour, self.resting, self.panel[host] = self.resting, None, None
            if cmd == 'sleep':
                self.life.rest(self, host, hour, agreed=True)
            return
        self.agreed = True
        try:
            self.resolve(host, [ticket, cmd])
        finally:
            self.agreed = False

    def ask_rest(self, i, hour):
        """Ask the friend beside to sleep until this hour. False when they cannot answer now."""
        j = self.company(i)
        if j is None or self.panel[i] or not self.can_listen(j, i):
            return False
        self.resting = hour
        self.ticket += 1
        for seat in (i, j):
            self.stop(seat)
            self.panel[seat] = (REST, self.ticket)
            self.changes[seat] += 1
        self.offered[i] = self.offered[j] = self.ticket
        return True

    # ---- A small game: together or alone? ----
    def ask_together(self, i, title, start):
        """Ask the friend to play along. Who asks waits for them; either can say that it will be
        played alone. start: (name of a method, its values); it is called with these and with whether
        the friend joined. No function, for the room is copied while they think (rooms/rewind.py).
        False when the friend cannot answer now.
        """
        j = self.company(i)
        if j is None or self.panel[i] or not self.can_listen(j, i):
            return False
        if dist(self.players[i]['pos'], self.players[j]['pos']) > NEAR:
            return False  # busy elsewhere on the map: a small line tells them (town_view: invite), no page stops them
        self.asking = (i, title, start)
        self.ticket += 1
        for seat in (i, j):
            self.stop(seat)
            self.panel[seat] = (PLAY, self.ticket)
            self.offered[seat] = self.ticket
            self.changes[seat] += 1
        return True

    def asking_panel(self, ticket):
        i, title, _ = self.asking
        me = self.partner_name(1-i)
        return self.story_panel(dict(
            ticket=ticket, id=PLAY, title=me, form='', level=0,
            text=self.tide_lines(((me, say('{name}，一起来玩「{title}」吧！', name=self.partner_name(i), title=title)),)),
            buttons=[['join', '一起玩'], ['alone', say('让{name}自己玩', name=self.partner_name(1-i))]]))

    def tick_asking(self):
        host = self.asking[0]
        if any(not p or p[0] != PLAY for p in self.panel) or any(self.offline):
            start = self.asking[2]
            alone = self.panel[host] and self.panel[host][0] == PLAY
            self.drop_asking()
            if alone and not self.offline[host]:
                self.begin_asked(start, False)
            return
        for i, p in enumerate(self.pledges):
            if p and self.now-p[2] >= HOLD and (p[1] == 'alone' or i != host):
                start = self.asking[2]
                self.drop_asking()
                return self.begin_asked(start, p[1] == 'join')

    def begin_asked(self, start, joined):
        name, values = start
        getattr(self, name)(*values, joined)

    def drop_asking(self):
        self.asking, self.pledges = None, [None, None]
        for i, panel in enumerate(self.panel):
            if panel and panel[0] == PLAY:
                self.panel[i] = None
                self.changes[i] += 1

    def rest_panel(self, ticket):
        text = '有点困了。一起睡到早上八点吗？' if self.resting == 8 else '一起歇到晚上八点吗？'
        return self.story_panel(dict(ticket=ticket, id=REST, title='休息', form='', level=0,
                                     text=text, buttons=[['sleep', '一起休息'],
                                                         ['awake', '再逛一会儿']]))
