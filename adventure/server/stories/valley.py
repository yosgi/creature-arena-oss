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
- Nobody waits for a friend who has put the controller down (field/awake.py). Whoever missed the farewell is
told about it afterwards.
- Two trainers have to choose the same, and both can change until then; a single player decides
alone. Both endings open the old road.
- Old saves with only one of the two old values, or with Ninetales caught, are mapped to the
matching stage, and there is never a second Ninetales.
"""
from math import dist

from field.awake import ask_once_more, awake, has_a_say, once_more, overruled, tell_overruled, waits_for
from field.dialogue import ALONE, JOINT, VOTES
from i18n import say
from stories import eggs, gym_practice, scenes
from stories.episode import Episode, Once
from stories.valley_folk import HOME, PONY, ValleyFolk
from stories.valley_guest import EGGS, RED_TABLE, called
from stories.valley_walk import CALM, Walker, ValleyWalk
from stories.valley_words import (
    AGAIN_LINES, ALONE_LINES, ALU, AUNTIE, BOWL, CARDS, CHOICE, DAWN, DAWN_HOUR, DAWN_LINES, DAY, DOORS,
    DOOR_LINES, DOOR_NAMES, ENTER, ENTER_LINES, FADE, FADE_END, FAREWELL, FAREWELL_LINES, FAREWELL_TOLD,
    FLOWER, FOX, FOX_GRAVE, FOX_MOUTH, FOX_WAITS, GIVE_LINES, GRANNY, GRAVE, GRAVE_BY_ONESELF, GRAVE_LINES,
    GRAVE_MOSS, GRAVE_STAND, GRAVE_TALK, GU, GUEST, GUEST_LINE, GUEST_TALK, HOUSE_GAP, HOUSE_TIME, KIDS, LAID, LATE, LEAVE,
    LEVEL, LOGS, LOOK, LOOKING, LOOK_LINES, MEAL, MEAL_LINES, MEMORY, MEMORY_LINES, MET, MORE_ODD, MORE_TRUTH, MOUTH, NEAR, NOTE, ODD,
    PET_BOTH, PET_JOINED, PET_REST, PLAYING, POWER, REST, REST_LINES, SAME, SEEN_GRAVE, SEEN_WELL, SEND, SEND_LINES, SENT,
    SHADOWS, SPOT_KEYS, STANDING, STAY, STAY_LINES, STILL, STOP, STORY, STROKED, TABLE, TALKS, TINDER, TRACK,
    TRUTH_LINES, VALLEY, VISITED, WELL, WELL_LINES, WHOSE_GRAVE)
from world.boxes import Aside, creature, person, union
from world.places import SPOTS, TRACKS
from world.regions import TILE, VILLAGE, Z, cell, center, clear

# First the wish of both, then whether they step up or think again.
WISH = {'stop': '让它停下来', 'stay': '让它留在这一天'}
JOINT[FOX] = (('stop', 'stay'), ('coop', 'undo'))
ALONE.add(FOX)
VOTES.add(FOX)


BITE = 2.4  # seconds at the long table until the first bite is swallowed
INVITED = 'valley_invited'  # the seat Ninetales has said yes to, while the friend is still with it
WAITS = '九尾点了点头。等{name}也和它说完话，就一起走。'
STAYS = 60  # seconds it waits for that friend
ASKS = 25  # seconds: later than that nobody is asked any more whether Ninetales may come along; one can still ask it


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
                          (TRACK, VILLAGE['track'], '褪色的古道'), (AUNTIE, HOME[AUNTIE], '石榴婶'), (TINDER, HOME[TINDER], '小灶')):
        spot(key, VALLEY, *at, name, 'story', transient=True, whole=key == GRAVE)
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


def in_street(pos):
    """Down between the houses, from where one sees and hears Lou, not up on the slope behind them."""
    return inside(pos) and cell(pos)[1] >= 29


# Half the width and the height of each house in pixels, as in HOMES (web/maps/red_rock_valley_houses.js).
ROOFS = ((56, 92), (58, 74), (58, 92), (54, 62), (60, 92), (54, 86))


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
# The cell between oven and rack is too narrow for anybody. The long table goes with them.
PROPS = {VILLAGE['oven'], VILLAGE['rack'], (23, 36), *((VILLAGE['table'][0]+n, VILLAGE['table'][1]) for n in range(3))}


def boxes(f, *who):
    """The people a talk is about, for the picture that holds everybody (field/staging.py)."""
    at = dict(granny=person, fox=lambda x, y: creature(x, y, 56, 46))
    out = []
    for name in who:
        walker = f.valley_granny if name == 'granny' else f.valley_fox
        out.append(at[name](*cell(walker.pos)) if isinstance(name, str) else person(*name))
    return out


def roofs(f):
    """What hides whoever stands behind it, as boxes for `clear` of Aside."""
    out = []
    for n, (at, (half, high)) in enumerate(zip(VILLAGE['houses'], ROOFS)):
        if f.valley_house_up(n):
            x, y = center(*at)
            out.append((x-half, y-high, x+half, y-26))
    return out


# The way of Ninetales with the last flower, as in web/valley.js.
LAST_WAY = [center(*FOX_MOUTH), (27*TILE, 33*TILE), (18*TILE, 33*TILE)]


def beside(f, *who, clear=(), ways=()):
    """Trainers stand to the left and right of these, and hide none of them, nor those in `clear`."""
    found = boxes(f, *who)
    return Aside(beside=union(found), clear=(*found, *boxes(f, *clear), *roofs(f)), ways=ways)


class ValleyStory(ValleyWalk, ValleyFolk):
    def init_valley(self):
        self.init_valley_folk()
        # Runtime only.
        self.valley_granny, self.valley_fox = Walker(MOUTH), Walker(FOX_MOUTH if MET in self.flags else FOX_WAITS)
        # until when the old woman stands, and which stop she is at
        self.valley_wait, self.valley_stop = 0, 0
        self.valley_fox_wait = 0
        self.valley_heard = [{}, {}]  # how often each villager has spoken to each trainer
        self.valley_again = [None, None]  # the panel that repeats a talk
        self.valley_votes = {}
        self.valley_give = None  # (seat, time, whether on both): the old woman puts a flower on someone
        self.valley_stays = 0  # until when it still sits beside them after that page
        self.valley_pet = None  # (seat, time): petting Ninetales
        self.valley_pet_next = []  # seats that chose to as well: it goes to them afterwards
        self.valley_pet_at = 0  # when they chose to
        self.valley_pet_far = False  # it still comes to them
        self.valley_pet_told = True  # what it does under their hand was said
        self.valley_calm = 0  # until then nobody chats about anything else
        # by seat, when they petted it in the morning: ask afterwards whether it should come along
        self.valley_ask = [None, None]
        self.valley_asked = [0, 0]  # by seat: the ticket of that second question, while it is open
        self.valley_invite_at = 0
        self.valley_fading = None
        self.valley_told = set()  # seats that heard the farewell this time
        self.valley_slept = {}  # seat that had put the controller down when it began: its last press
        self.valley_come = 0  # since when she is on her way to someone who reached the grave first
        self.valley_sat = [None, None]  # how each sat before the page of the meal opened
        self.valley_meal = [None, None]  # the sitting at the long table that was told already
        self.valley_clear = {}  # seat -> (panel number, place) it steps to while a page is open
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
        saves without the day, or with a damaged one, count as long ago.
        """
        try:
            return max(0, self.life.day(self.now)-int(self.flags.get(DAY, '')))
        except (TypeError, ValueError, OverflowError):
            return 8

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
        if k in (AUNTIE, TINDER):
            return not self.valley_local_in(k)
        if k == GRANNY:
            return phase in ('live', 'odd', 'kept')
        return phase in ('live', 'odd', 'choice', 'kept')

    def valley_spot(self, point):
        k, phase = point['id'], self.valley_phase()
        if k == GRANNY:
            point['x'], point['y'] = cell(self.valley_granny.pos)
        elif k in (AUNTIE, TINDER):
            point['x'], point['y'] = cell(self.valley_locals[k].pos)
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
        out['folk'] = self.valley_folk_view()
        if open_at(LOOK):
            out['look'] = 1  # the children stop, and the shadows are darker
        if BOWL in self.flags:
            out['bowl'] = 1
        if called(self) and self.egg_scene.get('bowl') or BOWL in self.flags:
            out['cup'] = 1
        if phase in ('ruin', 'rest'):
            out['seeds'] = min(4, self.valley_days())
            out['sacks'] = int(self.valley_days() > 0)
            out.update(days=min(9, self.valley_days()), claimed=int(self.shared_story_claimed(FOX)),
                       laid=int(LAID in self.flags))
        for name, event in (('give', self.valley_give), ('pet', self.valley_pet)):
            if name == 'pet' and self.valley_pet_far:
                continue
            if event and now-event[1] < 6:
                out[name] = [event[0], round(now-event[1], 2), *map(int, event[2:])]
        if phase in ('odd', 'choice') and open_at(WELL):
            out['mirror'] = 1
        if open_at(MEMORY):
            out['memory'] = 1
        if self.flags.get(CHOICE) == 'stop' and phase == 'choice':
            out['guard'] = 1
        return dict(valley=out)

    def valley_way_on(self, i, z):
        """Once the village is over the old path leads straight to the Misty Pines: the news, the journal, the map and
        the path itself name that one way. The gate beside it leads into the cave."""
        if z != Z('mist_pines') or self.players[i]['region'] != VALLEY or not self.open_track(FOX):
            return None
        s = SPOTS[TRACK]
        return dict(id=TRACK, x=s['x'], y=s['y'], hint='在雾松林。沿着村子西边的「褪色的古道」走，就到了。')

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
                GRAVE: '石碑前的绯婆婆'}.get(target, '村口的九尾')
        if (self.players[0]['region'] != VALLEY
            and (self.solo or self.players[1]['region'] != VALLEY) and target == GRANNY):
            name = '红石头山谷里的村子'
        if target == GRANNY or target == GRAVE and not at_grave(self):
            x, y = cell(self.valley_granny.pos)
            if target == GRAVE:
                name = '跟着绯婆婆走'
        return dict(id=target, name=name, z=VALLEY, x=x, y=y)

    def valley_can_fight(self):
        return self.valley_phase() == 'choice' and self.flags.get(CHOICE) == 'stop'

    def valley_knows_dragon(self):
        story = self.tide_story
        return bool(story['met'] or story['heard']
                    or any('lamplight' in self.seen[i] for i in self.valley_seats()))

    def valley_guest_rows(self, i):
        n = int(self.seen[i].get(GUEST_TALK) or 1)
        first = ('旅人', GUEST_LINE)
        if n == 2:
            return (('旅人', '等我办完事就回去。它不爱吃饭，得有人劝。'),
                    ('B', '你就是它的主人！它一直在等你！' if self.valley_knows_dragon() else '它一个人在等你？那你快回去吧。'))
        if n == 3:
            return (first, ('A', '他也是幻境里的人。九尾见过他，把他一起记住了。' if ODD in self.flags
                            else '这句话，刚才是不是听过了？'))
        return (first,)

    def valley_point(self, i, key, ticket):
        title, rows, buttons, alone = '红石头的村子', (), [], None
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
                if again and self.told_long(i, SHADOWS, ticket):
                    rows, alone = rows+AGAIN_LINES, rows+ALONE_LINES[AGAIN_LINES]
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
            title, rows, buttons = self.valley_grave_panel(i, phase, claimed, ticket)
        elif key == MEAL:
            title, rows, buttons = '长桌', MEAL_LINES, [['more', '再聊聊']]
        elif key == LOOK:
            title, rows = '脚下的影子', LOOK_LINES
        elif key in (AUNTIE, TINDER):
            title, rows = SPOTS[key]['name'], self.valley_local_words(i, key)
        elif key == GRAVE_TALK:
            title, rows = '绯婆婆', GRAVE_LINES
            self.told_long(i, WHOSE_GRAVE, ticket)
        elif key == MEMORY:
            title, rows, buttons = '九尾', MEMORY_LINES, [['truth', '继续']]
        elif key == FOX:
            title, rows, buttons = self.valley_fox_panel(i, phase, ticket)
        elif key == FAREWELL:
            title, rows = '绯婆婆', FAREWELL_LINES
            if phase != 'farewell':
                rows = tuple((who, say(line, mate=self.partner_name(i)) if '{mate}' in line else line) for who, line in FAREWELL_TOLD)
        elif key == DAWN:
            title, rows = '山谷的早晨', DAWN_LINES
            buttons = [] if claimed else [['pet', '摸摸它的头'], ['join', '邀请九尾同行'], ['later', '以后再说']]
        elif key == STAY:
            title, rows = '绯婆婆', STAY_LINES
        elif key == SEND:
            title, rows = '绯婆婆', SEND_LINES
        elif key == GUEST:
            title, rows = '旅人', self.valley_guest_rows(i)
            if rows[-1][0] == 'B':
                alone = (rows[0], ('*', rows[-1][1]))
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
            rows, alone, buttons = extra[1], None, [b for b in buttons if b[0] != 'more']
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.tide_lines(self.cast_lines(i, rows, alone or ALONE_LINES.get(rows), ticket=ticket)),
                                     buttons=buttons, form='', level=0))

    def valley_grave_panel(self, i, phase, claimed, ticket):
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
        if SEEN_GRAVE not in self.flags:
            return title, GRAVE_MOSS, []
        if not self.told_long(i, WHOSE_GRAVE, ticket):
            return title, (('旁白', '石碑上刻着一个「绯」字，旁边的土被趴出了一个浅窝。'),), []
        return title, GRAVE_BY_ONESELF, []

    def valley_fox_panel(self, i, phase, ticket):
        if phase == 'rest':
            rows = REST_LINES if self.told_long(i, VISITED, ticket) else (('旁白', '风把一片花瓣吹到它鼻尖上。它还是睡得很沉。'),)
            return '九尾', rows, [['pet', '替它拂掉灰'],
                                *([] if LAID in self.seen[i] else [['lay', '放一枝花']])]
        if phase == 'ruin':
            rows = (('旁白', '九尾守在墓前，看见你，尾巴轻轻摇了摇。亮着火的尾尖又多了几条。' if self.valley_days()
                     else '九尾坐在墓前，望着山口的太阳。'),)
            return '九尾', rows, [['pet', '摸摸它的头'], ['join', '邀请九尾同行'], ['later', '以后再说']]  # the keys of the morning
        if FOX in self.busy_sites:
            return '九尾', (('旁白', '这里已经有人在和九尾对战了。'),), []
        if self.valley_can_fight():
            rows = (('旁白', '九尾挡在绯婆婆身前。它没有躲开，也没有先动手。'),)
            return '九尾', rows, [*self.ways_in([['coop', '两个人一起上前'], ['fight', '一个人上前']]), ['undo', '再想想']]
        rows, mine, other = TRUTH_LINES, self.valley_votes.get(i), self.valley_votes.get(1-i)
        if other and not self.solo:
            rows = (('旁白',
                     say('{name}想{wish}。', name=self.players[1-i].get('name') or '同伴',
                         wish=WISH[other])),)
        elif mine and not self.solo:
            rows = (('旁白', say('你想{wish}。等同伴也选好，就这么定了。', wish=WISH[mine])),)
        again = once_more(self, i, FOX)
        if again:
            rows += again
        elif not (self.solo or has_a_say(self, i)):
            rows += (('旁白', say('{name}这会儿不在。你来定，等回来再讲给{name}听。', name=self.partner_name(i))),)
        return '九尾', rows, [['stop', '让它停下来'], ['stay', '让它留在这一天'], ['more', '再聊聊']]

    def valley_inspected(self, i, key):
        """What follows after inspect opened a panel."""
        phase = self.valley_phase()
        if key == GRANNY and phase in ('live', 'odd') and FLOWER not in self.seen[i]:
            # The friend who hears it with them gets one as well.
            seats = [j for j in self.witnesses(i) if FLOWER not in self.seen[j] and (j == i or self.panel[j] in (None, self.panel[i]))]
            for j in seats:
                self.seen[j][FLOWER] = 1
                self.valley_again[j] = self.panel[i][1]
                self.keep(j, FLOWER, '绯婆婆的花', '她踮起脚，把花别在你头上，说今天的花开得特别好。')
            self.valley_give = (i, self.now, len(seats) > 1)
            if MET not in self.flags:
                self.flags[MET] = '1'
                self.valley_record(MET)
            self.want_save = True
        elif (key in SAME or key in DOORS) and phase in ('live', 'odd'):
            for j in self.witnesses(i):  # the friend beside them has heard it as well
                self.valley_heard[j][key] = self.valley_heard[j].get(key, int(key == ALU and ENTER in self.seen[j]))+1
            if self.valley_heard[i][key] > 1 and MET in self.flags:
                self.valley_again[i] = self.panel[i][1]
                if phase == 'live':
                    self.valley_notice_odd()
        elif key in (AUNTIE, TINDER):
            self.valley_locals[key].turn[i] += 1
        elif key == GUEST and phase in ('live', 'odd', 'kept', 'choice'):
            n = int(self.seen[i].get(GUEST_TALK) or 0)+1  # each trainer hears him from the beginning
            for j in self.witnesses(i):
                self.seen[j][GUEST_TALK] = max(int(self.seen[j].get(GUEST_TALK) or 0), min(n, 4))
            self.flags[GUEST_TALK] = str(max(int(self.flags.get(GUEST_TALK, '0')), min(n, 4)))
            self.want_save = True
            if n == 3 and phase == 'live':
                self.valley_notice_odd()
        elif key == WELL and phase == 'odd' and SEEN_WELL not in self.flags:
            self.flags[SEEN_WELL] = '1'
            self.valley_record(SEEN_WELL)
        elif key == GRAVE and phase == 'odd' and SEEN_GRAVE not in self.flags:
            if at_grave(self) and self.valley_fox.at(FOX_GRAVE):
                self.valley_meet_grave(i)
            else:
                self.valley_come = self.valley_come or self.now
        elif key == FOX and phase == 'choice' and MEMORY not in self.seen[i]:
            self.tell_team(i, MEMORY, self.valley_free, self.tide_open)

    def valley_notice_odd(self):
        self.flags[ODD] = '1'
        self.valley_record(ODD)
        self.valley_wait = 0

    def valley_meet_grave(self, i):
        self.valley_come = 0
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
            self.valley_ask[i] = self.now if key == DAWN else None
            if key == DAWN:
                self.seen[i][STROKED], self.valley_asked[i] = 1, 0
                self.want_save = True
            if phase == 'rest':
                self.valley_pet_now(i)
                return self.share(i, PET_REST)
            return self.valley_stroke(i)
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
            self.notice(1-i,
                        say('{name}想{wish}，去村口看看九尾吧。', name=self.players[i].get('name') or '同伴',
                            wish=WISH[cmd]))
            self.changes[1-i] += 1
            return self.notice(i, '等同伴也做出相同的决定。')
        theirs = self.valley_votes.get(1-i)
        if ask_once_more(self, i, FOX, cmd, theirs):
            return self.valley_tell(i, FOX)
        if overruled(self, i, cmd, theirs):
            tell_overruled(self, i, '让九尾停下来' if cmd == 'stop' else '让九尾留在这一天')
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

    def valley_soft(self, i):
        """The battle with Ninetales, its result and the farewell; a wild battle is a victory like any other."""
        return (scenes.battles(self, i, FOX)
                or self.valley_phase() in ('farewell', 'fading') and not (self.fights[i] or self.results[i]))

    def valley_with_it(self, i):
        """Whether this trainer still answers the page of the morning, or has just stroked Ninetales and is asked again."""
        return bool(not (self.solo or self.offline[i]) and awake(self, i) and self.players[i]['region'] == VALLEY
                    and (self.panel[i] and self.panel[i][0] in (DAWN, FOX) or self.valley_ask[i] is not None))

    def valley_join(self, i):
        """It comes along with both, but first the friend may finish as well: everybody answers for themselves."""
        if self.valley_with_it(1-i):
            if INVITED not in self.flags:
                self.flags[INVITED], self.valley_invite_at = str(i), self.now
                self.want_save = True
            return self.notice(i, say(WAITS, name=self.partner_name(i)))
        self.valley_joined(i)

    def valley_joined(self, i):
        self.flags.pop(INVITED, None)
        self.valley_ask, self.valley_pet_next = [None, None], []
        for seen in self.seen:
            seen.pop(STROKED, None)
        for j, note in enumerate(self.notices):
            if note and note[1] == say(WAITS, name=self.partner_name(j)):
                self.unsay(j)  # nobody is waited for any more, and it would stand beside the card of the new partner
        self.join_team(i, FOX, 'befriend')
        for j in self.valley_seats():
            self.record(j, '九尾愿意跟着你们，去看看别的花。')
            if self.panel[j] and self.panel[j][0] in (DAWN, FOX):
                self.panel[j] = None
                self.changes[j] += 1
        self.want_save = True

    def valley_after_trial(self, trial, outcome):
        if trial.site.get('id') != FOX:
            return
        if outcome != 'A':
            if self.valley_phase() == 'choice':
                for i in trial.seats:
                    # The journal says the same, with the level (gym_practice.py).
                    self.notice(i, '九尾也累了，趴在绯婆婆脚边喘气。村子东边的草地上正好练，练好了再来。'
                                if gym_practice.missing(self, i, FOX) else '九尾也累了，趴在绯婆婆脚边喘气。歇一口气，再来。')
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
        for i in self.valley_seats():
            if self.valley_asked[i]:
                if not self.panel[i] or self.panel[i][1] != self.valley_asked[i]:
                    self.valley_answered(i)
            elif STROKED in self.seen[i] and self.valley_ask[i] is None:
                self.valley_stroke_again(i)
        if any(self.attends(i, DAWN) and waits_for(self, i) for i in (0, 1)):
            self.valley_calm = self.now+CALM
        if self.now < self.valley_calm:
            self.calm = self.now  # the news of somebody's partner waits (activities/bond.py)
        first = self.flags.get(INVITED)
        if first in ('0', '1') and (not self.valley_with_it(1-int(first)) or self.now-self.valley_invite_at > STAYS):
            self.valley_joined(int(first))
        if (self.flags.get(FOX) == LEAVE and REST not in self.flags and not here
            and self.valley_days() > 0):
            self.flags[REST] = '1'
            self.valley_fox = Walker(FOX_GRAVE)
            self.valley_record(REST)
        if not here:
            self.valley_settled = False
            return
        phase = self.valley_phase()
        for i in here:
            if inside(self.players[i]['pos'], 2):
                # only talks in the village: aggressive wild partners do not follow inside
                self.grace[i] = max(self.grace[i], self.now+1)
        if phase in ('live', 'odd', 'choice'):
            for i in here:
                if (ENTER not in self.seen[i] and self.valley_free(i) and not self.rest[i]
                    and not (self.walk_to[i] and self.walk_to[i][1][0] != 'spot')  # on the way to a seat
                    and in_street(self.players[i]['pos'])):
                    self.tell_team(i, ENTER, self.valley_free, self.valley_tell)
        if phase == 'odd' and SEEN_WELL not in self.flags and not self.egg_scene:
            for i in here:
                if (LOOK not in self.seen[i] and self.valley_free(i) and not self.rest[i] and in_street(self.players[i]['pos'])
                    and dist(self.players[i]['pos'], center(*LOOKING[1])) < 4.5*TILE):
                    self.tell_team(i, LOOK, self.valley_free, self.valley_tell)
        self.valley_stand_clear(here)
        for i in here:
            key = self.panel[i] and self.panel[i][0]
            who = self.valley_granny if key == GRANNY else self.valley_locals.get(key)
            if who and not who.waypoints or key in (ALU, GU):
                # Whoever talks with somebody stands beside them, not before their face.
                x, y = who.pos if who else center(SPOTS[key]['x'], SPOTS[key]['y'])
                self.make_way(key, VALLEY, Aside(beside=(x-14, y-34, x+14, y+8)))
        if phase == 'farewell':
            self.valley_say_goodbye(here)
        elif phase == 'fading' and self.valley_time() >= FADE_END:
            self.valley_morning(here)
        for i in here:
            self.valley_supper(i, phase)
            if self.valley_phase() == 'ruin':
                self.valley_after_telling(i)
        for i, since in enumerate(self.valley_ask):
            waited = self.now-since if since is not None else 0
            if waited > ASKS and i in here and not self.valley_free(i) and waits_for(self, i):
                continue  # they still read something: asked as soon as that is closed
            if waited < 3.5 or not (self.valley_free(i) or waited > ASKS or i not in here):
                continue
            self.valley_ask[i] = None
            if self.offline[i]:
                continue  # back again it comes to them once more, and then they are asked (valley_stroke_again)
            self.valley_answered(i)
            if i in here and self.valley_free(i) and not self.shared_story_claimed(FOX):
                self.stop(i)
                self.open_talk(i, DAWN)
                # Theirs alone: the friend has a page of their own, or has answered already, and does not read along.
                self.offered[i] = self.passed[1-i] = self.valley_asked[i] = self.panel[i][1]
                self.seen[i][STROKED] = 1  # a game loaded while this is open asks again
                self.valley_extra[i] = (self.panel[i][1], (('旁白', '它抬起头，看着你们，没有走开。'),))
        self.valley_move(self.valley_phase(), dt)
        self.tick_valley_folk(dt)

    def valley_stand_clear(self, here):
        """While a page is open nobody stands behind the roof of a house on the near side, and whoever looks at the
        ground stands where the ground can be seen."""
        from field.placing import way_to  # which imports the stories
        for i in {*here, *([1] if self.solo and here else ())}:
            page, p = self.panel[0 if self.solo else i], self.players[i]
            if not page or page[0] not in STORY or p.get('ride') or self.rest[i] or self.mate_seat or p['region'] != VALLEY:
                self.valley_clear.pop(i, None)
                continue
            if self.valley_clear.get(i, (None,))[0] == page[1] or self.paths[i]:
                continue
            walls = self.walls(i, VALLEY)
            if page[0] == LOOK:
                goal, look = LOOKING[i], center(*PLAYING[0])
            elif self.valley_behind_roof(p['pos']):
                x, y = cell(p['pos'])
                other = self.players[1-i]
                taken = [q for q in (other['pos'] if other['region'] == VALLEY else None, center(*VILLAGE['bench'])) if q]
                taken += [q for q in self.people(VALLEY)]
                goal = min(((x+dx, y+dy) for dx in range(-5, 6) for dy in range(-5, 3)
                            if clear(center(x+dx, y+dy), VALLEY, walls) and not self.valley_behind_roof(center(x+dx, y+dy))
                            and all(dist(center(x+dx, y+dy), q) >= TILE for q in taken)),
                           key=lambda q: dist(center(*q), p['pos']), default=None)
                spot = self.nearest(i, page[0]) if page[0] in SPOT_KEYS else None
                look = center(spot['x'], spot['y']) if spot else other['pos']
            else:
                goal = None
            self.valley_clear[i] = page[1], goal
            way = goal and way_to(p['pos'], center(*goal), VALLEY, walls)
            if way:
                self.turn_aside(i, way, look)

    def valley_behind_roof(self, pos):
        """Whether a house that stands hides the head and more of whoever is here (HOMES in web/maps/red_rock_valley_houses.js)."""
        x, y = pos
        return any(self.valley_house_up(n) and abs(x-center(a, b)[0]) < half+4 and b*TILE+21-high < y < b*TILE+19
                   for n, ((a, b), (half, high)) in enumerate(zip(VILLAGE['houses'], ROOFS)))

    def valley_answered(self, i):
        """The question after the stroking is over, or was closed."""
        self.valley_asked[i] = 0
        if self.seen[i].pop(STROKED, None):
            self.want_save = True

    def valley_stroke_again(self, i):
        """The game was loaded while they stroked Ninetales: it comes once more, and the question after it."""
        if self.valley_phase() != 'ruin' or self.shared_story_claimed(FOX) or self.players[i]['region'] != VALLEY:
            del self.seen[i][STROKED]
        elif i in self.valley_here():
            self.valley_ask[i] = self.now
            self.valley_stroke(i)

    def valley_after_telling(self, i):
        """Whoever was told about the farewell afterwards still has a say about Ninetales."""
        if LATE not in self.seen[i] or not self.has_read(i, FAREWELL) or self.panel[i]:
            return
        del self.seen[i][LATE]
        self.want_save = True
        if not (self.shared_story_claimed(FOX) or self.owes(i, DAWN)):  # one that is owed opens now by itself
            self.valley_tell(i, DAWN)
            if self.panel[i]:
                self.valley_extra[i] = (self.panel[i][1], DAWN_LINES[1:])

    def valley_supper(self, i, phase):
        """Whoever sits at the long table bites into a flatbread, and the dish is full again."""
        page = self.panel[i] and self.panel[i][0] == MEAL
        if page and self.valley_sat[i]:
            self.rest[i] = self.valley_sat[i]  # one stays seated over these words; other pages make one get up
            if self.solo and self.valley_sat[1]:
                self.rest[1] = self.valley_sat[1]
            return
        self.valley_sat[i] = self.rest[i]
        if self.solo:
            self.valley_sat[1] = self.rest[1]
            if self.mate_seat:
                return  # the companion is still on the way to the seat
        rest = self.rest[i]
        if not rest or rest['id'] != TABLE or self.now-rest['at'] < BITE or self.valley_meal[i] == rest['at']:
            return
        if phase not in ('live', 'odd') or MET not in self.flags or not self.valley_free(i) or self.egg_scene:
            return
        self.valley_meal[i] = rest['at']
        if phase == 'live':
            self.valley_notice_odd()
        elif self.has_read(i, MEAL):
            return
        self.tide_open(i, MEAL)

    def valley_table_laid(self):
        """Whether one can sit down there. With a guest at their heels nobody does it before the guest."""
        egg = eggs.TABLE[RED_TABLE]
        return self.valley_phase() in ('live', 'odd', 'kept') and not called(self) and not any(
            self.egg_far(egg, i) < 4*TILE and self.egg_offer(egg, i) == 'on' for i in self.valley_here())

    def valley_say_goodbye(self, here):
        """She says goodbye to everybody who is awake here, in one picture; then the village goes."""
        if not self.valley_told:
            for i in here:
                if self.panel[i] and self.panel[i][0] == FOX:
                    self.panel[i] = None  # the one left at the choice after the friend stepped forward
                    self.changes[i] += 1
            seats = self.gather_scene('valley_farewell', VALLEY, boxes(self, 'granny', 'fox'))
            if seats:
                self.valley_told = set(seats)
                self.valley_slept = {i: self.pressed_at[i] for i in self.valley_seats() if not awake(self, i)}
            for i in seats:
                if not self.valley_sleeps(i):
                    self.open_talk(i, FAREWELL)
            return
        if any(self.attends(i, FAREWELL) and waits_for(self, i) for i in self.valley_told if i in here):
            return
        self.valley_fading = self.now
        for i in self.valley_seats():
            page, slept = self.panel[i] and self.panel[i][0] == FAREWELL, self.valley_sleeps(i)
            if page:
                self.panel[i] = None
                self.changes[i] += 1
            if slept:
                self.seen[i].pop('once:'+FAREWELL, None)
            if slept or page or i not in self.valley_told and not self.has_read(i, FAREWELL):
                self.owe_talk(i, FAREWELL)  # they are told later, wherever they are now
                self.seen[i][LATE] = 1
                for row in self.unread[i]:
                    if row[0] == FAREWELL:
                        row[1] = VALLEY
        self.valley_told |= set(here)  # whoever wakes up now watches with the friend
        for i in self.valley_told:
            self.stop(i)

    def valley_sleeps(self, i):
        """Whether this trainer has put the controller down since before she began to say goodbye. The page is not
        opened for them, not even on the screen they share: nobody would read it."""
        return (self.valley_phase() in ('farewell', 'fading') and self.valley_slept.get(i) == self.pressed_at[i]
                and any(awake(self, j) for j in self.valley_told-{i}))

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
            if LATE in self.seen[i] and i in here:
                continue  # first the evening they missed, then the question (valley_after_telling)
            if i in here and i in self.valley_told and self.valley_free(i):
                self.valley_tell(i, DAWN)
            else:
                self.notice(i, '赤岩谷的太阳升起来了。')
        self.valley_told.clear()


