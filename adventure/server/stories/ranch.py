"""The fraud on the ranch: shared progress, and coins settled per seat."""
from math import dist

from field.awake import waits_for
from field.dialogue import ALONE, JOINT
from i18n import listing, say
from stories import ranch_stage
from stories.episode import Episode, Once
from stories.ranch_stage import cast, perform, staged_panel, trail, trail_time
from world.places import SPOTS
from world.sky import RAIN
from world.regions import MAPS, ROOMS, OUTDOORS, Z, center

RANCH = Z('ranch')
HUT = Z('room.herder_hut')
# Zones on the map once the fraud is exposed.
OPENED = {Z('windmill_meadow'), RANCH}
FRAUD = 'ranch_fraud'
SHEEP = 'ranch_sheep'
EVIDENCE = 'ranch_evidence'
RETURN = 'ranch_return'
CHOICE = 'ranch_choice'  # 'refused', the seat that paid, or TOGETHER
TOGETHER = 'both'
JOINT[FRAUD] = ('pay', 'refuse')
ALONE.add(FRAUD)
# On the first visit A'Xiang waves as soon as the two can see him.
CALL = 'ranch_call'
CALL_NEAR = 264
STORY = {FRAUD, SHEEP, EVIDENCE, RETURN, CALL}
# The price A'Xiang asks, half from each trainer when both are there. With less money he takes all
# there is; PAID records who gave how much, which is returned in full after he is exposed.
FEE = 80
PAID = 'ranch_paid'  # the amount, or "a,b" by seat when they paid together
# Amu's thanks to each player once Xiaojuan is home.
GIFT = (('bread', 2), ('charm', 1))
HERDER = 6
HERDER_LOOK = 12
HERDER_OUTSIDE = (26, 22)  # with room for whoever stands beside the lamb
SHEEP_HOME = (24, 22)
# How a first battle with him ended, 'lost' or 'left': nobody tells it all from the beginning again,
# and Xiaojuan stays awake.
LOST = 'ranch_lost'
# After the hut has been searched Amu follows; LEAD records who led the way.
LEAD = 'ranch_lead'
# After the exposure Xiaojuan goes on sleeping and Amu stays beside it. They return to the hut
# once both players have left the ranch.
HERDER_BESIDE = (32, 31)  # in front of the parasol
# Or, when a trainer stands so that one of the two would hide the other's face, beside or below it.
HERDER_PLACES = (HERDER_BESIDE, (31, 32), (32, 32), (32, 33), (31, 31))
# Pixels between two people within which one covers the other's face or name; MARK_DEEP: or the mark over
# whoever speaks lies on the other's feet.
FACE_WIDE, FACE_DEEP, MARK_DEEP = 20, 46, 66
# A'Xiang and Xiaomang run off along the southern road.
RUN_FROM, RUN_TO = (33, 29), (32, 41)
RUN_ROUND = (30, 31)  # round the lamb, and not through it
RUN_SPEED = 130


RUN_PATH = trail(RUN_FROM, RUN_ROUND)+trail(RUN_ROUND, RUN_TO)[1:]
# Before they run, the coins go back and Xiaomang bows. Xiaomang also starts half a beat later.
RUN_WAIT = 3.4
RUN_TIME = RUN_WAIT + trail_time(RUN_PATH, RUN_SPEED) + .6
# Xiaomang put a paper parasol over the sleeping lamb and leaves it there.
PARASOL = 'ranch_parasol'

