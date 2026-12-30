"""Field: the shared open world of one room. Clients request actions, never positions or catches.

This module owns the state of the field, the inputs, the order of one time step and the view. The
rules live in the modules it is put together from, and the stories in stories/ are reached through
the hooks of stories/registry.py.
"""
import math
from random import Random

from activities.gyms import Gyms
from activities.life import Life
from activities.map_play import MapPlay
from activities.mounts import Mounts
from activities.skills import FieldSkills
from activities.steeds import Steeds
from battle import timing
from battle.encounter import member
from battle.trials import Trial, active_slots, difficulty
from creatures.field_data import DOWN_SECONDS, FORMS, SNEAK_DELAY
from creatures.roster import PARTNERS
from field.both import Both
from field.beside import Beside
from field.staging import Staging
from field.capture import Capture, Captures
from field.catalog import WORLD  # noqa: F401  (the transport reads it from here)
from field.cues import cue_for
from field.encounters import (WILD_ALLY_HEALTH, WILD_ALLY_STRENGTH, Encounters, wild_health)
from field.interact import Interactions
from field.journey import Expedition
from field.movement import OUTDOOR_COMPANION_GAP
from field.population import Population
from field.records import Records
from field.roads import Roads
from field.signs import Signposts
from field.story_partners import StoryPartners
from field.dialogue import Dialogue
from field.cast import Cast
from field.placing import Placing
from field.settle import Settling
from field.somebody import Somebody
from field.together import Together
from field.walking import Walking
from field.way import READING, Way
from field.wild_moves import WildMoves
from stories import scenes
from stories.registry import RULES, hooks
from world import titles
from world.regions import (MAPS, ROADWORKS, SITES, START, TILE, TOWN, WIDTH, route)


