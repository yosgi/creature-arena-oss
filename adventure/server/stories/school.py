"""The misty pines: Gengar and hide-and-seek in the old school.
- Near the school a shadow snatches the journal. Nothing is really taken: until the count to ten,
the client draws a scribbled cover while the player is in the woods or the school (school_stolen,
derived from progress and position). Loading, disconnecting or a crash cannot lose anything.
- The three rounds are played by hand and by position: hit the right desk, stand on both sides of
a portrait, and the one whose shadow has ears walks into the light. The third is only told to the
friend. For a single player (solo, or the friend is elsewhere) the lead partner helps.
- A playful battle in the last classroom counts whatever its result, even a retreat or disconnect.
Then both press "count to ten" together.
- Counting to ten sets the old flag 'school', which opens the path home and is a condition for
Mew. After that they choose to go home together or to let Gengar stay as the caretaker.
- Small animations only exist at runtime. Progress is always written first, so it can go on from
any second.
- Progress is in the shared flags. Old saves with the 'school' flag or with Gengar caught load as
finished (load_school).
"""
from math import cos, dist, pi, sin
from random import Random

from creatures.field_data import FORMS
from field.awake import ask_once_more, dozes, has_a_say, once_more, overruled, tell_overruled
from field.dialogue import JOINT, UNKNOWN, VOTES as ASKED
from i18n import say
from stories import scenes
from stories.episode import Episode, Once
from world.boxes import Aside, creature, person
from world.places import SPOTS
from world.regions import OUTDOORS, ROOMS, TILE, Z, cell, center

FOREST = Z('mist_pines')
SCHOOL = Z('room.old_school')
AREA = (FOREST, SCHOOL)
BLUE_DOOR = (ROOMS[SCHOOL-OUTDOORS][1], ROOMS[SCHOOL-OUTDOORS][2]+1)

# Places. 'school' is the key of an older place that bonds, cooperative tuning and the intro sound
# rely on; do not rename it.
GHOST = 'school'
KEEPER, BELL, SWING, TREE = 'school_keeper', 'school_bell', 'school_swing', 'school_tree'
DESKS = tuple('school_desk%d' % n for n in range(6))
FRAMES, LIGHT, SHUT = 'school_frames', 'school_light', 'school_shut'
BOARD, PHOTO = 'school_board', 'school_photo'
FOURTH = ('fourth_figure', 'fourth_shade')  # the evenings on which the drawing gets its fourth figure (pines_seek.py)
SPOT_KEYS = {GHOST, KEEPER, BELL, SWING, TREE, *DESKS, FRAMES, LIGHT, SHUT, BOARD, PHOTO}
# Dialogue steps without a place on the map.
STOLEN_TALK, EARS_TALK, HOME_TALK, NORTH_TALK = 'school_stolen', 'school_ears', 'school_home', 'school_north_talk'
TALKS = {STOLEN_TALK, EARS_TALK, HOME_TALK, NORTH_TALK}
STORY = SPOT_KEYS | TALKS

# Shared progress (keys of flags).
START = 'school_started'
WHERE = 'school_where'  # "desk:portrait", where it hides
FOUND = ('school_found0', 'school_found1', 'school_found2')
# whose shadow it hides in the third time ('0' or '1'); it also follows this one home
HAUNT = 'school_haunt'
# the playful battle is over: 'A' for a win, anything else counts as its win
PLAYED = 'school_played'
DONE = 'school'  # the old flag: opens the path home, a condition for Mew
COUNTED = 'school_counted'
VOTES = ('school_vote0', 'school_vote1')
END = 'school_end'
END_DAY = 'school_end_day'
NORTH = 'school_north'  # the traveller has appeared on the blackboard
TOGETHER, STAY = 'together', 'stay'
CHOICES = {TOGETHER: '一起放学', STAY: '留下来看门'}

LEVEL = 11
POWER = 1.4  # just a game: with the normal boss factor (2.3), teams of the same level mostly lost
# Cells in front of the desks (each desk is one cell above), centre lines of the five portraits
# (pixels), window columns, and the door of the last classroom.
DESK_AT = tuple((x, y) for y in (11, 14) for x in (12, 15, 18))
FRAME_X = tuple(28*TILE+14+35*n for n in range(5))
WINDOWS = (3, 13, 19, 25, 32, 40)
LAST_DOOR = ((37, 6), (37, 7))
LAST_LEFT = 36*TILE
# Cells taken by furniture on top of the plan in world/zones.py; web/rooms/old_school.js paints it (STANDS there).
FURNITURE = frozenset((
    (1, 7), (7, 7), (8, 7), (8, 14),  # upper ends of the lockers and the stairs, plant
    (19, 8), (10, 14), (21, 9), (23, 9),  # shelf, plant, box, balls
    (30, 12), (30, 13), (32, 14), (26, 13), (28, 12), (28, 14), (26, 14),  # left end of the piano, stools, drum, stand, plant
    (43, 13), (43, 14), (37, 14)))  # piled desks, plant

NEAR_DOOR = 92  # pixels: the journal is gone this close to the blue door
COUNT_WINDOW = 8  # seconds: the two may press "count to ten" this far apart
ROUND_LIMIT = 600  # seconds: in a later round it wins when nobody has searched for this long
BARK_EVERY = 9
SCENES = {'theft': 6.2, 'again': 1.8, 'pop': 3.6, 'fall': 3.8, 'peel': 3.8, 'hug': 11.4,
          'leave': 7.0, 'sit': 3.2, 'pat': 2.4, 'ring': 5.0}

# Who and what has to be in the picture of a scene or a talk (field/staging.py): the blue door with the shadow
# before it, and the last classroom from its blackboard to the little chair.
AT_DOOR = (creature(32, 18, 90, 50),)
IN_CLASS = (creature(40, 11, 120, 96),)
# It sits on the little chair, one cell above the place where one talks to it: everybody stands on its two sides.
SHADE = Aside(beside=person(40, 10))
CASTS = {'theft': AT_DOOR, 'hug': IN_CLASS, 'leave': IN_CLASS, 'sit': IN_CLASS}