OFFER = (
    ('阿响', '哎哟，可算来人了！瞧瞧，我自家养的羊，毛一闪一闪的，怎么叫都叫不醒。', 'axiang:show xiaomang:away'),
    ('A', '它怎么了？'),
    ('阿响', say('毛里头憋着电呢！草药房有药，不贵，{fee} 金币。偏巧我钱袋落在小屋了。', fee=FEE), 'axiang:beg'),
    ('路过的旅人', '我刚经过草药房，青禾还在。再晚点就说不准了。', 'xiaomang:away'),
    ('B', '就那边的牧人小屋？我跑得快，帮你拿去。', 'axiang:shock'),
    ('阿响', '别别别，门锁着呢！你们先垫上，羊要紧。不够也行，身上有多少先给我多少。', 'axiang:block xiaomang:sigh'),
)
CALLING = (
    ('旁白', '前面有人朝这边喊，听着很急。他脚边趴着一只小羊，一动不动。', 'axiang:wave'),
    ('阿响', '喂！那边的训练家！快过来看看这只羊！', 'axiang:cheer xiaomang:away'),
    ('B', '好像出事了。过去看看吧。'),
)
OFFER_AGAIN = (
    ('阿响', say('想好了没有？羊还躺着呢！药钱 {fee} 金币。不够也行，有多少先给我多少。', fee=FEE), 'axiang:beg xiaomang:sigh'),
    ('B', '牧人小屋就在那边，几步路。'),
)
CLUE = (
    ('B', '棉花还塞在铃里。写纸条的人知道小羊在睡，怕铃把它吵醒。'),
    ('A', '这门也没锁。写纸条的人是谁？'),
    ('阿牧', '是我。我刚给小卷梳完毛，它就趴下睡了。是不是尾巴尖还一闪一闪的？'),
    ('B', '对。外头那个人说羊是他养的，还说这儿锁了门。'),
    ('阿牧', '不急，我把梳子放下。它睡得可香了，走，看看去。'),
)
EXPOSE = (
    ('阿响', '你们回来得正好。它刚才还……', 'axiang:show xiaomang:sigh'),
    ('阿牧', '小卷，起来吃草了。', 'axiang:shock lamb:ear look:lamb'),
    ('旁白', '咩利羊打了个哈欠，站起来，蹭了蹭阿牧的腿。', 'axiang:shock lamb:wake look:lamb'),
    ('B', '咦，一叫就起来了。你不是说，怎么叫都叫不醒吗？', 'axiang:block lamb:wake'),
    ('阿响', '小芒！你别光站着，倒是帮我说句话呀！', 'axiang:beg xiaomang:sigh lamb:wake'),
    ('A', '原来你们俩认识？', 'axiang:shock xiaomang:sigh lamb:wake'),
    ('小芒', '它认得他，不认得你。还给人家吧。', 'axiang:beg xiaomang:show lamb:wake'),
)
# The same for a friend who was not there before the battle was lost: the lamb is on its feet by now.
EXPOSED = (
    ('阿牧', '刚才我喊了一声「小卷，起来吃草了」，它就醒了。', 'axiang:shock lamb:wake'),
)+EXPOSE[3:]

AGAIN_LEFT = ('阿响', '跑什么？我还没使劲呢！', 'axiang:block lamb:wake')
AGAIN = (
    ('阿响', '还来？我刚才……那是让着你们！', 'axiang:block lamb:wake'),
    ('小芒', '阿响，你腿在抖。', 'xiaomang:sigh lamb:wake'),
    ('A', '小卷都站到阿牧身边了，你还拦？再来！', 'axiang:shock xiaomang:away lamb:wake'),
)


PAID_ROWS = (('旁白', '阿响收下金币，嘴上说着要去买药，脚却朝路口走。'),
             ('A', '药房在另一边。他这是要去哪儿？'), ('B', '趁他还在附近，我们先去牧人小屋。'))


