"""What is left of chapter two: two cooperative battles in the railside waste, the lane warden,
the letter in the signal tower and at Persimmon lane no. 7, and the rematches of two gyms.
- The cooperative battles use the normal challenge flow with coop_only: they can only invite, and
in solo play the AI companion fills the second seat.
- The letter has two pages: the second lies in the signal tower, and the first is at no. 7. A'He's
mother only brings out the first page after the second was read.
- State of old saves (the platform cat, both halves of the evidence, the letter) is read and
written unchanged.
- Story state is shared by the whole world, like flags. Every event is optional, blocks nothing
and works in any order.
- Entry points catch their own exceptions: tick, act and restore must not raise from here.
"""
import copy
import logging

from i18n import say
from stories.episode import Episode
from world.places import AFTER, SPOTS
from world.regions import Z

TOWER = Z('room.signal_tower')
HOME7 = Z('room.lane_seven')
CAT = 'platcat'
HALVES = ('mailbox', 'window')
CHOICES = (None, 'follow', 'afeng')
TRAIN = ('waiting', 'watched', 'morning', 'chosen')

# Places whose panel is handled here.
STORY = {'ahe_mother', 'letter_pile', 'chestnut_morning'}
# Places whose visibility is decided here.
VISIBLE = STORY | {'tide_rematch', 'wind_rematch'}
# Story goals of chapter two for signposts and the red mark (signs.goal).
GOALS = ['switchyard', 'tower_owl', 'ahe_mother']


def fresh_state():
    return dict(chestnut=dict(met=False, train='waiting', choice=None, seat=None),
                evidence=[[], []], swapped=False, pages=dict(home=False, tower=False), done=False,
                fed=False)


# Dialogue.
MORNING = ('柿子巷口，背后的脚步声停了。回头一看，是栗子。它头一回离开车站走这么远。\n'
           '阿枫追了上来，扶着膝盖喘气：「它愿意跟你走就带上吧。我家院子也还有地方，它想住多久都行。」')
MOTHER_IDLE = ('一位阿姨在门口晒柿饼。「来买柿子？自己家树上结的，不要钱，拿两个吧。」\n'
               '她看了一眼你的伙伴，笑了笑，又低下头去翻柿饼。')
MOTHER_REVEAL = ('「栗子？」阿姨手里的柿饼停住了。「好久没人在家里叫这个名字了。……你们先坐，我去拿样东西。」\n'
                 '她捧来一个铁皮饼干盒，里面全是画着小栗子的信封。\n'
                 '「阿禾去城里看病。走的时候，医生说住两个礼拜就能回来。那年冬天，她病得太重，没能回来。」\n'
                 '「她一直挂念栗子。最后这封信，她写了第一页就没力气了。」')
MOTHER_AFTER_HOME = ('「第二页是我替她写完的，寄去了车站。」阿姨把饼干盒盖好。'
                     '「后来那条线停了，听说车站的信都堆到荒地里的旧信号塔去了。也不知道有没有人读过。」')
MOTHER_AFTER_TOWER = ('阿姨接过你带来的第二页，手指在字上停了很久。「是我的字。我还以为……再也没人会读了。」\n'
                      '「第一页在这儿，你也看看吧。」')
MOTHER_DONE = ('阿姨往你手里塞了两个柿子。「替我摸摸栗子的头。告诉它，不用再等了，也不用着急忘。」')
PAGE_HOME = ('第一页，阿禾的字：\n'
             '「站长先生，\n天冷了，麻烦您把栗子的窝挪到售票窗底下。那里下午晒得到太阳。」')
PAGE_TOWER = ('第二页，换了一种字迹：\n'
              '「还有一件事。\n如果有一天它愿意跟别人走了，请不要告诉它，我还在等它。\n'
              '——阿禾口述，妈妈代笔。柿子巷七号」')
