"""潮汐镇：共同的见面、馆主线索和电龙状态，各自的委托与选择。"""

from copy import deepcopy
from math import dist

from dragon_photo import DRAGON_SPOTS, OLD, PHOTO_FLAG, PHOTO_PANELS, DragonPhoto
from regions import TOWN, Z, center


OPENING = (
    ('B', '终于等到这一天了！我们真的要出去旅行了。'),
    ('A', '我要尽快拿齐八枚徽章，成为最厉害的训练家。'),
    ('B', '你就这么想当冠军？'),
    ('A', '当然。只要变得足够强，就能保护自己的伙伴，也能帮助更多的人。'),
    ('B', '可我们现在也能帮助别人啊。一路上慢慢成长，不也挺好的吗？'),
    ('A', '那我们就看看，谁最后能成为冠军。'),
    ('B', '好啊！到时候可别让我。'),
    ('A', '走吧，先去挑战潮汐道馆！'),
)
QUEST = '乔叔：「灯塔下面那只电龙，已经好几天没有好好吃东西了。我今天得守着灯塔，走不开。能帮我去面包房买三份蜂蜜面包吗？每人三十金币，剩下的就当跑腿费吧。」'
MEET = (
    ('B', '电龙！我们给你带面包来了。'),
    ('旁白', '电龙没有回应，也没有转过头来，只是望着海面。'),
    ('A', '奇怪，它连看都不看一眼。'),
    ('B', '它是不是生病了？'),
    ('A', '馆主海音经常照顾水边的伙伴。也许她知道些什么。'),
    ('B', '那我们去问问她吧。'),
)
REVEAL = (
    ('海音', '恭喜你们，拿到了第一枚徽章。'),
    ('A', '太好了！我们又向冠军迈进了一步。'),
    ('B', '海音馆主，那电龙的事情呢？'),
    ('海音', '它的训练家一周前出海了，到现在还没有回来。从那以后，它就一直坐在灯塔下面，等着主人的船出现。'),
    ('A', '如果我们变得足够强，说不定就能出海帮它寻找主人了。'),
    ('B', '可是它已经好几天没吃东西了。我们现在就能帮它一点忙。'),
    ('A', '……嗯。我们回去看看它吧。'),
)
RETURN = (
    ('B', '电龙，我们知道你在等谁了。'),
    ('A', '我们马上也要出去旅行。如果在外面遇到了你的主人，一定会告诉你。'),
    ('B', '不过，你也要照顾好自己呀。不然等他回来的时候，他会担心的。'),
    ('旁白', '电龙终于转过头，看向你们，轻轻叫了一声。'),
)
GIVE = '电龙闻了闻面包，低下头，慢慢吃了起来。'
KEEP = '两位训练家陪电龙坐了一会儿。电龙轻轻叫了一声，又转过头望向海面。'
LEAVE = (
    ('A', '第一枚徽章已经拿到了。接下来我们去哪里？'),
    ('B', '听说穿过风车草原就能到牧场，那里也有一座道馆。'),
    ('A', '那就出发吧！'),
    ('B', '不知道路上还会遇到什么样的伙伴呢？'),
)
STORY_SPOTS = {'tide_opening', 'tide_quest', 'tide_bakery', 'tide_reveal', 'tide_departure', 'tide_outcome', 'meadow_mill', 'meadow_result'} | PHOTO_PANELS
REWARD = 'fisher'
AMOUNT = 3


