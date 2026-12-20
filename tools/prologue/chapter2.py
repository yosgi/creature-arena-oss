"""Chapter two story: Chestnut at Maple Bridge station, the split evidence, two co-op fights and the last train.

第二章《被遗弃的伙伴》的剧情状态。Field 混入这一组方法；地点登记也在这里（import 时写进 journey.SPOTS），
所以第二章的全部文案都集中在本文件，文案检查测试（test_chapter2_world）只要扫这一处和 data/i18n/chapter2.json。
- 栗子：枫桥站里每班车都要挨节车厢看一遍的站台猫。三年前它的训练家阿禾坐车去城里看病，那年冬天病重没能回来。
  她的病只是病，和任何人做过的事都没有关系；本章没有反派。
- 分头取证：
  长椅下的旧报箱（mailbox）和售票窗口（window）各藏一半。双人时证据按人保存，谁读到算谁的，
  读信的人开着面板，另一位照样能走动；两人在候车长椅交换。单人读到一半时手记会把另一半补齐。
- 两场合作战（走 journey 的通用挑战流程，coop_only：只能邀请同伴，单人由 AI 同伴接第二席）：
  道岔台的铁皮甲虫群（Lv12）、旧信号塔里护着信件堆的钟表鸮（Lv13）。
- 最后一封信分两页：第一页阿禾写的，在柿子巷七号她妈妈的饼干盒里；第二页是妈妈替她写完寄去车站的，
  线路停运后堆在旧信号塔里。两页都读到才算读完，先读哪页都行。
- 读完信后，傍晚（18 点以后）陪栗子看末班车；之后的第一个早晨它先跟到柿子巷口，
  玩家决定让它同行（随行位，不占队伍）还是搬进阿枫家。两种选择都记进纪念册。
- 剧情状态整片世界共享（和 flags 一样），证据和手记按人记录。每个事件都可选、不挡路、不分先后。
- 所有入口自己吞掉异常：tick / act / restore 不能因为这里抛错。
"""
import copy
import logging

import journey
from journey import SPOTS, spot, plan_trail
from regions import Z

SEARCH = (
    ('bench','看看长椅下的报箱','旧报箱里有两样东西。',(
        ('翻看旧信封','一粒小栗子，画在邮票旁边。寄件地址只剩下了「柿子巷」。'),
        ('翻看退信簿','有一行是阿禾的名字！地址写着柿子巷，门牌号被水泡掉了。'))),
    ('depot','去售票处打听','售票员还记得阿禾。',(
        ('问她住在哪儿','「门牌号？七号呀。每年秋天，她家门口的柿子都得分半棵树给街坊。」'),
        ('问栗子的名字','栗子小时候老去咬门牌。售票员说，七号那个七，缺了一角。'))),
)

STATION = Z('room.maple_station')
TOWER = Z('room.signal_tower')
HOME7 = Z('room.lane_seven')
CAT = 'platcat'
HALVES = ('mailbox', 'window')
CHOICES = (None, 'follow', 'afeng')
TRAIN = ('waiting', 'watched', 'morning', 'chosen')

# ---- 地点 ----
spot('chestnut', STATION, 4, 5, '等车的站台猫', 'story', CAT)
spot('afeng', STATION, 1, 6, '站长阿枫', 'gym', 'locoshell', 12, terrain='sand', ally='platcat',
     bench=['platcat', 'pidgey'], bench_level=10, power=1.2, prize=30)
spot('old_mailbox', STATION, 7, 6, '长椅下的旧报箱', 'story')
spot('ticket_window', STATION, 3, 3, '售票窗口', 'story')
spot('platform_bench', STATION, 9, 5, '候车长椅', 'story')
spot('ahe_mother', HOME7, 4, 4, '阿禾的妈妈', 'story')
spot('tower_owl', TOWER, 5, 5, '护着信件堆的钟表鸮', 'boss', 'clockowl', 13, terrain='electric', ally='murkrow',
     power=1.5, coop_only=True)
spot('letter_pile', TOWER, 8, 7, '塔顶的信件堆', 'story')
spot('switchyard', Z('railside_waste'), 44, 27, '道岔台的铁皮甲虫群', 'boss', 'tinbeetle', 12, terrain='sand',
     ally='tinbeetle', bench=['tinbeetle'], power=1.3, coop_only=True)
