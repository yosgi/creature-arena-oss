"""Snorlax sleeps on the road from the windmill meadow to the ranch. The two can push it (in vain),
fight it, wake it with the bamboo flute or lure it away with honey bread. Each way is a scene of its
own and ends with Snorlax sleeping somewhere else; then Xiaosui's flour rolls on to the ranch.

Every scene carries a server time and the browser draws by the same clock
(web/maps/windmill_meadow_story.js), so both trainers see the same moment. The words are in
meadow_data.py, the other people of the meadow in meadow_folk.py.
"""
from math import atan2, dist, pi

from field.dialogue import ALONE, JOINT
from stories.episode import Episode
from stories.meadow_data import (ASIDE, AWAKE, AWAY, BACK, BODY, CART_CELLS, CART_SPEED, CART_WAY, CROWD,
                                 CROWD_TIME, MEETS, PAGE_TIME, ENTRANCE, FLUTE, FLUTE_HEARD, FLUTE_TRY, FRONT, HANDS, HAND_AT, HAND_GAP, HAND_VERBS,
                                 HAND_WAIT, LEFT_ALONE, LEFT_AT_ONCE, LOST, LOST_ALONE, MEADOW, MIDDLE, MILL, NAPS, NAP_BODY,
                                 NAP_HEAD, PAW_CHEEK, PAW_REACH, RANCH, REACT, ROAD, SETTLED, SHUT, SHUT_CELLS,
                                 SHOW, SIDE, SNACK, SNACK_ALONE, SNACK_ENDS, SNACK_UP, STEPS, STEP_ASIDE, TOOTS, WAITS, WAITS_AFTER, WALK_SPEED,
                                 painted, swapped)
from stories.meadow_flour import CART_PAUSE, DUE, FLOUR, PINES_TOLD, MeadowFlour, SLEEPS, SLEEPS_HER, TROUBLE, beside_gate
from stories.meadow_folk import CARDS as FOLK_CARDS
from stories.meadow_folk import FOLK, FOLK_TOLD, PU, MeadowFolk
from stories.meadow_folk import register as register_folk
from stories.meadow_lullaby import EGGS, SING, MeadowLullaby
from stories.meadow_play import MeadowPlay
from stories.meadow_words import CART_SPOT, FED, MeadowWords
from stories.ranch import FRAUD
from world.places import SPOTS
from world.regions import MAPS, REGION_IDS, TILE, cell, center, route
from world.sky import RAIN

# Bread or flute, when the team has both, is for both to decide.
JOINT['road'] = ('snack', 'help')
ALONE.add('road')
# Actions beside Snorlax that are not places of their own: push, help to wake it, jump on its belly.
PUSH, HAND, BELLY, PAW = 'mead_push', 'mead_hand', 'mead_belly', 'mead_paw'
WALKED_TO = {PUSH, BELLY, SING}  # the journal offers these from anywhere on the meadow
IN_SIGHT = ('fight', 'flute')  # then it lies down before them, and is in the picture while they read about it
BEGUN = .5  # seconds in which a scene has only just begun, see hold_scenes
TASTER_BACK = 30  # seconds until the Snorlax for the kitchen is there again
OUT_OF_SIGHT = 460  # pixels, beyond the edge of the picture
ROAD_AWAKE = NAPS['fight']  # beside the mouth of the lane


def register(places):
    places.spot('road', MEADOW, *ROAD, '挡路的卡比兽', 'boss', 'snorlax', 5, terrain='grass',
                ally='teddiursa', power=1.4)
    places.spot('flute', MEADOW, 33, 19, '蒲爷爷的笛子')
    places.spot(CART_SPOT, RANCH, *beside_gate(), '面粉车', 'story', verb='看看')
    places.STEPS['road'] = ['flute']
    places.DETAIL['road'] = '它把整条路都睡满了。'
    places.CLUES['flute'] = FLUTE[0][1]
    places.VERBS['flute'] = '捡起来吹吹看'
    register_folk(places)


