"""Shared Starfall Lake encounter and a two-way Lapras crossing."""
from math import dist

from stories.episode import COMMON, Episode, Once
from stories.ranch import FRAUD, RANCH
from world import swimmers
from world.places import SPOTS
from world.regions import LAKE_ISLAND, LAKE_SHORE, TILE, TOWN, Z, cell, center
from world.sky import RAIN

LAKE = Z('starfall_lake')
FIRST = 'lake_first'
NET = 'lake_net'
SHORE = 'lake_shore'
ISLAND = 'lake_island'
LEGEND = 'suicune'
LAPRAS = 'lake_lapras'
AFTERMATH = 'lake_aftermath'
RESCUE = 'lake_rescue'
DRAGON = 'lake_dragon'  # after the battle, Ampharos before it leaves
DRAGON_SPOT = (9, 22)
STORY = {FIRST, NET, SHORE, ISLAND, LEGEND, AFTERMATH, RESCUE, DRAGON, 'spring', 'lake_welcome'}
SITES = {FIRST, NET, SHORE, ISLAND}
# reached the island on Lapras: the way is known, so no more rainbow at the dock
CROSSED = 'lake_crossed'
RIDE_TIME = 2.4

INTRO = (
    ('旁白', '栈道上的水珠逆着风滚了回去。一只水君踏着湖面，停在你们面前。'),
    ('水君', '（意念）网。污水。现在又是你们。这片湖，还剩什么可拿？'),
    ('A', '我们什么都没拿！这湖到底怎么了？'),
    ('水君', '（意念）每个人都这么说。出手吧。'),
)
# The first encounter cannot be won: hold out until Ampharos comes and drive Suicune back together
# (scripts/battle/story_stand.gd).
DRIVEN_OFF = (
    ('旁白', '水雾合上了。水君的影子退到湖心的小岛上，栈道边一下子静了下来。'),
    ('A', '它的伤口一直在合上……要不是电龙，我们撑不到最后。'),
    ('B', '电龙！你怎么会在这儿？'),
    ('电龙', '（轻鸣）'),
)
# Why Ampharos comes: after the photo at the lighthouse (flags['tide_photo']) it knows the people
# in it.
WHY_PHOTO = (
    ('旁白', '电龙用鼻子碰了碰你们的口袋。灯塔下拍的那张合照，就放在里面。'),
    ('B', '它还记得我们！这么远的路，它是跑过来的？'),
)
WHY_LIGHT = (
    ('旁白', '电龙回头望了望潮汐镇的方向，尾巴上的灯一明一暗。'),
    ('B', '从灯塔上能看见这边变天……这么远的路，它是跑过来的？'),
)
FAREWELL = (
    ('旁白', '电龙挨着你们站了一会儿。等水雾散开，它才转过身，慢慢往灯塔走。'),
    ('A', '谢啦，电龙。你主人的事，我们没忘。'),
    ('B', '等一下，你听。南岸泉眼那边，有东西在撞木桩。'),
    ('A', '走走走，过去看看！'),
)
NET_LINES = (
    ('旁白', '一张粗网绕住了拉普拉斯的背和前鳍，网绳还拴在泉眼旁的木桩上。'),
    ('B', '先别拉。它越挣扎，绳子就收得越紧。'),
    ('黑衣人', '手拿开。我们先找到的，网也是我们的。'),
    ('A', '绑成这样，还好意思说是你们的？'),
    ('黑衣人', '上面交代的，要一只能过湖的。你们非要管，就先赢了我。'),
)
FREE = (
    ('黑衣人', '不干了不干了。网扔这儿，路口的人都撤。回去就说，过湖的办法得另找。'),
    ('旁白', '黑衣人退进芦苇，湖边几条路上也没人守着了。两人解开木桩上的绳结，把废网整张拖上了岸。'),
    ('B', '好啦，前鳍能动了。去吧，回家去。'),
    ('旁白', '拉普拉斯游出去两步，又掉头靠岸，把背压低了一点。'),
    ('拉普拉斯', '（轻鸣）谢谢。要过湖的话，我带你们去。'),
)
REMATCH = (
    ('水君', '（意念）泉水又流了。它是自己愿意跟着你们的。'),
    ('B', '网我们拖上岸了，再也缠不到谁了。'),
    ('A', '再打一场吧！这次我们可不会站不稳。'),
    ('水君', '（意念）……好。让你们的伙伴自己回答我。'),
)