# Gyms and Roads come before the classes whose methods they extend.
class Field(Gyms, Expedition, Signposts, Roads, FieldSkills, Population, WildMoves, Captures,
            Encounters, Interactions, Records, StoryPartners, Dialogue, Both, Cast, Staging, Beside, Way, Settling, Together, Placing, Somebody, Walking,
            MapPlay, titles.MapTitles, Steeds, Mounts, *RULES):
    # Places that are not open yet (regions.ROADWORKS). Tests of the older chapters replace this
    # with an empty set.
    roadworks = ROADWORKS

    def __init__(self, players, solo, seed=None):
        self.players, self.solo = players, solo
        self.rng = Random(seed)
        self.life = Life(seed)
        self.now = self.serial = 0
        self.axis, self.paths = [None, None], [[], []]
        self.events, self.cooldown = [None, None], [0, 0]
        # Until then aggressive wild partners do not attack (field/wild_moves.py).
        self.grace = [0, 0]
        self.unseen = [0, 0]  # until when the picture of each may still be dark, see arrival
        self.attacked = {}  # region: the species that attacked there last, and when
        self.last_seen = [None, None]  # region and place of each trainer, see notice_arrivals
        self.fights = [None, None]
        self.results = [None, None]
        self.closed = [None, None]  # a result closed before the friend's, see go_on_after_battle
        self.changes = [0, 0]
        self.books = []
        self.wild = {}
        self.local = [dict() for _ in MAPS]
        self.walk_to = [None, None]
        self.finishing = [None, None]  # (what for, since when, last asked), see last_step
        # A touch stick pushed all the way runs, only for that movement.
        self.dash = [False, False]
        self.init_dialogue()
        self.init_both()
        self.init_staging()
        self.init_beside()
        self.init_way()
        self.init_story_partners()
        self.init_settle()
        self.exit_used = [None, None]  # map whose exits this trainer can walk across
        self.arrived = [-9, -9]  # when this trainer was last brought along to another map
        self.brought_from = [None, None]  # the map the friend brought this trainer from
        self.stood_clear = [False, False]  # has been away from the exits since then
        self.mat_tried = [False, False]  # already asked the door by walking against it
        self.stick = [None, None]  # direction in which the page says the stick is held
        self.push_ticket = [0, 0]  # the last ticket when they began to push it
        self.held_in = [None, None]  # map this trainer was last seen on
        self.held_way = [None, None]  # direction held since they came there
        self.exit_from = [None, None]  # last place clear of an exit
        self.pressed_at = [0, 0]  # last time this trainer did anything
        self.back_until = [0, 0]  # turning back from an exit until then
        # Set at key moments such as unlocking a signpost; the room then saves within a second.
        # The room notices catches and doors by itself.
        self.want_save = False
        self.notices = [None, None]
        self.finds = [set(), set()]
        self.harvest = {}
        self.shakes = {}
        self.quiet_at = [0, 0]
        self.respawn = []  # Legacy save field; ordinary encounters no longer respawn individually.
        self.wild_days = {}
        self.downed = set()
        # Ids of partners pulled ashore and waiting for a battle. Left alone they jump back, and
        # they do not count towards the zone's population.
        self.hooked = set()
        # The latest partner each seat received (catch, befriend...); the client shows the reward
        # from it.
        self.gains = [None, None]
        self.caught_news = [None, None]
        self.gain_serial = Random().randrange(1<<20)
        self.brain = self.refresh = self.last_refresh = 0
        self.tracking = [None, None]
        self.init_skills()
        self.init_placing()
        self.init_somebody()
        self.init_play()
        for i, p in enumerate(players):
            starter = PARTNERS[p['partner']]['id']
            offset = OUTDOOR_COMPANION_GAP if solo else 30
            p.update(region=TOWN, pos=[START[0]+i*offset, START[1]], lead=starter, slot=0,
                     sneak=False, run=False, moving=False)
            self.books.append([member(starter, 1, TOWN)])
        self.init_journey(seed)
        # Allocate the first day's shared field; every slot is a random draw.
        # Town is generated last so its three nearby beginner encounters remain easy to find.
        for z in [n for n in range(len(SITES)) if n != TOWN] + [TOWN]:
            self.populate_wild_day(z)

        self.init_signs()
        self.init_titles()
        for start in hooks('start'):
            start(self)

    def notice(self, i, text, cue=None):
        """A message at the edge of the screen. cue names its sound (field/cues.py); without one it
        follows from the text.
        """
        self.notices[i] = [self.now, text, cue or cue_for(text)]

    def unsay(self, i):
        """What the last message said is no longer so: the pages take it away, without a sound."""
        self.notices[i] = [self.now, '', 'unsaid']

    def act(self, i, action, value):
        was = self.by_hand, self.hand_page
        self.by_hand, self.hand_page = action != 'ok', self.panel[i]  # what follows a result begins by itself
        try:
            told = self.notices[i]
            self.carry_out(i, action, value)
            if action == 'goal':
                if self.paths[i]:
                    self.paths[i] = self.guide(i, self.paths[i][0], self.players[i]['region']) or self.paths[i]
                self.why_not(i, told)
                self.set_off(i)
        finally:
            self.by_hand, self.hand_page = was

    def carry_out(self, i, action, value):
        if type(action) is not str:
            return
        if action == 'title':
            return self.title_report(i, value)
        if action == 'pass' and not self.fights[i]:
            return  # said by the page about a lit card (web/game/timing.js), and the battle is over: nobody did anything
        goal = action == 'goal'
        if goal:  # "go now" in the journal: from here on the same as pressing it on the map
            way = self.goal_way(i)
            if not way:
                return
            action, value = way
            self.begin_way(i)
        if action == 'heard':
            return self.heard_out(i, value)  # sent by the page itself, also by the one that follows along
        menu = (action == 'here' and isinstance(value, list) and len(value) == 2 and value[0] == 'menu'
                and type(value[1]) is bool)
        # The client sends its settings and an idle stick by itself.
        if action not in ('run', 'timingMode') and not menu and value not in ([0, 0], [0, 0, 0], [0, 0, 1], [0, 0, -1]):
            if action not in ('load', 'mount', 'pass'):  # the page sends these by itself in a battle
                self.pressed_at[i] = self.now
            if not goal and action not in READING:
                self.end_way(i)
        if action == 'axis':
            self.feel_stick(i, value)
        if action == 'here':
            self.notice_arrivals()  # or the next step would count this arrival after the report
            if value == ['seen', self.players[i]['region']]:
                self.unseen[i] = 0  # their picture has opened
            elif menu:
                self.menus[i] = self.now if value[1] else None
            return  # reading or in a menu
        if self.held(i):
            any(skip(self, i, action, value) for skip in hooks('skip'))
            return
        if hush := scenes.refuses(self, i, action, value):
            return self.notice(i, hush)
        if self.presses_past(i, action) or self.cuts_short(i, action, value):
            return
        action, value = self.bookmark(i, action, value)
        if any(act(self, i, action, value) for act in hooks('act')):
            return
        if action == 'run':
            # Always-run is a personal setting that also changes during a battle. A boolean sets
            # it (the client restores its own choice); anything else toggles it.
            p = self.players[i]
            p['run'] = value if type(value) is bool else not p.get('run', False)
            return
        if action == 'timingMode':
            return timing.choose(self.players[i], value)
        if self.fights[i]:
            fight = self.fights[i]
            if isinstance(fight, Trial):
                return fight.act(i, action, value)
            return fight.act(action, value, fight.seats.index(i))
        if self.results[i]:
            if action == 'ok':
                self.close_result(i)
            return
        if self.staff_approach[i]:
            if action == 'gymReady':
                self.start_gym_staff(i, value)
            return
        p = self.players[i]
        z = p['region']
        self.ensure_wild_day(z)
        line = self.life.lines[i]
        if line and line['phase'] == 'fight' and action not in ('fish', 'reel'):
            # While reeling in, only press, release and cutting the line count; walking, battles
            # and talks do not interrupt it.
            return
        if self.gym_act(i, action, value):
            return
        if self.ride_act(i, action, value):
            return
        if self.waits(i, action, value):
            return
        if action == 'joinWild':
            return self.join_wild(i, value)
        if action == 'fish':
            return self.life.fish(self, i, value)
        if action == 'reel':
            return self.life.reel(self, i, value)
        if action == 'use':
            return self.life.use(self, i, value)
        if action == 'rest':
            self.life.rest(self, i, value)
            return self.start_weather()
        if action == 'buy':
            return self.life.buy(self, i, value)
        if action == 'bye':
            self.life.talk[i] = None
            return
        if action == 'interact':
            return self.interact(i, value)
        if action == 'skill':
            return self.use_skill(i, value)
        if action in ('axis', 'move', 'approach') and self.now < self.back_until[i]:
            return  # walking back from a refused exit; a held stick must not cut that short
        if action == 'axis':
            # Optional third number: 1 when a touch stick is pushed all the way, which makes this
            # movement a run; -1 when the page wants the trainer to stop (a menu opens).
            if (isinstance(value, list) and len(value) in (2, 3)
                and all(type(n) in (int, float) and -1 <= n <= 1 for n in value)):
                dx, dy = value[:2]
                if self.life.lines[i] and not (dx or dy):
                    return
                if ((dx or dy) and self.panel[i] and self.panel[i][1] > self.push_ticket[i]
                        and self.now >= self.title_until[i]):  # under the title card they walk on (stroll)
                    return  # a talk began while they walked: their page has yet to show it
                stop = len(value) == 3 and value[2] < 0
                if (not (dx or dy) and not stop and self.walk_to[i]
                        and math.dist(self.walk_to[i][0], p['pos']) <= 3*TILE):
                    self.axis[i] = None  # letting go of the stick does not take back what was just pressed
                    return
                if not stop and self.last_step(i):
                    return  # the button was pressed at the door with the stick still held
                self.stroll(i)
                length = max(1, math.hypot(dx, dy))
                if dx or dy:
                    self.axis[i] = (dx/length, dy/length, self.now+.34)
                    self.dash[i] = len(value) == 3 and value[2] > 0
        elif action == 'move':
            if (isinstance(value, list) and len(value) == 2
                and all(type(n) is int and 0 <= n < WIDTH*TILE for n in value)):
                self.stroll(i)
                self.paths[i] = route(p['pos'], self.beside_somebody(i, value), z, travel=goal,
                                      blocked=self.walls(i, z))
        elif action == 'approach' and type(value) is int:
            m = self.local[z].get(value)
            if m and math.dist(m['pos'], p['pos']) < 600:
                self.stop(i)
                self.paths[i] = route(p['pos'], m['pos'].copy(), z, blocked=self.walls(i, z))
                self.tracking[i] = value
        elif action == 'sneak':
            p['sneak'] = not p['sneak']
            self.quiet_at[i] = self.now+SNEAK_DELAY
        elif action == 'lead':
            if (type(value) is int and 0 <= value < len(self.books[i])
                and not self.books[i][value].get('released')):
                if (value not in self.party[i] and len(self.party[i]) < 6
                    and value not in self.away(i)):
                    self.party[i].append(value)
                self.manage(i, ['lead', value])
        elif (action in ('throw', 'challenge') and type(value) is int
              and self.now >= self.cooldown[i]):
            self.try_wild(i, action, value)
        elif action in ('sign', 'warp', 'fly'):
            self.sign_act(i, action, value)
        else:
            before = self.panel[:]
            self.trip_action(i, action, value)
            for seat, panel in enumerate(before):
                if panel != self.panel[seat]:
                    self.talk_read(seat, panel)
            self.count_heard()

    def busy(self, i, include_walk=True, asked=True):
        """asked: an invitation that nobody has answered counts as well."""
        p = self.players[i]
        # An open search panel, holding breath at a den and waiting for an answer count as busy,
        # so nothing attacks then.
        # In solo play the second seat is the AI companion. It only joins battles the player
        # starts; if something attacked it, a battle nobody loads would open and end as a lost
        # connection.
        return bool((self.solo and i == 1) or (p.get('ride') or {}).get('ph') in ('on', 'off')
                    or self.fights[i] or self.results[i] or p.get('battling')
                    or (include_walk and self.walk_to[i]) or self.life.talk[i]
                    or self.life.lines[i] or self.offline[i] or self.panel[i] or self.lurk[i]
                    or asked and self.invite or self.mate_fights(i) or any(busy(self, i) for busy in hooks('busy')))

    def tick(self, dt):
        self.now += dt
        self.life.tick(self, dt)
        self.tick_trip()
        self.tick_skills()
        rolling = any([step(self, dt) for step in hooks('tick')])
        self.tick_players(dt)
        self.tick_placing()
        self.tick_dialogue()
        self.tick_staging()
        self.tick_beside()
        self.tick_cards()
        self.tick_caught()
        # At rest avoid streaming the whole landscape at LAN movement rates.
        if self.now < self.refresh and not rolling and not any(p['moving'] for p in self.players):
            return False
        step = self.now - self.last_refresh
        self.last_refresh = self.now
        self.refresh = self.now+.12
        self.tick_wild(step)
        if len(self.shakes) > 12:
            self.shakes = {k: t for k, t in self.shakes.items() if self.now-t < 1}
        if len(self.harvest) > 80:
            self.harvest = {k: t for k, t in self.harvest.items() if t > self.now}
        return True

    def view(self, i):
        if self.fights[i]:
            f = self.fights[i]
            return dict(f.scene(i) if isinstance(f, Trial) else f.scene(),
                        wallet=self.life.coins[i])
        if self.results[i]:
            return dict(self.results[i], wallet=self.life.coins[i], asked=self.asked_meanwhile(i))
        x, y = self.players[i]['pos']
        z = self.players[i]['region']
        self.ensure_wild_day(z)
        nearby = []
        with_ally = self.companion_joins(i)
        health = wild_health(len(active_slots(self, i)),
                             self.books[i][self.players[i]['slot']]['level'])*(
                                 WILD_ALLY_HEALTH if with_ally else 1)
        strength = WILD_ALLY_STRENGTH if with_ally else 1
        for m in self.local[z].values():
            u, v = m['pos']
            if abs(x-u) < 435 and abs(y-v) < 335:
                info = self.capture(i, m)
                if not info:
                    info = Capture(0, '', 0, 0, False)
                # Index 8: seconds left lying down; index 12: whether it does (either may throw).
                down = min(DOWN_SECONDS, max(0, math.ceil(m['down']-self.now)))
                nearby.append([m['id'], m['key'], round(u), round(v), m['face'], any(m['velocity']),
                               m['level'], info.rate, down, info.reason,
                               info.quiet, info.behind,
                               int(bool(down)),
                               m['size'], m['shiny'], m['nature'],
                               0 if down else m.get('emote', 0),
                               # 17 just pulled ashore
                               int(bool(m.get('hooked'))),
                               difficulty(self, i, m['key'], m['level'], health=health,
                                          strength=strength, ally=with_ally),
                               # 19 in the water (only its shadow shows from afar)
                               int(bool(m.get('water')))])
        gain = self.gains[i] if self.gains[i] and self.now-self.gains[i][1] < 8 else None
        ally = self.nearby_wild_fight(i)
        return self.fog_mask(i, dict(kind='field',
                                     joinWild=dict(id=ally.game.id, name=FORMS[ally.target['key']])
                                     if ally else None, wild=nearby,
                                     gymStaff=list(self.gym_staff(i)), gym=self.gym_scene(i),
                                     gymGreeting=self.gym_greeting(i), gain=gain,
                                     trip=self.trip_view(i), book=self.books[i].copy(),
                                     events=[e if e and self.now-e[0] < 1.6
                                             and self.players[n]['region'] == z else None
                                             for n, e in enumerate(self.events)],
                                     shakes=[[a, b] for (r, a, b), t in self.shakes.items()
                                             if r == z and self.now-t < .55],
                                     finds=sorted(self.finds[i]),
                                     notice=self.notices[i] if self.notices[i]
                                     and self.now-self.notices[i][0] < 4 else None,
                                     busy=self.now < self.cooldown[i], **self.life.view(self, i),
                                     attend=self.attend_view(z),
                                     **self.travel_view(i), **self.skills_view(i),
                                     **self.play_view(i)))