NOTE = '数到了十。阿影被找到了，放学小路也通了。'
STOLEN_LINES = (
    ('A', '我的手记！'),
    ('B', '它刚才是不是冲我们吐舌头了？'),
)
STOLEN_ALONE = (('*', '我的手记！'), ('*', '它还冲我吐舌头！'))
LAST_LINES = (
    ('旁白', '黑板上有一行褪色的粉笔字，「阿影，我们毕业啦。你藏得最好，我们认输。」'),
    ('旁白', '字的下面，画满了一道一道的线。它数了很多年。'),
    ('A', '它一直以为，还没有人找到它。'),
)
# Whoever has read the board first hears these from the shadow, and the other way round: no sentence comes twice.
LAST_AGAIN = (
    ('旁白', '它坐在小椅子上，又画了一道线。数到九，就停住了。'),
    LAST_LINES[2],
)
BOARD_AGAIN = (('旁白', '最后一道线是今天画的，粉笔灰还没落完。'),)
HOME_LINES = (
    ('A', '找到你了，阿影。'),
    ('旁白', '手记还回来了，里面多了一页它画的画，三个歪歪扭扭的小人手拉着手。'),
)
NORTH_LINES = (
    ('旁白', '黑板上多出了几笔。一个背着包的人，一支箭头，一座尖尖的山。'),
    ('B', '等一下，你看。这个人也往北走。'),
    ('A', '会不会就是电龙的主人？'),
)
STAYS = '阿影拍了拍胸口，留下来看门。以后随时可以来找它玩。'
NORTH_ALONE = (NORTH_LINES[0], ('*', '这个人也往北走……会不会就是电龙的主人？'))
DESK_TEXT = (
    '桌底刻着一行字，数到十，别忘了喊我的名字。',
    '桌面中间画了一条线，写着「过线的是小狗」。',
    '抽屉里有一张纸条，写着「放学后老地方，带上阿影」。',
    '桌角画着一只耳朵尖尖的小怪物，正在打瞌睡。',
    '刻着一道算术题，八加二等于？答案那里画了个笑脸。',
    '桌上刻着「我坐这里」，下面有人补了一句「我飘这里」。',
)
DOODLES = (
    '黑板上画着一排小人在赛跑，最前面那个没有脚。',
    '黑板上画着你们两个，一个头太大，一个腿太长。',
    '黑板上写满了「十」，每一个都比上一个大。',
    '黑板上画着一只睡着的耿鬼，旁边写着「别擦，它在装睡」。',
    '黑板上写着「今天赢了三局」，数字三描了好几遍。',
)
LOGS = {
    START: '旧校舍的影子叼走了手记，还吐了吐舌头。',
    FOUND[0]: '找到一次。它躲在课桌底下，憋笑憋得桌子直抖。',
    FOUND[1]: '又找到一次。它躲在画像里，不知道该看谁，把自己转晕了。',
    FOUND[2]: '第三次，它躲在了影子里。走进窗边的光，耳朵就露馅了。',
    TOGETHER: '阿影跟着大家一起放学了。它在黑板上留了话，「出去玩了，明天回来」。',
    STAY: '阿影留下来看门。它说还要躲得更好一点。',
}
HOLDING = '精灵球都寄放在归巢会，取回来以后再一起放学吧。'

# Character cards (format in people.py).
CARDS = {
    'aying': dict(name='阿影', look='gengar', zone='mist_pines', line='旧校舍里最会躲的那个。憋不住笑。', moments=[
        (START, '叼走了手记，还冲你们吐舌头。'),
        (FOUND[0], '躲在课桌底下，笑得桌子直抖。'),
        (FOUND[1], '被你们一左一右盯着，自己转晕了。'),
        (FOUND[2], '躲进影子里，忘了藏耳朵。'),
        (COUNTED, '等了很多年，终于有人数到了十。'),
        (END, TOGETHER, '和你们一起放学了。'),
        (END, STAY, '留在校舍看门，等人来玩。'),
        # Where the evening of the fourth figure begins (pines_seek.py), without saying what happens there.
        (END, (TOGETHER, STAY), '天一黑，就老往雾松林那棵老松树的影子里瞧。'),
    ]),
    'xiaosui': dict(name='小穗', look=18, zone='mist_pines', line='风车草原的孩子，沿放学小路来找阿影玩，负责数数。', moments=[
        (END, STAY, '每次都数到十，一个数也不跳。'),
    ]),
    'doubao': dict(name='豆包', look=19, zone='mist_pines', line='小穗的弟弟，荡秋千从来不用人推。', moments=[
        (END, STAY, '说秋千上总有个凉凉的人和他一起坐。'),
    ]),
}

JOINT[HOME_TALK] = JOINT[GHOST] = (TOGETHER, STAY)
ASKED.update((HOME_TALK, GHOST))  # a friend elsewhere is asked too, and comes to answer


def register(places):
    """Register the places. All but 'school' are transient, so they do not count as exploration on
    signposts.
    """
    spot = places.spot
    # wild: a Gengar caught in this zone in an old save gets its bond by this region
    # (release.stamp_bonds).
    spot(GHOST, SCHOOL, 40, 11, '阿影', 'boss', 'gengar', LEVEL, terrain='ice', power=POWER,
         coop_strength=1.1, no_catch=True, wild=FOREST)
    outdoors = ((KEEPER, 28, 17, '阿影'), (BELL, 36, 18, '旧铃'), (SWING, 25, 17, '歪掉的秋千'),
                (TREE, 25, 14, '刻着身高线的老树'))
    indoors = (*((k, x, y, '课桌') for k, (x, y) in zip(DESKS, DESK_AT)),
               (FRAMES, 31, 8, '五张画像'), (LIGHT, 25, 4, '窗边的光'), (SHUT, 37, 4, '最后一间教室的门'),
               (BOARD, 40, 8, '黑板'), (PHOTO, 43, 11, '撕掉一角的照片'))
    for z, rows in ((FOREST, outdoors), (SCHOOL, indoors)):
        for key, x, y, name in rows:
            spot(key, z, x, y, name, 'story', transient=True)
    places.STEPS[GHOST] = []


