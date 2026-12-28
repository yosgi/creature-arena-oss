"""The misty woods: the two trainers lose each other in the mist, each hears half of the story,
and after meeting again they choose one way together.
- It starts on the first visit after Lapras is safe, but waits while someone is following their
starter on a held day.
- Apart: until both talks are over, two trainers in the woods cannot see each other at all
(fog_apart; session.view and fog_mask hide the other one). This is derived from the current state
and never stored, so nobody stays invisible after leaving, disconnecting or loading.
- The talks are with the Weezing in the middle and the old woman at the edge, one each, first come
first served. Alone, the companion has the other talk off screen and its content is shown. With two,
whoever is done first has something to do meanwhile, and may have the other talk as well when the friend
stays away or takes long (fog_apart.py).
- The choice is made by both together (JOINT), or by one alone while the friend is on another map.
They can change it the same way until Weezing is beaten or the first footprint is found, also
after a loss.
- The ending depends only on the chosen way, not on the time spent. Straight: the leading Weezing
dies, the old woman gets her mist fox back and goes on hosting held days. The long way: Weezing
lives, the old woman has died, the fox stays at the bridge and Uncle Huai takes over (chapter four
asks fog_keeper_gone).
- All progress is in the shared flags. Old saves without them have not started.
"""
from math import dist

from field.awake import awake, dozes, waits_for
from field.dialogue import ALONE, JOINT
from i18n import Line, say
from stories.episode import Episode, Once
from stories.fog_apart import COVER, HOLD, FogApart
from stories.fog_dream import EGGS, FogDream
from stories.fog_data import (  # some of these names are used by other modules
    AGAIN, ARGUE_LINES, ASIDE, ASIDE_LINES, ASK_LINES, BAY, BELL, BELLS, BRIDGE, CARDS, CHANGE, COMBED, DETOUR,
    DETOUR_END, DITCH, DITCH_LINES, END, ENDING, END_LOGS, ENTER, ENTER_ALONE, EVENING, FRONT, ENTER_LINES, FADE,
    FADE_LINES, FAR, FOUND, FOUND_YOU, FOX, GRANNY, GRANNY_LINES, GROOM, GROOM_LINES, HAIR, HAIR_END, HALL, HARBOR,
    HEARD, HOLLOW, HOLLOW_LINES, HOST, HOST_LOOK, KEEPER_LOOK, KNOCK, LAKE, LEAD, LEAD_LINES, LEAF, LEVEL,
    LOGS, MORE, POWER, PRINT0_LINES, PRINT1_LINES, PRINTS, ROUTE, SEA, SPOT_KEYS, START, STAY, STORY, STRAIGHT,
    STRAIGHT_END, STRAYS, TAG, TAG_AGAIN, TAG_LINES, TANGLES, THIN, THIN_LINE, THIN_TALK, TOGETHER, TUFTS, UNTIL,
    WALK_SOFTLY, WON, WOODS)
from world.boxes import creature, person
from world.places import SPOTS
from world.regions import REGION_IDS, TILE, cell, center

JOINT[CHANGE] = ('keep', 'switch')  # in this order on the page of two: the usual key keeps the way
JOINT[BRIDGE] = ((STRAIGHT, DETOUR), (AGAIN, STAY))
ALONE.update((BRIDGE, CHANGE))
STILL = {STRAIGHT: 6, DETOUR: 9}  # seconds the last words of an ending stay before the box goes by itself
QUIET = 3  # and those in which nothing else shows on the map or is told after it
SIGHT = 15*TILE  # she does not go while a trainer is nearer than this
CLEAR = 5*TILE  # as far as one sees somebody in the mist of the two who are apart
NEAR_HER = 8*TILE  # around her place nobody makes small talk on the day after
SOFTLY = 12  # seconds of quiet after her death before one of the two says something
LEAST = 3  # hours the quiet after her death lasts at least
SETTLES = 20  # seconds until the last words of the ending are on the screen at the latest
READS = {'here', 'title', 'timingMode', 'run', 'heard', 'ok', 'dismiss', 'resolve', 'pledge'}  # what the white mist leaves them
# Seconds each act is worth watching (web/fog_art.js).
SHOWS = {'fade': 6.5, 'home': SETTLES, 'settle': 3, 'sit': 6, **dict.fromkeys(STRAYS, 3)}
VERBS = {'fog_str': '送它回去', 'fog_tuf': '捡起来', 'fog_kno': '敲一下', 'fog_tag': '看看'}


def fades(f, i, key):
    """The result of the battle is closed: Weezing sends the little ones back and goes."""
    if key == FADE and 'fade' not in f.fog_acts:
        f.fog_act('fade')
    f.tide_open(i, key)


def register(places):
    """Register the places. All are transient, so they do not count as exploration on signposts."""
    spot = places.spot
    spot(LEAD, WOODS, 30, 18, '双弹瓦斯', 'boss', 'weezing', LEVEL, terrain='neutral', power=POWER,
         no_catch=True, rec=LEVEL, transient=True)
    for key, x, y, name in ((GRANNY, 8, 11, '林边的老婆婆'), (BRIDGE, 7, 22, '湖东雾桥的桥头'),
                            (HOLLOW, 32, 27, '往南的树根那边'), (PRINTS[0], 38, 12, '水边的脚印'),
                            (PRINTS[1], 48, 35, '下游的脚印'), (DITCH, 43, 43, '南边的浅沟'),
                            (TAG, 47, 42, '新挖的沟'), (KNOCK, 15, 30, '梳子'),
                            *((key, *at, '飘远的小瓦斯弹') for key, at in zip(STRAYS, ((25, 19), (35, 20), (30, 22)))),
                            *((key, *at, '树枝上的一撮毛') for key, at in zip(TUFTS, ((5, 14), (13, 13), (10, 18))))):
        spot(key, WOODS, x, y, name, 'story', transient=True)

BEFORE_HER = frozenset({(7, 22), (6, 22), (8, 22), (9, 22), (7, 21), (7, 23), (8, 23)})  # kept free at the bridge
BESIDE_HER = ((8, 24), (9, 24), (10, 23), (7, 24))  # where one steps to who stood on her place
# All who matter in the last scene, and when Weezing leaves: the picture holds them (field/staging.py).
HOME_CAST = person(7, 22), creature(8, 22, 40, 34)
FADE_CAST = (creature(30, 18, 100, 62),)
UNDER_IT = frozenset((x, y) for x in (29, 30, 31) for y in (16, 17, 18, 19))  # where Weezing floats, a step before and one behind
SEA_AT = 32, 6  # where one comes out at the bay; only the way there matters
LEAD_REACH = 74  # and so one talks to it from up to three cells away: that is right in front of its large picture
LEFT_REACH = 62  # the same for the small one that is there later
BRIDGE_REACH = 74  # so one talks to her from two cells away