def farewell(field, i, value):
    """The result is closed; valley_say_goodbye begins once both are ready."""
    field.refresh = 0


def near(f, i, at):
    return f.valley_close(i, at)


def at_grave(f):
    return f.valley_granny.at(GRAVE_STAND)


def valley_people(f, z):
    """Those the map draws itself (somebody.py knows the ones in the street)."""
    if z != VALLEY:
        return ()
    # While Ninetales stands beside her she is no place of her own, but she stands there all the same.
    granny = [f.valley_granny.pos] if f.valley_phase() == 'choice' and f.valley_granny.there() else []
    return [center(*PONY), *granny, *(who.pos for key, who in f.valley_locals.items() if key != f.valley_steps and not f.valley_local_in(key))]


def valley_hush(f, i):
    """The farewells are all in the village; who is up in the hills goes on."""
    p = f.players[i]
    return bool((f.valley_parting() or any(f.valley_ask)) and p['region'] == VALLEY and inside(p['pos'], 2))


def repeats(field, i, ticket):
    """Whether this is the panel with the words of the moment, which nobody says later."""
    return field.valley_again[i] == ticket


def repeat(field, i):
    field.valley_again[i] = field.panel[i][1]


def beside_the_fox(f, i):
    """At the choice, in the ruins and in its sleep: whoever asks Ninetales does not stand before it."""
    return beside(f, *(('granny', 'fox') if f.valley_phase() == 'choice' else ('fox',))) if f.valley_fox.there() else None