class LakeStory:
    def init_lake(self):
        self.lake_rides = [None, None]

    def lake_dragon_here(self):
        """Ampharos stands at the dock until the dialogue after the battle is read, then returns
        to the lighthouse.
        """
        return any(p and p[0] == AFTERMATH and not self.offline[i]
                   for i, p in enumerate(self.panel))

    def lake_visible(self, key):
        met = FIRST in self.flags
        rescued = NET in self.flags
        if key == FIRST:
            return not met
        if key == NET:
            return met and not rescued
        if key == SHORE:
            return rescued and not self.lake_sails()
        if key == LEGEND:
            return LAPRAS in self.flags and self.sky in RAIN
        return LAPRAS in self.flags and not self.lake_sails()

    def lake_sails(self):
        """Lapras travels with the team now: it no longer waits at the boardwalk, and people ride
        it across the lake themselves.
        """
        return LAPRAS in self.flags and self.shared_story_claimed(LAPRAS)

    def lake_island_open(self):
        """Whether riders can land on Suicune's island."""
        return LAPRAS in self.flags or self.lake_cleared()

    def lake_first_crossing(self):
        """Lapras is with them and nobody has set foot on the island yet."""
        return LAPRAS in self.flags and CROSSED not in self.flags

    def lake_landed(self):
        """The first visit to the island ends the rainbow that shows the way."""
        if LAPRAS not in self.flags or CROSSED in self.flags:
            return
        if any(p['region'] == LAKE and not p.get('ride') and self.on_island(p['pos'])
               for p in self.players):
            self.flags[CROSSED] = '骑着拉普拉斯登上了湖心小岛。'
            self.want_save = True

    @staticmethod
    def on_island(pos):
        x, y = cell(pos)
        return (LAKE_ISLAND[0] <= x < LAKE_ISLAND[0]+6
                and LAKE_ISLAND[1] <= y <= LAKE_ISLAND[1]+2)

    def lake_cleared(self):
        return any(row.get(LEGEND) == '胜利' for row in self.seen)

    def lake_roads_open(self):
        """Once Lapras is safe and the men in black are gone, the story goes on past the lake
        (stories/story_order.py).
        Suicune is a legend, so fighting it is optional and never blocks the story. Old saves
        that beat Suicune first count too.
        """
        return NET in self.flags or self.lake_cleared()

    def lake_bow(self):
        """The rainbow at the dock only shows the way for the first crossing. It stops once
        someone reached the island or beat or befriended Suicune.
        """
        if (self.sky not in RAIN or LAPRAS not in self.flags or CROSSED in self.flags
            or self.lake_cleared() or self.shared_story_claimed(LEGEND)):
            return False
        # Wait while someone has a dialogue open, or the short rainbow would pass unseen behind
        # it.
        return 'wait' if any(self.panel) else True

    def lake_waiting(self):
        """Lapras is along, Suicune is not beaten or has not joined, and someone is near the dock
        or the island. The rain stays around Suicune and stops when they leave.
        It starts within 10 cells and stops beyond 15, so that walking along the edge does not
        switch it on and off. After a win it still rains nearby, so that Suicune can be invited
        later; the sky clears once it joins.
        """
        # The first weather is chosen before the story state exists.
        reach = (15 if getattr(self, 'lake_wet', False) else 10)*TILE
        self.lake_wet = bool(
            getattr(self, 'tide_story', {}).get('active') and LAPRAS in self.flags
            and any(p['region'] == LAKE and self.from_island(p['pos']) < reach
                    for p in self.players[:1 if self.solo else 2])
            and not (self.lake_cleared() and self.shared_story_claimed(LEGEND)))
        return self.lake_wet

    @staticmethod
    def from_island(pos):
        """Distance in pixels from the line between the dock and the island."""
        (ax, ay), (bx, _) = center(*LAKE_SHORE), center(LAKE_ISLAND[0]+4, LAKE_ISLAND[1])
        return dist(pos, (min(max(pos[0], ax), bx), ay))

    def lake_goal(self, i, home):
        """Next step at the lake: Suicune, the net, then inviting Lapras. After that the signpost
        points to the next part of the main story; Suicune is optional and only a goal for
        someone already on the island.
        """
        if (home not in (LAKE, RANCH) or not self.tide_story['active'] or FRAUD not in self.flags
            or self.lake_cleared() or home == RANCH and LAKE not in self.story_regions()):
            return None
        if home == LAKE and self.on_island(self.players[i]['pos']):
            return LEGEND  # already on the island, so point at Suicune
        if self.shared_story_claimed(LAPRAS):
            return None
        return FIRST if FIRST not in self.flags else NET if NET not in self.flags else SHORE

    def lake_goal_location(self, i, key):
        """Until they have seen it, nobody knows who waits there."""
        if key != FIRST:
            return None
        if self.players[i]['region'] == LAKE:
            name, hint = '湖边', '水边站着一个没见过的身影。小心一点，过去看看。'
        else:
            name = '星落湖'
            hint = ('铃野说，从湖那边吹来的风味道不对。去湖边看看。' if 'wind_after' in self.seen[i] else
                    '牧场再往东，就是星落湖。')
        return dict(id=FIRST, name=name, z=LAKE, x=SPOTS[FIRST]['x'], y=SPOTS[FIRST]['y'], next=hint)

    def migrate_lake_claims(self):
        """Recover the recipient of the former one-per-room Lapras reward."""
        if LAPRAS not in self.flags:
            return
        for i in range(len(self.books)):
            if self.story_claimed(i, LAPRAS):
                self.seen[i]['caught:'+LAPRAS] = True
        if any(self.story_claimed(i, LAPRAS) for i in range(len(self.books))):
            return
        # Old clients could strip the bond on reload. The recipient's personal
        # reward entry immediately preceded the shared rescue entry.
        owners = []
        for i, log in enumerate(self.log):
            if any(a in ('拉普拉斯加入队伍', '拉普拉斯传送到电脑箱') and b == self.flags[LAPRAS]
                   for a, b in zip(log, log[1:])):
                owners.append(i)
        if not owners:
            owners = [i for i, book in enumerate(self.books)
                      if any(m.get('form') == 'lapras' and m.get('area') == LAKE for m in book)]
        if len(owners) == 1:
            self.seen[owners[0]]['caught:'+LAPRAS] = True

    def lake_point(self, i, key, ticket):
        buttons = []
        rainbow = self.sky in RAIN
        if key == FIRST:
            title, rows = '水君', INTRO
            if key not in self.busy_sites:
                buttons = [['accept', '迎战水君']]
        elif key == AFTERMATH:
            title = '水君去了湖心'
            rows = DRIVEN_OFF + (WHY_PHOTO if 'tide_photo' in self.flags else WHY_LIGHT) + FAREWELL
        elif key == DRAGON:
            title, rows = '电龙', (('电龙', '（轻鸣）'),)
        elif key == NET:
            title, rows = '泉眼旁的拉普拉斯', NET_LINES
            if key not in self.busy_sites:
                buttons = self.fight_buttons(i)
        elif key == 'lake_welcome':
            title = '新的同行伙伴'
            rows = (('A', '以后就是一家人啦，拉普拉斯！'), ('旁白', '天色暗了下来，细细的雨点落在湖面上。拉普拉斯抬起头，朝湖心叫了一声。')
                    if not self.lake_cleared() else ('旁白', '拉普拉斯抬起头，朝湖心轻轻叫了一声。'),
                    ('B', '水君就在那座小岛上。想去的话，走到水边骑上拉普拉斯，两个人一起过去。今天不去也没事，它又不会跑。') if not self.lake_cleared()
                    else ('B', '以后要过湖，走到水边叫它一声就行。'))
        elif key == 'spring':
            title = '星落湖的泉眼'
            rows = (('旁白', '废网已经拖上岸，清水从石缝里流了出来。' if NET in self.flags else
                     '积水发黑。绳结从泉边的木桩一直拖到拉普拉斯的鳍上。'),)
        elif key == RESCUE or key == SHORE and LAPRAS not in self.flags:
            title, rows = '拉普拉斯', FREE
            if NET in self.flags and not self.shared_story_claimed(LAPRAS):
                buttons = [['join', '邀请拉普拉斯加入队伍']]
        elif key in (SHORE, ISLAND):
            title = '湖心航线'
            if key == ISLAND:
                rows = (('B', '拉普拉斯在等我们。想回岸边，随时都能走。'),)
                buttons = [['ride', '骑拉普拉斯回岸']]
            elif rainbow:
                rows = (
                    ('旁白', '雨点落在水面上，湖心的小岛在雨里若隐若现。'),
                    ('A', '水君在那里。拉普拉斯，你愿意带我们过去吗？' if self.lake_visible(LEGEND)
                     else '拉普拉斯，我们再去岛上看看吧。'),
                    ('旁白', '拉普拉斯靠近栈道，把背贴到水边。'),
                )
                buttons = [['ride', '骑拉普拉斯登岛']]
            else:
                rows = (('B', '今天看不清去小岛的路。下雨的时候，再来看看吧。'),)
            if key == SHORE and NET in self.flags and not self.shared_story_claimed(LAPRAS):
                rows += (('旁白', '拉普拉斯靠近你，愿意和你一起冒险。'),)
                buttons.append(['join', '邀请拉普拉斯加入队伍'])
        elif key == LEGEND and not self.lake_visible(LEGEND):
            title = '湖心小岛'
            rows = (('旁白', '水君已经加入了队伍。' if self.shared_story_claimed(LEGEND) else
                     '水君离开了湖心。等下一场雨再来吧。'),)
        else:
            title = '水君'
            won = self.seen[i].get(LEGEND) == '胜利'
            caught = self.shared_story_claimed(LEGEND)
            rows = (('水君', '（意念）湖会记得你们今天做的事。'),) if won or caught else REMATCH
            if won and not caught:
                rows += (('旁白', '水君停在你面前，等着你的决定。'),)
                if self.life.bags[i]['balls'] > 0 and not self.ch4_holding(i):
                    buttons = [['befriend', '邀请水君同行 · 1 球']]
                else:
                    rows += (('旁白', '需要随身携带一颗精灵球才能邀请它。'),)
            elif not won and not caught and key not in self.busy_sites:
                buttons = self.fight_buttons(i)
        form = SPOTS[key]['form'] if key in SPOTS else ''
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.tide_lines(rows),
                                     buttons=buttons, form=form, level=0))

    def lake_record(self, message):
        for seat in ([0] if self.solo else [0, 1]):
            self.record(seat, message)
        self.want_save = True

    def lake_resolve(self, i, key, cmd):
        if key == DRAGON:
            return
        p = self.players[i]
        s = SPOTS[NET] if key == RESCUE else self.nearest(i, key)
        reach = 80 if key == FIRST else 46
        if p['region'] != LAKE or not s or dist(p['pos'], center(s['x'], s['y'])) > reach:
            return
        if cmd == 'accept':
            # Suicune meets both trainers: a friend at the lake who is free joins at once,
            # otherwise one trainer holds out alone.
            self.story_fight(i, key, self.solo or self.side_by_side(i, key))
        elif cmd in ('fight', 'coop'):
            self.story_fight(i, key, cmd == 'coop')
        elif (cmd == 'join' and key in (RESCUE, SHORE) and NET in self.flags
              and not self.shared_story_claimed(LAPRAS)):
            self.join_team(i, LAPRAS)
            if LAPRAS not in self.flags:
                self.flags[LAPRAS] = '拉普拉斯愿意载两位训练家横渡星落湖。'
                self.lake_record(self.flags[LAPRAS])
            self.want_save = True
            for seat in self.team(i):
                if seat == i or self.panel[seat] and self.panel[seat][0] in (RESCUE, SHORE):
                    self.tide_open(seat, 'lake_welcome')
        elif cmd == 'ride' and (key == ISLAND or self.sky in RAIN):
            self.start_lake_ride(i, key == ISLAND)

    def lake_enter(self, i, origin, z):
        """Suicune blocks the way as soon as someone comes from the ranch."""
        if (origin == RANCH and z == LAKE and self.tide_story['active']
            and self.lake_visible(FIRST) and FIRST not in self.busy_sites):
            self.tide_open(i, FIRST)

    def lake_place_visible(self, key):
        """None leaves the spring and Suicune to the common rules in rooms without the story."""
        if key == 'spring' or key == LEGEND and not self.tide_story['active']:
            return None
        return self.tide_story['active'] and self.lake_visible(key)

    def lake_place(self, point):
        key = point['id']
        if key == NET:
            point.update(kind='story', form='lapras', label='废网')
        elif key == FIRST:
            point.update(kind='story')
        elif key == SHORE:
            point.update(kind='story')
        elif key == 'spring':
            if not self.tide_story['active']:
                return None if self.settled(point) else point
            point['lakeSpring'] = 'clear' if NET in self.flags else 'dark'
        return point

    def lake_guests(self, z):
        if z != LAKE or not self.lake_dragon_here():
            return []
        return [dict(id=DRAGON, name='电龙', label='电龙', kind='story', form='ampharos', z=z, level=0,
                     x=DRAGON_SPOT[0], y=DRAGON_SPOT[1])]

    def lake_refuses(self, key):
        return (key == LEGEND and self.tide_story['active']
                and (not self.lake_visible(LEGEND) or self.shared_story_claimed(key)))

    def lake_trial_result(self, seats, key, outcome):
        if key == FIRST and outcome == 'A' and FIRST not in self.flags:
            self.flags[FIRST] = '灯塔下的电龙赶来帮忙，和我们一起击退了水君。它退到了湖心小岛。'
            self.lake_record(self.flags[FIRST])
            for result in self.results:
                if result:
                    result['lakeStory'] = AFTERMATH
        elif key == NET and outcome == 'A' and NET not in self.flags:
            self.flags[NET] = '打败了黑衣人，解开了拉普拉斯身上的废网。'
            self.flags['spring'] = '废网已经拖上岸，泉水重新流动了。'
            self.lake_record(self.flags[NET])
            if self.tide_story['active']:
                self.big_all('黑衣人撤走了，湖边安静了下来。')
            for i in seats:
                if self.results[i]:
                    self.results[i]['lakeStory'] = RESCUE
        elif key == LEGEND and outcome == 'A' and self.tide_story['active']:
            self.big_all('水君认可了你们。带着精灵球，就能邀请它同行。')

    def start_lake_ride(self, i, returning):
        if not returning and CROSSED not in self.flags:
            self.flags[CROSSED] = '骑着拉普拉斯登上了湖心小岛。'
            self.want_save = True
        start, end = (LAKE_ISLAND, LAKE_SHORE) if returning else (LAKE_SHORE, LAKE_ISLAND)
        for seat in ([0, 1] if self.solo else [i]):
            self.stop(seat)
            self.lake_rides[seat] = (self.now, center(*start), center(*end))
            self.grace[seat] = max(self.grace[seat], self.now + RIDE_TIME + 4)
            self.changes[seat] += 1

    def tick_lake(self):
        self.lake_landed()
        if self.tide_story['active']:
            for i, panel in enumerate(self.panel):
                if panel and panel[0] == LEGEND and not self.lake_visible(LEGEND):
                    self.panel[i] = None
                    self.changes[i] += 1
                    if self.sky not in RAIN:
                        self.notice(i, '雨停了，水君离开了湖心。')
        for i, ride in enumerate(self.lake_rides):
            if not ride or self.now < ride[0]+RIDE_TIME:
                continue
            self.lake_rides[i] = None
            end = ride[2]
            if self.solo and i:
                end = self.companion_landing(end, LAKE, i)
            self.players[i].update(pos=end, moving=False)
            self.changes[i] += 1
            self.want_save = True

    def lake_view(self, z):
        if z != LAKE:
            return {}
        return dict(swim=swimmers.active(z, self.life.night(self.now)), lakeBow=self.lake_bow(), lakeRides=[
            [*ride[1], *ride[2], min(1, (self.now-ride[0])/RIDE_TIME)] if ride else None
            for ride in self.lake_rides
        ])


