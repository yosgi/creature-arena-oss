"""Granny Mian's blanket on its way to the sheep: who carries it, who waits, and how it is laid on.

The one who led the talk has it in the arms and must be at the sheep; either of the two then begins.
Whoever waits there too long gets it from the friend's partner. web/ranch_blanket.js draws it.
"""
from math import dist

from i18n import listing, say
from stories import scenes
from stories.ranch_stage import RANCH, SHOWS, perform
from world.regions import Z, center

SHED = Z('room.wool_shed')
EWE = 'farm_ewe'
BLANKET = 'farm_blanket'  # who has it on
# The finished blanket on its way to the sheep both chose: "lamb:0", with the seat that led the talk.
CARRY = 'farm_carry'
LAMB = 'ranch_sheep'  # drawn and told by ranch.py
LETS_GO = 8  # pixels: a step away from the blanket, as walkedOff() in web/ranch_people.js
PATIENCE = 60  # seconds one waits at the sheep before the blanket is sent over
CALLS = 10  # seconds between two calls to the one with the blanket
# Seconds after another notice: only the last one is sent, and each can be read for 2.4 (NOTICE_MS in
# web/field.js).
NEXT = 2.5
# What they are called before anybody has told their names (Old Du does).
DOG = 'farm_dog'
STRANGERS = {DOG: '坐在路口的老狗', EWE: '卧在干草上的老羊'}
SLEEPERS = {LAMB: 'lamb', EWE: 'ewe'}
COVERED = {'lamb': '小卷往毯子底下拱了拱，尾巴尖亮了一下，睡得更沉了。',
           'ewe': '白糖低头闻了闻毯子，把下巴搁在上面，慢慢闭上了眼睛。'}


