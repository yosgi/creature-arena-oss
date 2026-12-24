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

from stories.episode import Episode
from stories.ranch_stage import perform, trail, trail_time
from world.places import SPOTS
from world.regions import Z, center

RANCH = Z('ranch')
TEACHER, STEED = 'farm_reins', 'farm_steed'
FORM = 'rapidash'
FLAGS = [(12, 34), (23, 41)]  # first and second flag
HOME = (23, 32)  # where the horse stands
FLAG_NEAR, BACK_NEAR = 46, 74
GYM, DOOR = Z('room.wind_gym'), (23, 11)
WALK = 150  # pixels per second on her way between the yard and the gym
LESSON = 90  # seconds a visitor of the gym waits at most for the end of a lesson

STORY = {TEACHER, STEED}


def register(places):
    places.spot(TEACHER, RANCH, 26, 32, '铃野', 'story')
    places.spot(STEED, RANCH, *HOME, '铃野的烈焰马', 'story', FORM)


def public():
    """For the client: where the flags are."""
    return dict(z=RANCH, flags=[center(*f) for f in FLAGS],
                home=center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y']))


@lru_cache(None)
def way_in():
    return trail((SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y']), DOOR)


class Reins:
    def init_reins(self):
        # Where Suzuno is, and her way from one to the other: {'to': ..., 'end': time}. After loading
        # she is in the yard; whoever is in the gym then calls her at once.
        self.suzuno, self.suzuno_way = 'yard', None
        self.suzuno_called_at = None
        self.suzuno_told = [-99, -99]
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

    def suzuno_called(self):
        """Somebody in the gym is with her, waits on the stage, or still has to hear about the wind."""
        from stories.home_gyms import wind_owed
        room = self.gym_rooms.get(GYM)
        seats = room.seats() if room else ()
        return bool(seats) and (room.stage['state'] != 'away' or room.open and room.visited()
                                or any(wind_owed(self, i) for i in seats))

    def suzuno_teaching(self):
        """Somebody rides the course just now, or is talking with her."""
        return any((self.players[i].get('ride') or {}).get('lent') in (1, 2, 3)
                   or self.panel[i] and self.panel[i][0] == TEACHER for i in self.reins_seats())

    def suzuno_awaited(self, i):
        if self.now-self.suzuno_told[i] > 6:
            self.suzuno_told[i] = self.now
            self.notice(i, '铃野正在马场教人骑马，跑完这一圈就过来。' if not self.suzuno_way and self.suzuno_teaching()
                        else '铃野正从马场往这儿跑，马上就到。')

    def suzuno_goes(self, to):
        """Across the yard if somebody can see it, else at once."""
        for i in self.reins_seats():
            if to == 'gym' and self.panel[i] and self.panel[i][0] == TEACHER:
                self.panel[i] = None
        if not self.reins_seats():
            self.suzuno = to
            return
        path = way_in() if to == 'gym' else way_in()[::-1]
        self.suzuno_way = dict(to=to, end=self.now+trail_time(path, WALK)+.6)
        perform(self, 'suzuno', path=path, wait=.6, speed=WALK)
        if to == 'gym':
            for i in self.reins_seats():
                if self.reins_won(i):
                    self.notice(i, '有人上了道馆的擂台，铃野先跑过去了。')

    def tick_suzuno(self):
        called, way = self.suzuno_called(), self.suzuno_way
        if not self.suzuno_teaches():
            self.suzuno, self.suzuno_way = 'gym' if called else 'yard', None
        elif way:
            if self.now >= way['end']:
                self.suzuno, self.suzuno_way = way['to'], None
        elif called and self.suzuno == 'yard':
            if self.suzuno_called_at is None:
                self.suzuno_called_at = self.now
            if not self.suzuno_teaching() or self.now-self.suzuno_called_at > LESSON:
                self.suzuno_goes('gym')
        elif not called and self.suzuno == 'gym':
            room = self.gym_rooms.get(GYM)
            if room:
                room.act_out('away', '')  # somebody who dropped out in there meets her anew
            self.suzuno_goes('yard')
        if not called:
            self.suzuno_called_at = None
        elif not self.suzuno_inside():
            for i in self.reins_seats(GYM):
                self.suzuno_awaited(i)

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
            point.update(trainer=9, outfit=None)
            if any(self.reins_won(i) and 'reins' not in self.seen[i] for i in self.reins_seats()):
                point['call'] = True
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
            rows = (('铃野', '哈！停下来那一下，它连蹄子都扬起来了。它可不是跟谁都这样。' if self.reins_reared[i]
                     else '停得真稳。它肯让你坐到现在，就是认你了。'), ('铃野', '这副缰绳给你。绳子上的结是我爷爷打的，我学骑马那年，握的就是它。'),
                    ('铃野', '你那匹烈焰马，多陪它走走，它自己会蹲下来等你。' if own else '风车草原上有小火马。等它跟着你长大了，就给它套上。'),
                    ('铃野', '到时候回来，跟我赛一圈！'))
            buttons = []
        elif busy:
            rows, buttons = (('铃野', '看旗子！跑起来就别怕，它比你稳。'),), []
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
        if (j is None or not self.reins_learns(j)
            or self.players[j].get('ride') or self.fights[j] or self.results[j]
            or self.life.lines[j] or self.players[j]['region'] != RANCH
            or math.dist(self.players[j]['pos'], self.players[i]['pos']) > 170):
            return None
        return j if self.panel[j] is None or self.panel[j][0] in STORY else None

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
        self.notice(i, '朝西边的旗子跑！')
        if second is not None and not self.mount_busy(second):
            self.panel[second] = None
            self.steed_mount(second, FORM, None, None, self.steed_beside(second, home, far=40), 1)
            self.notice(second, '朝西边的旗子跑！')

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
            and r['v'] < 12 and self.now-self.steed_reared[i] > .7):
            if not self.reins_visible(TEACHER):
                if self.now-self.suzuno_told[i] > 8:
                    self.suzuno_told[i] = self.now
                    self.notice(i, '铃野还在道馆那边。等她回来，再到她跟前停一次。')
                return
            self.reins_give(i, r.get('rear', 0) > 0)

    def reins_give(self, i, reared=False):
        if 'reins' in self.seen[i]:
            return
        self.seen[i]['reins'] = '收到了'
        self.reins_stay[i] = True
        self.reins_reared[i] = reared
        self.record(i, '铃野教我骑了第一圈，把她爷爷打的缰绳送给了我。')
        self.keep(i, 'reins', '铃野的缰绳', '绳结打得很紧，握的地方磨得发亮。她说第一次骑马，握的就是这一副。')
        # Opening the panel makes it let the rider down (steeds.tick_steed).
        self.tide_open(i, TEACHER)
        self.want_save = True

    def tick_reins(self):
        self.tick_suzuno()
        for i in ([0] if self.solo else [0, 1]):
            here = self.players[i]['region'] == RANCH
            if not here:
                self.reins_stay[i] = False
            elif (self.reins_won(i) and 'reins' not in self.seen[i]
                  and 'reins_call' not in self.seen[i] and not self.mount_busy(i)
                  and self.reins_visible(TEACHER)):
                self.seen[i]['reins_call'] = '看见了'
                self.notice(i, '铃野牵着一匹烈焰马，正在山坡下的马场朝你招手。')
                self.record(i, '铃野牵着烈焰马在山坡下的马场等，好像想教我骑。')
                self.want_save = True

    def reins_view(self, i):
        i = 0 if self.solo else i
        return dict(reins='reins' in self.seen[i], reinsCall=self.reins_won(i)
                    and 'reins' not in self.seen[i])


EPISODE = Episode(
    'reins', Reins,
    register=register,
    places=frozenset(STORY),
    talks=frozenset(STORY),
    visible=lambda f, key: f.reins_visible(key),
    visible_to=lambda f, i, key: f.reins_seat_visible(i, key),
    point=lambda f, point: f.reins_point(point),
    panel=lambda f, i, key, ticket: f.reins_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.reins_resolve(i, key, cmd),
    # activities/mounts.py calls tick_reins, between the riders and the mounts.
    start=lambda f: f.init_reins())