PILE_LOCKED = '信件堆上蹲着一只钟表鸮，谁靠近就竖起指针眉毛。得先让它放心才行。'
PILE_OPEN = '旧信一封封码得整整齐齐，钟表鸮守着它们，好像在等谁来取。最上面一封的信封上画着一粒小栗子。'
PILE_READ = '钟表鸮把下巴埋进羽毛里。剩下的信，它还会替收信人好好看着。'


def register(places):
    spot = places.spot
    spot('ahe_mother', HOME7, 4, 4, '阿禾的妈妈', 'story')
    spot('tower_owl', TOWER, 5, 5, '护着信件堆的钟表鸮', 'boss', 'clockowl', 13, terrain='electric',
         ally='murkrow', power=1.5, coop_only=True)
    spot('letter_pile', TOWER, 8, 7, '塔顶的信件堆', 'story')
    spot('switchyard', Z('railside_waste'), 44, 27, '道岔台的铁皮甲虫群', 'boss', 'tinbeetle', 12,
         terrain='sand', ally='tinbeetle', bench=['tinbeetle'], power=1.3, coop_only=True)
    # The boss is an Alleyhound that evolved while protecting its pups. It can be fed or fought;
    # both end gently.
    spot('hound', Z('railside_waste'), 12, 25, '末班车前的巷尾犬', 'boss', 'lanewarden', 13, terrain='sand',
         ally='alleyhound', power=1.6, feed='喂它 · 蜂蜜面包 ×1')
    spot('chestnut_morning', Z('persimmon_lane'), 7, 23, '早晨跟上来的栗子', 'story', CAT, transient=True)
    # Rematches of the Tide and Wind gyms at level 12: coins only, no second badge, and only after
    # the original win (after).
    spot('tide_rematch', SPOTS['tide']['z'], SPOTS['tide']['x'], SPOTS['tide']['y'], '潮汐道馆 · 复赛', 'gym',
         'blastoise', 12, terrain='water', ally='azumarill', bench=['golduck', 'marill'],
         bench_level=11, power=1.25, after='tide', prize=40)
    spot('wind_rematch', SPOTS['wind']['z'], SPOTS['wind']['x'], SPOTS['wind']['y'], '牧风道馆 · 复赛', 'gym',
         'ampharos', 12, terrain='electric', ally='raichu', bench=['jolteon', 'flaaffy'],
         bench_level=11, power=1.3, after='wind', prize=40)
    # A rematch uses the same arena. spot() avoids occupied cells, so put it back on the leader's
    # cell.
    for k in ('tide', 'wind'):
        SPOTS[k+'_rematch'].update(x=SPOTS[k]['x'], y=SPOTS[k]['y'])
    places.DETAIL.update({
        'switchyard': '一群铁皮甲虫挤在道岔上，背壳撞得铁轨叮当响。这条线早停了，可它们还是不肯让开。一个人挡不住，叫上同伴吧。',
        'tower_owl': '钟表鸮蹲在一堆旧信上，脸盘上的指针眉毛竖了起来。它不是坏脾气，它是在替谁看着这些信。',
        'hound': '一只护巷犬横在铁轨边，身后的纸箱里挤着三只小巷尾犬。它的毛竖着，可眼睛一直往你的背包上瞟。',
        'tide_rematch': '馆主海音翻开新一页潮汐表。「这次不发徽章啦。就当我们俩比比，谁的潮水更高。」',
        'wind_rematch': '馆主铃野把风铃挂高了一格。「复赛不发徽章，只发零花钱。风大，站稳了！」',
    })
    places.AFTER.update({
        'switchyard': '铁皮甲虫们叮叮当当地爬下道岔，排成一队钻回了草丛。铁轨安静下来了。',
        'tower_owl': '钟表鸮扑扑翅膀，从信件堆上挪开了。它脸盘上的指针轻轻转了一格，像是点了点头。',
        'hound': '护巷犬喘着气退了一步，用鼻子把小家伙们拱回纸箱里。它没有再凶你。',
        'tide_rematch': '海音合上潮汐表：「潮水高了一点点，是你的。」',
        'wind_rematch': '铃野拍拍草垛：「风铃都替你响了。」',
    })
    places.GYM_DIALOGUE.update({
        'tide_rematch': [('海音', '你上回赢了以后，我把那天的潮位圈了起来。'),
                     ('海音', '今天是另一种潮。这回不发徽章，试试看你能听出多少不同。')],
        'wind_rematch': [('铃野', '我把风铃挂高了一格，旧节拍已经不管用了。'),
                     ('铃野', '上次是你跟着风跑。这回来试试让风跟着你。')],
    })


