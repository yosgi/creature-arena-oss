"""Ampharos at the lighthouse: the photo with it, the old photo inside the lighthouse, its
greeting and petting.
Uncle Qiao takes a picture of both trainers with Ampharos for the journal. In the lighthouse
stands an old photo of its trainer with a young Mareep.
Later chapters can use the photo:
- whether it was taken: flags[PHOTO_FLAG], shared by the team;
- its content: dragon_photo(), or None. The looks of both trainers are fixed at the time of the
picture.
"""
from math import dist

from field.awake import waits_for
from stories.tide_scenes import along, heading, length, walk_way
from world.places import SPOTS
from world.regions import OUTDOORS, TOWN, center, clear
from world.sky import RAIN

PHOTO_FLAG = 'tide_photo'
# The old photo found in the wreck (stories.bay.PHOTO, not imported here to avoid a cycle).
BAY_PHOTO = 'bay_photo'
LEAD, PRINT, OLD = 'dragon_photo', 'dragon_print', 'old_photo'
# Two panels without a place on the map. OLD is a real place in the lighthouse.
PHOTO_PANELS = {LEAD, PRINT}
DRAGON_SPOTS = {'lamplight', OLD}
NOTE = '乔叔在灯塔下给我们和电龙拍了一张合照。'
# A friend within this distance (pixels) with free hands looks at the new photo as well.
NEARBY = 200
# Ampharos's gestures and their length in seconds (same as in web/dragon.js), how near counts as
# meeting it, how far as leaving, and the pause between two greetings.
GREET, WELCOME, PET = 'greet', 'welcome', 'pet'
ACT_TIME = {GREET: 1.8, WELCOME: 2.8, PET: 3.9}
PHOTO_WAITS = 12  # seconds the picture somebody asked for waits until nobody pets it any more
GREET_NEAR, GREET_FAR, GREET_REST = 110, 240, 60
# An arm is 13 pixels long, so whoever pets it walks up to its left or right, as far from its feet as
# this: alone, when it bows to the side, or two at once, when it bows straight ahead. A little further
# back than its feet, which brings the hand to the height of its head.
PET_SIDE, PET_PAIR, PET_BACK = 33, 22, 15
PET_PACE = 95  # pixels per second

PETTED = ('电龙眯起眼睛，往你身边蹭了蹭。', '电龙闭上眼睛，喉咙里轻轻咕噜了一声。', '电龙的头暖暖的，还带着一点太阳的味道。')
LEAD_FED = (
    ('乔叔', '都别动，就这样！我上楼拿相机。'),
    ('A', '要拍照吗？'),
    ('B', '一起拍吧。电龙也来！'),
    ('旁白', '电龙看了看你们，在中间坐得直直的。'),
    ('乔叔', '再靠近一点，灯塔也要拍进去。好，看这边！'),
)
LEAD_KEPT = (
    ('乔叔', '它肯让你们陪着坐，可不容易。等着，我上楼拿相机。'),
    ('B', '我们和电龙一起拍一张吧。'),
    ('旁白', '电龙还望着海面。过了一会儿，它自己转过头来了。'),
    ('乔叔', '对，就这样。看这边！'),
)
LEAD_FED_ALONE = (  # as many lines: it looks into the camera at the fourth
    LEAD_FED[0],
    ('*', '要拍照吗？'),
    ('*', '电龙也来！'),
    ('旁白', '电龙看了看你，坐得直直的。'),
    LEAD_FED[4],
)
LEAD_KEPT_ALONE = (
    ('乔叔', '它肯让你陪着坐，可不容易。等着，我上楼拿相机。'),
    ('*', '我和电龙一起拍一张吧。'),
    *LEAD_KEPT[2:],
)
PRINT_LINES = (
    ('旁白', '咔嚓。'),
    ('B', '你怎么没看镜头呀？'),
    ('A', '是它的尾巴太亮了。'),
    ('乔叔', '这张你们带走。我再洗一张摆在灯塔里，跟那张旧照片放在一块儿。'),
    ('A', '等找到它的主人，就拿这张给他看。'),
)
PRINT_ALONE = (
    PRINT_LINES[0],
    ('*', '哎，我没看镜头。……是它的尾巴太亮了。'),
    PRINT_LINES[3],
    ('*', PRINT_LINES[4][1]),
)
OLD_LINES = (
    ('旁白', '小桌上立着一张旧照片，边角都磨白了。一个人站在灯塔下，背对着镜头，怀里抱着一只小小的咩利羊。'),
    ('旁白', '相框背面写着一行铅笔字：「今天它肯跟我回家了。」'),
)
OLD_LINK = (
    ('旁白', '旁边摆着你们和电龙的合照，相框还是新的。'),
    ('B', '你看这只咩利羊，尾巴尖上也亮着一点光。'),
    ('A', '是电龙小时候。那这个人，就是它在等的人。'),
    ('B', '只拍到了背影……没关系，电龙认得他。'),
)


