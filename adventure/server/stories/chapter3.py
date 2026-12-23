"""Chapter three story: two gym leaders who disagree, the partner who will not fight, the stele
king and the second rival duel.
- Its four zones hang on the west side of home and need no earlier chapter; only wild levels
(11-15) and field skills limit side paths. The two gyms can be done in any order.
- The partner who will not fight is a Terracot at the entrance of the gallery. Encourage, respect
or investigate: each player chooses for themselves.
- After their battles the two leaders judge it differently; with both badges there is a talk
between all three at the old tree.
- The second rival duel appears at the root bridge once both gyms are won, and its real result is
recorded. Only a duel started there counts (Trial.rival2, see journey.request). Afterwards the two
part for a while: each gets a different hint, and in solo play the rival cannot be asked for a
duel. The AI companion still joins cooperative battles, so solo play is never stuck.
- The stele king: collecting and reading the three rubbings ends the sandstorm and weakens it, but
it can be fought at once.
- Elderheart appears at the old tree on a morning after rain once someone has both gyms, and stays
until the end of the day (at least LEGEND_STAY seconds). Challenging and inviting it need both
gyms per player.
- This chapter reveals nothing about ten years ago. The old buoy in the gallery is described but
not explained.
- Story state is shared by the world, the journal is per player. Entry points catch their own
exceptions: tick, act and restore must not raise from here.
journey calls register() while building its tables, so journey is not imported at the top of this
module.
"""
import copy
import logging
import math

from world.regions import GYM_ROOMS, Z

GYMS = ('sandstone', 'deepwood')
GLYPHS = ('glyph0', 'glyph1', 'glyph2')
# Story panels handled here. Gyms, the stele king, inscriptions and the legend use the common
# flow.
STORY = {'reluctant', 'buoy', 'suyan', 'taiyi', 'heart_talk', 'rival2'}
# Story goals of chapter three: inside its zones, signposts and the red mark point here first
# (signs.goal).
GOALS = ['sandstone', 'deepwood', 'reluctant', 'stele', 'heart_talk', 'rival2']
CHOICES = ('encourage', 'respect', 'investigate')
RIVAL_STATES = ('waiting', 'done')
RESULTS = (None, 'victory', 'loss', 'draw')
# How long the rival stays away, in seconds of Field.now (total play time of the room, which is
# saved).
AWAY = 900
# Elderheart stays at least this many seconds, usually until the end of the day.
LEGEND_STAY = 300
# After rain: it rained within this many seconds and has stopped. Morning: 5 to 10 o'clock game
# time.
AFTER_RAIN = 900
RAINY = ('小雨', '阵雨', '雷雨')


def fresh_state():
    # rival.pending is no longer used (Trial.rival2 marks the duel) and is always None; it only
    # keeps the save structure.
    return dict(reluctant=[None, None], heart=[False, False],
                rival=dict(state='waiting', pending=None, result=[None, None], hints=[None, None],
                           away_until=0))


# Dialogue.
RELUCTANT = ('回廊入口的沙地上坐着一只陶俑兵，半个身子还埋在沙里。有训练家想挑战它，它就把脑袋缩进陶甲，一动不动。\n'
             '旁边插着一块木牌：「这孩子不肯比赛。请别勉强它。」')
RELUCTANT_DONE = {
    'encourage': ('你蹲下来，讲起自己第一次比赛时腿抖得站不稳。陶俑兵慢慢抬起头，伸出一根手指碰了碰你的手套。'
                  '它还是没有站起来，但不再缩着了。'),
    'respect': '你在它旁边坐了一会儿，什么也没说，然后起身离开。走出几步回头看，它在沙地上画了一个小小的圆。',
    'investigate': ('你绕着它看了一圈。它背后的陶甲有一道旧裂纹，被细麻绳一圈一圈仔细缠好了。'
                    '它脚边的沙里露出一角褪色的红白漆——它一直用身子挡着那样东西。'),
}
RELUCTANT_LOG = {
    'encourage': '在沙下回廊入口鼓励了那只不肯比赛的陶俑兵。它碰了碰你的手套。',
    'respect': '在沙下回廊入口陪那只不肯比赛的陶俑兵坐了一会儿，没有打扰它。',
    'investigate': '仔细看了那只不肯比赛的陶俑兵：陶甲上缠着麻绳，脚边埋着一样红白相间的旧东西。',
}
RELUCTANT_LABEL = {'encourage': '鼓励它', 'respect': '尊重它，不打扰', 'investigate': '看看它为什么不肯'}
BUOY = ('沙里半埋着一只旧救援浮标，红白相间的漆掉了大半，绳扣已经锈住了。\n'
        '它的样子，和照相馆那张灯塔合照里挂在船舷上的那只很像。')
