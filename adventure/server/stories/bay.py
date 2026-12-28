"""Shipwreck bay: Gyarados burns the fishing village because its children were taken.
Progress is in the shared flags. Momentary things such as scenes, the beam or men walking off only
exist in memory; after loading or reconnecting the story continues from the last step in flags.
Every action carries a server time (at) and the client draws by the same clock, so both players
and anyone who reconnects see the same beam.
Each talk has at most three lines, and the rest is behind "talk more"; pictures and the goal are
enough to know where to go without reading.
"""
from i18n import say
from field.awake import dozes
from stories.bay_brigade import EGGS, BayBrigade
from stories.bay_data import (ASK, AUNT, BAY, BEFORE, BELL, BLINK, BOX, BUILT, BYE, CALLS_FROM, CARDS, CARP,
                              CARP_LEVEL, CARP_REACH, COOL, DAMAGE, DAY, DOUSED, DOWN, EAST,
                              ELDER, FAREWELL, FIRE, FREE, GIVEN, GYARADOS, HOLD, HOME,
                              HOMECOMING, HOUSES, HOUSE_NAME, INTRO, JOINED, LAMP, LANES, LIVED_IN, LIZI,
                              LOOKED, LOOKS, LOST, LOST_LINES, MAN, MAST, MET, MORNING_WALK, NIGHT_WORK, NORTH, PAIL, PANELS, PARTING, PATCH, PHOTO,
                              PLACE, QUIET, RAIN, RAINED, REPAIR, SCENES, SITES, SLEPT, STORY, TALK, TRIED, TUGS,
                              VILLAGERS, WAIT_AT, WALLS, WAS_BUILT, WATERED, WATER_REACH, WEST, WON, WORKS)
from stories.bay_folk import HOSTS_AT, KEYS, REFUGE, BayFolk
from stories.bay_ground import BayGround
from stories.bay_scenes import BayScenes, bay_hush
from stories.bay_talks import BayTalks
from stories.episode import Episode, Once
from stories.homes_data import HOSTS
from world.places import SPOTS
from world.regions import TILE, TOWN, VILLAGE_PIER, cell, center


LAMPLIGHT = 'lamplight'  # Ampharos below the lighthouse (stories/lamplight.py)


def register(places):
    """Register the places. The positions follow regions.village."""
    spot = places.spot
    places.STEPS['bay'] = list(SITES)
    places.HELP['bay'] = SITES
    # One board before the end, so that the dialogue box does not cover whoever talks to it.
    spot(GYARADOS, BAY, *VILLAGE_PIER[-2], '暴鲤龙', 'boss', 'gyarados', 11, terrain='water',
         ally='cloyster', no_catch=True, join_capped=True)
    spot(WEST, BAY, 19, 34, '西滩的渔网', 'gym_staff', 'houndour', 9, bench=['koffing'], bench_level=8,
         prize=0, foe='黑衣人', stands=((19, 35), (18, 35), (20, 35)))
    spot(MAST, BAY, 39, 39, '断桅下的铁笼', 'gym_staff', 'golbat', 9, bench=['ekans'], bench_level=8,
         prize=0, foe='黑衣人')
    spot(EAST, BAY, 59, 38, '东岸的木桶', 'gym_staff', 'houndoom', 10, bench=['weezing'], bench_level=9,
         prize=0, foe='黑衣人头目')
    spot(AUNT, BAY, 42, 30, '海生婶', 'story')
    spot(MAN, BAY, 50, 33, '阿满', 'story')
    spot(ELDER, BAY, 54, 32, '老船工', 'story')
    spot(FIRE, BAY, 46, 32, '路口的小火', transient=True)
    spot(PATCH, BAY, 50, 24, '菜地', transient=True)
    spot(CARP, BAY, 46, 36, '小鲤鱼王', 'story', 'magikarp', CARP_LEVEL, transient=True)
    for key, name, at in zip(HOUSES, HOUSE_NAME,
                             ((45, 29), (51, 29), (57, 29), (43, 36), (59, 35))):
        spot(key, BAY, *at, name, transient=True)
    for key, home, at in zip(KEYS, HOSTS_AT, REFUGE):
        spot(key, BAY, *at, HOSTS[home][3], 'story')
    spot(BOX, HOLD, 1, 6, '木箱')
    spot(BELL, HOLD, 9, 6, '铜钟')


