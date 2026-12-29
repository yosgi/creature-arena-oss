"""The village without shadows: Ninetales keeps up a village that has long been empty, and the
trainers decide together whether it may stop.
- The same ground is either the village (an illusion) or a waste with foundations. Houses are not
written into the map; valley_walls returns the blocked cells for the current stage, so someone
inside a vanished house can still walk. Of the foundations only two back corners block.
- Progress is in the shared flags. Where the old woman and Ninetales walk, and how far the fading
is, only exists at runtime and restarts after loading.
- phase() is the single source for the current stage: live (arrived), odd (something is wrong),
choice (the truth at the entrance), then either farewell, fading and ruin (the morning after), or
kept (the village stays for the day) and rest (only foundations from the next day).
- Stopping: the ending is written the moment the battle is won (flags['village']), so quitting
loses nothing. If the fading was not finished, loading continues at the farewell.
- Two trainers have to choose the same, and both can change until then; a single player decides
alone. Both endings open the old road.
- Old saves with only one of the two old values, or with Ninetales caught, are mapped to the
matching stage, and there is never a second Ninetales.
"""
from math import dist

from field.awake import has_a_say, waits_for
from field.dialogue import ALONE, JOINT, VOTES
from field.movement import direction
from i18n import say
from stories import gym_practice
from stories.episode import Episode, Once
from world.places import SPOTS, TRACKS
from world.regions import RED_ROCK, VILLAGE, cell, center, clear, route

VALLEY = RED_ROCK
FOX, WELL = 'village', 'well'  # old place keys, used by Entei, goals and old saves
GRAVE, GRANNY, ALU, KIDS, GU, GUEST, NOTE, TRACK = (
    'valley_grave', 'valley_granny', 'valley_alu', 'valley_kids', 'valley_gu', 'valley_guest',
    'valley_note', 'valley_track')
DOORS = tuple('valley_door%d' % n for n in range(len(VILLAGE['houses'])))
SPOT_KEYS = {FOX, WELL, GRAVE, GRANNY, ALU, KIDS, GU, GUEST, NOTE, TRACK, *DOORS}
# Dialogue steps without a place on the map
ENTER, GRAVE_TALK, MEMORY, FAREWELL, DAWN, STAY, SEND = (
    'valley_enter', 'valley_graveside', 'valley_memory', 'valley_farewell', 'valley_dawn',
    'valley_stay', 'valley_send')
TALKS = {ENTER, GRAVE_TALK, MEMORY, FAREWELL, DAWN, STAY, SEND}
STORY = SPOT_KEYS | TALKS

# Shared progress (keys of flags; all values are strings)
MET, ODD, SEEN_WELL, SEEN_GRAVE = 'valley_met', 'valley_odd', 'valley_well', 'valley_seen_grave'
CHOICE, FADE, DAY = 'valley_choice', 'valley_fade', 'valley_day'
REST, LAID = 'valley_rest', 'valley_laid'
GUEST_TALK, SENT, VISITED = 'valley_guest_talk', 'valley_sent', 'valley_visited'
FLOWER = 'valley_flower'  # key in seen[i]: this trainer received the flower
STOP, LEAVE = '散去幻境', '保留幻境'  # the two values of flags['village'], unchanged since old saves
STANDING = ('live', 'odd', 'choice', 'farewell', 'fading', 'kept')

LEVEL, POWER = 11, 2.4
# within this distance of the entrance (pixels) one counts as present at the farewell and the
# fading
NEAR = 330
MOUTH, FOX_MOUTH = (29, 34), (30, 34)
FIELD, GRAVE_STAND, FOX_GRAVE = (28, 32), (21, 29), (18, 29)
TRACK_STAND, FOX_TRACK = (7, 33), (8, 33)
STROLL = ((28, 32), (22, 33), (16, 33), (10, 33), (16, 33), (22, 33))
# Timetable of the fading in seconds, also used by web/valley.js. People can walk on once the
# houses are gone.
HOUSE_GAP, HOUSE_TIME = .95, 1.5
LAMPS, PEOPLE, GRANNY_GOES, PETAL = 5.6, 7.6, 11, 14.5
CARRY, LAY, RETURN, FADE_END = 16.5, 21, 22, 26
DAWN_HOUR = 6.6

ALU_LINE = '哎，有客人！正好赶上晚饭，快进来坐！'
ENTER_LINES = (('A', '这种地方居然有个村子？'), ('B', '好香，好像有人在烤饼。'), ('阿禄', ALU_LINE))
GIVE_LINES = (('绯婆婆', '路上累了吧？来，拿一枝。今天的花开得特别好。'),
              ('旁白', '九尾抬头看了你们一眼，又贴回她的脚边。它有九条尾巴，只有一条的尾尖还亮着火。'))
SAME = {ALU: (('阿禄', ALU_LINE),),
        KIDS: (('孩子', '哎哟！又是这块石头！'),),
        GU: (('阿谷', '趁太阳还没下山，把这一架草翻完。'),)}
DOOR_NAMES = ('村尾人家', '石匠家', '染布的人家', '窗边亮灯的人家', '阿禄家', '绯婆婆家')
DOOR_LINES = ('门没锁，自己进来吧！哎，手上全是面，走不开。', '等一等，这块石头马上就敲好了。',
              '别碰外面那几匹布，还没干呢。', '嘘，小的刚睡着。', '阿禄在街上烤饼呢，闻着味就能找到他。',
              '绯姨出门卖花了，天黑前准回来。')
STILL = {ALU: '阿禄举着饼，一动不动。九尾的火一晃，他也跟着闪了一下。',
         KIDS: '两个孩子停在石头边上，一个还保持着要摔倒的样子。',
         GU: '草叉停在半空，一根草也没有落下来。'}
MORE_ODD = (('B', '他们踩过去的地方，一点土都没扬起来。'), ('A', '先别声张。我们到处看看。'))
WELL_LINES = (('旁白', '井里映着一片荒地。墙只剩下半截，井边的木桶早就散了架。'), ('A', '这里早就没有人了。'),
              ('旁白', '井沿上刻着一行字。「水干了，我们往南边去。绯姨不肯走，留了三袋米。」'))
GRAVE_LINES = (('绯婆婆', '奇怪，我怎么走到这儿来了？每次走到这儿，它都不肯走。'), ('B', '这是谁的墓？'),
               ('旁白', '九尾趴在墓前，把脸埋进爪子里。石头上刻着一个「绯」字。'))
