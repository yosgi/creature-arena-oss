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
from stories.meadow_data import (AGAIN, BODY, CART_CELLS, CART_SPEED, CART_WAY, ENTRANCE, FLUTE, FLUTE_TRY,
                                 HANDS, HAND_AT, HAND_GAP, HAND_VERBS, HAND_WAIT, HINTS, LOST,
                                 MEADOW, MIDDLE, NAPPING, NAPS, NOTE, OFF, RANCH, REACT, ROAD,
                                 SHOW, SIDE, SLEEPING, SNACK, THINK, TOOTS, UP_LINES, WAITS_AT,
                                 WALK_SPEED, XIAOSUI)
from stories.meadow_flour import FLOUR, MeadowFlour, beside_gate
from stories.meadow_folk import CARDS as FOLK_CARDS
from stories.meadow_folk import FOLK, MeadowFolk
from stories.meadow_folk import register as register_folk
from stories.meadow_lullaby import EGGS, SING, MeadowLullaby
from stories.meadow_play import MeadowPlay, rest_cell
from world.regions import cell, center, route
from world.sky import RAIN

# Bread or flute, when the team has both, is for both to decide.
JOINT['road'] = ('snack', 'help')
ALONE.add('road')
# Actions beside Snorlax that are not places of their own: push, help to wake it, jump on its belly.
PUSH, HAND, BELLY = 'mead_push', 'mead_hand', 'mead_belly'
CART_SPOT = 'mead_cart'  # the flour cart at the ranch, on the day it arrived
FED = 'mead_fed'
ROAD_AWAKE = NAPS['fight']  # beside the mouth of the lane


def register(places):
    places.spot('road', MEADOW, *ROAD, '挡路的卡比兽', 'boss', 'snorlax', 5, terrain='grass',
                ally='teddiursa', power=1.4)
    places.spot('flute', MEADOW, 33, 19, '草里的竹笛')
    places.spot(CART_SPOT, RANCH, *beside_gate(), '面粉车', 'story', verb='看看')
    places.STEPS['road'] = ['flute']
    places.DETAIL['road'] = '它把整条路都睡满了。'
    places.CLUES['flute'] = FLUTE[0][1]
    places.VERBS['flute'] = '捡起来吹吹看'
    register_folk(places)