EPISODE = Episode(
    'valley', ValleyStory,
    register=register,
    places=frozenset(SPOT_KEYS),
    talks=frozenset(STORY),
    once={
        ENTER: Once(still=lambda f, i: f.valley_phase() in ('live', 'odd', 'choice'), near=lambda f, i: inside(f.players[i]['pos'], 4),
                    cast=lambda f, i: [person(*MOUTH), person(23, 34)]),
        MEAL: Once(still=lambda f, i: f.valley_phase() in ('live', 'odd'), near=lambda f, i: inside(f.players[i]['pos'], 1)),
        **{key: Once(first=repeats, still=lambda f, i: f.valley_phase() in ('live', 'odd'), ready=repeat)
           for key in (GRANNY, *SAME, *DOORS)},
        GUEST: Once(still=lambda f, i: f.valley_phase() in ('live', 'odd', 'choice', 'kept')),
        LOOK: Once(still=lambda f, i: f.valley_phase() == 'odd', near=lambda f, i: near(f, i, LOOKING[0]),
                   cast=lambda f, i: [person(*at) for at in PLAYING]),
        GRAVE_TALK: Once(still=lambda f, i: f.valley_phase() in ('odd', 'choice'), near=lambda f, i: near(f, i, GRAVE_STAND),
                         cast=lambda f, i: [person(*VILLAGE['grave']), *(boxes(f, 'granny', 'fox') if at_grave(f) else ())],
                         aside=lambda f, i: beside(f, 'granny', VILLAGE['grave'], clear=('fox',)) if at_grave(f) else None),
        MEMORY: Once(still=lambda f, i: f.valley_phase() == 'choice', near=lambda f, i: near(f, i, FOX_MOUTH),
                     cast=lambda f, i: boxes(f, 'granny', 'fox'), aside=lambda f, i: beside(f, 'granny', 'fox')),
        # Told once more after it has happened, but never over the houses that go out.
        FAREWELL: Once(still=lambda f, i: f.valley_phase() in ('farewell', 'fading', 'ruin'), near=lambda f, i: not (f.valley_fading or f.valley_sleeps(i)),
                       cast=lambda f, i: boxes(f, 'granny', 'fox') if f.valley_phase() == 'farewell' else None,
                       aside=lambda f, i: beside(f, 'granny', 'fox', ways=(LAST_WAY,)) if f.valley_phase() == 'farewell' else None),
        DAWN: Once(first=lambda f, i, ticket: (f.valley_extra.get(i) or [None])[0] != ticket,
                   still=lambda f, i: f.valley_phase() == 'ruin' and not f.shared_story_claimed(FOX), near=lambda f, i: LATE not in f.seen[i],
                   # It sits down right beside one of them: only the partners keep off its face. While it still walks up
                   # nobody steps aside for it, or it would have to follow them.
                   aside=lambda f, i: Aside(clear=(creature(*cell(f.valley_fox.pos), 26, 46),)) if f.valley_fox.there() else None),
        STAY: Once(still=lambda f, i: f.valley_phase() == 'kept', near=lambda f, i: near(f, i, FOX_MOUTH),
                   aside=lambda f, i: beside(f, 'granny', 'fox') if f.valley_granny.there() else None),
        SEND: Once(still=lambda f, i: f.valley_phase() == 'kept'),
        FOX: Once(first=lambda f, i, ticket: VISITED in f.tells_long(ticket), still=lambda f, i: f.valley_phase() == 'rest', aside=beside_the_fox),
    },
    told={VISITED: lambda f, i: VISITED in f.flags, WHOSE_GRAVE: lambda f, i: SEEN_GRAVE in f.flags, SHADOWS: lambda f, i: ODD in f.flags},
    visible=lambda f, key: f.valley_visible(key),
    way_on=lambda f, i, z: f.valley_way_on(i, z),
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
    playing=lambda f: (f.valley_parting() or any(f.valley_ask) and f.valley_here()) and (VALLEY,),
    hush=valley_hush,
    people=valley_people,
    eggs=EGGS,
    # Whoever makes Ninetales stop has not won anything to cheer about.
    soft=lambda f, i: f.players[i]['region'] == VALLEY and f.valley_soft(i),
    view=lambda f, i, z: f.valley_view(i),
    decorate=lambda f, i, spots: f.valley_decorate(i, spots),
    # Winning is not the end: the farewell still has to be seen, and the road waits for it too.
    goals_over={FOX: lambda f, i: f.valley_phase() in ('ruin', 'rest', 'kept')},
    goal=lambda f, i, home: f.valley_goal(home),
    goal_location=lambda f, i, key: gym_practice.before_the_fox(f, i, key) or f.valley_goal_location(key),
    # Turn the two old choices, or a Ninetales already caught, into the matching stage.
    settle=lambda f, save: f.load_valley(),
    cards=CARDS)