GRAVE_ALONE = (('旁白', '一块小石碑，上面刻着一个「绯」字。'), ('B', '这是谁的墓？'))
MEMORY_LINES = (('旁白', '九尾没有出声。可你们都看见了那一天。搬家的车走远了，绯婆婆坐在门口，把最后半块饼掰给它。'),
                ('旁白', '后来她睡着了，没有再醒。九尾守了一夜，天快亮的时候，它的尾巴一条一条亮了起来。'))
TRUTH_LINES = (('A', '整个村子，都是它拿自己的火撑着的……就剩这一条了。再烧下去，它会死的。'),
               ('B', '可火一停，它就再也见不到她了。'))
MORE_TRUTH = (('旁白', '尾尖的火晃了一下，暗了一点。街尾的一间房子跟着闪了闪，又回来了。'),
              ('A', '我想让它活下去。'), ('B', '这种事……该我们替它决定吗？'))
FAREWELL_LINES = (('绯婆婆', '是你啊。你陪我走了这么远。'), ('绯婆婆', '我想起来了。我那天很暖和，一点也不怕。'),
                  ('绯婆婆', '别守着我了，去看看别的花。'))
DAWN_LINES = (('旁白', '太阳升起来了。这座山谷很久没有过早晨了。'),
              ('旁白', '九尾把花放在墓前，走回来，在你们身边坐下。'))
STAY_LINES = (('B', '我们不打扰你们了。'), ('绯婆婆', '这就走啦？路上当心。我送你们一程。'))
SEND_LINES = (('旁白', '绯婆婆把你们送到古道口。九尾跟在她旁边，走得很慢。'), ('绯婆婆', '下次来，花还开着呢。'))
REST_LINES = (('旁白', '山谷里只剩下墙基。九尾卧在墓边，下巴搁在一枝干了的花上，像是睡着了。'),
              ('A', '……它等到她了吗？'), ('B', '我想，等到了。'))
GUEST_LINE = '你们见过一座灯塔吗？有只电龙在下面等我。'
PET_JOINED = '九尾眯起眼睛，把头往你手心里顶了顶。尾尖的火又亮了一点。'
PET_REST = '毛还是软的，上面落了一层细细的灰。你一点一点替它拂干净。'
LOGS = {
    MET: '红石头的山谷里有个亮着灯的村子，路口的老婆婆送了每人一枝花。',
    ODD: '村里的人会把同一句话再说一遍，脚下也没有影子。',
    SEEN_WELL: '村里的井照出了山谷真正的样子，这里早就没有人了。',
    SEEN_GRAVE: '房子后面有一座墓，石头上刻着「绯」。',
    'stop': '决定让九尾停下来。它挡在绯婆婆身前。',
    STOP: '九尾的火停了。绯婆婆想起了那一天。',
    LEAVE: '决定不去打扰。绯婆婆把你们送到了古道口。',
    REST: '再回山谷时，那里只剩下墙基。九尾卧在墓边。',
    LAID: '在绯婆婆的墓前放了一枝花。',
}
# Character cards (format in people.py). look is a person or a form drawn by valley.js.
CARDS = {
    GRANNY: dict(name='绯婆婆', look='@granny', zone='red_rock_valley', line='今天的花开得特别好。', moments=[
        (MET, '她踮起脚，把一枝花别在你头上。'),
        (SEEN_GRAVE, '她总会走到屋后的那座墓前，却不记得那是谁。'),
        ('village', STOP, '她想起了那一天，说自己很暖和，一点也不怕。'),
        ('village', LEAVE, '她把你们送到古道口，说下次来花还开着。')]),
    FOX: dict(name='九尾', look='ninetales', zone='red_rock_valley', line='它总靠在绯婆婆的腿边。', moments=[
        (MET, '九条尾巴，只有一条的尾尖还亮着火。'),
        (SEEN_WELL, '整个村子都是它用自己的火撑着的。'),
        ('village', STOP, '它把最后一枝花放在墓前，等到了山谷的早晨。'),
        (REST, '它卧在墓边，像是睡着了。'),
        (LAID, '它的下巴边上，多了一枝新的花。')]),
    ALU: dict(name='阿禄', look=[7, 'baker'], zone='red_rock_valley', line=ALU_LINE, moments=[
        (MET, '每次有人进村，他都举起一张刚出炉的饼。'),
        (ODD, '他挥饼的样子，每一次都分毫不差。')]),
    GUEST: dict(name='借住的旅人', look='@guest', zone='red_rock_valley', line=GUEST_LINE, moments=[
        (GUEST_TALK, '他问起一座灯塔，说有只电龙在下面等他。'),
        ('village', '他留下一张纸条，说自己往北走了。')]),
}

# First the wish of both, then whether they step up or think again.
JOINT[FOX] = (('stop', 'stay'), ('coop', 'undo'))
ALONE.add(FOX)
VOTES.add(FOX)


def register(places):
    """Register the places. All but the older 'village' and 'well' are transient, so they do not
    count as exploration on signposts.
    """
    spot = places.spot
    spot(FOX, VALLEY, *FOX_MOUTH, '没有影子的村庄', 'boss', 'ninetales', LEVEL, terrain='lava',
         ally='vulpix', power=POWER, no_catch=True, foe='九尾')
    spot(WELL, VALLEY, *VILLAGE['well'], '村里的水井', 'story')
    for key, at, name in ((GRAVE, VILLAGE['grave'], '屋后的小石碑'), (GRANNY, MOUTH, '绯婆婆'),
                          (ALU, (23, 34), '阿禄'), (KIDS, VILLAGE['stone'], '跑来跑去的孩子'),
                          (GU, (23, 39), '阿谷'), (GUEST, VILLAGE['bench'], '借住的旅人'),
                          (TRACK, VILLAGE['track'], '褪色的古道')):
        spot(key, VALLEY, *at, name, 'story', transient=True)
    # The note lies under the bench where the traveller sat. It shares his cell and is only
    # visible once he has left.
    places.SPOTS[NOTE] = dict(places.SPOTS[GUEST], id=NOTE, name='长凳底下的纸条')
    for n, (x, y) in enumerate(VILLAGE['houses']):
        spot(DOORS[n], VALLEY, x, y+1, DOOR_NAMES[n], 'story', transient=True, hidden=True)
    places.STEPS[FOX] = []