SUYAN = {
    'before': '宿岩用毛刷扫着一块陶片。「考古队教会我一件事：石头生来就是石头。天赋摆在那里，我只看它本来是什么。」',
    'after': ('宿岩把陶片放回沙盘。「回廊口那只陶俑兵，我见过好几回。它天生就不是比赛的料。'
              '别勉强它，也别在它身上浪费时间——让它待在适合它的地方，对谁都好。」'),
}
TAIYI = {
    'before': '苔衣给一排树苗浇水，水壶举得很稳。「我在这片林子里守了很多年。愿意长的树，才长得高。」',
    'after': ('苔衣蹲在那盆只有土的花盆旁边。「回廊口那只陶俑兵啊，它不是不行，是还没想好。'
              '等它自己愿意了，它会比谁都站得稳。我们能做的，就是别把它赶走。」'),
}
YOUR_CHOICE = {'encourage': '你说你鼓励过它。', 'respect': '你说你没有打扰它。', 'investigate': '你说起它缠着麻绳的陶甲。'}
HEART_WAIT = '古树底下摆着两张折凳，一张落满沙，一张沾着苔藓。树根旁边的地上，有人用树枝写了一行字：「等都来了再说。」'
HEART_TALK = ('宿岩和苔衣各坐一张折凳，中间隔着一条盘起来的树根。\n'
              '宿岩：「它生来是陶俑，就该守着回廊。硬要它比赛，是害了它。」\n'
              '苔衣：「可它守在那里，也许正是它自己选的。你怎么知道它不想？」\n'
              '两个人同时看向你。古树的叶子沙沙地响了一阵，谁也没有再说话。')
HEART_DONE = '两张折凳还在古树下。宿岩留下了一片陶片，苔衣留下了一颗种子，都放在你那天坐过的树根上。'
HEART_LOG = '在古树之心听宿岩和苔衣争论那只不肯比赛的陶俑兵。一个说天赋，一个说意愿，谁也没说服谁。'
RIVAL_WAIT = '根桥的栏杆上刻着两个歪歪扭扭的名字。好友说过：等两座道馆都拿下了，就在这儿再比一场。'
RIVAL_READY = ('好友靠在根桥的栏杆上，手里抛着一枚徽章。\n'
               '「两座道馆你都拿下了？我也是。……奇怪，我们走的路好像越来越不一样了。」'
               '好友把徽章收进口袋。「比一场吧。这次谁也别让着谁。」')
RIVAL_AWAY = '根桥上空荡荡的。栏杆上多了一道新的刻痕，旁边写着：「下一站见。」'
RIVAL_HINT = {
    'city': '好友说起北边那座总起雾的老城：听说那里的伙伴没有训练家，自己过日子。也许该去看看。',
    'canyon': '好友说起东边的峡谷：打雷的时候，整座山都在响。好友说想一个人去那边练练。',
}
RIVAL_RESULT = {'victory': '第二次劲敌战 · 你赢了', 'loss': '第二次劲敌战 · 好友赢了', 'draw': '第二次劲敌战 · 平手'}
SOLO_AWAY = ('劲敌说要去东边的峡谷练一阵，这段时间约不了对战。「要一起挑战道馆什么的，喊一声我就赶回来帮忙。下一站见。」')
LEGEND_WAIT = ('雨水还挂在叶尖上。古树下那棵会走路的树看了你一眼，又慢慢转开了。\n'
               '它好像在等一个把两座道馆都走过一遍的人。')