class MeadowRoad(MeadowPlay, MeadowFlour, MeadowFolk, MeadowLullaby, MeadowWords):
    """Mixed into Field."""

    def init_road(self):
        # While Snorlax is being woken and gets up: dict(method, phase, at, start, seats, n, last).
        # phase: 'wait' for the closed result of the battle, 'hands' while the two do their part,
        # 'show' until it leaves, 'leave' until it is out of the lane.
        self.road_move = None
        self.mead_walk = None  # its way to the new place: dict(at, path, long)
        self.mead_crowd = None  # who stands and watches it wake up: dict(seats, at), see road_gather
        self.mead_wild_day = None  # the day whose wild partners have made room for it
        self.mead_taster_at = 0  # when the Snorlax the kitchen asks for may come (back)
        self.mead_shove = [None, None]  # when this trainer began to push
        self.mead_paw, self.mead_hellos = None, 0  # who says hello to it: dict(seat, at), and how often somebody did
        self.mead_react = None  # what the push did: dict(kind, at, seats)
        self.mead_pat = None  # a pat on the head: dict(seats still to come, at, said)
        self.mead_slide = [None, None]  # being thrown back: (at, from, to)
        self.mead_pushes = [0, 0]  # alone, together
        self.mead_go = [None, None]  # led to a place in a scene: dict(path, face, push)
        self.mead_hop = [None, None]  # on its belly: (at, from, to)
        self.mead_cart = None  # when the cart started
        self.mead_open = -99  # when the lane opened
        self.mead_result = []  # who still has to hear what the three say about it
        self.mead_watched = None  # seats that saw it leave the lane; None: nobody knows
        self.mead_there = None  # seats that stood there then, also with a page open; None: nobody knows
        self.mead_seen = -99  # when Snorlax was last on its way close by
        self.mead_notices = [None, None]  # text and sound, kept back by hold_notice
        self.mead_late = False  # the cart could not leave on the evening the lane opened
        self.mead_linger = False  # somebody still looks at the cart at the ranch
        self.mead_way_seen = None  # Xiaosui's way that was checked last (keep_clear)
        self.mead_beside = None  # where Xiaosui stands while somebody talks to her (road_pace)
        self.mead_says = []  # [who, from when, words over the head]
        self.mead_fx = []  # [number, kind, time, seat or key]
        self.mead_serial = 0
        self.init_words()
        self.mead_clock = self.now if hasattr(self, 'now') else 0
        self.init_folk()
        self.init_lullaby()

    # ---- Little things on the map ----
    def mead_say(self, who, words, after=0):
        """A bubble over a head: 'A', 'B', 'xiaosui', 'snorlax' or the key of a place."""
        self.mead_says.append([who, round(self.now+after, 2), words])

    def mead_effect(self, kind, seat=0, who='', after=0):
        self.mead_serial += 1
        self.mead_fx = self.mead_fx[-11:]+[[self.mead_serial, kind, round(self.now+after, 2), seat, who]]

    def mead_here(self):
        return [i for i in ([0] if self.solo else [0, 1])
                if self.players[i]['region'] == MEADOW and not self.offline[i]]

    # ---- The closed lane ----
    def road_ready(self):
        """Whether the road to the ranch is free."""
        return 'road' in self.flags and self.road_move is None

    def road_blocked(self, source, dest):
        return (self.tide_story['active'] and {source, dest} == {MEADOW, RANCH}
                and not self.road_ready())

    def road_walls(self, z):
        if not self.tide_story['active'] or z not in (MEADOW, RANCH):
            return ()
        if z == RANCH:
            x, y = beside_gate()
            return [(x-1, y), (x, y), (x+1, y)] if self.cart_today() else ()
        shut = [c for way in self.shut_roads() for c in SHUT_CELLS.get(way, ())]
        if not self.road_ready():
            return shut + BODY + CART_CELLS*(FLOUR not in self.flags)
        return shut + (self.nap_cells() if self.road_lies() else []) + CART_CELLS*self.cart_waits()

    def shut_roads(self):
        """The ways out that the story has not opened yet. Each says why (SHUT)."""
        if not self.tide_story['active']:
            return []
        open_ = self.story_regions()
        return [way for way, (to, *_) in SHUT.items() if to not in open_ and to not in self.roadworks]

    def road_lies(self):
        """Whether it has arrived where it sleeps now, and is not away with the team."""
        return self.road_ready() and not self.mead_walk and not self.shared_story_claimed('road')

    def nap_cells(self):
        x, y = NAPS[self.road_way()]
        return [(x+dx, y+dy) for dx, dy in NAP_BODY+NAP_HEAD*(self.road_way() in AWAKE)]

    def road_way(self):
        """How Snorlax was woken; old saves do not know."""
        way = self.flags.get('road_method')
        return way if way in NAPS else 'fight'

    # ---- Waking it ----
    def start_road_move(self, method, seats=(), phase='hands'):
        if self.road_move is None:
            self.stop_pushing()
            self.flags[DUE] = '1'
            self.road_move = dict(method=method, phase=phase, at=self.now, start=self.now, seats=[],
                                  n=0, last=[-9, -9])
        move = self.road_move
        move['seats'] += [i for i in seats if i not in move['seats']]
        if phase != 'wait':
            self.road_gather()
        return move

    def close_road_result(self, i):
        """The result of the battle was closed: now Snorlax gets up."""
        move = self.road_move
        if move is None:
            return self.tide_open(i, 'meadow_result')
        if i not in move['seats']:
            move['seats'].append(i)
        if move['phase'] == 'wait' and not any(self.results[j] for j in self.mead_here()):
            self.road_show()  # the friend from the same battle sees it from the beginning, too

    def road_show(self):
        move = self.road_move
        move.update(phase='show', at=self.now)
        self.mead_effect('show')
        self.road_gather()

    def road_gather(self):
        """Whoever is near when it is woken belongs to the scene: they stand and watch in one picture until it
        lies down or is far away."""
        if self.mead_crowd:
            return
        self.mead_crowd = dict(at=self.now, seats=[], read=0, tick=self.now)
        for i in [0, 1] if self.solo else self.mead_here():
            if self.road_free(i) and dist(self.players[i]['pos'], center(*HAND_AT['bread'])) < CROWD:
                self.join_crowd(i)

    def join_crowd(self, i):
        self.mead_crowd['seats'].append(i)
        if self.road_move and i not in self.road_move['seats'] and not (self.solo and i):
            self.road_move['seats'].append(i)
        if not self.mead_egg():
            page = self.panel[i]
            self.stop(i)
            self.panel[i] = page  # nobody loses a page they are reading
        self.changes[i] += 1

    def in_crowd(self, i):
        return bool(self.mead_crowd and i in self.mead_crowd['seats'])

    def crowd_watches(self):
        """Whether the scene still goes on: they stand until then. Once the road is open only the picture that two
        of them share still follows it; one alone would look at an empty meadow, except where it lies down close by."""
        return bool(self.mead_crowd and (self.road_move or any(not self.panel[i] for i in self.mead_result) and (
            self.road_way() in ASIDE or not self.solo and len(self.mead_crowd['seats']) == 2)))

    def tick_crowd(self):
        """The scene is over once it has happened and somebody has read what is said about it, or when it has
        taken too long, whatever the reason."""
        crowd = self.mead_crowd
        if not crowd:
            return
        gone, crowd['tick'] = self.now-crowd['tick'], self.now
        if self.hands_wait(crowd['seats']):  # the time somebody reads is no part of the scene
            crowd['at'] += gone
            crowd['read'] += gone
        seats = crowd['seats'] = [i for i in crowd['seats'] if self.road_free(i) and not self.offline[i]]
        reads = all((self.panel[i] or [''])[0] == 'meadow_result' for i in seats)
        if not seats or self.now-crowd['at'] > CROWD_TIME or not (self.crowd_watches() or reads):
            self.mead_crowd = None
        elif len(seats) == 1 and self.road_move and self.now-crowd['at'] < CROWD_TIME-1:
            # A friend who comes so near that the two halves become one picture watches the rest as well; not when
            # it is leaving for somewhere else already, for their half would get there too late.
            i, (x, y) = 1-seats[0], self.players[seats[0]]['pos']
            u, v = self.players[i]['pos']
            leaves, places = self.road_move['phase'] == 'leave', ASIDE.get(self.road_move['method'])
            if (i in self.mead_here() and self.road_free(i) and abs(u-x) < MEETS[0] and abs(v-y) < MEETS[1]
                    and (places or not leaves)):
                self.join_crowd(i)
                if leaves:  # else take_places does it
                    self.scene_walk(i, center(*places[i]), 6, far=3*CROWD)

    def take_places(self):
        """Two places in the front row, south of Snorlax's way out; and whoever stands where it wants
        to lie down makes room before it comes. Asked again and again: a trainer whose connection
        was gone for a moment would otherwise stay in its way."""
        if self.egg_scene and self.egg_scene['home'] is None:
            return  # the song goes on, and nobody walks through it
        move = self.road_move
        last = self.now-move['at'] >= SHOW[move['method']]-STEP_ASIDE
        places = ASIDE.get(move['method'], BACK) if last else FRONT
        if move.get('places') == places and self.now-move['led'] < 1:
            return
        move.update(places=places, led=self.now)
        for i in [0, 1] if self.solo else self.mead_here():
            if ((i in move['seats'] or self.solo) and self.road_watching(i) and not self.mead_go[i]
                    and dist(self.players[i]['pos'], center(*places[i])) > 2):
                self.scene_walk(i, center(*places[i]), 6, far=3*CROWD)

    def road_free(self, i):
        """On the meadow, with free hands."""
        p = self.players[i]
        return p['region'] == MEADOW and not p.get('ride') and not self.fights[i] and not self.results[i]

    def road_watching(self, i):
        """In front of the lane, or watching from the beginning."""
        return self.road_free(i) and (
            self.in_crowd(i) or dist(self.players[i]['pos'], center(*HAND_AT['bread'])) < 7*24)

    def road_holds(self, i):
        return bool(self.mead_shove[i] or self.mead_slide[i] or self.mead_hop[i] or self.mead_go[i]
                    or self.mead_pat and i in self.mead_pat['seats']
                    or self.in_crowd(i) and self.crowd_watches() and (self.road_move or {}).get('phase') != 'hands'
                    and not self.panel[i] and not self.mead_egg())

    def road_attends(self, i):
        """What this trainer looks at here, so that their partner keeps out of the way of it."""
        if self.players[i]['region'] != MEADOW:
            return None
        if self.mead_paw and self.mead_paw['seat'] == i:
            x, y = self.paw_place()
            return [x-40, y-16]  # its face
        if self.rest[i] and self.rest[i]['id'] == 'mead_nest':
            return center(54, 15)  # where the two lie: their partners wait at the rim
        at = center(*MIDDLE) if self.mead_shove[i] else self.mead_waking() or self.cart_point()
        return at if at and dist(at, self.players[i]['pos']) < 7*TILE else None

    def road_busy(self, i):
        """No wild partner attacks and no invitation comes while Snorlax is being woken."""
        return (self.road_holds(i) or bool(self.dozing(i))
                or self.road_move is not None and self.road_watching(i))

    def road_hand(self, i):
        """One press: a note, a clap, the bread a little nearer."""
        move = self.road_move
        if not move or move['phase'] != 'hands' or self.now-move['last'][i] < HAND_GAP:
            return
        move['last'][i] = self.now
        move['n'] += 1
        move['at'] = self.now
        self.players[i]['face'] = 6
        lead = not move['seats'] or i == move['seats'][0]
        self.mead_effect('hand' if lead else 'help', i, move['method'])
        if move['n'] >= HANDS:
            self.road_show()

    def hands_wait(self, seats):
        """Whether bread or flute wait for somebody who reads; not for ever, for the friend stands there."""
        return bool(self.road_move and self.road_move['phase'] == 'hands' and any(self.panel[i] for i in seats)
                    and (self.mead_crowd or {}).get('read', 0) < PAGE_TIME)

    def tick_hands(self):
        move = self.road_move
        near = [i for i in self.mead_here() if self.road_watching(i)]
        if not near:
            # It waits for whoever began to come back and see it, and lets them know; not for ever.
            gone = self.now-move.setdefault('away', self.now)
            if not self.mead_here() or gone > AWAY:
                move.update(alone=True, waited=gone > WAITS_AFTER)
                return self.road_leave()
            move['at'] = self.now
            if gone > WAITS_AFTER and not move.get('told') and move['method'] in WAITS:
                move['told'] = True
                for i in self.mead_here():
                    self.notice(i, WAITS[move['method']])
            return
        move.pop('away', None)
        if not move['seats'] or move['seats'][0] not in near:
            # Whoever held the bread or the flute has left: the friend takes it over.
            move['seats'] = near+[i for i in move['seats'] if i not in near]
            for i in near:
                self.changes[i] += 1
        lead = move['seats'][0]
        # Alone, the companion does the other half right after.
        if self.solo and .75 < self.now-move['last'][0] < 2 and move['last'][1] < move['last'][0]:
            return self.road_hand(1)
        if self.now-move['at'] > HAND_WAIT[move['n'] > 1] and not self.hands_wait(near):
            self.road_hand(lead)

    def road_leave(self):
        """Snorlax walks out of the lane and to its new place."""
        move = self.road_move
        move.update(phase='leave', at=self.now)
        goal = NAPS[move['method']]
        path = route(center(*MIDDLE), center(*goal), MEADOW, travel=True) or [center(*goal)]
        path = [center(*MIDDLE)]+[list(q) for q in reversed(path)]
        self.mead_walk = dict(at=self.now, path=path, long=sum(dist(a, b) for a, b in zip(path, path[1:])))
        if not self.mead_here():
            self.mead_walk = None
            self.road_opened()

    def mead_walk_point(self):
        """Position and facing on its way, or None once it lies down."""
        walk = self.mead_walk
        left = (self.now-walk['at'])*WALK_SPEED
        for a, b in zip(walk['path'], walk['path'][1:]):
            far = dist(a, b)
            if far and left <= far:
                return ([a[0]+(b[0]-a[0])*left/far, a[1]+(b[1]-a[1])*left/far],
                        round(atan2(a[0]-b[0], b[1]-a[1])*4/pi) % 8)
            left -= far
        return None

    def out_of_lane(self, x, y):
        """Whether its picture no longer covers the lane, whichever way it went."""
        return x < center(ENTRANCE, 0)[0]-20 or abs(y-center(0, ROAD[1])[1]) > 58

    def road_opened(self):
        move, self.road_move, self.mead_open = self.road_move, None, self.now
        self.want_save = True
        for i in [0, 1]:
            self.changes[i] += 1
        # What the three say about it is for those who watched and still stand there.
        self.mead_result = [i for i in move['seats'] if self.road_watching(i)]
        self.mead_there = tuple(self.mead_result)
        for i in self.tide_seats() if move.get('alone') else ():
            if not self.road_watching(i):
                self.notice(i, LEFT_ALONE if move['waited'] else LEFT_AT_ONCE)  # nobody saw it go
        # Who was reading something else meanwhile cannot say how it went.
        self.mead_watched = [i for i in self.mead_result if not self.reads_own(i) or self.solo]
        self.tick_result()

    def tick_result(self):
        self.mead_result = [i for i in self.mead_result if self.road_watching(i)]
        if any(map(self.snorlax_passes, self.mead_result)):
            self.mead_seen = self.now  # a page would cover it: first everybody looks
        for i in self.mead_result[:]:
            if not self.panel[i] and self.now >= self.mead_seen+SETTLED:  # nobody loses a page they are reading
                self.mead_result.remove(i)
                self.tide_open(i, 'meadow_result')
                # Everybody it concerns gets a page of their own; the others do not listen in.
                if self.panel[i]:
                    self.offered[i] = self.passed[1-i] = self.panel[i][1]

    def road_journal(self):
        """The open road is news for both, wherever the other one is."""
        for seat in self.tide_seats():
            self.record(seat, self.flags['road'])
            # A thought about a lost battle that nobody has read yet: now it is no longer true.
            self.words[seat] = [w for w in self.words[seat] if w[1] not in LOST]

    def hold_notice(self, i):
        """The note about a new page in the journal would cover Snorlax's face, above all on a phone.
        It comes when Snorlax has gone past."""
        note = self.notices[i]
        if self.mead_notices[i] and not self.snorlax_passes(i):
            self.mead_notices[i], held = None, self.mead_notices[i]
            self.notice(i, *held)
        elif note and len(note) == 3 and note[2] == 'pageTurn' and self.snorlax_passes(i):
            self.mead_notices[i], self.notices[i] = note[1:], None

    def snorlax_passes(self, i):
        at = self.mead_walk and self.mead_walk_point()
        # Where it lies down close by they see that as well.
        return bool(self.road_move and self.road_watching(i) or at and self.players[i]['region'] == MEADOW
                    and (dist(at[0], self.players[i]['pos']) < 9*24
                         or self.in_crowd(i) and self.road_way() in IN_SIGHT))

    def tick_road_move(self):
        move = self.road_move
        if move is not None:
            if move['phase'] == 'wait':
                if self.now-move['at'] >= 10:
                    self.road_show()
            elif move['phase'] == 'hands':
                self.tick_hands()
            elif move['phase'] == 'show':
                self.take_places()
                if self.now-move['at'] >= SHOW[move['method']]:
                    self.road_leave()
            elif not self.mead_walk or not (at := self.mead_walk_point()) or self.out_of_lane(*at[0]):
                self.road_opened()
        if self.mead_walk and self.road_move is None and (
                not self.mead_walk_point() or not self.mead_here()):
            self.mead_walk = None
            self.mead_effect('flop')
            self.mead_make_room()
        self.tick_result()
        self.tick_crowd()
        self.tick_cart()

    # ---- What can be done here ----
    def road_actions(self, i, z):
        out = []
        if z != MEADOW or not self.tide_story['active'] or self.in_crowd(i) and self.road_holds(i):
            return out
        def offer(key, x, y, name, verb, reach, **more):
            out.append(dict(id=key, z=z, x=x, y=y, name=name, kind='story', form='', level=0, verb=verb,
                            reach=reach, quiet=True, mead=key, **more))
        if self.hand_free(i) and self.at_paw(i) and not self.mead_hop[i]:  # in the air the hint would lie on them
            # Also while it answers: whoever presses once more must not start a battle with it.
            x, y = self.paw_place()
            offer(PAW, (x-TILE/2)/TILE, (y-TILE/2)/TILE, '卡比兽的手', '打个招呼', PAW_REACH+PAW_CHEEK*self.road_napping()+4, first=True)
        if self.road_holds(i):
            return out
        for way in self.shut_roads():
            _, x, y, name, _ = SHUT[way]
            if dist(self.players[i]['pos'], center(x, y)) < 5*TILE:
                offer(way, x, y, name, '看看', 56)
        move = self.road_move
        if self.road_asleep():
            if self.mead_pat:
                pass  # a paw is on its way to somebody's head
            elif self.can_lull(i) or self.lullaby_on():
                pass  # the button of the lane says "sing"; pushing would hide it
            elif self.pushing(1-i) and not self.solo:
                # The friend is pushing: this counts more than the talk next to it.
                if self.beside_lane(i):
                    offer(PUSH, ENTRANCE, cell(self.players[i]['pos'])[1], '卡比兽', '一起推', 110)
            else:
                offer(PUSH, *SIDE, '卡比兽', '推推看', 38)
        elif move and move['phase'] == 'hands' and move['method'] in HAND_VERBS:
            lead = not move['seats'] or i == move['seats'][0]
            offer(HAND, *HAND_AT[move['method']], '卡比兽', HAND_VERBS[move['method']][not lead], 110)
        elif self.road_napping():
            x, y = NAPS[self.road_way()]
            # From every side: the button belongs to the part of it that is nearest.
            u, v = cell(self.players[i]['pos'])
            offer(BELLY, min(max(u, x-1), x+3), min(max(v, y-2), y), '软软的肚子', '跳上去',
                  54 if v < y else 44)
            if self.can_sing(i):
                offer(SING, x-2, y, '摇篮曲', '唱首歌', 46)
        return out

    def hand_free(self, i):
        """Whether it sleeps with a hand on its belly that somebody could take."""
        if self.road_asleep():
            return not (self.mead_pat or self.can_lull(i) or self.lullaby_on() or any(map(self.pushing, (0, 1))))
        return self.road_napping()

    def road_act(self, i, action, value):
        """The buttons above. Whoever sees one stands close enough; from the journal the trainer walks
        there first."""
        if self.dozing(i) and not self.panel[i]:
            return True  # fast asleep
        if self.in_crowd(i) and (
                action in ('axis', 'move', 'approach') and (self.panel[i] or self.crowd_watches())
                or not self.panel[i] and self.crowd_watches() and value != HAND and action not in ('run', 'timingMode')):
            # They stand, and the button is only for their part of the scene. A stick still held does not
            # close the page about it.
            return True
        if action != 'site' or value not in (PUSH, HAND, BELLY, PAW, SING, *SHUT):
            return False
        spot = next((s for s in self.road_actions(i, self.players[i]['region']) if s['id'] == value), None)
        near = spot and dist(self.players[i]['pos'], center(spot['x'], spot['y'])) <= spot['reach']+6
        if (spot and (near or value in WALKED_TO)
                and not self.fights[i] and not self.results[i] and not self.panel[i]):
            if self.players[i].get('ride'):
                self.steed_then[i] = (action, value)  # get off first, then do it
                return True
            if value in SHUT:
                self.notice(i, SHUT[value][4])
                return True
            if not near:
                self.visit(i, value)  # road_touch does it on arrival
                return True
            self.road_do(i, value)
        return True

    def road_do(self, i, what):
        {PUSH: self.road_push, HAND: self.road_hand, BELLY: self.road_jump, PAW: self.road_paw, SING: self.sing}[what](i)

    # ---- Its place on the map ----
    def road_point(self, point):
        if point['id'] == CART_SPOT:
            return dict(point, mead=CART_SPOT)
        if point['id'] in FOLK:
            return self.folk_point(point)
        if point['id'] != 'road':
            # Nobody knows whose it is, or that it is a flute, before Grandpa Pu or the finder says so.
            name = point['name'] if self.flute_told() else '草里一闪一闪的'
            return None if self.settled(point) else dict(point, mead='flute', name=name, reach=60)
        point['mead'] = 'snorlax'
        if not self.tide_story['active'] and 'road' not in self.flags:
            return point
        if self.road_move or self.mead_walk:
            return dict(point, roadMoving=True)  # nothing to talk to
        if 'road' in self.flags:
            if self.shared_story_claimed('road'):
                return None  # it travels with the team
            x, y = NAPS[self.road_way()]
            point.update(x=x-1, y=y, name='卡比兽')
            return dict(point, body=painted(self.road_way(), self.road_awake()))
        return dict(point, body=painted())

    def road_decorate(self, i, spots):
        """While someone pushes, the friend only sees "push together", and during the song nobody is
        offered a battle. This is about buttons on the screen: whoever is reading beside Snorlax can
        still answer."""
        if any(map(self.pushing, (0, 1))) or self.mead_pat or any(self.mead_slide) or self.mead_egg() and self.road_asleep():
            for s in spots:
                if s['id'] == 'road':
                    s['roadMoving'] = True

    def road_visible(self, key):
        if key == CART_SPOT:
            return self.tide_story['active'] and self.cart_today()
        return self.folk_visible(key) if key in FOLK else None

    def road_visit(self, i, key, s):
        if key != 'road' or not s or not s.get('roadMoving'):
            return False
        self.notice(i, '它正在起床呢，再等等。')
        return True

    def road_touch(self, i, key):
        if key in WALKED_TO:
            self.stop(i)
            self.road_do(i, key)
            return True
        if key == 'road' and self.road_asleep() and 'meadow_met' not in self.flags:
            self.flags['meadow_met'] = '发现卡比兽挡住去牧场的路。'
            self.want_save = True

    def road_opened_panel(self, i, key):
        if key in FOLK:
            self.folk_face(i, key)
        if key == 'road':
            self.mead_again += any(self.heard_long(i, name) for name in (SLEEPS, SLEEPS_HER))

    # ---- Answers ----
    def road_solve(self, i, key, cmd):
        if key == 'flute' and self.tide_story['active']:
            self.flags['flute'] = '捡到一支刻着「蒲」字的竹笛。'
            self.want_save = True
            for seat in self.team(i):
                self.record(seat, self.flags['flute'])
            near = self.solo or len(self.witnesses(i)) == 2
            for after, mate, words in (*FLUTE_TRY, (7.4, 1, FLUTE_HEARD['road' not in self.flags])):
                if near or not mate or after > 7:
                    self.mead_say('AB'[1-i if mate and near else i], words, after)
            for after in TOOTS:
                self.mead_effect('toot', i, after=after)
            return True
        if key != 'road':
            return False
        if cmd == 'snack':
            if not self.team_take(i, 'bread', 1):
                return True
        if not self.tide_story['active']:
            self.settle_clue(i, key, '它翻了个身，挪到路边睡着了。')
            return True
        # Settled from here on, so that a save in the middle of the scene opens the road.
        self.flags['road'] = '卡比兽醒了，让开了路。'
        self.flags['road_method'] = 'bread' if cmd == 'snack' else 'flute'
        self.want_save = True
        self.road_journal()
        self.start_road_move(self.flags['road_method'], [i, *(j for j in self.team(i) if j != i and j in self.mead_here())])
        self.road_hand(i)
        return True

    def road_snack(self, i, key):
        if key != 'road' or FED in self.flags or 'road' not in self.flags or not self.team_has(i, 'bread'):
            return
        self.flags[FED], up = '1', self.road_awake()
        self.want_save = True
        self.mead_effect('gulp', i)
        # An old save does not know the way and made no promise.
        way = self.flags.get('road_method', 'bread')
        if way not in SNACK_ENDS:
            way = 'bread'
        # It points at whoever fed it: that one kept the promise of the battle, or fears for their face.
        ends = SNACK_ENDS[way]
        if not self.solo and self.friend_joins(i) and i != {'fight': 0, 'lullaby': 1}.get(way, i):
            ends = swapped(ends)
        self.tell(i, (SNACK_UP if up else SNACK)+self.cast_lines(i, ends, SNACK_ALONE[way]), '卡比兽',
                  both=self.company(i) is not None)
        self.team_take(i, 'bread', 1)  # afterwards: a note about whose bread it was comes last

    def road_after_trial(self, trial, outcome):
        if trial.site['id'] != 'road' or 'road' in self.flags:
            return
        if outcome == 'B' and self.tide_story['active']:
            n = self.tries.get('road', 1)-1
            for seat in trial.seats:
                if self.results[seat]:
                    self.results[seat]['meadowLost'] = n+1
        if outcome != 'A':
            return
        self.flags['road'] = '山路已经让开了。'
        if not self.tide_story['active']:
            return
        self.flags['road_method'] = 'fight'
        self.want_save = True
        self.road_journal()
        self.start_road_move('fight', phase='wait')
        for seat in trial.seats:
            if self.results[seat]:
                self.results[seat]['meadowStory'] = True

    def road_lost(self, i, n):
        n = min(n, len(LOST))-1
        if n < 2 and self.road_asleep() and not self.mead_react_now():
            self.mead_react = dict(kind='roll', at=self.now, seats=[])  # as it is told: it only turns over
            self.mead_effect('roll', i)
        self.tell(i, self.cast_lines(i, LOST[n], LOST_ALONE[n]), '卡比兽', both=False)

    def road_goal(self, home):
        """On the meadow the open road leads to the ranch, not yet to the gym in it: that comes after the
        story there. In the ranch itself its own goals count."""
        if home == MEADOW and self.tide_story['active'] and self.road_ready() and FRAUD not in self.flags:
            return FRAUD
        return None

    def road_goal_location(self, i, key):
        """What to do about Snorlax changes with what the two have found out. From outside, the ranch is
        simply the ranch: nobody knows yet what waits there."""
        if not self.tide_story['active']:
            return None
        if key == 'road':
            step = self.road_step(i)
            to = dict(id='road', name=SPOTS['road']['name'], z=MEADOW, x=ROAD[0], y=ROAD[1])
            if 'meadow_met' not in self.flags:
                # Nobody has told them of anything in the lane: they want to get to the ranch.
                to.update(name='去牧场的路', next='穿过风车草原就是牧场，那边也有道馆。')
            if step == 'told':
                to = {k: SPOTS['flute'][k] for k in ('id', 'name', 'z', 'x', 'y')}
            elif step == 'his':
                x, y = cell(self.folk_of(PU)['pos'])
                to = dict(id=PU, name=SPOTS[PU]['name'], z=MEADOW, x=x, y=y)
            return dict(to, exact=True, **({'note': STEPS[step]} if step else {}))
        if key == FRAUD and self.players[i]['region'] in (MEADOW, MILL):
            return dict(id=FRAUD, name='牧场', z=RANCH, x=SPOTS[FRAUD]['x'], y=SPOTS[FRAUD]['y'])
        return None

    def flute_told(self):
        """Whether Grandpa Pu has said that he lost his flute."""
        return f'mead_news:{PU}:asleep' in self.flags

    # ---- Whoever comes sees a scene from its beginning ----
    def mead_dark(self):
        """Those on the meadow whose picture is still dark after they came (field/wild_moves.py)."""
        return [i for i in self.mead_here() if self.unseen[i] > self.now]

    def hold_scenes(self):
        """Singing, waking and the cart wait: at their very beginning for anybody who is just coming, and
        all the way through when nobody sees them. Then they start again from the beginning."""
        dark = self.mead_dark()
        if not dark:
            return
        nobody = len(dark) == len(self.mead_here())

        def held(start):
            return start is not None and (nobody or self.now-start < BEGUN)

        move, walk = self.road_move, self.mead_walk
        if nobody and self.mead_crowd:
            self.mead_crowd['at'] = self.now
        if move and move['phase'] != 'leave' and held(move['at']):
            self.say_again(move['at'], 'show')
            move['at'] = self.now
        # Once the lane is free the cart may roll, so Snorlax does not go back to where it lay.
        if move and walk and held(walk['at']):
            walk['at'] = self.now
        if held(self.mead_cart):
            self.say_again(self.mead_cart-CART_PAUSE)
            self.mead_cart = self.now+CART_PAUSE
        if self.mead_later and held(self.mead_song):
            late = self.now-self.mead_song
            self.say_again(self.mead_song, 'song')
            self.mead_song = self.now
            self.mead_later = [(t+late, what) for t, what in self.mead_later]
            self.mead_doze = {who: (since, until+late) for who, (since, until) in self.mead_doze.items()}

    def say_again(self, start, kind=''):
        """The words and the sound of a scene that began then come when it goes on."""
        for row in self.mead_says:
            if row[1] >= start-.05:
                row[1] = round(self.now, 2)
        for row in self.mead_fx:
            if row[1] == kind and row[2] >= start-.05:
                row[2] = round(self.now+.2, 2)  # still to come: the browser plays it once it is time

    # ---- Every step ----
    def tick_meadow(self, dt):
        self.hold_scenes()
        # The wild partners of a new day are placed without a look at the closed cells. They would
        # come later in this tick; asked for now, nobody sees them inside Snorlax.
        if self.mead_here():
            self.ensure_wild_day(MEADOW)
        if self.mead_wild_day != (day := self.wild_days.get(REGION_IDS[MEADOW])):
            self.mead_wild_day = day
            self.mead_make_room()
        self.mead_taster()
        self.tick_scene_walk(dt)
        self.tick_push()
        self.tick_hops()
        self.tick_paw()
        self.tick_lullaby()
        self.tick_folk(dt)
        self.clear_bed()
        for i, worn in enumerate(self.mead_head):
            if worn and self.now >= worn[1]:
                self.mead_head[i] = None
        self.mead_says = [row for row in self.mead_says if self.now-row[1] < 6]
        return bool(self.mead_here() and (self.road_move or self.mead_walk or any(self.mead_shove)
                                          or self.mead_pat or any(self.mead_slide) or any(self.mead_hop) or any(self.mead_go)
                                          or self.mead_cart is not None))

    def mead_taster(self):
        """While the kitchen in Maple Bridge looks for a taster (maple_eggs.py) a wild Snorlax is about, until one is
        caught. One that got away comes back out of sight of everybody, a little later. How often others come is
        not changed, nor is this one easier to beat or to catch."""
        here = self.mead_here()
        if not here:
            self.mead_taster_at = self.now  # there already when they arrive
            return
        fought = [target for target in (getattr(f, 'target', None) for f in self.fights) if isinstance(target, dict)]
        people = [self.players[i]['pos'] for i in here]
        out_of_sight = lambda q: all(dist(q, p) > OUT_OF_SIGHT for p in people)
        if self.taster_wanted():
            for m in list(self.local[MEADOW].values()):
                if m['key'] == 'snorlax' and self.mead_covered(m['pos']) and out_of_sight(m['pos']):
                    self.take(m)  # one that came by itself lies hidden: it goes where they can find it
                    self.mead_taster_at = self.now
        if any(m['key'] == 'snorlax' for m in self.local[MEADOW].values()) or any(m.get('key') == 'snorlax' for m in fought):
            self.mead_taster_at = self.now+TASTER_BACK
            return
        if self.now < self.mead_taster_at or not self.taster_wanted():
            return
        from field.spacing import open_sites, open_spot  # which imports the stories
        others = [m['home'] for m in self.local[MEADOW].values()]
        sites = [q for q in open_sites(MEADOW) if out_of_sight(q) and not self.mead_covered(q)]
        if not sites:
            return  # a moment later they stand elsewhere
        self.spawn(MEADOW, open_spot(MEADOW, others, self.rng, people, sites=sites), 'snorlax')
        self.mead_wild_day = None  # it does not stand on a closed cell (mead_make_room)

    def mead_covered(self, pos):
        """Whether corn around it, or a tree, a sheaf or a wall in front of it, hides a creature here."""
        x, y = cell(pos)
        rows = MAPS[MEADOW]['rows']
        return (any(',' in row[max(0, x-2):x+3] for row in rows[max(0, y-1):y+4])
                or any(k in 'T#R' for row in rows[y:y+4] for k in row[max(0, x-2):x+3]))

    def road_playing(self):
        # The lullaby is a scene of its own until its singer has gone back (egg_scene.py).
        return bool(not self.mead_egg() and self.mead_here()
                    and (self.road_move or self.mead_cart is not None or self.mead_later)) and (MEADOW,)

    def road_view(self, i, z):
        """Everything the browser draws here, in server time."""
        worn = [self.hair(n) or w and w[0] for n, w in enumerate(self.mead_head)]
        girl = self.hair('x')
        self.hold_notice(i)
        if z != MEADOW:
            walls = self.road_walls(z)  # the flour cart on the ranch
            return (dict(mead=dict(now=round(self.now, 2), worn=worn, hair=girl, walls=walls))
                    if any(worn) or girl or walls else {})
        def t(v):
            return v is not None and round(v, 2)
        move, walk, cart = self.road_move, self.mead_walk, self.mead_cart
        out = dict(now=round(self.now, 2), worn=worn, gust=t(self.mead_gust),
                   walls=self.road_walls(z),  # followers keep out of them, too (web/world/motion.js)
                   fx=[f for f in self.mead_fx if self.now-f[2] < 5],
                   says=self.mead_says,
                   shove=[t(s) for s in self.mead_shove], song=t(self.mead_song), hair=girl,
                   doze=[t(self.dozing(who)) for who in (0, 1, 'xiaosui')], hop=[h and t(h[0]) for h in self.mead_hop],
                   crumbs='road' not in self.flags, dark=self.life.night(self.now), wet=self.sky in RAIN,
                   gone=self.shared_story_claimed('road'), trail=self.cart_today())
        if 'road' in self.flags and not move:
            out.update(nap=self.road_way(), up=self.road_awake())
        if self.tide_story['active']:
            out['shut'] = self.shut_roads()
            if move:
                out['move'] = dict(way=move['method'], phase=move['phase'], at=t(move['at']), n=move['n'],
                                   lead=move['seats'][0] if move['seats'] else 0,
                                   both=self.solo or len(self.mead_here()) == 2)
            if self.mead_crowd and (self.crowd_watches() or self.road_way() in IN_SIGHT):
                out['crowd'] = self.mead_crowd['seats']
            if walk:
                out['walk'] = dict(at=t(walk['at']), speed=WALK_SPEED, path=walk['path'])
            if self.mead_pat:
                out['react'] = ['pat', t(self.mead_pat['at']), self.mead_pat['seats'][0]]
            elif self.mead_react and self.mead_react['kind'] != 'pat' and self.now-self.mead_react['at'] < REACT:
                out['react'] = [self.mead_react['kind'], t(self.mead_react['at'])]
            if FLOUR not in self.flags and (not self.road_ready() or cart is not None or self.cart_waits()):
                out['cart'] = dict(at=t(cart), way=CART_WAY, speed=CART_SPEED)
            out['slide'] = [s and t(s[0]) for s in self.mead_slide]
        return dict(mead=out)

    def load_meadow(self):
        """Nobody wakes up inside Snorlax, whose picture has grown, or behind it."""
        if 'road' in self.flags and DUE not in self.flags:
            self.flags.setdefault(FLOUR, '-1')  # older than the cart: the flour got there long ago
        for i, p in enumerate(self.players):
            x, y = cell(p['pos'])
            if p['region'] == MEADOW and not self.road_ready() and x > ENTRANCE and 22 < y < 26:
                self.set_place(i, center(ENTRANCE-1, ROAD[1]))
        self.mead_make_room()