def inside(pos, margin=0):
    """Whether a position is inside the village, extended by margin cells."""
    x, y = cell(pos)
    a, b, c, d = VILLAGE['rect']
    return a-margin <= x <= c+margin and b-margin <= y <= d+margin


def house_cells(n):
    x, y = VILLAGE['houses'][n]
    return {(x+dx, y-dy) for dx in range(-2, 3) for dy in (0, 1)}


def ruin_cells(n):
    """Cells of foundation n that still block: two back corners. They are part of the house's
    cells, so the change never locks anyone into a wall.
    """
    x, y = VILLAGE['houses'][n]
    return {(x-2, y-1), (x+2, y-1)}


VILLAGE_CELLS = {(x, y) for x in range(VILLAGE['rect'][0], VILLAGE['rect'][2]+1)
                 for y in range(VILLAGE['rect'][1], VILLAGE['rect'][3]+1)}
FIXED = {VILLAGE[k] for k in ('well', 'grave', 'bench', 'lamp')}
PROPS = {VILLAGE[k] for k in ('oven', 'rack')}


class Walker:
    """The two who walk around the village (the old woman and Ninetales). The server moves them,
    and the client draws and smooths.
    """

    def __init__(self, at):
        self.pos, self.goal, self.path = list(center(*at)), at, []
        self.face, self.moving, self.ready = 0, False, True

    def go(self, at, walls):
        if at == self.goal and (self.path or self.there()):
            return
        self.goal = at
        self.path = route(self.pos, center(*at), VALLEY, True, walls)
        if not self.path:
            self.pos = list(center(*at))

    def there(self):
        return dist(self.pos, center(*self.goal)) < 1.5

    def turn(self, x, y):
        if dist(self.pos, (x, y)) > 1:
            self.face = direction(x-self.pos[0], y-self.pos[1])

    def step(self, length):
        self.moving = False
        while self.path and length > .01:
            u, v = self.path[-1]
            gap = dist(self.pos, (u, v))
            if gap <= .01:
                self.path.pop()
                continue
            k = min(1, length/gap)
            self.turn(u, v)
            self.pos = [self.pos[0]+(u-self.pos[0])*k, self.pos[1]+(v-self.pos[1])*k]
            self.moving = True
            length -= gap*k
            if k == 1:
                self.path.pop()