OLD_LINK_ALONE = (
    OLD_LINK[0],
    ('*', '这只咩利羊，尾巴尖上也亮着一点光。是电龙小时候。'),
    ('*', '那这个人，就是它在等的人。只拍到了背影……没关系，电龙认得他。'),
)


def clean_photo(raw):
    """The saved photo, with one look per trainer, or None for bad data."""
    looks = raw.get('looks') if isinstance(raw, dict) else None
    if not isinstance(looks, list) or len(looks) != 2:
        return None
    out = []
    for p in looks:
        if not isinstance(p, dict) or type(p.get('look')) is not int or not 0 <= p['look'] <= 7:
            return None
        worn = p.get('accessories')
        out.append(dict(look=p['look'], outfit=p['outfit'] if isinstance(p.get('outfit'), str)
                        else '', accessories={k: v for k, v in (worn if isinstance(worn, dict)
                                                                else {}).items()
                                              if isinstance(k, str) and isinstance(v, str)}))
    shot = dict(looks=out, fed=raw.get('fed') is True)
    # The light it was taken in. Pictures of older saves have none and keep their evening sky.
    if type(raw.get('minutes')) is int and 0 <= raw['minutes'] < 1440:
        shot.update(minutes=raw['minutes'], wet=raw.get('wet') is True)
    return shot


