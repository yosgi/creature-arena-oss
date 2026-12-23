"""Suzuno's reins: after the Wind gym is won, she waits outside with her Rapidash and teaches the
first ride.
One round has three parts: past the low fence to the west flag, turn to the south flag, and gallop
back to stop in front of her, where it rears. Then she gives the reins.
Each trainer has their own record (seen['reins']), and anyone who won the gym earlier meets her on
the ranch too. Two can share one horse and both learn it. Getting off halfway is fine; just talk
to her again. Afterwards the horse stays and can be ridden around the ranch.
The reins block nothing: a Rapidash of one's own can be ridden without them, and the story goes
on.
"""
import math

from stories.episode import Episode
from world.places import SPOTS
from world.regions import Z, center

RANCH = Z('ranch')
TEACHER, STEED = 'farm_reins', 'farm_steed'
FORM = 'rapidash'
FLAGS = [(12, 34), (23, 41)]  # first and second flag
HOME = (23, 32)  # where the horse stands
FLAG_NEAR, BACK_NEAR = 46, 74

STORY = {TEACHER, STEED}


def register(places):
    places.spot(TEACHER, RANCH, 26, 32, '铃野', 'story')
    places.spot(STEED, RANCH, *HOME, '铃野的烈焰马', 'story', FORM)


def public():
    """For the client: where the flags are."""
    return dict(z=RANCH, flags=[center(*f) for f in FLAGS],
                home=center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y']))


class Reins:
    def init_reins(self):
        # whether it reared during this round; Suzuno mentions it
        self.reins_reared = [False, False]
        # just received the reins, and she has not gone back into the gym yet
        self.reins_stay = [False, False]

    def reins_home(self):
        return center(*HOME)

    def reins_won(self, i):
        return self.seen[i].get('wind') == '胜利'

    def reins_seats(self, z=RANCH):
        return [i for i in ([0] if self.solo else [0, 1]) if self.players[i]['region'] == z
                and not self.offline[i]]

    def reins_visible(self, key):
        # While someone rides it, or it walks back by itself, do not draw a second one at its
        # place.
        out = any((p.get('ride') or {}).get('lent') or (p.get('moor') or {}).get('lent')
                  for p in self.players)
        return key == TEACHER or not out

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
        busy = any((p.get('ride') or {}).get('lent') for p in self.players)
        ride = [['ride', '骑上去']]
        buttons = [] if busy else ride+[['later', '先不了']]
        own = any(m.get('form') == FORM and not m.get('released') for m in self.books[i])
        if key == STEED:
            rows = (('旁白', '烈焰马把鼻子凑过来闻了闻，鬃毛上的火暖烘烘的，一点也不烫。'),
                    ('旁白', '它认得你，侧过身子站好了。' if got else '它看看你，又看看铃野，前蹄刨了刨地。'))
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
        else:
            rows = (('铃野', '赢了我，就想这么走啦？来，它从刚才起就一直盯着你。'),
                    ('旁白', '烈焰马甩了甩头，鬃毛上的火忽地亮了一下。'),
                    ('铃野', '往哪边推，它就往哪边跑，越跑火越旺。前面那道矮栅栏别绕，冲过去，它会跳。'),
                    ('铃野', '两面旗子，跑一圈回来，到我跟前一松手。去吧！'))
            buttons = [['ride', '骑上去试试'], ['later', '等一下再来']]
        return self.story_panel(dict(ticket=ticket, id=key, title=SPOTS[key]['name'],
                                     text=self.tide_lines(rows), buttons=buttons,
                                     form=SPOTS[key]['form'], level=0))

    def reins_resolve(self, i, key, cmd):
        if (cmd != 'ride' or not self.reins_won(i) or self.mount_busy(i)
            or self.players[i].get('ride') or self.players[i]['region'] != RANCH
            or any((p.get('ride') or {}).get('lent') for p in self.players)):
            return
        if math.dist(self.players[i]['pos'],
                     center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y'])) > 170:
            return
        free = 'reins' in self.seen[i]
        self.steed_mount(i, FORM, None, None, self.reins_home(), 4 if free else 1)
        if not free:
            self.notice(i, '朝西边的旗子跑！' if self.solo else '朝西边的旗子跑！好友也可以坐到后面来。')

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
            self.reins_give([i]+([self.rider_mate(i)] if self.rider_mate(i) is not None
                                 and not self.solo else []), r.get('rear', 0) > 0)

    def reins_give(self, seats, reared=False):
        for seat in seats:
            if 'reins' in self.seen[seat]:
                continue
            self.seen[seat]['reins'] = '收到了'
            self.reins_stay[seat] = True
            self.reins_reared[seat] = reared
            self.record(seat, '铃野教我骑了第一圈，把她爷爷打的缰绳送给了我。')
            self.keep(seat, 'reins', '铃野的缰绳', '绳结打得很紧，握的地方磨得发亮。她说第一次骑马，握的就是这一副。')
            # Opening the panel makes it let the rider down (steeds.tick_steed).
            self.tide_open(seat, TEACHER)
        for seat in self.team(seats[0])[1:]:
            if 'reins' not in self.seen[seat]:
                self.seen[seat]['reins'] = '收到了'
                self.keep(seat, 'reins', '铃野的缰绳', '绳结打得很紧，握的地方磨得发亮。她说第一次骑马，握的就是这一副。')
                self.record(seat, '好友学会了骑马，铃野也给你留了一副缰绳。')
                self.notice(seat, '好友学会了骑马，铃野也给你留了一副缰绳。')
        self.want_save = True

    def tick_reins(self):
        for i in ([0] if self.solo else [0, 1]):
            here = self.players[i]['region'] == RANCH
            if not here:
                self.reins_stay[i] = False
            elif (self.reins_won(i) and 'reins' not in self.seen[i]
                  and 'reins_call' not in self.seen[i] and not self.mount_busy(i)):
                self.seen[i]['reins_call'] = '看见了'
                self.notice(i, '铃野牵着一匹烈焰马，正在道馆外面朝你招手。')
                self.record(i, '铃野牵着烈焰马在道馆外面等，好像想教我骑。')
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