class RanchStory:
    def init_ranch(self):
        # after the win: {'start': time they ran, or None while a result is still open, 'seats': who won}
        self.ranch_run = None
        self.ranch_stay = False  # after the win: Xiaojuan and Amu are still where they were
        self.ranch_clue = None  # ticket of the talk in which Amu tells who wrote the note
        self.ranch_beside = HERDER_BESIDE  # where Amu goes to the lamb (HERDER_PLACES)
        self.ranch_naps = (None, 0)  # what the lamb's talks are about now, and how many there were
        self.ranch_along = {}  # whose view runs along with Damai: where they stood when he set off
        self.ranch_pairs = {}  # ticket of a talk: whether the friend stands beside (cast in ranch_stage.py)
        self.ranch_acts = {}  # what is being done with the hands right now (ranch_stage.py)

    def ranch_flee(self):
        """They only run once the result is closed and the player is back on the ranch, or nobody
        would see it.
        """
        if self.ranch_run and self.ranch_run['start'] is None:
            self.ranch_run['start'] = self.now
            if any(self.ranch_paid()):
                perform(self, 'refund', seats=[n > 0 for n in self.ranch_paid()])

    def ranch_running(self):
        """The escape for the client: seconds since the start and the route. The client animates
        it with its own clock instead of following snapshots.
        """
        run = self.ranch_run
        if not run or run['start'] is None:
            return None
        return dict(at=run['start'], age=round(self.now-run['start'], 3), speed=RUN_SPEED,
                    wait=RUN_WAIT, path=RUN_PATH)

    def tick_ranch(self):
        ranch_stage.tick_along(self)
        run = self.ranch_run
        if run and run['start'] is not None and self.now-run['start'] >= RUN_TIME:
            self.ranch_run = None
        if self.ranch_stay and not self.ranch_run and all(
                p['region'] != RANCH for p in self.players[:1 if self.solo else 2]):
            self.ranch_stay = False
        self.ranch_call()
        for i in ([0] if self.solo else [0, 1]):
            if (self.seen[i].get(RETURN) == 'due' and self.players[i]['region'] == RANCH
                and self.bond_free(i) and not self.ranch_winning()):
                self.ranch_told(i)

    def ranch_winning(self):
        """Whether somebody still looks at the result of the battle: the two run away after it, and Amu
        gives his thanks after that."""
        return any(r and 'ranchStory' in r and waits_for(self, n)
                   for row in (self.results, self.closed) for n, r in enumerate(row))

    def ranch_told(self, i):
        """Amu's thanks, after the result or whenever this trainer is back."""
        friend = [j for j in self.team(i)[1:] if self.seen[j].get(RETURN) != 1 and self.can_listen(j, i)]
        for seat in [i]+friend:
            self.seen[seat][RETURN] = 1
        self.want_save = True
        self.tide_open(i, RETURN)  # to both, or to each when they are free (field/both.py)
        self.mate_joins(self.players[0]['pos'], center(*self.ranch_beside))

    def ranch_follow(self):
        """Which player Amu follows between finding the note and the exposure: the one who led the
        way, or the other one when that player is not on the ranch.
        """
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
            z, x, y = RANCH, *(self.ranch_beside if self.ranch_stay else HERDER_OUTSIDE)
        elif self.ranch_follow() is not None:
            # He is following a player (trip.escorts, drawn by the client), so nobody is at his
            # post.
            z, x, y = -1, *person.inside[1:]
        else:
            z, x, y = person.inside
        person.z, person.pos = z, center(x, y)
        person.waypoints.clear()
        person.moving = False
        return True

    def sees_ranch_call(self, i):
        return self.players[i]['region'] == RANCH and dist(self.players[i]['pos'], center(*RUN_FROM)) < CALL_NEAR

    def ranch_call(self):
        """First visit to the ranch: someone waves, once he is in sight. The scene plays once, for
        whoever is there.
        """
        if CHOICE in self.flags or not self.ranch_visible(FRAUD):
            return
        for i in ([0] if self.solo else [0, 1]):
            p = self.players[i]
            if (self.sees_ranch_call(i) and CALL not in self.seen[i] and not self.busy(i)
                and not p.get('ride')):  # not in the saddle, nor while getting off
                # A friend far off or on another map hears it when they come by (field/both.py).
                for seat in [i]+[j for j in self.team(i)[1:] if CALL not in self.seen[j]
                                 and (self.offline[j] or self.players[j]['region'] != RANCH)]:
                    self.seen[seat][CALL] = 1
                    self.record(seat, '有人在牧场里着急地喊人，脚边趴着一只叫不醒的小羊。')
                self.want_save = True
                self.tide_open(i, CALL)
                self.mate_joins(p['pos'], center(*RUN_FROM))

    def ranch_met(self, i, key):
        """Whoever walked straight up to him needs no waving."""
        if key == FRAUD:
            self.seen[i][CALL] = 1
            self.note_read(i, CALL)
            self.mate_joins(center(*RUN_FROM))
            self.ranch_room()
        elif key == SHEEP and FRAUD in self.flags and PARASOL not in self.flags:
            self.flags[PARASOL] = '1'
            self.ranch_record('小卷头顶撑着一把小纸伞。阿牧说不是他的。')
        elif key == SHEEP and FRAUD in self.flags:
            about = (self.farm_time(), self.sky in RAIN, self.life.day(self.now))
            self.ranch_naps = (about, self.ranch_naps[1]+1 if about == self.ranch_naps[0] else 0)

    def ranch_room(self):
        """Amu stands beside the lamb where he and the trainers do not hide each other. He stays where
        he is as long as that place is free."""
        stand = [self.paths[n][0] if self.paths[n] else p['pos'] for n, p in enumerate(self.players)
                 if p['region'] == RANCH]
        self.ranch_beside = next((
            c for deep in (MARK_DEEP, FACE_DEEP) for c in (self.ranch_beside, *HERDER_PLACES)
            if all(abs(x-center(*c)[0]) >= FACE_WIDE or abs(y-center(*c)[1]) >= deep for x, y in stand)),
            self.ranch_beside)

    def ranch_shares(self, i):
        """What A'Xiang can take, by seat: 80 in all, or everything below that. Two trainers who
        decide together pay half each, and one makes up for the other's short purse.
        """
        coins = [max(0, n) for n in self.life.coins]
        shares = [0, 0]
        j = self.company(i)
        if j is None:
            shares[i] = min(FEE, coins[i])
            return shares
        total = min(FEE, sum(coins))
        shares[j] = max(min(total//2, coins[j]), total-coins[i])
        shares[i] = total-shares[j]
        return shares

    def ranch_paid(self):
        """Coins handed over, by seat. Old saves without this entry always paid the full 80."""
        payer, paid = self.flags.get(CHOICE), self.flags.get(PAID, str(FEE))
        if payer == TOGETHER:
            return [int(n) for n in paid.split(',')]
        return [int(paid) if payer == str(seat) else 0 for seat in range(2)]

    def ranch_choose(self, i, cmd):
        if cmd == 'pay':
            shares = self.ranch_shares(i)
            total = sum(shares)
            if not total:
                return
            alone = self.company(i) is None
            self.flags[CHOICE] = str(i) if alone else TOGETHER
            self.flags[PAID] = str(total) if alone else ','.join(map(str, shares))
            for seat in self.team(i):
                self.life.coins[seat] -= shares[seat]
            perform(self, 'pay', seats=[n > 0 for n in shares])
            thanks = ('阿响', '够了够了！真是大好人，我这就去买药。')
            if alone:
                self.tell(i, (('旁白', say('{name}数出 {price} 金币，交给阿响。钱袋里还剩 {left} 金币。',
                                        name=self.players[i].get('name') or '你', price=total,
                                        left=self.life.coins[i])), thanks, *cast(self, i, PAID_ROWS)), '阿响')
            else:
                self.tell(i, (('旁白', say('你们凑了 {total} 金币，交给阿响。', total=total)),
                              *(('旁白', say('{name}出了 {price} 金币，还剩 {left} 金币。',
                                            name=self.partner_name(1-seat), price=shares[seat],
                                            left=self.life.coins[seat])) for seat in (0, 1)),
                              thanks, *cast(self, i, PAID_ROWS)), '阿响')
        else:
            self.flags[CHOICE] = 'refused'
        self.ranch_herder_post(self.life.residents[HERDER])
        self.ranch_record('去牧人小屋查查阿响的话。')
        if self.flags[CHOICE] == 'refused':
            self.tide_open(i, FRAUD)

    def ranch_evidence(self, i):
        if not self.tide_story['active'] or CHOICE not in self.flags or FRAUD in self.flags:
            return False
        if EVIDENCE not in self.flags:
            self.flags[EVIDENCE] = '羊铃的纸条和阿牧的证词'
            self.flags[LEAD] = str(i)
            self.ranch_record('在牧人小屋找到羊铃的纸条。阿牧说小卷只是在打盹。')
            self.ranch_clue = self.ticket+1  # the panel opened next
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
                    (('A', say('等等。羊回去了，买药的 {paid} 金币也该还了。',
                             paid=sum(self.ranch_paid())), 'axiang:shock lamb:wake'),
                     ('阿响', '话不能这么说！我在草地上守了半天，辛苦费总得有吧？',
                      'axiang:block xiaomang:sigh lamb:wake'))
                    if paid else
                    (('A', '把路让开，让阿牧带它回家。', 'axiang:shock lamb:wake'),
                     ('阿响', '我、我那是替他看羊！看羊懂不懂？',
                      'axiang:block xiaomang:sigh lamb:wake'))
                )
                fresh, lost = self.told_long(i, 'ranch_expose', ticket), self.flags.get(LOST)
                rows = (EXPOSE if fresh else ()) + dispute + (
                    ('A', '少来这套。打一场，输了就老实认账！', 'axiang:cheer xiaomang:sigh lamb:wake'),)
                if lost:
                    rows = (EXPOSED if fresh else ()) + (AGAIN if lost == 'lost' else (AGAIN_LEFT,)+AGAIN[1:])
                if FRAUD not in self.busy_sites and FRAUD not in self.flags:
                    buttons = self.fight_buttons(i)
            elif CHOICE in self.flags:
                rows = (PAID_ROWS if self.flags[CHOICE] != 'refused' else
                        (('阿响', '行行行，去吧去吧，快去快回啊。门真锁着，白跑一趟可别怨我。'),
                         ('B', '我去看看那扇门是不是真的锁了。')))
            else:
                rows = OFFER if self.told_long(i, 'ranch_offer', ticket) else OFFER_AGAIN
                shares = self.ranch_shares(i)
                price = sum(shares)
                if price and self.company(i) is not None:
                    buttons.append(['pay', say('每人出 {price} 金币', price=shares[0])
                                    if shares[0] == shares[1]
                                    else say('一起凑 {price} 金币给他', price=price)])
                elif price:
                    buttons.append(['pay', say('给他 {price} 金币', price=price) if price == FEE
                                    else say('把身上的 {price} 金币全给他', price=price)])
                buttons.append(['refuse', '先去牧人小屋看看'])
        elif key == EVIDENCE:
            title = '羊铃'
            rows = (('旁白', ROOMS[HUT-OUTDOORS][6]),) + CLUE
            away = self.ranch_follow() is not None and ticket != self.ranch_clue
            if away and not self.heard_long(i, 'ranch_clue'):
                # Amu is out with the friend: the note, and what he said, without him.
                rows = (rows[0], ('B', '棉花还塞在铃里。纸条是阿牧写的，小卷只是在打盹，外头那个人说的不对。'),
                        ('A', '阿牧在外头等着呢。走吧。'))
            elif away or not self.told_long(i, 'ranch_clue', ticket):
                rows = (('旁白', '阿牧的纸条还塞在羊铃里，怕铃声吵醒小卷。'),
                        ('B', '阿牧在外头等着呢。走吧。') if self.ranch_follow() is not None else
                        ('阿牧', '梳子放好了。走，看看小卷去。'))
        elif key == RETURN:
            title = '牧场 · 小羊回家'
            paid = self.flags[CHOICE] != 'refused'
            rows = (
                ('小芒', '够了，阿响。把钱还给人家。' if paid else '够了，阿响。咱们走吧。',
                 'xiaomang:show axiang:beg lamb:up'),
                ('旁白', '阿响退回金币，和小芒一道离开牧场。' if paid else '阿响收起精灵球，和小芒一道离开牧场。',
                 'lamb:up'),
                ('阿牧', '你看，它又睡着了。打了一架，它也没觉得怎么样。', 'lamb:rest look:lamb'),
                ('阿牧', '小穗的面粉总算送到了。听说是你们让卡比兽挪开的？我刚烤好面包，带上几块。' if 'road' in self.flags else
                         '多亏你们跟我跑这一趟。我刚烤好面包，带上几块。'),
                ('阿牧', '这只香囊也拿着。小卷睡觉时我就挂在它旁边，好斗的伙伴闻到了，就不会扑过来。'),
                ('A', '下次再碰到他们，我得先问一句，药叫什么。'),
                ('B', '还有，羊叫什么。'),
                ('B', '对了，去星落湖的话，往东走芦苇径。' if self.order_badge('wind') else
                      '对了，屋顶转着风车的那座大谷仓，就是牧风道馆。'),
            )
        elif key == CALL:
            title, rows = '牧场里的喊声', CALLING
        else:
            title, rows = '小卷', self.ranch_nap(i, ticket)
        return staged_panel(self, i, dict(ticket=ticket, id=key, title=title, buttons=buttons,
                                       form='mareep' if key == SHEEP else '', level=0), rows)

    def ranch_nap(self, i, ticket):
        """The lamb asleep, before and after it is back with Amu."""
        rain, when = self.sky in RAIN, self.farm_time()
        if FRAUD not in self.flags:
            if LOST in self.flags:
                return (('旁白', '小卷醒着，眼睛睁得圆圆的，一直朝阿牧那边看。', 'lamb:wake'),)
            shade = '替它挡着雨' if rain else '替它挡着夜里的露水' if when == 'night' else '正好挡住太阳'
            return (('旁白', say('咩利羊趴在草里打盹，尾巴尖轻轻一闪。头顶斜斜地撑着一把小纸伞，{shade}。', shade=shade),
                     'lamb:ear'),)
        if self.told_long(i, 'ranch_parasol', ticket):
            return (('旁白', '小卷睡得正香，尾巴轻轻地抖。那把小纸伞还撑在它头顶。', 'lamb:ear'),
                    ('阿牧', '这把伞不是我的。我去梳毛的时候还没有呢，也不知道是谁给它撑上的。'),
                    ('B', '……那两个人里，有一个好像怕它淋着晒着。'))
        rows = ['梳好的毛，一觉又睡乱了。没事，明天接着梳。', '嘘。它梦里也在嚼草，你听。',
                '叫别的都不醒，叫吃草就醒。随我。']
        if self.flags.get('farm_blanket') == 'lamb':
            rows.append('它现在去哪儿都拖着那条毯子。棉婆婆看见了，笑得直揉眼睛。')
        first = self.life.day(self.now) % len(rows)
        rows = rows[first:]+rows[:first]
        # What only fits now comes first; whoever stays hears the rest.
        if rain:
            rows.insert(0, '下着雨也睡得着。幸好有这把伞，也不知道该谢谁。')
        elif when == 'home':
            rows.insert(0, '别的都自己走回家。它要人抱。……不重，就是毛多。')
        elif when == 'night':
            rows.insert(0, '铃铛里塞了棉花，它们睡得可沉了。你们也早点睡。')
        return (('旁白', '小卷翻了个身，把半张脸埋进草里。', 'lamb:ear'),
                ('阿牧', rows[self.ranch_naps[1] % len(rows)]))

    def ranch_resolve(self, i, key, cmd):
        if key != FRAUD or not self.ranch_visible(key):
            return
        spot = self.nearest(i, key)
        if not spot or dist(self.players[i]['pos'], center(spot['x'], spot['y'])) > 46:
            return
        if cmd in ('pay', 'refuse') and CHOICE not in self.flags:
            self.ranch_choose(i, cmd)
        elif cmd in ('fight', 'coop') and EVIDENCE in self.flags:
            self.story_fight(i, key, cmd == 'coop')

    def ranch_won(self, seats):
        if FRAUD in self.flags or EVIDENCE not in self.flags:
            return
        self.flags[FRAUD] = '拆穿了假牧羊人，小卷回到阿牧身边。'
        self.ranch_run, self.ranch_stay = dict(start=None, seats=tuple(seats)), True
        self.ranch_room()
        back = self.ranch_paid()
        for seat in ([0] if self.solo else [0, 1]):
            note, paid = '', back[seat]
            if paid:
                self.life.coins[seat] += paid
                self.record(seat, say('阿响退回了你付的 {paid} 金币。', paid=paid))
                note = say('退回 {paid} 金币。', paid=paid)
            # Each player gets the gift; what does not fit into the bag becomes coins (stow).
            gift = listing(self.stow(seat, item, qty) for item, qty in GIFT)
            self.record(seat, say('阿牧的谢礼：{gift}。', gift=gift))
            self.big(seat, note+say('阿牧的谢礼：{gift}', gift=gift))
        self.ranch_herder_post(self.life.residents[HERDER])
        self.ranch_record(self.flags[FRAUD])
        for seat in ([0] if self.solo else [0, 1]):
            fought = seat in seats and self.results[seat]
            if fought:
                fought['ranchStory'] = True
            # Until told, also after a restart. A friend on the ranch may be busy when the other hears it.
            if fought or self.players[seat]['region'] == RANCH:
                self.seen[seat][RETURN] = 'due'

    def ranch_place(self, point):
        key = point['id']
        if not self.ranch_visible(key) and not (key == FRAUD and self.ranch_run):
            return None
        if key == SHEEP:
            point['blanket'] = self.flags.get('farm_blanket') == 'lamb'
            point['back'] = FRAUD in self.flags
            # Also right after the battle, until Amu says that it fell asleep again (lamb:rest).
            point['awake'] = LOST in self.flags and FRAUD not in self.flags or self.ranch_winning()
            point['verb'] = '看看它'
            self.farm_waits(point)
            if FRAUD in self.flags and not self.ranch_stay:
                point.update(x=SHEEP_HOME[0], y=SHEEP_HOME[1])
            return None if self.settled(point) else point
        # call: an exclamation mark over his head while he has something to say.
        point.update(kind='story', form='', trainer=8,
                     call=FRAUD not in self.flags and
                     (CHOICE not in self.flags or EVIDENCE in self.flags))
        point['verb'] = '对话'
        point['before'] = True  # nobody walks behind him, where his head hides them
        # For the client: what he does while nobody talks to him.
        point['mood'] = ('caught' if FRAUD in self.flags or EVIDENCE in self.flags else
                         'paid' if self.flags.get(CHOICE, 'refused') != 'refused' else
                         'refused' if CHOICE in self.flags else 'calling')
        flee = self.ranch_running()
        if flee:
            point['flee'] = flee
        return point

    def ranch_talk(self, i, resident):
        """Amu wonders about the parasol once; after that he has his own words for every day
        (ranch_lines.py), and Xiaojuan is right beside him."""
        if resident != HERDER or FRAUD not in self.flags or PARASOL in self.flags:
            return False
        self.tide_open(i, SHEEP)
        self.ranch_met(i, SHEEP)
        return True

    def ranch_visit(self, i, key, s):
        if not s or key != FRAUD or FRAUD not in self.flags:
            return False
        self.notice(i, '阿响和小芒头也不回地跑了。')
        return True

    def ranch_goal(self, home):
        if home != RANCH:
            return None
        if CHOICE not in self.flags or FRAUD in self.flags:  # not in the middle of the other matter
            wool = self.farm_goal()
            if wool:
                return wool
        if not self.ranch_visible(FRAUD):
            return None
        return EVIDENCE if CHOICE in self.flags and EVIDENCE not in self.flags else FRAUD

    def ranch_goal_location(self, i, key):
        """The journal says no more than this trainer knows by now."""
        if key == EVIDENCE:
            x, y = MAPS[HUT]['inspect']
            inside = self.players[i]['region'] == HUT
            return dict(id=EVIDENCE, name='牧人小屋', z=HUT, x=x, y=y,
                        next='门没锁。架子上挂着一只羊铃，铃里好像塞着什么。过去看看。' if inside else
                        '阿响说小屋的门锁着，羊也叫不醒。去看看是不是真的。')
        if key == FRAUD:
            if EVIDENCE in self.flags:
                name, hint = '守着小羊的阿响', '阿牧说小卷只是在打盹。带他回草地上，找阿响当面问清楚。'
            elif FRAUD in self.seen[i] or CHOICE in self.flags:
                name, hint = '叫不醒的小羊', '小羊还趴在草里。阿响等着你们回话。'
            elif CALL in self.seen[i]:
                name, hint = '有人在喊', '草地上有人守着一只小羊，喊得很急。过去看看。'
            else:
                name, hint = '牧场', '第一次来牧场。沿着路往里走走，看看这儿都有谁。'
            return dict(id=FRAUD, name=name, z=RANCH, x=SPOTS[FRAUD]['x'], y=SPOTS[FRAUD]['y'], next=hint)
        return None


# Character cards (format in people.py).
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
        (CHOICE, ('0', '1', TOGETHER), '拿走了我们的“药钱”。'),
        (CHOICE, 'refused', '想骗我们的“药钱”，没骗成。'),
        (FRAUD, '被我们拆穿，头也不回地跑出了牧场。'),
    ]),
    'xiaomang': dict(name='小芒', look=22, zone=RANCH, line='够了，阿响。', moments=[
        (FRAUD, '人家主人来了，是小芒先开口，让阿响把小羊还回去。'),
        (PARASOL, '小卷头顶那把小纸伞，大概是小芒撑的。伞留下了。'),
    ]),
}


