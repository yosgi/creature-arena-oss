"""Starfall Lake: Suicune, the net, and Lapras, who then carries the two over the lake.

Here are the rules, the talks and what is saved. What one sees happen, and in which order it follows, is
in lake_stage.py, words and cells are in lake_data.py, the people of the lake in lake_folk.py.
"""
from math import dist

from field.awake import waits_for
from field.together import WITNESS
from stories.episode import COMMON, Episode, Once
from stories.lake_carp import AT, DEEP, DEEP_WATER, HINT
from stories.lake_data import (ABOVE, AT_THE_NET, BACK, BOARDWALK, COVE, DRIVEN_OFF, FAREWELL, FRONT, GIVE_UP, HER_BANK, INTRO, INTRO_AGAIN,
                               LAKE, LANDING, LATE, LATE_MEN, LATE_SUICUNE, LOOSE, MEN, NET_AGAIN, NET_CELL, NET_LINES, NET_SPOT, POSTS, REMATCH,
                               REMATCH_AGAIN, TIES, WATER, WAY_AFLOAT, WAY_NORTH, WAY_NOTE, WHY_LIGHT, WHY_PHOTO)
from stories.lake_stage import (AFTER, AFTERMATH, ASKED, CAME, FIRST, FREED, GIVEN_UP, HEAR, HEARD, KNOT, LEFT, NEAR, NET,
                                OFF, POCKET, RESCUE, SEEN, SWUM, WELCOME, WONDER, LakeStage)
from stories.little_one import ASKS, LittleOne
from stories.ranch import FRAUD, RANCH
from world import swimmers
from world.places import SPOTS
from world.boxes import creature, person
from world.regions import LAKE_ISLAND, LAKE_ISLAND_CELLS, LAKE_SHORE, TILE, Z, cell, center, clear  # noqa: F401
from world.sky import RAIN

SHORE = 'lake_shore'
ISLAND = 'lake_island'
LEGEND = 'suicune'
LAPRAS = 'lake_lapras'
DRAGON = 'lake_dragon'  # after the battle, Ampharos before it leaves
TIED = 'lake_tied'  # Lapras in the cove, from the battle until she lies at the landing
STORY = {FIRST, NET, SHORE, ISLAND, LEGEND, AFTERMATH, POCKET, HEAR, GIVEN_UP, FREED, RESCUE, WONDER, DRAGON, TIED, 'spring', WELCOME}
SITES = {FIRST, NET, SHORE, ISLAND, TIED, DEEP, *KNOT}
BIG = 62  # pixels from which Suicune answers: at any of its feet, whichever way one looks
# Around the net as web/maps/starfall_lake_story.js draws it, with room for a float beside it.
NET_BOX = tuple(n+d for n, d in zip(center(*NET_CELL)*2, (-46, -46, 46, 29)))
# The places of each talk: Lapras can be asked along in the cove and at the landing.
SCENES = {**dict.fromkeys((FIRST, AFTERMATH, POCKET, HEAR, DRAGON), (BOARDWALK,)),
          **dict.fromkeys((NET, TIED, GIVEN_UP, FREED), (COVE,)),
          **dict.fromkeys((RESCUE, WELCOME, WONDER, SHORE), (COVE, LANDING)),
          **dict.fromkeys((ISLAND, LEGEND), (LANDING,))}
# reached the island on Lapras: the way is known, so no more rainbow at the dock
CROSSED = 'lake_crossed'
RIDE_TIME = 2.4
CLEAR = 90  # seconds the weather is left alone at the landing before the first crossing: then the rain shows the way
HER_SHORE, HER_ISLAND = (30, 18), (28, 16)  # where Lapras lies in the water beside the two landings
LARGE, NETTED, TALL = (64, 60), (92, 72), (44, 50)  # pixels: Lapras, the net over her, Ampharos


