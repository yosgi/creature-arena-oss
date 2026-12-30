"""What the story tells once is heard by both trainers, and by each of them once.

One rule for every talk said only once (`once` in stories/episode.py), whichever story opens it:

- It begins when both have their hands free. A result, a partner evolving, a talk of one's own, a line in the
  water or an open menu is waited for; nothing is closed or cut short.
- Nobody waits for ever: after WAIT seconds, or for a friend who has put the controller down or is gone,
  whoever is free reads it, and the friend reads it alone once they are free, here again or connected again.
- Whoever waits walks about as they like, but not to another map: both then begin in the same place, and the
  story never goes on somewhere else while its last words are still to come. It is a minute at most.
- `seen` keeps who has read it as 'once:<talk>', so it is not told to them again, also after a restart.

A talk that waits is one that is still unread (dialogue.py), so it is in the save as well.
"""
from math import dist

from creatures.field_data import DOWN_SECONDS
from field.dialogue import asked, once_talks
from field.together import AWAY
from i18n import say

THROW_NEAR = 160  # pixels from a beaten partner in which its ball comes first
WAIT = 60  # seconds a talk waits for a friend who is busy
MENU_SAID = 8  # seconds an open menu counts without being said again; the page does so every 3 (menu_open.js)
STAY_SAID = 4  # seconds that line also asks them not to go far
# What would close a page that has only just opened, for a press that was still meant for the map.
FRESH = .5  # seconds in which this also holds for a tap on the ground; later it means walking out of the talk
CUTS = {'interact', 'skill', 'site', 'search', 'throw', 'challenge', 'sign', 'use', 'approach'}