def register(places):
    places.spot(FRAUD, RANCH, 33, 29, '阿响', 'gym_staff', 'zubat', 6, prize=0)
    places.spot(SHEEP, RANCH, 33, 32, '小卷', 'clue', 'mareep')


ROPE_POSTS = {(61, y) for y in (23, 24, 25, 26)}  # the rope across the road east, rope() in ranch_motion.js


def after_battle(field, trial, outcome):
    if trial.site['id'] == FRAUD and outcome == 'A':
        field.ranch_won(trial.seats)
    elif trial.site['id'] == FRAUD and outcome in ('B', 'draw', 'retreat'):
        field.flags[LOST] = 'left' if outcome == 'retreat' else 'lost'
        field.want_save = True


def result_closed(field, i, value):
    field.ranch_flee()
    if field.seen[i].get(RETURN) != 1:  # or they hear it together with the friend
        field.ranch_told(i)


def escort(field):
    """Amu walks along; a person is written as '@look'."""
    seat = field.ranch_follow()
    return None if seat is None else ['@'+str(HERDER_LOOK), seat]


def amu_again(field, i):
    """The talk in the hut opens again for whoever lost the connection: Amu is in it, as before."""
    field.ranch_clue = field.panel[i][1]


def thanked(field, i):
    """The thanks came back by themselves after a lost connection, so they are no longer due."""
    field.seen[i][RETURN] = 1


