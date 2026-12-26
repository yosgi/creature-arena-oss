"""Suzuno's reins: after the Wind gym is won, she waits outside with her Rapidash and teaches the
first ride.
One round has three parts: past the low fence to the west flag, turn to the south flag, and gallop
back to stop in front of her, where it rears. Then she gives the reins.
Each trainer rides the course on a horse of their own and has their own record (seen['reins']):
whoever stands beside when the friend sets off gets the second horse and rides along, and otherwise
does it later. She is either here or in her gym, never in both: when somebody steps onto the stage of
the gym she runs over there, and back again afterwards (tick_suzuno). Anyone who won the gym earlier meets her on the ranch too. Getting off halfway is
fine; just talk to her again. Afterwards the horse stays and can be ridden around the ranch by two.
The reins block nothing: a Rapidash of one's own can be ridden without them, and the story goes
on.
"""
import math
from functools import lru_cache

from stories.episode import Episode, Once
from stories.ranch_lines import rains
from stories.ranch_stage import perform, trail, trail_time
from world.places import SPOTS
from world.regions import Z, center

RANCH = Z('ranch')
TEACHER, STEED = 'farm_reins', 'farm_steed'
FORM = 'rapidash'
FLAGS = [(12, 34), (23, 41)]  # first and second flag
HOME = (23, 32)  # where the horse stands
# A flag counts from three cells away: whoever gallops past it has passed it.
FLAG_NEAR, BACK_NEAR = 72, 74
# The stone wall between the horse and the first flag, from the edge of its cells, and where to cross it: at
# the low rail on the way out, through the gap on the way to the second flag. For the arrow at the rider.
WALL_X, OVER, ROUND = 20*24, (18, 34), (20, 40)
GYM, DOOR = Z('room.wind_gym'), (23, 11)
WALK = 150  # pixels per second on her way between the yard and the gym
LESSON = 90  # seconds a visitor of the gym waits at most for the end of a lesson
WARN = 15  # so long before that the rider is told
TURN = 20  # seconds she stays in the yard for whoever waited there, before the gym can call again
STAY = 8  # seconds without a word or a battle in the gym, then she goes back to who waits in the yard
PATIENCE = 60  # seconds an open talk in the gym keeps her while somebody waits
FIGHTS = ('wind', 'wind_rematch')
TALKS = (*FIGHTS, 'wind_after')

STORY = {TEACHER, STEED}
# What seen['reins'] says of the trainer who was second: there is only one set of her grandfather's.
SECOND = 'second'


def register(places):
    places.spot(TEACHER, RANCH, 26, 32, '铃野', 'story')
    places.spot(STEED, RANCH, *HOME, '铃野的烈焰马', 'story', FORM)


def public():
    """For the client: where the flags are."""
    return dict(z=RANCH, flags=[center(*f) for f in FLAGS],
                home=center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y']),
                wall=WALL_X, over=center(*OVER), round=center(*ROUND))