class TideStory(DragonPhoto):
    def init_tide_story(self):
        self.tide_story = dict(active=False, met=False, heard=False, accepted=False,
                               deferred=[False, False], choice=[None, None], opening=[False, False],
                               departure=[False, False], photo=None)
        self.init_dragon()

    def start_tide_story(self):
        self.tide_story['active'] = True
        for i in ([0] if self.solo else [0, 1]):
            self.tide_open(i, 'tide_opening')

    def tide_state(self):
        return deepcopy(self.tide_story)

    def load_tide_story(self, value):
        self.init_tide_story()
        if not isinstance(value, dict) or value.get('active') is not True:
            return
        self.tide_story['active'] = True
        for k in ('met', 'heard', 'accepted'):
            self.tide_story[k] = value.get(k) is True
        for k in ('deferred', 'opening', 'departure', 'choice'):
            vals = value.get(k)
            if not isinstance(vals, list) or len(vals) != 2:
                continue
            if k == 'choice':
                self.tide_story[k] = [v if v in ('give', 'keep') else None for v in vals]
            else:
                self.tide_story[k] = [v is True for v in vals]
        self.load_dragon_photo(value)
        self.dragon_away = [True, True]     # 隔了一阵再打开游戏，也算回来看它
        # 已完成的选择直接恢复，不重新消耗或发奖。
        if any(self.tide_story['choice']):
            self.tide_story['accepted'] = True

    def tide_lines(self, rows):
        names = {'A': self.players[0].get('name') or '主角 A',
                 'B': self.players[1].get('name') or '主角 B'}
        return '\n'.join((line if speaker == '旁白' else names.get(speaker, speaker) + '：「' + line + '」')
                         for speaker, line in rows)

    def tide_open(self, i, key):
        self.ticket += 1
        self.panel[i] = (key, self.ticket)
        self.changes[i] += 1

    def tide_seen_gym(self):
        return any(row.get('tide') == '胜利' for row in self.seen[:1 if self.solo else 2])

    def tide_reveal(self, i):
        story = self.tide_story
        if not story['heard']:
            story['heard'] = True
            for seat in ([0] if self.solo else [0, 1]):
                self.record(seat, '海音说：电龙的训练家一周前出海，至今没有回来。')
            self.want_save = True
        self.tide_open(i, 'tide_reveal')

    def tide_talk(self, i, resident):
        if not self.tide_story['active']:
            return False
        if resident == 4:
            self.tide_open(i, 'tide_quest')
            return True
        if resident == 5:
            if 'road' not in self.flags and 'meadow_mill' not in self.flags:
                self.flags['meadow_mill'] = '小穗说，卡比兽挡住了去牧场送面粉的道路。'
                self.record(i, self.flags['meadow_mill'])
                self.want_save = True
            self.tide_open(i, 'meadow_mill')
            return True
        return False

    def tide_point(self, i, key, ticket):
        story = self.tide_story
        title, text, buttons, form, photo = '', '', [], '', None
        count = self.life.bags[i].get('bread', 0)
        choice = story['choice'][i]
        fed = 'give' in story['choice']
        if key == 'tide_opening':
            title, text = '出发的早晨', self.tide_lines(OPENING)
            buttons = [['continue', '开始冒险']]
        elif key == 'tide_quest':
            title = '乔叔'
            if choice:
                text = '「谢谢你来看看它。它还在等船呢。」'
            elif story['accepted']:
                text = '「面包房在镇上东边。给电龙带三份蜂蜜面包吧。」'
            else:
                text = QUEST
                buttons = [['accept', '接受委托 · 每人 30 金币'], ['later', '暂时不帮忙']]
        elif key == 'tide_reveal':
            title, text = '海音 · 电龙的主人', self.tide_lines(REVEAL)
            buttons = [['continue', '继续']]
        elif key == 'tide_departure':
            title, text = '下一站 · 风车草原', self.tide_lines(LEAVE)
            buttons = [['continue', '继续冒险']]
        elif key == 'meadow_mill':
            title = '小穗'
            text = ('「路终于通了！牧场那边今天总算能收到面粉了。谢谢你们。」'
                    if 'road' in self.flags else
                    '「你们也被那只卡比兽挡住了？它平时住在草原上，这两天不知道为什么跑到路上睡觉了。牧场那边还等着我送面粉呢。你们如果能帮忙，就太好了。」')
            text += '\n小穗：「磨坊正南，路边有棵树一直往外吹冷风。穿过去就是雾松林。」'
            buttons = [['continue', '继续']]
        elif key == 'meadow_result':
            title = '通往牧场的路'
            method = self.flags.get('road_method')
            if method == 'fight':
                rows = (('A','太好了！这样小穗就能把面粉送过去了。'), ('B','不过，你看它现在肯定更饿了。'), ('A','那下次路过的时候，再给它带点吃的吧。'))
            elif method == 'bread':
                rows = (('旁白','卡比兽闻到面包的香味，慢慢站起来。'), ('B','原来饿着肚子的时候，它也会不高兴啊。'), ('A','这么大的家伙，一份面包真的够吗？'))
            else:
                rows = (('旁白','卡比兽慢慢睁开眼睛，伸了个懒腰，挪到路边继续睡觉。'), ('B','你看，它自己让开了！'), ('A','没想到一根竹笛就解决了。看来冒险中也得多留意周围的东西。'))
            text = self.tide_lines(rows) + '\n通往牧场的麦田小径和牧场山径开放了。'
            buttons = [['continue', '继续冒险']]
        elif key == 'tide_outcome':
            title = '电龙'
            if choice == 'give':
                text = GIVE + '\n' + self.tide_lines((('B','你看！它终于肯吃东西了！'), ('A','原来我们现在就能帮上忙。'), ('乔叔','太好了。我劝了它好几天，它都不肯吃东西。这件赶海雨衣送给你。以后出去旅行，也能用得上。'))) + '\n获得时装：赶海雨衣'
            else:
                text = KEEP + '\n' + self.tide_lines((('A','接下来的旅途中，我们可能也需要准备一些补给。'), ('B','那以后有机会，再带些东西来看它吧。')))
                if fed:
                    text += '\n电龙已经肯吃东西了，抬头欢迎你。'
            buttons = [['continue', '继续']]
        elif key in PHOTO_PANELS or key == OLD:
            title, text, buttons, photo = self.photo_panel(i, key)
        elif key == 'lamplight':
            title, form = '电龙', 'ampharos'
            if choice:
                if self.dragon_photo():
                    text = self.dragon_greeting()
                else:
                    text = ('电龙已经肯吃东西了，抬头欢迎你。' if fed else
                            '电龙认出了你，轻轻叫了一声，又望向海面。')
                    buttons.append(['photo', '和电龙拍张合照'])
                buttons.append(['pet', '摸摸头'])
                # 保留独立的救援调查线索，供后面的雾港事件接续。
                if self.tide_badge_ready(i):
                    buttons.append(['stay', '陪电龙坐一会儿'])
            elif not story['accepted']:
                text = ('电龙正在望着海面。乔叔正想找人帮忙。' if not fed else
                        '电龙正在灯塔旁吃面包。乔叔还在附近。')
            elif not story['heard']:
                if not story['met']:
                    text = self.tide_lines(MEET)
                    buttons = [['meet_dragon', '去问海音']]
                elif self.tide_seen_gym():
                    text = '海音已经与你们交过手。去道馆问问电龙的事情吧。'
                else:
                    text = '电龙一直望着海面。海音或许知道它在等谁。'
            else:
                text = self.tide_lines(RETURN) + '\n背包中的蜂蜜面包：%d / 3' % count
                if fed:
                    text += '\n电龙已经肯吃东西了，抬头欢迎你。'
                if count >= AMOUNT:
                    buttons.extend([['give_bread', '给电龙三份蜂蜜面包'], ['keep_bread', '把面包留给自己']])
                else:
                    text += '\n还需要凑齐三份蜂蜜面包。'
        point = dict(ticket=ticket,id=key,title=title,text=text,buttons=buttons,form=form,level=0)
        if photo:
            point['photo'] = photo
        return self.story_panel(point)

    def story_panel(self, point):
        title, text = point['title'], point['text']
        # 保留完整原文给手记，同时给地图对话栏逐句展示。
        dialogue = []
        for line in text.splitlines():
            speaker, sep, sentence = line.partition('：「')
            if sep:
                dialogue.append(dict(speaker=speaker, text=sentence.removesuffix('」')))
            elif line.startswith('「') and line.endswith('」'):
                dialogue.append(dict(speaker=title, text=line[1:-1]))
            else:
                dialogue.append(dict(speaker='旁白', text=line))
        return dict(point, dialogue=dialogue)

    def tide_badge_ready(self, i):
        from journey import LAMP_KEY, LAMP_ROOMS
        return (self.seen[i].get('lamplight') != 'done' and LAMP_KEY <= self.finds[i]
                and len(self.finds[i] & LAMP_ROOMS) >= 4 and 18 <= self.life.hour(self.now) < 21)

    def tide_valid_panel(self, i, key):
        if key in ('tide_opening', 'tide_reveal', 'tide_departure', 'tide_outcome', 'meadow_mill', 'meadow_result', *PHOTO_PANELS):
            return True
        if key == 'tide_quest':
            z, x, y = self.life.post(4)
            p = self.players[i]
            return p['region'] == z and dist(p['pos'], self.life.residents[4].pos) <= 64
        spot = self.nearest(i, key)
        return bool(spot and dist(self.players[i]['pos'], center(spot['x'], spot['y'])) <= 46)

    def tide_resolve(self, i, key, cmd):
        story = self.tide_story
        if not self.tide_valid_panel(i, key):
            return
        if key == 'tide_opening':
            story['opening'][i] = True
            self.record(i, '从潮汐镇出发。约好集齐八枚徽章，在冠军赛上见。')
        elif key == 'tide_departure':
            story['departure'][i] = True
        elif key == 'tide_outcome':
            self.offer_photo(i)
        elif key in PHOTO_PANELS or key == OLD:
            self.photo_resolve(i, key, cmd)
        elif key in ('tide_reveal', 'meadow_mill', 'meadow_result'):
            return
        elif key == 'tide_quest':
            if cmd == 'accept' and not story['accepted']:
                story['accepted'] = True
                story['deferred'] = [False, False]
                for seat in ([0] if self.solo else [0, 1]):
                    self.life.coins[seat] += 30
                    self.record(seat, '接受乔叔的委托：买三份蜂蜜面包。')
                    self.notice(seat, '乔叔的委托已开启 · 金币 +30')
            elif cmd == 'later' and not story['accepted']:
                story['deferred'][i] = True
        elif key == 'lamplight':
            if cmd == 'photo' and story['choice'][i]:
                self.offer_photo(i)
            elif cmd == 'pet' and story['choice'][i]:
                self.pet_dragon(i)
                return
            elif cmd == 'meet_dragon' and story['accepted'] and not story['met']:
                story['met'] = True
                self.record(i, '电龙一直望着大海，没有回应。')
                # 已经打过道馆也仍需要去询问馆主。
            elif cmd in ('give_bread', 'keep_bread') and story['heard'] and story['accepted'] and not story['choice'][i]:
                bag = self.life.bags[i]
                if bag.get('bread', 0) < AMOUNT:
                    return
                if cmd == 'give_bread':
                    bag['bread'] -= AMOUNT
                    story['choice'][i] = 'give'
                    if REWARD not in self.life.wardrobe[i]:
                        self.life.wardrobe[i].append(REWARD)
                    text = GIVE + '\n乔叔：「太好了！这件赶海雨衣送给你们。以后出去旅行，也能用得上。」\n获得时装：赶海雨衣'
                else:
                    story['choice'][i] = 'keep'
                    text = KEEP
                self.record(i, text)
                if cmd == 'give_bread':
                    self.notice(i, '衣柜 + 赶海雨衣')
                self.tide_open(i, 'tide_outcome')
        self.want_save = True

    def tide_dismiss(self, i):
        panel = self.panel[i]
        if self.tide_story['active'] and panel and panel[0] in ('tide_opening', 'tide_departure'):
            self.tide_resolve(i, panel[0], 'continue')

    def tide_goal_location(self, key):
        if key == 'tide_quest':
            z,x,y = self.life.post(4)
            return dict(id=key,name='乔叔的委托',z=z,x=x,y=y)
        if key == 'tide_bakery':
            return dict(id=key,name='购买蜂蜜面包',z=Z('room.bakery'),x=5,y=3)
        return None

    def tide_goal(self, i):
        story = self.tide_story
        if not story['active']:
            return None
        if story['choice'][i] or story['deferred'][i] and not story['accepted']:
            return None
        if not story['accepted']:
            return 'tide_quest' if self.players[i]['region'] == TOWN else None
        if not story['met']:
            return 'tide_bakery' if self.life.bags[i].get('bread', 0) < AMOUNT else 'lamplight'
        if not story['heard']:
            return 'tide_rematch' if self.seen[i].get('tide') == '胜利' else 'tide'
        return 'tide_bakery' if self.life.bags[i].get('bread', 0) < AMOUNT else 'lamplight'