class DragonPhoto:
    def dragon_photo(self):
        return self.tide_story.get('photo') if PHOTO_FLAG in self.flags else None

    def load_dragon_photo(self, value):
        """Photo and flag exist together or not at all. If one is missing, the photo counts as not
        taken and can still be taken on the next visit.
        """
        photo = clean_photo(value.get('photo')) if PHOTO_FLAG in self.flags else None
        self.tide_story['photo'] = photo
        if photo is None:
            self.flags.pop(PHOTO_FLAG, None)

    def near_dragon(self, i, reach):
        p, s = self.players[i], SPOTS['lamplight']
        return p['region'] == TOWN and dist(p['pos'], center(s['x'], s['y'])) <= reach

    def near_dragon_stands(self, person):
        """Whether this resident is in the picture with Ampharos."""
        s = SPOTS['lamplight']
        return person.z == TOWN and dist(person.pos, center(s['x'], s['y'])) <= 150

    def dragon_greeting(self):
        """Its greeting on a later visit, following the journey. It only addresses "you", since
        the other trainer may be elsewhere.
        """
        from stories.lake import NET
        from stories.ranch import FRAUD
        if any(row.get('maple') == '胜利' for row in self.seen[:1 if self.solo else 2]):
            return '电龙的尾巴亮了两下。它往海那边看了一眼，又低下头，靠了过来。'
        if NET in self.flags:
            return '电龙的尾巴亮了两下。它低下头闻了闻你，好像在看有没有受伤。'
        if FRAUD in self.flags:
            return '电龙的尾巴亮了两下。它低下头，闻到你身上的羊毛味，学咩利羊叫了一声。'
        return '电龙认出了你，尾巴上的灯亮了两下。'

    def photo_panel(self, i, key):
        """Return (title, text, buttons, photo to show)."""
        if key == LEAD:
            lines = (LEAD_FED, LEAD_FED_ALONE) if 'give' in self.tide_story['choice'] else (LEAD_KEPT, LEAD_KEPT_ALONE)
            return '灯塔下的合照', self.tide_cast_lines(i, *lines), [['shoot', '看镜头！']], None
        if key == PRINT:
            return '灯塔下的合照', self.tide_cast_lines(i, PRINT_LINES, PRINT_ALONE), [['continue', '收进手记']], 'new'
        link = (OLD_LINK, OLD_LINK_ALONE) if self.dragon_photo() else ((), ())
        return '灯塔里的旧照片', self.tide_cast_lines(i, *(OLD_LINES+rows for rows in link)), [['continue', '放回原处']], 'old'

    def photo_resolve(self, i, key, cmd):
        if key == LEAD and cmd == 'shoot' and self.photo_ready(i):
            self.take_photo(i)
        elif key == PRINT:
            self.offer_letters(i)
        elif key == OLD and self.dragon_photo():
            self.mark(i, OLD, 'done')

    def offer_photo(self, i):
        """Take the picture right after the bread scene. Do not interrupt someone who walked away
        or already has it; it can still be taken later, with Ampharos or when talking to Uncle Qiao.
        """
        if PHOTO_FLAG not in self.flags and self.photo_ready(i):
            self.tide_open(i, LEAD)
            self.qiao_for_camera()
            return True
        return False

    def photo_soon(self, i):
        """Asked for at Ampharos: now, or as soon as nobody pets it any more, when the two chose differently."""
        self.photo_asked = None
        if not self.offer_photo(i) and PHOTO_FLAG not in self.flags:
            self.photo_asked = i, self.now+PHOTO_WAITS

    def tick_photo_asked(self):
        i, until = self.photo_asked
        if self.dragon_pats and self.now < until or self.panel[i]:
            return
        self.photo_asked = None
        if self.near_dragon(i, GREET_FAR) and PHOTO_FLAG not in self.flags and not self.offer_photo(i):
            self.notice(i, '现在拍不了合照，过一会儿再和电龙拍吧。')

    def photo_ready(self, i):
        return bool(self.tide_free_hands(i, own=True) and self.tide_ways([i]))

    def take_photo(self, i):
        if PHOTO_FLAG not in self.flags:
            self.flags[PHOTO_FLAG] = NOTE
            self.tide_story['photo'] = clean_photo(dict(
                looks=[dict(look=p.get('look', n), outfit=p.get('outfit'),
                            accessories=p.get('accessories'))
                       for n, p in enumerate(self.players[:2])],
                fed='give' in self.tide_story['choice'],
                minutes=int(self.life.hour(self.now)*60) % 1440,
                wet=self.sky in RAIN))
            for seat in ([0] if self.solo else [0, 1]):
                self.record(seat, NOTE)
            if BAY_PHOTO in self.flags:
                # the old photo from the wreck was found first: add the line about keeping both on
                # one page
                self.bay_keep_photo()
            self.want_save = True
            j, seats = 1-i, self.tide_near_seats(i, NEARBY)
            if not self.solo:
                if j not in seats:
                    if self.panel[j] and self.panel[j][0] == LEAD:
                        self.panel[j] = None
                        self.changes[j] += 1
                    self.big(j, '乔叔拍了一张灯塔下的合照 · 收进手记')
            self.tide_play('shoot', seats)
            return
        self.tide_open(i, PRINT)

    # Greeting and petting. When someone approaches, it wags its tail and lights up (GREET); after
    # the photo, a return from elsewhere makes it jump for joy (WELCOME).
    # Only gestures, nothing is saved. The client draws them from the kind and time in
    # dragon_moment (web/dragon.js).
    def init_dragon(self):
        self.dragon_act = None  # {'kind', 'at'}
        self.photo_asked = None  # (seat, until): who chose the photo while the other one was petting it
        self.dragon_pats = {}  # seat -> who walks up to pet it, and since when the hand is on its head
        self.dragon_armed = [True, True]  # someone went far away, so the next approach counts
        self.dragon_away = [False, False]  # left Tide town since the photo
        self.dragon_rest = 0  # no ordinary greeting before this time

    def dragon_play(self, kind):
        self.dragon_act = dict(kind=kind, at=self.now)
        self.dragon_rest = self.now+GREET_REST

    def dragon_moment(self):
        act = self.dragon_act
        if not act:
            return None
        out = dict(kind=act['kind'], at=round(act['at'], 2), age=round(self.now-act['at'], 2))
        if act['kind'] == PET:
            # [seat, seconds after the first hand, side (-1 left, 1 right)], and when all hands go down
            out['pats'] = [[n, round(s['at']-act['at'], 2), s['side']]
                           for n, s in self.dragon_pats.items() if s['at'] is not None]
            out['end'] = round(self.pet_end()-act['at'], 2) if self.pet_end() else None
        return out

    def tick_dragon(self):
        self.pet_step()
        if self.photo_asked:
            self.tick_photo_asked()
        act = self.dragon_act
        if act and not self.dragon_pats and self.now-act['at'] >= ACT_TIME[act['kind']]:
            self.dragon_act = act = None
        # Nobody has brought bread or sat with it yet: it only looks at the sea.
        if not self.tide_story['active'] or not any(self.tide_story['choice']):
            return
        seats = [0] if self.solo else [0, 1]
        # Someone nearby is reading a dialogue: do not greet, and stop a greeting that is running.
        # With its mouth full it greets nobody either; whoever is still there is greeted afterwards.
        talking = bool(self.tide_scene) or self.tide_eating() or any(
            self.panel[i] and self.near_dragon(i, GREET_FAR) and waits_for(self, i) for i in seats)
        if talking and act and act['kind'] != PET:
            self.dragon_act = act = None
        for i in seats:
            if self.players[i]['region'] < OUTDOORS and self.players[i]['region'] != TOWN:
                self.dragon_away[i] = True
            if not self.near_dragon(i, GREET_FAR):
                self.dragon_armed[i] = True
            elif (self.dragon_armed[i] and self.near_dragon(i, GREET_NEAR) and not talking
                  and not self.busy(i, include_walk=False)):
                self.dragon_armed[i] = False
                welcome = bool(self.dragon_photo()) and self.dragon_away[i]
                self.dragon_away[i] = False
                if not self.dragon_act and (welcome or self.now >= self.dragon_rest):
                    self.dragon_play(WELCOME if welcome else GREET)

    def pet_place(self, side, pair):
        x, y = center(SPOTS['lamplight']['x'], SPOTS['lamplight']['y'])
        return [x+side*(PET_PAIR if pair else PET_SIDE), y-PET_BACK]

    def pet_side(self, i):
        """(side, way) for this hand: the nearer side nobody stands on, or None when it cannot get there."""
        p, other = self.players[i], self.players[1-i]
        left = p['pos'][0] <= center(SPOTS['lamplight']['x'], 0)[0]
        taken = {s['side'] for n, s in self.dragon_pats.items() if n != i}
        out = []
        for side in ((-1, 1) if left else (1, -1)):
            spot = self.pet_place(side, bool(taken))
            way = side not in taken and clear(spot, TOWN) and walk_way(p['pos'], spot, self.walls(i, TOWN) | {self.dragon_cell()})
            if way:
                near = other['region'] == TOWN and dist(other['pos'], spot) < 20
                out.append((near, side, way))
        return min(out, key=lambda row: row[0])[1:] if out else None

    def pet_dragon(self, i):
        """Everybody who pets it gets a side of their own, and walks there first."""
        place = self.pet_side(i) if not self.players[i].get('ride') else None
        if not place:
            if not self.dragon_pats and not self.tide_eating():
                self.dragon_play(PET)
            return self.pet_words(i)
        self.stop(i)
        self.tide_stop_eating()
        self.dragon_pats[i] = dict(side=place[0], way=place[1], go=self.now, at=None)
        self.pet_step()

    def pet_words(self, i):
        turn = self.__dict__['petted'] = self.__dict__.get('petted', -1)+1
        self.share(i, PETTED[turn % len(PETTED)])

    def pet_end(self):
        """When all of them take their hands away, or None while somebody is still on the way."""
        times = [s['at'] for s in self.dragon_pats.values()]
        return max(times)+ACT_TIME[PET] if times and None not in times else None

    def pet_step(self):
        for n, s in list(self.dragon_pats.items()):
            p = self.players[n]
            if p['region'] != TOWN or self.offline[n]:
                del self.dragon_pats[n]
                p['moving'] = False
                continue
            p['pos'], step = along(s['way'], (self.now-s['go'])*PET_PACE)
            # The few pixels nearer when the friend joins are no steps: the hand stays where it is.
            p['moving'] = step is not None and s['at'] is None
            p['face'] = heading(*step) if p['moving'] else 6 if s['side'] < 0 else 2
            if step is None and s['at'] is None and not self.tide_eating():  # the hand waits until it sits up
                s['at'] = self.now
                if not self.dragon_act or self.dragon_act['kind'] != PET:
                    self.dragon_play(PET)
                self.pet_words(n)
                if len(self.dragon_pats) == 2 and self.pet_end():
                    for k, row in self.dragon_pats.items():
                        row.update(way=[list(self.players[k]['pos']), self.pet_place(row['side'], True)], go=self.now)
        end = self.pet_end()
        if end and self.now >= end:
            self.dragon_pats.clear()
            self.dragon_act = None
            self.refresh = 0