# More moments of the cards of Tide Town's story (stories/tide.py), and the people of the meadow.
CARDS = {
    'xiaosui': dict(name='小穗', look=18, zone=MEADOW, line='面粉可不等人！', moments=[
        (FLOUR, '一路漏着面粉冲进了牧场。十二袋，到了十一袋半。'),
    ]),
    'snorlax': dict(name='卡比兽', look='snorlax', zone=MEADOW, line='呼……呼噜……', moments=[
        ('mead_pushed', '我们俩一起推，它翻过去，又翻了回来。'),
        ('road_method', 'lullaby', '听了一支摇篮曲。全场都睡着了，只有它醒了。'),
        (FED, '吞下我们带来的面包，抬起爪子朝我们点了一下。'),
    ]),
    **FOLK_CARDS,
}
KEYS = frozenset({'road', 'flute', CART_SPOT} | FOLK | WALKED_TO)


EPISODE = Episode(
    'meadow', MeadowRoad,
    register=register,
    places=KEYS,
    talks=frozenset({CART_SPOT} | FOLK),
    start=lambda f: f.init_road(),
    settle=lambda f, save: f.load_meadow(),
    tick_first=lambda f: f.tick_road_move(),
    tick=lambda f, dt: f.tick_meadow(dt),
    visible=lambda f, key: f.road_visible(key),
    point=lambda f, point: f.road_point(point),
    actions_here=lambda f, i, z: f.road_actions(i, z),
    act=lambda f, i, action, value: f.road_act(i, action, value),
    holds=lambda f, i: f.road_holds(i),
    seated=lambda f, i: f.dozing(i),
    busy=lambda f, i: f.road_busy(i),
    playing=lambda f: f.road_playing(),
    hush=lambda f, i: f.mead_hushed(i),
    attends=lambda f, i: f.road_attends(i),
    people=lambda f, z: f.folk_stand(z),
    posts=lambda f, person: f.road_post(person),
    visit=lambda f, i, key, s: f.road_visit(i, key, s),
    touch=lambda f, i, key: f.road_touch(i, key),
    opened=lambda f, i, key: f.road_opened_panel(i, key),
    panel=lambda f, i, key, ticket: f.road_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.folk_resolve(i, key, cmd),
    clues=lambda f, i, key, text, buttons, found: f.road_clues(i, text, buttons, found),
    dress=lambda f, i, point: f.road_dress(i, point),
    solve=lambda f, i, key, cmd: f.road_solve(i, key, cmd),
    commands={'mead_snack': lambda f, i, key: f.road_snack(i, key),
              'mead_think': lambda f, i, key: f.road_think(i, key)},
    refuses=lambda f, i, key: key == 'road' and (f.road_move is not None or f.lullaby_on()),
    after_battle=lambda f, trial, outcome: f.road_after_trial(trial, outcome),
    results={'meadowStory': lambda f, i, value: f.close_road_result(i),
             'meadowLost': lambda f, i, n: f.road_lost(i, n)},
    walls=lambda f, z: f.road_walls(z) or f.folk_walls(z),
    wild_walls=lambda f, z: f.road_walls(z),
    decorate=lambda f, i, spots: f.road_decorate(i, spots),
    opens=lambda f: {MEADOW, RANCH} if f.road_ready() else set(),
    goal=lambda f, i, home: f.road_goal(home),
    goal_location=lambda f, i, key: f.road_goal_location(i, key),
    view=lambda f, i, z: f.road_view(i, z),
    # What a team has done, or asked the people about, both have heard.
    told={**{name: lambda f, i: 'road' in f.flags for name in (SLEEPS, SLEEPS_HER, TROUBLE)},
          PINES_TOLD: lambda f, i: f.fog_done(), **FOLK_TOLD},
    cards=CARDS,
    eggs=EGGS)