class BayStory(BayScenes, BayTalks, BayFolk, BayBrigade, BayGround):
    def init_bay(self):
        self.bay_scene = None  # scene: dict(kind, at, seats)
        self.bay_beam = None  # the current beam: dict(n, at, lane, charge, sweep, px)
        self.bay_beams = 0
        self.bay_houses = None  # how the houses look now; None = derive from progress
        self.bay_house_at = [0]*5
        self.bay_push = [None, None]  # being pushed: (start time, from, to)
        self.bay_walk = [None, None]  # on the way to the pier in a scene: [way, pace]
        self.bay_safe = [0, 0]  # no further push before this time
        self.bay_hit = [None, None]  # last time hit (the client draws the splash)
        self.bay_guarded = [0, 0]  # cooldown of the hint at the pier
        # beaten men: None = still standing and talking, a number = when they started to walk off
        self.bay_leave = {}
        self.bay_freed = {}  # places just freed: time
        self.bay_work = {}  # progress of the work: {place: [presses, time of the last one]}
        self.bay_mode = [None, None]  # this page is first / more ("talk more") / None
        self.bay_feed = self.bay_pet = None  # last time the Magikarp was fed / Gyarados was petted
        self.bay_step = None  # step of the farewell (see tick_bay_after)
        self.bay_since = None  # waiting for both players to finish reading, since when
        self.bay_shower = 0  # rain until
        self.bay_ask = None  # -1: the second beam is still to be watched; None: not looked yet
        self.bay_away = [False, False]  # left the bay since the farewell
        self.bay_empty = ''  # 'away': everyone has been on another map since the farewell; 'slept': a night in a room
        self.bay_seen_on = None  # (day, hours) when somebody was last out of doors here
        self.bay_thirst = [0, 0]  # 1: waits beside the straw to put it out (bay_brigade.py)
        self.bay_watched = False  # whether a trainer is out of doors here
        self.bay_blink = None  # when the picture last went black before sunrise
        self.bay_apart = 0  # mornings since the last time, for what is said on coming back
        self.bay_gather = None  # since when somebody waits by the pier for the friend
        self.bay_left = None  # when Gyarados agreed to come along
        self.init_bay_folk()
        self.init_bay_ground()

    def bay_rescued(self):
        return sum(k in self.flags for k in SITES)

    def bay_cleared(self):
        return self.bay_rescued() == len(SITES)

    def bay_calm(self):
        return GYARADOS in self.flags

    def bay_over(self):
        """The old photo in the wreck says where to go next, so the bay is not over without it."""
        return self.bay_calm() and PHOTO in self.flags

    def bay_legacy(self):
        """A save solved under the older story: the village is simply repaired, and no scenes are
        replayed.
        """
        return self.bay_calm() and DAY not in self.flags

    def bay_phase(self):
        """before (not entered), burn (rescuing), ready (all three rescued), rain (won, no
        farewell yet), calm (afterwards).
        """
        if self.bay_calm():
            return 'calm' if self.bay_legacy() or BYE in self.flags else 'rain'
        if self.bay_cleared():
            return 'ready'
        return 'burn' if MET in self.flags else 'before'

    def bay_seats(self):
        return [0] if self.solo else [0, 1]

    def bay_here(self):
        return [i for i in self.bay_seats() if self.players[i]['region'] == BAY
                and not self.offline[i]]

    def bay_occupied(self, i):
        # Do not interrupt someone riding on the water; the scene waits until they are ashore.
        return bool(self.fights[i] or self.results[i] or self.panel[i] or self.owes(i) or self.life.talk[i]
                    or self.life.lines[i] or self.players[i].get('ride'))

    def bay_note(self, text):
        for seat in self.bay_seats():
            self.record(seat, text)
        self.want_save = True

    def bay_days(self):
        """How far the village has come since the fire, in steps of the work (BUILT). It is not the calendar:
        everything that looks different on a later day goes by it, and it grows by the nights that pass (bay_works). Saves solved under the older story count as many."""
        if self.bay_legacy():
            return 99
        try:
            return int(self.flags.get(BUILT, 0))
        except (TypeError, ValueError):
            return 99

    def bay_works(self):
        """Every night that passes is one step of the work, wherever the trainers are and whether they sleep. It is
        never done before their eyes: whoever comes back or wakes up finds it. Before somebody who is up and about it
        is done in the dark, between NIGHT_WORK hours, while no hut is in the picture, or at the end of that time
        while the whole picture is black for a moment (BLINK, drawn by overlay in web/bay.js)."""
        if self.bay_phase() != 'calm' or self.bay_legacy():
            return
        from activities.life import HOUR  # which imports the stories
        today, hour = self.life.day(self.now-NIGHT_WORK[0]*HOUR), self.life.hour(self.now)
        up = [i for i in self.bay_here() if not dozes(self, i)]
        if not up:
            self.bay_watched = False
            return
        try:
            nights = max(0, today-int(self.flags[LOOKED].split(':')[0]))
        except (KeyError, ValueError):
            nights, self.flags[LOOKED] = 0, str(today)
        back, self.bay_watched = not self.bay_watched, True
        if back:
            self.bay_apart = nights
        dark = NIGHT_WORK[0] <= hour < NIGHT_WORK[1]
        seen = not back and any(self.bay_sees_huts(i) for i in up)
        if not nights or dark and seen:
            return
        if seen and hour < MORNING_WALK and self.bay_days() < max(REPAIR):
            if self.bay_blink is None or self.now-self.bay_blink > 5:
                self.bay_blink = self.now
            if self.now-self.bay_blink < BLINK:
                return
        self.flags[LOOKED] = str(today)
        self.want_save = True
        if self.bay_days() < max(REPAIR):
            self.flags[BUILT] = str(min(max(REPAIR), self.bay_days()+nights))
            self.bay_houses = self.bay_things = None
            # Who is up at the end of the night sees the people walk; else everybody is at their place already.
            self.bay_settled = not back and hour < MORNING_WALK and self.bay_settled

    def bay_sees_huts(self, i):
        """Whether a hut may be in the picture of this trainer."""
        x, y = self.players[i]['pos']
        return any(abs(SPOTS[k]['x']*TILE-x) < 16*TILE and abs(SPOTS[k]['y']*TILE-y) < 11*TILE for k in HOUSES)

    def bay_offer(self):
        """Gyarados waits by the pier and is willing to come along, until someone accepts."""
        return (HOME in self.flags and self.bay_phase() == 'calm'
                and not self.shared_story_claimed(GYARADOS))

    def bay_child(self):
        """Current form of the little Magikarp travelling with the team, or '' without one."""
        return next((m['form'] for book in self.books for m in book if m.get('bond') == CARP), '')

    def migrate_bay(self):
        """Old saves: Gyarados beaten or caught counts as solved. With only a few nets untied, the
        new story starts from the beginning.
        """
        if GYARADOS in self.flags or MET in self.flags:
            if DAY in self.flags and BUILT not in self.flags:  # from before the work went by visits
                try:
                    days = max(0, self.life.day(self.now)-int(self.flags[DAY]))
                except (TypeError, ValueError):
                    days = max(REPAIR)
                done = HOME in self.flags and SLEPT not in self.flags
                self.flags[BUILT] = str(max(REPAIR) if done else WAS_BUILT[min(days, len(WAS_BUILT)-1)])
            return
        if any(row.get(GYARADOS) == '胜利' or 'caught:'+GYARADOS in row for row in self.seen) or any(
                m.get('bond') == GYARADOS for book in self.books for m in book):
            self.flags[GYARADOS] = '暴鲤龙让开航道。小鱼跟在它身后。'

    def bay_target(self):
        """How the houses should look for the current progress. Pictures, words, doors and the people who
        live there all go by this one answer (bay_state)."""
        if self.bay_phase() == 'before':
            return list(BEFORE)
        if self.bay_calm() and (RAIN in self.flags or self.bay_legacy()):
            day = self.bay_days()
            looks = [WORKS[max(0, min(len(WORKS)-1, day-n+len(WORKS)-1))] for n in REPAIR]
            return ['whole' if self.bay_saved(k) == 'whole' else 'fixed' if look == 'fixed' else
                    self.bay_saved(k) or look for k, look in enumerate(looks)]
        return [self.bay_saved(k) or ('burning' if state == 'collapsed' and self.bay_waits(k) else state)
                for k, state in enumerate(DAMAGE[self.bay_rescued()])]

    def bay_state(self, n):
        if self.bay_houses is None:
            self.bay_houses = self.bay_target()
        return self.bay_houses[n]

    def bay_lived_in(self, n):
        """Whether hut n has a roof and an open door again."""
        return self.bay_calm() and not self.bay_burning() and self.bay_state(n) in LIVED_IN

    def bay_set_house(self, n, state):
        if self.bay_state(n) != state:
            self.bay_houses[n] = state
            self.bay_house_at[n] = self.now

    def bay_burning(self):
        """Whether fires burn: from entering the village until the rain."""
        return self.bay_phase() in ('burn', 'ready') or (
            self.bay_calm() and not self.bay_legacy() and RAIN not in self.flags)

    def bay_flat_free(self):
        """The clam flat lies beside the first net: nobody digs there before that is settled."""
        return WEST in self.flags or self.bay_calm()

    def bay_tense(self):
        """From the first smoke until the farewell nobody makes small talk or fishes here."""
        return self.bay_phase() != 'calm'

    def bay_visible(self, key):
        phase = self.bay_phase()
        if key in KEYS:
            return not self.bay_indoors(KEYS.index(key))
        if key == GYARADOS:
            # Nobody can get near it before all rescues; and once a player of an old save caught
            # it, it is no longer in the sea.
            return phase in ('ready', 'calm') and not self.shared_story_claimed(GYARADOS)
        if key in SITES:
            return key not in self.flags and not self.bay_calm()
        if key == FIRE:
            return self.bay_burning() and DOUSED not in self.flags
        if key == CARP:
            return phase == 'calm'
        if key == PATCH:
            return phase == 'calm'
        if key in HOUSES:
            # A hut with a roof can be entered; its door takes over (stories/homes.py).
            return not self.bay_lived_in(HOUSES.index(key))
        return True

    def bay_stand(self, key):
        """Cell of a villager in this stage, or None for the registered place."""
        if key not in self.bay_pair:
            return None
        x, y = self.bay_pair[key].pos
        return (x-TILE/2)/TILE, (y-TILE/2)/TILE

    def bay_point(self, point):
        """A place for the client: look and position of villagers, exclamation marks, and the
        button text where there is work to do.
        """
        k = point['id']
        if k in KEYS:
            n = KEYS.index(k)
            x, y = self.bay_folk[n].pos
            point.update(x=(x-TILE/2)/TILE, y=(y-TILE/2)/TILE, trainer=HOSTS[HOSTS_AT[n]][4],
                         outfit=HOSTS[HOSTS_AT[n]][5], verb='对话', part=self.bay_folk[n].part)
            if self.bay_folk[n].load:
                point['load'] = True
        elif k in VILLAGERS:
            look, outfit = LOOKS[k]
            point.update(trainer=look, outfit=outfit, verb='对话')
            if k in self.bay_pair:
                point['part'] = self.bay_pair[k].part
            at = self.bay_stand(k)
            if at:
                point.update(x=at[0], y=at[1])
            if self.bay_phase() == 'burn' and (
                    TALK not in self.flags if k == AUNT
                    else not any(k in row for row in self.seen)):
                point['call'] = True
            if k == AUNT and self.bay_next_house() is not None:
                point['call'] = True
        elif k in SITES:
            point['label'] = PLACE[k]
            if k+WON in self.flags:
                point.update(kind='story', name=FREE[k][0], verb=FREE[k][1],
                             label=FREE[k][2])
                for f in ('bench', 'bench_level', 'prize'):
                    point.pop(f, None)
                point['strokes'] = self.bay_strokes(k)
        elif k == GYARADOS and self.bay_calm():
            # No longer a boss to fight after it calmed down.
            point.update(kind='story', label='暴鲤龙', verb='邀请' if self.bay_offer() else '摸摸',
                         reach=WATER_REACH)
        elif k == CARP:
            point.update(label='小鲤鱼王', verb='邀请', x=WAIT_AT[0], y=WAIT_AT[1], reach=CARP_REACH,
                         swims=True)
            if self.shared_story_claimed(CARP):
                point['verb'] = '喂'
        if k in QUIET:
            point.update(hidden=True, quiet=True)
        if k in HOUSES and self.bay_can_save(HOUSES.index(k)):
            n = HOUSES.index(k)
            point.update(verb='浇水', hidden=False, strokes=self.bay_strokes(k), body=[TILE*v for v in WALLS[n]])
        if k == FIRE and any(self.bay_can_pour(i) for i in self.bay_here()):
            point.update(verb='浇水', hidden=False)
        if k == PATCH and any(self.bay_waters(i) for i in self.bay_here()):
            point.update(verb='浇水', hidden=False, strokes=self.bay_strokes(k))
        return point

    def bay_strokes(self, k):
        """[done, all] for work by hand: the button shows how many are left (web/actions.js)."""
        return [min(TUGS, self.bay_work.get(k, (0,))[0]), TUGS]

    def bay_waters(self, i):
        return self.bay_can_pour(i) and self.flags.get(WATERED) != str(self.life.day(self.now))

    def bay_bars(self, i, gate):
        if not self.bay_hold_shut(gate['to']):
            return False
        self.stop(i)
        self.notice(i, '黑衣人守着舱口，不让人进去。')
        return True

    def bay_hold_shut(self, z):
        return z == HOLD and not self.bay_calm() and not self.bay_cleared()

    def bay_trial_result(self, trial, key, outcome):
        if outcome != 'A':
            if key in SITES and outcome != 'retreat':
                for seat in trial.seats:
                    if self.results[seat]:
                        self.results[seat]['bayStory'] = key+LOST
            if key in SITES:
                self.mark(trial.seats[0], TRIED+key, 1)
            elif key == GYARADOS:
                self.mark(trial.seats[0], 'bay_tried', 1)
            return
        if key in SITES and key+WON not in self.flags:
            self.flags[key+WON] = say('打败了{place}的黑衣人。', place=PLACE[key])
            self.bay_leave[key] = None
            self.bay_note(self.flags[key+WON])
            for seat in trial.seats:
                if self.results[seat]:
                    self.results[seat]['bayStory'] = key
        elif key == GYARADOS and not self.bay_calm():
            self.flags[GYARADOS] = '暴鲤龙安静下来了，小鲤鱼王都回到了它身边。'
            self.flags[DAY] = str(self.life.day(self.now))
            self.flags[BUILT] = '0'
            self.bay_step, self.bay_since = 0, self.now
            self.bay_note(self.flags[GYARADOS])
            # Whoever stood at the very end of the pier comes back further up: in the talks that follow the
            # dialogue box would cover them.
            ends = sorted((i for i in (0, 1) if self.players[i]['region'] == BAY and cell(self.players[i]['pos']) in VILLAGE_PIER),
                          key=lambda i: -self.players[i]['pos'][1])
            for i, at in zip(ends, VILLAGE_PIER[-3::-1]):
                if self.players[i]['pos'][1] > center(*at)[1]:
                    self.stop(i)
                    self.set_place(i, center(*at))

    def bay_after_result(self, i, key):
        """After the result is closed, let the beaten man finish talking, or the one who won say his line."""
        if key.endswith(LOST):
            if self.players[i]['region'] == BAY:
                self.tell(i, (LOST_LINES[key[:-len(LOST)]],), both=False)
            return
        if self.players[i]['region'] == BAY and key not in self.flags:
            self.tide_open(i, key)

    def bay_goal_here(self, home):
        """In the bay, while things are not settled, point at the next step here first."""
        return GYARADOS if home == BAY and (not self.bay_over() or self.bay_phase() == 'rain') else None

    def bay_photo_waits(self):
        """Whether they still have the photo that belongs to Ampharos: it opens the next road."""
        return PHOTO in self.flags and GIVEN not in self.flags

    def bay_goal_photo(self, home=None):
        return LAMPLIGHT if self.bay_photo_waits() and home in (None, BAY, TOWN) else None

    def bay_goal(self):
        """The aunt at the entrance before anyone asked, then the place still to rescue, then
        Gyarados, also until it has said goodbye, and at last the hold of the wreck. While the fire brigade has
        a house to save, it is the one Auntie Pearl calls from.
        """
        if self.bay_phase() == 'rain':
            return dict(id=GYARADOS, name='栈桥边的暴鲤龙')
        if self.bay_calm():
            return dict(id=BOX, name='沉船底舱，看看黑衣人留下了什么')
        if (self.bay_phase() in ('before', 'burn') and TALK not in self.flags
            and not self.bay_rescued()):
            return dict(id=AUNT, name='着火的渔村')
        n = self.bay_next_house()
        if n is not None:  # where Auntie Pearl calls them to
            x, y = CALLS_FROM[n]
            return dict(id=HOUSES[n], name=say('海生婶在{house}等你们浇水', house=HOUSE_NAME[n]), x=x, y=y)
        key = next((k for k in SITES if k not in self.flags), None)
        if key:
            return dict(id=key, name=FREE[key][0]+' · '+PLACE[key] if key+WON in self.flags
                        else say('救出小鲤鱼王 · {place}', place=PLACE[key]))
        return dict(id=GYARADOS, name='让暴鲤龙冷静下来')

    def bay_held(self, i):
        """During a scene this player stands still, and also while pushed by the beam."""
        if self.fights[i] or self.results[i]:
            return False
        return bool(self.bay_push[i] or self.bay_scene and i in self.bay_scene['seats'])

    def bay_view(self, i, z):
        if z == HOLD:
            return dict(bay=dict(photo=PHOTO in self.flags))
        if z == TOWN:
            return dict(lampNorth=True) if GIVEN in self.flags else {}
        if z != BAY:
            return {}
        scene, beam = self.bay_scene, self.bay_beam
        out = dict(phase=self.bay_phase(), now=round(self.now, 2),
                   houses=[self.bay_state(n) for n in range(5)],
                   houseAt=[round(t, 2) for t in self.bay_house_at],
                   sites={k: self.bay_site(k) for k in SITES},
                   day=min(99, self.bay_days()) if self.bay_calm() else 0,
                   fire=self.bay_visible(FIRE), rained=RAIN in self.flags or self.bay_legacy(),
                   step=self.bay_step or 0, gone=self.shared_story_claimed(GYARADOS),
                   wait=self.bay_offer(), ask=any(p and p[0] in (HOMECOMING, GYARADOS) for p in self.panel),
                   child=self.bay_child(), carp=self.shared_story_claimed(CARP),
                   hold=self.bay_hold_shut(HOLD), back=self.bay_back(i))
        out['things'] = sorted(self.bay_things or ())
        out['walls'] = sorted(self.bay_walls(BAY))  # followers keep out of them, too (web/world/motion.js)
        save = [n for n in range(5) if self.bay_can_save(n)]
        if save:
            out['save'] = save  # huts the fire brigade can still wet: a drop shows above them
        if PAIL in self.flags:
            out['pails'] = self.bay_pails()
        wet = [[HOUSES.index(k), at[0], round(at[1], 2)] for k, at in self.bay_work.items()
               if k in HOUSES and self.now-at[1] < 2]
        if wet:
            out['wet'] = wet  # water thrown on a house just now: [house, strokes, when]
        if FIRE in self.bay_work:
            out['fireWork'] = [self.bay_work[FIRE][0], round(self.bay_work[FIRE][1], 2)]
        if scene:
            out['scene'] = dict(kind=scene['kind'], at=round(scene['at'], 2), seats=scene['seats'],
                                span=round(scene['span'], 2))
        if beam:
            lane = LANES[beam['lane']]
            out['beam'] = dict(n=beam['n'], at=round(beam['at'], 2), charge=beam['charge'],
                               sweep=beam['sweep'], cool=COOL, a=lane['a'], b=lane['b'],
                               gx=lane['gx'], px=beam['px'], house=lane['house'])
        for name, at in (('feed', self.bay_feed), ('pet', self.bay_pet), ('left', self.bay_left), ('blink', self.bay_blink)):
            if at is not None and self.now-at < 6:
                out[name] = round(at, 2)
        if any(t is not None and self.now-t < 2 for t in self.bay_hit):
            out['hits'] = [None if t is None or self.now-t >= 2 else round(t, 2)
                           for t in self.bay_hit]
        return dict(bay=out)

    def bay_site(self, key):
        """guard (someone on guard), held (beaten but still tied), free (freed), gone (traces
        removed); work counts the presses.
        leave is when the man started to walk off (-1 = still talking), freed when it was freed;
        both only exist right after it happened.
        """
        won, free = key+WON in self.flags, key in self.flags
        if self.bay_calm() and self.bay_days() >= 1:
            return dict(state='gone')
        out = dict(state='free' if free or self.bay_calm() else 'held' if won else 'guard')
        if won and key in self.bay_leave:
            at = self.bay_leave[key]
            out['leave'] = -1 if at is None else round(at, 2)
        if key in self.bay_work:
            out['work'] = [self.bay_work[key][0], round(self.bay_work[key][1], 2)]
        if key in self.bay_freed:
            out['freed'] = round(self.bay_freed[key], 2)
        return out