class SchoolStory:
    def init_school(self):
        # Runtime only.
        self.school_scene = None
        # whether each was around the misty pines in the last frame (None: just loaded)
        self.school_inside = [None, None]
        self.school_round = None  # another round: dict(hide, desk, frame, haunt, at)
        self.school_marks = {}  # desk dust, swing and bell: {name: (time, data)}
        self.school_gaze = None  # the portrait being watched: dict(seat, x, at, both)
        self.school_told = None  # the third time: dict(seat, at, next)
        self.school_press = [None, None]
        self.school_missed = False
        self.school_read = [None, None]
        self.school_sits = set()  # who saw it stay, and may still be reading about it
        self.school_visits = 0
        self.school_rung = False
        self.school_due = None  # who counted to ten, until everybody has their hands free to watch
        self.school_rng = Random()

    def load_school(self):
        """Old saves: with Gengar along, continue after the ending. With the path open but Gengar
        not caught, stop at the final choice, where it can still come along.
        """
        flags = self.flags
        claimed = self.shared_story_claimed(GHOST)
        if not isinstance(flags.get(END, ''), str):
            flags.pop(END)  # a damaged save
        if flags.get(END) == STAY and COUNTED not in flags and not claimed:
            flags.pop(END)  # a test version read such saves as "stays as the caretaker"
        if flags.get(END) not in CHOICES:
            flags.pop(END, None)
            if claimed:
                flags.setdefault(DONE, NOTE)
                flags[END] = TOGETHER
                flags[END_DAY] = self.life.day(self.now)-1
            elif DONE in flags:
                flags[COUNTED] = '1'
        if COUNTED in flags:
            flags.setdefault(DONE, NOTE)
        if flags.get(HAUNT) not in (None, '0', '1'):
            flags.pop(HAUNT)

    def school_seats(self):
        return [0] if self.solo else [0, 1]

    def school_here(self):
        """Seats in the misty pines or the school who play: connected, and not asleep beside a friend who goes on."""
        return [i for i in self.school_seats() if self.players[i]['region'] in AREA
                and not self.offline[i] and not dozes(self, i)]

    def school_mate(self, i):
        """The human friend who can play with i, or None."""
        return 1-i if not self.solo and 1-i in self.school_here() else None

    def school_name(self, i):
        return self.players[i].get('name') or '同伴'

    def school_over(self):
        end = self.flags.get(END)
        return isinstance(end, str) and end in CHOICES

    def school_finds(self):
        return next((n for n, flag in enumerate(FOUND) if flag not in self.flags), 3)

    def school_stage(self):
        """quiet: not started; hide0-2: which round; last: the last classroom; play: the battle is
        over, count to ten; choice; together / stay.
        """
        if self.school_over():
            return self.flags[END]
        if COUNTED in self.flags:
            return 'choice'
        if START not in self.flags:
            return 'quiet'
        n = self.school_finds()
        return 'hide%d' % n if n < 3 else 'play' if PLAYED in self.flags else 'last'

    def school_hide(self):
        """Which hiding place is searched now (0 desk, 1 portrait, 2 shadow), or None outside
        hide-and-seek.
        """
        stage = self.school_stage()
        if stage.startswith('hide'):
            return int(stage[4])
        return self.school_round['hide'] if self.school_round else None

    def school_where(self):
        """(desk number, portrait number)."""
        if self.school_round:
            return self.school_round['desk'], self.school_round['frame']
        desk, _, frame = str(self.flags.get(WHERE, '')).partition(':')
        return (int(desk) if desk in tuple('012345') else 4), (int(frame) if frame in tuple('123')
                                                               else 2)

    def school_haunted(self):
        """Whose shadow Gengar hides in; when that trainer is away, asleep or outside, someone who is in there."""
        if self.school_hide() != 2:
            return None
        here = self.school_here()
        here = [i for i in here if self.players[i]['region'] == SCHOOL] or here
        flag = str(self.school_round['haunt'] if self.school_round else self.flags.get(HAUNT, '0'))
        seat = 1 if flag == '1' else 0
        return seat if seat in here else here[0] if here else None

    def school_stolen(self, i):
        """Whether this trainer's journal is gone now, from progress and position only; no saved
        data changes.
        """
        return (START in self.flags and DONE not in self.flags and COUNTED not in self.flags
                and self.players[i]['region'] in AREA)

    def school_open(self):
        return self.school_finds() == 3 or DONE in self.flags

    def school_owner(self, i):
        """Whether this trainer has Gengar in the team."""
        return any(self.books[i][n].get('bond') == GHOST and not self.books[i][n].get('released')
                   for n in self.party[i])

    def school_kids(self):
        """From the day after it stayed as the caretaker, two children come to play by day."""
        day = self.flags.get(END_DAY)
        return (self.flags.get(END) == STAY
                and self.life.day(self.now) > (day if type(day) is int else -1)
                and not self.life.night(self.now))

    def school_free(self, i):
        return self.players[i]['region'] in AREA and not self.busy(i) and not self.owes(i)

    def school_record(self, text):
        for i in self.school_seats():
            self.record(i, text)
        self.want_save = True

    def school_tell(self, i, key):
        self.stop(i)
        self.tide_open(i, key)

    def school_play(self, kind, seat, hold=(), then=None, **extra):
        """Play a short animation. Everyone in hold stands still, and afterwards the dialogue
        `then` opens for them. Write the progress before calling this.
        """
        z = self.players[seat]['region']
        hold = [i for i in hold if self.players[i]['region'] == z and not self.fights[i]
                and not self.results[i]]
        for i in hold:
            self.stop(i)
        self.school_scene = dict(kind=kind, seat=seat, z=z, at=self.now, hold=hold, then=then,
                                 **extra)
        for i in range(2):
            self.changes[i] += 1

    def school_scene_tick(self):
        scene = self.school_scene
        if not scene:
            return
        for i in scene['hold']:
            self.axis[i] = self.walk_to[i] = self.tracking[i] = None
            self.paths[i].clear()
            self.players[i]['moving'] = False
            self.grace[i] = max(self.grace[i], self.now+2)
        if self.now-scene['at'] < SCENES[scene['kind']]:
            return
        self.school_scene = None
        for i in range(2):
            self.changes[i] += 1
        for i in scene['hold']:
            if not scene['then'] or self.players[i]['region'] != scene['z'] and not self.offline[i]:
                continue
            # The card of a new friend first: what is owed opens when it is closed.
            if self.busy(i) or self.cards_due[i] or self.gains[i]:
                self.owe_talk(i, scene['then'])
            else:
                self.tide_open(i, scene['then'])
        for i, text in scene.get('news', ()):
            self.big(i, text)
        if scene.get('note'):
            for i in self.school_here():
                self.notice(i, scene['note'])

    def school_mark(self, name, data=None):
        self.school_marks[name] = (self.now, data)
        for i in range(2):
            self.changes[i] += 1

    def school_steal(self, i, seats):
        self.flags[START] = '1'
        self.flags[WHERE] = '%d:%d' % (self.school_rng.randrange(6),
                                       self.school_rng.randrange(1, 4))
        self.flags[HAUNT] = (str(self.school_rng.randrange(2)) if self.school_mate(i) is not None
                             else str(i))
        self.school_record(LOGS[START])
        self.school_play('theft', i, seats, STOLEN_TALK)

    def school_enter(self, i):
        stage = self.school_stage()
        if stage == 'quiet':
            text = '林子里有小孩在数数。「七……八……九……」数到九，又从头数起。'
            first = 'school_counting' not in self.seen[i]
            self.seen[i]['school_counting'] = 1
            (self.big if first else self.notice)(i, text)
        elif self.school_stolen(i):
            self.big(i, '影子嗖地掠过来，又把手记叼走了。')
            if not self.school_scene:
                self.school_play('again', i)
        if stage == STAY:
            self.school_visits += 1

    def school_leave(self, i):
        if START in self.flags and COUNTED not in self.flags and DONE not in self.flags:
            self.notice(i, '手记啪地飞回了包里，封面有点湿。')

    def school_caught(self, kind, seat, **extra):
        """Found. Write the progress first, then play the reveal. kind is pop, fall or peel."""
        n = self.school_hide()
        self.school_gaze = self.school_told = None
        hold = [i for i in self.school_here() if self.players[i]['region'] == SCHOOL
                and dist(self.players[i]['pos'], self.players[seat]['pos']) < 260]
        if self.school_round:
            self.school_round = None
            self.school_record('又陪阿影玩了一局捉迷藏，这次也找到了。')
            return self.school_play(kind, seat, hold, note='它笑得在地上打滚，又跑回门口等着了。', **extra)
        self.flags[FOUND[n]] = str(seat)
        self.school_record(LOGS[FOUND[n]])
        note = ('走廊亮了一盏灯。笑声穿过墙，往音乐室去了。', '又亮了一盏灯。这回，哪里都没有笑声。',
                '三盏灯都亮了。最后一间教室的门，自己开了一条缝。')[n]
        self.school_play(kind, seat, hold, note=note, **extra)

    def school_slap(self, i, n):
        wild, p = self.school_where()[0], self.players[i]
        # Between two rows both desks are at hand: the one with the eyes counts, else the one they look at.
        near = [k for k, (x, y) in enumerate(DESK_AT)
                if dist(p['pos'], center(x, y)) <= 46 or dist(p['pos'], center(x, y-1)) <= 40]
        if wild in (n, *near):
            return self.school_caught('pop', i, desk=wild)
        turn = p.get('face', 0)*pi/4
        ahead = -sin(turn), cos(turn)
        n = max(near, default=n, key=lambda k: sum(
            (a-b)*q for a, b, q in zip(center(DESK_AT[k][0], DESK_AT[k][1]-1), p['pos'], ahead)))
        self.school_mark('dust', n)
        self.notice(i, '只拍起一团灰。旁边有谁在憋笑。')

    def school_stare(self):
        """Second round: someone on each side of the portrait makes it dizzy. For a single player
        the lead partner runs to the other side after a moment.
        """
        x = FRAME_X[self.school_where()[1]]
        sides = {}
        for i in self.school_here():
            p = self.players[i]
            if (p['region'] == SCHOOL and p['pos'][1] < 10*TILE and p['pos'][1] > 8*TILE
                and 10 <= abs(p['pos'][0]-x) <= 86):
                sides.setdefault(-1 if p['pos'][0] < x else 1, i)
        if not sides:
            self.school_gaze = None
            return
        both = len(sides) == 2
        gaze = self.school_gaze
        if not gaze or gaze['both'] != both or gaze['seat'] not in sides.values():
            side, seat = min(sides.items(), key=lambda q: q[1])
            gaze = self.school_gaze = dict(seat=seat, side=side, both=both, at=self.now, x=x)
        # Wait for the friend when they are in this room; after a while the partner helps anyway.
        mate = self.school_mate(gaze['seat'])
        wait = 0 if mate is None or self.players[mate]['region'] != SCHOOL else 6
        gaze['lure'] = not both and self.now-gaze['at'] > .4+wait
        if self.now-gaze['at'] > (1.5 if both else 3.0+wait):
            self.school_caught('fall', gaze['seat'], frame=self.school_where()[1])

    def school_shadow(self):
        """Third round: only the friend is told. Without a friend nearby the lead partner growls
        at the shadow.
        """
        seat = self.school_haunted()
        if seat is None:
            self.school_told = None
            return
        told = self.school_told
        if not told or told['seat'] != seat:
            if told:  # the ears jump over
                self.school_mark('bark', seat)
            told = self.school_told = dict(seat=seat, at=self.now, next=self.now+1.5, asked=False,
                                           told=False)
        p = self.players[seat]
        mate = self.school_mate(seat)
        beside = (mate is not None and self.players[mate]['region'] == p['region']
                  and dist(self.players[mate]['pos'], p['pos']) < 260)
        if self.now >= told['next'] and not self.school_scene:
            if beside and not told['asked'] and self.school_free(mate):
                told.update(asked=True, told=True, next=self.now+BARK_EVERY)
                self.school_tell(mate, EARS_TALK)
            elif beside and self.now-told['at'] < 40:
                told.update(told=True, next=self.now+BARK_EVERY)
                self.notice(mate,
                            say('{name}的影子还长着耳朵。让{name}站到窗边的光里。', name=self.school_name(seat)))
            elif mate is None or self.now-told['at'] > 15:
                told.update(told=True, next=self.now+BARK_EVERY)
                self.school_mark('bark', seat)
                self.notice(seat, say('{mon}冲着你的影子叫个不停，又看了看窗边的光。', mon=FORMS[p['lead']]))
        x, y = cell(p['pos'])
        if (told['told'] and p['region'] == SCHOOL and y <= 5
            and any(abs(x-w) <= 1 for w in WINDOWS) and not self.panel[seat]
            and not (mate is not None and self.panel[mate])):
            self.school_caught('peel', seat)

    def school_count(self, i, alone=False):
        """Both press within COUNT_WINDOW seconds to count to ten; without a friend around, one
        player counts alone. Two who read the same talk count together with one press: the one who
        reads along has no button of their own.
        """
        mate = self.school_mate(i)
        if mate is not None and self.players[mate]['region'] != SCHOOL:
            mate = None  # nobody waits for a friend who is out in the wood
        other = self.school_press[mate] if mate is not None else None
        if mate is None or alone or self.listen[mate] == i or other is not None and self.now-other <= COUNT_WINDOW:
            return self.school_ten(i)
        self.school_press[i] = self.now
        self.tide_open(i, GHOST)
        self.notice(mate, say('{name}开始数了，八……九……快去一起按「数到十」。', name=self.school_name(i)))
        if (self.players[mate]['region'] == SCHOOL and self.players[mate]['pos'][0] > LAST_LEFT
            and not self.busy(mate)):
            self.school_tell(mate, GHOST)

    def school_ten(self, i):
        """The two count. It begins as soon as whoever is on this map has free hands and stands in the picture."""
        if COUNTED in self.flags:
            return
        self.school_due = i
        for n in self.school_here():
            if self.panel[n] and self.panel[n][0] == GHOST:
                self.panel[n] = None
        seats = self.gather_scene('school_ten', SCHOOL, IN_CLASS)
        if not seats:
            return
        self.school_due = None
        i = i if i in seats else seats[0]
        self.flags[COUNTED] = '1'
        self.flags[DONE] = NOTE
        self.school_press = [None, None]
        self.school_record(NOTE)
        for n in self.school_seats():
            if n not in seats:
                self.big(n, '远处的旧铃响了一声。手记回来了，放学小路也通了。')
        self.school_play('hug', i, seats, HOME_TALK)

    def school_choose(self, i, cmd):
        """Both have to choose the same, and can change until then. Alone or with the friend
        disconnected or asleep, one player decides.
        """
        self.flags[VOTES[i]] = cmd
        self.want_save = True
        j = 1-i
        if (has_a_say(self, i) and not self.agreed
            and self.flags.get(VOTES[j]) != cmd):
            self.notice(j,
                        say('{name}想让阿影{choice}。去最后一间教室一起决定吧。', name=self.school_name(i),
                            choice=CHOICES[cmd]))
            self.tide_open(i, HOME_TALK)
            if self.panel[j] and self.panel[j][0] in (HOME_TALK, GHOST):
                self.tide_open(j, HOME_TALK)
            return
        theirs = self.flags.get(VOTES[j])
        if ask_once_more(self, i, HOME_TALK, cmd, theirs):
            return self.tide_open(i, HOME_TALK)
        if overruled(self, i, cmd, theirs):
            tell_overruled(self, i, '带阿影一起放学' if cmd == TOGETHER else '让阿影留下来看门')
        if cmd == TOGETHER:
            return self.school_join(1 if self.flags.get(HAUNT) == '1' and not self.solo else 0)
        self.school_finish(STAY)
        # It stays on its little chair until everybody has read that, and what appears on the blackboard after it.
        seen = self.school_goodbye('sit', i)
        self.school_sits = set(seen)
        for n in self.school_seats():
            if n not in seen:
                self.school_news(n, STAYS)

    def school_goodbye(self, kind, seat):
        """The last scene in the classroom, for all who are in there: while it runs, the traveller appears on the
        blackboard. Whoever is elsewhere finds the drawing later (school_touch). Returns who sees it."""
        here = [n for n in self.school_here() if self.players[n]['region'] == SCHOOL and not self.fights[n]
                and not self.results[n]]
        if self.players[seat]['region'] != SCHOOL or not here:
            return []
        self.bring_all(here, IN_CLASS)
        self.flags[NORTH] = '1'
        for n in here:
            self.notices[n] = None  # what the friend would like is settled
        self.school_play(kind, seat, here, NORTH_TALK)
        return here

    def school_news(self, i, text):
        """How it ended, for one who is not in the last scene. Asleep in the same room, both look at one screen: the
        page waits until the scene is over instead of telling its end over it."""
        scene = self.school_scene
        if scene and scene['z'] == self.players[i]['region']:
            scene.setdefault('news', []).append((i, text))
        else:
            self.big(i, text)

    def school_finish(self, end):
        self.flags[END] = end
        self.flags[END_DAY] = self.life.day(self.now)
        for flag in VOTES:
            self.flags.pop(flag, None)
        self.school_record(LOGS[end])
        for i in self.school_seats():
            if self.panel[i] and self.panel[i][0] in STORY:
                self.panel[i] = None
            self.changes[i] += 1

    def school_join(self, seat):
        """Gengar joins the team and slips into the shadow of the one it hid in, or of the other
        when that trainer's balls are held. The cards wait for that scene.
        """
        if self.shared_story_claimed(GHOST):
            return self.school_finish(TOGETHER)
        seat = next((i for i in (seat, 1-seat) if i in self.school_seats()
                     and not self.ch4_holding(i)), None)
        if seat is None:
            return self.announce(HOLDING)
        self.school_finish(TOGETHER)
        self.school_rung = True
        seen = self.school_goodbye('leave', seat)
        self.join_team(seat, GHOST, 'befriend', SCENES['leave'] if seen else 0)
        for i in self.school_seats():
            if i != seat and i not in seen:
                self.school_news(i, '阿影在你们两个的影子里钻来钻去，一起放学了。')

    def school_after_trial(self, trial, outcome):
        """A playful battle: win, loss, draw, retreat and disconnect all count, so nobody gets
        stuck.
        """
        if trial.site.get('id') != GHOST or DONE in self.flags:
            return
        if PLAYED not in self.flags or outcome == 'A':
            self.flags[PLAYED] = outcome
        self.school_record('陪阿影比了一场。它输了，笑得直打滚。' if outcome == 'A'
                           else '陪阿影比了一场。它赢了，得意地吐出舌头。')
        for i in trial.seats:
            if self.results[i]:
                self.results[i]['schoolStory'] = True

    def school_result_closed(self, i):
        """After closing the result, continue the talk when still standing before it."""
        p, s = self.players[i], self.school_place(GHOST)
        if (p['region'] == SCHOOL and dist(p['pos'], center(s['x'], s['y'])) <= 240
            and COUNTED not in self.flags):
            self.tide_open(i, GHOST)

    def school_window(self):
        """What one hears at the window behind the school."""
        stage = self.school_stage()
        if stage == STAY:
            return '里面有人在小声数数，数到十，自己先笑了。'
        if stage == TOGETHER:
            return '里面静静的。月光照着空课桌，像在等人回来。' if self.life.night(self.now) else '里面静静的。黑板上的粉笔灰，还在太阳里飘。'
        return {'choice': '里面有人抱着膝盖，等你们回来。', 'play': '里面有人笑得喘不过气。', 'last': '里面有铅笔的声音，一道，又一道。',
                'quiet': '「七……八……九……」玻璃后面，有谁又从头数起了。'}.get(stage, '里面有谁捂着嘴。憋得好辛苦。')

    def school_plays(self):
        """Whether it is out at the old pine with somebody of its own kind (pines_seek.py)."""
        return bool(self.egg_scene and self.egg_scene['egg'].id in FOURTH)

    def school_sitting(self):
        """Whether it still sits in the classroom with those who left it to guard the door."""
        scene = self.school_scene
        return bool(self.school_sits and self.school_stage() == STAY and (
            scene and scene['kind'] == 'sit' or any(
                i in self.school_sits and self.players[i]['region'] == SCHOOL
                and (self.panel[i] and self.panel[i][0] == NORTH_TALK or self.owes(i, NORTH_TALK)) for i in (0, 1))))

    def school_place(self, key):
        return SPOTS[key]

    def school_visible(self, k):
        stage = self.school_stage()
        if k == GHOST:
            return stage in ('last', 'play', 'choice')
        if k == KEEPER:
            return stage == STAY and not self.school_round and not self.school_plays()
        if k == LIGHT:
            return self.school_hide() == 2
        if k == SHUT:
            return not self.school_open()
        if k in (BOARD, PHOTO):
            return self.school_open()
        return True

    def school_spot(self, point):
        k = point['id']
        if k == GHOST and self.school_stage() != 'last':
            point.update(kind='story')
        if k == KEEPER:
            point['form'] = 'gengar'
        if self.school_kids() and k in (TREE, SWING):
            point['name'] = '小穗' if k == TREE else '豆包'
        return point

    def school_decorate(self, i, spots):
        stage, hide = self.school_stage(), self.school_hide()
        target = self.school_target()
        kids = self.school_kids()
        scene = self.school_scene
        if scene and i in scene['hold']:
            # Nothing can be used during an animation, so remove the hints as well (the drawing
            # does not use this list).
            spots[:] = [s for s in spots if s['id'] not in SPOT_KEYS]
        for s in spots:
            k = s['id']
            if k not in SPOT_KEYS:
                continue
            s['done'] = k != target
            s['quiet'] = True
            s['label'] = {
                GHOST: '和阿影说话', KEEPER: '和阿影说话', BELL: '摇一摇旧铃',
                SWING: '和豆包说话' if kids else '推一把秋千', TREE: '和小穗说话' if kids else '看看身高线',
                FRAMES: '看看画像', LIGHT: '窗边的光', SHUT: '听听门后', BOARD: '看看黑板', PHOTO: '看看照片',
            }.get(k, '拍一下课桌' if hide == 0 else '看看课桌')
        return stage

    def school_view(self, i):
        """Data for the client's drawing. stolen: the journal is gone; page: it holds the page
        Gengar drew.
        """
        z = self.players[i]['region']
        out = dict(stolen=self.school_stolen(i), page=COUNTED in self.flags or self.school_over())
        if any(map(self.egg_seen, FOURTH)):
            out['four'] = True
        if z not in AREA:
            return dict(school=out)
        stage, hide = self.school_stage(), self.school_hide()
        out.update(stage=stage, lamps=self.school_finds() if DONE not in self.flags else 3,
                   open=self.school_open(), mood='eerie' if stage in ('quiet', 'hide0') else 'play'
                   if self.school_round or stage in ('hide1', 'hide2', 'last') else 'warm'
                   if stage in ('play', 'choice') else '',
                   count=10 if self.school_kids() else 9 if COUNTED not in self.flags and not self.school_over() else 0,
                   kids=self.school_kids(), north=NORTH in self.flags, busy=bool(self.school_round) or self.school_plays(),
                   doodle=self.school_visits % len(DOODLES), won=self.flags.get(PLAYED) == 'A',
                   tally=COUNTED not in self.flags and DONE not in self.flags)
        if self.school_sitting():
            out['sits'] = True
        if self.school_plays():
            out['kin'] = True
        if hide == 0:
            out['desk'] = self.school_where()[0]
        elif hide == 1:
            out['frame'] = self.school_where()[1]
            gaze = self.school_gaze
            if gaze:
                out['gaze'] = (round(self.now-gaze['at'], 2) if gaze['both'] or gaze.get('lure')
                               else 0)
                if gaze.get('lure'):
                    out['lure'] = [gaze['seat'], gaze['x']-gaze['side']*40, 9*TILE+8]
        elif hide == 2:
            out['ears'] = self.school_haunted()
        marks = {k: [round(self.now-at, 2), data, round(at, 2)]
                 for k, (at, data) in self.school_marks.items() if self.now-at < 9}
        if marks:
            out['marks'] = marks
        scene = self.school_scene
        if scene and scene['z'] == z:
            out['scene'] = {k: v for k, v in scene.items()
                            if k not in ('at', 'z', 'then', 'note', 'news')} | dict(
                id=round(scene['at'], 2), t=round(self.now-scene['at'], 2))
        return dict(school=out)

    def school_walls(self, z):
        if z != SCHOOL:
            return ()
        return FURNITURE if self.school_open() else FURNITURE.union(LAST_DOOR)

    def school_shut(self, i, z):
        """The blue door cannot be opened before the journal was taken."""
        if z != SCHOOL:
            return False
        scene = self.school_scene
        if START in self.flags or DONE in self.flags:
            return bool(scene and scene['kind'] == 'theft')
        self.tell(i, (('旁白', '推不开。门后有人捂着嘴在笑。'), (UNKNOWN, '嘻嘻……')), UNKNOWN, both=False)
        return True

    def school_target(self):
        stage, hide = self.school_stage(), self.school_hide()
        if hide is not None:
            return (DESKS[1], FRAMES, LIGHT)[hide]
        return GHOST if stage in ('last', 'play', 'choice') else None

    def school_goal(self, home):
        """Near the misty pines, point here while the story (or another round) is not over."""
        return (GHOST if home == FOREST
                and (self.school_target() or self.school_stage() == 'quiet') else None)

    def school_goal_location(self, i, key):
        if key != GHOST:
            return None
        target = self.school_target()
        if not target:
            return dict(id=GHOST, name='旧校舍里数数的声音', z=FOREST, x=BLUE_DOOR[0], y=BLUE_DOOR[1]+1)
        s = self.school_place(target)
        name = {'last': '最后一间教室', 'play': '和阿影一起数到十', 'choice': '放学以后去哪儿'}.get(self.school_stage())
        hide = self.school_hide()
        if hide == 0:
            name = '教室里有张课桌在憋笑'
        elif hide == 1:
            name = '画像的眼睛会转，一左一右盯住它' if self.solo or self.school_mate(i) is not None else '画像的眼睛会转，盯住它'
        elif hide == 2:
            seat = self.school_haunted()
            if seat == i and self.school_mate(i) is not None:
                name = '哪里都找不到，问问同伴'
            else:
                name = ('站到窗边的光里' if seat == i or seat is None
                        else say('让{name}站到窗边的光里', name=self.school_name(seat)))
        return dict(id=GHOST, name=name, z=s['z'], x=s['x'], y=s['y'])

    def school_touch(self, i, key):
        """Hitting a desk, pushing the swing and ringing the bell react at once without a
        dialogue. Return True when done.
        """
        stage, hide = self.school_stage(), self.school_hide()
        if self.school_scene and i in self.school_scene['hold']:
            return True
        if key in DESKS and hide == 0:
            self.school_slap(i, DESKS.index(key))
        elif key == FRAMES and hide == 1:
            self.notice(i, '有一张画像在偷看你。两个人一左一右站到它两边试试。'
                        if self.school_mate(i) is not None else
                        '有一张画像在偷看你。站到它旁边，盯住它试试。')
        elif key == LIGHT:
            self.notice(i, '窗外的光斜斜地落在地板上，影子拉得老长。')
        elif key == SHUT:
            self.tell(i, ((UNKNOWN, '七……八……九……'), ('旁白', '门关着。门后的声音数到九就停了。')), UNKNOWN)
        elif key == SWING and not self.school_kids():
            self.school_mark('swing', self.school_owner(i))
            if self.school_owner(i):
                self.notice(i, '阿影抢先坐了上去，荡得比谁都高。')
            elif stage != TOGETHER:
                self.notice(i, '秋千荡了出去。明明没人推，它又自己多荡了几下。')
        elif key == BOARD and self.school_over() and NORTH not in self.flags:
            # A save from before the drawing, or somebody who was outside when it appeared.
            self.flags[NORTH] = '1'
            self.want_save = True
            self.tide_open(i, NORTH_TALK)
        elif key == BELL:
            self.school_mark('bell', DONE in self.flags)
            if DONE not in self.flags:
                self.notice(i, '绳子拉得动，铃却没有声音。')
        else:
            return False
        return True

    def school_point(self, i, key, ticket):
        title, rows, buttons, form = '旧校舍', (), [], ''
        stage = self.school_stage()
        mate = self.school_mate(i)
        alone = None  # other words while the friend is not there (field/cast.py)
        if key == STOLEN_TALK:
            rows, alone = STOLEN_LINES, STOLEN_ALONE
        elif key == NORTH_TALK:
            title, rows, alone = '黑板', NORTH_LINES, NORTH_ALONE
            if i in self.school_sits:
                rows, alone = ((('旁白', STAYS), *lines) for lines in (rows, alone))
        elif key == EARS_TALK:
            rows = (('旁白', say('{name}的影子头顶上，冒出了一对尖耳朵。', name=self.school_name(1-i))),
                    ('AB'[i], '别动……你的影子，有耳朵。'),
                    ('旁白', say('让{name}走到窗边的光里，它就藏不住了。', name=self.school_name(1-i))))
        elif key == HOME_TALK or key == GHOST and stage == 'choice':
            title, form = '阿影', 'gengar'
            mine, theirs = (self.flags.get(VOTES[n]) for n in (i, 1-i))
            again = once_more(self, i, HOME_TALK)
            if again:
                rows = again
            elif mine in CHOICES:
                rows = (('旁白',
                         say('你想让阿影{choice}。等{name}也选一样的，就定下来了。', choice=CHOICES[mine],
                             name=self.school_name(1-i))),)
            elif key == HOME_TALK:
                rows = HOME_LINES
            else:
                rows = (('旁白', '阿影抱着膝盖，看看你们，又看看窗外的放学小路。'),)
            if theirs in CHOICES and not self.solo and (again or mine not in CHOICES):
                want = (('旁白', say('{name}想让阿影{choice}。', name=self.school_name(1-i), choice=CHOICES[theirs])),)
                rows = want+again if again else rows+want
            if stage == 'choice':
                buttons = [[k, label] for k, label in CHOICES.items()]
        elif key == GHOST:
            title, form = '阿影', 'gengar'
            fight = [] if GHOST in self.busy_sites else self.ways_in([['coop', '两个人一起比'], ['fight', '陪它比一场']])
            if GHOST in self.busy_sites:
                rows = (('旁白', '阿影正比得起劲，一边比一边笑。'),)
            elif stage == 'last':
                rows, buttons = (LAST_AGAIN if self.school_first(i, GHOST) == BOARD else LAST_LINES) + (('旁白', '阿影抱紧手记，摇摇头。它不认输，要再比一场。'),), fight
            elif (self.school_press[i] is not None
                  and self.now-self.school_press[i] <= COUNT_WINDOW and mate is not None):
                rows = (('旁白', say('八……九……等{name}一起。', name=self.school_name(mate))),)
            else:
                rows = (('旁白', '阿影笑得直打滚。笑完了，它捂住眼睛，好像在等你们数数。' if self.flags.get(PLAYED) == 'A'
                         else '阿影得意地吐出长舌头，又捂住眼睛，好像在等你们数数。'),)
                buttons = [['count', '数到十']]
                if self.school_missed and mate is not None:
                    buttons.append(['alone', '替两个人一起数'])
                buttons += [[c, {'fight': '再比一场', 'coop': '两个人再比一场'}[c]] for c, _ in fight]
        elif key == KEEPER:
            title, form = '阿影', 'gengar'
            rows = (('旁白', '阿影缩在草丛后面，冲你竖起一根手指，别说出去。' if self.school_kids()
                     else '阿影倒挂在门框上，一看见你就咧开嘴。'),)
            buttons = [['pat', '摸摸头'], ['again', '再玩一局捉迷藏'], ['invite', '一起放学']]
        elif key == TREE:
            if self.school_kids():
                title, rows = '小穗', (('小穗', '八、九、十！我来找你啦，阿影！'),)
                buttons = [['more', '再聊聊']]
            else:
                title, rows = '老树', (('旁白', '树干上刻着一道道身高线，写着名字。最上面一道写着「阿影」，旁边注着「踮脚了」。'),)
        elif key == SWING:
            title, rows = '豆包', (('豆包', '不用推我。后面有个凉凉的人在推呢。'),)
        elif key == FRAMES:
            title = '画像'
            rows = (('旁白', '门边多了一张新画像。阿影打着领结，努力不笑，还是露出了一颗牙。' if self.school_over()
                     else '五张画像都板着脸，一动不动。'),)
        elif key == BOARD:
            title = '黑板'
            if stage == TOGETHER:
                rows = (('旁白', '黑板上歪歪扭扭地写着「出去玩了，明天回来」，旁边画着一个吐舌头的笑脸。'),)
            elif stage == STAY:
                rows = (('旁白', DOODLES[self.school_visits % len(DOODLES)]),)
            else:
                rows = BOARD_AGAIN if self.school_first(i, BOARD) == GHOST else LAST_LINES[:2]
        elif key == PHOTO:
            title = '撕掉一角的照片'
            rows = (('旁白', '一群孩子站成一排。最右边那个影子，有一双尖耳朵。'),
                    ('旁白', '背面写着「阿影和我，放学后」。'))
        elif key in DESKS:
            title, rows = '课桌', (('旁白', DESK_TEXT[DESKS.index(key)]),)
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.tide_lines(self.cast_lines(i, rows, alone, ticket=ticket)),
                                     buttons=buttons, form=form, level=0))

    def school_first(self, i, key):
        """Where this seat read about the last day first: on the board or from the shadow. A friend in the same
        room reads along.
        """
        for n in {i, *(n for n in self.school_here() if self.players[n]['region'] == SCHOOL
                       and self.players[n]['pos'][0] > LAST_LEFT)}:
            self.school_read[n] = self.school_read[n] or key
        return self.school_read[i]

    def school_resolve(self, i, key, cmd):
        p = self.players[i]
        if p['region'] not in AREA:
            return
        if key == HOME_TALK or key == GHOST and cmd in CHOICES:
            if cmd in CHOICES and self.school_stage() == 'choice':
                self.school_choose(i, cmd)
            return
        if key not in SPOT_KEYS or not self.school_visible(key):
            return
        s = self.school_place(key)
        # Whoever talks with it in the last classroom has walked to its side; counting works anywhere in there.
        reach = 240 if key == GHOST else 46
        if p['region'] != s['z'] or dist(p['pos'], center(s['x'], s['y'])) > reach:
            return
        if cmd in ('fight', 'coop'):
            return self.story_fight(i, GHOST, cmd == 'coop')
        if cmd in ('count', 'alone'):
            return self.school_count(i, cmd == 'alone')
        if cmd == 'more':
            return self.share(i, '「它以前总赢，因为没人数到十。」小穗小声告诉你。')
        if cmd == 'pat':
            self.share(i, '手心一凉。阿影眯起眼睛，把头又凑过来一点。')
            return self.school_play('pat', i)
        if cmd == 'again' and not self.school_round:
            hide = self.school_rng.randrange(3)
            self.school_round = dict(hide=hide, desk=self.school_rng.randrange(6),
                                     frame=self.school_rng.randrange(1, 4),
                                     haunt=self.school_rng.randrange(2), at=self.now)
            for n in self.school_here():
                self.notice(n, '阿影捂着嘴溜进了校舍。去找它吧。')
        elif cmd == 'invite':
            self.school_join(i)

    def tick_school(self):
        self.school_scene_tick()
        if any(panel and panel[0] == GHOST for panel in self.panel):
            self.make_way(GHOST, SCHOOL, SHADE)
        if any(panel and panel[0] == KEEPER for panel in self.panel):
            self.make_way(KEEPER, FOREST, Aside(beside=person(*(SPOTS[KEEPER][k] for k in 'xy'))))
        for i in self.school_seats():
            inside = self.players[i]['region'] in AREA
            before, self.school_inside[i] = self.school_inside[i], inside
            if before is None or inside == before or self.offline[i]:
                continue
            (self.school_enter if inside else self.school_leave)(i)
        here = self.school_here()
        if not here:
            self.school_round = self.school_gaze = self.school_told = None
            self.school_rung = False
            return
        for i in self.school_seats():
            if self.school_press[i] is not None and self.now-self.school_press[i] > COUNT_WINDOW:
                self.school_press[i] = None
                self.school_missed = True
                self.changes[i] += 1
        if self.school_scene:
            return
        if self.school_due is not None:
            if self.players[self.school_due]['region'] == SCHOOL:
                return self.school_ten(self.school_due)
            self.school_due = None
        if START not in self.flags and DONE not in self.flags and not self.school_over():
            for i in here:
                p = self.players[i]
                if (p['region'] == FOREST and dist(p['pos'], center(*BLUE_DOOR)) < NEAR_DOOR
                    and self.school_free(i)):
                    seats = self.gather_scene('school_theft', FOREST, AT_DOOR)
                    return self.school_steal(i if i in seats else seats[0], seats) if seats else None
            return
        if self.school_round and self.now-self.school_round['at'] > ROUND_LIMIT:
            self.school_round = None
            for i in here:
                self.notice(i, '阿影等不及，自己跑出来了。它说这局算它赢。')
        hide = self.school_hide()
        if hide == 1:
            self.school_stare()
        elif hide == 2:
            self.school_shadow()
        if self.flags.get(END) == TOGETHER and not self.school_rung:
            for i in here:
                p = self.players[i]
                if (p['region'] == FOREST and dist(p['pos'], center(*BLUE_DOOR)) < 230
                    and self.school_owner(i) and self.school_free(i)):
                    self.school_rung = True
                    self.notice(i, '阿影先跑了过去，跳起来敲了一下铃。')
                    return self.school_play('ring', i)


