"""牧场骗局的共享进度和按席位结算的金币。"""
from math import dist

from world.regions import MAPS, ROOMS, OUTDOORS, Z, TILE, center, cell, route

RANCH = Z('ranch')
HUT = Z('room.herder_hut')
FRAUD = 'ranch_fraud'
SHEEP = 'ranch_sheep'
EVIDENCE = 'ranch_evidence'
RETURN = 'ranch_return'
CHOICE = 'ranch_choice'
# 第一次走进牧场时，阿响远远招手喊人。
CALL = 'ranch_call'
STORY = {FRAUD, SHEEP, EVIDENCE, RETURN, CALL}
# 阿响开口要的数；身上不够时有多少要多少，实际交出去的记在 PAID，拆穿后照数退回。
FEE = 80
PAID = 'ranch_paid'
# 小卷回家后，阿牧给每位玩家的谢礼。
GIFT = (('bread', 2), ('charm', 1))
HERDER = 6
HERDER_LOOK = 12
HERDER_OUTSIDE = (25, 22)
SHEEP_HOME = (24, 22)
# 查完小屋后阿牧跟着走；LEAD 记的是谁带的路。
LEAD = 'ranch_lead'
# 拆穿后小卷先在原地接着睡，阿牧守在旁边；两位玩家都离开牧场后，他们才回小屋门口。
HERDER_BESIDE = (34, 32)
# 阿响和小芒从南边的路跑出牧场。
RUN_FROM, RUN_TO = (33, 29), (32, 41)
RUN_SPEED = 130


def run_path():
    """逃跑路线（格子坐标），和玩家走的是同一套寻路。"""
    steps = route(center(*RUN_FROM), center(*RUN_TO), RANCH, travel=True, blocked=set())
    path = [list(RUN_FROM)]
    for point in reversed(steps):
        if list(cell(point)) != path[-1]:
            path.append(list(cell(point)))
    return path


RUN_PATH = run_path()
# 小芒晚半拍起跑，多留一点时间。
RUN_TIME = sum(dist(a, b) for a, b in zip(RUN_PATH, RUN_PATH[1:]))*TILE/RUN_SPEED + .6

OFFER = (
    ('阿响', '哎哟，两位可算来了！瞧瞧，我自家养的羊，毛一闪一闪的，怎么叫都叫不醒。'),
    ('A', '它怎么了？'),
    ('阿响', f'毛里头憋着电呢！草药房有药，不贵，{FEE} 金币。偏巧我钱袋落在小屋了。'),
    ('路过的旅人', '我刚经过草药房，青禾还在。再晚点就说不准了。'),
    ('B', '就那边的牧人小屋？我跑得快，帮你拿去。'),
    ('阿响', '别别别，门锁着呢！你们先垫上，羊要紧。不够也行，身上有多少先给我多少。'),
)
CALLING = (
    ('旁白', '牧场中间有个人朝你们使劲招手，脚边趴着一只小羊，一动不动。'),
    ('阿响', '喂！那边的训练家！快过来看看这只羊！'),
    ('B', '好像出事了。我们过去看看吧。'),
)
CLUE = (
    ('B', '棉花还塞在铃里。写纸条的人知道小羊在睡，怕铃把它吵醒。'),
    ('A', '这门也没锁。写纸条的人是谁？'),
    ('阿牧', '是我。我刚给小卷梳完毛，它就趴下睡了。是不是尾巴尖还一闪一闪的？'),
    ('B', '对。外头那个人说羊是他养的，还说这儿锁了门。'),
    ('阿牧', '不急，我把梳子放下。它睡得可香了，走，看看去。'),
)
EXPOSE = (
    ('阿响', '你们回来得正好。它刚才还……'),
    ('阿牧', '小卷，起来吃草了。'),
    ('旁白', '咩利羊打了个哈欠，站起来，蹭了蹭阿牧的腿。'),
    ('B', '咦，一叫就起来了。你不是说，怎么叫都叫不醒吗？'),
    ('小芒', '它认得他，不认得你。还给人家吧。'),
)


