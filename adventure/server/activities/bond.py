"""What the two trainers do with each other on the road: short exchanges in speech bubbles, and,
standing side by side, a shared meal, a gift, a high five, a poke and a race.

- The server decides everything, so both screens show the same.
- Nothing here blocks: a bubble never stops anybody, an invitation simply runs out, and only a
  finished gift opens a dialogue (Dialogue.tell).
- Goods move in one step on the server. Each gift names the giver's ticket, which counts up with
  every gift, so a repeated or late message does nothing.
In solo play the companion answers for herself, and now and then offers something from her own bag.
"""
import time
from math import ceil, dist, hypot
from random import Random, SystemRandom

from activities import map_play, shop
from activities.bond_lines import (ASKS, CAUGHT, EATING, EXCHANGES, FIVE_DONE, GIVES, GREW, POKED,
                                   POKED_OUT, RACE_DRAW, RACE_EARLY, RACE_LOST, RACE_TIE, RACE_WON, THANKS)
from creatures.field_data import FORMS
from field.awake import dozes
from field.movement import WALK, direction
from i18n import say
from stories import scenes
from stories.episode import Episode
from world.regions import (OUTDOORS, REGION_IDS, ROOMS, TILE, Z, ZONES, cell, center, clear, near_gate,
                           neighbours, route, visible)
from world.sky import RAIN

# ---- Speech ----
HEAR = 130  # pixels between two trainers who chat
CALM = 4  # seconds without anything else before somebody starts
AFTER = 2.5  # seconds after a scene of a story in which the key is not for the friend yet
WATCH = 5  # seconds in which nobody chats after something of the map was started
SETTLE = 12  # and after coming to another map
GAP = (75, 150)  # seconds between two exchanges
AGAIN = 90*60  # before the same exchange may come back
EVENT = 240  # how long something that happened is worth a remark
CHAPTER = 900
NEWS_AGE = 40  # seconds before the solo companion tells about a partner she caught
NEWS_REST = 6  # quiet seconds after a scene before she tells anything
NEWS_GAP = (180, 300)  # seconds between two pieces of news
NEWS_KEPT = 3
FAR = 14*TILE  # further apart than this for AWAY seconds counts as having fallen behind
AWAY = 6
# ---- Side by side ----
REACH = 64
REACH_SOLO = 100  # the companion keeps three cells away outdoors and comes closer when asked
SIDE = 11  # pixels to each side of the middle when they stand or sit together
OPEN = {'five': 6, 'eat': 12, 'race': 12, 'gift': 20}  # seconds an invitation stays open
POKE_WAIT = 2.5
CHOOSING = 45  # a trainer who picks a gift gets dialogues of their own only afterwards
MEALS = 2  # shared meals per day
MEAL_TIME = 7
MEAL_SPRINT = 90
COMPANION = (.6, 1.1)  # seconds the companion takes to answer
READY = 3  # countdown of a race
UNFAIR = 6  # pixels by which the ways of the two may differ
MEASURED = 10  # places for a starting line that are measured for one goal
LINE_UP = 5*TILE  # the longest walk to the starting line
FALSE_START = .6  # seconds lost by who starts before the word
SHOUT = .8  # the word stays in the picture for so long, and nobody talks over it
# Where the flag may be, in cells from the two.
GOALS = ((14, 0), (-14, 0), (0, 12), (0, -12), (10, 8), (-10, 8), (10, -8), (-10, -8), (8, 0), (-8, 0), (0, 8), (0, -8))
HER_START = (.3, .6)  # seconds the solo companion needs to react
RACE_TIME = 30
SEARCH = 6  # seconds the search for a place to run may take after both agreed
SLICE = .004  # seconds of one step it may use: then it goes on in the next one
FINISH = 24
PASSED = 2.6*TILE  # so far beside or behind the flag it counts as well, for whoever ran across its line
COINS = 'coins'
# Extra weight of what just happened, a place, the weather or the hour; anywhere is 1.
EVENTS = {'won', 'lost', 'badge', 'partner', 'behind', 'nofish', 'fished', 'mount', 'lowballs',
          'poor', 'rich'}
CHAPTERS = {'road', 'ranch_fraud', 'school', 'bridge', 'village', 'lake_lapras', 'bay', 'fog_end'}
TIMES = {'day', 'night', 'morning', 'noon', 'dusk', 'wet', 'storm', 'mist', 'clear', 'outdoor',
         'indoor'}


def seconds(text):
    """How long a bubble stays: enough to read it, also in a longer language."""
    return min(5, 1.6+.15*len(text))


class RacePlan:
    """The search for a place to run, from where the two stand (key). found: None while it goes on,
    False when there is none. A copy of the room (rooms/rewind.py) cannot hold a search under way, so
    it leaves that out, and the search begins again after going back."""

    def __init__(self, key):
        self.key = key
        self.search = self.found = None

    def __getstate__(self):
        return dict(vars(self), search=None)


MOURNED = 'mourned:'  # flag, and the name of the map: the last day on which nobody jokes there