class FogStory(FogApart, FogDream):
    def init_fog(self):
        # Runtime only: when each trainer last had the friend in the woods (starts anew after
        # loading), and whether the old woman is still at the bridge after the ending.
        self.fog_mate_at = None
        self.fog_stay = False
        self.fog_kept = set()  # (seat, talk) that the friend began while this trainer stood there
        self.fog_night = None  # (morning, clock) while she is there
        self.fog_grief = 0  # on the clock of the day: until then in any case, when she dies shortly before sunrise
        self.fog_soft = None  # after her death: (since when the two walk quietly, which line comes next)
        self.fog_more = [None, None]  # the step whose "talk more" is open
        self.fog_stroke = -9  # time of the last stroke, for the drawing
        self.fog_acts = {}  # what is shown just now: name -> its data and `at`, when it began
        self.fog_brought = 0  # who led the fox to the bridge
        self.fog_homing = None  # who has just brought it, while the ending waits for the friend's free hands
        self.fog_quiet = [-1, -1]  # until when the map keeps still for each trainer after an ending
        self.fog_settled = True  # the ending is read: she sleeps, or the fox has lain down
        self.fog_firsts = {}  # ticket -> whether this page of Weezing is the first meeting
        self.fog_pairs = {}  # ticket -> whether the friend stood beside when this talk opened
        self.init_fog_apart()
        self.init_fog_dream()

    def fog_seats(self):
        return [0] if self.solo else [0, 1]

    def fog_on(self):
        return self.tide_story['active'] and START in self.flags

    def fog_done(self):
        return self.flags.get(END) in (STRAIGHT, DETOUR)

    def fog_route(self):
        route = self.flags.get(ROUTE)
        return route if route in (STRAIGHT, DETOUR) else None

    def fog_locked(self):
        """The choice can no longer change: Weezing is down, or the first footprint was found."""
        return WON in self.flags or FOUND[0] in self.flags

    def fog_weezing_gone(self):
        """Weezing is beaten and has gone, or goes just now. It stays until the results are closed: both see it leave."""
        return WON in self.flags and not any(done and done.get('fogStory') == FADE for done in (*self.results, *self.closed))

    def fog_keeper_gone(self):
        return self.flags.get(END) == DETOUR

    def fog_waiting(self):
        """The story should start but has not. Let a held day finish first, and in solo play wait
        for a companion who is away.
        """
        return (self.tide_story['active'] and START not in self.flags and self.lake_roads_open()
                and not self.ch3_rival_away()
                and not any(self.ch4_holding(i) for i in self.fog_seats()))

    def fog_apart(self):
        """The two cannot see each other: the story runs, the talks are not both over, and both
        are in the woods.
        """
        return (self.fog_on() and THIN not in self.flags and not self.fog_crossing()
                and all(p['region'] == WOODS for p in self.players))


    def fog_met(self, i):
        """Which talk this trainer had."""
        return next((k for k, flag in HEARD.items() if self.flags.get(flag) == str(i)), None)

    def fog_cast(self):
        """(seat that met Weezing, seat that met the old woman); one who came alone met both."""
        lead = 1 if self.flags.get(HEARD[LEAD]) == '1' else 0
        both = HEARD[GRANNY] in self.flags and self.flags[HEARD[GRANNY]] == self.flags.get(HEARD[LEAD])
        return lead, lead if both else 1-lead

    def fog_lines(self, rows, me=0, both=True):
        """Who says it. Without the friend (fog_both) nobody speaks or acts for them: whoever is there says it, in
        other words where the line has a third part."""
        lead, comb = self.fog_cast() if both else (me, me)
        seat = {'me': 'AB'[me], 'lead': 'AB'[lead], 'comb': 'AB'[comb]}
        if not both:
            seat.update(A='AB'[me], B='AB'[me])
        name = self.players[lead].get('name') or '同伴'
        who = self.players[me].get('name') or '同伴'
        told = [(s, alone[0] if alone and not both else line) for s, line, *alone in rows]
        return self.tide_lines([(seat.get(s, s),
                                 line if type(line) is Line else say(line, lead=name, who=who)) for s, line in told])

    def fog_both(self, i, ticket):
        """Whether the friend is here too: on this map, near, connected and not in a battle. Settled when the page
        is first read, so its words do not change."""
        if ticket not in self.fog_pairs:
            self.fog_pairs = dict(list(self.fog_pairs.items())[-7:])
            self.fog_pairs[ticket] = self.solo or len(self.witnesses(i, TOGETHER)) == 2  # as far as talks open for both
        return self.fog_pairs[ticket]

    def fog_record(self, text):
        for i in self.fog_seats():
            self.record(i, text)
        self.want_save = True

    def fog_free(self, i):
        """Whether this trainer is in the woods with free hands, so that a dialogue can open."""
        return self.players[i]['region'] == WOODS and not self.busy(i) and not self.owes(i)

    def fog_tell(self, i, key):
        self.stop(i)
        self.fog_more[i] = None
        self.tide_open(i, key)

    def fog_follow(self):
        """Whom the mist fox follows: the one who found it, or the other when that one is
        elsewhere or disconnected.
        """
        if FOX not in self.flags or self.fog_done() or not self.fog_on():
            return None
        first = 1 if self.flags[FOX] == '1' and not self.solo else 0
        here = [i for i in ([0] if self.solo else [first, 1-first])
                if self.players[i]['region'] == WOODS]
        return next((i for i in here if not self.offline[i]), here[0] if here else None)

    def fog_hand_over(self, here):
        """Whoever leads the fox has put the controller down: it goes with the friend, who can still walk."""
        i = self.fog_follow()
        if i is None or self.solo or len(here) < 2 or self.fights[i] or awake(self, i) or not awake(self, 1-i):
            return
        self.flags[FOX] = str(1-i)
        self.want_save = True
        self.changes = [n+1 for n in self.changes]

    def fog_make_room(self):
        """Whoever waited on the very spot where the old woman sits takes a step aside, also with a page open: they
        would cover her in her own scene."""
        if self.fog_dream or not self.fog_on() or not self.fog_visible(BRIDGE):
            return
        from field.placing import way_to  # it needs the stories first
        her = SPOTS[BRIDGE]['x'], SPOTS[BRIDGE]['y']
        for i, p in enumerate(self.players):
            # A step aside that is under way counts, unless it ends on the ground kept free: anybody who talks to
            # her from her own place is sent right beside her (make_room), where the fox comes.
            aside = self.turn[i] and cell(self.turn[i][0]) not in BEFORE_HER
            if (p['region'] != WOODS or cell(p['pos']) != her or aside or self.fights[i] or p.get('ride')
                    or self.offline[i] and not self.solo):
                continue
            q = self.players[1-i]
            for spot in map(lambda c: center(*c), BESIDE_HER):
                way = way_to(p['pos'], spot, WOODS, self.walls(i, WOODS))
                if way and not (q['region'] == WOODS and dist(q['pos'], spot) < TILE):
                    self.turn_aside(i, way, center(*her))
                    break

    def fog_visible(self, k):
        if k == KNOCK or not self.fog_on():
            return False
        if k == LEAD:
            return True
        if k in STRAYS or k in TUFTS:
            return self.fog_task_open(k)
        if k == TAG:
            return self.fog_done()
        if k == GRANNY:
            return THIN not in self.flags
        if k == BRIDGE:
            # In the straight ending the old woman goes home with the fox after her sleep, and the
            # bridge is empty.
            # Once Celebi has brought the evening back, the fox moves into the society as well.
            return THIN in self.flags and (self.fog_stay or self.flags.get(END) != STRAIGHT and not self.fog_dreamt())
        if k == HOLLOW:
            return WON in self.flags and FOX not in self.flags
        if self.fog_route() != DETOUR or FOX in self.flags:
            return False
        return (k == PRINTS[0] or FOUND[0] in self.flags
                and (k == PRINTS[1] or FOUND[1] in self.flags))

    def fog_seat_visible(self, i, k):
        """While apart, each trainer can only find one talk: not the one the other is having, nor
        a second one after their own. Whoever stood there when the other came keeps it: nobody vanishes before their eyes.
        """
        if k in STRAYS or k in TUFTS:
            return self.fog_waits(i) and self.fog_met(i) == (LEAD if k in STRAYS else GRANNY)
        if k not in HEARD or THIN in self.flags:
            return True
        if self.fog_aside(i) == k or self.flags.get(HEARD[k]) == str(i):
            return True  # the view is showing the friend's side, or it is their own
        if (i, k) in self.fog_kept:
            return True
        return HEARD[k] not in self.flags and (self.fog_met(i) is None or self.fog_may_go(i))

    def fog_aside(self, i):
        """While reading "the other side": which place the view should show."""
        if not (self.panel[i] and self.panel[i][0] == ASIDE or self.fog_over is not None and i == 0):
            return None
        return LEAD if self.fog_met(i) == GRANNY else GRANNY

    def fog_spot(self, point):
        k = point['id']
        end = self.flags.get(END)
        dream = self.fog_dream if self.fog_dream and self.fog_dream['back'] else {}
        if k == LEAD and dream.get('kind') == FRONT:
            point.update(kind='story', form='', name='年幼的瓦斯弹', young=True, mood='past')
        elif k == BRIDGE and dream.get('kind') == EVENING:
            point.update(trainer=KEEPER_LOOK, name='栖婆婆', pose={'comb': 'comb', 'dawn': 'gone', 'forth': 'gone'}.get(dream['phase'], 'rest'))
            if dream['phase'] not in ('back', 'walk'):
                point['pet'] = 'hazefox'
        elif k == LEAD:
            left = self.fog_weezing_gone()
            point['reach'] = LEFT_REACH if left else LEAD_REACH
            fight = self.fog_route() == STRAIGHT and WON not in self.flags
            if not fight:
                point.update(kind='story')
            if left:
                point.update(form='', name='年幼的瓦斯弹')
            point['young'] = True
            # On guard, then it knows you; or it is gone, and later the smallest one stands guard
            # like it did.
            if left:
                point['mood'] = 'fade' if self.fog_showing('fade') else 'brave' if end and not self.fog_stay else 'left'
            else:
                point['mood'] = 'calm' if end and not self.fog_stay else 'guard'
        elif k == GRANNY:
            point.update(trainer=KEEPER_LOOK, pose='stand', tool=HEARD[GRANNY] not in self.flags)
        elif k == BRIDGE:
            point['reach'] = BRIDGE_REACH
            if not end or self.fog_stay:
                point.update(trainer=KEEPER_LOOK,
                             pose={STRAIGHT: 'sleep' if self.fog_settled else 'rest', DETOUR: 'gone'}.get(end, 'rest'))
            else:
                point['known'] = True
            if end:
                point['pet'] = 'hazefox'
                if self.fog_stay and not self.fog_settled:
                    point['waits'] = True  # it stands before her and listens for the comb
                point['leaf'] = LEAF in self.flags
                point['asks'] = any(q and q[0] == BRIDGE and self.fog_asks.get(q[1]) for q in self.panel)
            point['name'] = '桥头的雾面狐' if end == DETOUR else '栖婆婆'
        elif k in (HOLLOW, DITCH):
            point['form'] = 'hazefox'
        elif k in PRINTS:
            point['angle'] = 1.2 if k == PRINTS[0] else 2.0
        return point

    def fog_walls(self, z):
        """Nobody stands where the fox comes to her, or in front of the two, or walks into Weezing. Whoever is there
        already has the whole place open until they have left it: single cells would lock them in."""
        if z != WOODS or self.fog_dream or not self.fog_on():
            return ()
        taken = {cell(p['pos']) for p in self.players if p['region'] == WOODS}
        places = [BEFORE_HER] if self.fog_visible(BRIDGE) else []
        if not self.fog_weezing_gone():
            places.append(UNDER_IT)
        if self.fog_visible(HOLLOW):
            places.append({(SPOTS[HOLLOW]['x'], SPOTS[HOLLOW]['y'])})
        return frozenset().union(*(cells for cells in places if not cells & taken))

    def fog_decorate(self, i, spots):
        for s in spots:
            k = s['id']
            if k not in SPOT_KEYS:
                continue
            target = self.fog_target(i)
            s['done'] = k != target
            if k in STRAYS or k in TUFTS or k == KNOCK or k == TAG and self.seen[i].get(TAG):
                s.update(done=True, call=False, quiet=True, verb=VERBS[k[:7]], label=s['name'])
                continue
            s['call'] = k == target and self.fog_ready(i, k)
            s['quiet'] = True  # no "task done" sound after this step
            s['label'] = {LEAD: '看看幼崽' if self.fog_weezing_gone() else '和双弹瓦斯说话', GRANNY: '和老婆婆说话',
                          HOLLOW: '看看雾面狐', DITCH: '看看雾面狐', TAG: '看看这条沟',
                          BRIDGE: '看看雾面狐' if self.fog_keeper_gone() else '和栖婆婆说话'}.get(k, '看看脚印')

    def fog_ready(self, i, k):
        """Whether to show an exclamation mark: only where something can be done now, not while
        the one at the bridge is still waiting.
        """
        if k != BRIDGE:
            return True
        if FOX in self.flags:
            who = self.fog_follow()
            return who is not None and self.fog_near_bridge(who)
        return THIN in self.flags

    def fog_level(self, z):
        """How thick the story's mist is drawn: 2 while apart, 1 on the way in and while
        Weezing is on guard, 0 without.
        """
        if z != WOODS or not self.fog_on() or WON in self.flags:
            return 0
        return 1 if THIN in self.flags or self.fog_crossing() else 2

    def fog_view(self, i):
        z = self.players[i]['region']
        out = dict(apart=self.fog_apart(), fog=self.fog_level(z))
        if z == WOODS:
            out['misty'] = self.fog_stage_view(i)
        aside = self.fog_aside(i)
        if aside and z == WOODS:
            out['aside'] = [SPOTS[aside]['x'], SPOTS[aside]['y']]
        if self.fog_follow() is not None:
            # Combed, it waits on its feet until its trainer leads it away from where it was found.
            lead = self.players[self.fog_follow()]['pos']
            up = self.fog_combs() >= TANGLES and any(
                dist(lead, center(SPOTS[k]['x'], SPOTS[k]['y'])) < 4*TILE for k in (HOLLOW, DITCH))
            out['fox'] = dict(left=TANGLES-self.fog_combs(), stroke=self.now-self.fog_stroke < 1.2, up=up)
        return out

    def fog_combs(self):
        n = self.flags.get(COMBED)
        return int(n) if n in ('1', '2', '3') else 0

    def fog_mask(self, i, scene):
        """While apart, also hide what belongs to the friend in the scene: throws, fishing lines,
        marks. session.view hides the person.
        """
        if not self.fog_apart():
            return scene
        j = 1-i
        for key in ('events', 'lines', 'attend'):
            scene[key] = [None if n == j else v for n, v in enumerate(scene[key])]
        scene['trip']['marks'] = [None if n == j else v
                                  for n, v in enumerate(scene['trip']['marks'])]
        return scene

    def fog_target(self, i):
        """This trainer's next step in the woods."""
        if self.fog_done():
            return None if self.seen[i].get(TAG) or self.fog_stay and not self.fog_settled else TAG
        if not self.fog_on():
            return None
        if THIN not in self.flags:
            met = self.fog_met(i)
            if met:
                other = LEAD if met == GRANNY else GRANNY
                if self.fog_may_go(i) and HEARD[other] not in self.flags:
                    return other
                # Alone there is only one thing to do: to find the companion, who rings.
                return not self.solo and self.fog_task_near(i) or BELL
            left = [k for k in HEARD if HEARD[k] not in self.flags]
            return (left[-1] if i else left[0]) if left else BELL
        route = self.fog_route()
        if not route or FOX in self.flags:
            return BRIDGE
        if route == STRAIGHT:
            return HOLLOW if WON in self.flags else LEAD
        return next((k for k, flag in zip(PRINTS, FOUND) if flag not in self.flags), DITCH)

    def fog_goal(self, i):
        """After Lapras is safe the main story continues in the woods. Inside another chapter's
        zones that chapter's goal wins (signs.goal).
        """
        if self.fog_waiting():
            return ENTER
        if self.fog_on() and not self.fog_done():
            return self.fog_target(i)
        # What the men in black have dug is shown only while one is still in the woods, and not to somebody who has
        # gone on long ago: the way is open.
        here = self.players[i]['region'] == WOODS and BAY not in self.visited[i]
        if not (self.fog_done() and here):
            return None
        # Then the journal follows the wheel tracks to the sea. The only road there leads back over the bridge and
        # south from the lake, so it says that.
        return self.fog_target(i) or (SEA if self.seen[i].get(TAG) else None)

    def fog_goal_location(self, key):
        if key == ENTER:
            return dict(id=ENTER, name='湖东雾桥那头的雾林', z=WOODS, x=5, y=24)
        if key == SEA:
            return dict(id=SEA, name='海边，车辙去的方向。先过桥回湖边，再往南走', z=BAY, x=SEA_AT[0], y=SEA_AT[1])
        if key == BELL and self.fog_call:
            return dict(id=BELL, name='走散的同伴在敲铃，循着铃声去找', z=WOODS, x=self.fog_call[1][1], y=self.fog_call[1][2])
        if key == BELL:
            return dict(id=BELL, name='路边的雾铃，敲给走散的同伴听', z=WOODS, x=BELLS[0][1], y=BELLS[0][2])
        if key not in SPOT_KEYS:
            return None
        s = self.fog_spot(dict(SPOTS[key]))
        # This one line in the journal is enough to know what to do.
        met = [k for k in HEARD if HEARD[k] in self.flags]
        name = {LEAD: '守在林子中央的双弹瓦斯' if LEAD in met else '林子中央，那阵嗡嗡的声音',
                GRANNY: '林边，有人在喊谁的名字', TAG: '林子南边，雾漏走的地方',
                **dict.fromkeys(STRAYS, '飘远的小瓦斯弹，送它回去'), **dict.fromkeys(TUFTS, '树枝上的一撮毛，它从这儿走过'),
                HOLLOW: '往南的路露出来了，沿着它找雾面狐',
                PRINTS[0]: '水边的脚印，沿着它找雾面狐', PRINTS[1]: '下游的脚印，沿着它找雾面狐',
                DITCH: '脚印往南去了，沿着它找雾面狐'}.get(key, s['name'])
        if key == LEAD and self.fog_route() == STRAIGHT:
            name = '守在林子中央的双弹瓦斯，向它挑战'
        if key == BRIDGE:
            name = ('桥边，把雾面狐带给栖婆婆' if FOX in self.flags
                    else '桥边，和同伴商量走哪条路')
        return dict(id=key, name=name, z=s['z'], x=s['x'], y=s['y'])

    def fog_met_spot(self, i, key):
        """After inspect: the first time someone reaches Weezing or the old woman, that talk
        belongs to them.
        """
        if (THIN in self.flags or key not in HEARD or HEARD[key] in self.flags
            or self.fog_met(i) and not self.fog_may_go(i)):
            return
        p, s = self.players[1-i], SPOTS[key]
        if self.fog_seat_visible(1-i, key) and p['region'] == WOODS and dist(p['pos'], center(s['x'], s['y'])) < CLEAR:
            self.fog_kept.add((1-i, key))
        self.flags[HEARD[key]] = str(i)
        self.want_save = True

    def fog_talking(self):
        """Someone is still reading a talk, so the mist stays."""
        return any(self.panel[i] and self.panel[i][0] in (*HEARD, ASIDE)
                   and self.players[i]['region'] == WOODS and waits_for(self, i)
                   for i in self.fog_seats())

    def fog_first(self, ticket):
        """Whether this page is the first meeting. Settled when it is first read: the mist may thin while somebody
        still reads it, and the words stay."""
        if ticket not in self.fog_firsts:
            self.fog_firsts = dict(list(self.fog_firsts.items())[-7:])
            self.fog_firsts[ticket] = THIN not in self.flags
        return self.fog_firsts[ticket]

    def fog_switch(self, i):
        """Button that asks whether to take the other way, for both when a friend is there; none once it is
        final or while a battle runs. Never the first button: the usual key must not change the way.
        """
        return [] if self.fog_locked() or LEAD in self.busy_sites else [['change', '改主意，换一条路']]

    def fog_point(self, i, key, ticket):
        title, rows, buttons, form = '城外雾林', (), [], ''
        more = None
        route, end = self.fog_route(), self.flags.get(END)
        me = i
        if key == ENTER:
            title, rows = '湖东雾桥', ENTER_ALONE if self.seen[i].get(ENTER) == 2 else ENTER_LINES
        elif key == TAG:
            title = '新挖的沟'
            rows = TAG_LINES if self.told_long(i, 'fog_tag', ticket) else TAG_AGAIN
        elif key == THIN_TALK:
            rows = (*(FOUND_YOU if self.solo else ()), ('旁白', THIN_LINE))
        elif key == ASIDE:
            # The friend's side: the place I did not go to.
            me = 1-i
            other = self.fog_aside(i) or (LEAD if self.fog_met(i) == GRANNY else GRANNY)
            rows, more = ASIDE_LINES[other], other
        elif key == GRANNY:
            title, rows, more = '栖婆婆', GRANNY_LINES, GRANNY
        elif key == LEAD:
            title, form = '双弹瓦斯', 'weezing'
            if WON in self.flags:
                title, form = '年幼的瓦斯弹', 'koffing'
                rows = ((('旁白', '最小的那只瓦斯弹飘到了最前面，学着它的样子鼓起身子，把别的几只挡在后面。'),)
                        if end and not self.fog_stay else (('旁白', '几只年幼的瓦斯弹挤在一起。最前面的那个位置空着。'),))
            elif self.fog_more[i] == LEAD or self.fog_first(ticket):
                rows, more = LEAD_LINES, LEAD
            elif end:
                rows = (('旁白', '双弹瓦斯认出了你，没有再把小家伙们往身后拢。几只小的飘过来，绕着你转了一圈。'),)
            elif route == STRAIGHT:
                rows = (('双弹瓦斯', '还要过来？——孩子们，躲好。'),)
                if self.told_long(i, 'fog_guard', ticket):
                    rows = (('旁白', '双弹瓦斯把年幼的瓦斯弹护到身后。'),
                            ('双弹瓦斯', '冲我们来。——后面的，不许碰。'),
                            ('旁白', '赢了它，就不能再改走别的路了。'))
                buttons = [*self.fight_buttons(i), *self.fog_switch(i)]
            elif route == DETOUR:
                rows = (('双弹瓦斯', '狐狸往上游的水边去了。——绕着走，嘘，刚睡着。'),)
                buttons = self.fog_switch(i) and [['keep', '好，我们绕着走'], *self.fog_switch(i)]
            else:
                rows = (('双弹瓦斯', '桥边的雾让给你们了。——再往里不行，里头是孩子。'),)
        elif key == BRIDGE:
            title = '栖婆婆'
            if end == DETOUR:
                title, form = '雾面狐', 'hazefox'
                buttons = [['tap', '敲两下梳背']]
                if self.fog_can_dream(i, ticket):
                    rows, buttons = ASK_LINES, [[AGAIN, '让他们再见一面'], [STAY, '就这样陪陪它']]
                elif self.fog_stay:
                    rows, buttons = (('旁白', '雾面狐趴在婆婆脚边，下巴搁在她的鞋上。'), *self.fog_after(end)), []
                else:
                    rows = (('旁白', '雾面狐听出了你的脚步，走过来，把下巴搁在你的鞋上。'),)
            elif end:
                rows = (('旁白', '栖婆婆靠着桥栏睡得正香，雾面狐枕着她的膝盖，耳朵动了动。'), *self.fog_after(end))
            elif not route:
                title, rows, more = '桥边', ARGUE_LINES, BRIDGE
                if len(set(self.fog_cast())) == 1 or not self.fog_both(i, ticket):
                    more = None  # there is nobody to argue with
                buttons = [[STRAIGHT, '从中间过去。双弹瓦斯，我要挑战你。'], [DETOUR, '让它守着幼崽。我们沿脚印绕过去。']]
            elif FOX in self.flags:
                who = self.fog_follow()
                rows = (('旁白',
                         say('雾面狐还没到。等{name}把它带过来吧。', name=self.players[who].get('name') or '同伴'
                             if who is not None else '同伴')),)
            else:
                rows = (('旁白', '栖婆婆靠着桥栏，闭着眼睛歇着。你没有叫醒她。'),)
                buttons = self.fog_switch(i) and [['keep', '让她歇着'], *self.fog_switch(i)]
        elif key == CHANGE:
            title = '换一条路'
            rows = (('旁白', '已经说好从林子中间过去。现在要改主意吗？' if route == STRAIGHT
                     else '已经说好沿脚印绕过去。现在要改主意吗？'),)
            if route and self.fog_switch(i):
                buttons = [['keep', '不改，从中间过去'], ['switch', '改成沿脚印绕过去']]
                if route == DETOUR:
                    buttons = [['keep', '不改，沿脚印绕过去'], ['switch', '改成从中间过去']]
        elif key == FADE:
            title, rows = '双弹瓦斯', FADE_LINES
        elif key == HOLLOW:
            title, rows, form = '雾面狐', HOLLOW_LINES, 'hazefox'
            buttons = [['tap', '敲两下梳背']]
        elif key == PRINTS[0]:
            title, rows = '水边的脚印', PRINT0_LINES
            if FOUND[0] not in self.flags:
                buttons = [['follow', '绕到下游去找']]
        elif key == PRINTS[1]:
            title, rows = '下游的脚印', PRINT1_LINES
            if FOUND[1] not in self.flags:
                buttons = [['follow', '顺着脚印往南找']]
        elif key == DITCH:
            title, rows, form = '雾面狐', DITCH_LINES, 'hazefox'
            buttons = [['tap', '敲两下梳背']]
        elif key == GROOM:
            n = self.fog_combs()
            title, rows, form = '雾面狐', GROOM_LINES[n], 'hazefox'
            buttons = [['comb', '梳一下毛' if n == 0 else '再梳一下']] if n < TANGLES else []
        elif key == ENDING:
            title = '湖东雾桥'
            rows = DETOUR_END if end == DETOUR else STRAIGHT_END
            if self.fog_brought is not None and not self.solo:
                me = self.fog_brought  # both read the same: whoever is far away did not hand over the comb
            self.told_long(i, 'fog_ending', ticket)  # so the page tells when its last words are on the screen
        if more and self.fog_more[i] == key:
            rows = MORE[more]
        elif more:
            buttons = [*buttons, ['more', '再聊聊']]
        still = {'hush': STILL[end]} if key == ENDING else {}
        return self.story_panel(dict(ticket=ticket, id=key, title=title,
                                     text=self.fog_lines(rows, me, self.fog_both(i, ticket)), buttons=buttons, form=form,
                                     level=0, **still))

    def fog_after(self, end):
        """What is said when somebody comes to the two once more, after the ending."""
        hair = HAIR_END[end] if len(self.flags.get(HAIR, '')) == len(TUFTS) else ()
        return (*hair, *MORE[end])[:2]

    def fog_hushed(self, i):
        """The last words of an ending and the quiet after them, for this trainer alone: how long the friend reads
        holds up nobody. The map shows no marks and takes no press (web/fog_dream.js)."""
        if self.panel[i] and self.panel[i][0] == ENDING:
            self.fog_quiet[i] = self.now+QUIET
        return self.now < self.fog_quiet[i] and self.fog_near_bridge(i)

    def fog_holds(self, i):
        """Under the white, and in the quiet after an ending: nobody walks and no news opens. Never while there is
        still something to read, or nobody could close it."""
        if self.panel[i] or self.offline[i] and not self.solo:
            return False
        return self.fog_swept(i) or self.fog_led(i) or self.fog_hushed(i)

    def fog_resolve(self, i, key, cmd):
        p = self.players[i]
        if p['region'] != WOODS:
            return
        if cmd == 'more':
            self.fog_more[i] = key
            return self.tide_open(i, key)
        if key == GROOM and cmd == 'comb':
            return self.fog_groom(i)
        if key == CHANGE:
            return self.fog_choose(STRAIGHT if self.fog_route() == DETOUR else DETOUR) if cmd == 'switch' else None
        if key not in SPOT_KEYS:
            return
        s = SPOTS[key]
        reach = TOGETHER if key == BRIDGE else LEAD_REACH if key == LEAD else 46
        if not self.fog_visible(key) or dist(p['pos'], center(s['x'], s['y'])) > reach:
            return
        if cmd == 'change':
            return self.tide_open(i, CHANGE)
        if cmd in (STRAIGHT, DETOUR):
            return self.fog_choose(cmd)
        if key == BRIDGE and cmd in (AGAIN, STAY):
            return self.fog_dream_chosen(i, cmd)
        if cmd in ('fight', 'coop'):
            return self.story_fight(i, LEAD, cmd == 'coop')
        if key in PRINTS and cmd == 'follow':
            flag = FOUND[PRINTS.index(key)]
            self.flags[flag] = '1'
            self.fog_record('脚印在水边断了，得去下游接上。' if key == PRINTS[0] else '脚印往南边的浅沟去了。')
        elif key in (HOLLOW, DITCH) and FOX not in self.flags:
            self.flags[FOX] = str(i)
            self.fog_record(LOGS[FOX])
            for j in self.fog_seats():
                same = self.panel[j] and self.panel[j][0] == key
                if (j == i or same or self.fog_free(j)
                    and dist(self.players[j]['pos'], p['pos']) <= TOGETHER):
                    self.fog_tell(j, GROOM)
        elif key == BRIDGE and cmd == 'tap':
            for j in self.witnesses(i):
                self.notice(j, '两声轻响。雾面狐抬起头，往声音这边挪了挪，又趴下了。', 'step')

    def fog_groom(self, i):
        """One stroke of the comb; panels of both trainers move on together."""
        if self.fog_follow() is None or self.fog_combs() >= TANGLES:
            return
        self.flags[COMBED] = str(self.fog_combs()+1)
        self.fog_stroke = self.now
        self.want_save = True
        for j in self.fog_seats():
            if j == i or self.panel[j] and self.panel[j][0] == GROOM:
                self.tide_open(j, GROOM)

    def fog_choose(self, route):
        """One decision for both, held by both when they are together (JOINT), and the same step
        on the other screen closes.
        """
        if (self.fog_locked() or LEAD in self.busy_sites or self.fog_route() == route
            or THIN not in self.flags):
            return
        self.flags[ROUTE] = route
        self.fog_record(LOGS[route])
        self.announce(say('{what}{until}', what=LOGS[route], until=UNTIL[route]))
        for i in self.fog_seats():
            if self.panel[i] and self.panel[i][0] in (BRIDGE, LEAD, CHANGE):
                self.panel[i] = None
                self.changes[i] += 1

    def fog_after_trial(self, trial, outcome):
        if trial.site.get('id') != LEAD or outcome in ('retreat', 'error'):
            return
        done = [self.results[seat] for seat in trial.seats if self.results[seat]]
        if outcome != 'A':
            for result in done:
                result['fogStory'] = LEAD
            return
        if WON not in self.flags:
            self.flags[WON] = '1'
            self.fog_record(LOGS[WON])
            if not trial.coop and not self.solo:
                self.notice(1-trial.host, LOGS[WON])
        for result in done:
            result['fogStory'] = FADE

    def fog_come_home(self, i, who):
        """Trainer i has gone up to her with the fox beside `who`. The last scene waits for a friend who is busy, and
        whoever is far away in the woods comes over (field/staging.py)."""
        self.panel[i] = None
        self.changes[i] += 1
        self.fog_homing = who
        if not self.fog_begin_ending():
            self.notice(i, say('等{name}忙完，就一起把它带到婆婆身边。', name=self.partner_name(i)))

    def fog_begin_ending(self):
        """True once the last scene has begun."""
        who = self.fog_homing
        if who is None:
            return False
        if self.fog_done() or self.fog_follow() is None or self.players[who]['region'] != WOODS:
            self.fog_homing = None  # they have gone away again: it begins when somebody goes up to her
            return False
        seats = self.gather_scene('fog_home', WOODS, HOME_CAST)
        if not seats:
            return False
        self.fog_homing, self.fog_brought = None, who
        self.fog_finish(seats)
        return True

    def fog_home_cast(self):
        """She and the fox, for as long as they are at the bridge."""
        return HOME_CAST if self.fog_stay and not self.fog_dream else None

    def fog_attends(self, i):
        """The last words and the quiet are about her and the fox, and so is whatever is read beside them then:
        partners keep clear of the two (Placing.attention)."""
        panel = self.panel[i]
        if not self.fog_home_cast() or not (panel and self.location(panel[0], WOODS) is None or self.fog_hushed(i)):
            return None
        p, fox = self.players[i], center(8, 22)
        return fox if p['region'] == WOODS and dist(p['pos'], fox) < 5*TILE else None

    def fog_mourns(self):
        """The rest of the day on which she died, wherever they are: no jokes and no games (tense, for every zone)."""
        return self.mourning(WOODS) or self.life.offset+self.now < self.fog_grief

    def fog_at_her_place(self):
        """The day after, beside the place where she sat: small talk about something else ("I thought something was
        different") would sound as if it were about her."""
        from activities.bond import MOURNED  # which imports the stories
        s = SPOTS[BRIDGE]
        return self.flags.get(MOURNED+REGION_IDS[WOODS]) == str(self.egg_morning()-1) and any(
            p['region'] == WOODS and dist(p['pos'], center(s['x'], s['y'])) < NEAR_HER for p in self.players)

    def fog_night_over(self):
        """The first morning after the ending: she is no longer there. Never before the eyes of anybody: in a night
        slept through, or as soon as nobody is near."""
        from activities.life import HOUR  # which imports the stories
        clock, (morning, before) = self.life.offset+self.now, self.fog_night
        self.fog_night = morning, clock
        if self.egg_morning() <= morning:
            return False
        s = SPOTS[BRIDGE]
        return clock-before > HOUR or not any(
            p['region'] == WOODS and not self.offline[i] and dist(p['pos'], center(s['x'], s['y'])) < SIGHT
            for i, p in enumerate(self.players))

    def fog_walk_softly(self):
        """One quiet line on that day, and no more."""
        if self.fog_soft is None:
            return
        (since, line), gap = self.fog_soft, self.bond_gap()
        if not self.fog_mourns():
            self.fog_soft = None
        elif (not (self.at_ease(0) and self.at_ease(1)) or gap is None or gap > 4*TILE
                or dozes(self, 0) or dozes(self, 1)):  # nobody answers themselves (speak_up)
            self.fog_soft = self.now, line
        elif self.now-since > SOFTLY*(line == 0) and not any(self.speech):
            self.speak_up(1-line, WALK_SOFTLY[line])
            self.fog_soft = None if line else (self.now, 1)

    def fog_finish(self, seats):
        """Back at the bridge with the fox: the ending depends only on the chosen way and is
        settled once. seats: who sees it now; a friend who is still busy reads it afterwards.
        """
        end = DETOUR if self.fog_route() == DETOUR else STRAIGHT
        self.flags[END] = end
        self.fog_stay, self.fog_settled = True, False
        self.fog_night = self.egg_morning(), self.life.offset+self.now
        if end == DETOUR:
            from activities.life import HOUR
            self.mourn(WOODS)
            self.fog_grief = self.life.offset+self.now+LEAST*HOUR
            self.fog_soft = self.now, 0
        self.fog_act('home', seat=self.fog_brought)
        self.fog_record(END_LOGS[end])
        # Both read it together, also who stood far off in the woods; nobody is told the end before.
        for i in self.fog_seats():
            if i in seats:
                self.stop(i)
                self.fog_more[i] = None
                self.open_talk(i, ENDING)
            else:
                self.notice(i, say('{name}把雾面狐带回桥边了。', name=self.partner_name(i)))

    def fog_settle(self):
        """The picture follows the words: she falls asleep, or the fox lies down, on their last page."""
        if self.fog_stay and not self.fog_settled:
            reading = any(self.panel[i] and self.panel[i][0] == ENDING or self.owes(i, ENDING)
                          for i in self.fog_seats() if waits_for(self, i))
            told = any(q and q[0] == ENDING and self.at_end[i] and self.at_end[i][0] == q[1] for i, q in enumerate(self.panel))
            if not reading or told or self.now-self.fog_acts.get('home', dict(at=-99))['at'] > SETTLES:
                self.fog_settled = True
                self.fog_act('settle')

    # ---- What is shown just now ----
    def fog_act(self, name, **data):
        self.fog_acts[name] = dict(data, at=round(self.now, 2))

    def fog_showing(self, name):
        act = self.fog_acts.get(name)
        return bool(act and self.now-act['at'] < SHOWS[name])

    def fog_stage_view(self, i):
        self.fog_acts = {k: a for k, a in self.fog_acts.items() if self.now-a['at'] < SHOWS.get(k, 3)+1}
        out = dict(t=round(self.now, 2), acts=self.fog_acts)
        if self.fog_dream:
            out['dream'] = self.fog_dream_view()
        if self.fog_parting:
            out['part'] = {str(n): 'rise' if self.now-at < COVER+HOLD else 'lift' for n, at in self.fog_parting.items()}
        if self.fog_arrives(i) or self.fog_led(i):
            out['arrive'] = True
        if self.fog_hushed(i):
            out['hush'] = True
        if self.fog_rung:
            out['rung'] = [round(self.fog_rung[0], 2), self.fog_rung[1]]
        return out

    def fog_near_bridge(self, i):
        s, p = SPOTS[BRIDGE], self.players[i]
        return p['region'] == WOODS and dist(p['pos'], center(s['x'], s['y'])) <= TOGETHER

    def fog_inspected(self, i, key):
        """What follows after inspect opened a panel."""
        self.fog_more[i] = None
        self.fog_met_spot(i, key)
        if key != BRIDGE or self.fog_done():
            return
        if FOX in self.flags:
            who = self.fog_follow()
            if who is not None and self.fog_near_bridge(who):
                self.fog_come_home(i, who)
        elif not self.fog_route():
            # Together again: a friend nearby with free hands listens too.
            for j in self.fog_seats():
                if j != i and self.fog_near_bridge(j) and self.fog_free(j):
                    self.fog_tell(j, BRIDGE)

    def tick_fog(self):
        here = [i for i in self.fog_seats() if self.players[i]['region'] == WOODS
                and not self.offline[i]]
        if (self.fog_stay
            and (not here or self.fog_night_over()
                 or any(self.players[i]['region'] in (HARBOR, HALL) for i in self.fog_seats()))):
            self.fog_stay = False
        self.fog_begin_ending()
        self.fog_settle()
        self.fog_walk_softly()
        self.fog_make_room()
        blink = self.fog_blink()
        for i in self.fog_seats():
            self.fog_hushed(i)
        if not here:
            return
        if self.fog_waiting():
            self.flags[START] = '1'
            self.fog_record(LOGS[START])
        if self.fog_done() and not blink:
            self.fog_notice_tag(here)
        if not self.fog_on() or self.fog_done():
            return
        # The story keeps stopping for talks here, so aggressive wild partners do not attack;
        # players can still start battles themselves.
        for i in here:
            self.grace[i] = max(self.grace[i], self.now+1)
        self.fog_hand_over(here)
        if self.fog_meet is not None and self.fog_found():
            self.fog_meet = None
            if self.fog_free(0):
                self.fog_tell(0, THIN_TALK)
        if THIN in self.flags:
            return self.fog_see_again(here)
        if not (self.solo and self.fog_met(0) and self.fog_free(0)):
            self.fog_over = None
        if self.fog_apart() and self.invite:
            self.invite = None
        if self.fog_mate_at is None:
            self.fog_mate_at = [self.now, self.now]
        if blink and not any(ENTER in row for row in self.seen):
            return
        self.fog_part(here)
        for i in here:
            self.fog_mate_at[1-i] = self.now
            if ENTER not in self.seen[i] and self.fog_free(i):
                # 1: the two came in together, 2: one without the other
                self.seen[i][ENTER] = 1 if self.solo or len(here) == 2 and not any(HEARD[k] in self.flags for k in HEARD) and (
                    ENTER not in self.seen[1-i] or self.seen[1-i][ENTER] == 1) else 2
                self.seen[i]['fog_due'] = 1
                self.want_save = True
                self.fog_tell(i, ENTER)
        if not self.solo:
            self.tick_fog_apart(here)
        if self.fog_talking() and not self.fog_read_enough():
            return
        if all(flag in self.flags for flag in HEARD.values()):
            self.flags[THIN] = '1'
            self.fog_record(THIN_LINE)
            if self.solo and self.players[0]['region'] == WOODS:
                self.changes[0] += 1
                return self.fog_come_back()
            for i in self.fog_seats():
                self.changes[i] += 1
                if self.fog_free(i):
                    self.fog_tell(i, THIN_TALK)
                else:
                    self.notice(i, THIN_LINE)
            return
        if self.solo and self.fog_met(0) and self.fog_free(0):
            # The companion took the other way and rings; whoever has found her by ear sees what happened there.
            if self.fog_over is None and not self.fog_listen() or not self.fog_go_over():
                return
            self.fog_over = self.fog_call = None
            left = next(k for k in HEARD if HEARD[k] not in self.flags)
            self.fog_tell(0, ASIDE)
            self.flags[HEARD[left]] = '1'
            self.want_save = True

    def fog_notice_tag(self, here):
        """Whoever comes near the new ditch after the ending sees the tag."""
        for i in here:
            if self.reads(i, TAG) or self.has_read(i, TAG):
                self.seen[i].setdefault(TAG, 1)
        if any(self.attends(i, TAG) and waits_for(self, i) for i in here):
            return  # one talk for both (field/both.py)
        for i in here:
            if (not self.seen[i].get(TAG) and self.fog_tag_near(i) and self.fog_free(i) and not self.fog_dream
                and not self.players[i].get('ride')):
                self.seen[i][TAG] = 1
                self.want_save = True
                return self.fog_tell(i, TAG)

    def fog_tag_near(self, i, cells=3.5):
        p = self.players[i]
        return p['region'] == WOODS and dist(p['pos'], center(SPOTS[TAG]['x'], SPOTS[TAG]['y'])) < cells*TILE