class RanchStory:
    def init_ranch(self):
        self.ranch_run = None        # 打赢后：{'start': 起跑时刻，还没关结算页时是 None}
        self.ranch_stay = False      # 打赢后：小卷和阿牧还留在原地

    def ranch_flee(self):
        """关掉结算页、回到牧场后才起跑，免得在结算页后面跑完了没人看见。"""
        if self.ranch_run and self.ranch_run['start'] is None:
            self.ranch_run['start'] = self.now

    def ranch_running(self):
        """给客户端的逃跑动画：已经跑了几秒、走哪条路。客户端照本地时钟画，不靠快照一格一格挪。"""
        run = self.ranch_run
        if not run or run['start'] is None:
            return None
        return dict(at=run['start'], age=round(self.now-run['start'], 3), speed=RUN_SPEED, path=RUN_PATH)

    def tick_ranch(self):
        run = self.ranch_run
        if run and run['start'] is not None and self.now-run['start'] >= RUN_TIME:
            self.ranch_run = None
        if self.ranch_stay and not self.ranch_run and all(
                p['region'] != RANCH for p in self.players[:1 if self.solo else 2]):
            self.ranch_stay = False

    def ranch_follow(self):
        """阿牧现在跟着哪位玩家：查到纸条以后、拆穿之前，跟着带路的人；带路的人不在牧场就跟另一位。"""
        if EVIDENCE not in self.flags or FRAUD in self.flags or not self.tide_story['active']:
            return None
        lead = 1 if self.flags.get(LEAD) == '1' and not self.solo else 0
        for seat in ([0] if self.solo else [lead, 1-lead]):
            if self.players[seat]['region'] == RANCH:
                return seat
        return None

    def ranch_visible(self, key):
        return self.tide_story['active'] and (key != FRAUD or FRAUD not in self.flags)

    def ranch_herder_post(self, person):
        if person.n != HERDER or CHOICE not in self.flags:
            return False
        if FRAUD in self.flags:
            z, x, y = RANCH, *(HERDER_BESIDE if self.ranch_stay else HERDER_OUTSIDE)
        elif self.ranch_follow() is not None:
            # 正跟在玩家身后（trip.escorts，由客户端画），自己的岗位上没有人。
            z, x, y = -1, *person.inside[1:]
        else:
            z, x, y = person.inside
        person.z, person.pos = z, center(x, y)
        person.waypoints.clear()
        person.moving = False
        return True

    def ranch_enter(self, i):
        """第一次走进牧场：先看到有人招手，每位玩家各看一次。"""
        if not self.ranch_visible(FRAUD) or CHOICE in self.flags or CALL in self.seen[i]:
            return
        self.seen[i][CALL] = 1
        self.record(i, '牧场中间有人招手，脚边趴着一只叫不醒的小羊。')
        self.want_save = True
        self.tide_open(i, CALL)

    def ranch_price(self, i):
        """阿响能从这位玩家身上要走多少：不到 80 就全部要走。"""
        return max(0, min(FEE, self.life.coins[i]))

    def ranch_paid(self):
        """已经交出去的金币。没有这一项的旧存档付的都是整 80。"""
        return int(self.flags.get(PAID, FEE))

    def ranch_choose(self, i, cmd):
        if cmd == 'pay':
            price = self.ranch_price(i)
            if not price:
                return
            self.life.coins[i] -= price
            self.flags[CHOICE] = str(i)
            self.flags[PAID] = str(price)
            self.notice(i, f'交给阿响 {price} 金币')
        else:
            self.flags[CHOICE] = 'refused'
        self.ranch_herder_post(self.life.residents[HERDER])
        self.ranch_record('去牧人小屋查查阿响的话。')
        self.tide_open(i, FRAUD)

    def ranch_evidence(self, i):
        if not self.tide_story['active'] or CHOICE not in self.flags or FRAUD in self.flags:
            return False
        if EVIDENCE not in self.flags:
            self.flags[EVIDENCE] = '羊铃的纸条和阿牧的证词'
            self.flags[LEAD] = str(i)
            self.ranch_record('在牧人小屋找到羊铃的纸条。阿牧说小卷只是在打盹。')
        self.tide_open(i, EVIDENCE)
        return True

    def ranch_record(self, text):
        for seat in ([0] if self.solo else [0, 1]):
            self.record(seat, text)
        self.want_save = True

    def ranch_point(self, i, key, ticket):
        buttons = []
        if key == FRAUD:
            title = '阿响'
            if EVIDENCE in self.flags:
                paid = self.flags[CHOICE] != 'refused'
                dispute = (
                    (('A', f'等等。羊回去了，买药的 {self.ranch_paid()} 金币也该还了。'),
                     ('阿响', '话不能这么说！我在太阳底下守了半天，辛苦费总得有吧？'))
                    if paid else
                    (('A', '把路让开，让阿牧带它回家。'),
                     ('阿响', '我、我那是替他看羊！看羊懂不懂？'))
                )
                rows = EXPOSE + dispute + (('A', '少来这套。打一场，输了就老实认账！'),)
                if FRAUD not in self.busy_sites and FRAUD not in self.flags:
                    buttons = [['fight', '挑战阿响']]
            elif CHOICE in self.flags:
                rows = ((('旁白', '阿响收下金币，嘴上说着要去买药，脚却朝路口走。'),
                         ('A', '药房在另一边。他这是要去哪儿？'),
                         ('B', '趁他还在附近，我们先去牧人小屋。'))
                        if self.flags[CHOICE] != 'refused' else
                        (('阿响', '行行行，去吧去吧，快去快回啊。门真锁着，白跑一趟可别怨我。'),
                         ('B', '我去看看那扇门是不是真的锁了。')))
            else:
                rows = OFFER
                price = self.ranch_price(i)
                if price:
                    buttons.append(['pay', f'给他 {price} 金币' if price == FEE else f'把身上的 {price} 金币全给他'])
                buttons.append(['refuse', '先去牧人小屋看看'])
        elif key == EVIDENCE:
            title = '羊铃'
            rows = (('旁白', ROOMS[HUT-OUTDOORS][6]),) + CLUE
        elif key == RETURN:
            title = '牧场 · 小羊回家'
            paid = self.flags[CHOICE] != 'refused'
            rows = (
                ('小芒', '够了，阿响。把钱还给人家。' if paid else '够了，阿响。咱们走吧。'),
                ('旁白', '阿响退回金币，和小芒一道离开牧场。' if paid else '阿响收起精灵球，和小芒一道离开牧场。'),
                ('阿牧', '你看，它又睡着了。尾巴是不是在抖？'),
                ('阿牧', '小穗的面粉今天总算送到了。听说是你们让卡比兽挪开的？我刚烤好面包，带上几块。' if 'road' in self.flags else
                         '多亏你们跟我跑这一趟。我刚烤好面包，带上几块。'),
                ('阿牧', '这只香囊也拿着。小卷睡觉时我就挂在它旁边，好斗的伙伴闻到了，就不会扑过来。'),
                ('旁白', '阿牧送来蜂蜜面包和驱兽香囊。'),
                ('A', '下次再碰到他们，我得先问一句，药叫什么。'),
                ('B', '我会先问羊叫什么。对了，去星落湖的话，往东走芦苇径。'),
            )
        elif key == CALL:
            title, rows = '牧场里的喊声', CALLING
        else:
            title = '小卷'
            rows = (('旁白', '咩利羊趴在草里打盹，尾巴尖轻轻一闪。'),)
            if FRAUD in self.flags:
                rows += (('阿牧', '它又睡着了。你看，尾巴是不是在抖？'),)
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.tide_lines(rows),
                                     buttons=buttons, form='mareep' if key == SHEEP else '', level=0))

    def ranch_resolve(self, i, key, cmd):
        if key != FRAUD or not self.ranch_visible(key):
            return
        spot = self.nearest(i, key)
        if not spot or dist(self.players[i]['pos'], center(spot['x'], spot['y'])) > 46:
            return
        if cmd in ('pay', 'refuse') and CHOICE not in self.flags:
            self.ranch_choose(i, cmd)
        elif cmd == 'fight' and EVIDENCE in self.flags:
            self.request(i, key, team=False)

    def ranch_won(self, i):
        if FRAUD in self.flags or EVIDENCE not in self.flags:
            return
        self.flags[FRAUD] = '拆穿了假牧羊人，小卷回到阿牧身边。'
        self.ranch_run, self.ranch_stay = dict(start=None), True
        payer, paid = self.flags[CHOICE], self.ranch_paid()
        for seat in ([0] if self.solo else [0, 1]):
            note = ''
            if payer == str(seat):
                self.life.coins[seat] += paid
                self.record(seat, f'阿响退回了你付的 {paid} 金币。')
                note = f'退回 {paid} 金币。'
            # 谢礼两人各一份；背包放不下的换成金币（stow）。
            gift = '、'.join(self.stow(seat, item, qty) for item, qty in GIFT)
            self.record(seat, '阿牧的谢礼：'+gift+'。')
            self.notice(seat, note+'阿牧的谢礼：'+gift)
        self.ranch_herder_post(self.life.residents[HERDER])
        self.ranch_record(self.flags[FRAUD])
        self.results[i]['ranchStory'] = True

    def ranch_goal(self, home):
        if home != RANCH or not self.ranch_visible(FRAUD):
            return None
        return EVIDENCE if CHOICE in self.flags and EVIDENCE not in self.flags else FRAUD

    def ranch_goal_location(self, key):
        if key == EVIDENCE:
            x, y = MAPS[HUT]['inspect']
            return dict(id=EVIDENCE, name='牧人小屋里的羊铃', z=HUT, x=x, y=y)
        if key == FRAUD:
            from field.journey import SPOTS
            spot = SPOTS[FRAUD]
            return dict(id=FRAUD, name='守着小羊的阿响' if EVIDENCE in self.flags else '叫不醒的小羊',
                        z=RANCH, x=spot['x'], y=spot['y'])
        return None