class MeadowRoad(MeadowPlay, MeadowFlour, MeadowFolk, MeadowLullaby):
    """Mixed into Field."""

    def init_road(self):
        # While Snorlax is being woken and gets up: dict(method, phase, at, start, seats, n, last).
        # phase: 'wait' for the closed result of the battle, 'hands' while the two do their part,
        # 'show' until it leaves, 'leave' until it is out of the lane.
        self.road_move = None
        self.mead_walk = None  # its way to the new place: dict(at, path, long)
        self.mead_shove = [None, None]  # when this trainer began to push
        self.mead_react = None  # what the push did: dict(kind, at, seats)
        self.mead_slide = [None, None]  # being thrown back: (at, from, to)
        self.mead_pushes = [0, 0]  # alone, together
        self.mead_hop = [None, None]  # on its belly: (at, from, to)
        self.mead_cart = None  # when the cart started
        self.mead_says = []  # [who, from when, words over the head]
        self.mead_fx = []  # [number, kind, time, seat or key]
        self.mead_serial = 0
        self.mead_intro = None  # ticket of the talk that tells everything
        self.mead_again = 0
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
        if not self.road_ready():
            return BODY + (CART_CELLS if self.mead_cart is None and FLOUR not in self.flags else [])
        return self.nap_cells() if self.road_lies() else ()

    def road_lies(self):
        """Whether it has arrived where it sleeps now, and is not away with the team."""
        return self.road_ready() and not self.mead_walk and not self.shared_story_claimed('road')

    def nap_cells(self):
        x, y = NAPS[self.road_way()]
        return [(x+d, y) for d in range(-2, 3)]

    def make_room(self):
        """Nobody lies under Snorlax or the cart: whoever stands there steps aside."""
        for p in self.players:
            x, y = cell(p['pos'])
            if (x, y) not in self.road_walls(p['region']):
                continue
            if (x, y) in BODY:
                p['pos'] = center(ENTRANCE-1, ROAD[1])
            else:
                p['pos'] = center(*rest_cell(x, y+1, p['region']))

    def road_way(self):
        """How Snorlax was woken; old saves do not know."""
        way = self.flags.get('road_method')
        return way if way in NAPS else 'fight'

    # ---- Waking it ----
    def start_road_move(self, method, seats=(), phase='hands'):
        if self.road_move is None:
            self.road_move = dict(method=method, phase=phase, at=self.now, start=self.now, seats=[],
                                  n=0, last=[-9, -9])
        move = self.road_move
        move['seats'] += [i for i in seats if i not in move['seats']]
        return move

    def close_road_result(self, i):
        """The result of the battle was closed: now Snorlax gets up."""
        move = self.road_move
        if move is None:
            return self.tide_open(i, 'meadow_result')
        if i not in move['seats']:
            move['seats'].append(i)
        if move['phase'] == 'wait':
            self.road_show()

    def road_show(self):
        move = self.road_move
        move.update(phase='show', at=self.now)
        self.mead_effect('show')
        for i in [0, 1] if self.solo else self.mead_here():
            if self.road_watching(i):
                if i not in move['seats'] and not (self.solo and i):
                    move['seats'].append(i)
                self.road_step_aside(i)
                self.stop(i)
                self.changes[i] += 1

    def road_watching(self, i):
        """In front of the lane, with free hands."""
        p = self.players[i]
        return (p['region'] == MEADOW and not p.get('ride') and not self.fights[i] and not self.results[i]
                and dist(p['pos'], center(*HAND_AT['bread'])) < 7*24)

    def road_step_aside(self, i):
        """Two places in the front row, south of Snorlax's way out."""
        self.players[i].update(pos=center(50+2*i, 25), moving=False, face=6)

    def road_holds(self, i):
        move = self.road_move
        return bool(self.mead_shove[i] or self.mead_slide[i] or self.mead_hop[i]
                    or move and move['phase'] == 'show' and not self.egg_scene
                    and self.road_watching(i))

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

    def tick_hands(self):
        move = self.road_move
        lead = move['seats'][0] if move['seats'] else 0
        near = [i for i in self.mead_here() if self.road_watching(i)]
        if not near:
            # Nobody is watching: it is simply done.
            return self.road_leave()
        # Alone, the companion does the other half right after.
        if self.solo and .75 < self.now-move['last'][0] < 2 and move['last'][1] < move['last'][0]:
            return self.road_hand(1)
        if self.now-move['at'] > HAND_WAIT and not any(self.panel[i] for i in near):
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

    def road_opened(self):
        move, self.road_move = self.road_move, None
        self.want_save = True
        for i in [0, 1]:
            self.changes[i] += 1
        for i in move['seats']:
            if self.players[i]['region'] == MEADOW and not self.fights[i] and not self.results[i]:
                self.tide_open(i, 'meadow_result')
        if FLOUR not in self.flags and self.tide_story['active']:
            if self.mead_here() and not self.life.night(self.now):
                self.mead_cart = self.now+1.6
                self.mead_say('xiaosui', OFF[self.road_way()])
            else:
                self.cart_arrives()

    def tick_road_move(self):
        move = self.road_move
        if move is not None:
            if move['phase'] == 'wait':
                if self.now-move['at'] >= 10:
                    self.road_show()
            elif move['phase'] == 'hands':
                self.tick_hands()
            elif move['phase'] == 'show':
                if self.now-move['at'] >= SHOW[move['method']]:
                    self.road_leave()
            elif (not self.mead_walk or not (at := self.mead_walk_point())
                  or at[0][0] < center(ENTRANCE, 0)[0]-20):
                self.road_opened()
        if self.mead_walk and self.road_move is None and (
                not self.mead_walk_point() or not self.mead_here()):
            self.mead_walk = None
            self.mead_effect('flop')
            self.make_room()
        if self.mead_cart is not None:
            # The cart waits until both have read what was said.
            here = self.mead_here()
            if here and self.now < self.mead_cart+.1 and any(
                    self.panel[i] and self.panel[i][0] == 'meadow_result' for i in here):
                self.mead_cart = self.now+.05
            elif not here or self.now-self.mead_cart >= self.cart_time():
                self.cart_arrives()

    # ---- What can be done here ----
    def road_actions(self, i, z):
        out = []
        if z != MEADOW or not self.tide_story['active'] or self.road_holds(i):
            return out
        def offer(key, x, y, name, verb, reach):
            out.append(dict(id=key, z=z, x=x, y=y, name=name, kind='story', form='', level=0, verb=verb,
                            reach=reach, quiet=True, mead=key))
        move = self.road_move
        if self.road_asleep():
            if self.can_lull(i):
                pass  # the button of the lane says "sing"; pushing would hide it
            elif self.mead_shove[1-i]:
                # The friend is pushing: this counts more than the talk next to it.
                offer(PUSH, ENTRANCE, cell(self.players[i]['pos'])[1], '卡比兽', '一起推', 110)
            else:
                offer(PUSH, *SIDE, '卡比兽', '推推看', 38)
        elif move and move['phase'] == 'hands' and move['method'] in HAND_VERBS:
            lead = not move['seats'] or i == move['seats'][0]
            offer(HAND, *HAND_AT[move['method']], '卡比兽', HAND_VERBS[move['method']][not lead], 110)
        elif self.road_napping():
            x, y = NAPS[self.road_way()]
            offer(BELLY, x+1, y, '软软的肚子', '跳上去', 46)
            if self.can_sing(i):
                offer(SING, x-2, y, '摇篮曲', '唱首歌', 46)
        return out

    def road_act(self, i, action, value):
        """The buttons above. They need no walking: whoever sees one stands close enough."""
        if self.dozing(i):
            return True  # fast asleep
        if action != 'site' or value not in (PUSH, HAND, BELLY, SING):
            return False
        spot = next((s for s in self.road_actions(i, self.players[i]['region']) if s['id'] == value), None)
        if (spot and dist(self.players[i]['pos'], center(spot['x'], spot['y'])) <= spot['reach']+6
                and not self.fights[i] and not self.results[i] and not self.panel[i]
                and not self.players[i].get('ride')):
            {PUSH: self.road_push, HAND: self.road_hand, BELLY: self.road_jump, SING: self.sing}[value](i)
        return True

    # ---- Its place on the map ----
    def road_point(self, point):
        if point['id'] == CART_SPOT:
            return dict(point, mead=CART_SPOT)
        if point['id'] in FOLK:
            return self.folk_point(point)
        if point['id'] != 'road':
            return None if self.settled(point) else dict(point, mead='flute')
        point['mead'] = 'snorlax'
        if not self.tide_story['active'] and 'road' not in self.flags:
            return point
        if self.road_move or self.mead_walk or any(self.mead_shove) or any(self.mead_slide):
            # Nothing to talk to: the friend of someone who pushes only sees "push together".
            return dict(point, roadMoving=True)
        if 'road' in self.flags:
            if self.shared_story_claimed('road'):
                return None  # it travels with the team
            x, y = NAPS[self.road_way()]
            point.update(x=x-1, y=y, name='卡比兽')
        return point

    def road_visible(self, key):
        if key == CART_SPOT:
            return self.tide_story['active'] and self.cart_today()
        return self.folk_visible(key) if key in FOLK else None

    def road_visit(self, i, key, s):
        if key != 'road' or not s or not s.get('roadMoving'):
            return False
        self.notice(i, '它正在起床呢，再等等。')
        return True

    def road_touch(self, key):
        if key == 'road' and self.road_asleep() and 'meadow_met' not in self.flags:
            self.flags['meadow_met'] = '发现卡比兽挡住去牧场的路。'
            self.mead_intro = 'next'
            self.want_save = True

    def road_opened_panel(self, i, key):
        if key == 'road':
            if self.mead_intro == 'next':
                self.mead_intro = self.ticket
            else:
                self.mead_again += 1

    # ---- Words ----
    def road_xiaosui_here(self):
        return self.life.residents[WAITS_AT].z == MEADOW and not self.life.night(self.now)

    def road_clues(self, i, text, buttons, found):
        if self.team_has(i, 'bread') >= 1:
            buttons.append(['snack', '给它一份蜂蜜面包'])
        if found:
            buttons.append(['help', '吹响竹笛'])
        return text

    def road_rows(self, ticket):
        if self.mead_intro == ticket:
            told = 'meadow_mill' in self.flags
            who = () if told else tuple(('小穗', line) for line in XIAOSUI) if self.road_xiaosui_here() else NOTE
            return SLEEPING+who+THINK
        return AGAIN[self.mead_again % len(AGAIN)]

    def road_dress(self, i, point):
        key = point['id']
        if not self.tide_story['active']:
            return point
        cmds = {cmd for cmd, _ in point['buttons']}
        if key == 'flute':
            point['text'] = self.tide_lines(FLUTE)
        elif key == 'road' and 'road' not in self.flags:
            rows = self.road_rows(point['ticket'])
            if self.mead_intro != point['ticket']:
                hint = HINTS['flute'] if 'help' in cmds else HINTS['bread'] if 'snack' in cmds else None
                rows += (hint,) if hint else ()
            point['text'] = self.tide_lines(rows)
            # A talk has four keys at most (web/choices.js).
            if {'snack', 'help'} <= cmds or len(point['buttons']) > 4:
                keep = ('snack', 'help', 'coop') if not self.solo and not self.offline[1-i] else (
                    'snack', 'help', 'coop', 'fight')
                point['buttons'] = [b for b in point['buttons'] if b[0] in keep]
        elif key == 'road':
            way = self.road_way()
            rows = UP_LINES[way] if way in UP_LINES and self.road_awake() else NAPPING[way]
            point['text'] = self.tide_lines(rows)
            if FED not in self.flags and self.team_has(i, 'bread'):
                point['buttons'] = ([['mead_snack', '给它带了面包']]
                                    + [b for b in point['buttons'] if b[0] != 'recommend'])
        return point

    def road_solve(self, i, key, cmd):
        if key == 'flute' and self.tide_story['active']:
            self.flags['flute'] = '捡到一支刻着「蒲」字的竹笛。'
            self.want_save = True
            for seat in self.team(i):
                self.record(seat, self.flags['flute'])
            for after, who, words in FLUTE_TRY:
                self.mead_say(who, words, after)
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
        self.record(i, self.flags['road'])
        self.start_road_move(self.flags['road_method'], [i, *(j for j in self.team(i) if j != i and j in self.mead_here())])
        self.road_hand(i)
        return True

    def road_snack(self, i, key):
        if key != 'road' or FED in self.flags or 'road' not in self.flags or not self.team_take(i, 'bread', 1):
            return
        self.flags[FED] = '1'
        self.want_save = True
        self.mead_effect('gulp', i)
        self.tell(i, SNACK, '卡比兽')

    def road_after_trial(self, trial, outcome):
        if trial.site['id'] != 'road' or 'road' in self.flags:
            return
        if outcome == 'B' and self.tide_story['active']:
            n = self.tries.get('road', 1)-1
            for seat in trial.seats:
                if self.results[seat]:
                    self.results[seat]['meadowLost'] = n+1
            self.mead_react = dict(kind='giggle', at=self.now, seats=[])
        if outcome != 'A':
            return
        self.flags['road'] = '山路已经让开了。'
        if not self.tide_story['active']:
            return
        self.flags['road_method'] = 'fight'
        self.want_save = True
        self.start_road_move('fight', phase='wait')
        for seat in trial.seats:
            if self.results[seat]:
                self.results[seat]['meadowStory'] = True

    def road_lost(self, i, n):
        self.tell(i, LOST[min(n, len(LOST))-1], '卡比兽', both=False)

    def road_goal_location(self, key):
        """Until Snorlax was seen, point at it and not yet at the flute."""
        if key == 'road' and self.tide_story['active'] and 'meadow_met' not in self.flags:
            return dict(id='road', name='去牧场的路', z=MEADOW, x=ROAD[0], y=ROAD[1], exact=True)
        return None

    def road_panel(self, i, key, ticket):
        if key == CART_SPOT:
            return self.story_panel(dict(
                ticket=ticket, id=key, title='面粉车', buttons=[], form='', level=0, text=self.tide_lines((
                    ('旁白', '十二袋面粉，到了十一袋半。漏的那半袋，从草原一直画到这里。'),
                    ('B', '有一只麻雀跟着来了。它现在是白的。')))))
        return self.folk_panel(i, key, ticket)

    # ---- Every step ----
    def tick_meadow(self, dt):
        self.tick_push()
        self.tick_hops()
        self.tick_lullaby()
        self.tick_folk(dt)
        for i, worn in enumerate(self.mead_head):
            if worn and self.now >= worn[1]:
                self.mead_head[i] = None
        self.mead_says = [row for row in self.mead_says if self.now-row[1] < 6]
        return bool(self.mead_here() and (self.road_move or self.mead_walk or any(self.mead_shove)
                                          or any(self.mead_slide) or any(self.mead_hop)
                                          or self.mead_cart is not None))

    def road_playing(self):
        # The lullaby is a scene of its own until its singer has gone back (egg_scene.py).
        return bool(not self.egg_scene and self.mead_here()
                    and (self.road_move or self.mead_cart is not None))

    def road_view(self, i, z):
        """Everything the browser draws here, in server time."""
        worn = [self.hair() or w and w[0] for w in self.mead_head]
        if z != MEADOW:
            return dict(mead=dict(now=round(self.now, 2), worn=worn, hair=self.hair())) if any(worn) else {}
        def t(v):
            return v is not None and round(v, 2)
        move, walk, cart = self.road_move, self.mead_walk, self.mead_cart
        out = dict(now=round(self.now, 2), worn=worn, gust=t(self.mead_gust),
                   fx=[f for f in self.mead_fx if self.now-f[2] < 5],
                   says=self.mead_says,
                   shove=[t(s) for s in self.mead_shove], song=t(self.mead_song), hair=self.hair(),
                   doze=[t(self.dozing(who)) for who in (0, 1, 'xiaosui')], hop=[h and t(h[0]) for h in self.mead_hop],
                   crumbs='road' not in self.flags, dark=self.life.night(self.now), wet=self.sky in RAIN,
                   gone=self.shared_story_claimed('road'), trail=self.cart_today())
        if 'road' in self.flags and not move:
            out.update(nap=self.road_way(), up=self.road_awake())
        if self.tide_story['active']:
            if move:
                out['move'] = dict(way=move['method'], phase=move['phase'], at=t(move['at']), n=move['n'],
                                   lead=move['seats'][0] if move['seats'] else 0)
            if walk:
                out['walk'] = dict(at=t(walk['at']), speed=WALK_SPEED, path=walk['path'])
            if self.mead_react and self.now-self.mead_react['at'] < REACT:
                out['react'] = [self.mead_react['kind'], t(self.mead_react['at'])]
            if FLOUR not in self.flags and (not self.road_ready() or cart is not None):
                out['cart'] = dict(at=t(cart), way=CART_WAY, speed=CART_SPEED)
            out['slide'] = [s and t(s[0]) for s in self.mead_slide]
        return dict(mead=out)

    def load_meadow(self):
        """Nobody wakes up inside Snorlax, whose picture has grown."""
        self.make_room()