class LakeStory(LakeStage, LittleOne):
    def init_lake(self):
        self.lake_rides = [None, None]
        self.lake_dry = None  # since when Lapras is with them and somebody is at the lake
        self.lake_heed = None  # when Lapras in the net last looked at the posts
        self.lake_cove = False  # Lapras is still where she was freed, as long as somebody is near
        self.init_lake_stage()
        self.init_little_one()

    def lake_visible(self, key):
        met = FIRST in self.flags
        rescued = NET in self.flags
        if key == FIRST:
            return not met and SEEN in self.flags
        if key == NET:
            return met and not rescued and self.flags.get(CAME) not in ('beaten', 'gone')
        if key in KNOT:
            return KNOT.index(key) in self.lake_knots()
        if key == SHORE:
            return rescued and SWUM in self.flags and (not self.lake_sails() or self.lake_greets())
        if key == LEGEND:
            # It stands there until it comes along, so that whoever crosses sees it from afar. Then it is
            # with them, and the island is quiet.
            return LAPRAS in self.flags and not self.shared_story_claimed(LEGEND)
        if key == DEEP:
            return self.lake_deep_open()
        if key == TIED:
            return self.lake_in_cove()
        return LAPRAS in self.flags and not self.lake_sails()

    def lake_sails(self):
        """Lapras travels with the team now: it no longer waits at the boardwalk, and people ride
        it across the lake themselves.
        """
        return LAPRAS in self.flags and self.shared_story_claimed(LAPRAS)

    def lake_greets(self):
        """They read how she comes along, or are about to: until then she lies where they asked her."""
        return any(self.attends(i, WELCOME) and waits_for(self, i) for i in self.team(0))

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
        return cell(pos) in LAKE_ISLAND_CELLS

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
        return 'wait' if any(self.panel[i] and self.players[i]['region'] == LAKE and waits_for(self, i) for i in range(2)) else True

    def lake_waiting(self):
        """Lapras is along, Suicune is not beaten or has not joined, and someone is on the island or rides
        towards it: the rain stays around Suicune and stops when they leave. On foot everybody keeps the
        weather of the day, for a Magikarp jumps at the boardwalk only when it is dry (lake_carp.py).
        Only the first crossing is shown by rain at the dock (lake_bow), and not before CLEAR seconds.
        It starts within a distance and stops a little beyond it, so that nobody switches it on and off
        along the edge. After a win it still rains there, so that Suicune can be invited later; the sky
        clears once it joins.
        """
        # The first weather is chosen before the story state exists.
        more = 1.3 if getattr(self, 'lake_wet', False) else 1
        shown = self.lake_shows_way()
        self.lake_wet = bool(
            getattr(self, 'tide_story', {}).get('active') and LAPRAS in self.flags
            and any(p['region'] == LAKE and (
                        self.on_island(p['pos'])
                        or p.get('ride') and self.afloat(i) and dist(p['pos'], center(*LAKE_ISLAND)) < 10*TILE*more
                        or shown and self.from_island(p['pos']) < 4*TILE*more)
                    for i, p in enumerate(self.players[:1 if self.solo else 2]))
            and not (self.lake_cleared() and self.shared_story_claimed(LEGEND)))
        return self.lake_wet

    def lake_shows_way(self):
        """Whether the rain may begin at the dock already: before the first crossing, after some dry time."""
        if not self.lake_first_crossing() or self.lake_carp_plays():
            return False
        if self.lake_dry is None and any(self.players[i]['region'] == LAKE for i in self.lake_people()):
            self.lake_dry = self.now
        return self.lake_dry is not None and self.now-self.lake_dry >= CLEAR

    @staticmethod
    def from_island(pos):
        """Distance in pixels from the line between the dock and the island north of it."""
        (x, low), (_, high) = center(*LAKE_SHORE), center(*LAKE_ISLAND)
        return dist(pos, (x, min(max(pos[1], high), low)))

    def lake_goal(self, i, home):
        """Next step at the lake: Suicune, the net, then inviting Lapras. After that the signpost
        points to the next part of the main story; Suicune is optional and only a goal for
        someone already on the island.
        """
        if (home not in (LAKE, RANCH) or not self.tide_story['active'] or FRAUD not in self.flags
            or self.lake_cleared() or home == RANCH and LAKE not in self.story_regions()):
            return None
        if home == LAKE and self.on_island(self.players[i]['pos']) and self.lake_visible(LEGEND):
            return LEGEND  # already on the island, so point at Suicune
        if self.shared_story_claimed(LAPRAS):
            return None
        return FIRST if FIRST not in self.flags else SHORE if NET in self.flags else self.lake_net_goal()

    def lake_net_goal(self):
        """Whoever has beaten the men in black still has to untie her."""
        return next((KNOT[n] for n in self.lake_knots()), NET)

    def lake_goal_location(self, i, key):
        """Until they have seen it, nobody knows who waits there."""
        if key == NET:
            name = '泉眼旁的拉普拉斯' if CAME in self.flags else '南岸的泉眼'
            hint = '一张粗网缠住了它。先让黑衣人松手。' if CAME in self.flags else '有东西在撞木桩，声音是从那边来的。'
            return dict(id=NET, name=name, z=LAKE, x=NET_SPOT[0], y=NET_SPOT[1], next=hint)
        if key in KNOT:
            x, y = TIES[KNOT.index(key)]
            return dict(id=key, name='木桩上的绳结', z=LAKE, x=x, y=y, next='两根木桩，一边一个结。解开它，拉普拉斯就自由了。')
        if key != FIRST:
            return None
        if self.players[i]['region'] == LAKE and SEEN in self.flags:
            name, hint = '水君', '它站在栈道边的水面上，等着你们回答。'
        elif self.players[i]['region'] == LAKE:
            name, hint = '湖上的栈道', '水发黑，风也不对劲。沿着栈道往前走走看。'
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
            title, rows = '水君', INTRO if self.told_long(i, FIRST, ticket) else INTRO_AGAIN
            if key not in self.busy_sites:
                buttons = [['accept', '迎战水君']]
        elif key == AFTERMATH:
            title = '水君去了湖心'
            rows = self.lake_late(i, key, ticket) or DRIVEN_OFF
        elif key == POCKET:
            title = '电龙'
            rows = self.lake_late(i, key, ticket) or (WHY_PHOTO if 'tide_photo' in self.flags else WHY_LIGHT)
        elif key in (HEAR, GIVEN_UP, FREED, WONDER):
            title, rows = {HEAR: ('泉眼那边', FAREWELL), GIVEN_UP: ('黑衣人', GIVE_UP),
                           FREED: ('拉普拉斯', LOOSE), WONDER: ('黑衣人', ABOVE)}[key]
            rows = self.lake_late(i, key, ticket) or rows
        elif key == DRAGON:
            title, rows = '电龙', (('电龙', '（轻鸣）'),)
        elif key == TIED:
            title, rows = '拉普拉斯', self.page(ticket, self.lake_tied_rows, 'tied')
        elif key == NET:
            title, rows = '泉眼旁的拉普拉斯', NET_LINES if self.told_long(i, NET, ticket) else NET_AGAIN
            if key not in self.busy_sites:
                buttons = self.fight_buttons(i)
        elif key == 'lake_welcome':
            title = '新的同行伙伴'
            # The rain round Suicune only begins near the landing: say it falls only where it does.
            rows = (('A', '以后就是一家人啦，拉普拉斯！'), ('旁白', '天色暗了下来，细细的雨点落在湖面上。拉普拉斯抬起头，朝湖心叫了一声。')
                    if rainbow and not self.lake_cleared() else ('旁白', '拉普拉斯抬起头，朝湖心轻轻叫了一声。'),
                    WAY_NORTH if not self.lake_cleared() and self.page(ticket, lambda: self.lake_south(i), 'south') else
                    ('B', '水君就在那座小岛上。想去的话，走到水边骑上拉普拉斯，两个人一起过去。今天不去也没事，它又不会跑。',
                     '水君就在那座小岛上。想去的话，走到水边骑上拉普拉斯就行。今天不去也没事，它又不会跑。') if not self.lake_cleared()
                    else ('B', '以后要过湖，走到水边叫它一声就行。'))
        elif key == 'spring':
            title = '星落湖的泉眼'
            rows = (('旁白', '废网已经拖上岸，清水从石缝里流了出来。' if NET in self.flags else
                     '积水发黑。水底有根绳子，从这儿一直拖向湖湾那边。' if FIRST in self.flags else
                     '积水发黑，泉水堵住了，一个泡也不冒。'),)
        elif key == SHORE and self.lake_sails():
            # She lies there while the friend still reads how she comes along.
            title, rows = '拉普拉斯', (('拉普拉斯', '（轻鸣）'), ('旁白', '它把背贴到水边，等着你们。'))
        elif key == RESCUE or key == SHORE and LAPRAS not in self.flags:
            title = '拉普拉斯'
            rows = BACK if key == RESCUE else (('旁白', '拉普拉斯靠在岸边，抬起头看着你。'),)
            if NET in self.flags and not self.shared_story_claimed(LAPRAS):
                buttons = [['join', '邀请拉普拉斯加入队伍']]
        elif key in (SHORE, ISLAND):
            title = '湖心航线'
            if key == ISLAND:
                rows = (('B', '拉普拉斯在等我们。想回岸边，随时都能走。', '拉普拉斯还等在水边。想回岸边，随时都能走。'),)
                buttons = [['ride', '骑拉普拉斯回岸']]
            elif rainbow:
                rows = (
                    ('旁白', '雨点落在水面上，湖心的小岛在雨里若隐若现。'),
                    ('A', '水君在那里。拉普拉斯，你愿意带我们过去吗？', '水君在那里。拉普拉斯，你愿意带我过去吗？')
                    if self.lake_visible(LEGEND) else ('A', '拉普拉斯，我们再去岛上看看吧。'),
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
            rows = (('旁白', '水君已经加入了队伍。'),)
        else:
            title = '水君'
            won = self.seen[i].get(LEGEND) == '胜利'
            rows = (('水君', '（意念）湖会记得你们今天做的事。'),) if won else (
                REMATCH if self.told_long(i, LEGEND, ticket) else REMATCH_AGAIN)
            if won:
                rows += (('旁白', '水君停在你面前，等着你的决定。'),)
                if self.life.bags[i]['balls'] > 0 and not self.ch4_holding(i):
                    buttons = [['befriend', '邀请水君同行 · 1 球']]
                else:
                    rows += (('旁白', '需要随身携带一颗精灵球才能邀请它。'),)
            elif key not in self.busy_sites:
                buttons = self.fight_buttons(i)
        form = SPOTS[key]['form'] if key in SPOTS else ''
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.lake_say(i, rows, key),
                                     buttons=buttons, form=form, level=0))

    def lake_say(self, i, rows, key=None):
        """The words as they fit who is there: a friend who is away or not connected says nothing."""
        ticket = self.panel[i][1] if self.panel[i] else self.ticket
        if self.page(ticket, lambda: self.lake_together(i, key), 'both'):  # nobody's page changes while they read
            return self.tide_lines([row[:2] for row in rows])
        # A friend who listens from afar reads the same words of the same speaker: else a shared picture
        # would show the talk in two boxes.
        speaks = self.page(ticket, lambda: i, 'speaks')
        return self.tide_lines([('AB'[speaks] if row[0] in ('A', 'B') else row[0], row[-1]) for row in rows])

    def lake_cast(self, i, key):
        """Whom this talk is about, for as long as they are there (field/staging.py): both trainers come to them."""
        flags = self.flags
        if key in (AFTERMATH, POCKET):
            at = self.lake_place_of('ampharos')
            return at and [creature(at[0]/TILE-.5, at[1]/TILE-.5, *TALL)]
        if key == GIVEN_UP:
            return flags.get(CAME) == 'beaten' and [creature(*NET_CELL, *NETTED), *(person(*at) for at in MEN)] or None
        if key == FREED:
            return SWUM not in flags and [creature(*NET_CELL, *LARGE)] or None
        if key == RESCUE and self.lake_sails() or SWUM not in flags:
            return None
        if self.lake_cove:
            return [creature(*HER_BANK, *LARGE)]
        # Whoever hears of it later, somewhere else, is not fetched to the landing.
        return self.lake_near(i, HER_SHORE) and [creature(*HER_SHORE, *LARGE)] or None

    def lake_tied_rows(self):
        """What Lapras answers in the net: she looks at the posts that still hold her."""
        tied = [n for n in (0, 1) if KNOT[n] not in self.flags]
        if NET in self.flags or not tied:
            return (('拉普拉斯', '（轻鸣）'),)
        if len(tied) == 2:
            return (('拉普拉斯', '（轻鸣）'), ('旁白', '它看看左边的木桩，又看看右边的木桩。绳子就系在那儿。'),
                    ('B', '绳结在木桩上！我们一人解一边。', '绳结在木桩上！过去解开它。'))
        return (('拉普拉斯', '（轻鸣）'), ('旁白', '它转过头，看着右边那根木桩。' if tied[0] else '它转过头，看着左边那根木桩。'),
                ('A', '还剩一个结。'))

    def lake_together(self, i, key):
        """Whether the friend takes part in this talk: beside this trainer, or both at places of its scene."""
        if self.solo:
            return True
        j = self.company(i)
        if j is None:
            return False
        a, b = self.players[i]['pos'], self.players[j]['pos']
        who = self.lake_folk.get(key)
        scenes = [[who['pos']]] if who else [[center(*spot) for spot in scene] for scene in SCENES.get(key, ())]
        return dist(a, b) <= WITNESS or any(
            all(min(dist(p, spot) for spot in scene) <= WITNESS for p in (a, b)) for scene in scenes)

    def lake_late(self, i, key, ticket):
        """What somebody reads who hears of it only when it is over, or who is further on already.
        None for whoever is there."""
        return self.page(ticket, lambda: self.lake_late_rows(i, key), 'late')

    def lake_late_rows(self, i, key):
        flags, dragon = self.flags, self.lake_place_of('ampharos')
        if key == HEAR and CAME not in flags and self.lake_at_net(i):
            return AT_THE_NET
        beside = dragon and self.players[i]['region'] == LAKE and dist(self.players[i]['pos'], dragon) < NEAR
        over = {AFTERMATH: not beside, POCKET: not beside, HEAR: CAME in flags or not dragon,
                GIVEN_UP: flags.get(CAME) == 'gone', FREED: SWUM in flags}
        if not over.get(key):
            return None
        met = {AFTERMATH: (FIRST, LATE_SUICUNE), GIVEN_UP: (NET, LATE_MEN)}.get(key)
        told = {AFTERMATH: 'aftermath', POCKET: 'photo' if 'tide_photo' in flags else 'light', HEAR: 'hear',
                GIVEN_UP: 'give_up', FREED: 'loose'}[key]
        return (*((('旁白', met[1]),) if met and not self.heard_long(i, met[0]) else ()), ('旁白', LATE[told]))

    def lake_record(self, message):
        for seat in ([0] if self.solo else [0, 1]):
            self.record(seat, message)
        self.want_save = True

    def lake_resolve(self, i, key, cmd):
        if key in (DRAGON, TIED):
            return
        p = self.players[i]
        s = SPOTS[NET] if key == RESCUE else self.nearest(i, key)
        # Her thanks may be read later, anywhere at the lake, and the button in it works there too.
        reach = 80 if key == FIRST else float('inf') if key == RESCUE else s and s.get('reach', 46)
        if p['region'] != LAKE or not s or dist(p['pos'], center(s['x'], s['y'])) > reach:
            return
        if cmd == 'accept':
            # Suicune meets both trainers: a friend at the lake who is free is asked along, otherwise one
            # trainer holds out alone.
            self.story_fight(i, key, self.solo or self.side_by_side(i, key))
        elif cmd in ('fight', 'coop'):
            self.story_fight(i, key, cmd == 'coop')
        elif (cmd == 'join' and key in (RESCUE, SHORE) and NET in self.flags
              and not self.shared_story_claimed(LAPRAS)):
            self.join_team(i, LAPRAS)
            if LAPRAS not in self.flags:
                self.flags[LAPRAS] = '拉普拉斯愿意载两位训练家横渡星落湖。'
                self.lake_record(self.flags[LAPRAS])
                if not self.lake_cleared():
                    self.lake_record(WAY_NOTE)
            self.want_save = True
            for seat in self.team(i):
                if seat == i or self.panel[seat] and self.panel[seat][0] in (RESCUE, SHORE):
                    self.tide_open(seat, WELCOME)
        elif cmd == 'ride' and (key == ISLAND or self.sky in RAIN):
            self.start_lake_ride(i, key == ISLAND)

    def lake_place_visible(self, key):
        """None leaves the spring and Suicune to the common rules in rooms without the story."""
        if key == 'spring' or key == LEGEND and not self.tide_story['active']:
            return None
        return self.tide_story['active'] and self.lake_visible(key)

    def lake_place(self, point):
        key = point['id']
        at = None
        if key == NET:
            # Nobody knows who is there before the net has been seen.
            point.update(kind='story', form='lapras', **(dict(label='帮忙 · 拉普拉斯') if CAME in self.flags else dict(name='南岸的泉眼')))
            at = NET_CELL
        elif key == TIED:
            point.update(label='看看拉普拉斯', form='lapras', level=0)
            at = NET_CELL
        elif key == FIRST:
            point.update(kind='story')
            at = WATER
        elif key in KNOT:
            at = POSTS[KNOT.index(key)]
        elif key == SHORE:
            point.update(kind='story')
            at = HER_SHORE
            if self.lake_cove:
                point.update(x=NET_SPOT[0], y=NET_SPOT[1], reach=6*TILE)
                at = HER_BANK if SWUM in self.flags else NET_CELL
                point['cove'] = 1
        elif key == ISLAND:
            at = HER_ISLAND
        elif key == LEGEND:
            point.update(reach=BIG)
        elif key == DEEP:
            point.update(reach=HINT*TILE, quiet=True, mark=DEEP_WATER)
        elif key == 'spring':
            if not self.tide_story['active']:
                return None if self.settled(point) else point
            point['lakeSpring'] = 'clear' if NET in self.flags else 'dark'
        if at:
            u, v = center(*at)
            point.update(lake=key, px=u, py=v)  # drawn by web/maps/starfall_lake_story.js
        return point

    def lake_buttons(self, i, spots):
        """What a press does for this trainer: whoever has beaten Suicune is asked by nobody to fight again."""
        self.lake_deep_button(i, spots)
        for spot in spots:
            if spot['id'] == LEGEND and self.seen[i].get(LEGEND) == '胜利':
                spot['verb'] = '邀请'

    def lake_touch(self, i, key):
        """Standing beside it: the knots are for the hands, and at the net the men in black come first."""
        if key in KNOT:
            self.lake_untie(i, KNOT.index(key))
            return True
        if key == TIED:
            self.lake_heed = self.now
            self.refresh = 0
        # The deep water is for the jump alone (lake_carp.py): there is nothing to read.
        return key == DEEP or key == NET and CAME not in self.flags

    def lake_guests(self, z):
        out = []
        # Not while it walks: nobody holds it up.
        dragon = z == LAKE and LEFT in self.flags and OFF not in self.flags and self.lake_stands('ampharos')
        if dragon:
            x, y = cell(dragon)
            out.append(dict(id=DRAGON, name='电龙', label='看看电龙', kind='story', form='ampharos', z=z, level=0,
                            x=x, y=y, lake=DRAGON, px=dragon[0], py=dragon[1]))
        return out

    def lake_in_cove(self):
        """Lapras is in the cove and has no other place there: after the battle, until she can be asked along."""
        return bool(self.tide_story['active'] and self.flags.get(CAME) in ('beaten', 'gone') and SWUM not in self.flags)

    def lake_refuses(self, key):
        return (key == LEGEND and self.tide_story['active']
                and not self.lake_visible(LEGEND))

    def lake_trial_result(self, seats, key, outcome):
        if key == FIRST and outcome == 'A' and FIRST not in self.flags:
            self.flags[FIRST] = '灯塔下的电龙赶来帮忙，和我们一起击退了水君。它退到了湖心小岛。'
            self.lake_record(self.flags[FIRST])
            for result in self.results:
                if result:
                    result['lakeStory'] = AFTERMATH
        elif key == NET and outcome == 'A' and NET not in self.flags and self.flags.get(CAME) not in ('beaten', 'gone'):
            self.flags[CAME] = 'beaten'
            self.want_save = True
            for i in seats:
                if self.results[i]:
                    self.results[i]['lakeStory'] = GIVEN_UP
        elif key == LEGEND and outcome == 'A' and self.tide_story['active']:
            self.big_all('水君认可了你们。带着精灵球，就能邀请它同行。')

    def lake_told(self, i, key):
        """The result of a battle was closed: what is said about it. At the boardwalk one first sees Ampharos
        come and Suicune go (lake_after)."""
        if key != AFTERMATH or self.players[i]['region'] != LAKE:
            self.tide_open(i, key)

    def lake_net_open(self):
        """The last knot is loose: from now on the road past the lake is free."""
        self.flags[NET] = '打败了黑衣人，解开了拉普拉斯身上的废网。'
        self.flags['spring'] = '废网已经拖上岸，泉水重新流动了。'
        self.lake_cove = True
        self.lake_record(self.flags[NET])

    def lake_save(self):
        """Where Ampharos is and whether Lapras lies in the cove, so that both are there again, and the morning on
        which the Magikarp has jumped (lake_carp.py)."""
        return dict(dragon=[round(v, 1) for v in self.lake_dragon] if self.lake_dragon else None, cove=self.lake_cove,
                    leapt=self.lake_visit)

    def lake_load(self, saved):
        at = saved.get('dragon') if isinstance(saved, dict) else None
        if (isinstance(at, list) and len(at) == 2 and all(type(v) in (int, float) for v in at)
                and clear(at, LAKE)):
            self.lake_dragon = [float(v) for v in at]
        self.lake_cove = isinstance(saved, dict) and saved.get('cove') is True
        leapt = saved.get('leapt') if isinstance(saved, dict) else None
        self.lake_visit = leapt if type(leapt) is int else None

    def settle_lake(self, save):
        """A save from before these scenes could be watched: what lies behind them has happened."""
        if save.get('lake') is not None:
            return
        done = [*AFTER, HEARD]*(FIRST in self.flags)
        if NET in self.flags:
            self.flags.setdefault(CAME, 'gone')
            done += [*KNOT, 'lake_freed', SWUM, ASKED]
        for flag in done:
            self.flags.setdefault(flag, '1')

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

    def tick_lake(self, dt=0):
        self.lake_landed()
        self.tick_lake_stage(dt)
        self.tick_little_one()
        for i in range(1 if self.solo else 2):
            if self.lake_first_crossing() and self.afloat(i) and self.lake_south(i) and not self.lake_cleared():
                self.sea_say(i, 'lake_way', WAY_AFLOAT, 120)
        if self.lake_cove and (self.lake_unseen(center(*NET_CELL)) or self.lake_sails() and not self.lake_greets()):
            self.lake_cove = False  # nobody saw her swim over to the landing
        if self.tide_story['active']:
            for i, panel in enumerate(self.panel):
                if panel and panel[0] == LEGEND and not self.lake_visible(LEGEND):
                    self.panel[i] = None  # it goes with them now
                    self.changes[i] += 1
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
        return dict(lake=self.lake_stage_view() if self.tide_story['active'] else None, swim=swimmers.active(z, self.life.night(self.now)), lakeBow=self.lake_bow(), lakeRides=[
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
    places.spot(FIRST, LAKE, *FRONT, '水君', 'boss', 'suicune', 10, terrain='water',
                stand=('ampharos', 14), prize=0)
    places.spot(NET, LAKE, *NET_SPOT, '被网缠住的拉普拉斯', 'gym_staff', 'murkrow', 7, prize=0, foe='黑衣人')
    places.spot(SHORE, LAKE, *LAKE_SHORE, '拉普拉斯渡口', 'story', 'lapras')
    places.spot(ISLAND, LAKE, *LAKE_ISLAND, '返回湖岸', 'story', 'lapras')
    # A place of its own: whatever is not in SPOTS cannot be chosen (field/trip.py).
    places.spot(DEEP, LAKE, *AT, '栈道边的深水', 'story', transient=True)
    places.spot(TIED, LAKE, *NET_SPOT, '拉普拉斯', 'story', 'lapras', transient=True)
    for key, at in zip(KNOT, TIES):
        places.spot(key, LAKE, *at, '绳结', 'story', transient=True)
        places.VERBS[key] = '解绳结'


def panel(field, i, key, ticket):
    if key == ASKS:
        return field.little_point(i, ticket)
    return field.lake_point(i, key, ticket) if field.tide_story['active'] else None


def resolve(field, i, key, cmd):
    if key == ASKS:
        return field.little_answers(i, cmd)
    if cmd == 'befriend' or not field.tide_story['active']:
        return COMMON
    field.lake_resolve(i, key, cmd)


EPISODE = Episode(
    'lake', LakeStory,
    register=register,
    places=frozenset(SITES | {LEGEND, 'spring'}),
    talks=frozenset(STORY | {ASKS}),
    once={
        # After a restart one first sees what it is about. Whoever was away hears of all of it later (lake_late).
        AFTERMATH: Once(still=lambda f, i: LEFT in f.flags, mark='lakeStory', cast=lambda f, i: f.lake_cast(i, AFTERMATH)),
        POCKET: Once(cast=lambda f, i: f.lake_cast(i, POCKET)),
        HEAR: Once(),
        GIVEN_UP: Once(mark='lakeStory', cast=lambda f, i: f.lake_cast(i, GIVEN_UP)),
        FREED: Once(cast=lambda f, i: f.lake_cast(i, FREED)),
        RESCUE: Once(cast=lambda f, i: f.lake_cast(i, RESCUE)),
        WELCOME: Once(cast=lambda f, i: f.lake_cast(i, WELCOME)),
        WONDER: Once(),
    },
    again={
        FIRST: 'Suicune stands there until it is beaten',
        NET: 'the men in black stand there until they are beaten',
        ASKS: 'it keeps its mark until it is answered, and asks again',
    },
    told={FIRST: lambda f, i: FIRST in f.flags, NET: lambda f, i: NET in f.flags,
          LEGEND: lambda f, i: LEGEND in f.seen[i]},
    touch=lambda f, i, key: f.lake_touch(i, key),
    visible=lambda f, key: f.lake_place_visible(key),
    point=lambda f, point: f.lake_place(point),
    decorate=lambda f, i, spots: f.lake_buttons(i, spots),
    extra_points=lambda f, z: f.lake_guests(z),
    panel=panel,
    resolve=resolve,
    dismiss=lambda f, i: f.little_put_off(i),
    start=lambda f: f.init_lake(),
    tick=lambda f, dt: f.tick_lake(dt) or f.lake_moves(),
    shares={LAPRAS: LAPRAS},
    partners={LAPRAS: ('lapras', 7, LAKE)},
    refuses=lambda f, i, key: f.lake_refuses(key),
    after_battle=lambda f, trial, outcome: f.lake_trial_result(trial.seats, trial.site['id'],
                                                               outcome),
    results={'lakeStory': lambda f, i, key: f.lake_told(i, key)},
    holds=lambda f, i: f.lake_held(i),
    no_float=lambda f, z: (NET_BOX,) if z == LAKE and f.lake_black() else (),
    playing=lambda f: f.lake_playing(),
    hush=lambda f, i: f.lake_hush(i),
    # No small talk from the men in black until the net is off.
    tense=lambda f, z: z == LAKE and CAME in f.flags and f.lake_black(),
    attends=lambda f, i: f.lake_attends(i),
    people=lambda f, z: f.lake_stand(z),
    calls_rain=lambda f: f.lake_waiting(),
    view=lambda f, i, z: dict(f.lake_view(z), lakeRain=f.lake_wet, grown=f.little_view(i)),
    goal=lambda f, i, home: f.lake_goal(i, home),
    goal_location=lambda f, i, key: f.lake_goal_location(i, key),
    migrate=lambda f: f.migrate_lake_claims(),
    save_key='lake',
    save=lambda f: f.lake_save(),
    load=lambda f, value: f.lake_load(value),
    settle=lambda f, save: f.settle_lake(save),
    cards=CARDS)