# 手记里的人物卡片（写法见 people.py）。
CARDS = {
    'amu': dict(name='阿牧', look=HERDER_LOOK, zone=RANCH, line='小卷，起来吃草了。', moments=[
        (EVIDENCE, '跟我们说小卷只是在打盹，一起回去当面问清楚。'),
        (FRAUD, '接小卷回家，还塞给我们刚烤好的面包。'),
    ]),
    'xiaojuan': dict(name='小卷', look='mareep', zone=RANCH, line='咩……（又睡着了）', moments=[
        (CHOICE, '趴在草里怎么叫都不醒，尾巴尖一闪一闪。'),
        (FRAUD, '阿牧喊了一声，它打个哈欠就站了起来。'),
        ('farm_blanket', 'lamb', '盖上了棉婆婆用十二团毛织的毯子。'),
    ]),
    'axiang': dict(name='阿响', look=8, zone=RANCH, line='不够也行，身上有多少先给我多少。', moments=[
        (CHOICE, ('0', '1'), '拿走了我们的“药钱”。'),
        (CHOICE, 'refused', '想骗我们的“药钱”，没骗成。'),
        (FRAUD, '被我们拆穿，头也不回地跑出了牧场。'),
    ]),
    'xiaomang': dict(name='小芒', look=9, zone=RANCH, line='够了，阿响。', moments=[
        (FRAUD, '人家主人来了，是小芒先开口，让阿响把小羊还回去。'),
    ]),
}
