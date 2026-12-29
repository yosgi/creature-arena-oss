"""On the way to the next goal ("go now" in the journal). One press is one journey, and all there is to know
about it is in on_way: nothing else decides whether it goes on.

It pauses, and goes on by itself, in two cases only: a talk or scene came between that began by itself (each talk once),
or they came out of a room. It ends when they are there and the page of the goal opens, when they
move or press something else, when the friend does not come along, when there is no way or the goal is another one
now, in a battle, and after LIMIT. What has ended never begins again without a press."""
from math import dist

from field.staging import walkable
from stories.registry import hooks
from stories.scenes import scene_of
from world.regions import GATES, OUTDOORS, cell, center

# What a trainer does while reading: none of it means going somewhere else.
READING = {'here', 'heard', 'dismiss', 'resolve', 'pledge', 'ok'}
HERE = 60  # pixels from the goal at which they are there
LIMIT = 180  # seconds from the press, with everything that comes between


class Way:
    """Mixed into Field."""

    def init_way(self):
        self.on_way = [None, None]  # the journey: goal, region, at (when it was pressed), paused, met (the talks that came between)

    def way_goal(self, i):
        goal = self.travel_view(i)['goal']
        return goal and (goal['id'], goal['z'])

    def begin_way(self, i):
        self.on_way[i] = dict(goal=self.way_goal(i), region=self.players[i]['region'], at=self.now, paused=False, met=set())

    def end_way(self, i):
        self.on_way[i] = None

    def walks_past(self, j, i):
        """Whether j is on the way and what i hears or decides now is nothing to do with them."""
        key, ticket = self.panel[i]
        return bool(self.on_way[j]) and not self.joint(i) and not (
            self.for_both(key) and self.says_once(i, key, ticket))

    def staged(self, i):
        # town_parting: the lady at the desk is still saying goodbye, and her words are read first
        return bool(self.held(i) or scene_of(self, i)[0] or self.town_parting[i])

    def why_not(self, i, told):
        """Just pressed: they go, something opens, or one line says why not. told: the notice before."""
        if not self.walk_to[i] and self.paths[i] and dist(self.paths[i][0], self.players[i]['pos']) < 2:
            self.paths[i] = []  # they stand where it would lead
        if (self.walk_to[i] or self.paths[i] or self.panel[i] or self.life.talk[i] or self.departing[i] or self.fights[i]
                or self.results[i] or self.staged(i) or self.staff_approach[i] or self.notices[i] is not told
                or not (goal := self.travel_view(i)['goal'])):
            return
        if any(sits(self, i) for sits in hooks('seated')):
            return  # a talk is about to begin here
        p, spot = self.players[i], self.nearest(i, goal['id'])
        # Large things are used from further away than their middle, and what is done by hand opens no page.
        if (goal['z'] == p['region'] and dist(center(goal['x'], goal['y']), p['pos']) < HERE
                or spot and self.stands_at(i, spot)):
            return self.notice(i, '就在这儿了，四处看看吧。')
        ride = p.get('ride')
        if ride and not self.steed_kind(ride):
            return self.notice(i, '还在水上呢。先靠岸，再走过去。')
        self.notice(i, self.what_bars(i, goal) if not ride else '先下来，再走过去。')

    def what_bars(self, i, goal):
        """Why no way leads to the goal: the water only where the ground itself ends."""
        z = self.players[i]['region']
        exits = [GATES[z][goal['via']]] if goal.get('via') is not None else [goal] if goal['z'] == z else GATES[z]
        ground = walkable([cell(self.players[i]['pos'])], z)
        if z < OUTDOORS and not any(max(abs(x-g['x']), abs(y-g['y'])) <= 2 for x, y in ground for g in exits):
            return '从这里走不过去。先看看怎么过这片水吧。'
        room = self.gym_room(i)
        if room and not room.open:
            return '道馆里的机关还挡着路。先想办法打开它。'
        return '现在还走不到那儿。先看看附近还有什么没做完。'

    def set_off(self, i):
        """Just pressed: a page that opens at once is the one they came for."""
        if self.on_way[i] and self.panel[i]:
            self.end_way(i)
        self.follow_way(i)

    def follow_way(self, i):
        way = self.on_way[i]
        if not way:
            return
        z, asked = self.players[i]['region'], self.departing[i]
        if not way['goal'] or self.fights[i] or self.results[i] or self.now-way['at'] > LIMIT:
            self.end_way(i)
        elif z != way['region']:
            if way['region'] < OUTDOORS:
                return self.end_way(i)
            way.update(region=z, paused=True)  # out of the room
        elif way['paused']:
            return
        elif self.panel[i]:
            # It began by itself, for they have not come to anything yet. The same one twice would never end.
            key = self.panel[i][0]
            if key == way['goal'][0] or key in way['met']:
                return self.end_way(i)
            way['met'].add(key)
            way['paused'] = True
        elif self.walk_to[i] or self.paths[i]:
            return
        elif self.staged(i):
            way['paused'] = True
        elif not asked or 'refused' in asked or self.unanswered(asked):
            self.end_way(i)  # they are there or cannot get there; at a door the friend may still answer

    def tick_way(self):
        for i in range(2):
            self.follow_way(i)
            way = self.on_way[i]
            if way and way['paused'] and self.hands_free(i, throw=False) and not self.staged(i) and not self.owes(i) and self.can_read(i):
                self.go_on(i)

    def go_on(self, i):
        """The same as the press, except that nobody pressed anything and it is still the same journey."""
        way, pressed = self.on_way[i], self.pressed_at[i]
        self.end_way(i)
        if self.way_goal(i) == way['goal']:  # not when the story now leads elsewhere
            self.act(i, 'goal', None)
            self.pressed_at[i] = pressed
            if self.on_way[i]:
                self.on_way[i].update(at=way['at'], met=way['met'])