LOOKOUT = 33, 28  # Lizi, while it burns
# Where the guards stand (web/bay.js, grunt and doorman).
GUARDS = {WEST: center(19, 33), MAST: center(39.6, 39), EAST: center(58.8, 38)}
HATCH = center(38.5, 36.3)


def guards(field, z):
    if z != BAY:
        return ()
    out = [at for key, at in GUARDS.items() if key+WON not in field.flags and not field.bay_calm()
           and key not in field.flags]
    return [*out, HATCH] if field.bay_hold_shut(HOLD) and field.bay_phase() in ('before', 'burn') else out


def posts(field, person):
    """Lizi does not stroll about while the village burns: by day she stands north of the wreck and looks over."""
    if (person.shown[0] != '砾子' or person.z != BAY or field.life.night(field.now)
            or not field.bay_burning() and field.bay_phase() != 'before'):
        return False
    person.pos, person.moving, person.direction = center(*LOOKOUT), False, 6
    person.waypoints.clear()
    return True


def touch(field, i, key):
    # Things only looked at write no journal line.
    if key in QUIET:
        field.bay_inspect(i, key)
    return key in QUIET


def goal_location(field, i, key):
    """The aunt at the entrance first, then the place still to be rescued."""
    if key != GYARADOS:
        return None
    step = field.bay_goal()
    return dict(SPOTS[step['id']], **step, exact=True)