# Character cards (format in people.py).
CARDS = {
    'suicune': dict(name='水君', look='suicune', zone=LAKE, line='（意念）湖会记得你们今天做的事。', moments=[
        (FIRST, '电龙赶来帮忙，我们一起击退了它。它踏着湖面回了湖心。'),
        ('seen:'+LEGEND, '胜利', '在湖心小岛上，听完了我们的回答。'),
        ('seen:caught:'+LEGEND, '愿意和我们一起走了。'),
    ]),
    'lapras': dict(name='拉普拉斯', look='lapras', zone=LAKE, line='（轻鸣）要过湖的话，我带你们去。', moments=[
        (NET, '我们解开它身上的废网，它游出两步，又掉头回来。'),
        (LAPRAS, '把背贴到水边，载我们横渡星落湖。'),
    ]),
}


def register(places):
    places.spot(FIRST, LAKE, 7, 23, '水君', 'boss', 'suicune', 10, terrain='water',
                stand=('ampharos', 14), prize=0)
    places.spot(NET, LAKE, 31, 32, '被网缠住的拉普拉斯', 'gym_staff', 'murkrow', 7, prize=0)
    places.spot(SHORE, LAKE, *LAKE_SHORE, '拉普拉斯渡口', 'story', 'lapras')
    places.spot(ISLAND, LAKE, *LAKE_ISLAND, '返回湖岸', 'story', 'lapras')


