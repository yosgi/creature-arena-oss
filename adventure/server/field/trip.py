"""The journey of the two trainers: their inputs outside battles, what happens around them over
time, and what the browser shows of it.
"""
from math import dist

from battle.encounter import member
from battle.trials import POWER, difficulty
from creatures.field_data import FORMS, on_land
from i18n import say
from stories import people, scenes
from stories.fog import FAR
from stories.registry import hooks
from world.places import SPOTS, STEPS, TRACK_ENDS, TRACKS, heading
from world.regions import OUTDOORS, REGION_IDS, cell, center, route

# What a look around finds: right here, not far away, further away.
NEW_TRACE = ('隐约有新的痕迹，就在附近。', '隐约有新的痕迹，在{direction}边不远处。',
             '隐约有新的痕迹，在{direction}边。')
# Seconds between two catches of the solo companion.
MATE_CATCH = 240
FOOTPRINTS = ('有什么东西留下了足迹，就在附近。', '有什么东西留下了足迹，在{direction}边不远处。',
              '有什么东西留下了足迹，在{direction}边。')


class Trip:
    """Mixed into Expedition."""

    def tick_trip(self):
        self.start_weather()
        for step in hooks('tick_first'):
            step(self)
        self.tick_invite()
        self.tick_departing()
        self.tick_returning()
        self.tick_lurk()
        for i, p in enumerate(self.players):
            if self.offline[i] and self.results[i]:
                self.close_result(i)
            if p['region'] not in self.visited[i]:
                self.reach(i, p['region'])
            self.tick_title(i)
            self.tick_gym_staff(i, p)
        self.go_on_after_battle()
        self.tick_companion()

    def tick_companion(self):
        """In solo play the companion finds partners of her own, at most one more than the player
        has. Nobody sees it, so nothing is shown now: she tells it herself later on the road
        (Bond.tell_news). She only grows through battles (Rewards.grow, mate_keeps_pace).
        """
        # While she is away in chapter three she does not catch beside you.
        if (self.solo and self.now >= self.next_ai and not self.fights[1]
            and not self.ch3_rival_away()):
            z, book = self.players[0]['region'], self.books[1]
            if z >= OUTDOORS:
                return
            self.next_ai = self.now+MATE_CATCH
            if len(book) <= min(5, len(self.kept(0))):
                known = {m['key'] for m in book}
                near = on_land(z)[0][:5]
                pool = [key for key in near if key not in known] or near
                key = self.eco.choice(pool)
                self.add_mon(1, member(key, min(5, 1+len(book), self.mate_top()), z))
                self.mate_news.append(['caught', key, key, self.now])

    def trip_action(self, i, action, value):
        if action in ('mark', 'meet', 'share') and self.fog_apart():
            return self.notice(i, FAR)
        if action == 'resolve' and self.yes_at_once(i, value) or self.dialogue_act(i, action, value):
            return
        if action == 'team':
            self.manage(i, value)
        elif action == 'site' and isinstance(value, str):  # also one that has just gone: visit() says so
            self.visit(i, value)
        elif action == 'resolve':
            self.resolve(i, value)
        elif action == 'dismiss':
            for dismiss in hooks('dismiss'):
                dismiss(self, i)
            self.panel[i] = None
        elif action == 'shortcut':
            self.travel_track(i, value)
        elif action == 'duel':
            # A casual rival duel waits 30 seconds after a refusal or a timeout; story duels do
            # not.
            if self.now < getattr(self, 'duel_cool', 0):
                return self.notice(i, '刚约过劲敌战，过一会儿再邀请吧。')
            self.request(i, 'duel')
        elif action == 'along':
            self.answer_departing(i, value)
        elif action == 'reply':
            self.reply(i, value)
        elif action == 'mark':
            p = self.players[i]
            self.markers[i] = [p['region'], *cell(p['pos'])]
            self.notice(1-i, '好友标记了一处位置。')
            self.notice(i, '当前位置已标记。')
        elif action == 'meet':
            mark = self.markers[1-i]
            p = self.players[i]
            if mark and mark[0] == p['region']:
                self.stop(i)
                self.paths[i] = route(p['pos'], center(*mark[1:]), mark[0], travel=True,
                                      blocked=self.walls(i, mark[0]))
        elif action == 'share':
            note = self.last_clue(i)
            if note:
                self.seen[1-i]['shared'] = note
                self.notice(1-i, say('好友传来线索 · {note}', note=note))
                self.record(1-i, say('好友传来 · {note}', note=note))
                self.notice(i, '线索已分享。')
        elif action == 'search':
            self.look_around(i)

    def look_around(self, i):
        """Tell what is worth a look nearby."""
        if self.now < self.next_search[i]:
            return
        self.next_search[i] = self.now+5
        p = self.players[i]
        if p['region'] >= OUTDOORS:
            return self.notice(i, '屋里没有特别的痕迹。摆着的东西倒可以看看，说不定有故事。')
        spots = self.spots_for(i, p['region'])
        targets = [s for s in spots if not s.get('quiet')
                   and (s['id'] not in self.seen[i] or s.get('stage') in (1, 2, 3))]
        if targets:
            s = min(targets, key=lambda s: dist(p['pos'], center(s['x'], s['y'])))
            there = center(s['x'], s['y'])
            if not s.get('hidden'):
                self.notice(i, say('附近有动静 · {name}', name=s['name']))
                return self.visit(i, s['id'])
            # Hidden trails and sightings only give a bearing. Finding them is the player's job.
            far = dist(p['pos'], there)
            row = (NEW_TRACE if s.get('stage') else FOOTPRINTS)[0 if far < 120 else
                                                                1 if far < 360 else 2]
            self.notice(i, say(row, direction=heading(cell(p['pos']), (s['x'], s['y']))))
        else:
            self.notice(i, '这附近的足迹都看过了。')

    def announce(self, note):
        for i in range(2):
            self.notice(i, note)

    def open_track(self, key):
        """Whether a shortcut can be used. Snorlax first has to finish walking aside."""
        if key == 'road' and self.tide_story['active']:
            return self.road_ready()
        return key in self.flags

    def travel_track(self, i, k):
        if type(k) != int or not 0 <= k < len(TRACKS):
            return
        key, _, a, b = TRACKS[k]
        z = self.players[i]['region']
        if not self.open_track(key) or z not in (a, b):
            return
        to = b if z == a else a
        self.cross(i, dict(to=to, landing=TRACK_ENDS.get((key, REGION_IDS[to]), (32, 24))))

    def last_clue(self, i):
        # Only the evidence: entries in `seen` (chapter two). Chapter five keeps its two trails in
        # its own state because they must not be shared through the journal before a later chapter
        # joins them.
        clues = [v for k, v in self.seen[i].items() if k.startswith('evidence:')]
        return clues[-1] if clues else ''

    def trip_view(self, i):
        z = self.players[i]['region']
        spots = [dict(s) for s in self.spots_for(i, z)]
        for s in spots:
            k = s['id']
            s['done'] = k in self.flags or self.seen[i].get(k) in ('胜利', 'done')
            if s['kind'] == 'elite':
                self.decorate_trail(s)
            # Whether this trainer has been there. A story marks as done whatever is not its goal, so that alone is no tick.
            s['been'] = s['done'] or k in self.seen[i] or 'spoke:'+k in self.seen[i]
        for decorate in hooks('decorate'):
            decorate(self, i, spots)
        for s in spots:
            if 'trainer' in s and not {s['id'], 'spoke:'+s['id'], 'spoke:'+str(s['name'])} & self.seen[i].keys():
                s['stranger'] = True  # the journal does not know the name yet
            if s['kind'] in POWER and s.get('form') and s.get('level') and not s.get('hidden'):
                foe = self.eased(s)
                s['difficulty'] = difficulty(self, i, s['form'], s['level'], site=foe,
                                             coop=bool(s.get('duo') or s.get('coop_only')))
                s['coopDifficulty'] = difficulty(self, i, s['form'], s['level'], site=foe,
                                                 coop=True)
                # What the field says before anybody chooses: with the friend here they go together, one word for both.
                j = 1-i
                s['grade'] = s['coopDifficulty' if not self.solo and not self.offline[j]
                               and self.players[j]['region'] == z else 'difficulty']
        # This trainer's own scene, and whether the friend is in one that a battle would end.
        hush = [bool(self.held(i) or self.hushed(i)), bool(scenes.cuts(self, i))][::-1 if i else 1]
        invitation = None if self.in_scene(i) else self.invite  # it waits (tick_invite)
        if invitation:
            invitation = dict(invitation, left=max(0, round(invitation['until']-self.now)))
        point = self.point_of(i)
        if point:
            point = self.keep_places(i, self.one_way(i, point))
        joint = self.joint_view(i)
        if point:
            point = {k: v for k, v in point.items() if k != 'news'}
        if point and joint:
            point['joint'] = joint
        if point and (away := self.own_choice(i, point['buttons'])):
            point['own'] = away
        if point and self.listen[i] is not None and any(works(self, i) for works in hooks('works')):
            point['works'] = True
        if point and self.reads_along(i):
            point['along'] = True
        return dict(dict(
            pledges=self.pledge_view() if joint else None, stage=self.stage_view(i), clear=self.clear_view(z),
            hush=hush, hands=bool(scenes.hands(self, i)),
            party=self.party[i].copy(), sky=self.sky, low=self.tide, spots=spots, point=point,
            roads=[n for n, (key, _, a, b) in enumerate(TRACKS) if self.open_track(key)
                   and {a, b} <= self.story_regions()],
            swarm=self.ambush.get(z, 0) > self.now, stats=self.stats[i].copy(),
            log=self.memories(i), marks=self.markers,
            badges=[s['badge'] for k, s in SPOTS.items() if s.get('badge')
                    and self.seen[i].get(k) == '胜利'],
            people=people.met(self, i), invited=invitation, departing=self.departing_view(i),
            waiting=self.waiting_view(i), mateFight=self.mate_fight_view(i),
            duelWait=max(0, round(getattr(self, 'duel_cool', 0)-self.now)),
            clue=self.last_clue(i), visited=self.visited[i], title=self.title_view(i),
            story={k: self.flags[k] for k in STEPS if k in self.flags},
            first=self.seen[i].get('firstDuel'), evolution=self.seen[i].get('evolution'),
            observer=self.seen[i].get('shared'), bot=self.offline[1-i] or self.solo,
            keepsakes=[dict(p) for p in self.keepsakes[i]], **self.mount_view(i),
            **self.release_view(i)), **self.trip_story(i))

    def trip_story(self, i):
        """What the stories show, and who walks beside each trainer (at most one each)."""
        z, out = self.players[i]['region'], {}
        for view in hooks('view'):
            out.update(view(self, i, z))
        escorts = [e for e in (escort(self) for escort in hooks('escort')) if e]
        out['escorts'] = [e for n, e in enumerate(escorts)
                          if all(e[1] != x[1] for x in escorts[:n])]
        return out