def view(field, i, z):
    out = dict(field.bay_view(i, z), bayPhoto=PHOTO in field.flags)
    if field.bay_sky(z):
        out['sky'] = field.bay_sky(z)
    return out


def open_again(field, spots):
    """Ampharos is not ticked off while the photo waits for it, however well they know each other."""
    for s in spots:
        if s['id'] == LAMPLIGHT and field.bay_photo_waits():
            s['done'] = False


def burning(field, i):
    return field.bay_phase() in ('before', 'burn')


def ask_aunt(field, i):
    field.bay_mode[i] = 'first'


PIER_HEAD = frozenset((x+dx, y) for x, y in VILLAGE_PIER for dx in (-1, 0, 1)) | {
    (VILLAGE_PIER[0][0]+dx, VILLAGE_PIER[0][1]-1) for dx in (-1, 0, 1)}


EPISODE = Episode(
    'bay', BayStory,
    register=register,
    places=frozenset({*STORY, *KEYS}),
    talks=frozenset({*STORY, *KEYS}),
    once={
        INTRO: Once(still=burning),
        ASK: Once(still=burning),
        AUNT: Once(first=lambda f, i, ticket: f.bay_mode[i] in ('first', 'more'), still=burning, ready=ask_aunt),
        **{key: Once(first=lambda f, i, ticket, key=key: key+WON in f.flags,
                     still=lambda f, i, key=key: key not in f.flags, mark='bayStory') for key in SITES},
        GYARADOS: Once(first=lambda f, i, ticket: f.bay_phase() == 'ready' and not {'bay_tried', 'bay_ready'} & f.seen[i].keys(),
                       still=lambda f, i: f.bay_phase() == 'ready',
                       cast=lambda f, i: f.bay_cast(GYARADOS if f.bay_phase() == 'ready' else 'plank' if f.bay_offer() else 'pet')),
        DOWN: Once(still=lambda f, i: RAIN not in f.flags, cast=lambda f, i: f.bay_cast(DOWN)),
        RAINED: Once(still=lambda f, i: BYE not in f.flags and f.bay_step in (None, 1), cast=lambda f, i: f.bay_cast(RAINED)),
        PARTING: Once(still=lambda f, i: BYE not in f.flags, cast=lambda f, i: f.bay_cast(PARTING)),
        FAREWELL: Once(cast=lambda f, i: f.bay_cast(FAREWELL)),
        HOMECOMING: Once(still=lambda f, i: f.bay_offer() or JOINED in f.flags),
        LAMP: Once(),
        NORTH: Once(),
    },
    again={
        BOX: 'the photo stays in the box',
        LIZI: 'she says it whenever she is asked',
    },
    panels={key: HOLD if key == NORTH else BAY for key in PANELS},
    visible=lambda f, key: f.bay_visible(key),
    point=lambda f, point: f.bay_point(point),
    touch=touch,
    visit=lambda f, i, key, s: f.bay_visit(i, key, s),
    open=lambda f, i, key: f.bay_inspect(i, key),
    dismiss=lambda f, i: f.bay_dismiss(i),
    panel=lambda f, i, key, ticket: f.bay_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.bay_resolve(i, key, cmd),
    talk=lambda f, i, resident: f.bay_talk_to(i, resident),
    start=lambda f: f.init_bay(),
    tick=lambda f, dt: (f.bay_works(), f.tick_bay_ground(), f.tick_bay_folk(dt), f.tick_bay_supper(), f.tick_bay_brigade(), f.tick_bay(dt))[-1],
    shares={GYARADOS: JOINED},
    after_battle=lambda f, trial, outcome: f.bay_trial_result(trial, trial.site['id'], outcome),
    results={'bayStory': lambda f, i, key: f.bay_after_result(i, key)},
    people=guards,
    walls=lambda f, z: f.bay_walls(z),
    # "Stay off the pier": it rages there, over the head of the pier as well.
    shuns=lambda f, z: PIER_HEAD if z == BAY and not f.bay_cleared() and not f.bay_calm() else (),
    wild_walls=lambda f, z: f.bay_walls(z),
    bars=lambda f, i, gate: f.bay_bars(i, gate),
    holds=lambda f, i: f.bay_held(i),
    stage=lambda f, i: f.bay_stage(i),
    attends=lambda f, i: f.bay_attends(i),
    # From the win to the farewell, as long as someone is there to see it.
    playing=lambda f: (f.bay_scene or f.bay_phase() == 'rain' and f.bay_here()) and (BAY,),
    hush=bay_hush,
    posts=posts,
    tense=lambda f, z: z == BAY and f.bay_tense(),
    dry=lambda f, z: z == BAY and f.bay_tense(),
    view=view,
    goals_over={GYARADOS: lambda f, i: f.bay_over()},
    goal=lambda f, i, home: f.bay_goal_here(home) or f.bay_goal_photo(home),
    later_goal=lambda f, i: f.bay_goal_photo(),
    decorate=lambda f, i, spots: open_again(f, spots),
    goal_location=goal_location,
    migrate=lambda f: f.migrate_bay(),
    cards=CARDS, eggs=EGGS)