def bars(field, i, gate):
    shut = field.school_shut(i, gate['to'])
    if shut:
        field.stop(i)
    return shut


def school_stage_of(f, i):
    """The picture of a scene that runs, for everybody who is held by it."""
    scene = f.school_scene
    return CASTS.get(scene['kind']) if scene and i in scene['hold'] else None


def school_hush(f, i):
    """Near one of those it is about; a friend further away goes on."""
    scene, p = f.school_scene, f.players[i]
    if not scene or p['region'] != scene['z']:
        return False
    return any(f.players[n]['region'] == scene['z'] and dist(p['pos'], f.players[n]['pos']) < 9*TILE
               for n in (scene['seat'], *scene['hold']))


EPISODE = Episode(
    'school', SchoolStory,
    register=register,
    places=frozenset(SPOT_KEYS),
    talks=frozenset(STORY),
    once={
        STOLEN_TALK: Once(still=lambda f, i: f.school_stage() == 'hide0', cast=lambda f, i: AT_DOOR),
        EARS_TALK: Once(both=False, still=lambda f, i: f.school_hide() == 2),
        HOME_TALK: Once(still=lambda f, i: f.school_stage() == 'choice', cast=lambda f, i: IN_CLASS, aside=lambda f, i: SHADE),
        NORTH_TALK: Once(cast=lambda f, i: IN_CLASS, aside=lambda f, i: SHADE if f.school_sitting() else None),
    },
    again={
        GHOST: 'it waits in the last classroom',
    },
    visible=lambda f, key: f.school_visible(key),
    point=lambda f, point: f.school_spot(point),
    # Desks, the swing and the bell react on the spot, without a dialogue.
    touch=lambda f, i, key: f.school_touch(i, key),
    panel=lambda f, i, key, ticket: f.school_point(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.school_resolve(i, key, cmd),
    start=lambda f: f.init_school(),
    tick=lambda f, dt: f.tick_school(),
    after_battle=lambda f, trial, outcome: f.school_after_trial(trial, outcome),
    results={'schoolStory': lambda f, i, value: f.school_result_closed(i)},
    soft=lambda f, i: scenes.battles(f, i, GHOST),  # comforted, not beaten
    playing=lambda f: f.school_scene and (f.school_scene['z'],),
    hush=school_hush,
    # From its last door on until everybody has said goodbye nobody chats about something else.
    tense=lambda f, z: z == FOREST and (f.school_sitting() or bool(f.school_scene) or f.school_stage() in ('last', 'play', 'choice')
                                        and any(p['region'] == SCHOOL for p in f.players)),
    # No button for the door or a sign while the scene holds them.
    hands=lambda f, i: bool(f.school_scene and i in f.school_scene['hold']),
    stage=school_stage_of,
    walls=lambda f, z: f.school_walls(z),
    bars=bars,
    view=lambda f, i, z: f.school_view(i),
    decorate=lambda f, i, spots: f.school_decorate(i, spots),
    goals_over={GHOST: lambda f, i: f.school_over()},
    goal=lambda f, i, home: f.school_goal(home),
    goal_location=lambda f, i, key: f.school_goal_location(i, key),
    # Saves that already opened the path home, or have Gengar along, continue after the ending.
    settle=lambda f, save: f.load_school(),
    cards=CARDS)