# 进化故事霸主「末班车前的巷尾犬」：护着幼崽进化成了护巷犬。可以喂它让路，也可以直接打，结局都温和。
spot('hound', Z('railside_waste'), 12, 25, '末班车前的巷尾犬', 'boss', 'lanewarden', 13, terrain='sand',
     ally='alleyhound', power=1.6, feed='喂它 · 蜂蜜面包 ×1')
spot('chestnut_morning', Z('persimmon_lane'), 7, 23, '早晨跟上来的栗子', 'story', CAT, transient=True)
# 潮汐、牧风道馆复赛：Lv12，只发金币，不再发徽章；要先赢过原来的道馆（after）。
spot('tide_rematch', Z('tide_town'), SPOTS['tide']['x'], SPOTS['tide']['y'], '潮汐道馆 · 复赛', 'gym', 'blastoise', 12, terrain='water',
     ally='azumarill', bench=['golduck', 'marill'], bench_level=11, power=1.25, after='tide', prize=40)
spot('wind_rematch', SPOTS['wind']['z'], SPOTS['wind']['x'], SPOTS['wind']['y'], '牧风道馆 · 复赛', 'gym', 'ampharos', 12, terrain='electric',
     ally='raichu', bench=['jolteon', 'flaaffy'], bench_level=11, power=1.3, after='wind', prize=40)

# 精英：柿子巷的巷尾犬头领、荒地的机车螺（蒸汽蜗进化形）。下标接在第一章两只后面。
ELITES = [('elite14', 'persimmon_lane', 'alleyhound', 50, 16, 12, 'sand', '路边一个饭盒被翻倒了，饭粒撒了一地，旁边全是爪印。'),
          ('elite15', 'railside_waste', 'locoshell', 52, 37, 13, 'sand', '铁轨上结着一圈白白的水垢，摸上去还是温的。')]
for key, zid, form, x, y, lv, land, hint in ELITES:
    z = Z(zid)
    spot(key, z, x, y, '隐秘足迹', 'elite', form, lv, terrain=land, ally=journey.POOLS[z][1], hint=hint)
journey.TRAIL_TEXT.update({
    'elite14': ('爪印绕过一排垃圾桶，桶盖被掀开了一半。', '墙根下有几根灰色的毛，旁边是一只被叼走又扔下的鞋。',
                '柿子树下的阴影里，几双眼睛一起亮了一下。', '巷尾犬头领从树影里走出来，嘴里还叼着半个饭团。它不打算让。', ''),
    'elite15': ('枕木上有一道湿湿的拖痕，冒着淡淡的白汽。', '一截铁轨被烘得发烫，蒸汽贴着地面慢慢飘。',
                '废弃的道岔边，一团白汽一下一下地喷出来，像有人在烧水。', '白汽散开，一只机车螺鸣了一声汽笛，轮子一样的壳沿转了半圈。', ''),
})
journey.TRAIL_COVER.update({'elite14': 'T', 'elite15': 'R'})
for key, *_ in ELITES:
    journey.TRAILS[key] = plan_trail(key)

journey.DETAIL.update({
    'afeng': '站长阿枫把帽子往后一推。「来一场友谊赛？赢了输了都请你喝站台的热茶。」',
    'switchyard': '一群铁皮甲虫挤在道岔上，背壳撞得铁轨叮当响。这条线早停了，可它们还是不肯让开。一个人挡不住，叫上同伴吧。',
    'tower_owl': '钟表鸮蹲在一堆旧信上，脸盘上的指针眉毛竖了起来。它不是坏脾气，它是在替谁看着这些信。',
    'hound': '一只护巷犬横在铁轨边，身后的纸箱里挤着三只小巷尾犬。它的毛竖着，可眼睛一直往你的背包上瞟。',
    'tide_rematch': '馆主海音翻开新一页潮汐表。「这次不发徽章啦。就当我们俩比比，谁的潮水更高。」',
    'wind_rematch': '馆主铃野把风铃挂高了一格。「复赛不发徽章，只发零花钱。风大，站稳了！」',
})
journey.AFTER.update({
    'afeng': '阿枫哈哈笑着给你倒了一杯热茶。「好久没这么痛快了。栗子刚才一直在看你们比赛呢。」',
    'switchyard': '铁皮甲虫们叮叮当当地爬下道岔，排成一队钻回了草丛。铁轨安静下来了。',
    'tower_owl': '钟表鸮扑扑翅膀，从信件堆上挪开了。它脸盘上的指针轻轻转了一格，像是点了点头。',
    'hound': '护巷犬喘着气退了一步，用鼻子把小家伙们拱回纸箱里。它没有再凶你。',
    'tide_rematch': '海音合上潮汐表：「潮水高了一点点，是你的。」',
    'wind_rematch': '铃野拍拍草垛：「风铃都替你响了。」',
})

