"""牧场骗局的共享进度和按席位结算的金币。"""
from math import dist

from regions import MAPS, ROOMS, OUTDOORS, Z, center

RANCH = Z('ranch')
HUT = Z('room.herder_hut')
FRAUD = 'ranch_fraud'
SHEEP = 'ranch_sheep'
EVIDENCE = 'ranch_evidence'
RETURN = 'ranch_return'
CHOICE = 'ranch_choice'
STORY = {FRAUD, SHEEP, EVIDENCE, RETURN}
FEE = 80
HERDER = 6
HERDER_OUTSIDE = (25, 22)
SHEEP_HOME = (24, 22)

OFFER = (
    ('阿响', '你们来得正好。这只羊是我养的。你看它背上的毛，一闪一闪的，叫也叫不醒。'),
    ('A', '它怎么了？'),
    ('阿响', f'羊毛里的电憋住了。草药房有药，{FEE} 金币。我出来赶羊，钱袋还在小屋呢。'),
    ('路过的旅人', '我刚经过草药房，青禾还在。再晚点就说不准了。'),
    ('B', '你住那边的牧人小屋？我可以帮你去拿钱袋。'),
    ('阿响', '门锁了。你们先垫给我，羊要紧。'),
)
CLUE = (
    ('B', '棉花还塞在铃里。写纸条的人知道小羊在睡，怕铃把它吵醒。'),
    ('A', '这门也没锁。写纸条的人是谁？'),
    ('阿牧', '是我。我刚给小卷梳完毛，它就趴下睡了。是不是尾巴尖还一闪一闪的？'),
    ('B', '对。外头那个人说羊是他养的，还说这儿锁了门。'),
    ('阿牧', '我就进屋放把梳子。走，你们带我去看看。'),
)
EXPOSE = (
    ('阿响', '你们回来得正好。它刚才还……'),
    ('阿牧', '小卷，起来吃草了。'),
    ('旁白', '咩利羊打了个哈欠，站起来，蹭了蹭阿牧的腿。'),
    ('B', '阿牧一叫它就起来了。小屋的纸条也是他写的。'),
    ('小芒', '阿响，人家主人都来了。把小羊还给他。'),
)


class RanchStory:
    def ranch_visible(self, key):
        return self.tide_story['active'] and (key != FRAUD or FRAUD not in self.flags)

    def ranch_herder_post(self, person):
        if person.n != HERDER or CHOICE not in self.flags:
            return False
        if FRAUD in self.flags:
            z, x, y = RANCH, *HERDER_OUTSIDE
        else:
            z, x, y = person.inside
        person.z, person.pos = z, center(x, y)
        person.waypoints.clear()
        person.moving = False
        return True

    def ranch_choose(self, i, cmd):
        if cmd == 'pay':
            if self.life.coins[i] < FEE:
                return
            self.life.coins[i] -= FEE
            self.flags[CHOICE] = str(i)
            self.notice(i, f'交给阿响 {FEE} 金币')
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
                    (('A', f'等等。羊回去了，买药的 {FEE} 金币也该还了。'),
                     ('阿响', '我忙活半天，总得有点辛苦费吧？'))
                    if paid else
                    (('A', '把路让开，让阿牧带它回家。'),
                     ('阿响', '你们跟到这儿，就是为了看我出丑？'))
                )
                rows = EXPOSE + dispute + (('A', '来对战吧。这件事得有个交代。'),)
                if FRAUD not in self.busy_sites and FRAUD not in self.flags:
                    buttons = [['fight', '挑战阿响']]
            elif CHOICE in self.flags:
                rows = ((('旁白', '阿响收下金币，嘴上说着要去买药，脚却朝路口走。'),
                         ('A', '药房在另一边。他这是要去哪儿？'),
                         ('B', '趁他还在附近，我们先去牧人小屋。'))
                        if self.flags[CHOICE] != 'refused' else
                        (('阿响', '那你们快点。我在这里照看它。'),
                         ('B', '我去看看那扇门是不是真的锁了。')))
            else:
                rows = OFFER
                if self.life.coins[i] >= FEE:
                    buttons.append(['pay', f'给他 {FEE} 金币'])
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
                ('A', '下次再碰到他们，我得先问一句，药叫什么。'),
                ('B', '我会先问羊叫什么。对了，去星落湖的话，往东走芦苇径。'),
            )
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
        payer = self.flags[CHOICE]
        if payer in ('0', '1'):
            seat = int(payer)
            self.life.coins[seat] += FEE
            self.record(seat, f'阿响退回了你付的 {FEE} 金币。')
            self.notice(seat, f'退回 {FEE} 金币')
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
            return dict(id=EVIDENCE, name='调查羊铃', z=HUT, x=x, y=y)
        return None