@lru_cache(None)
def way_in():
    return trail((SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y']), DOOR)


class Reins:
    def init_reins(self):
        # Where Suzuno is, since when, and her way from one to the other: {'to': ..., 'end': time}.
        # After loading she is in the yard; whoever is in the gym then calls her at once.
        self.suzuno, self.suzuno_since, self.suzuno_way = 'yard', 0, None
        self.suzuno_at, self.suzuno_asks = set(), set()  # who stands at her stage; who waits for her
        self.suzuno_called_at = None
        self.suzuno_turn = False  # back from the gym, the yard comes first for a moment
        self.suzuno_quiet = 0  # the last time somebody in the gym had to do with her
        self.suzuno_told = set()  # (seat, kind): each is said once in a call
        self.suzuno_spoke = [-9, -9]
        # whether it reared during this round; Suzuno mentions it
        self.reins_reared = [False, False]
        # just received the reins, and she has not gone back into the gym yet
        self.reins_stay = [False, False]

    # ---- In the yard or in the gym ----
    def suzuno_teaches(self):
        """Whether she has a reason to be in the yard."""
        return any(self.reins_won(i) and ('reins' not in self.seen[i] or self.reins_stay[i])
                   for i in ([0] if self.solo else [0, 1]) if not self.offline[i])

    def suzuno_inside(self):
        return not self.suzuno_teaches() or self.suzuno == 'gym' and not self.suzuno_way

    def suzuno_fights(self):
        """A battle with her goes on, also while the challenger is offline."""
        return any((getattr(fight, 'site', None) or {}).get('id') in FIGHTS for fight in self.fights)

    def suzuno_called(self):
        """Somebody asked for her at the stage, fights her, or still has to hear about the wind."""
        from stories.home_gyms import wind_owed
        return bool(self.suzuno_fights() or self.suzuno_asks
                    or any(wind_owed(self, i) and self.bond_free(i) for i in self.reins_seats(GYM)))

    def suzuno_engaged(self):
        """Somebody in the gym has to do with her at this moment, beside a battle."""
        room = self.gym_rooms.get(GYM)
        return (self.suzuno_called() or room and room.stage['state'] in ('enter', 'won', 'lost')
                or any(self.panel[i] and self.panel[i][0] in TALKS
                       or self.gym_after[i] and self.gym_after[i][0] == 'wind'
                       for i in self.reins_seats(GYM)))

    def suzuno_teaching(self):
        """Somebody rides the course just now, or is talking with her."""
        return any((self.players[i].get('ride') or {}).get('lent') in (1, 2, 3)
                   or self.reads(i, TEACHER) for i in self.reins_seats())

    def suzuno_once(self, i, kind, text):
        if (i, kind) not in self.suzuno_told:
            self.suzuno_told.add((i, kind))
            self.notice(i, text)

    def suzuno_awaited(self, i, asked=True):
        """Tells a visitor of the gym where she is: once, and again to whoever asks for her."""
        kind, text = (('way', '铃野正从马场往这儿跑，马上就到。') if self.suzuno_way else
                      ('lesson', '铃野正在马场教人骑马，跑完这一圈就过来，最多等一分半。') if self.suzuno_teaching() else
                      ('turn', '铃野刚回马场，跟那边说完话就过来。'))
        if asked:
            self.suzuno_asks.add(i)
            if self.now-self.suzuno_spoke[i] < 2:
                return
            self.suzuno_spoke[i] = self.now
            self.suzuno_told.discard((i, kind))
        self.suzuno_once(i, kind, text)

    def suzuno_goes(self, to):
        """Across the yard if somebody can see it, else at once."""
        for i in self.reins_seats(RANCH if to == 'gym' else GYM):
            if self.panel[i] and self.panel[i][0] in ((TEACHER,) if to == 'gym' else TALKS):
                self.panel[i] = None
        if not self.reins_seats():
            return self.suzuno_arrives(to)
        path = way_in() if to == 'gym' else way_in()[::-1]
        self.suzuno_way = dict(to=to, end=self.now+trail_time(path, WALK)+.6)
        perform(self, 'suzuno', path=path, wait=.6, speed=WALK)
        if to == 'gym':
            for i in self.reins_seats():
                if self.reins_won(i):
                    self.notice(i, '有人在道馆的擂台边找铃野，她先跑过去了。')

    def suzuno_arrives(self, to):
        self.suzuno, self.suzuno_way = to, None
        self.suzuno_since = self.suzuno_quiet = self.now
        self.suzuno_turn = to == 'yard'
        self.suzuno_called_at = None
        self.suzuno_told.clear()

    def suzuno_steps(self):
        """Whoever steps up to her stage asks for her: once, not for as long as they stand there."""
        room, seats = self.gym_rooms.get(GYM), self.reins_seats(GYM)
        at = {i for i in seats if room and room.open and room.reaches(i)}
        self.suzuno_asks = self.suzuno_asks & set(seats) | at-self.suzuno_at
        self.suzuno_at = at

    def tick_suzuno(self):
        """Yard and gym take turns: whoever came first finishes one thing with her, then she goes to
        the other."""
        self.suzuno_steps()
        room = self.gym_rooms.get(GYM)
        if (room and room.stage['state'] != 'away' and not self.reins_seats(GYM)
                and not self.suzuno_fights()):
            room.act_out('away', '')  # nobody is there to see her: whoever comes back meets her anew
        if not self.suzuno_teaches():
            # At home, she comes on stage by herself (Room.tick).
            stage = room and room.seats() and room.stage['state'] != 'away'
            self.suzuno_arrives('gym' if stage or self.suzuno_called() else 'yard')
            self.suzuno_turn = False
            self.suzuno_asks.clear()
        elif self.suzuno_way:
            if self.now >= self.suzuno_way['end']:
                self.suzuno_arrives(self.suzuno_way['to'])
        elif self.suzuno == 'yard':
            self.suzuno_in_yard()
        else:
            self.suzuno_in_gym(room)
        if self.suzuno_called() and not self.suzuno_inside():
            for i in self.reins_seats(GYM):
                self.suzuno_awaited(i, asked=False)

    def suzuno_in_yard(self):
        if self.suzuno_fights():
            return self.suzuno_arrives('gym')
        teaching = self.suzuno_teaching()
        if self.suzuno_turn and (self.now-self.suzuno_since > TURN and not teaching
                                 or not any(self.reins_learns(i) for i in self.reins_seats())):
            self.suzuno_turn = False
        if not self.suzuno_called():
            self.suzuno_called_at = None
            return
        if self.suzuno_called_at is None:
            self.suzuno_called_at = self.now
        waited = self.now-self.suzuno_called_at
        if teaching and waited > LESSON-WARN:
            for i in self.reins_seats():
                if self.reins_learns(i):
                    self.suzuno_once(i, 'soon', '道馆里有人在等铃野。再过一会儿，她就得先过去一趟。')
        if waited > LESSON or not teaching and not self.suzuno_turn:
            self.suzuno_goes('gym')

    def suzuno_in_gym(self, room):
        seats = self.reins_seats(GYM)
        if self.suzuno_fights():
            self.suzuno_since = self.suzuno_quiet = self.now
        elif self.suzuno_engaged():
            self.suzuno_quiet = self.now
        self.suzuno_asks.clear()  # she is here
        waits = any(self.reins_learns(i) for i in self.reins_seats())
        if self.suzuno_fights() or seats and not (
                waits and (self.now-self.suzuno_quiet > STAY or self.now-self.suzuno_since > PATIENCE)):
            return
        if room:
            room.act_out('away', '')  # whoever comes back to the stage meets her anew
        for i in seats:
            self.notice(i, '马场那边有人在等，铃野先回去了。想找她，再到擂台边喊一声。')
        self.suzuno_goes('yard')

    def reins_home(self):
        return center(*HOME)

    def reins_won(self, i):
        return self.seen[i].get('wind') == '胜利'

    def reins_learns(self, i):
        """Whether this trainer still has to ride the course, on a horse of their own."""
        return self.reins_won(i) and 'reins' not in self.seen[i]

    def reins_seats(self, z=RANCH):
        return [i for i in ([0] if self.solo else [0, 1]) if self.players[i]['region'] == z
                and not self.offline[i]]

    def reins_visible(self, key):
        # While someone rides it, or it walks back by itself, do not draw a second one at its
        # place.
        out = any((p.get('ride') or {}).get('lent') or (p.get('moor') or {}).get('lent')
                  for p in self.players)
        return self.suzuno == 'yard' and not self.suzuno_way if key == TEACHER else not out

    def reins_seat_visible(self, i, key):
        """Suzuno only waits for those who beat her, until she has handed over the reins."""
        i = 0 if self.solo else i
        gone = 'reins' in self.seen[i] and not self.reins_stay[i]
        return self.reins_won(i) and not (key == TEACHER and gone)

    def reins_point(self, point):
        if point['id'] == TEACHER:
            point.update(trainer=9, outfit=None, verb='对话')
            point['rain'] = rains(self)
            if any(self.reins_won(i) and 'reins' not in self.seen[i] for i in self.reins_seats()):
                point['call'] = True
        else:
            point['verb'] = '看看它'
        return point

    def reins_panel(self, i, key, ticket):
        got = 'reins' in self.seen[i]
        # A second horse is there for those who still learn; afterwards two share one.
        busy = got and self.reins_out()
        ride = [['ride', '骑上去']]
        buttons = [] if busy else ride+[['later', '先不了']]
        own = any(m.get('form') == FORM and not m.get('released') for m in self.books[i])
        if key == STEED:
            rows = (('旁白', '烈焰马把鼻子凑过来闻了闻，鬃毛上的火暖烘烘的，一点也不烫。'),
                    ('旁白', '它认得你，侧过身子站好了。' if got else
                     '它看看你，又看看铃野，前蹄刨了刨地。' if self.reins_visible(TEACHER) else
                     '它看看你，又朝道馆那边望了望，前蹄刨了刨地。'))
            if not got:
                buttons = []
        elif self.reins_stay[i] and got:
            second = self.seen[i]['reins'] == SECOND
            if not self.reins_reared[i]:
                stop = '停得真稳。它肯让你坐到现在，就是认你了。'
            elif second and self.reins_reared[1-i]:
                stop = '哈！它也扬蹄子了！你们俩是商量好的吧？'
            else:
                stop = '哈！停下来那一下，它连蹄子都扬起来了。它可不是跟谁都这样。'
            rows = (('铃野', stop),
                    ('铃野', '这副缰绳是我自己打的，头一副敢送人。结打得比爷爷那副丑，可一样结实。给你！' if second else
                     '这副缰绳给你。绳子上的结是我爷爷打的，我学骑马那年，握的就是它。'),
                    ('铃野', '你那匹烈焰马，多陪它走走，它自己会蹲下来等你。' if own else '风车草原上有小火马。等它跟着你长大了，就给它套上。'),
                    ('铃野', '到时候回来，跟我赛一圈！'))
            buttons = []
        elif busy:
            rows, buttons = (('铃野', '看旗子！跑起来就别怕，它比你稳。'),), []
        elif 'reins_heard' in self.seen[i] and self.reins_pupil(i) is None:
            rows = (('铃野', '再来一圈？还是那两面旗子，回到我跟前一松手。'),)
            buttons = [['ride', '骑上去'], ['later', '等一下再来']]
        elif self.reins_out():
            rows = (('铃野', '你那位好友已经跑出去啦！别急，我还有一匹。'),
                    ('旁白', '她吹了声口哨。另一匹烈焰马从草坡那头跑过来，绕着你转了半圈。'),
                    ('铃野', '两面旗子，跑一圈回来，到我跟前一松手。追上去！'))
            buttons = [['ride', '骑上去追'], ['later', '等一下再来']]
        else:
            rows = (('铃野', '赢了我，就想这么走啦？来，它从刚才起就一直盯着你。'),
                    ('旁白', '烈焰马甩了甩头，鬃毛上的火忽地亮了一下。'),
                    ('铃野', '往哪边推，它就往哪边跑，越跑火越旺。前面那道矮栅栏别绕，冲过去，它会跳。'),
                    ('铃野', '两面旗子，跑一圈回来，到我跟前一松手。去吧！'))
            buttons = [['ride', '骑上去试试'], ['later', '等一下再来']]
            if self.reins_pupil(i) is not None:
                rows = rows[:-1]+(('旁白', '她吹了声口哨。另一匹烈焰马从草坡那头跑了过来。'),
                                  ('铃野', '两个人，两匹马，谁也别光看着。两面旗子，跑一圈回来，到我跟前一松手。去吧！'))
                buttons[0][1] = '一人一匹，出发'
        return self.story_panel(dict(ticket=ticket, id=key, title=SPOTS[key]['name'],
                                     text=self.tide_lines(rows), buttons=buttons,
                                     form=SPOTS[key]['form'], level=0))

    def reins_out(self):
        """Whether somebody is riding a borrowed horse now."""
        return any((p.get('ride') or {}).get('lent') for p in self.players)

    def reins_pupil(self, i):
        """The friend who still has to learn it too and stands near enough to set off along with
        i, or None.
        """
        j = self.company(i)
        if (j is None or not self.reins_learns(j) or self.players[j].get('ride')
            or math.dist(self.players[j]['pos'], self.players[i]['pos']) > 170):
            return None
        # Reading along with her talk is what comes before setting off, not something else to do.
        talk = self.panel[j]
        if talk and talk[0] not in STORY:
            return None
        self.panel[j] = None
        busy = self.mount_busy(j) or self.held(j)
        self.panel[j] = talk
        return None if busy else j

    def reins_resolve(self, i, key, cmd):
        if (cmd != 'ride' or not self.reins_won(i) or self.mount_busy(i)
            or self.players[i].get('ride') or self.players[i]['region'] != RANCH
            or 'reins' in self.seen[i] and self.reins_out()):
            return
        if math.dist(self.players[i]['pos'],
                     center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y'])) > 170:
            return
        free = 'reins' in self.seen[i]
        second = None if free else self.reins_pupil(i)
        home = self.reins_home()
        self.steed_mount(i, FORM, None, None,
                         self.steed_beside(i, home, far=40) if self.reins_out() else home,
                         4 if free else 1)
        if free:
            return
        self.seen[i]['reins_heard'] = 1
        self.notice(i, '朝西边的旗子跑！')
        if second is not None:
            self.hush(second)
            self.seen[second]['reins_heard'] = 1
            self.steed_mount(second, FORM, None, None, self.steed_beside(second, home, far=40), 1)
            self.notice(second, '朝西边的旗子跑！')

    def reins_course(self, i):
        """Whether this trainer rides the course now: only the horse and the flags count."""
        return (self.players[i].get('ride') or {}).get('lent') in (1, 2, 3)

    def reins_broke_off(self, i):
        """Says it once when a round ended before its end, as soon as there is time to read it."""
        out = self.seen[i].get('reins_out')  # kept with the save: a round also ends when the game is closed
        if 'reins' in self.seen[i]:
            self.seen[i].pop('reins_out', None)
        elif self.reins_course(i):
            if not out:
                self.seen[i]['reins_out'] = 1
                self.want_save = True
        elif out and not self.mount_busy(i) and not self.offline[i]:
            del self.seen[i]['reins_out']
            self.want_save = True
            self.notice(i, '这一圈没跑完，烈焰马自己回去了。想再跑，去找铃野。')

    def reins_tick(self, i, r):
        """On the borrowed horse: each flag leads to the next one, and stopping in front of Suzuno
        completes the lesson.
        """
        step = r.get('lent')
        if step not in (1, 2, 3):
            return
        if step < 3:
            if math.dist(r['at'], center(*FLAGS[step-1])) < FLAG_NEAR:
                r['lent'] = step+1
                self.notice(i, '跳得漂亮！再去南边那面旗子。' if step == 1 and r.get('jumps') else '好，再去南边那面旗子。'
                            if step == 1 else '往回跑！到铃野跟前一松手，让它自己停。')
            return
        if (math.dist(r['at'], center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y'])) < BACK_NEAR
            and r['v'] < 12 and self.now-self.steed_reared[i] > .7
            and not self.steed_park(i, r, self.walls(i, RANCH))):
            if not self.reins_visible(TEACHER):
                self.suzuno_once(i, 'back', '铃野还在道馆那边，在这儿等一等，她忙完就回来。')
                return
            self.reins_give(i, r.get('rear', 0) > 0)

    def reins_give(self, i, reared=False):
        if 'reins' in self.seen[i]:
            return
        second = not self.solo and 'reins' in self.seen[1-i]
        self.seen[i]['reins'] = SECOND if second else '收到了'
        self.reins_stay[i] = True
        self.reins_reared[i] = reared
        self.record(i, '铃野教我骑了第一圈，把她自己打的第一副缰绳送给了我。' if second else
                    '铃野教我骑了第一圈，把她爷爷打的缰绳送给了我。')
        self.keep(i, 'reins', '铃野的缰绳', '绳结有点歪，拉起来却很结实。是她自己打的头一副。' if second else
                  '绳结打得很紧，握的地方磨得发亮。她说第一次骑马，握的就是这一副。')
        # Opening the panel makes it let the rider down (steeds.tick_steed).
        self.tide_open(i, TEACHER)
        self.want_save = True

    def tick_reins(self):
        self.tick_suzuno()
        for i in ([0] if self.solo else [0, 1]):
            here = self.players[i]['region'] == RANCH
            self.reins_broke_off(i)
            if not here:
                self.reins_stay[i] = False
            elif (self.reins_won(i) and 'reins' not in self.seen[i]
                  and 'reins_call' not in self.seen[i] and not self.mount_busy(i)
                  and self.reins_visible(TEACHER)):
                self.seen[i]['reins_call'] = '看见了'
                self.notice(i, '铃野牵着一匹烈焰马，在道馆南边的马场等你。')
                self.record(i, '铃野牵着烈焰马在道馆南边的马场等，好像想教我骑。')
                self.want_save = True

    def reins_view(self, i):
        i = 0 if self.solo else i
        got = self.seen[i].get('reins')
        return dict(reins='own' if got == SECOND else got is not None, reinsCall=self.reins_won(i)
                    and 'reins' not in self.seen[i])


def stay(field, i):
    """She waits until the thanks are read, also after loading."""
    field.reins_stay[i] = True


EPISODE = Episode(
    'reins', Reins,
    register=register,
    places=frozenset(STORY),
    talks=frozenset(STORY),
    once={
        TEACHER: Once(both=False, first=lambda f, i, ticket: 'reins' in f.seen[i] and f.reins_stay[i], ready=stay),
    },
    visible=lambda f, key: f.reins_visible(key),
    visible_to=lambda f, i, key: f.reins_seat_visible(i, key),
    point=lambda f, point: f.reins_point(point),
    panel=lambda f, i, key, ticket: f.reins_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.reins_resolve(i, key, cmd),
    # activities/mounts.py calls tick_reins, between the riders and the mounts.
    start=lambda f: f.init_reins())