def panel(field, i, key, ticket):
    return field.lake_point(i, key, ticket) if field.tide_story['active'] else None


def resolve(field, i, key, cmd):
    if cmd == 'befriend' or not field.tide_story['active']:
        return COMMON
    field.lake_resolve(i, key, cmd)


EPISODE = Episode(
    'lake', LakeStory,
    register=register,
    places=frozenset(SITES | {LEGEND, 'spring'}),
    talks=frozenset(STORY),
    once={
        AFTERMATH: Once(still=lambda f, i: NET not in f.flags, mark='lakeStory'),
        RESCUE: Once(still=lambda f, i: not f.shared_story_claimed(LAPRAS), mark='lakeStory'),
        'lake_welcome': Once(),
    },
    again={
        FIRST: 'Suicune stands there until it is beaten',
    },
    visible=lambda f, key: f.lake_place_visible(key),
    point=lambda f, point: f.lake_place(point),
    extra_points=lambda f, z: f.lake_guests(z),
    panel=panel,
    resolve=resolve,
    start=lambda f: f.init_lake(),
    tick=lambda f, dt: f.tick_lake(),
    shares={LAPRAS: LAPRAS},
    partners={LAPRAS: ('lapras', 7, LAKE)},
    refuses=lambda f, i, key: f.lake_refuses(key),
    after_battle=lambda f, trial, outcome: f.lake_trial_result(trial.seats, trial.site['id'],
                                                               outcome),
    results={'lakeStory': lambda f, i, key: f.tide_open(i, key)},
    crossed=lambda f, i, origin, z: f.lake_enter(i, origin, z),
    holds=lambda f, i: bool(f.lake_rides[i]),
    calls_rain=lambda f: f.lake_waiting(),
    view=lambda f, i, z: dict(f.lake_view(z), lakeRain=f.lake_wet),
    goal=lambda f, i, home: f.lake_goal(i, home),
    goal_location=lambda f, i, key: f.lake_goal_location(i, key),
    migrate=lambda f: f.migrate_lake_claims(),
    cards=CARDS)