class ValleyStory:
    def init_valley(self):
        # Runtime only.
        self.valley_granny, self.valley_fox = Walker(MOUTH), Walker(FOX_MOUTH)
        # until when the old woman stands, and which stop she is at
        self.valley_wait, self.valley_stop = 0, 0
        self.valley_fox_wait = 0
        self.valley_heard = {}  # how often each villager has spoken
        self.valley_again = [None, None]  # the panel that repeats a talk
        self.valley_votes = {}
        self.valley_give = None  # (seat, time): the old woman puts a flower on someone
        self.valley_pet = None  # (seat, time): petting Ninetales
        # the seat that petted it in the morning: ask afterwards whether it should come along
        self.valley_ask = None
        self.valley_fading = None
        self.valley_told = set()  # seats that heard the farewell this time
        self.valley_come = False  # someone reached the grave first and the old woman is on her way
        self.valley_extra = {}  # seat -> (panel number, line): the lines behind "talk more"
        self.valley_at = 0

    def valley_seats(self):
        return [0] if self.solo else [0, 1]

    def valley_here(self):
        return [i for i in self.valley_seats() if self.players[i]['region'] == VALLEY
                and not self.offline[i]]

    def valley_phase(self):
        end = self.flags.get(FOX)
        if end == STOP or end is None and self.shared_story_claimed(FOX):
            if self.flags.get(FADE) != 'wait':
                return 'ruin'
            return 'fading' if self.valley_fading else 'farewell'
        if end is not None:
            return ('ruin' if self.shared_story_claimed(FOX) else 'rest' if REST in self.flags
                    else 'kept')
        if SEEN_WELL in self.flags and SEEN_GRAVE in self.flags:
            return 'choice'
        return 'odd' if ODD in self.flags else 'live'

    def valley_time(self):
        return self.now-self.valley_fading if self.valley_fading else 0

    def valley_house_up(self, n):
        phase = self.valley_phase()
        return (phase in STANDING
                and (phase != 'fading' or self.valley_time() < n*HOUSE_GAP+HOUSE_TIME))

    def valley_walls(self):
        up = tuple(self.valley_house_up(n) for n in range(len(DOORS)))
        out = set(FIXED)
        if self.valley_phase() in STANDING and all(up[-1:]):
            out |= PROPS
        for n, whole in enumerate(up):
            out |= house_cells(n) if whole else ruin_cells(n)
        return out

    def valley_parting(self):
        """The old woman still wants to see the two off herself."""
        return (self.valley_phase() == 'kept'
                and any(SENT not in self.seen[i] and waits_for(self, i) for i in self.valley_here()))

    def valley_days(self):
        """Days since the ending: one more flower per day and one more bright tail per day. Old
        saves without the day count as long ago.
        """
        day = self.flags.get(DAY, '')
        return max(0, self.life.day(self.now)-int(day)) if day.lstrip('-').isdigit() else 8

    def valley_watching(self, i):
        """During the fading everyone present stands and watches."""
        seat = 0 if self.solo else i
        if self.fights[i] or self.results[i]:
            return False  # players in a battle or reading a result act normally
        return bool(self.valley_fading and seat in self.valley_told
                    and self.players[seat]['region'] == VALLEY)

    def load_valley(self):
        """Loading: map the two old choices and a Ninetales already caught to the matching stage."""
        end = self.flags.get(FOX)
        if self.shared_story_claimed(FOX) and end is None:
            self.flags[FOX] = STOP
        elif (end is not None
              and (end not in (STOP, LEAVE) or end == LEAVE and DAY not in self.flags)):
            # The old value for keeping the illusion without a day comes from the older story,
            # where Ninetales could still be invited later. Read it as the morning in the ruins,
            # so that this chance is not lost.
            self.flags[FOX] = STOP
            self.flags.pop(REST, None)
        if self.flags.get(FOX) == LEAVE and self.valley_days() > 0:
            self.flags[REST] = '1'
        self.init_valley()
        if self.valley_phase() in ('ruin', 'rest'):
            self.valley_fox = Walker(FOX_GRAVE)

    def valley_record(self, key):
        for i in self.valley_seats():
            self.record(i, LOGS[key])
        self.want_save = True

    def valley_free(self, i):
        return not (self.fights[i] or self.results[i] or self.panel[i] or self.owes(i) or self.life.talk[i]
                    or self.life.lines[i])

    def valley_tell(self, i, key):
        self.stop(i)
        self.tide_open(i, key)

    def valley_close(self, i, at):
        return (self.players[i]['region'] == VALLEY
                and dist(self.players[i]['pos'], center(*at)) <= NEAR)

    def valley_visible(self, k):
        phase = self.valley_phase()
        if k in (WELL, GRAVE, TRACK):
            return phase != 'fading'
        if k == NOTE:
            return phase in ('ruin', 'rest')
        if k == FOX:
            if phase == 'ruin':
                return not self.shared_story_claimed(FOX) and self.valley_fox.there()
            return phase == 'rest' or phase == 'choice' and self.valley_fox.there()
        if k == GRANNY:
            return phase in ('live', 'odd', 'kept')
        return phase in ('live', 'odd', 'choice', 'kept')

    def valley_spot(self, point):
        k, phase = point['id'], self.valley_phase()
        if k == GRANNY:
            point['x'], point['y'] = cell(self.valley_granny.pos)
        elif k == FOX:
            if phase in ('ruin', 'rest'):
                point.update(x=FOX_GRAVE[0], y=FOX_GRAVE[1])
            point['name'] = '九尾' if phase != 'rest' else '墓边的九尾'
            if not self.valley_can_fight():
                point.update(kind='story', form='', level=0)
        return point

    def valley_decorate(self, i, spots):
        goal = self.valley_target()
        for s in spots:
            k = s['id']
            if k not in SPOT_KEYS:
                continue
            s['done'] = k != goal
            s['quiet'] = True  # no "task done" sound after this step
            s['label'] = ('敲门' if k in DOORS
                          else {WELL: '看看水井', GRAVE: '看看石碑', TRACK: '看看古道', NOTE: '看看纸条',
                                FOX: '看看九尾', KIDS: '和孩子说话'}.get(k,
                                                                say('和{name}说话', name=s['name'])))

    def valley_view(self, i):
        """State for drawing the village; not sent outside the red rock valley."""
        if self.players[i]['region'] != VALLEY:
            return {}
        phase, now = self.valley_phase(), self.now
        actor = lambda a: [round(a.pos[0], 1), round(a.pos[1], 1), a.face, int(a.moving)]
        here = [p['region'] == VALLEY and inside(p['pos'], 1) for p in self.players]
        open_at = lambda key: any(self.panel[j] and self.panel[j][0] == key
                                  and self.players[j]['region'] == VALLEY
                                  for j in self.valley_seats())
        out = dict(phase=phase, clock=round(now, 2), granny=actor(self.valley_granny),
                   fox=actor(self.valley_fox),
                   wear=[int(phase in STANDING and here[j]
                             and FLOWER in self.seen[0 if self.solo else j]) for j in (0, 1)],
                   sound='warm' if phase in ('live', 'odd', 'kept') else 'slow'
                   if phase in ('choice', 'farewell') else 'fade' if phase == 'fading' else '',
                   near=int(here[i]))
        if phase == 'fading':
            out['fade'] = round(self.valley_time(), 2)
            out['watch'] = int(self.valley_watching(i))
        if phase in ('ruin', 'rest'):
            out.update(days=min(9, self.valley_days()), claimed=int(self.shared_story_claimed(FOX)),
                       laid=int(LAID in self.flags))
        for name, event in (('give', self.valley_give), ('pet', self.valley_pet)):
            if event and now-event[1] < 6:
                out[name] = [event[0], round(now-event[1], 2)]
        if phase in ('odd', 'choice') and open_at(WELL):
            out['mirror'] = 1
        if open_at(MEMORY):
            out['memory'] = 1
        if self.flags.get(CHOICE) == 'stop' and phase == 'choice':
            out['guard'] = 1
        return dict(valley=out)

    def valley_target(self):
        """Whom to visit now."""
        phase = self.valley_phase()
        if phase == 'live':
            return ALU if MET in self.flags else GRANNY
        if phase == 'odd':
            return WELL if SEEN_WELL not in self.flags else GRAVE
        return FOX if phase in ('choice', 'farewell') else None

    def valley_goal(self, home):
        """Inside the valley, while the story is open, point at the next step in the village
        first.
        """
        return FOX if home == VALLEY and self.valley_target() else None

    def valley_goal_location(self, key):
        if key != FOX:
            return None
        target = self.valley_target() or FOX
        s = SPOTS[target]
        x, y = s['x'], s['y']
        name = {GRANNY: '卖花的婆婆', ALU: '烤饼的阿禄', WELL: '村里的水井',
                GRAVE: '绯婆婆走去的地方'}.get(target, '村口的九尾')
        if (self.players[0]['region'] != VALLEY
            and (self.solo or self.players[1]['region'] != VALLEY) and target == GRANNY):
            name = '红石头山谷里的村子'
        if target == GRANNY:
            x, y = cell(self.valley_granny.pos)
        return dict(id=target, name=name, z=VALLEY, x=x, y=y)

    def valley_can_fight(self):
        return self.valley_phase() == 'choice' and self.flags.get(CHOICE) == 'stop'

    def valley_knows_dragon(self):
        story = self.tide_story
        return bool(story['met'] or story['heard']
                    or any('lamplight' in self.seen[i] for i in self.valley_seats()))

    def valley_guest_rows(self):
        n = int(self.flags.get(GUEST_TALK, '1'))
        first = ('旅人', GUEST_LINE)
        if n == 2:
            return (('旅人', '等我办完事就回去。它不爱吃饭，得有人劝。'),
                    ('B', '你就是它的主人！它一直在等你！' if self.valley_knows_dragon() else '它一个人在等你？那你快回去吧。'))
        if n == 3:
            return (first, ('A', '他也是幻境里的人。九尾见过他，把他一起记住了。' if ODD in self.flags
                            else '这句话，刚才是不是听过了？'))
        return (first,)

    def valley_point(self, i, key, ticket):
        title, rows, buttons = '红石头的村子', (), []
        phase, claimed = self.valley_phase(), self.shared_story_claimed(FOX)
        again = self.valley_again[i] == ticket
        if key == ENTER:
            rows = ENTER_LINES
        elif key == GRANNY:
            title = '绯婆婆'
            if phase == 'kept':
                rows = (('绯婆婆', '下次来，花还开着呢。'),)
            elif again:
                rows = GIVE_LINES
            elif phase == 'odd':
                rows = (('绯婆婆', '咦，篮子里的花怎么又满了？'), ('旁白', '一枝花从篮子边滑下去，还没落地，又回到了她手里。'))
            else:
                rows = (('绯婆婆', '戴着真好看。今天的花开得特别好。'),)
        elif key in SAME or key in DOORS:
            n = DOORS.index(key) if key in DOORS else None
            title = DOOR_NAMES[n] if n is not None else {ALU: '阿禄', KIDS: '孩子', GU: '阿谷'}[key]
            if phase == 'choice':
                rows = (('旁白', STILL.get(key, '门里没有人应声。窗上的人影停在那里，一动不动。')),)
            else:
                rows = SAME[key] if n is None else (('屋里的人', DOOR_LINES[n]),)
                if again:
                    rows += (('B', '……他刚才是不是说过一遍了？' if key == ALU else '……这句话刚才是不是说过一遍了？'),
                             ('A', '你看地上。只有我们两个有影子。'))
                    buttons = [['more', '再聊聊']]
        elif key == WELL:
            title = '水井'
            if phase in ('live', 'kept'):
                rows = (('旁白', '你打上来一桶水，凉凉的，映着傍晚的天。'),)
            elif phase in ('ruin', 'rest'):
                rows = (('旁白', '井早就干了。井沿上刻着一行字。「水干了，我们往南边去。绯姨不肯走，留了三袋米。」'),)
            else:
                rows = WELL_LINES
        elif key == GRAVE:
            title, rows, buttons = self.valley_grave_panel(i, phase, claimed)
        elif key == GRAVE_TALK:
            title, rows = '绯婆婆', GRAVE_LINES
        elif key == MEMORY:
            title, rows, buttons = '九尾', MEMORY_LINES, [['truth', '继续']]
        elif key == FOX:
            title, rows, buttons = self.valley_fox_panel(i, phase)
        elif key == FAREWELL:
            title, rows = '绯婆婆', FAREWELL_LINES
        elif key == DAWN:
            title, rows = '山谷的早晨', DAWN_LINES
            buttons = [] if claimed else [['pet', '摸摸它的头'], ['join', '邀请九尾同行'], ['later', '以后再说']]
        elif key == STAY:
            title, rows = '绯婆婆', STAY_LINES
        elif key == SEND:
            title, rows = '绯婆婆', SEND_LINES
        elif key == GUEST:
            title, rows = '旅人', self.valley_guest_rows()
        elif key == NOTE:
            title, rows = '长凳底下的纸条', (('旁白', '纸条上的字很工整。「在这里借住一晚，谢谢款待。往北走。」'),)
        elif key == TRACK:
            title = '褪色的古道'
            if self.open_track(FOX):
                rows, buttons = (('旁白', '路上的石板一块接一块露了出来，一直通到雾松林。'),), [
                    ['go', '沿古道走'], ['later', '先不走']]
            else:
                rows = (('旁白', '石板路走到这里就看不清了。再往前，只有晃动的热气。'),)
        extra = self.valley_extra.get(i)
        if extra and extra[0] == ticket:
            rows, buttons = extra[1], [b for b in buttons if b[0] != 'more']
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.tide_lines(self.cast_lines(i, rows, ticket=ticket)),
                                     buttons=buttons, form='', level=0))

    def valley_grave_panel(self, i, phase, claimed):
        title = '小石碑'
        if phase in ('live', 'kept'):
            return title, (('旁白', '屋后立着一块小石碑，字被青苔盖住了。'),), []
        if phase in ('ruin', 'rest'):
            title = '绯婆婆的墓'
            rows = [('旁白', '墓边开了一片花，都是真的。昨天的那枝还压在最下面。' if phase == 'ruin' and self.valley_days()
                     else '墓前放着绯婆婆的那枝花。' if phase == 'ruin'
                     else '你放的那枝花还在，旁边又冒出几棵小芽。' if LAID in self.seen[i]
                     else '同伴放的那枝花还在，旁边又冒出几棵小芽。' if LAID in self.flags else '石碑很干净，像是有谁一直替她擦着。')]
            if (claimed and 'ninetales' in (self.players[i]['lead'],
                                            self.players[0]['lead'] if self.solo else '')):
                rows.append(('旁白', '九尾在墓前坐了一会儿，用鼻尖碰了碰石碑，又走回你身边。'))
            lay = phase == 'rest' and LAID not in self.seen[i]
            return title, tuple(rows), [['lay', '放一枝花']] if lay else []
        if SEEN_GRAVE in self.flags:
            return title, (('旁白', '石碑上刻着一个「绯」字，旁边的土被趴出了一个浅窝。'),), []
        return title, GRAVE_ALONE, []

    def valley_fox_panel(self, i, phase):
        if phase == 'rest':
            rows = ((('旁白', '风把一片花瓣吹到它鼻尖上。它还是睡得很沉。'),) if VISITED in self.flags
                    and self.valley_again[i] != self.panel[i][1] else REST_LINES)
            return '九尾', rows, [['pet', '替它拂掉灰'],
                                *([] if LAID in self.seen[i] else [['lay', '放一枝花']])]
        if phase == 'ruin':
            rows = (('旁白', '九尾守在墓前，看见你，尾巴轻轻摇了摇。亮着火的尾尖又多了几条。' if self.valley_days()
                     else '九尾坐在墓前，望着山口的太阳。'),)
            return '九尾', rows, [['join', '邀请九尾同行'], ['pet', '摸摸它的头'], ['later', '以后再说']]
        if FOX in self.busy_sites:
            return '九尾', (('旁白', '这里已经有人在和九尾对战了。'),), []
        if self.valley_can_fight():
            rows = (('旁白', '九尾挡在绯婆婆身前。它没有躲开，也没有先动手。'),)
            return '九尾', rows, [['coop', '两个人一起上前'], ['fight', '一个人上前'], ['undo', '再想想']]
        rows, mine, other = TRUTH_LINES, self.valley_votes.get(i), self.valley_votes.get(1-i)
        wish = {'stop': '让它停下来', 'stay': '让它留在这一天'}
        if other and not self.solo:
            rows = (('旁白',
                     say('{name}想{wish}。', name=self.players[1-i].get('name') or '同伴',
                         wish=wish[other])),)
        elif mine and not self.solo:
            rows = (('旁白', say('你想{wish}。等同伴也选好，就这么定了。', wish=wish[mine])),)
        return '九尾', rows, [['stop', '让它停下来'], ['stay', '让它留在这一天'], ['more', '再聊聊']]

    def valley_inspected(self, i, key):
        """What follows after inspect opened a panel."""
        phase = self.valley_phase()
        if key == GRANNY and phase in ('live', 'odd') and FLOWER not in self.seen[i]:
            self.seen[i][FLOWER] = 1
            self.valley_again[i] = self.panel[i][1]
            self.valley_give = (i, self.now)
            self.keep(i, FLOWER, '绯婆婆的花', '她踮起脚，把花别在你头上，说今天的花开得特别好。')
            if MET not in self.flags:
                self.flags[MET] = '1'
                self.valley_record(MET)
            self.want_save = True
        elif (key in SAME or key in DOORS) and phase in ('live', 'odd'):
            self.valley_heard[key] = self.valley_heard.get(
                key, int(key == ALU and ENTER in self.seen[i]))+1
            if phase == 'live' and self.valley_heard[key] > 1 and MET in self.flags:
                self.valley_again[i] = self.panel[i][1]
                self.valley_notice_odd()
        elif key == GUEST and phase in ('live', 'odd', 'kept', 'choice'):
            n = int(self.flags.get(GUEST_TALK, '0'))+1
            self.flags[GUEST_TALK] = str(min(n, 4))
            self.want_save = True
            if n == 3 and phase == 'live':
                self.valley_notice_odd()
        elif key == WELL and phase == 'odd' and SEEN_WELL not in self.flags:
            self.flags[SEEN_WELL] = '1'
            self.valley_record(SEEN_WELL)
        elif key == GRAVE and phase == 'odd' and SEEN_GRAVE not in self.flags:
            if self.valley_granny.there() and self.valley_granny.goal == GRAVE_STAND:
                self.valley_meet_grave(i)
            else:
                self.valley_come = True
        elif key == FOX and phase == 'choice' and MEMORY not in self.seen[i]:
            self.tell_team(i, MEMORY, self.valley_free, self.tide_open)
        elif key == FOX and phase == 'rest' and VISITED not in self.flags:
            self.flags[VISITED] = '1'
            self.valley_again[i] = self.panel[i][1]
            self.want_save = True

    def valley_notice_odd(self):
        self.flags[ODD] = '1'
        self.valley_record(ODD)
        self.valley_wait = 0

    def valley_meet_grave(self, i):
        self.valley_come = False
        self.tide_open(i, GRAVE_TALK)
        self.flags[SEEN_GRAVE] = '1'
        self.valley_record(SEEN_GRAVE)
        self.valley_wait = self.now+7

    def valley_reach(self, i, key):
        """Whether the player is still close enough when choosing a button."""
        if key in TALKS:
            return self.players[i]['region'] == VALLEY
        s = self.nearest(i, key)
        return bool(s and dist(self.players[i]['pos'], center(s['x'], s['y'])) <= 60)

    def valley_resolve(self, i, key, cmd):
        if not self.valley_reach(i, key):
            return
        phase = self.valley_phase()
        if cmd == 'more':
            return self.valley_more(i, key, phase)
        if cmd == 'truth':
            return self.valley_tell(i, FOX) if phase == 'choice' else None
        if cmd == 'go' and self.open_track(FOX):
            return self.travel_track(i, next(n for n, row in enumerate(TRACKS) if row[0] == FOX))
        if cmd in ('stop', 'stay') and phase == 'choice' and not self.valley_can_fight():
            return self.valley_vote(i, cmd)
        if cmd == 'undo' and self.valley_can_fight() and FOX not in self.busy_sites:
            self.flags.pop(CHOICE)
            self.valley_votes.clear()
            if self.invite and self.invite['id'] == FOX:
                self.invite = None  # they changed their mind, so cancel the open invitation as well
            self.want_save = True
            return self.valley_tell(i, FOX)
        if cmd in ('fight', 'coop') and self.valley_can_fight():
            return self.story_fight(i, FOX, cmd == 'coop')
        if cmd == 'pet' and phase in ('ruin', 'rest') and not self.shared_story_claimed(FOX):
            self.valley_pet, self.valley_ask = (i, self.now), i if key == DAWN else None
            return self.share(i, PET_JOINED if phase == 'ruin' else PET_REST)
        if cmd == 'lay' and phase == 'rest' and LAID not in self.seen[i]:
            # Each trainer lays a flower: together when they stand beside each other.
            seats = [j for j in self.witnesses(i) if LAID not in self.seen[j]]
            for j in seats:
                self.seen[j][LAID] = 1
            if LAID not in self.flags:
                self.flags[LAID] = '1'
                self.valley_record(LAID)
            self.want_save = True
            for j in seats:
                self.big(j, '你们各放了一枝花。风吹过来，两枝靠在一起，都没有倒。' if len(seats) > 1
                         else '你把花放在石碑前。风吹过来，它没有倒。')
            return
        if cmd == 'join' and phase == 'ruin' and not self.shared_story_claimed(FOX):
            self.valley_join(i)

    def valley_more(self, i, key, phase):
        """Optional lines, shown one after another without changing progress."""
        rows = MORE_TRUTH if key == FOX else MORE_ODD
        self.valley_tell(i, key)
        self.valley_extra[i] = (self.panel[i][1], rows)

    def valley_vote(self, i, cmd):
        self.valley_votes[i] = cmd
        # With the friend offline or asleep one player decides, as in the old school and on the north
        # mountain, or this chapter would never go on.
        if (has_a_say(self, i) and not self.agreed
            and self.valley_votes.get(1-i) != cmd):
            wish = '让它停下来' if cmd == 'stop' else '让它留在这一天'
            self.notice(1-i,
                        say('{name}想{wish}，去村口看看九尾吧。', name=self.players[i].get('name') or '同伴',
                            wish=wish))
            self.changes[1-i] += 1
            return self.notice(i, '等同伴也做出相同的决定。')
        self.valley_votes.clear()
        near = [j for j in self.valley_here() if j == i or self.valley_close(j, FOX_MOUTH) and
                (self.valley_free(j) or self.panel[j] and self.panel[j][0] == FOX)]
        if cmd == 'stop':
            self.flags[CHOICE] = 'stop'
            self.valley_record('stop')
            for j in near:
                self.valley_tell(j, FOX)
            return
        self.flags[FOX] = LEAVE
        self.flags[DAY] = str(self.life.day(self.now))
        self.valley_record(LEAVE)
        self.valley_pet = (i, self.now)
        for j in near:
            self.valley_tell(j, STAY)

    def valley_join(self, i):
        self.join_team(i, FOX, 'befriend')
        for j in self.valley_seats():
            self.record(j, '九尾愿意跟着你们，去看看别的花。')
            if self.panel[j] and self.panel[j][0] in (DAWN, FOX):
                self.panel[j] = None
                self.changes[j] += 1
        self.want_save = True

    def valley_after_trial(self, trial, outcome):
        if trial.site.get('id') != FOX or outcome != 'A':
            return
        if FOX not in self.flags:
            # Write the ending the moment the battle is won; when the farewell or the fading was
            # interrupted, loading continues at the farewell.
            self.flags[FOX], self.flags[FADE] = STOP, 'wait'
            self.flags[DAY] = str(self.life.day(self.now))
            self.valley_record(STOP)
            self.valley_told.clear()
            for i in trial.seats:
                if self.results[i]:
                    self.results[i]['valleyStory'] = True

    def tick_valley(self):
        dt, self.valley_at = min(.5, max(0, self.now-self.valley_at)), self.now
        here = self.valley_here()
        if (self.flags.get(FOX) == LEAVE and REST not in self.flags and not here
            and self.valley_days() > 0):
            self.flags[REST] = '1'
            self.valley_fox = Walker(FOX_GRAVE)
            self.valley_record(REST)
        if not here:
            return
        phase = self.valley_phase()
        for i in here:
            if inside(self.players[i]['pos'], 2):
                # only talks in the village: aggressive wild partners do not follow inside
                self.grace[i] = max(self.grace[i], self.now+1)
        if phase in ('live', 'odd', 'choice'):
            for i in here:
                if (ENTER not in self.seen[i] and self.valley_free(i)
                    and inside(self.players[i]['pos'])):
                    self.tell_team(i, ENTER, self.valley_free, self.valley_tell)
        if phase == 'farewell':
            self.valley_say_goodbye(here)
        elif phase == 'fading' and self.valley_time() >= FADE_END:
            self.valley_morning(here)
        if self.valley_ask is not None and self.now-self.valley_pet[1] >= 3.5:
            i, self.valley_ask = self.valley_ask, None
            if i in here and self.valley_free(i) and not self.shared_story_claimed(FOX):
                self.stop(i)
                self.open_talk(i, DAWN)
                self.valley_extra[i] = (self.panel[i][1], (('旁白', '它抬起头，看着你们，没有走开。'),))
        self.valley_move(self.valley_phase(), dt)

    def valley_say_goodbye(self, here):
        near = [i for i in here if self.valley_close(i, FOX_MOUTH)]
        for i in near:
            if self.panel[i] and self.panel[i][0] == FOX:
                self.panel[i] = None  # the one left at the choice after the friend stepped forward
            if i not in self.valley_told and self.valley_free(i):
                self.valley_told.add(i)
                self.valley_tell(i, FAREWELL)
        told = [i for i in near if i in self.valley_told]
        if told and not any((i not in told or self.attends(i, FAREWELL)) and waits_for(self, i) for i in near):
            self.valley_fading = self.now
            self.valley_told = set(told)
            for i in told:
                self.stop(i)

    def valley_morning(self, here):
        """All gone, and a real day begins: set the world clock to the next morning, as when
        sleeping.
        """
        from activities.life import HOUR
        self.valley_fading = None
        self.flags[FADE] = 'done'
        life = self.life
        current = life.offset+self.now
        target = (life.day(self.now)*24+DAWN_HOUR)*HOUR
        if target <= current:
            target += 24*HOUR
        life.offset = target-self.now
        life.gather(self.now, False, self.sky)
        self.flags[DAY] = str(life.day(self.now))
        self.valley_fox = Walker(FOX_MOUTH)
        self.want_save = True
        for i in self.valley_seats():
            if i in here and i in self.valley_told and self.valley_free(i):
                self.valley_tell(i, DAWN)
            else:
                self.notice(i, '赤岩谷的太阳升起来了。')
        self.valley_told.clear()

    def valley_talking(self, *keys):
        """Whether someone is talking to her or walking up to her."""
        for i in self.valley_here():
            if (self.panel[i] and self.panel[i][0] in keys or self.walk_to[i]
                and self.walk_to[i][1] == ('spot', keys[0])):
                return i
        return None

    def valley_move(self, phase, dt):
        granny, fox, walls = self.valley_granny, self.valley_fox, self.valley_walls()
        granny.moving = fox.moving = False
        nearest = min(self.valley_here(), key=lambda i: dist(self.players[i]['pos'], granny.pos))
        face = self.players[nearest]['pos']
        if phase in ('ruin', 'rest'):
            if phase == 'ruin' and self.valley_pet and self.now-self.valley_pet[1] < 4:
                # being petted, so it stays
                return fox.turn(*self.players[self.valley_pet[0]]['pos'])
            seat = next((i for i in self.valley_here() if self.panel[i]
                         and self.panel[i][0] == DAWN), None)
            if seat is not None:
                # Walks up, sits down and waits to be petted.
                x, y = cell(self.players[seat]['pos'])
                beside = [q for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1))
                          if clear(center(*q), VALLEY, walls)]
                if beside and fox.goal not in beside:
                    fox.go(beside[0], walls)
                fox.step(84*dt)
                if fox.there():
                    fox.turn(*self.players[seat]['pos'])
                return
            fox.go(FOX_GRAVE, walls)
            fox.step(64*dt)
            if fox.there():
                fox.turn(*center(*VILLAGE['grave']))
            return
        if phase == 'fading':
            return
        if phase in ('choice', 'farewell'):
            granny.go(MOUTH, walls)
            fox.go(FOX_MOUTH, walls)
            granny.step(52*dt)
            fox.step(84*dt)
            for a in (granny, fox):
                if a.there():
                    a.turn(*face)
            return
        seat = self.valley_talking(GRANNY, GRAVE_TALK, STAY)
        if seat is not None:
            granny.turn(*self.players[seat]['pos'])
            return self.valley_heel(dt, walls)
        if phase == 'kept':
            granny.go(TRACK_STAND, walls)
            granny.step(46*dt)
            if granny.there():
                granny.turn(*face)
                for i in self.valley_here():
                    if (SENT not in self.seen[i] and self.valley_free(i)
                        and dist(self.players[i]['pos'], granny.pos) < 90):
                        self.tell_team(i, SENT, self.valley_free,
                                       lambda j, _: self.valley_tell(j, SEND))
            return self.valley_heel(dt, walls)
        if phase == 'live':
            if MET not in self.flags:
                granny.go(MOUTH, walls)
                granny.step(34*dt)
                if granny.there():
                    granny.turn(*face)
                return self.valley_heel(dt, walls)
            stops = STROLL
        else:
            stops = (FIELD, GRAVE_STAND)
            if self.valley_come and granny.goal != GRAVE_STAND:
                self.valley_wait, self.valley_stop = 0, 0
        if granny.there() and not granny.path:
            if granny.goal == GRAVE_STAND:
                granny.turn(*center(*VILLAGE['grave']))
                if self.valley_come:
                    for i in self.valley_here():
                        if (dist(self.players[i]['pos'], center(*VILLAGE['grave'])) <= 110
                            and self.valley_free(i)):
                            self.valley_meet_grave(i)
                            break
                    else:
                        if not self.valley_talking(GRAVE):
                            self.valley_come = False
            if self.now >= self.valley_wait:
                self.valley_stop = (self.valley_stop+1) % len(stops)
                granny.go(stops[self.valley_stop], walls)
                self.valley_wait = 0
        granny.step((62 if self.valley_come else 34)*dt)
        if granny.there() and not granny.path and not self.valley_wait:
            self.valley_wait = self.now+(7 if granny.goal == GRAVE_STAND else 4)
        self.valley_heel(dt, walls)

    def valley_heel(self, dt, walls):
        """Ninetales follows the old woman. At the grave it lies down and only follows a while
        after she left.
        """
        granny, fox = self.valley_granny, self.valley_fox
        if granny.goal == GRAVE_STAND and dist(granny.pos, center(*GRAVE_STAND)) < 60:
            fox.go(FOX_GRAVE, walls)
            fox.step(60*dt)
            if fox.there():
                fox.turn(*center(*VILLAGE['grave']))
                self.valley_fox_wait = self.now+2.5
            return
        if self.now < self.valley_fox_wait:
            return
        gap = dist(fox.pos, granny.pos)
        if gap > 27:
            at = cell(granny.pos)
            if clear(center(*at), VALLEY, walls):
                fox.go(at, walls)
            fox.step(min(gap-25, (80 if gap > 60 else 40)*dt))
        else:
            fox.path, fox.goal = [], cell(fox.pos)