# 由本文件接管面板的地点，和 journey 里的同名集合保持一致。
STORY = {'chestnut', 'old_mailbox', 'ticket_window', 'platform_bench', 'ahe_mother', 'letter_pile', 'chestnut_morning'}
# 可见性由本文件决定的地点。
VISIBLE = STORY | {'tide_rematch', 'wind_rematch'}
journey.CH2_STORY.update(STORY)
journey.CH2_VISIBLE.update(VISIBLE)
# 第二章的故事目标（路牌和红色感叹号，signs.goal）。
GOALS = ['chestnut', 'evidence', 'switchyard', 'tower_owl', 'ahe_mother', 'last_train']


def fresh_state():
    return dict(chestnut=dict(met=False, train='waiting', choice=None, seat=None),
                evidence=[[], []], swapped=False, pages=dict(home=False, tower=False), done=False, fed=False)


# ---- 对白 ----
CAT_TEXT = ('一只站台猫蹲在一号站台的长椅上，耳朵尖像检票钳一样缺了个小口。它叫栗子。\n'
            '车一进站，它就跳下来，从第一节车厢跑到最后一节，每扇门都要看一遍。车开走了，它再慢慢走回长椅。')
CAT_WAIT = ('栗子把下巴搁在爪子上，眼睛盯着进站的方向。\n'
            '阿枫说：「它在等一个叫阿禾的姑娘。三年前，她从这儿坐车走了。有人说她不要它了……我不信。」')
CAT_LETTER = '栗子还在等车。你口袋里的信沉甸甸的。末班车是傍晚六点十分，也许今天该陪它等完。'
CAT_EVENING = '末班车快进站了。栗子已经蹲在站台边上，尾巴一下一下地扫着地面。'
LAST_TRAIN = ('「开往潮汐镇的末班车就要发车了。」\n'
              '车门一扇扇关上，栗子一扇扇看过去。车开走了，它往你身边挪了挪，把下巴搁在你的膝盖上，第一次没有回长椅。')
CAT_WATCHED = '栗子蜷在你脚边打盹。阿枫说，它今晚头一回睡得这么沉。'
CAT_HOME = '栗子在售票窗底下晒太阳。阿枫说，它晚上睡在他家院子里，早上还是会来站台转一圈，转完就回去吃饭。'
MORNING = ('柿子巷口，背后的脚步声停了。回头一看，是栗子。它头一回离开车站走这么远。\n'
           '阿枫追了上来，扶着膝盖喘气：「它愿意跟你走就带上吧。我家院子也还有地方，它想住多久都行。」')
MAILBOX = '长椅底下塞着一个旧报箱，锁早就锈开了。' + SEARCH[0][2]
WINDOW = '售票窗口里，售票员正在给车票盖章。' + SEARCH[1][2]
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
# 交换证据前，两人各凭自己那一半得出的结论（STORY：可能相反）。
THINK = {
    'mailbox': '「信退回来了……她是不是搬走了，不要栗子了？」',
    'window': '「她家门牌是七号，门口有棵柿子树。她不像会丢下栗子的人，一定是回不来。」',
}
BENCH_EMPTY = '候车长椅上空着一个猫窝大小的位置。坐下来，能看见整条站台。'
BENCH_SWAPPED = '你们把两半线索拼在一起：退回来的信，和柿子巷七号。答案要去那扇门后面找。'