SOLO_BACK = '劲敌从峡谷回来了，背包上多了几道划痕。「我回来了。下一站，一起走？」'


def register(j):
    """Register places, inscription clues and texts of chapter three in the tables of `j`."""
    spot = j.spot
    # The two gyms. rec is the recommended level used by balance_report.py.
    spot('sandstone', Z('room.sandstone_gym'), *GYM_ROOMS['room.sandstone_gym']['stage'], '沙岩道馆',
         'gym', 'terrarch', 15, terrain='sand', ally='dunedelver', bench=['dunedelver', 'ekans'],
         bench_level=14, power=1.6, badge='沙岩徽章', rec=15)
    spot('deepwood', Z('room.deepwood_gym'), *GYM_ROOMS['room.deepwood_gym']['stage'], '深林道馆',
         'gym', 'mossmound', 15, terrain='grass', ally='skiploom', bench=['skiploom', 'barkling'],
         bench_level=14, power=1.6, badge='深林徽章', rec=15)
    j.AFTER.update({
        'sandstone': ('宿岩把沙岩徽章放进你手心。「回廊口那只不肯比赛的陶俑兵？它天生就不是那块料。'
                      '别勉强它，也别在它身上浪费时间。」'),
        'deepwood': ('苔衣摘下一枚深林徽章。「回廊口那只不肯上场的陶俑兵，不是不行，是还没想好。'
                     '等它自己愿意，它会比谁都站得稳。」'),
        'stele': '碑王蛇缓缓盘回石台，鳞片上的文字换成了一行新的图案，像是记下了你的名字。',
        'elderheart': '千年心木的根轻轻动了动，一片带金属光泽的叶子落进你手心。它又慢慢地往林子深处挪了一步。',
    })
    j.DETAIL.update({
        'sandstone': '馆主宿岩放下手里的毛刷。「石头生来就是石头，我只看它本来是什么。三只轮流上，让我看看你们的底子。」',
        'deepwood': '馆主苔衣把一盆刚浇过水的树苗挪到窗台上。「你的伙伴想上场吗？想的话，我们就开始。」',
        'stele': '回廊最深处的石台上，盘着一条巨大的石蛇。它每呼吸一次，回廊里就卷起一阵沙暴，鳞片上的文字跟着变换。',
    })
    # The stele king can be fought at once. Reading the three rubbings first ends the sandstorm
    # (STEPS['stele']).
    # calm: the weather of its second half after reading them (neutral = clear); see trials.Trial.
    spot('stele', Z('sand_halls'), 46, 10, '沉睡的碑王', 'boss', 'stelewyrm', 17, terrain='sand',
         ally='glyphsnake', power=2.4, calm='neutral', rec=17)
    for n, (x, y, name) in enumerate([(18, 12, '北边石环的碑文'), (46, 30, '东南石环的碑文'),
                                      (14, 31, '西南石环的碑文')]):
        spot(GLYPHS[n], Z('wind_stones'), x, y, name)
    j.CLUES.update({
        'glyph0': '「沙从北边来，」第一段碑文这样写，「它睡着的时候，回廊里起风。」',
        'glyph1': '「念出它的名字，」第二段碑文这样写，「它就记得自己是谁。」',
        'glyph2': '「风停的时候，太阳会照进回廊。」第三段碑文的最后一个字被沙磨平了。',
    })
    j.STEPS['stele'] = list(GLYPHS)
    # The legend Elderheart appears on a morning after rain once both gyms are won
    # (Field.ch3_legend_ready).
    j.LEGENDS['elderheart'] = ('雨后的古树', '雨水还挂在叶尖上。古树下站着一棵会走路的树，根是金属色的，树干中间有一圈发光的木纹。')
    spot('elderheart', Z('elder_heart'), 38, 21, j.LEGENDS['elderheart'][0], 'legend', 'elderheart',
         18, terrain='grass', ally='heartsprout', power=1.5, rec=18)
    # Story places.
    spot('reluctant', Z('sand_halls'), 40, 37, '不肯比赛的陶俑兵', 'story', 'terracot')
    spot('buoy', Z('sand_halls'), 22, 32, '半埋的旧浮标', 'story')
    x, y = GYM_ROOMS['room.sandstone_gym']['stage']
    spot('suyan', Z('room.sandstone_gym'), x+3, y, '馆主宿岩', 'story', trainer=6)
    x, y = GYM_ROOMS['room.deepwood_gym']['stage']
    spot('taiyi', Z('room.deepwood_gym'), x+3, y, '馆主苔衣', 'story', trainer=8)
    spot('heart_talk', Z('elder_heart'), 27, 24, '古树下的两张折凳', 'story')
    spot('rival2', Z('elder_heart'), 50, 24, '根桥', 'story')