# 手记里的人物卡片（写法见 people.py）。
MEADOW = Z('windmill_meadow')
CARDS = {
    'qiao': dict(name='乔叔', look=10, zone=TOWN, line='灯塔亮着，船就找得到家。', moments=[
        ('tide:accepted', '托我们给灯塔下的电龙买三份蜂蜜面包。'),
        ('tide:give', '看见电龙肯吃东西，高兴得送了我们一件赶海雨衣。'),
        (PHOTO_FLAG, '跑上楼拿相机，给我们和电龙拍了合照。'),
        ('farm_letter', 'mail', '帮我们把小豆的信捎上了晚班船。'),
    ]),
    'ampharos': dict(name='电龙', look='ampharos', zone=TOWN, line='（尾巴上的灯，亮了两下）', moments=[
        ('tide:met', '它一直望着海，头也没回。'),
        ('tide:give', '它闻了闻我们带来的面包，慢慢吃完了。'),
        ('tide:keep', '我们陪它在灯塔下坐了一会儿。'),
        (PHOTO_FLAG, '它挤到我们中间，一起拍了合照。'),
    ]),
    'haiyin': dict(name='海音', look=6, zone=TOWN, line='听，潮水在往回涨。', moments=[
        ('seen:tide', '胜利', '输给我们，把浪花徽章放进我们手心。'),
        ('tide:heard', '告诉我们，电龙在等一个出海的人。'),
    ]),
    'xiaosui': dict(name='小穗', look=9, zone=MEADOW, line='面粉可不等人！', moments=[
        ('meadow_mill', '面粉送不出去，急得在磨坊门口等人帮忙。'),
        ('road', '路一通，就把面粉送到了牧场。'),
    ]),
    'snorlax': dict(name='卡比兽', look='snorlax', zone=MEADOW, line='呼……呼噜……', moments=[
        ('meadow_met', '躺在麦田小径上，把整条路都挡住了。'),
        ('road_method', 'fight', '跟我们打了一场，挪到路边接着睡。'),
        ('road_method', 'bread', '闻着面包香醒过来，让开了路。'),
        ('road_method', 'flute', '听见竹笛，伸了个懒腰，自己让开了。'),
    ]),
}