def farewell(field, i, value):
    field.valley_told.add(i)
    field.tide_open(i, FAREWELL)


def valley_hush(f, i):
    """The farewells are all in the village; who is up in the hills goes on."""
    p = f.players[i]
    return bool((f.valley_parting() or f.valley_ask is not None) and p['region'] == VALLEY and inside(p['pos'], 2))


def repeats(field, i, ticket):
    """Whether this is the panel with the words of the moment, which nobody says later."""
    return field.valley_again[i] == ticket


def repeat(field, i):
    field.valley_again[i] = field.panel[i][1]


EPISODE = Episode(
    'valley', ValleyStory,
    register=register,
    places=frozenset(SPOT_KEYS),
    talks=frozenset(STORY),
    once={
        ENTER: Once(still=lambda f, i: f.valley_phase() in ('live', 'odd', 'choice')),
        **{key: Once(first=repeats, still=lambda f, i: f.valley_phase() in ('live', 'odd'), ready=repeat)
           for key in (GRANNY, *SAME, *DOORS)},
        GUEST: Once(still=lambda f, i: f.valley_phase() in ('live', 'odd', 'choice', 'kept')),
        GRAVE_TALK: Once(still=lambda f, i: f.valley_phase() in ('odd', 'choice')),
        MEMORY: Once(still=lambda f, i: f.valley_phase() == 'choice'),
        FAREWELL: Once(still=lambda f, i: f.valley_phase() == 'farewell', ready=lambda f, i: f.valley_told.add(i)),
        DAWN: Once(first=lambda f, i, ticket: (f.valley_extra.get(i) or [None])[0] != ticket,
                   still=lambda f, i: f.valley_phase() == 'ruin' and not f.shared_story_claimed(FOX)),
        STAY: Once(still=lambda f, i: f.valley_phase() == 'kept'),
        SEND: Once(still=lambda f, i: f.valley_phase() == 'kept'),
        FOX: Once(first=repeats, still=lambda f, i: f.valley_phase() == 'rest', ready=repeat),
    },
    visible=lambda f, key: f.valley_visible(key),
    point=lambda f, point: f.valley_spot(point),
    opened=lambda f, i, key: f.valley_inspected(i, key),
    panel=lambda f, i, key, ticket: f.valley_point(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.valley_resolve(i, key, cmd),
    start=lambda f: f.init_valley(),
    tick=lambda f, dt: f.tick_valley(),
    after_battle=lambda f, trial, outcome: f.valley_after_trial(trial, outcome),
    results={'valleyStory': farewell},
    walls=lambda f, z: f.valley_walls() if z == VALLEY else (),
    wild_walls=lambda f, z: VILLAGE_CELLS if z == VALLEY else (),
    holds=lambda f, i: f.valley_watching(i),
    busy=lambda f, i: f.valley_watching(i),
    playing=lambda f: (f.valley_parting() or f.valley_ask is not None and f.valley_here()) and (VALLEY,),
    hush=valley_hush,
    # Whoever makes Ninetales stop has not won anything to cheer about.
    soft=lambda f, i: f.players[i]['region'] == VALLEY and (f.valley_can_fight() or f.valley_phase() in ('farewell', 'fading')),
    view=lambda f, i, z: f.valley_view(i),
    decorate=lambda f, i, spots: f.valley_decorate(i, spots),
    # Winning is not the end: the farewell still has to be seen, and the road waits for it too.
    goals_over={FOX: lambda f, i: f.valley_phase() in ('ruin', 'rest', 'kept')},
    goal=lambda f, i, home: f.valley_goal(home),
    goal_location=lambda f, i, key: gym_practice.before_the_fox(f, i, key) or f.valley_goal_location(key),
    # Turn the two old choices, or a Ninetales already caught, into the matching stage.
    settle=lambda f, save: f.load_valley(),
    cards=CARDS)