class ChapterTwo:
    """Mixed into wild.Field after ChapterOne. Public entry points never raise."""

    def init_ch2(self):
        self.ch2 = fresh_state()

    # ---- 状态 ----
    def ch2_halves(self, i):
        return [h for h in HALVES if h in self.ch2['evidence'][i]]

    def ch2_full(self, i):
        return len(self.ch2_halves(i)) == len(HALVES)

    def ch2_visible(self, k):
        try:
            cat = self.ch2['chestnut']
            if k == 'chestnut':
                return cat['train'] != 'morning' and cat['choice'] != 'follow'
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
        if k == 'chestnut':
            return cat['met'] and not (self.ch2['done'] and cat['train'] == 'waiting')
        if k == 'old_mailbox':
            return 'mailbox' in self.ch2['evidence'][i]
        if k == 'ticket_window':
            return 'window' in self.ch2['evidence'][i]
        if k == 'platform_bench':
            # 看一眼不算：自己手里两半都齐了，长椅的标记才收起（评审 C7）。
            return self.ch2['swapped'] or self.solo or self.ch2_full(i)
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
        if k == 'chestnut':
            # 先读完信、陪它看了车、甚至已经做了选择，都算认识栗子了（评审 C1：不能卡在一个看不见的目标上）。
            cat = self.ch2['chestnut']
            return cat['met'] or cat['train'] != 'waiting' or cat['choice'] is not None
        if k == 'evidence':
            return self.ch2_full(i) or self.ch2['done']
        if k in ('switchyard', 'tower_owl'):
            return self.ch2_beaten(k)
        if k == 'ahe_mother':
            return self.ch2['done']
        if k == 'last_train':
            return self.ch2['chestnut']['choice'] is not None
        return True

    def ch2_goal_spot(self, i, k):
        if k == 'evidence':
            # 两人手里的拼起来齐了才去长椅对一对；没齐就指向还没人读过的那一半（评审 C2）。
            mine = set(self.ch2_halves(i))
            both = mine | set(self.ch2['evidence'][1-i]) if not self.solo else mine
            if both == set(HALVES):
                return 'platform_bench'
            return 'old_mailbox' if 'mailbox' not in both else 'ticket_window'
        if k == 'ahe_mother' and self.ch2['pages']['home'] and not self.ch2['pages']['tower']:
            return 'letter_pile'
        if k == 'last_train':
            return 'chestnut_morning' if self.ch2['chestnut']['train'] == 'morning' else 'chestnut'
        return k

    # ---- 调查面板 ----
    def ch2_panel(self, i, key, ticket):
        try:
            text, buttons, form = self._ch2_panel(i, key)
        except Exception:
            logging.exception('Chapter two panel failed')
            text, buttons, form = '', [], ''
        return dict(ticket=ticket, id=key, title=SPOTS[key]['name'], text=text, buttons=buttons, form=form, level=0)

    def _ch2_panel(self, i, key):
        cat, pages, ev = self.ch2['chestnut'], self.ch2['pages'], self.ch2['evidence']
        hour = self.life.hour(self.now)
        if key == 'chestnut':
            # 还没打过招呼的话，什么时候来都能先蹲下来认识它（评审 C1）。
            meet = [['meet', '在它旁边蹲下']] if not cat['met'] else []
            if cat['choice'] == 'afeng':
                return CAT_HOME, meet, CAT
            if cat['train'] == 'watched':
                return CAT_WATCHED, meet, CAT
            if self.ch2['done'] and 18 <= hour < 24:
                return CAT_EVENING, meet + [['watch', '坐在栗子旁边']], CAT
            if self.ch2['done']:
                return CAT_LETTER, meet, CAT
            return (CAT_TEXT if not cat['met'] else CAT_WAIT), meet, CAT
        if key == 'chestnut_morning':
            return MORNING, [['follow', '拍拍背包，邀它一起走'], ['afeng', '陪它去看看阿枫家的院子']], CAT
        if key in ('old_mailbox', 'ticket_window'):
            row = SEARCH[0] if key == 'old_mailbox' else SEARCH[1]
            text = MAILBOX if key == 'old_mailbox' else WINDOW
            return text, [[('a', 'b')[n], label] for n, (label, _) in enumerate(row[3])], ''
        if key == 'platform_bench':
            if self.ch2['swapped']:
                return BENCH_SWAPPED, [], ''
            mine, theirs = self.ch2_halves(i), [h for h in HALVES if h in ev[1-i]]
            if self.solo:
                if not mine:
                    return BENCH_EMPTY, [], ''
                return BENCH_EMPTY + '\n你翻着手记，把两半线索并排写下：退回来的信，和柿子巷七号。', [], ''
            if not mine and not theirs:
                return BENCH_EMPTY + '\n报箱和售票窗口各藏着一半线索。分头去找，再回这儿碰头吧。', [], ''
            lines = [BENCH_EMPTY]
            if len(mine) == 1:
                lines.append('你想：' + THINK[mine[0]])
            if len(theirs) == 1:
                lines.append('好友想：' + THINK[theirs[0]])
            if set(mine) | set(theirs) == set(HALVES) and not (self.ch2_full(i) and self.ch2_full(1-i)):
                lines.append('你们的线索拼起来正好是完整的。说出来对一对吧。')
                return '\n'.join(lines), [['swap', '交换线索']], ''
            if len(mine) < len(HALVES):
                lines.append('还差一半线索。')
            return '\n'.join(lines), [], ''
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
        if key == 'chestnut' and cmd == 'meet' and not cat['met']:
            cat['met'] = True
            self.ch2_tell('在枫桥站遇到了站台猫栗子。它每天迎每一班车，挨节车厢看，等一个叫阿禾的姑娘。')
            return self.notice(i, '栗子看了你一眼，又转回去盯着进站的方向。')
        if key in ('old_mailbox', 'ticket_window') and cmd in ('a', 'b'):
            n = 0 if key == 'old_mailbox' else 1
            label, text = SEARCH[n][3][0 if cmd == 'a' else 1]
            self.notice(i, text)
            return self.ch2_take(i, HALVES[n], text)
        if key == 'platform_bench' and cmd == 'swap' and not self.solo and not self.ch2['swapped']:
            if set(self.ch2_halves(i)) | set(ev[1-i]) != set(HALVES):
                return
            for seat in (0, 1):
                ev[seat] = list(HALVES)
                self.record(seat, '在候车长椅和好友交换了线索：一半是退回来的信，一半是柿子巷七号的门牌。')
                self.notice(seat, BENCH_SWAPPED)
            self.ch2['swapped'] = True
            return
        if key == 'ahe_mother' and cmd == 'read' and not pages['home']:
            pages['home'] = True
            self.ch2_tell('在柿子巷七号见到了阿禾的妈妈。阿禾三年前去城里看病，那年冬天没能回来。读到了最后一封信的第一页。')
            self.notice(i, PAGE_HOME)
            return self.ch2_finish(i)
        if key == 'letter_pile' and cmd == 'read' and not pages['tower'] and self.ch2_beaten('tower_owl'):
            pages['tower'] = True
            self.ch2_tell('在旧信号塔的信件堆里找到了最后一封信的第二页，落款是柿子巷七号。')
            self.notice(i, PAGE_TOWER)
            return self.ch2_finish(i)
        if key == 'chestnut' and cmd == 'watch' and self.ch2['done'] and cat['train'] == 'waiting':
            if not 18 <= self.life.hour(self.now) < 24:
                return self.notice(i, '末班车还没到呢。傍晚六点以后再来吧。')
            cat.update(train='watched', met=True)
            self.ch2_tell('陪栗子看完了末班车。车开走以后，它第一次没有回长椅。')
            return self.notice(i, LAST_TRAIN)
        if key == 'chestnut_morning' and cmd in ('follow', 'afeng') and cat['train'] == 'morning':
            cat.update(train='chosen', choice=cmd, seat=(0 if self.solo else i) if cmd == 'follow' else None)
            line = ('栗子跟着你出发了。它不进精灵球，就走在队伍外面，一步一回头，看一眼车站的方向。' if cmd == 'follow' else
                    '栗子搬进了阿枫家的院子。早上它还会去站台转一圈，转完就回家吃饭。')
            for seat in ([0] if self.solo else [0, 1]):
                self.record(seat, '纪念册 · ' + line)
                self.seen[seat]['chestnut'] = line
            return self.notice(i, line)

    def ch2_take(self, i, half, text):
        """拿到一半证据。单人时手记把另一半补齐（两半都读得到）。"""
        mine = self.ch2['evidence'][i]
        if half not in mine:
            mine.append(half)
            self.record(i, '线索 · ' + text)
        if self.solo:
            other = HALVES[1-HALVES.index(half)]
            if other not in mine:
                n = HALVES.index(other)
                rest = '　'.join(t for _, t in SEARCH[n][3])
                mine.append(other)
                self.record(i, '手记补齐 · ' + rest)
                self.notice(i, '你翻开手记，把另一半也补上了：\n' + rest)

    def ch2_tell(self, line):
        for seat in ([0] if self.solo else [0, 1]):
            self.record(seat, line)

    def ch2_finish(self, i):
        pages = self.ch2['pages']
        if self.ch2['done'] or not (pages['home'] and pages['tower']):
            return
        self.ch2['done'] = True
        self.life.coins[i] += 20
        self.ch2_tell('读完了阿禾的最后一封信。「如果有一天它愿意跟别人走了，请不要告诉它，我还在等它。」')
        self.notice(i, '最后一封信读完了。阿姨塞给你一袋柿饼 · 金币 +20\n傍晚六点十分有末班车。')

    def ch2_won(self, i, k):
        """通用挑战赢了以后（journey.finish_trial 调用）。"""
        try:
            if k in ('switchyard', 'tower_owl', 'hound') and k not in self.flags:
                self.flags[k] = journey.AFTER[k]
        except Exception:
            logging.exception('Chapter two win hook failed')

    def ch2_feed(self, i, key):
        """用蜂蜜面包让护巷犬让路。"""
        try:
            if key != 'hound' or key in self.flags or self.life.bags[i]['bread'] < 1:
                return
            self.life.bags[i]['bread'] -= 1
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

    # ---- 每帧 ----
    def tick_ch2(self):
        self.ch2_check()
        try:
            c = self.ch2['chestnut']
            # 看完末班车以后的第一个早晨，栗子跟到柿子巷口。
            if c['train'] == 'watched' and 6 <= self.life.hour(self.now) < 12:
                c['train'] = 'morning'
                for seat in ([0] if self.solo else [0, 1]):
                    self.notice(seat, '天亮了。柿子巷口好像有谁在等你。')
        except Exception:
            logging.exception('Chapter two tick failed')

    # ---- 给客户端 ----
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
                if k in ('chestnut', 'chestnut_morning'):
                    s['label'] = '看看栗子'
        except Exception:
            logging.exception('Chapter two decorate failed')

    # ---- 存档 ----
    def ch2_state(self):
        return copy.deepcopy(self.ch2)

    def load_ch2(self, v):
        """旧存档没有这一段：保持初始状态。坏数据逐项丢回默认值。"""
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
            if cat.get('choice') in CHOICES and (cat.get('choice') is None) == (c['train'] != 'chosen'):
                c['choice'] = cat.get('choice')
            elif c['train'] == 'chosen':
                c['train'] = 'morning'
            seat = cat.get('seat')
            if c['choice'] == 'follow':
                c['seat'] = seat if type(seat) is int and seat in (0, 1) else 0
            ev = v.get('evidence')
            if isinstance(ev, list) and len(ev) == 2:
                mine['evidence'] = [[h for h in HALVES if isinstance(e, list) and h in e] for e in ev]
            mine['swapped'] = v.get('swapped') is True
            pages = v.get('pages') if isinstance(v.get('pages'), dict) else {}
            mine['pages'] = dict(home=pages.get('home') is True, tower=pages.get('tower') is True)
            mine['done'] = v.get('done') is True and mine['pages']['home'] and mine['pages']['tower']
            mine['fed'] = v.get('fed') is True
            if not mine['done'] and c['train'] != 'waiting':
                c.update(train='waiting', choice=None, seat=None)
        except Exception:
            logging.exception('Bad chapter two save data; story reset')
            self.init_ch2()