class ChapterThree:
    """Mixed into wild.Field after Expedition. Public entry points never raise."""

    def init_ch3(self):
        self.ch3 = fresh_state()
        # How long Elderheart stays this time. Not saved: after reopening the room the weather
        # decides again.
        self.ch3_legend_until = 0

    def ch3_both(self, i):
        """Whether this trainer has won both gyms of chapter three."""
        return all(self.seen[i].get(k) == '胜利' for k in GYMS)

    def ch3_seats(self):
        return [0] if self.solo else [0, 1]

    def ch3_visible(self, k):
        """The story places of chapter three are always there; only their content changes."""
        return k in STORY

    def ch3_done(self, i, k):
        """Whether this place needs no hint any more."""
        ch = self.ch3
        if k == 'reluctant':
            return ch['reluctant'][i] is not None
        if k == 'heart_talk':
            return ch['heart'][i] or not self.ch3_both(i)
        if k == 'rival2':
            return ch['rival']['state'] == 'done' or not self.ch3_both(i)
        return k in self.seen[i]

    def ch3_goals(self, i):
        self.ch3_check()
        try:
            return [k for k in GOALS if not self.ch3_goal_done(i, k)]
        except Exception:
            logging.exception('Chapter three goals failed')
            return []

    def ch3_goal_done(self, i, k):
        if k in GYMS or k == 'stele':
            return self.seen[i].get(k) == '胜利'
        if k == 'reluctant':
            return self.ch3['reluctant'][i] is not None
        if k == 'heart_talk':
            return self.ch3['heart'][i]
        if k == 'rival2':
            return self.ch3['rival']['state'] == 'done'
        return False

    def ch3_goal_spot(self, i, k):
        """The talk and the rival duel need both badges; until then point at the missing gym."""
        if k in ('heart_talk', 'rival2') and not self.ch3_both(i):
            return next(g for g in GYMS if self.seen[i].get(g) != '胜利')
        return k

    def ch3_rival_away(self):
        return self.solo and self.ch3['rival']['away_until'] > self.now

    def ch3_legend_window(self):
        """Morning (5 to 10) and the rain has just stopped (within AFTER_RAIN seconds)."""
        if not 5 <= self.life.hour(self.now) < 10 or self.sky in RAINY:
            return False
        return any(self.sky_at(self.now-t) in RAINY for t in range(30, AFTER_RAIN+1, 30))

    def ch3_legend_ready(self):
        """Whether Elderheart is at the old tree, once for the whole world: someone has both gyms
        and the time is right, or this appearance is not over yet.
        It stays until the end of the day, at least LEGEND_STAY seconds, so that it does not
        vanish during a battle. Who may challenge it is checked per player (journey.actions).
        """
        try:
            if not any(self.ch3_both(i) for i in self.ch3_seats()):
                return False
            if self.ch3_legend_window():
                from activities.life import HOUR
                left = (24-self.life.hour(self.now))*HOUR
                self.ch3_legend_until = max(self.ch3_legend_until, self.now+max(LEGEND_STAY, left))
                return True
            return self.now < self.ch3_legend_until
        except Exception:
            logging.exception('Chapter three legend check failed')
            return False

    def sky_at(self, t):
        """Weather at time t, from the same cycle as journey.start_weather."""
        from field.journey import SKY_START, weather_at
        return weather_at(self.life.offset+t-SKY_START)[2]

    def ch3_panel(self, i, key, ticket):
        from field.journey import SPOTS
        try:
            text, buttons, form = self._ch3_panel(i, key)
        except Exception:
            logging.exception('Chapter three panel failed')
            text, buttons, form = '', [], ''
        return dict(ticket=ticket, id=key, title=SPOTS[key]['name'], text=text, buttons=buttons,
                    form=form, level=0)

    def _ch3_panel(self, i, key):
        ch = self.ch3
        if key == 'reluctant':
            mine = ch['reluctant'][i]
            if mine:
                friend = None if self.solo else ch['reluctant'][1-i]
                extra = ''
                if friend and friend != mine:
                    extra = '\n好友选了另一种做法：' + RELUCTANT_LABEL[friend] + '。'
                return RELUCTANT_DONE[mine] + extra, [], 'terracot'
            return RELUCTANT, [[c, RELUCTANT_LABEL[c]] for c in CHOICES], 'terracot'
        if key == 'buoy':
            return BUOY, [], ''
        if key in ('suyan', 'taiyi'):
            lines, gym = (SUYAN, 'sandstone') if key == 'suyan' else (TAIYI, 'deepwood')
            if self.seen[i].get(gym) != '胜利':
                return lines['before'], [], ''
            mine = ch['reluctant'][i]
            return lines['after'] + ('\n' + YOUR_CHOICE[mine] if mine else ''), [], ''
        if key == 'heart_talk':
            if ch['heart'][i]:
                return HEART_DONE, [], ''
            if not self.ch3_both(i):
                return HEART_WAIT, [], ''
            return HEART_TALK, [['listen', '听他们说完']], ''
        if key == 'rival2':
            rival = ch['rival']
            if rival['state'] == 'done':
                hint = rival['hints'][i]
                line = RIVAL_RESULT.get(rival['result'][i] or '', '第二次劲敌战已经结束了。')
                return RIVAL_AWAY + '\n' + line + ('\n' + RIVAL_HINT[hint] if hint else ''), [], ''
            if not self.ch3_both(i):
                return RIVAL_WAIT, [], ''
            if self.ch3_rival_away():
                return RIVAL_AWAY, [], ''
            return RIVAL_READY, [['duel', '接受约战']], ''
        return '', [], ''

    def ch3_resolve(self, i, key, cmd):
        try:
            self._ch3_resolve(i, key, cmd)
        except Exception:
            logging.exception('Chapter three action failed')

    def _ch3_resolve(self, i, key, cmd):
        ch = self.ch3
        if key == 'reluctant' and cmd in CHOICES and ch['reluctant'][i] is None:
            ch['reluctant'][i] = cmd
            self.record(i, RELUCTANT_LOG[cmd])
            return self.notice(i, RELUCTANT_DONE[cmd])
        if key == 'heart_talk' and cmd == 'listen' and not ch['heart'][i] and self.ch3_both(i):
            ch['heart'][i] = True
            self.record(i, HEART_LOG)
            return self.notice(i, '宿岩和苔衣起身告辞，往两个方向走了。')
        if (key == 'rival2' and cmd == 'duel' and ch['rival']['state'] != 'done'
            and self.ch3_both(i)):
            # The mark travels with the invitation into the Trial, so a refused or expired
            # invitation simply leaves no story duel.
            return self.request(i, 'duel', rival2=True)

    def ch3_after_trial(self, trial, outcome):
        """The end of a rival duel. One started at the root bridge (trial.rival2) is recorded as
        the second rival duel with its real result, and the two part for a while.
        Its length does not matter; a retreat or a disconnect does not count and it can be
        repeated.
        """
        try:
            rival = self.ch3['rival']
            if not getattr(trial, 'rival2', False) or rival['state'] == 'done':
                return
            if outcome in ('retreat', 'error'):
                return
            rival.update(state='done', pending=None)
            for seat in trial.seats:
                won = outcome == ('B' if seat != trial.host else 'A')
                rival['result'][seat] = ('draw' if outcome == 'draw' else 'victory' if won
                                         else 'loss')
            # Two players: the host gets the hint towards the city, the other one towards the
            # gorge. Solo: the player gets the city, and the rival has gone to the gorge.
            rival['hints'][trial.host] = 'city'
            if self.solo:
                rival['away_until'] = self.now+AWAY
            else:
                rival['hints'][1-trial.host] = 'canyon'
            for seat in self.ch3_seats():
                self.record(seat, RIVAL_RESULT[rival['result'][seat] or 'draw'])
                hint = rival['hints'][seat]
                if hint:
                    self.record(seat, RIVAL_HINT[hint])
            if self.solo:
                self.record(0, SOLO_AWAY)
                self.notice(0, SOLO_AWAY)
        except Exception:
            logging.exception('Chapter three rival result failed')

    def ch3_check(self):
        """Repair a damaged state by the same rules as when loading."""
        try:
            ch = self.ch3
            r = ch['rival']
            if (len(ch['reluctant']) == 2 and all(c in (None, *CHOICES) for c in ch['reluctant'])
                and len(ch['heart']) == 2 and r['state'] in RIVAL_STATES
                and all(x in RESULTS for x in r['result'])
                and type(r['away_until']) in (int, float) and math.isfinite(r['away_until'])):
                return
        except Exception:
            pass
        logging.warning('Chapter three state repaired')
        self.load_ch3(getattr(self, 'ch3', None))

    def tick_ch3(self):
        self.ch3_check()
        try:
            rival = self.ch3['rival']
            if rival['away_until'] and rival['away_until'] <= self.now:
                rival['away_until'] = 0
                if self.solo:
                    self.record(0, SOLO_BACK)
                    self.notice(0, SOLO_BACK)
            rival['pending'] = None
        except Exception:
            logging.exception('Chapter three tick failed')

    def ch3_view(self, i):
        self.ch3_check()
        try:
            rival = self.ch3['rival']
            return dict(chapter3=dict(reluctant=self.ch3['reluctant'][i],
                                      heart=self.ch3['heart'][i], rival=rival['state'],
                                      result=rival['result'][i], hint=rival['hints'][i],
                                      away=self.ch3_rival_away()))
        except Exception:
            logging.exception('Chapter three view failed')
            return dict(chapter3=None)

    def ch3_decorate(self, i, spots):
        try:
            for s in spots:
                k = s['id']
                if k in STORY:
                    s['done'] = self.ch3_done(i, k)
                if k in ('suyan', 'taiyi'):
                    s['label'] = '和' + s['name'].replace('馆主', '') + '说话'
                if k == 'reluctant':
                    s['label'] = '看看陶俑兵'
        except Exception:
            logging.exception('Chapter three decorate failed')

    def ch3_state(self):
        return copy.deepcopy(self.ch3)

    def load_ch3(self, v):
        """Without this part (old saves) keep the initial state; bad entries fall back to their
        defaults one by one.
        """
        self.init_ch3()
        if not isinstance(v, dict):
            return
        try:
            ch = self.ch3
            rel = v.get('reluctant')
            if isinstance(rel, list):
                ch['reluctant'] = [c if c in CHOICES else None for c in (rel+[None, None])[:2]]
            heart = v.get('heart')
            if isinstance(heart, list):
                ch['heart'] = [h is True for h in (heart+[False, False])[:2]]
            r = v.get('rival') if isinstance(v.get('rival'), dict) else {}
            mine = ch['rival']
            if r.get('state') in RIVAL_STATES:
                mine['state'] = r['state']
            if mine['state'] == 'done':
                res = r.get('result') if isinstance(r.get('result'), list) else []
                mine['result'] = [x if x in RESULTS else None for x in (res+[None, None])[:2]]
                hints = r.get('hints') if isinstance(r.get('hints'), list) else []
                mine['hints'] = [h if h in RIVAL_HINT else None for h in (hints+[None, None])[:2]]
                away = r.get('away_until')
                # Accept only a finite positive number up to now + AWAY, so that an edited save
                # cannot keep the rival away forever.
                ok = type(away) in (int, float) and math.isfinite(away) and away > 0
                mine['away_until'] = min(away, self.now+AWAY) if ok else 0
            # A duel just started is not kept, because battles are not saved.
            mine['pending'] = None
        except Exception:
            logging.exception('Bad chapter three save data; story reset')
            self.init_ch3()