class RanchBlanket:
    def init_blanket(self):
        self.farm_warm = 0  # when the sheep has settled under the blanket, 0: nothing to tell
        # What each has been told on the ranch about the blanket: (holds it, the sheep is awake), or None.
        self.farm_here = [None, None]
        self.farm_hands = {}  # seat -> where they stand, while they lay it on
        self.farm_waiter = None  # [seat, since when] of whoever called from the sheep and still waits there
        self.farm_calls = 0  # when the one with the blanket was last called to the sheep

    def tick_blanket(self):
        self.tick_waiter()
        self.farm_reminds()
        self.tick_blanket_hands()

    def farm_carried(self):
        """For whom the blanket is that the two carry, or None."""
        whom = str(self.flags.get(CARRY, '')).partition(':')[0]
        return whom if whom in COVERED and BLANKET not in self.flags else None

    def farm_bearer(self):
        """The seat that has it in its arms, or None. Whoever led the talk; the friend while that one is
        offline, or away from the ranch where the friend is."""
        if not self.farm_carried():
            return None
        i = int(self.flags[CARRY].endswith(':1') and not self.solo)
        here = [not self.offline[n] and self.players[n]['region'] in (RANCH, SHED) for n in (0, 1)]
        return 1-i if not self.solo and here[1-i] and not here[i] else i

    def farm_awake(self):
        """Whether Xiaojuan is up, until Amu has it back."""
        return 'ranch_lost' in self.flags and 'ranch_fraud' not in self.flags

    def farm_where(self, whom):
        if whom == 'ewe':
            return '白糖在草药房后头，躺在干草上的那只就是。'
        if self.farm_awake():
            return '小卷这会儿醒着呢。等阿牧领它回了家，它打起盹来，再替它盖上。'
        return ('小卷在牧人小屋边上打盹，跟着阿牧就找着了。' if 'ranch_fraud' in self.flags else
                '小卷在南边草地上打盹，头顶撑着小纸伞的那只就是。')

    def farm_waits(self, point):
        """The sheep the blanket is for shows it."""
        if SLEEPERS[point['id']] == self.farm_carried() and not point.get('awake'):
            point.update(call=True, verb='盖上毯子')

    def farm_decorate(self, i, spots):
        """Whoever stands at the sheep without the blanket reads what is missing."""
        bearer = self.farm_bearer()
        for s in spots:
            name = self.farm_unknown(i, s['id'])
            if name:
                s['name'] = name
            if (bearer not in (None, i) and SLEEPERS.get(s['id']) == self.farm_carried() and not s.get('awake')
                    and not self.farm_near(bearer, s)):
                s['verb'] = '等好友抱毯子来'

    def farm_unknown(self, i, key):
        """What trainer i calls somebody whose name nobody has said yet, or None."""
        if key in STRANGERS:
            return None if 'farm_heard' in self.flags else STRANGERS[key]
        if key == 'ranch_fraud':
            return None if key in self.seen[i] or {'ranch_choice', key} & self.flags.keys() else '喊人的陌生人'
        if key == LAMB:
            return None if {'ranch_evidence', 'ranch_fraud'} & self.flags.keys() else '打盹的小羊'
        return None

    def farm_near(self, seat, s):
        p = self.players[seat]
        return (p['region'] == RANCH and not self.offline[seat]
                and dist(p['pos'], center(s['x'], s['y'])) < 80)

    def farm_free(self, seat):
        """Whether this trainer has both hands for the blanket."""
        return not (self.fights[seat] or self.results[seat] or self.panel[seat] or self.rest[seat]
                    or self.life.lines[seat] or self.life.talk[seat] or self.players[seat].get('ride'))

    def farm_calls_over(self, i, bearer, s):
        """The blanket is not here yet: says so to both, so that nobody waits without knowing."""
        if not self.farm_waiter or self.farm_waiter[0] != i:
            self.farm_waiter = [i, self.now]
        who, whose = self.players[i]['name'], '小卷' if s['id'] == LAMB else '白糖'
        if self.farm_near(bearer, s):
            self.notice(i, scenes.BUSY)
            line = (say('{who}在等你呢。下马来，一起盖上吧。', who=who) if self.players[bearer].get('ride') else
                    say('{who}在等你呢。收了鱼竿，一起盖上吧。', who=who) if self.life.lines[bearer] else
                    say('{who}在等你呢。起来吧，一起把毯子盖上。', who=who) if self.rest[bearer] else
                    say('{who}在等你呢。这边说完了，就一起盖上吧。', who=who))
        else:
            self.notice(i, say('毯子在{who}怀里呢。等{who}抱过来，再一起盖上。', who=self.players[bearer]['name']))
            line = say('{who}在{whose}身边等着，把毯子抱过去吧。', who=who, whose=whose)
        if self.now >= self.farm_calls and not (self.fights[bearer] or self.results[bearer]):
            self.farm_calls = self.now+CALLS
            self.notice(bearer, line)

    def tick_waiter(self):
        """Nobody waits for ever for a friend who is away from the keys or does not come: their partner
        brings the blanket over."""
        if not self.farm_waiter:
            return
        i, since = self.farm_waiter
        whom, bearer = self.farm_carried(), self.farm_bearer()
        s = next((s for s in self.locations(RANCH) if SLEEPERS.get(s['id']) == whom), None) if whom else None
        if (not s or s.get('awake') or bearer == i or not self.farm_near(i, s)
                or self.farm_near(bearer, s) and self.farm_free(bearer)):
            self.farm_waiter = None
            return
        if self.now-since < PATIENCE or not self.farm_free(i):
            return
        self.farm_waiter = None
        self.flags[CARRY] = f'{whom}:{i}'
        self.want_save = True
        whose = '小卷' if whom == 'lamb' else '白糖'
        self.notice(i, say('{who}的伙伴把毯子驮过来了。{whose}等着呢，替它盖上吧。',
                           who=self.players[bearer]['name'], whose=whose))
        self.notice(bearer, say('你的伙伴把毯子给{who}送过去了。忙完了，也来看看{whose}吧。',
                                who=self.players[i]['name'], whose=whose))
        # Both have just heard who has it.
        self.farm_here = [(seat == i, False) for seat in (0, 1)]

    def farm_cover(self, i, key):
        """Laid over the sheep: no words, only the hands and the sheep. Either of the two begins it, but
        whoever has the blanket must be there. True when handled here."""
        whom, s = SLEEPERS.get(key), self.nearest(i, key)
        if not whom or whom != self.farm_carried() or not s or s.get('awake'):
            return False
        seats = [seat for seat in self.farm_seats()
                 if seat == i or self.farm_near(seat, s) and self.farm_free(seat)]
        bearer = self.farm_bearer()
        if bearer not in seats:
            self.farm_calls_over(i, bearer, s)
            return True
        for seat in seats:
            self.stop(seat)
            self.farm_hands[seat] = list(self.players[seat]['pos'])
        self.flags[BLANKET] = whom
        self.flags.pop(CARRY)
        self.farm_note('毯子轻轻盖在了小卷身上。它没醒，往里头拱了拱。' if whom == 'lamb' else
                       '毯子轻轻盖在了白糖身上。它闻了闻，把下巴搁了上去。')
        perform(self, 'blanket', id=key, spot=[s['x'], s['y']],
                seats=[seat in seats for seat in (0, 1)])
        self.farm_warm = self.now+SHOWS['blanket']
        return True

    def farm_holds(self, i):
        """Both hands are at the blanket, until it lies well or they take a step."""
        return '嘘，先等它睡稳。' if i in self.farm_hands and self.now < self.farm_warm else ''

    def farm_attends(self, i):
        """The sheep that this trainer is laying the blanket on, or None."""
        act = self.ranch_acts.get('blanket')
        return center(*act['spot']) if act and self.farm_holds(i) else None

    def tick_blanket_hands(self):
        for seat, pos in list(self.farm_hands.items()):
            p = self.players[seat]
            if (self.now >= self.farm_warm or self.offline[seat] or p['region'] != RANCH
                    or dist(p['pos'], pos) > LETS_GO):
                del self.farm_hands[seat]

    def farm_reminds(self):
        """Whoever is on the ranch hears once who has the blanket and where it goes, and again when that
        changes; the words about it come when it lies there."""
        if self.farm_warm and self.now >= self.farm_warm:
            self.farm_warm = 0
            for seat in self.farm_seats():
                self.notice(seat, COVERED[self.flags[BLANKET]])
        whom, bearer = self.farm_carried(), self.farm_bearer()
        for seat in self.farm_seats():
            here = self.players[seat]['region'] == RANCH and not self.offline[seat]
            news = (seat == bearer, whom == 'lamb' and self.farm_awake()) if whom and here else None
            if news and news != self.farm_here[seat]:
                said = self.notices[seat]
                if self.panel[seat] or self.busy(seat) or said and self.now-said[0] < NEXT:
                    continue  # after the talk, or after what they were just told
                holds = '毯子抱好了。' if seat == bearer else say(
                    '毯子在{who}怀里。', who=self.players[bearer]['name'])
                self.notice(seat, listing([holds, self.farm_where(whom)], ''))
            self.farm_here[seat] = news