class Bond:
    """Mixed into Field."""

    def init_bond(self):
        self.speech = [None, None]  # what each trainer says now: [text, id, until, kind]
        self.speech_id = SystemRandom().randrange(1<<20)
        self.banter = []  # the rest of the exchange: (seat, text)
        self.banter_next = 0
        self.chatted = set()  # which lines in `speech` belong to small talk
        self.banter_from = 40
        # What the solo companion has yet to tell: [kind, old form, new form, time], oldest first.
        self.mate_news = []
        self.telling = None  # the news being told
        self.news_from = 0
        self.news_next = 0  # not before this time, see NEWS_GAP
        self.news_told = [0, 0]  # how many of CAUGHT and of GREW she has used
        self.said = {}  # exchange -> when it was last heard
        self.calm = self.bond_look = 0
        self.happened = {}  # tag -> (time, seat)
        self.saw = None  # what bond_watch compares with
        self.apart_since = None
        # From a random start, so that a message from before a restart never fits.
        self.bond_ticket = [SystemRandom().randrange(1<<20) for _ in range(2)]
        self.choosing = [0, 0]
        self.offer = None
        self.scene_until = 0
        self.offer_id = 0
        self.poked = [[], []]
        self.meals = [-1, 0]
        self.meal = None
        self.five = None
        self.race = None
        self.race_plan = None  # looking for a place to run
        self.race_ask = None  # (who wants to race, until when a place is looked for): the friend is asked after that
        self.race_until = None  # both agreed; until then the search may take
        self.bond_fx = None
        self.answer_at = None  # the companion's answer: (time, invitation)
        self.treat = [-1, 0]  # day of her last gift, and when she may ask again

    # ---- Who is free ----
    def at_ease(self, i):
        """Nothing at all goes on with this trainer."""
        return self.bond_free(i) and not self.bond_choosing(i)

    def bond_free(self, i, invited=False):
        """The same, but the gift panel may be open. invited: an open invitation and news that waits do
        not count."""
        p = self.players[i]
        return not (self.fights[i] or self.results[i] or p.get('battling') or self.panel[i]
                    or self.words[i] and not invited or self.life.talk[i] or self.life.lines[i] or self.lurk[i]
                    or self.invite and not invited or self.staff_approach[i] or self.offline[i]
                    or self.title_until[i] > self.now
                    or (p.get('ride') or {}).get('ph') in ('on', 'off')
                    or self.town_busy(i) or self.held(i))

    def bond_choosing(self, i):
        """Whether this trainer has the gift panel open; a dialogue waits for it."""
        return self.choosing[i] > self.now

    def bond_gap(self):
        """Pixels between the two, or None on different maps."""
        a, b = self.players
        return dist(a['pos'], b['pos']) if a['region'] == b['region'] else None

    def mourn(self, z):
        """Something sad happened on this map: for the rest of the day, until the next sunrise, nobody jokes there. A story calls
        it once; it is saved with the flags."""
        self.flags[MOURNED+REGION_IDS[z]] = str(self.egg_morning())
        self.banter, self.speech, self.want_save = [], [None, None], True

    def mourning(self, z):
        """Whether today is such a day on this map, or in a house there. For whoever else would be cheerful."""
        z = z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]
        return self.flags.get(MOURNED+REGION_IDS[z]) == str(self.egg_morning())

    def quiet_day(self, i):
        """Whether this trainer's page is softer today: no fanfares (QUIET_CUES in web/story_music.js) and a plain
        page after a victory (web/game/result_screen.js)."""
        from stories import registry
        return (self.mourning(self.players[i]['region']) or self.fog_mourns()
                or any(soft(self, i) for soft in registry.hooks('soft')))

    def bond_hush(self):
        """Places and moments of a story where nobody is in the mood for jokes."""
        from stories import registry
        from stories.fog import WOODS
        from stories.valley import VALLEY, inside
        p = self.players[0]
        zones = {z if z < OUTDOORS else ROOMS[z-OUTDOORS][0] for z in (q['region'] for q in self.players)}
        if any(self.mourning(z) for z in zones):
            return True
        if any(tense(self, z) for tense in registry.hooks('tense') for z in zones):  # also in a house there
            return True
        return bool(self.fog_apart() or p['region'] == WOODS and self.fog_on()
                    and not self.fog_done()
                    or p['region'] == VALLEY and 'village' not in self.flags
                    and any(inside(q['pos'], 2) for q in self.players))

    def bond_near(self):
        """Whether the two can do something together now."""
        gap = self.bond_gap()
        if gap is None or gap > (REACH_SOLO if self.solo else REACH):
            return False
        a, b = self.players
        z = a['region']
        return (not (a.get('ride') or b.get('ride') or any(self.rest) or self.fog_apart())
                and visible(a['pos'], b['pos'], z, self.walls(0, z)))

    def bond_idle(self):
        """The same, also while one of them has the gift panel open."""
        return bool(self.bond_free(0) and self.bond_free(1) and self.bond_near()
                    and not self.meal and not self.five and not self.race and not self.race_until)

    def bond_scene(self):
        """Whether a story shows something around one of them, or did a moment ago. Whoever presses the
        key then is reading on or looking, and does not mean the friend."""
        shown = [scenes.scene_of(self, i, but='map_play')[0] for i in range(1 if self.solo else 2)]
        if (any(name and name != 'bond' for name in shown) or self.asides
                or any(self.cast_of(i) for i in range(1 if self.solo else 2) if not self.panel[i])):
            self.scene_until = self.now+AFTER
        return self.now < self.scene_until

    def bond_watching(self):
        """Whether they are on a train, in a game of the town, or have just started something of the map: what
        happens there, and what is said about it, comes first."""
        z = self.players[0]['region']
        return (any(self.town_busy(i) for i in (0, 1)) or self.sprout_watching(z)
                or any(self.now-at < WATCH and map_play.SPOTS[key]['z'] == z for key, at in self.play_at.items()))

    def together(self, i):
        return self.bond_idle() and self.at_ease(i) and self.at_ease(1-i)

    # ---- Speaking ----
    def speak_up(self, i, text, kind='', stay=None):
        if not text:
            return self.now  # nothing to say: no empty bubble, and nobody waits for it
        if not kind and dozes(self, i):
            i = 1-i  # nobody talks in their sleep: the one who plays says it
        self.speech_id += 1
        until = self.now+(stay or seconds(text))
        self.speech[i] = [text, self.speech_id, until, kind]
        return until

    def bond_event(self, tag, i=None):
        self.happened[tag] = (self.now, i)

    def bond_watch(self):
        """Notice what happened since the last look."""
        flags = {k for k in CHAPTERS if k in self.flags}
        now = [dict(result=(self.results[i] or {}).get('result'),
                    gain=(self.gains[i] or [None])[0], haul=self.life.hauls[i],
                    line=bool(self.life.lines[i]), badges=self.badge_count(i))
               for i in range(2)]
        saw, self.saw = self.saw, (now, flags)
        if saw is None:
            return
        for key in flags-saw[1]:
            self.bond_event(key)
        for i, (old, new) in enumerate(zip(saw[0], now)):
            if self.solo and i:
                continue  # she only comes along, so the news is the player's
            if new['result'] != old['result'] and new['result'] in ('victory', 'loss'):
                self.bond_event('won' if new['result'] == 'victory' else 'lost', i)
            if new['gain'] != old['gain'] and new['gain'] is not None:
                self.bond_event('partner', i)
            if new['badges'] > old['badges']:
                self.bond_event('badge', i)
            if new['haul'] is not old['haul'] and new['haul']:
                self.bond_event('fished', i)
                self.happened.pop('nofish', None)
            elif old['line'] and not new['line']:
                self.bond_event('nofish', i)
        gap = self.bond_gap()
        if gap is None or gap > FAR:
            self.apart_since = self.now if self.apart_since is None else self.apart_since
        elif gap < HEAR:
            if (self.apart_since is not None and self.now-self.apart_since > AWAY
                and not any(self.offline)):
                late = 1 if self.solo else next(
                    (i for i, p in enumerate(self.players) if p.get('moving')), 1)
                self.bond_event('behind', late)
            self.apart_since = None

    def bond_tags(self):
        """{tag: trainer it is about, or None} of everything that is true now."""
        z = self.players[0]['region']
        hour, night = self.life.hour(self.now), self.life.night(self.now)
        tags = {REGION_IDS[z]: None, 'night' if night else 'day': None}
        if z < OUTDOORS:
            tags['outdoor'] = None
            if ZONES[z].get('coast'):
                tags['coast'] = None
        else:
            tags['indoor'] = None
        for name, yes in (('morning', 6 <= hour < 9), ('noon', 11 <= hour < 13),
                          ('dusk', 17 <= hour < 19), ('wet', self.sky in RAIN),
                          ('storm', self.sky == '雷雨'), ('mist', self.sky == '薄雾'),
                          ('clear', self.sky == '晴')):
            if yes:
                tags[name] = None
        for tag, (at, i) in self.happened.items():
            if self.now-at < (CHAPTER if tag in CHAPTERS else EVENT):
                tags[tag] = i
        for tag in CHAPTERS:
            if tag in self.flags:
                tags.setdefault(tag, None)
        riders = [i for i, p in enumerate(self.players) if p.get('ride')]
        if riders:
            tags['mount'] = riders[0]
            if len(riders) == 2 and not any(p['ride'].get('seat') for p in self.players):
                tags['mount_both'] = None
        for i in range(1 if self.solo else 2):
            bag, coins = self.life.bags[i], self.life.coins[i]
            if sum(bag.get(k, 0) for k in shop.BALL_KINDS) <= 2:
                tags['lowballs'] = i
            if coins < 4:
                tags['poor'] = i
            elif coins >= 250:
                tags['rich'] = i
        return tags

    def bond_pick(self):
        """(name, seat of A) of the next exchange, or None."""
        tags = self.bond_tags()
        pool = []
        for name, (when, _) in EXCHANGES.items():
            if self.now-self.said.get(name, -AGAIN) < AGAIN or any(t not in tags for t in when):
                continue
            kinds = set(when)
            fresh = any(k in self.happened and k in CHAPTERS for k in kinds)
            weight = (8 if kinds & EVENTS or fresh else 1.5 if kinds & CHAPTERS or not kinds
                      else 2 if kinds <= TIMES else 4)
            about = next((tags[t] for t in when if tags[t] is not None), None)
            pool.append((name, about, weight))
        if not pool:
            return None
        at = self.bond_rng.random()*sum(w for *_, w in pool)
        for name, about, weight in pool:
            at -= weight
            if at <= 0:
                break
        return name, self.bond_rng.randrange(2) if about is None else about

    def tick_banter(self):
        """At most one exchange at a time, one line after the other."""
        if any(who in ('A', 'B') for who, *_ in self.mead_says):
            # What the two say in a story has their heads for itself.
            self.calm, self.banter = self.now, []
            self.telling = None  # she tells it again
            self.speech = [row if row and row[3] else None for row in self.speech]
            return
        ease = (self.at_ease(0) and self.at_ease(1) and not self.bond_hush()
                and not dozes(self, 0) and not dozes(self, 1))
        gap, scene = self.bond_gap(), self.bond_scene() or self.bond_watching()
        if not ease or gap is None or gap > HEAR*1.6 or scene:
            self.calm = self.now
            self.telling = None  # she tells it again
            if self.banter or self.chatted and scene:
                self.banter = []
                # In a scene the last line of a chat goes as well, but never what the story lets them say.
                self.speech = [None if row and row[1] in self.chatted else row for row in self.speech] \
                    if scene else [None, None]
                self.chatted.clear()
            return
        if self.banter:
            if self.now >= self.banter_next:
                seat, line = self.banter.pop(0)
                if self.telling and self.telling[1] is not line:
                    # Her first line was read to its end.
                    self.mate_news = [row for row in self.mate_news if row is not self.telling[0]]
                    self.news_told[self.telling[0][0] == 'grew'] += 1
                    self.news_next = self.now+self.bond_rng.uniform(*NEWS_GAP)
                    self.telling = None
                self.banter_next = self.speak_up(seat, line)+.15
                self.chatted.add(self.speech_id)
            return
        news = self.mate_news and self.news_ready()
        if (self.now < self.banter_from and not news or self.now-self.calm < CALM or gap > HEAR
            or any(self.speech) or self.offer or self.meal or self.five or self.race or self.race_until
            or self.bond_hush()):
            return
        if news:
            return self.tell_news(news)
        found = self.bond_pick()
        self.banter_from = self.now+self.bond_rng.uniform(*GAP)
        if not found:
            return
        name, a = found
        self.said[name] = self.now
        names = dict(a=self.players[a].get('name') or '', b=self.partner_name(a))
        self.banter = [(a if who == 'A' else 1-a, say(text, **names))
                     for who, text in EXCHANGES[name][1]]
        self.banter_next = self.now
        for tag in EXCHANGES[name][0]:  # one remark about it is enough
            if tag in EVENTS:
                self.happened.pop(tag, None)

    # ---- What the solo companion has to tell ----
    def mate_grew(self, old, new):
        """One of her partners evolved. Everybody sees it walking there, so she tells it soon. Of one
        she has not even told about she only says what it is now."""
        for row in self.mate_news:
            if row[2] != old or self.telling and self.telling[0] is row:
                continue
            if row[0] == 'caught':
                row[2] = new
                return
            old = row[1]
            self.mate_news.remove(row)
            break
        self.mate_news.append(['grew', old, new, self.now])
        del self.mate_news[:-NEWS_KEPT]

    def news_ready(self):
        """The news she tells now, or None. Never in a scene, a rest or right after them."""
        if not self.solo or any(self.rest) or scenes.scene_of(self, 0)[1]:
            self.news_from = self.now+NEWS_REST
        if not self.solo or self.now < max(self.news_from, self.news_next):
            return None
        rows = sorted(self.mate_news, key=lambda row: row[0] != 'grew')
        return next((row for row in rows if row[0] == 'grew' or self.now-row[3] >= NEWS_AGE), None)

    def tell_news(self, row):
        kind, old, new, _ = row
        lines = GREW if kind == 'grew' else CAUGHT
        words = lines[self.news_told[kind == 'grew'] % len(lines)]  # each before one comes again
        self.banter = [(1 if who == 'A' else 0, say(text, mon=FORMS[new], old=FORMS[old]))
                       for who, text in words]
        self.telling = (row, self.banter[0][1])
        self.banter_next = self.now
        self.banter_from = self.now+self.bond_rng.uniform(*GAP)

    # ---- Inviting ----
    def bond_act(self, i, action, value):
        if action != 'bond':
            return False
        if self.solo and i:
            return True
        do, *rest = value if isinstance(value, list) and value else [None]
        if do == 'choose' and len(rest) == 1:
            self.choosing[i] = (
                self.now+CHOOSING if rest[0] is True and self.bond_near() and self.bond_free(i)
                and not self.mate_fights(i)
                else 0)
        elif do == 'give' and len(rest) == 3:
            self.give(i, *rest)
        elif do == 'yes' and len(rest) == 1:
            if (self.offer and type(rest[0]) is int and rest[0] == self.offer['id']
                and self.offer['by'] != i):
                self.bond_accept(i)
        elif rest or not isinstance(do, str):
            pass
        elif do == 'poke':
            self.choosing[i] = 0
            self.poke(i)
        elif do in ('five', 'eat', 'race'):
            self.choosing[i] = 0
            self.bond_ask(i, do)
        return True

    def bond_why_not(self, i, kind):
        """Why this cannot be proposed now, as a line for the trainer, or ''."""
        if kind == 'eat':
            if self.meals_left() <= 0:
                return '今天已经一起吃过两顿了，肚子圆圆的。明天再吃吧。'
            if self.bread_from(i) is None:
                return '背包里没有蜂蜜面包了。面包店的麦子那里有。'
        if kind == 'race' and self.players[i]['region'] >= OUTDOORS:
            return '屋里可不能赛跑，会撞到桌子的。'
        return ''

    def bond_ask(self, i, kind):
        if not self.together(i):
            if self.at_ease(i) and self.bond_near():
                self.notice(i, say('{name}正忙着，等一下再说吧。', name=self.partner_name(i)))
            return
        offer = self.offer
        if offer and offer['by'] != i and offer['kind'] == kind:
            return self.bond_accept(i)  # both had the same idea
        if offer and offer['by'] == i and offer['kind'] == kind:
            return
        why = self.bond_why_not(i, kind)
        if why:
            return self.notice(i, why)
        if kind == 'race':  # the friend is asked once there is a place to run
            if self.race_ask and self.race_ask[0] != i:
                self.race_ask, self.race_until = None, self.now+SEARCH  # both had the same idea
            elif not self.race_ask:
                self.race_ask = i, self.now+SEARCH
            return
        self.race_ask = None
        self.bond_offer(i, kind)

    def bond_offer(self, i, kind, **more):
        self.banter = []
        self.speech[1-i] = None
        self.offer_id += 1
        self.offer = dict(id=self.offer_id, by=i, kind=kind, until=self.now+OPEN[kind], **more)
        self.speak_up(i, ASKS[kind], 'ask', OPEN[kind])
        if self.solo and i == 0:
            self.answer_at = (self.now+self.bond_rng.uniform(*COMPANION), self.offer_id)

    def bond_accept(self, i):
        offer = self.offer
        if not self.together(i):
            return
        kind, by = offer['kind'], offer['by']
        why = '' if kind == 'gift' else self.bond_why_not(by, kind)
        self.bond_drop()
        if why:
            for seat in self.team(i):
                self.notice(seat, why)
        elif kind == 'gift':
            self.hand_over(by, offer['item'], offer['qty'])
        elif kind == 'eat':
            self.eat_together(by)
        elif kind == 'race':
            self.race_until = self.now+SEARCH
        else:
            self.step_closer(by)
            self.five = dict(until=self.now+.9)

    def bond_drop(self):
        if self.offer:
            self.speech[self.offer['by']] = None
        self.offer = self.answer_at = None

    def step_closer(self, i):
        """Both come to the middle, side by side."""
        a, b = (p['pos'] for p in self.players)
        z = self.players[0]['region']
        mid = [(a[0]+b[0])/2, (a[1]+b[1])/2]
        left = 0 if a[0] <= b[0] else 1
        spots = [None, None]
        for seat, side in ((left, -SIDE), (1-left, SIDE)):
            spots[seat] = [mid[0]+side, mid[1]]
        if not all(clear(s, z, self.walls(0, z)) for s in spots):
            return
        for seat, spot in enumerate(spots):
            self.axis[seat] = None
            self.paths[seat] = [spot]

    def bond_goal(self):
        """Whether the solo companion walks somewhere of her own instead of following."""
        return bool(self.five or self.meal or self.race or self.race_until)

    # ---- High five, poke ----
    def tick_five(self):
        if not self.five:
            return
        if not (self.at_ease(0) and self.at_ease(1)):
            self.five = None
            return
        if any(self.paths) and self.now < self.five['until']:
            return
        self.five = None
        a, b = self.players
        gap = self.bond_gap()
        if gap is None or gap > REACH:
            return
        left = 0 if a['pos'][0] <= b['pos'][0] else 1
        self.players[left]['face'], self.players[1-left]['face'] = 6, 2
        self.bond_effect('five', [(a['pos'][0]+b['pos'][0])/2, (a['pos'][1]+b['pos'][1])/2])
        self.speak_up(self.bond_rng.randrange(2), self.bond_rng.choice(FIVE_DONE))

    def bond_effect(self, kind, pos, seat=None):
        self.speech_id += 1
        self.bond_fx = dict(kind=kind, id=self.speech_id, at=self.now, seat=seat,
                            region=self.players[0]['region'], pos=[round(v, 1) for v in pos])

    def poke(self, i):
        j = 1-i
        if not self.together(i) or self.poked[j] and self.now-self.poked[j][-1] < POKE_WAIT:
            return
        self.banter = []
        self.poked[j] = [t for t in self.poked[j] if self.now-t < 40]+[self.now]
        self.bond_effect('poke', self.players[j]['pos'], j)
        lines = POKED_OUT if len(self.poked[j]) > 4 else POKED
        self.speak_up(j, self.bond_rng.choice(lines))

    # ---- Eating together ----
    def meals_left(self):
        day = shop.day(self.life, self.now)
        return MEALS-(self.meals[1] if self.meals[0] == day else 0)

    def bread_from(self, i):
        """Whose bread is shared: one's own first, then the friend's."""
        return next((n for n in (i, 1-i) if self.life.bags[n].get('bread', 0) > 0), None)

    def eat_together(self, i):
        owner = self.bread_from(i)
        self.life.bags[owner]['bread'] -= 1
        day = shop.day(self.life, self.now)
        self.meals = [day, self.meals[1]+1 if self.meals[0] == day else 1]
        for n in range(2):
            self.life.sprint[n] = max(self.life.sprint[n], self.now+MEAL_SPRINT)
        self.want_save = True
        self.step_closer(i)
        self.meal = dict(at=self.now, end=self.now+MEAL_TIME, sat=False,
                         here=[True, True], lines=self.bond_rng.sample(EATING, 2),
                         left=self.meals_left(), owner=owner)

    def tick_meal(self):
        meal = self.meal
        if not meal:
            return
        if not meal['sat']:
            if any(self.paths) and self.now-meal['at'] < 1:
                return
            meal.update(sat=True, end=self.now+MEAL_TIME, at=self.now)
            for seat in range(2):
                self.paths[seat].clear()
                self.players[seat].update(face=0, moving=False)
        for seat in range(2):
            # Walking away is always possible; the other finishes the bread.
            up = self.now-meal['at'] > .8 and self.axis[seat] and self.axis[seat][2] > self.now
            if up or not self.at_ease(seat) or self.players[seat].get('ride'):
                meal['here'][seat] = False
        if self.solo and not meal['here'][0]:
            meal['here'][1] = False
        for n, at in enumerate((1.2, 3.8)):
            if len(meal['lines']) == 2-n and self.now-meal['at'] > at:
                line, seat = meal['lines'].pop(0), n
                if meal['here'][seat]:
                    self.speak_up(seat, line)
        if self.now >= meal['end'] or not any(meal['here']):
            self.meal = None
            text = say('{name}的蜂蜜面包，两个人分着吃完了。两个人都跑得更快了，还剩 {n} 秒。',
                       name=self.players[meal['owner']].get('name') or '',
                       n=max(0, round(self.life.sprint[0]-self.now)))
            for seat in self.team(0):
                self.notice(seat, text)

    def bond_seated(self, i):
        return bool(self.meal and self.meal['sat'] and self.meal['here'][i]
                    or self.race_until or self.race and self.now < self.race['free'][i])

    # ---- Giving ----
    def room_for(self, i, item):
        """How many of this item trainer i can pass on now."""
        own = self.life.coins[i] if item == COINS else self.life.bags[i].get(item, 0)
        if item == COINS:
            return own
        if item == 'balls' and not all(self.ch4_shop_ok(n, item) for n in range(2)):
            return 0  # held balls come back later and would not fit any more
        return max(0, min(own, shop.limit_of(item)-self.life.bags[1-i].get(item, 0)))

    def give(self, i, ticket, item, qty):
        from activities.life import ITEMS
        self.choosing[i] = 0
        if type(ticket) is not int or ticket != self.bond_ticket[i]:
            return
        if type(item) is not str or item != COINS and item not in ITEMS or type(qty) is not int:
            return
        # The friend may still be reading about the previous gift, or choosing one too.
        busy = (self.fights, self.results, self.life.talk, self.life.lines, self.offline)
        if not self.bond_near() or any(row[n] for row in busy for n in range(2)):
            return self.notice(i, say('{name}走开了，这次没有送出去。', name=self.partner_name(i)))
        if qty < 1 or qty > (self.life.coins[i] if item == COINS else self.life.bags[i].get(item, 0)):
            return
        if qty > self.room_for(i, item):
            return self.notice(i, say('{name}的背包装不下这么多。', name=self.partner_name(i)))
        self.hand_over(i, item, qty)

    def hand_over(self, i, item, qty):
        """The one place where something changes hands: both sides in one step."""
        j = 1-i
        if not 1 <= qty <= self.room_for(i, item):
            return
        if item == COINS:
            self.life.coins[i] -= qty
            self.life.coins[j] += qty
            left = [self.life.coins[i], self.life.coins[j]]
            what = say('{n} 金币', n=qty)
        else:
            self.life.bags[i][item] -= qty
            self.life.bags[j][item] = self.life.bags[j].get(item, 0)+qty
            left = [self.life.bags[i][item], self.life.bags[j][item]]
            what = say('{item} ×{n}', item=shop.name_of(item), n=qty)
        self.bond_ticket[i] += 1
        self.changes[i] += 1
        self.want_save = True
        me, you = self.partner_name(j), self.partner_name(i)
        self.banter, self.speech = [], [None, None]
        self.bond_drop()
        self.bond_effect('gift', self.players[j]['pos'], j)
        self.tell(i, (
            ('AB'[i], self.bond_rng.choice(GIVES)),
            ('旁白', say('{me}把 {what} 送给了{you}。{me}还有 {left}，{you}现在有 {now}。', me=me,
                       you=you, what=what, left=left[0], now=left[1])),
            ('AB'[j], self.bond_rng.choice(THANKS))),
            say('{me}的礼物', me=me), cue='coin' if item == COINS else 'itemGet')

    # ---- Racing ----
    stopwatch = staticmethod(time.perf_counter)  # of the machine, not of the game

    def tick_race_plan(self):
        """Looks for a place to run, a little in each step: before the friend is asked, and once more if they
        walked on before the answer. The race begins when both agreed and a place is found."""
        asked = self.offer and self.offer['kind'] == 'race'
        if not asked and not self.race_until and not self.race_ask:
            self.race_plan = None
            return
        if self.race_ask and (self.offer or not (self.at_ease(0) and self.at_ease(1) and self.bond_near())):
            self.race_ask = None  # something came in between
            return
        if self.race_until and not (self.at_ease(0) and self.at_ease(1) and self.bond_near()):
            self.race_until = None  # something came in between
            return
        a, b = self.players
        key = a['region'], cell(a['pos']), cell(b['pos'])
        plan = self.race_plan
        if not plan or plan.key != key:
            plan = self.race_plan = RacePlan(key)
        if plan.found is None:
            plan.search = plan.search or self.race_search()
            until = self.stopwatch()+SLICE
            while plan.found is None:
                try:
                    next(plan.search)
                except StopIteration as end:
                    plan.found = end.value or False
                if self.stopwatch() >= until:
                    break
        if self.race_ask:
            by, until = self.race_ask
            if plan.found or plan.found is False or self.now >= until:
                self.race_ask = None
                if plan.found:
                    self.bond_offer(by, 'race')
                else:
                    self.notice(by, '这附近没有地方跑，换个宽敞点的地方吧。')
            return
        if not self.race_until:
            if plan.found is False:  # nobody has to agree to a race that cannot be
                self.notice(self.offer['by'], '这附近没有地方跑，换个宽敞点的地方吧。')
                self.bond_drop()
            return
        if plan.found is None and self.now < self.race_until:
            return
        self.race_until = None
        if plan.found:
            return self.start_race(*plan.found)
        for seat in self.team(0):
            self.notice(seat, '这附近没有地方跑，换个宽敞点的地方吧。')

    def race_search(self):
        """Returns (goal, starts, ways to them) of a race, or None: a place to run to, and for each trainer
        one on the starting line, both equally far from it, so that nobody wins by where they happened to
        stand. It yields before every way it has to find, so that it can be spread over several steps."""
        a, b = (p['pos'] for p in self.players)
        z = self.players[0]['region']
        walls = self.walls(0, z)
        x, y = cell([(a[0]+b[0])/2, (a[1]+b[1])/2])
        folk = self.people(z)
        near = [(x+u, y+v) for v in range(-2, 3) for u in range(-2, 3)
                if clear(center(x+u, y+v), z, walls) and not near_gate(z, x+u, y+v, 2)
                and not self.hides(center(x+u, y+v), z)
                and all(dist(center(x+u, y+v), q) > TILE for q in folk)]
        lines = [(tuple(center(*p)), tuple(center(*q))) for n, p in enumerate(near) for q in near[n+1:]
                 if max(abs(p[0]-q[0]), abs(p[1]-q[1])) <= 2]
        # The places closest to where the two stand come first.
        lines.sort(key=lambda line: min(max(dist(a, p), dist(b, q)) for p, q in (line, line[::-1])))
        goals = [center(x+u, y+v) for u, v in GOALS]
        goals = [q for q in goals if clear(q, z, walls) and not near_gate(z, *cell(q), 4)]
        # Side by side; a line across the corner only where nothing else is.
        level = [line for line in lines if line[0][0] == line[1][0] or line[0][1] == line[1][1]]
        return ((yield from self.race_course(level, goals, z))
                or (yield from self.race_course([q for q in lines if q not in level], goals, z)))

    def race_course(self, lines, goals, z):
        """The first of these goals that is equally far from both ends of one of these lines, and at
        least as far as a race should go; else the farthest."""
        best, placed, walls = None, {}, self.walls(0, z)
        for goal in goals:
            far = {}  # by place: how far to this goal, 0 without a way or when enough are measured
            for line in lines:
                for q in line:
                    if q not in far:
                        way = None
                        if len(far) < MEASURED:
                            yield
                            way = route(q, goal, z, blocked=walls)
                        far[q] = length(q, way) if way else 0
                p, q = (far[q] for q in line)
                if not p or not q or max(p, q) > 24*TILE or abs(p-q) > UNFAIR or best and min(p, q) <= best[0]:
                    continue
                if line not in placed:
                    placed[line] = yield from self.race_line(line, z)
                if placed[line]:
                    best = min(p, q), (goal, *placed[line])
                    break
            if best and best[0] >= 12*TILE-UNFAIR:
                break
        return best and best[1]

    def race_line(self, places, z):
        """(starts by seat, ways there) for these two places of a starting line, or None: everybody takes
        the one that spares the longer walk."""
        best = None
        for starts in (places, places[::-1]):
            ways = []
            for n, (p, q) in enumerate(zip(self.players, starts)):
                yield
                # Beyond LINE_UP no way is of use.
                near = dist(p['pos'], q) <= LINE_UP
                ways.append([q] if dist(p['pos'], q) <= 1 else near and route(p['pos'], q, z, blocked=self.walls(n, z)))
            far = max(length(p['pos'], way) if way else 9e9 for p, way in zip(self.players, ways))
            if far <= LINE_UP and (best is None or far < best[0]):
                best = far, starts, ways
        return best and best[1:]

    def start_race(self, goal, starts, ways):
        for seat in range(2):
            self.stop(seat)
        walk = max(length(p['pos'], way) for p, way in zip(self.players, ways))/WALK
        at, go = self.now, self.now+walk+READY
        self.race = dict(z=self.players[0]['region'], goal=list(goal), starts=[list(q) for q in starts],
                         ways=[(list(p['pos']), way) for p, way in zip(self.players, ways)], at=at, go=go, early=[],
                         free=[go, go+(self.bond_rng.uniform(*HER_START) if self.solo else 0)], off=False)
        # Nothing covers the count and the rule, which the picture shows (web/world/bond.js).
        self.banter, self.speech = [], [None, None]

    def line_up(self, race):
        """They walk to the starting line and look at the goal."""
        for p, (start, way), spot in zip(self.players, race['ways'], race['starts']):
            at, left = start, (self.now-race['at'])*WALK
            for q in reversed(way):
                gap = dist(at, q)
                if left < gap:
                    p.update(pos=[u+(v-u)*left/gap for u, v in zip(at, q)], moving=True,
                             face=direction(q[0]-at[0], q[1]-at[1]))
                    break
                at, left = q, left-gap
            else:
                p.update(pos=list(spot), moving=False,
                         face=direction(race['goal'][0]-spot[0], race['goal'][1]-spot[1]))

    def race_off(self, race):
        """The word is given. Who was already pushing gets away late."""
        race['off'] = True
        for n in range(2):
            if self.solo and n:
                continue
            if self.axis[n] and self.axis[n][2] > self.now or self.paths[n]:
                race['free'][n] = race['go']+FALSE_START
                race['early'].append(n)

    def racing(self):
        """Whether they run a race now: both equally fast, whatever they wear or have eaten."""
        return bool(self.race and self.now >= self.race['go'])

    def past_the_flag(self, pos, race=None):
        """Whether somebody ran by close to the flag: across the line through it that lies crosswise to the way."""
        race = race or self.race
        (gx, gy), (sx, sy) = race['goal'], (sum(q[k] for q in race['starts'])/2 for k in (0, 1))
        far = hypot(gx-sx, gy-sy) or 1
        along, aside = ((pos[0]-gx)*(gx-sx)+(pos[1]-gy)*(gy-sy))/far, ((pos[0]-gx)*(gy-sy)-(pos[1]-gy)*(gx-sx))/far
        return 0 <= along <= PASSED and abs(aside) <= PASSED

    def tick_race(self):
        race = self.race
        if not race:
            return
        a, b = self.players
        if any(self.fights) or any(p['region'] != race['z'] for p in (a, b)) or any(self.offline):
            self.race = None
            for seat in range(2):
                self.notice(seat, '赛跑先停在这儿，这次不算。')
            return
        if self.now < race['go']:
            return self.line_up(race)
        if not race['off']:
            self.line_up(race)
            self.race_off(race)
        if race['early'] and self.now >= race['go']+SHOUT:
            for n in race['early']:
                self.speak_up(n, self.bond_rng.choice(RACE_EARLY))
            race['early'] = []
        if self.solo and self.now >= race['free'][1] and not self.paths[1]:
            from field.placing import way_to  # which imports the hooks of this file
            z, walls = race['z'], self.walls(1, race['z'])
            # Beside the flag when somebody stands there: that counts for both of them.
            ends = [race['goal'], *(center(*q) for q in neighbours(*cell(race['goal'])))]
            end = min((q for q in ends if clear(q, z, walls)), key=lambda q: (dist(q, race['goal']), dist(q, b['pos'])),
                      default=None)
            self.paths[1] = way_to(b['pos'], end, z, walls) if end else []
        there = [i for i, p in enumerate((a, b)) if dist(p['pos'], race['goal']) <= FINISH or self.past_the_flag(p['pos'])]
        late = self.now-race['go'] > RACE_TIME
        if not there and not late:
            return
        self.race = None
        if not there:
            for seat in range(2):
                self.notice(seat, '赛跑结束：时间到了，谁也没跑到终点。平手！')
            return self.speak_up(self.bond_rng.randrange(2), self.bond_rng.choice(RACE_DRAW))
        left = [0 if self.past_the_flag(p['pos'], race) else dist(p['pos'], race['goal']) for p in (a, b)]
        if len(there) == 2 and abs(left[0]-left[1]) < 1:
            for seat in range(2):
                self.notice(seat, '赛跑结束：两个人一起冲过终点，平手！')
            return self.speak_up(self.bond_rng.randrange(2), self.bond_rng.choice(RACE_TIE))
        won = min(there, key=lambda i: left[i])
        self.bond_effect('race', race['goal'], won)
        # The words over the head of the winner may be far out of the picture of the other one.
        gap = ceil(dist(self.players[1-won]['pos'], race['goal'])/TILE)
        for seat in range(2):
            self.notice(seat, say('赛跑结束：{name}先到终点，领先 {n} 步！', name=self.partner_name(1-won), n=gap))
        self.speak_up(won, self.bond_rng.choice(RACE_WON))
        self.banter = [(1-won, self.bond_rng.choice(RACE_LOST))]
        self.banter_next = self.now+1.6

    # ---- The companion of a solo player ----
    def tick_companion_bond(self):
        if self.answer_at and self.now >= self.answer_at[0]:
            due, self.answer_at = self.answer_at[1], None
            if self.offer and self.offer['id'] == due:
                self.bond_accept(1)
        if (self.offer or self.banter or any(self.speech) or self.now < self.treat[1]
            or self.now-self.calm < CALM or not self.together(0) or self.bond_hush()
            or self.bond_scene()):
            return
        self.treat[1] = self.now+20
        mine, hers = self.life.bags
        day = shop.day(self.life, self.now)
        balls = sum(mine.get(k, 0) for k in shop.BALL_KINDS)
        if self.treat[0] != day and balls <= 2 and hers.get('balls', 0) >= 4:
            qty = min(3, self.room_for(1, 'balls'))
            if qty:
                self.treat[0] = day
                return self.bond_offer(1, 'gift', item='balls', qty=qty)
        if 'won' in self.happened and self.now-self.happened['won'][0] < 30:
            self.happened.pop('won')
            return self.bond_offer(1, 'five')
        if (self.treat[0] != day and self.bread_from(1) == 1 and self.meals_left() > 0
            and self.life.sprint[0] <= self.now):
            self.treat[0] = day
            return self.bond_offer(1, 'eat')

    # ---- Every step ----
    def tick_bond(self):
        for i in range(2):
            if self.speech[i] and self.now >= self.speech[i][2]:
                self.speech[i] = None
        if self.now >= self.bond_look:
            self.bond_look = self.now+.25
            self.bond_watch()
        offer = self.offer
        if offer and (self.now >= offer['until'] or self.bond_scene() or not self.bond_near() or not self.at_ease(0)
                      or not self.at_ease(1)):
            self.bond_drop()
        if self.solo:
            self.tick_companion_bond()
        self.tick_banter()
        self.tick_five()
        self.tick_meal()
        self.tick_race_plan()
        self.tick_race()
        if self.bond_fx and self.now-self.bond_fx['at'] > 2:
            self.bond_fx = None
        return bool(self.five or self.race or self.race_until)

    def bond_view(self, i, z):
        """Entry 'bond' of the trip part of the view."""
        here = [p['region'] == z for p in self.players]
        out = dict(say=[s and here[n] and [s[0], s[1], s[3]] or None
                        for n, s in enumerate(self.speech)])
        if not (self.solo and i) and self.bond_idle() and not self.bond_scene():
            from activities.life import ITEMS
            out.update(near=True, ticket=self.bond_ticket[i],
                       meals=self.meals_left(), bread=self.bread_from(i) is not None,
                       room={k: self.room_for(i, k) for k in (COINS, *ITEMS)
                             if k == COINS or self.life.bags[i].get(k, 0)},
                       theirs={k: self.life.bags[1-i].get(k, 0) for k in ITEMS
                               if self.life.bags[i].get(k, 0)})
        if self.offer:
            o = self.offer
            out['offer'] = dict(id=o['id'], by=o['by'], kind=o['kind'],
                                left=round(o['until']-self.now, 1))
            if o['kind'] == 'gift':
                out['offer'].update(item=o['item'], qty=o['qty'])
        if any(t > self.now for t in self.choosing):
            out['choosing'] = [t > self.now for t in self.choosing]
        meal = self.meal
        if meal and meal['sat'] and all(here):
            out['eat'] = [[*(round(v, 1) for v in self.players[n]['pos'])]
                          if meal['here'][n] else None for n in range(2)]
            out['eaten'] = round(self.now-meal['at'], 2)
        if self.race and self.race['z'] == z:
            out['race'] = [*self.race['goal'], round(self.race['go']-self.now, 2), *self.race['starts']]
        fx = self.bond_fx
        if fx and fx['region'] == z:
            out['fx'] = [fx['kind'], fx['id'], *fx['pos'], fx['seat'],
                         round(self.now-fx['at'], 2)]
        return dict(bond=out)

    # ---- Saves ----
    def save_bond(self):
        return dict(said={k: round(t, 1) for k, t in self.said.items() if self.now-t < AGAIN},
                    meals=self.meals, treat=self.treat[0],
                    news=[[*row[:3], round(row[3], 1)] for row in self.mate_news],
                    newsNext=round(self.news_next, 1), newsTold=self.news_told)

    def load_bond(self, data):
        """A damaged entry only means that lines may repeat. The meals count as eaten then."""
        data = data if isinstance(data, dict) else {}
        said = data.get('said')
        self.said = {k: t for k, t in (said.items() if isinstance(said, dict) else ())
                     if k in EXCHANGES and type(t) in (int, float)}
        meals, treat = data.get('meals'), data.get('treat')
        if isinstance(meals, list) and len(meals) == 2 and all(type(n) is int for n in meals):
            self.meals = meals
        elif meals is not None:
            self.meals = [shop.day(self.life, self.now), MEALS]
        self.treat = [treat if type(treat) is int else -1, self.now+30]
        news = data.get('news')
        self.mate_news = [row for row in (news if isinstance(news, list) else [])
                          if isinstance(row, list) and len(row) == 4 and row[0] in ('caught', 'grew')
                          and all(isinstance(key, str) and key in FORMS for key in row[1:3])
                          and type(row[3]) in (int, float)][-NEWS_KEPT:]
        after, told = data.get('newsNext'), data.get('newsTold')
        self.news_next = min(after, self.now+NEWS_GAP[1]) if type(after) in (int, float) else 0
        if isinstance(told, list) and len(told) == 2 and all(type(n) is int and n >= 0 for n in told):
            self.news_told = list(told)
        self.saw = None
        self.banter_from = self.now+40


def length(start, way):
    """Pixels along a path as walking keeps it: the next step is the last entry."""
    total, at = 0, start
    for spot in reversed(way):
        total += dist(at, spot)
        at = spot
    return total


def start(f):
    # Its own random numbers, so that nothing else in the world changes.
    f.bond_rng = Random(f.rng.getstate()[1][0])
    f.init_bond()


def crossed(f, i, origin, z):
    """Give people a moment to look around on a new map."""
    f.banter_from = max(f.banter_from, f.now+SETTLE)
    f.bond_drop()


EPISODE = Episode(
    'bond',
    rules=Bond,
    start=start,
    tick=lambda f, dt: f.tick_bond(),
    act=lambda f, i, action, value: f.bond_act(i, action, value),
    seated=lambda f, i: f.bond_seated(i),
    hush=lambda f, i: bool(f.five or f.race or f.race_until or f.meal and f.meal['here'][i]),
    crossed=crossed,
    view=lambda f, i, z: f.bond_view(i, z),
    save_key='bond',
    save=lambda f: f.save_bond(),
    load=lambda f, value: f.load_bond(value))