class Both:
    """Mixed into Field."""

    def init_both(self):
        self.gathering = {}  # talk -> since when it waits for both
        self.menus = [None, None]  # when their page last said that a menu is open
        self.stays = [-99, -99]  # when they wanted to leave the map while a talk waited
        self.reading = [None, None]  # (talk, ticket) of the open page with words said only once
        self.page_open = [None, None]  # the open page of a talk told once, for both or for one, and since when
        self.told_now = {}  # ticket: whether that page holds words said only once
        self.by_hand = False  # while something a trainer pressed is carried out
        self.hand_page = None  # the page they pressed it in

    def for_both(self, key):
        once = once_talks().get(key)
        return bool(once and once.both and not self.solo)

    def has_read(self, i, key):
        return 'once:'+key in self.seen[i]

    def note_read(self, i, key):
        self.seen[i]['once:'+key] = 1
        self.unread[i] = [row for row in self.unread[i] if row[0] != key]
        self.want_save = True

    def says_once(self, i, key, ticket):
        """Whether this page of trainer i holds the words said only once (not what it says later)."""
        if ticket not in self.told_now:
            first = once_talks()[key].first
            for old in sorted(self.told_now)[:-7]:
                del self.told_now[old]
            self.told_now[ticket] = not first or bool(asked(first, self, i, ticket))
        return self.told_now[ticket]

    # ---- Beginning ----
    def tide_open(self, i, key):
        """A story opens this talk for trainer i: now, or as soon as both can hear it."""
        if not self.waits_for_both(i, key):
            if self.for_both(key) and self.in_menu(i) and not self.by_hand and not self.has_read(i, key):
                self.owe_talk(i, key)  # the friend reads already; not over the journal of this one
            else:
                self.open_talk(i, key)
        elif self.by_hand and self.panel[i] and self.hand_page and self.panel[i][0] == self.hand_page[0] and self.owes(i, key):
            self.panel[i] = None  # the page whose button brought this talk is done, also the friend's own of it
            self.changes[i] += 1

    def open_talk(self, i, key):
        self.unread[i] = [row for row in self.unread[i] if row[0] != key]
        self.ticket += 1
        self.panel[i] = (key, self.ticket)
        self.changes[i] += 1

    def waits_for_both(self, i, key):
        if not self.for_both(key) or self.panel[i] and self.panel[i][0] == key:
            return False
        if self.has_read(i, key):
            return not self.by_hand and self.would_say_once(i, key)
        if self.owes(i, key):
            return True  # the story asks for it once more
        j = self.mate_for(i, key)
        if (j is None or self.has_read(j, key) or self.panel[j] and self.panel[j][0] == key
                or self.now-self.pressed_at[j] >= AWAY or not self.would_say_once(i, key)
                or self.free_for(j, i) and (self.by_hand or self.hands_free(i))):
            return False
        for seat in (i, j):
            self.owe_talk(seat, key)
        self.gathering[key] = self.now
        self.want_save = True
        return True

    def would_say_once(self, i, key):
        """The same as says_once, for a page that is not open yet."""
        if not once_talks()[key].first:
            return True
        was, ticket = self.panel[i], self.ticket+1
        self.panel[i] = (key, ticket)
        try:
            asked(Both.actions_of, self, i)  # some stories know it only once they have written the page
            return self.says_once(i, key, ticket)
        finally:
            self.panel[i] = was
            self.told_now.pop(ticket, None)
            self.wording.pop(ticket, None)

    def actions_of(self, i):
        return self.actions(i)

    def is_near(self, i, key):
        near = once_talks()[key].near
        return not near or bool(asked(near, self, i))

    def mate_for(self, i, key):
        """The friend who can take part in this talk, or None."""
        j = self.company(i)
        return j if j is not None and self.is_near(j, key) else None

    def hands_free(self, i, throw=True):
        """Nothing goes on with this trainer that a talk would cut short. throw: also not the few seconds to throw a ball."""
        return not (throw and self.may_throw(i) or self.life.talk[i] or self.life.lines[i] or self.lurk[i] or self.in_menu(i)
                    or self.staff_approach[i])

    def may_throw(self, i):
        """Whether a partner just beaten lies near this trainer, and its seconds are running (close_result): the page of the
        victory promised them, so no talk opens over it and no scene fetches them away. It is over when it is caught or gets
        up, or when they walk away."""
        p = self.players[i]
        return bool(self.downed and not self.results[i] and self.life.bags[i]['balls'] > 0 and any(
            m and m['region'] == p['region'] and 0 < m['down']-self.now <= DOWN_SECONDS
            and dist(m['pos'], p['pos']) <= THROW_NEAR for m in map(self.wild.get, self.downed)))

    def in_menu(self, i):
        return self.menus[i] is not None and self.now-self.menus[i] < MENU_SAID

    def free_for(self, j, i):
        """Whether j can hear now, from its first page, what the story tells i."""
        return self.hands_free(j) and self.can_listen(j, i)

    # ---- Waiting ----
    def owes(self, i, key=None):
        """Whether this trainer has a talk (this one) to read on this map."""
        z = self.players[i]['region']
        return any(row[1] == z and key in (None, row[0]) for row in self.unread[i])

    def attends(self, i, key):
        """Whether this trainer reads this talk or is about to. A friend on another map holds up nobody."""
        return bool(self.panel[i] and self.panel[i][0] == key) or self.owes(i, key)

    def gathers(self, i):
        """The talk that waits until both are free, or None."""
        for key, region, _ in self.unread[i]:
            if region != self.players[i]['region'] or not self.for_both(key):
                continue
            j = self.mate_for(i, key)
            if j is not None and self.owes(j, key):
                return None if self.waited_enough(key, j) and self.waited_enough(key, i) else key
        return None

    def waited_enough(self, key, j):
        return (self.now-self.gathering.setdefault(key, self.now) >= WAIT
                or self.now-self.pressed_at[j] >= AWAY)

    def gather_view(self, i):
        """What a trainer reads while a talk waits for both of them, or None."""
        key = self.gathers(i)
        if not key:
            return None
        name = self.partner_name(i)
        if self.may_throw(i):
            return dict(text=say('先投球吧，{name}等着你，忙完就一起往下看。', name=name))
        if self.in_menu(i):
            return dict(text=say('{name}在等你。合上菜单，就一起往下看。', name=name))
        if self.life.lines[i]:
            return dict(text=say('{name}在等你。收了竿，就一起往下看。', name=name))
        if self.now-self.stays[i] < STAY_SAID:
            return dict(text=say('先别走远，等{name}忙完，就一起往下看。', name=name))
        return dict(text=say('等{name}忙完，就一起往下看。', name=name))

    # ---- Who has read it ----
    def tick_reading(self):
        """Write down who has read a talk, and what the friend has yet to hear."""
        for i in range(2):
            if self.fights[i]:
                self.menus[i] = None  # a battle covers it, and the page tells no more
            panel, was = self.panel[i], self.reading[i]
            if was and panel != was:
                self.reading[i] = None
                # Not whoever lost the connection in the middle of it: it comes back to them.
                if not any(row[0] == was[0] for row in self.unread[i]):
                    self.note_read(i, was[0])
        for i in range(2):
            panel = self.panel[i]
            if not panel or not self.page_open[i] or self.page_open[i][0] != panel:
                self.page_open[i] = (panel, self.now) if panel and panel[0] in once_talks() else None
            if panel and panel != self.reading[i] and self.for_both(panel[0]):
                host = i if self.listen[i] is None else self.listen[i]
                if self.says_once(host, *panel):
                    self.reading[i] = panel
                    if host == i:
                        self.owe_friend(i, panel[0])
        self.gathering = {key: at for key, at in self.gathering.items()
                          if any(row[0] == key for rows in self.unread for row in rows)}

    def owe_friend(self, i, key):
        """The friend who does not hear it now reads it when they are free, or back on this map."""
        j = 1-i
        if not (self.has_read(j, key) or self.reads(j, key)):
            self.owe_talk(j, key)
            self.unread[j][-1][1] = self.players[i]['region']
            self.want_save = True

    def presses_past(self, i, action):
        """Whether this press was meant for the map, where a talk told only once has just opened: also one that each
        reads for themselves, and also when playing alone. Closed like that, it would count as read."""
        panel = self.panel[i]
        if not panel or panel[0] not in once_talks():
            return False
        fresh = not self.page_open[i] or self.page_open[i][0] != panel or self.now-self.page_open[i][1] < FRESH
        return (action in CUTS or action == 'move' and fresh) and (
            not self.has_read(i, panel[0]) and self.says_once(i if self.listen[i] is None else self.listen[i], *panel))