def visible_to(field, i, key):
    # While the pair is separated in the misty woods, each trainer can reach only one meeting.
    return field.fog_seat_visible(i, key)


def misty(field, i):
    """The two have not found each other yet: each meeting is told once, before that."""
    return THIN not in field.flags


def from_the_start(field, i):
    """Not at the lines behind "talk more"."""
    field.fog_more[i] = None


EPISODE = Episode(
    'fog', FogStory,
    register=register,
    places=frozenset(SPOT_KEYS),
    talks=frozenset(STORY),
    once={
        ENTER: Once(both=False, still=misty),
        ASIDE: Once(both=False, still=lambda f, i: not f.fog_done(), ready=from_the_start),
        **{key: Once(both=False, first=lambda f, i, ticket: misty(f, i), still=misty, ready=from_the_start) for key in HEARD},
        THIN_TALK: Once(still=lambda f, i: not f.fog_route()),
        FADE: Once(still=lambda f, i: FOX not in f.flags, mark='fogStory', cast=lambda f, i: FADE_CAST),
        GROOM: Once(still=lambda f, i: f.fog_follow() is not None),
        ENDING: Once(ready=from_the_start, cast=lambda f, i: f.fog_home_cast()),
        TAG: Once(first=lambda f, i, ticket: f.tells_long(ticket), near=lambda f, i: f.fog_tag_near(i, 9)),
    },
    again={
        BRIDGE: 'the two talk there until the way is chosen',
        CHANGE: 'a question at the bridge and at Weezing',
    },
    visible=lambda f, key: f.fog_visible(key),
    visible_to=visible_to,
    point=lambda f, point: f.fog_spot(point),
    opened=lambda f, i, key: f.fog_inspected(i, key),
    panel=lambda f, i, key, ticket: f.fog_point(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.fog_resolve(i, key, cmd),
    touch=lambda f, i, key: f.fog_touch(i, key),
    actions_here=lambda f, i, z: f.fog_dream_buttons(i, z),
    act=lambda f, i, action, value: (f.fog_swept(i) or f.fog_arrives(i)) and action not in READS or f.fog_dream_act(i, action, value),
    holds=lambda f, i: f.fog_holds(i),
    attends=lambda f, i: f.fog_attends(i),
    tense=lambda f, z: f.fog_mourns() or z == WOODS and f.fog_at_her_place(),
    stage=lambda f, i: f.fog_hushed(i) and f.fog_home_cast() or None,  # the quiet after the last words
    bars=lambda f, i, gate: bool(f.fog_dream_role(i)),
    seated=lambda f, i: f.fog_dream_still(i) or f.fog_swept(i) or f.fog_arrives(i),
    eggs=EGGS,
    start=lambda f: f.init_fog(),
    walls=lambda f, z: f.fog_walls(z),
    tick=lambda f, dt: f.tick_fog() or f.tick_fog_dream(dt),
    after_battle=lambda f, trial, outcome: f.fog_after_trial(trial, outcome),
    results={'fogStory': lambda f, i, key: fades(f, i, key)},
    view=lambda f, i, z: f.fog_view(i),
    decorate=lambda f, i, spots: f.fog_decorate(i, spots),
    escort=lambda f: None if f.fog_follow() is None else ['hazefox', f.fog_follow()],
    # After Lapras is safe the main story continues in the misty woods. There it comes before
    # chapter four, and at the lake before the lighthouse errand; other chapter zones still show
    # their own goal first.
    goal=lambda f, i, home: f.fog_goal(i) if home in (LAKE, WOODS) else None,
    later_goal=lambda f, i: f.fog_goal(i),
    goal_location=lambda f, i, key: f.fog_goal_location(key),
    cards=CARDS)
