"""铃野的缰绳：赢了牧风道馆以后，铃野牵着自己的烈焰马在道馆外面等，教你骑第一圈。

一圈三步：跑过矮栅栏到西边的旗子、拐到南边的旗子、飞奔回来在她跟前停住（它会扬起前蹄）。
教完送缰绳。每位训练家各记各的（seen['reins']），以前就赢过道馆的，回到牧场也会遇到她。
两个人可以坐同一匹，都算学过。中途下来没关系，回去再找她。教过以后马还留在那里，可以在牧场里随便骑。
缰绳不拦任何事：没有它，自己养大的烈焰马照样能骑，故事也照样走得完。"""
import math

from field import journey
from field.journey import SPOTS, spot
from world.regions import Z, center

RANCH = Z('ranch')
TEACHER, STEED = 'farm_reins', 'farm_steed'
FORM = 'rapidash'
FLAGS = [(12, 34), (23, 41)]      # 第一面、第二面旗子
HOME = (23, 32)                   # 马站的地方
FLAG_NEAR, BACK_NEAR = 46, 74

spot(TEACHER, RANCH, 26, 32, '铃野', 'story')
spot(STEED, RANCH, *HOME, '铃野的烈焰马', 'story', FORM)
STORY = {TEACHER, STEED}
journey.FARM_STORY.update(STORY)


def public():
    """给客户端：旗子插在哪。"""
    return dict(z=RANCH, flags=[center(*f) for f in FLAGS], home=center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y']))


class Reins:
    def init_reins(self):
        self.reins_reared = [False, False]   # 这一圈里它扬过蹄子没有，铃野会提起
        self.reins_stay = [False, False]     # 刚拿到缰绳，她还没回道馆里

    def reins_home(self):
        return center(*HOME)

    def reins_won(self, i):
        return self.seen[i].get('wind') == '胜利'

    def reins_seats(self, z=RANCH):
        return [i for i in ([0] if self.solo else [0, 1]) if self.players[i]['region'] == z and not self.offline[i]]

    # ---- 谁看得见 ----
    def farm_visible(self, key):
        if key not in STORY:
            return super().farm_visible(key)
        # 有人正骑着，或者它正自己走回来，原地就不再画一匹。
        out = any((p.get('ride') or {}).get('lent') or (p.get('moor') or {}).get('lent') for p in self.players)
        return key == TEACHER or not out

    def spots_for(self, i, z):
        rows = super().spots_for(i, z)
        if z != RANCH:
            return rows
        i = 0 if self.solo else i
        won, got = self.reins_won(i), 'reins' in self.seen[i]
        hide = set() if won else set(STORY)
        if got and not self.reins_stay[i]:
            hide.add(TEACHER)
        return [s for s in rows if s['id'] not in hide]

    def farm_calling(self, key):
        return key == TEACHER and any(self.reins_won(i) and 'reins' not in self.seen[i] for i in self.reins_seats()) or super().farm_calling(key)

    def farm_point(self, point):
        point = super().farm_point(point)
        if point['id'] == TEACHER:
            point.update(trainer=9, outfit=None)
        return point

    # ---- 对白 ----
    def farm_panel(self, i, key, ticket):
        if key not in STORY:
            return super().farm_panel(i, key, ticket)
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
            rows = (('铃野', '哈！停下来那一下，它连蹄子都扬起来了。它可不是跟谁都这样。' if self.reins_reared[i] else '停得真稳。它肯让你坐到现在，就是认你了。'),
                    ('铃野', '这副缰绳给你。绳子上的结是我爷爷打的，我学骑马那年，握的就是它。'),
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
        return self.story_panel(dict(ticket=ticket, id=key, title=SPOTS[key]['name'], text=self.tide_lines(rows), buttons=buttons,
                                     form=SPOTS[key]['form'], level=0))

    def farm_resolve(self, i, key, cmd):
        if key not in STORY:
            return super().farm_resolve(i, key, cmd)
        if cmd != 'ride' or not self.reins_won(i) or self.mount_busy(i) or self.players[i].get('ride') or self.players[i]['region'] != RANCH or \
                any((p.get('ride') or {}).get('lent') for p in self.players):
            return
        if math.dist(self.players[i]['pos'], center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y'])) > 170:
            return
        free = 'reins' in self.seen[i]
        self.steed_mount(i, FORM, None, None, self.reins_home(), 4 if free else 1)
        if not free:
            self.notice(i, '朝西边的旗子跑！' if self.solo else '朝西边的旗子跑！好友也可以坐到后面来。')

    def farm_met(self, i, key):
        if key not in STORY:
            super().farm_met(i, key)

    # ---- 跑这一圈 ----
    def reins_tick(self, i, r):
        """骑着借来的马：到了旗子就换下一面，回到铃野跟前停稳就算学会了。"""
        step = r.get('lent')
        if step not in (1, 2, 3):
            return
        if step < 3:
            if math.dist(r['at'], center(*FLAGS[step-1])) < FLAG_NEAR:
                r['lent'] = step+1
                self.notice(i, '跳得漂亮！再去南边那面旗子。' if step == 1 and r.get('jumps') else '好，再去南边那面旗子。' if step == 1 else '往回跑！到铃野跟前一松手，让它自己停。')
            return
        if math.dist(r['at'], center(SPOTS[TEACHER]['x'], SPOTS[TEACHER]['y'])) < BACK_NEAR and r['v'] < 12 and self.now-self.steed_reared[i] > .7:
            self.reins_give([i]+([self.rider_mate(i)] if self.rider_mate(i) is not None and not self.solo else []), r.get('rear', 0) > 0)

    def reins_give(self, seats, reared=False):
        for seat in seats:
            if 'reins' in self.seen[seat]:
                continue
            self.seen[seat]['reins'] = '收到了'
            self.reins_stay[seat] = True
            self.reins_reared[seat] = reared
            self.record(seat, '铃野教我骑了第一圈，把她爷爷打的缰绳送给了我。')
            self.keep(seat, 'reins', '铃野的缰绳', '绳结打得很紧，握的地方磨得发亮。她说第一次骑马，握的就是这一副。')
            # 面板一开，它就让人下来（steeds.tick_steed）。
            self.tide_open(seat, TEACHER)
        self.want_save = True

    def tick_reins(self):
        for i in ([0] if self.solo else [0, 1]):
            here = self.players[i]['region'] == RANCH
            if not here:
                self.reins_stay[i] = False
            elif self.reins_won(i) and 'reins' not in self.seen[i] and 'reins_call' not in self.seen[i] and not self.mount_busy(i):
                self.seen[i]['reins_call'] = '看见了'
                self.notice(i, '铃野牵着一匹烈焰马，正在道馆外面朝你招手。')
                self.record(i, '铃野牵着烈焰马在道馆外面等，好像想教我骑。')
                self.want_save = True

    def reins_view(self, i):
        i = 0 if self.solo else i
        return dict(reins='reins' in self.seen[i], reinsCall=self.reins_won(i) and 'reins' not in self.seen[i])
