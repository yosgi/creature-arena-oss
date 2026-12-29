"""What the people at the broken bridge say, their buttons, and the vote about Machamp."""
from math import dist

from creatures.field_data import FORMS
from field.awake import ask_once_more, has_a_say, once_more, overruled, tell_overruled
from field.dialogue import JOINT
from i18n import listing, say
from stories.dragon_photo import PHOTO_FLAG
from stories.north_data import (ARON, BIRD, CARVE, CARVING, CHOICE, DAY, ENDING, EVENING, ENDINGS, GO, HOW, LOGS, MACHAMP, MEET, MEET_ALL,
                                MEET_LINES, MOM, MUBO, NEARBY, NEED, NEST, NUAN, PETS, QIU, SHEEP, SNOW, SOUP, SOUP_LINES,
                                SOUTH, SPOT_KEYS, STAY, STUMP, TANG, TIE, TOLD, TOLD_DRAWN, TOLD_KNOWN, TOLD_LINES, TOLD_NEW, WIND)
from stories.school import NORTH as DRAWN  # on the blackboard they saw somebody walk north
from world.places import SPOTS
from world.regions import center

JOINT[SOUP] = (GO, STAY)


class NorthTalks:
    """Mixed into NorthStory."""

    def north_panel(self, i, key, ticket):
        title, rows, buttons, form = SPOTS[key]['name'] if key in SPOTS else '北风山', (), [], ''
        at = 'soup' if self.north_supper() else self.north_step()
        done, mate = at == 'done', self.partner_name(i)
        gone, days = self.north_gone(), self.north_days()
        said = self.seen[i].get('north_more') == [key, at]
        alone = None

        def ask():
            if not said:
                buttons.append(['more', '再聊聊'])
        if key == MEET:
            title, rows = '断桥', MEET_LINES if self.north_missing() else MEET_ALL
            alone = (*MEET_LINES[:-1], ('*', '我去借。先去哪家都行。')) if self.north_missing() else None
        elif key == TOLD:
            title = '桥柱上的灯塔'
            last = TOLD_KNOWN if PHOTO_FLAG in self.flags else TOLD_DRAWN if DRAWN in self.flags else TOLD_NEW
            rows, alone = (*TOLD_LINES, ('A', last)), (*TOLD_LINES, ('*', last))
        elif key == ENDING:
            title = '小棠家的院子' if self.north_evening() else '怪力'  # it may also be asked days later
            rows = ENDINGS[self.flags.get(CHOICE, STAY)]
            form = 'machamp'
        elif key == MUBO:
            if at == 'gather':
                left = [NEED[k] for k in self.north_missing()]
                if left and said:
                    rows = (('木伯', '桥断了九天，她就堆了九个。这山上啊，少一座桥，就多一家人站在对岸。'),)
                elif left:
                    rows = (('木伯', say('还差{names}。羊圈在西边，打铁铺在东边，茶棚在南边。', names=listing(left))),)
                else:
                    rows = (('木伯', '都借来啦？快，老伙计等不及了。'),)
                buttons.append(['warm', '帮他搓搓手'])
                if left:
                    ask()
            elif done:
                if gone and self.north_folk_of(MUBO)['doing'] != 'post' and not said:
                    rows = (('木伯', '老伙计，胳膊上的头巾还系着呢。路上没淘气吧？'),
                            ('木伯', say('怪力跟着你们，我放心。今天是第{n}个雪人。', n=self.north_snowmen())))
                    ask()
                else:
                    rows = self.page(ticket, lambda: self.north_says(i, key))
            elif at in ('soup', 'walk'):
                rows = self.page(ticket, lambda: self.north_says(i, key))
            else:
                rows = {'rope': (('木伯', '看准了力道再抛，别急。嘿——哟——'),),
                        'bird': (('木伯', '那只大鸟，叼着绳头不肯松。你们去看看吧。'),),
                        'beam': (('木伯', '左边高啦——右边高啦——稳住，稳住！'),),
                        'nail': (('木伯', '你一锤，我一锤。年轻的时候，我和她爸就是这么敲的。'),)}.get(at, ())
        elif key == TANG:
            if done:
                rows = ((('小棠', '你们回来啦！我给你们俩也各堆了一个，头发一模一样！' if self.north_pair() else
                          '你回来啦！我给你也堆了一个，头发一模一样！'),) if days and not said else
                        self.page(ticket, lambda: self.north_says(i, key)))
                if days:
                    ask()
                buttons.append(['ball', '一起堆雪人'])
            elif at in ('soup', 'walk'):
                rows = self.page(ticket, lambda: self.north_says(i, key))
            elif at == 'gather':
                rows = (('小棠', '你是从那边绕过来的？那条路好陡，爷爷走不了的。'),)
                if 'north_ball' not in self.seen[i]:
                    rows += (('小棠', '这个给你！捏得最圆的一个。'),)
                    buttons.append(['ball', '接过雪球'])
                else:
                    rows += (('小棠', '你帮我跟爷爷说，我不冷。'),)
            else:
                rows = (('小棠', '我来接绳子！我力气可大了！' if at == 'rope' else '爷爷——！桥要好了——！'),)
        elif key == QIU:
            if at in ('nail', 'soup', 'done'):
                rows = self.page(ticket, lambda: self.north_says(i, key))
            elif QIU in self.flags:
                rows = ((('秋嫂', '三只都回来啦？绳子拿去，这是羊毛搓的，结实。'),) if at == 'gather' else
                        (('秋嫂', '桥上那根绳子还结实吧？它们仨现在一听见你的脚步声，就挤到栅栏边上来。'),))
            else:
                rows = (('秋嫂', '绳子？桥头那个老头，天天念叨着要。' if 'north_met' not in self.flags else '绳子有，羊毛搓的。'),
                        ('秋嫂', '可是风把栅栏吹倒了，三只羊都跑进了雪地里。'),
                        ('秋嫂', say('人一走近，它们就往反方向跑。你在后头赶，让{mate}守着圈门。门别开太久。',
                                   mate=(FORMS[self.players[i]['lead']]
                                         if len(self.north_crew()) < 2 else mate))),
                        )
        elif key == TIE:
            if at in ('nail', 'soup', 'done'):
                rows = self.page(ticket, lambda: self.north_says(i, key))
            elif TIE in self.flags:
                rows = ((('铁叔', '好家伙，吃了我一冬天的钉子！……算了，留下来吧，正好帮我试铁。'),
                         ('铁叔', '钉子你们拿去，还热乎着呢。')) if at == 'gather' else
                        (('铁叔', '它啃过的铁，都是好铁。没啃的，我得回炉。'),))
            elif self.north_trail() == 6:
                form = 'aron'
                rows = (('旁白', '可可多拉从你身后探出头，打了个嗝，又掉出一颗钉子。'), ('铁叔', '……就是你啊？'))
                buttons.append(['back', '钉子都在这儿了'])
            elif self.north_trail() > 1:
                rows = (('铁叔', '顺着它啃过的东西找。能啃铁锅的，牙口可不小。'),)
            else:
                rows = (('铁叔', '一夜之间，钉子全没了！连勺子都给啃了。'), ('铁叔', '地上就剩一排小脚印，往南边去了。'))
        elif key == NUAN:
            if at in ('nail', 'soup', 'done'):
                rows = self.page(ticket, lambda: self.north_says(i, key))
            elif NUAN in self.flags:
                rows = ((('暖婆婆', '冻坏了吧？先喝口热的再走，桥又不会跑。'),
                         ('旁白', '暖婆婆拆下茶棚的旧横梁。三只毽子草挤在茶壶旁边，打起了瞌睡。')) if at == 'gather' else
                        (('暖婆婆', '今天的汤里有你们爱吃的。坐，坐。'),))
            else:
                left = 3-len(self.north_homed())
                rows = (('暖婆婆', '横梁拆给你们没问题。可我那几只毽子草给风吹到西边坡上去了。' if left == 3 else
                         '横梁拆给你们没问题。可我那两只毽子草还在西边坡上吹风呢。' if left == 2 else
                         '横梁拆给你们没问题。就剩最后一只毽子草，还在西边坡上吹风呢。'),
                         ('暖婆婆', '雪一斜着飘，就是要起风了。站到它前头，替它挡一挡。'))
        elif key == MACHAMP:
            form = 'machamp'
            if at == 'gather':
                left = [NEED[k] for k in self.north_missing()]
                if left:
                    rows = (('旁白', say('怪力抱着木头，冲你点点头。材料还差{names}。', names=listing(left))),)
                    buttons.append(['pat', '拍拍它的胳膊'])
                else:
                    rows = (('旁白', '绳子、铁钉、横梁都齐了。怪力高兴得秀了秀肌肉。'),
                            ('木伯', '一个在这边抛绳，一个去对岸接。'))
                    buttons.append(['begin', '开始搭桥'])
            elif not done:
                rows = (('旁白', {'rope': '怪力攥着绳子的另一头，朝对岸看。', 'bird': '怪力指指雪地上的盔甲鸟，急得四只手乱挥。',
                                'beam': '怪力扛着横梁，等着两边的人。', 'nail': '怪力扶着木板，把手指小心地挪开了一点。'}.get(at, '桥搭好了。')),)
                if at in HOW:
                    rows += (('木伯', HOW[at]),)
            else:
                rows = (('旁白', '怪力背着空椅子，等着接木伯。看见你，它高兴得直晃。'),)
                buttons.append(['pat', '拍拍它的胳膊'])
                if MACHAMP not in self.busy_sites:
                    ways = [['coop', '两个人一起上' if not (self.solo or self.offline[1-i])
                             else '和同伴一起上'], ['fight', '比比力气']]
                    buttons += ways[::-1] if self.solo else ways
                    buttons.append(['join', '邀请它一起走'])
        elif key == BIRD:
            form = 'skarmory'
            if key in self.busy_sites:
                rows = (('旁白', say('{mate}正在和盔甲鸟抢绳子。', mate=mate)),)
            else:
                rows = (('旁白', '盔甲鸟踩着绳头，张开翅膀，不让人靠近。'),)
                if self.n_losses:
                    rows += (('旁白', '它也喘着气，翅膀垂下来了一点。'),)
                buttons = self.fight_buttons(i)
                if self.solo:
                    buttons.reverse()
                if len(self.kept(i)) > 1 and self.party[i] != self.suggested(i, key):
                    buttons.append(['recommend', '推荐编队'])
        elif key == NEST:
            form = 'skarmory'
            rows = (('旁白', '三只小鸟张着嘴。盔甲鸟落下来，挨个喂了一口，朝你点了点头。'),)
        elif key == CARVE:
            title, rows = '桥柱上的灯塔', (('旁白', CARVING),)
        elif key == STUMP:
            rows = (('旁白', '老树桩，桌面大小，磨得滑溜溜的。两边各有一个手肘压出来的坑。'),)
        elif key == MOM:
            rows = self.page(ticket, lambda: self.north_says(i, key))
        elif key == SNOW:
            rows = (('旁白', say('一排雪人，一共{n}个。', n=self.north_snowmen())
                     + ('最边上两个，戴着你们俩的头发和帽子。' if done and days else
                        '每一个都朝着山谷对面。' if not done else '最大的那个，围着木伯的围巾。')),)
        elif key == SHEEP:
            form, rows = 'mareep', (('旁白', '三只咩利羊挤到栅栏边，把脑袋往你手底下拱。'),)
            buttons.append(['pet', '摸摸它'])
        elif key == ARON:
            form, rows = 'aron', (('旁白', '可可多拉趴在铁砧旁边，盯着你的口袋。'),)
            buttons.append(['spoon', '喂它一把铁勺'])
        elif key == PETS:
            form, rows = 'hoppip', (('旁白', '毽子草在茶壶的热气里一上一下地飘。'),)
            buttons.append(['twirl', '轻轻托一下'])
        elif key == SOUP:
            title, rows, form = '小棠家的院子', SOUP_LINES, 'machamp'
            vote = None if self.solo else self.n_votes.get(1-i)  # also of a friend who is gone: it is why we ask once more
            if vote:
                rows = (('旁白', say('{mate}想带怪力一起走。' if vote == GO
                                     else '{mate}想让怪力留下来陪木伯。', mate=mate)),)+once_more(self, i, SOUP)
            buttons = [[GO, '一起走'], [STAY, '留下来陪木伯']]
        return self.story_panel(dict(ticket=ticket, id=key, title=title, text=self.tide_lines(self.cast_lines(i, rows, alone, ticket=ticket)),
                                     buttons=buttons, form=form, level=0))

    def north_pair(self):
        """With both online, they decide together whether Machamp comes along."""
        return not self.solo and not any(self.offline)

    def north_resolve(self, i, key, cmd):
        p = self.players[i]
        if key not in SPOT_KEYS or p['region'] != WIND or not self.north_visible(key):
            return
        s = self.north_point(dict(SPOTS[key]))
        if dist(p['pos'], center(s['x'], s['y'])) > 60:
            return
        at = self.north_step()
        here = center(s['x'], s['y'])
        if cmd == 'more':
            self.seen[i]['north_more'] = [key, at]
            self.tide_open(i, key)
        elif cmd == 'warm':
            self.north_pop('heart', here)
            self.share(i, '木伯的手暖和了一点。他朝对岸看了看，把背挺直了。')
        elif cmd == 'pat':
            self.north_pop('flex', here)
        elif cmd == 'ball':
            self.north_pop('snow', here)
            for seat in self.witnesses(i):
                if 'north_ball' not in self.seen[seat]:
                    self.seen[seat]['north_ball'] = 1
                    self.keep(seat, 'north_ball', '小棠的雪球', '捏得圆圆的，一直没舍得扔。她说，等桥好了再打雪仗。')
                    self.big(seat, '收下了小棠的雪球，夹进了纪念册。')
        elif cmd in ('pet', 'twirl', 'spoon'):
            self.north_pop({'pet': 'baa', 'twirl': 'spin', 'spoon': 'burp2'}[cmd], here)
            if cmd == 'spoon':
                self.share(i, '咔嚓，咔嚓。嗝——掉出来一颗钉子。铁叔捡起来，放回了盒子里。')
        elif cmd == 'back' and key == TIE and self.north_trail() == 6:
            self.north_give(TIE, here, 420)
        elif cmd == 'begin' and key == MACHAMP:
            if at != 'gather' or self.north_missing():
                return
            self.north_rope_reset()
            self.north_go('rope')
            for j in self.north_crew(SOUTH, NEARBY):
                self.notice(j, '站在桥头，看准力道抛绳！对岸有伙伴接着，想自己接，就从西边的小路绕过去。')
        elif cmd in ('fight', 'coop') and key in (BIRD, MACHAMP):
            if key == MACHAMP and (at != 'done' or self.north_gone()):
                return
            self.story_fight(i, key, cmd == 'coop')
        elif cmd == 'recommend' and key == BIRD:
            team = self.suggested(i, key)
            self.party[i][:] = team
            self.manage(i, ['lead', team[0]])
            self.notice(i, say('已调整编队，首发{mon}。', mon=FORMS[p['lead']]))
            self.inspect(i, key)
        elif cmd == 'join' and key == MACHAMP and at == 'done':
            self.north_join(i)
        elif cmd in (GO, STAY) and key == SOUP:
            self.north_vote(i, cmd)

    def north_vote(self, i, cmd):
        self.n_votes[i] = cmd
        if has_a_say(self, i) and self.n_votes.get(1-i) != cmd and not self.agreed:
            self.notice(1-i, say('{name}想带怪力一起走，去汤桌那儿商量一下吧。' if cmd == GO else
                                 '{name}想让怪力留下来，去汤桌那儿商量一下吧。', name=self.partner_name(1-i)))
            return self.notice(i, '等同伴也选一样的才算数，之前都可以改主意。')
        theirs = self.n_votes.get(1-i)
        if ask_once_more(self, i, SOUP, cmd, theirs):
            return self.north_tell(i, SOUP)
        late = overruled(self, i, cmd, theirs)
        self.n_votes = {}
        self.flags[CHOICE] = cmd
        self.flags[DAY] = self.life.day(self.now)
        self.flags[EVENING] = 1
        self.north_go('done')
        if cmd == GO:
            self.north_join(i, False)
        self.north_record(LOGS[cmd])
        for j in self.north_seats():
            if self.north_free(j) and j in self.north_crew(center(36, 8), 420):
                self.north_tell(j, ENDING)
            elif not (late and j != i):
                self.notice(j, LOGS[cmd])
        if late:
            tell_overruled(self, i, '带怪力一起走' if cmd == GO else '让怪力留下来陪木伯')

    def north_join(self, i, tell=True):
        """Machamp joins both, and each keeps a page about the scarf."""
        if self.shared_story_claimed(MACHAMP):
            return
        self.flags[CHOICE] = GO
        self.join_team(i, MACHAMP, wait=1)
        for seat in self.team(i):
            self.keep(seat, 'north_scarf', '木伯的旧头巾', '系在怪力胳膊上。洗得发白了，还带着一点木屑的味道。')
        self.want_save = True
        if tell:
            self.north_record(LOGS[GO])
            self.north_tell(i, ENDING)
