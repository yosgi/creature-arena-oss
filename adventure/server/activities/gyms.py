"""Rebuilt gyms: the puzzle after the entrance, the students, and how the leader enters and
reacts.
Each gym is a Room subclass listed in PUZZLES. Plans are in gym_plans.py, the drawing in
web/gyms.js and the battle rules in scripts/battle/gym_rules.gd. A new gym needs a plan, a Room
subclass and its drawing; nothing else changes.

The progress of a puzzle is not saved and resets when the room is empty. Solving it, or holding
the badge, sets flags['gym_open:<leader>'] and keeps it open.
Whoever is alone in the room gets help from their lead partner for the other half. Two trainers do
one half each, and the partner only steps in when nobody does.
After HINT_AFTER mistakes, or a long time without progress, a student explains the way. Winning a
battle against a student opens the way too.
"""
from math import dist

from activities.gym_puzzles import FROM, GUIDES, GYM_ZONES, LINES, OPEN, PUZZLES, REACH
from i18n import say
from stories.episode import Episode
from world.gym_plans import GATED, PLANS, cells
from world.places import GYM_STAFF
from world.regions import Z, cell, center, clear, route


class Gyms():
    """Mixed into Field before Expedition: students no longer block the way, they can be talked
    to.
    """

    def init_gyms(self):
        self.gym_rooms = {}
        self.gym_after = [None, None]

    def gym_key(self, z):
        return GYM_ZONES[z]

    def gym_room(self, i):
        z = self.players[i]['region']
        if z not in GYM_ZONES:
            return None
        room = self.gym_rooms.get(z)
        if room is None:
            room = self.gym_rooms[z] = PUZZLES[PLANS[GYM_ZONES[z]]['leader']](self, z)
        return room

    def gym_opened(self, leader):
        return OPEN+leader in self.flags or any(row.get(leader) == '胜利' for row in self.seen)

    def gym_mate(self, i):
        """The helping partner: the lead of seat i."""
        from creatures.field_data import FORMS
        return FORMS[self.players[i]['lead']]

    def gym_guide(self, leader):
        return GYM_STAFF['gym_staff:%s:0' % leader]

    def gym_held(self, i):
        room = self.gym_rooms.get(self.players[i]['region'])
        held = room.held(i) if room else ''
        return held if held in ('sled', 'vane') else ''

    def gym_walls(self, z):
        if z not in GYM_ZONES:
            return ()
        room = self.gym_rooms.get(z)
        if room:
            return room.blocked()
        # Nobody has entered yet, so use the initial state: everything is closed until the gym is
        # solved.
        plan = PLANS[GYM_ZONES[z]]
        return () if self.gym_opened(plan['leader']) else set(cells(plan['plan'], GATED))

    def gym_act(self, i, action, value):
        """Return True when the gym handled this action and act() should stop."""
        room = self.gym_room(i)
        if action != 'gym':
            if not room:
                return False
            held = room.held(i)
            if held in ('sled', 'vane'):
                if action == 'axis':
                    if (isinstance(value, list) and len(value) in (2, 3)
                        and all(type(n) in (int, float) and -1 <= n <= 1 for n in value)):
                        room.steer(i, *value[:2])
                    return True
                if action == 'move':
                    # A click on the ground pushes in that direction.
                    if (isinstance(value, list) and len(value) == 2
                        and all(type(n) is int for n in value)):
                        x, y = self.players[i]['pos']
                        dx, dy = value[0]-x, value[1]-y
                        size = max(abs(dx), abs(dy), 1)
                        room.steer(i, dx/size, dy/size)
                    return True
                if action in ('approach', 'interact', 'site', 'sign', 'skill', 'throw', 'challenge',
                              'search', 'meet'):
                    return True
            return False
        if not room or self.panel[i]:
            return True
        if value == 'leave':
            room.release(i)
            return True
        if not isinstance(value, dict):
            return True
        n, key = value.get('use'), value.get('talk')
        if type(n) is int:
            if room.held(i) in ('sled', 'vane'):
                room.release(i)
                return True
            spot = next((d for d in room.devices(i) if d[0] == n), None)
            if spot:
                self.gym_walk(i, spot[1:3], ('use', n))
        elif isinstance(key, str):
            staff = next((s for s in self.gym_staff(i) if s['id'] == key), None)
            if staff:
                self.gym_walk(i, cell(staff['pos']), ('talk', key))
        return True

    def inspect(self, i, key):
        """No challenge while the leader is still out."""
        room = self.gym_room(i) if key in FROM else None
        if room and room.open and room.stage['state'] == 'away' and not room.ready():
            self.stop(i)
            return self.suzuno_awaited(i)
        return super().inspect(i, key)

    def gym_walk(self, i, spot, job):
        """Walk up to it first, or act at once when already there."""
        p = self.players[i]
        dest = center(*spot)
        walls = self.walls(i, p['region'])
        if job[0] == 'talk':
            around = [center(spot[0]+dx, spot[1]+dy)
                      for dx, dy in ((0, 1), (-1, 0), (1, 0), (0, -1))]
            around = [q for q in around if clear(q, p['region'], walls)]
            if dist(p['pos'], dest) <= 42 or not around:
                self.gym_arrive(i, job)
                return self.make_room(i, dest)
            dest = self.own_place(i, [dest], around)
        elif dist(p['pos'], dest) <= 14:
            return self.gym_arrive(i, job)
        self.stop(i)
        self.paths[i] = route(p['pos'], dest, p['region'], travel=True, blocked=walls)
        if self.paths[i]:
            self.walk_to[i] = (dest, ('gym', job))

    def gym_arrive(self, i, job):
        room = self.gym_room(i)
        if not room:
            return
        self.stop(i)
        if job[0] == 'use':
            spot = next((d for d in room.devices(i) if d[0] == job[1]), None)
            if spot and room.near(i, spot[1:3]):
                room.use(i, job[1])
            return
        staff = next((s for s in self.gym_staff(i) if s['id'] == job[1]), None)
        if staff and dist(staff['pos'], self.players[i]['pos']) <= REACH:
            self.ticket += 1
            self.panel[i] = (job[1], self.ticket)

    # Students can be talked to and do not block the way.
    def gym_staff_remaining(self, i, key):
        return [] if key in PUZZLES else super().gym_staff_remaining(i, key)

    def tick_gym_staff(self, i, p):
        if p['region'] in GYM_ZONES:
            self.staff_approach[i] = None
            return
        return super().tick_gym_staff(i, p)

    def gym_apprentice(self, key):
        staff = GYM_STAFF.get(key)
        return staff if staff and staff['leader'] in PUZZLES else None

    def actions(self, i):
        key, ticket = self.panel[i]
        staff = self.gym_apprentice(key)
        if not staff or key in self.busy_sites:
            return super().actions(i)
        room = self.gym_room(i)
        beaten = self.seen[i].get(key) == '胜利'
        text = '「'+staff['line']+'」'
        buttons = []
        if room and not room.open:
            text += '\n'+GUIDES[staff['leader']]
            buttons.append(['hint', '具体怎么走？'])
            text += '\n「和我打一场，赢了也放行。」'  # their own words, not the narrator's
            buttons += self.fight_buttons(i)
        elif not beaten:
            buttons += self.fight_buttons(i)
        else:
            text = '「路都开着，馆主就在里头。别让人家等急了。」'
        return self.story_panel(dict(ticket=ticket, id=key, title=staff['name'], text=text,
                                     buttons=buttons, form=staff['form'], level=staff['level']))

    def resolve(self, i, value):
        key = self.panel[i][0] if self.panel[i] else None
        staff = self.gym_apprentice(key) if key else None
        if not staff:
            return super().resolve(i, value)
        if not isinstance(value, list) or len(value) != 2:
            return
        ticket = self.panel[i][1]
        if value[0] != ticket or not any(a == value[1] for a, _ in self.actions(i)['buttons']):
            return
        self.panel[i] = None
        room = self.gym_room(i)
        if not room or dist(center(staff['x'], staff['y']), self.players[i]['pos']) > REACH:
            return
        if value[1] == 'hint':
            room.said = dict(key=key, text=room.hint(), at=self.now)  # their bubble: once is enough
        elif value[1] in ('fight', 'coop'):
            if key in self.busy_sites or self.busy(i, include_walk=False, asked=False):
                return self.notice(i, '现在还打不了，等这边忙完再来吧。')
            team = value[1] == 'coop'
            if team and not (self.solo or self.offline[1-i] or self.invite or self.at_hand(i, key)):
                return self.notice(i, '好友不在这间道馆里，或者正忙着。')
            if team and not (self.solo or self.offline[1-i]):
                return self.story_fight(i, key)
            self.begin_trial(i, key, team)

    # After a battle.
    def finish_trial(self, trial, outcome):
        super().finish_trial(trial, outcome)
        site = trial.site
        staff = self.gym_apprentice(site['id'])
        if staff and outcome == 'A':
            room = self.gym_room(trial.host)
            if room:
                room.unlock(say('{name}让开了路，「你们已经用不着我教了。」', name=staff['name']))
        leader = FROM.get(site['id'])
        if leader and outcome in ('A', 'B'):
            after = (leader, 'lost' if outcome == 'A' else 'won', site['id'], trial.seats)
            for i in trial.seats:
                self.gym_after[i] = after  # the same one for both, see gym_result

    def gym_result(self, i):
        """The leader reacts once the player closes the result and is back in the room, and only once
        to a battle of both."""
        from stories import gym_practice  # the stories import this module
        after, self.gym_after[i] = self.gym_after[i], None
        room = self.gym_room(i)
        if after and room and room.leader == after[0] and room.ready():
            advice = gym_practice.leader_line(self, *after[2:]) if after[1] == 'won' else ''
            room.act_out(after[1], advice or LINES[after[0]][after[1]])
            if self.gym_after[1-i] is after:
                self.gym_after[1-i] = None

    def tick_gyms(self):
        for z in {p['region'] for p in self.players if p['region'] in GYM_ZONES}:
            i = next(n for n, p in enumerate(self.players) if p['region'] == z)
            room = self.gym_room(i)
            if room:
                room.tick()
        for z in list(self.gym_rooms):
            if not any(p['region'] == z for p in self.players):
                del self.gym_rooms[z]

    def gym_restore(self, moved):
        """After loading, puzzles restart and anyone halfway returns to the door. moved: the room
        changed since an old save, so everyone enters again.
        """
        for i, p in enumerate(self.players):
            z = p['region']
            if z not in GYM_ZONES:
                continue
            plan = PLANS[GYM_ZONES[z]]
            entry = center(plan['door'], plan['entry'])
            walls = self.gym_walls(z)
            if (moved or not clear(p['pos'], z, walls)
                or not route(p['pos'], entry, z, travel=True, blocked=walls)):
                p['pos'] = entry

    def gym_scene(self, i):
        room = self.gym_room(i)
        return room.view(i) if room else None