class ChapterTwo:
    """Mixed into Field. Public entry points never raise."""

    def init_ch2(self):
        self.ch2 = fresh_state()

    # State.
    def ch2_halves(self, i):
        return [h for h in HALVES if h in self.ch2['evidence'][i]]

    def ch2_full(self, i):
        return len(self.ch2_halves(i)) == len(HALVES)

    def ch2_visible(self, k):
        try:
            cat = self.ch2['chestnut']
            if k == 'chestnut_morning':
                return cat['train'] == 'morning'
            if k in ('tide_rematch', 'wind_rematch'):
                need = SPOTS[k]['after']
                return any(self.seen[n].get(need) == '胜利' for n in range(2))
            return True
        except Exception:
            logging.exception('Chapter two visibility failed')
            return False

    def ch2_beaten(self, k):
        return k in self.flags or any(self.seen[n].get(k) == '胜利' for n in range(2))

    def ch2_done(self, i, k):
        cat, pages = self.ch2['chestnut'], self.ch2['pages']
        if k == 'ahe_mother':
            return pages['home'] and (self.ch2['done'] or not pages['tower'])
        if k == 'letter_pile':
            return pages['tower'] or not self.ch2_beaten('tower_owl')
        if k == 'chestnut_morning':
            return cat['choice'] is not None
        return False

    def ch2_goals(self, i):
        self.ch2_check()
        try:
            return [k for k in GOALS if not self.ch2_goal_done(i, k)]
        except Exception:
            logging.exception('Chapter two goals failed')
            return []

    def ch2_goal_done(self, i, k):
        if k in ('switchyard', 'tower_owl'):
            return self.ch2_beaten(k)
        if k == 'ahe_mother':
            return self.ch2['done']
        return True

    def ch2_goal_spot(self, i, k):
        if k == 'ahe_mother' and not self.ch2['pages']['tower']:
            return 'letter_pile'
        return k

    # Panels.
    def ch2_panel(self, i, key, ticket):
        try:
            text, buttons, form = self._ch2_panel(i, key)
        except Exception:
            logging.exception('Chapter two panel failed')
            text, buttons, form = '', [], ''
        return dict(ticket=ticket, id=key, title=SPOTS[key]['name'], text=text, buttons=buttons,
                    form=form, level=0)

    def _ch2_panel(self, i, key):
        cat, pages, ev = self.ch2['chestnut'], self.ch2['pages'], self.ch2['evidence']
        if key == 'chestnut_morning':
            return MORNING, [['follow', '拍拍背包，邀它一起走'], ['afeng', '陪它去看看阿枫家的院子']], CAT
        if key == 'ahe_mother':
            met = cat['met'] or any(ev[0]) or any(ev[1]) or pages['tower']
            if self.ch2['done']:
                return MOTHER_DONE, [], ''
            if pages['tower'] and not pages['home']:
                return MOTHER_AFTER_TOWER, [['read', '读第一页']], ''
            if pages['home']:
                return MOTHER_AFTER_HOME, [], ''
            if not met:
                return MOTHER_IDLE, [], ''
            return MOTHER_REVEAL, [['read', '读第一页']], ''
        if key == 'letter_pile':
            if not self.ch2_beaten('tower_owl'):
                return PILE_LOCKED, [], 'clockowl'
            if pages['tower']:
                return PILE_READ, [], 'clockowl'
            return PILE_OPEN, [['read', '拆开画着栗子的那封']], 'clockowl'
        return '', [], ''

    def ch2_resolve(self, i, key, cmd):
        try:
            self._ch2_resolve(i, key, cmd)
        except Exception:
            logging.exception('Chapter two action failed')

    def _ch2_resolve(self, i, key, cmd):
        cat, pages, ev = self.ch2['chestnut'], self.ch2['pages'], self.ch2['evidence']
        if key == 'ahe_mother' and cmd == 'read' and not pages['home']:
            pages['home'] = True
            self.ch2_tell('在柿子巷七号见到了阿禾的妈妈。阿禾三年前去城里看病，那年冬天没能回来。读到了最后一封信的第一页。')
            self.notice(i, PAGE_HOME)
            return self.ch2_finish(i)
        if (key == 'letter_pile' and cmd == 'read' and not pages['tower']
            and self.ch2_beaten('tower_owl')):
            pages['tower'] = True
            self.ch2_tell('在旧信号塔的信件堆里找到了最后一封信的第二页，落款是柿子巷七号。')
            self.notice(i, PAGE_TOWER)
            return self.ch2_finish(i)
        if key == 'chestnut_morning' and cmd in ('follow', 'afeng') and cat['train'] == 'morning':
            cat.update(train='chosen', choice=cmd, seat=(0 if self.solo else i) if cmd == 'follow'
                       else None)
            line = ('栗子跟着你出发了。它不进精灵球，就走在队伍外面，一步一回头，看一眼车站的方向。' if cmd == 'follow' else
                    '栗子搬进了阿枫家的院子。早上它还会去站台转一圈，转完就回家吃饭。')
            for seat in ([0] if self.solo else [0, 1]):
                self.record(seat, say('纪念册 · {line}', line=line))
                self.seen[seat]['chestnut'] = line
            return self.notice(i, line)

    def ch2_tell(self, line):
        for seat in ([0] if self.solo else [0, 1]):
            self.record(seat, line)

    def ch2_finish(self, i):
        pages = self.ch2['pages']
        if self.ch2['done'] or not (pages['home'] and pages['tower']):
            return
        self.ch2['done'] = True
        for seat in self.team(i):
            self.life.coins[seat] += 20
        self.ch2_tell('读完了阿禾的最后一封信。「如果有一天它愿意跟别人走了，请不要告诉它，我还在等它。」')
        for seat in self.team(i):
            self.big(seat, '最后一封信读完了。阿姨塞给你一袋柿饼，还有 20 金币。')

    def ch2_won(self, i, k):
        """After a normal challenge was won."""
        try:
            if k in ('switchyard', 'tower_owl', 'hound') and k not in self.flags:
                self.flags[k] = AFTER[k]
        except Exception:
            logging.exception('Chapter two win hook failed')

    def ch2_feed(self, i, key):
        """Offer honey bread so that the lane warden steps aside."""
        try:
            if key != 'hound' or key in self.flags or not self.team_take(i, 'bread', 1):
                return
            self.ch2['fed'] = True
            note = '护巷犬嗅了嗅面包，叼回纸箱里分给了小家伙们。它往旁边让了一步。'
            self.flags[key] = note
            self.record(i, note)
            self.announce(note)
        except Exception:
            logging.exception('Chapter two feed failed')

    def ch2_check(self):
        try:
            c, ev = self.ch2['chestnut'], self.ch2['evidence']
            if (c['train'] in TRAIN and c['choice'] in CHOICES and len(ev) == 2
                    and all(isinstance(e, list) and set(e) <= set(HALVES) for e in ev)
                    and (c['seat'] in (0, 1) if c['choice'] == 'follow' else c['seat'] is None)):
                return
        except Exception:
            pass
        logging.warning('Chapter two state repaired')
        self.load_ch2(self.ch2)

    def tick_ch2(self):
        self.ch2_check()
        try:
            c = self.ch2['chestnut']
            # The first morning after watching the last train, Chestnut follows to the lane.
            if c['train'] == 'watched' and 6 <= self.life.hour(self.now) < 12:
                c['train'] = 'morning'
                for seat in ([0] if self.solo else [0, 1]):
                    self.notice(seat, '天亮了。柿子巷口好像有谁在等你。')
        except Exception:
            logging.exception('Chapter two tick failed')

    def ch2_view(self, i):
        self.ch2_check()
        try:
            c = self.ch2['chestnut']
            follower = [CAT, c['seat']] if c['choice'] == 'follow' else None
            return dict(follower=follower, chestnut=c['choice'], evidence=self.ch2_halves(i))
        except Exception:
            logging.exception('Chapter two view failed')
            return dict(follower=None, chestnut=None, evidence=[])

    def ch2_decorate(self, i, spots):
        try:
            for s in spots:
                k = s['id']
                if k in STORY:
                    s['done'] = self.ch2_done(i, k)
                if k == 'ahe_mother':
                    s['label'] = '和阿禾的妈妈说话'
                if k == 'chestnut_morning':
                    s['label'] = '看看栗子'
        except Exception:
            logging.exception('Chapter two decorate failed')

    def ch2_state(self):
        return copy.deepcopy(self.ch2)

    def load_ch2(self, v):
        """Without this part (old saves) keep the initial state; bad entries fall back to their
        defaults one by one.
        """
        self.init_ch2()
        if not isinstance(v, dict):
            return
        try:
            mine = self.ch2
            cat = v.get('chestnut') if isinstance(v.get('chestnut'), dict) else {}
            c = mine['chestnut']
            c['met'] = cat.get('met') is True
            if cat.get('train') in TRAIN:
                c['train'] = cat['train']
            if (cat.get('choice') in CHOICES
                and (cat.get('choice') is None) == (c['train'] != 'chosen')):
                c['choice'] = cat.get('choice')
            elif c['train'] == 'chosen':
                c['train'] = 'morning'
            seat = cat.get('seat')
            if c['choice'] == 'follow':
                c['seat'] = seat if type(seat) is int and seat in (0, 1) else 0
            ev = v.get('evidence')
            if isinstance(ev, list) and len(ev) == 2:
                mine['evidence'] = [[h for h in HALVES if isinstance(e, list) and h in e]
                                    for e in ev]
            mine['swapped'] = v.get('swapped') is True
            pages = v.get('pages') if isinstance(v.get('pages'), dict) else {}
            mine['pages'] = dict(home=pages.get('home') is True, tower=pages.get('tower') is True)
            mine['done'] = (v.get('done') is True and mine['pages']['home']
                            and mine['pages']['tower'])
            mine['fed'] = v.get('fed') is True
            if not mine['done'] and c['train'] != 'waiting':
                c.update(train='waiting', choice=None, seat=None)
        except Exception:
            logging.exception('Bad chapter two save data; story reset')
            self.init_ch2()