EPISODE = Episode(
    'ranch', RanchStory,
    register=register,
    places=frozenset({FRAUD, SHEEP}),
    talks=frozenset(STORY),
    once={
        EVIDENCE: Once(first=lambda f, i, ticket: 'ranch_clue' in f.tells_long(ticket),
                       still=lambda f, i: FRAUD not in f.flags, ready=amu_again),
        RETURN: Once(still=lambda f, i: FRAUD in f.flags and CHOICE in f.flags, mark='ranchStory',
                     ready=thanked),
        # He waves at whoever can see him.
        CALL: Once(still=lambda f, i: f.ranch_visible(FRAUD) and CHOICE not in f.flags,
                   near=lambda f, i: f.sees_ranch_call(i)),
    },
    again={
        FRAUD: 'he stands there until he is beaten',
        SHEEP: 'Amu tells it whenever he is asked',
    },
    told={
        'ranch_offer': lambda f, i: CHOICE in f.flags,
        'ranch_clue': lambda f, i: EVIDENCE in f.flags,
        'ranch_expose': lambda f, i: LOST in f.flags or FRAUD in f.flags,
        'ranch_parasol': lambda f, i: PARASOL in f.flags,
    },
    point=lambda f, point: f.ranch_place(point),
    visit=lambda f, i, key, s: f.ranch_visit(i, key, s),
    touch=lambda f, i, key: f.farm_cover(i, key),
    panel=lambda f, i, key, ticket: f.ranch_point(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.ranch_resolve(i, key, cmd),
    search=lambda f, i, room: room == HUT and f.ranch_evidence(i),
    talk=lambda f, i, resident: f.ranch_talk(i, resident),
    start=lambda f: f.init_ranch(),
    tick_first=lambda f: f.tick_ranch(),
    after_battle=after_battle,
    results={'ranchStory': result_closed},
    opens=lambda f: OPENED if FRAUD in f.flags else set(),
    walls=lambda f, z: ROPE_POSTS if z == RANCH and not f.gate_open(RANCH, Z('starfall_lake')) else (),
    opened=lambda f, i, key: f.ranch_met(i, key),
    view=lambda f, i, z: ranch_stage.view(f, z),
    playing=ranch_stage.playing,
    hush=ranch_stage.hush,
    posts=lambda f, resident: f.ranch_herder_post(resident),
    escort=escort,
    goal=lambda f, i, home: f.ranch_goal(home),
    goal_location=lambda f, i, key: f.ranch_goal_location(i, key),
    cards=CARDS)