# Entries for the character cards (people.py). Only what is seen in the gym; entries with the same
# id are merged into one card.
CARDS = {
    'haiyin': dict(name='海音', look=16, zone=Z('tide_town'), line='「听，水要变了。」', moments=[
        (OPEN+'tide', '水车卡住的那一声，她在台上全听见了。'),
        ('seen:tide', '胜利', '把浪花徽章放进你手心：「下回涨潮的时候，再来听听。」'),
        ('seen:tide_rematch', '胜利', '她把你赢的那天，在潮位表上又圈了一次。')]),
    'lingye': dict(name='铃野', look=9, zone=Z('ranch'), line='「别跟风犟，跟着它走！」', moments=[
        (OPEN+'wind', '你坐着草橇冲进草堆的时候，她笑得最大声。'),
        ('seen:wind', '胜利', '摘下一枚风铃给你：「风会记住你的。」'),
        ('seen:wind_rematch', '胜利', '风铃又挂高了一格。她说是给你下次留的。')]),
    'asui': dict(name='阿穗', look=17, zone=Z('maple_bridge'), line='「今天的菜单，听好啦！」', moments=[
        (OPEN+'maple', '吃过你们装的便当，说「明天可以来上班」。'),
        ('seen:maple', '胜利', '和弟弟一人一边，把枫叶徽章放进你们手心。')]),
    'amai': dict(name='阿麦', look=11, zone=Z('maple_bridge'), line='「最好吃的那口，给姐姐。」', moments=[
        (OPEN+'maple', '偷偷往你的那盒里多放了一片胡萝卜。'),
        ('seen:maple', '胜利', '输了也要先问一句：「饭凉了没有？」')]),
}
# Gyms is the first parent class of Field and changes the common rules of students and results, so
# it is not listed as `rules` here.
EPISODE = Episode(
    'gyms',
    start=lambda f: f.init_gyms(),
    tick=lambda f, dt: f.tick_gyms(),
    walls=lambda f, z: f.gym_walls(z),
    seated=lambda f, i: f.gym_held(i),
    # The gyms were rebuilt with gymLayout 2: players inside in older saves start at the door.
    settle=lambda f, save: f.gym_restore(save.get('gymLayout', 0) < 2),
    cards=CARDS)