def after_battle(field, trial, outcome):
    if outcome == 'A' and not trial.duel:
        field.ch2_won(trial.host, trial.site['id'])


def view(field, i):
    # escort is the older single slot, kept for the platform cat of old saves.
    out = field.ch2_view(i)
    return dict(out, escort=out['follower'])


EPISODE = Episode(
    'chapter2', ChapterTwo,
    register=register,
    places=frozenset(VISIBLE),
    talks=frozenset(STORY),
    visible=lambda f, key: f.ch2_visible(key),
    commands={'feed': lambda f, i, key: f.ch2_feed(i, key)},
    after_battle=after_battle,
    escort=lambda f: f.ch2_view(0)['follower'],
    beside=True,
    panel=lambda f, i, key, ticket: f.ch2_panel(i, key, ticket),
    resolve=lambda f, i, key, cmd: f.ch2_resolve(i, key, cmd),
    start=lambda f: f.init_ch2(),
    tick=lambda f, dt: f.tick_ch2(),
    view=lambda f, i, z: view(f, i),
    decorate=lambda f, i, spots: f.ch2_decorate(i, spots),
    chapter=2,
    chapter_goals=lambda f, i: [f.ch2_goal_spot(i, k) for k in f.ch2_goals(i)],
    save_key='chapter2',
    save=lambda f: f.ch2_state(),
    load=lambda f, value: f.load_ch2(value))