# More moments of the cards of Tide Town's story (stories/tide.py), and the people of the meadow.
CARDS = {
    'xiaosui': dict(name='小穗', look=18, zone=MEADOW, line='面粉可不等人！', moments=[
        (FLOUR, '一路漏着面粉冲进了牧场。十二袋，到了十一袋半。'),
    ]),
    'snorlax': dict(name='卡比兽', look='snorlax', zone=MEADOW, line='呼……呼噜……', moments=[
        ('mead_pushed', '我们俩一起推，它翻过去，又翻了回来。'),
        ('road_method', 'lullaby', '听了一支摇篮曲。全场都睡着了，只有它醒了。'),
        (FED, '吞下我们带来的面包，在我们手心里点了一下。'),
    ]),
    **FOLK_CARDS,
}
KEYS = frozenset({'road', 'flute', CART_SPOT} | FOLK)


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
    posts=lambda f, person: f.road_post(person),
    visit=lambda f, i, key, s: f.road_visit(i, key, s),
    touch=lambda f, i, key: f.road_touch(key),
    opened=lambda f, i, key: f.road_opened_panel(i, key),
    panel=lambda f, i, key, ticket: f.road_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.folk_resolve(i, key, cmd),
    clues=lambda f, i, key, text, buttons, found: f.road_clues(i, text, buttons, found),
    dress=lambda f, i, point: f.road_dress(i, point),
    solve=lambda f, i, key, cmd: f.road_solve(i, key, cmd),
    commands={'mead_snack': lambda f, i, key: f.road_snack(i, key)},
    refuses=lambda f, i, key: key == 'road' and f.road_move is not None,
    after_battle=lambda f, trial, outcome: f.road_after_trial(trial, outcome),
    results={'meadowStory': lambda f, i, value: f.close_road_result(i),
             'meadowLost': lambda f, i, n: f.road_lost(i, n)},
    walls=lambda f, z: f.road_walls(z),
    opens=lambda f: {MEADOW, RANCH} if f.road_ready() else set(),
    goal_location=lambda f, i, key: f.road_goal_location(key),
    view=lambda f, i, z: f.road_view(i, z),
    cards=CARDS,
    eggs=EGGS)
