"""Tide town: the errand for Uncle Qiao, the gym leader's clue and Ampharos under the lighthouse.

One story for the team: the bread may lie in either bag, and what one trainer decides at the
lighthouse is decided for both. Saves still hold one entry per trainer.
"""

from copy import deepcopy
from dataclasses import replace
from math import dist

from activities import shop
from field.awake import waits_for
from field.dialogue import ALONE, JOINT, SPENDING
from field.movement import direction
from field.together import WITNESS
from i18n import listing, say, segments, spoken
from stories.dragon_photo import LEAD, OLD, PHOTO_FLAG, PHOTO_PANELS, PRINT, DragonPhoto
from stories import gym_practice, scenes, tide_folk, tide_people
from stories.bay_data import GIVEN as PHOTO_GIVEN
from stories.episode import COMMON, Episode, Once
from stories.lamplight import LAMP_KEY, LAMP_ROOMS
from stories.tide_scenes import TideScenes
from world.places import SPOTS
from world.regions import OUTDOORS, ROOMS, TILE, TOWN, Z, center, counter_cell

DRAGON = 'lamplight'  # the place where Ampharos sits
JOINT[DRAGON] = ('give_bread', 'keep_bread')
ALONE.add(DRAGON)
LETTER, SAME = 'tide_letter', 'tide_letter_same'
LETTERS_FLAG = 'tide_letters'
JOINT[LETTER] = ('write', 'later')
ALONE.add(LETTER)
SPENDING.add('write')  # nobody writes for a friend who has put the controller down

OPENING = (
    ('B', '等等我！鞋带，鞋带还没系好！'),
    ('A', '走走走！八枚徽章，我今天就要拿第一枚。'),
    ('B', '你昨晚是不是一夜没睡？'),
    ('A', '……睡了一会儿。'),
    ('B', '那说好了，冠军赛那天，站在你对面的得是我。'),
    ('A', '行啊。到时候别哭鼻子。'),
    ('B', '谁哭还不一定呢！'),
    ('A', '先去潮汐道馆，比谁先到！'),
    ('B', '急什么！先去草丛里练一场。打不过馆主，哭的就是你。'),
)
PRACTICE = 'tide_practice'  # goal: the tall grass of the north meadow (tt_tuft in world/maps/tide_town.py)
GRASS = gym_practice.PLACES['tide'].grass[1:]
PRACTISED_NOTE = '在草丛里赢下了第一场。'
PRACTISED = 'tide_practised'  # flag: they have won a battle, so the gym is not the first one of their lives
# What the friend says then. Uncle Qiao calls only while nobody has spoken to him yet.
WON, WON_CALLED = '赢了！', '赢了！……咦，灯塔那边，乔叔好像在叫我们。'
WON_ASK, WON_GYM = '赢了！走，去道馆问问海音。', '赢了！走，去道馆！'
QUEST = '乔叔：「哎，你们俩来得正好！灯塔下面那只电龙，好几天没正经吃东西了，愁得我也吃不下。」\n乔叔：「我今天得守着灯塔，走不开。帮我跑一趟面包房，买三份蜂蜜面包行不行？每人三十金币，剩下的当跑腿费。」'
MEET = (
    ('B', '电龙，吃饭啦！刚出炉的，还烫手呢。'),
    ('旁白', '电龙没有回头，一直望着海面。'),
    ('A', '喂，蜂蜜味的哦？'),
    ('B', '等一下，你看。它连耳朵都没动。'),
    ('A', '馆主海音天天在水边，她肯定知道怎么回事。'),
    ('B', '走，去问问。'),
)
# Without bread in the bags yet.
MEET_EMPTY = (
    ('B', '电龙？你好呀。'),
    ('旁白', '电龙没有回头，一直望着海面。'),
    ('A', '喂——这边！'),
    ('B', '等一下，你看。它连耳朵都没动。'),
    ('A', '馆主海音天天在水边，她肯定知道怎么回事。'),
    ('B', '走，去问问。'),
)
# What one of them says when the friend is somewhere else: '*' is whoever is there.
MEET_ALONE = (
    ('*', '电龙，吃饭啦！刚出炉的，还烫手呢。蜂蜜味的哦？'),
    ('旁白', '电龙没有回头，一直望着海面。'),
    ('*', '……连耳朵都没动。馆主海音天天在水边，她肯定知道怎么回事。去问问。'),
)
MEET_EMPTY_ALONE = (
    ('*', '电龙？你好呀。喂——这边！'),
    ('旁白', '电龙没有回头，一直望着海面。'),
    MEET_ALONE[2],
)
REVEAL = (
    ('海音', '打得不错。徽章拿好，别掉水里。'),
    ('A', '第一枚！我就说能拿到吧！'),
    ('B', '海音馆主，灯塔下面那只电龙……它在等谁呀？'),
    ('海音', '它的训练家。一周前出的海。'),
    ('海音', '船到现在还没回来。它就一直坐在那儿，一步也不肯挪。'),
    ('A', '那我们出海去找！'),
    ('B', '你连船都没有。先让它吃口东西吧。'),
    ('A', '……嗯。先回去看看它。'),
)
REVEAL_ALONE = (
    REVEAL[0],
    ('*', '第一枚！我就说能拿到吧！……海音馆主，灯塔下面那只电龙，它在等谁呀？'),
    REVEAL[3], REVEAL[4],
    ('*', '那我出海去找！'),
    ('海音', '你连船都没有。先让它吃口东西吧。'),
    ('*', '……嗯。先回去看看它。'),
)
RETURN = (
    ('B', '电龙，我们知道你在等谁了。'),
    ('A', '我们正好要出远门。路上见到他，我第一个告诉你。'),
    ('B', '你得吃饭呀。他回来一看你瘦了，准要念叨半天。'),
    ('旁白', '电龙终于转过头，看向你们，轻轻叫了一声。'),
)
RETURN_ALONE = (  # as many lines: it turns its head at the fourth
    ('*', '电龙，我知道你在等谁了。'),
    ('*', '我正好要出远门。路上见到他，我第一个告诉你。'),
    ('*', RETURN[2][1]),
    ('旁白', '电龙终于转过头，看向你，轻轻叫了一声。'),
)
# For whoever was not there when Coraline told it, or closed it half way: in place of the first line.
CLUE = ('旁白', '海音说，它在等它的训练家。那个人一周前出的海，到现在还没回来。')
# Back with the bread before anyone knows whom it waits for: it is hungry, but that is not what it wants.
EARLY = (
    ('旁白', '面包还热着。电龙的鼻子动了动，又转回去望着海。'),
    ('A', '闻到了！它明明饿了嘛。'),
    ('B', '它心里有事，吃不下。得先知道它在等谁。去潮汐道馆，问问海音。'),
)
EARLY_ALONE = (
    EARLY[0],
    ('*', '闻到了，还是不吃……它心里有事。得先知道它在等谁。去潮汐道馆，问问海音。'),
)
# Uncle Qiao then. The bread keeps: whoever bought it early has done nothing wrong.
QIAO_EARLY = '「面包先揣好，放一会儿也好吃。它不是不饿，是心里有事。你去潮汐道馆问问海音，它在等谁。」'
QIAO_ASK = '「它还是不理人？海音天天看海，这种事问她准没错。她在潮汐道馆，码头东边。」'
# Coraline knows, and says so before the battle.
CORALINE_KNOWS = ('海音', '灯塔下那只电龙？我知道它在等谁。先陪我打完这一场，我慢慢跟你说。')
CORALINE_BACK = ('海音', '又来啦？')
CORALINE_TRAIN = '现在还差一点。{advice}我等着。'
CORALINE_WAITS = ('海音', '伙伴还没怎么打过架吧？门外草丛里先练一场，我不急。')
# Told in full to each trainer until they have heard it (field/dialogue.py, long talks).
QUEST_TALK, MEET_TALK, CLUE_TALK = 'tide_quest', 'tide_meet', 'tide_clue'
GIVEN = (('B', '吃了吃了！你看，它在嚼！'), ('A', '慢点吃，没人跟你抢。'))
GIVEN_ALONE = (('*', '吃了吃了！慢点吃，没人跟你抢。'),)
COAT = ('乔叔', '我劝了好几天，嘴皮子都磨破了，它就是不理我。这件赶海雨衣你拿着，海边的雨说来就来，别着凉。')
KEPT = (('A', '路还长，面包我们先留着。'), ('B', '那下次来，给它带个更大的。'))
KEPT_ALONE = (('*', '路还长，面包我先留着。下次来，给你带个更大的。'),)
GIVE = '电龙闻了闻面包，低下头，慢慢吃了起来。'
KEEP = '两位训练家陪电龙坐了一会儿。电龙轻轻叫了一声，又转过头望向海面。'
KEEP_ALONE = '你陪电龙坐了一会儿。电龙轻轻叫了一声，又转过头望向海面。'
# The two sheets of letter paper. What is written on them is only told at the very end of the
# journey (docs/story_homecoming.md); until then nothing may show or hint at the words.
LETTER_ASK = (
    ('乔叔', '等等，还有一样东西。'),
    ('旁白', '乔叔带来两张信纸，角都压弯了。'),
    ('乔叔', '出远门的人，给自己写句话吧。我替你们收着，到时候寄给你们。'),
)
LETTER_AGAIN = (('乔叔', '信纸我还留着呢，两张。现在写？'),)
# Closed without an answer, perhaps by mistake: he can be asked again at once.
LETTER_CLOSED = '乔叔：「纸我先揣着。想写了，再叫我一声。」'
LETTER_LATER = (('乔叔', '不急。纸又不会跑。明天我再问你们。'),)
# Said once a day; after that he talks about other things.
LETTER_WAIT = '「信纸有两张呢。等你们俩都得空，到灯塔下来找我。」'
LETTER_INDOORS = '「信纸我备好了，两张。天亮了来灯塔下找我，挨着电龙写。」'
PHOTO_WAIT = '「合照还没拍呢！你去电龙边上喊我，我拿相机。」'
# The letters are begun, but one of them left before the pages were turned over.
LETTER_KEPT = '「信在我这儿收着呢，还没翻开。等你们俩都在，手上也没别的事，再一起翻。」'
LETTER_KEPT_INDOORS = '「信在我这儿收着呢，还没翻开。天亮了到灯塔下来，挨着电龙一起翻。」'
REMINDERS = (LETTER_WAIT, LETTER_INDOORS, PHOTO_WAIT, LETTER_KEPT, LETTER_KEPT_INDOORS)
LETTER_SAME = (
    ('B', '写好了。不许看！'),
    ('A', '谁要看你的。……我数三下，一起翻。'),
    ('旁白', '两张信纸并排摊开。谁都没说话。'),
    ('B', '……你抄我的。'),
    ('A', '我先写完的！'),
    ('乔叔', '哟。一个字都不差。'),
    ('乔叔', '写了什么，咱们先都不说。等哪天信寄到你们手里，再打开看。'),
    ('旁白', '乔叔把两张信纸叠在一起，放进饼干盒，盖子按了两下。'),
)
LETTER_NOTE = '我们各写了一句话，乔叔收在饼干盒里。两张纸上，写的是同一句。'
LEAVE = (
    ('A', '第一枚到手！下一个去哪儿？'),
    ('B', '穿过风车草原就是牧场，那边也有道馆。'),
    ('B', '听说还有现挤的牛奶。'),
    ('A', '你就惦记吃的。走走走！'),
)
LEAVE_ALONE = (
    ('*', '第一枚到手！穿过风车草原就是牧场，那边也有道馆。'),
    ('*', '听说还有现挤的牛奶。走走走！'),
)
STORY_SPOTS = {'tide_opening', 'tide_quest', 'tide_bakery', 'tide_reveal', 'tide_departure',
               'tide_outcome', LETTER, SAME, 'meadow_mill', 'meadow_result'} | PHOTO_PANELS
QUEST_LATE = (('乔叔', '你们俩有一个答应帮我跑一趟了。灯塔下面那只电龙，好几天没正经吃东西了，愁得我也吃不下。'),)
REWARD = 'fisher'
AMOUNT = 3
BESIDE_IT = 110  # pixels: a friend further off is not in the picture beside it, and says nothing


class TideStory(TideScenes, DragonPhoto):
    def init_tide_story(self):
        self.tide_story = dict(active=False, met=False, heard=False, accepted=False,
                               deferred=[False, False], choice=[None, None], opening=[False, False],
                               departure=[False, False], photo=None, letters=None, asked=None,
                               since=None, treat=[None, None],  # days: of the choice, of Maizi's last bun
                               advised=[False, False])  # Coraline gave her advice on that
        self.tide_said = {}  # (trainer, resident) -> (part of the day, how often asked)
        self.tide_last = {}  # (trainer, resident) -> the last line
        self.tide_advised = [None, None]  # ticket of the page with that advice
        self.qiao_word = [None, None]  # what Uncle Qiao is saying to each of them
        self.tide_cheer = True  # the friend says something about their first victory
        self.qiao_reminded = {}  # (trainer, what about) -> the day he said so
        self.init_dragon()
        self.init_tide_scenes()

    def start_tide_story(self):
        self.tide_story['active'] = True
        for i in ([0] if self.solo else [0, 1]):
            self.tide_open(i, 'tide_opening')
        # They look at each other: a partner stands behind its trainer, and above them the marks of the talk
        # would lie on it.
        a, b = self.players
        a['face'], b['face'] = (direction(b['pos'][0]-a['pos'][0], b['pos'][1]-a['pos'][1]),
                                direction(a['pos'][0]-b['pos'][0], a['pos'][1]-b['pos'][1]))

    def tide_state(self):
        return deepcopy(self.tide_story)

    def load_tide_story(self, value):
        self.init_tide_story()
        if not isinstance(value, dict) or value.get('active') is not True:
            return
        self.tide_story['active'] = True
        for k in ('met', 'heard', 'accepted'):
            self.tide_story[k] = value.get(k) is True
        for k in ('deferred', 'opening', 'departure', 'advised', 'choice'):
            vals = value.get(k)
            if not isinstance(vals, list) or len(vals) != 2:
                continue
            if k == 'choice':
                self.tide_story[k] = [v if v in ('give', 'keep') else None for v in vals]
            else:
                self.tide_story[k] = [v is True for v in vals]
        self.load_dragon_photo(value)
        letters = value.get('letters')
        if isinstance(letters, dict) and type(letters.get('day')) is int:
            self.tide_story['letters'] = dict(day=max(0, letters['day']), shown=letters.get('shown') is True,
                                              told=letters.get('told') is True)
        elif LETTERS_FLAG in self.flags:
            self.tide_story['letters'] = dict(day=0, shown=False, told=False)
        for k in ('asked', 'since'):
            if type(value.get(k)) is int:
                self.tide_story[k] = value[k]
        treat = value.get('treat')
        if isinstance(treat, list) and len(treat) == 2:
            self.tide_story['treat'] = [v if type(v) is int else None for v in treat]
        self.tide_unify()
        # opening the game again after a while also counts as coming back to see it
        self.dragon_away = [True, True]
        # Restore a finished choice directly, without spending or paying again.
        if any(self.tide_story['choice']):
            self.tide_story['accepted'] = True

    def tide_seats(self):
        return [0] if self.solo else [0, 1]

    def tide_unify(self):
        """Older saves let each trainer choose alone, which left the other one asked again."""
        story = self.tide_story
        chosen = [story['choice'][i] for i in self.tide_seats() if story['choice'][i]]
        if chosen:
            self.tide_choose('give' if 'give' in chosen else 'keep')
        for k in ('deferred', 'departure'):
            if any(story[k][i] for i in self.tide_seats()):
                for i in self.tide_seats():
                    story[k][i] = True

    def tide_choose(self, choice):
        """The choice of the team. The raincoat is a present for both."""
        for i in self.tide_seats():
            self.tide_story['choice'][i] = choice
            if choice == 'give' and REWARD not in self.life.wardrobe[i]:
                self.life.wardrobe[i].append(REWARD)

    def tide_lines(self, rows):
        names = {'A': self.players[0].get('name') or '主角 A',
                 'B': self.players[1].get('name') or '主角 B'}
        return listing([line if speaker == '旁白' else
                        say('{speaker}：「{words}」', speaker=names.get(speaker, speaker), words=line)
                        for speaker, line in rows], '\n')

    def tide_pair(self, i):
        """Whether the friend is near enough to say their lines, as it was when this talk was first read:
        nobody's page changes while they read it."""
        if self.solo:
            return True
        ticket = self.panel[i][1] if self.panel[i] else self.ticket
        kept = self.__dict__.setdefault('tide_pairs', {})  # rooms from before have none
        if ticket not in kept:
            j = self.company(i)
            near = j is not None and dist(self.players[i]['pos'], self.players[j]['pos']) <= (
                BESIDE_IT if self.players[i]['region'] == TOWN else WITNESS)
            for old in [t for t in kept if t < ticket-8]:
                del kept[old]
            kept[ticket] = near
        return kept[ticket]

    def qiao_beside(self, ticket):
        """Where Uncle Qiao was when this page was opened: he walks on, but what is being read stays."""
        if self.__dict__.get('qiao_seen', (None,))[0] != ticket:
            qiao = self.life.residents[4]
            self.qiao_seen = (ticket, 'near' if self.near_dragon_stands(qiao) else 'town' if qiao.z == TOWN else 'home')
        return self.qiao_seen[1]

    def tide_cast_lines(self, i, rows, alone):
        """rows with the friend beside, else what this trainer says alone."""
        return self.tide_lines(rows if self.tide_pair(i) else
                               [('AB'[i] if who == '*' else who, line) for who, line in alone])

    def tide_seen_gym(self):
        return any(row.get('tide') == '胜利' for row in self.seen[:1 if self.solo else 2])

    def tide_hear(self):
        """Haiyin's news belongs to both trainers, and is written down once."""
        story = self.tide_story
        if not story['heard']:
            story['heard'] = True
            for seat in ([0] if self.solo else [0, 1]):
                self.record(seat, '海音说：电龙的训练家一周前出海，至今没有回来。')
            self.want_save = True

    def tide_reveal(self, i):
        self.tide_hear()
        self.tide_open(i, 'tide_reveal')

    def tide_talk(self, i, resident):
        if not self.tide_story['active']:
            return False
        if resident == 4:
            if any(self.tide_story['choice']):
                if self.qiao_errand(i):
                    return True
                self.qiao_word[i] = self.qiao_reminds(i) or '「'+str(tide_people.words(self, i, 4))+'」'
            else:
                self.qiao_word[i] = None
            self.tide_open(i, 'tide_quest')
            return True
        if resident == 5:
            if 'road' not in self.flags and 'meadow_mill' not in self.flags:
                self.flags['meadow_mill'] = '小穗说，卡比兽挡住了去牧场送面粉的道路。'
                self.record(i, self.flags['meadow_mill'])
                self.want_save = True
            self.mill_talk(i)
            self.tide_open(i, 'meadow_mill')
            return True
        return False

    def tide_point(self, i, key, ticket):
        story = self.tide_story
        title, text, buttons, form, photo = '', '', [], '', None
        count = self.team_has(i, 'bread')
        choice = story['choice'][i]
        fed = 'give' in story['choice']
        if key == 'tide_opening':
            title, text = '出发的早晨', self.tide_lines(OPENING)
            buttons = [['continue', '开始冒险']]
        elif key == 'tide_quest':
            title = '乔叔'
            if choice:
                text = self.qiao_word[i] or '「又来看它啦？你们一来，它坐得都直一点。」'
            elif story['accepted']:
                text = ('「香味都飘到我这儿了。快去吧，趁热给它。」' if count >= AMOUNT and not story['met'] else
                        (QIAO_EARLY if count >= AMOUNT else QIAO_ASK) if story['met'] and not story['heard'] else
                        '「是在等人啊……怪不得。面包拿去给它，这回它肯吃。」' if story['heard'] and count >= AMOUNT else
                        '「是在等人啊……怪不得。那更得让它吃点。面包房在镇子东边，蜂蜜的，三份。」' if story['heard'] else
                        '「面包房在镇子东边，闻着香味走就到。蜂蜜的，三份，别买成咸的啊。」')
                if not story['heard'] and self.told_long(i, QUEST_TALK, ticket):
                    text = self.tide_lines(QUEST_LATE) + '\n' + text
                    buttons = [['continue', '继续']]
            else:
                text = QUEST
                self.told_long(i, QUEST_TALK, ticket)  # these are the words in full
                buttons = [['accept', '接受委托 · 每人 30 金币'], ['later', '暂时不帮忙']]
        elif key == 'tide_reveal':
            self.told_long(i, CLUE_TALK, ticket)
            title, text = '海音 · 电龙的主人', self.tide_cast_lines(i, REVEAL, REVEAL_ALONE)
            buttons = [['continue', '继续']]
        elif key == 'tide_departure':
            title, text = '下一站 · 风车草原', self.tide_cast_lines(i, LEAVE, LEAVE_ALONE)
            buttons = [['continue', '继续冒险']]
        elif key == 'meadow_mill':
            title, text = '小穗', self.tide_lines(self.mill_words(i))
            buttons = [['continue', '继续']]
        elif key == 'meadow_result':
            title = '通往牧场的路'
            text = self.tide_lines(self.result_rows(i))
            buttons = [['continue', '继续冒险']]
        elif key == 'tide_outcome':
            title = '电龙'
            if choice == 'give':
                text = GIVE + '\n' + self.tide_cast_lines(i, (*GIVEN, COAT), (*GIVEN_ALONE, COAT)) + '\n获得时装：赶海雨衣'
            else:
                text = (KEEP if self.tide_pair(i) else KEEP_ALONE) + '\n' + self.tide_cast_lines(i, KEPT, KEPT_ALONE)
                if fed:
                    text += '\n电龙已经肯吃东西了，抬头欢迎你。'
            buttons = [['continue', '继续']]
        elif key == LETTER:
            title = '两张信纸'
            text = self.tide_lines(LETTER_ASK if self.told_long(i, LETTER, ticket) else LETTER_AGAIN)
            buttons = [['write', '写一句'], ['later', '先不写']]
        elif key == SAME:
            title, text = '两张信纸', self.tide_lines(LETTER_SAME)
            buttons = [['continue', '交给乔叔收好']]
        elif key in PHOTO_PANELS or key == OLD:
            title, text, buttons, photo = self.photo_panel(i, key)
        elif key == DRAGON:
            title, form = '电龙', 'ampharos'
            qiao = self.qiao_beside(ticket)
            if choice:
                if self.dragon_photo():
                    text = self.dragon_greeting()
                else:
                    text = ('电龙已经肯吃东西了，抬头欢迎你。' if fed else
                            '电龙认出了你，轻轻叫了一声，又望向海面。')
                    buttons.append(['photo', '和电龙拍张合照'])
                if self.told_long(i, CLUE_TALK, ticket):
                    text = CLUE[1] + '\n' + text
                buttons.append(['pet', '和它打个招呼'])
                # Keep this clue about the rescue on its own; the harbour story continues from it.
                if self.tide_badge_ready(i):
                    buttons.append(['stay', '陪电龙坐一会儿'])
                elif PHOTO_GIVEN in self.flags and self.seen[i].get('lamplight') != 'done':
                    text += '\n' + self.tide_evening_hint(i)  # nobody guessed that there is an evening to come
            elif not story['accepted']:
                text = ('电龙正在灯塔旁吃面包。乔叔还在附近。' if fed else
                        '一只电龙坐在灯塔下面，望着海。旁边的乔叔直叹气，好像正想找人帮忙。'
                        if qiao == 'near' else
                        '一只电龙坐在灯塔下面，望着海，一动也不动。' if qiao == 'town' else
                        '一只电龙坐在灯塔下面，望着海。灯塔的窗子亮着，里面有人在叹气。')
            elif not story['heard']:
                if self.told_long(i, MEET_TALK, ticket) or not story['met']:
                    text = self.tide_cast_lines(i, *((MEET, MEET_ALONE) if count else (MEET_EMPTY, MEET_EMPTY_ALONE)))
                    buttons = [['meet_dragon', '去问海音']]
                elif count >= AMOUNT:
                    text = self.tide_cast_lines(i, EARLY, EARLY_ALONE)
                else:
                    text = '电龙一直望着海面。你站到它旁边，它没有躲开，眼睛也没离开海。\n它在等谁呢？去潮汐道馆问问海音吧。'
            else:
                late = self.told_long(i, CLUE_TALK, ticket)
                text = self.tide_cast_lines(i, *((CLUE, *rows[1:]) if late else rows for rows in (RETURN, RETURN_ALONE))) + (
                    say('\n背包中的蜂蜜面包：{n} / 3', n=count) if self.solo
                    else say('\n两个人背包里的蜂蜜面包：{n} / 3', n=count))
                if count >= AMOUNT:
                    buttons.extend([['give_bread', '给电龙三份蜂蜜面包'], ['keep_bread', '把面包留给自己']])
                else:
                    text += '\n还需要凑齐三份蜂蜜面包。'
        point = dict(ticket=ticket, id=key, title=title, text=text, buttons=buttons, form=form,
                     level=0)
        if photo:
            point['photo'] = photo
        if key == 'tide_quest' and choice and self.qiao_word[i] not in (None, *REMINDERS):
            # Several things to say: the friend beside is stopped once in each part of the day.
            point['news'] = str(self.tide_said[i, 4][0])
        return self.story_panel(point)

    def story_panel(self, point):
        title, text = point['title'], point['text']
        # Keep the full text for the journal and show it line by line in the dialogue bar.
        dialogue = []
        for line in segments(text) if text else ():
            if not line.strip():
                continue  # a blank line only sets the text apart in the journal: no page without words
            speaker, words = spoken(line) or ('旁白', line)
            dialogue.append(dict(speaker=speaker or title, text=words))
        return dict(point, dialogue=dialogue)

    def tide_badge_ready(self, i):
        return (self.seen[i].get('lamplight') != 'done' and LAMP_KEY <= self.finds[i]
                and len(self.finds[i] & LAMP_ROOMS) >= 4 and 18 <= self.life.hour(self.now) < 21)

    def tide_valid_panel(self, i, key):
        if key in ('tide_opening', 'tide_reveal', 'tide_departure', 'tide_outcome', 'meadow_mill',
                   'meadow_result', LETTER, SAME, *PHOTO_PANELS):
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
            for seat in self.tide_seats():
                story['departure'][seat] = True
        elif key == 'tide_outcome':
            self.offer_photo(i)
        elif key == LETTER:
            self.letters_resolve(i, cmd)
        elif key == SAME:
            if story['letters'] and not story['letters']['told']:
                story['letters']['told'] = True
                if self.players[i]['region'] == TOWN:
                    self.tide_gesture('tin', self.tide_near_seats(i))
                    self.qiao_send(act='tin')
        elif key in PHOTO_PANELS or key == OLD:
            self.photo_resolve(i, key, cmd)
        elif key in ('tide_reveal', 'meadow_mill', 'meadow_result'):
            return
        elif key == 'tide_quest':
            if cmd == 'accept' and not story['accepted']:
                story['accepted'] = True
                story['deferred'] = [False, False]
                for seat in self.tide_seats():
                    self.life.coins[seat] += 30
                self.tide_gesture('coins', self.tide_seats())
                for seat in self.tide_seats():
                    self.record(seat, '接受乔叔的委托：买三份蜂蜜面包。')
                    self.tell(seat, (('乔叔', '那就拜托你们啦！买面包的钱我先垫上，可别饿着自己。'),
                                     ('旁白', '乔叔给了每人 30 金币。委托已写进手记。')), '乔叔', both=False, cue='questAccept')
            elif cmd == 'later' and not story['accepted']:
                for seat in self.tide_seats():
                    story['deferred'][seat] = True
                self.tell(i, (('乔叔', '不急，不急。你先忙你的，得空了再来。我和它都在这儿。'),), '乔叔')
        elif key == DRAGON:
            if cmd == 'photo' and story['choice'][i]:
                self.photo_soon(i)
            elif cmd == 'pet' and story['choice'][i]:
                self.pet_dragon(i if self.pressing is None else self.pressing)  # whoever chose it, also in the friend's talk
                return
            elif cmd == 'meet_dragon' and story['accepted'] and not story['heard']:
                story['met'] = True
                self.record(i, '电龙一直望着大海，没有回应。')
                self.tide_play('sea', self.tide_near_seats(i))
                # Even after winning the gym, the player still has to ask the leader.
            elif (cmd in JOINT[DRAGON] and story['heard'] and story['accepted']
                  and not story['choice'][i]):
                if self.team_has(i, 'bread') < AMOUNT:
                    return
                if cmd == 'give_bread':
                    self.tide_choose('give')
                    text = GIVE + '\n乔叔：「太好了！这件赶海雨衣送给你们。以后出去旅行，也能用得上。」\n获得时装：赶海雨衣'
                else:
                    self.tide_choose('keep')
                    text = KEEP
                story['since'] = self.life.day(self.now)
                for seat in self.team(i):
                    self.record(seat, text)
                # A friend standing there takes part; what is said follows the scene.
                self.tide_play('feed' if cmd == 'give_bread' else 'sit', self.tide_near_seats(i))
                if cmd == 'give_bread':
                    self.qiao_for_coat()
                    self.team_take(i, 'bread', AMOUNT, '你背包里的蜂蜜面包也分给了电龙，它吃得很香。')
                    for seat in self.team(i):  # he hands it to those who are there (tide_outcome)
                        if seat not in self.tide_scene['seats']:
                            self.big(seat, '乔叔送的赶海雨衣，已经挂进衣柜了。')
        self.want_save = True

    # ---- The letters ----
    def qiao_errand(self, i):
        """What Uncle Qiao still wants to do with them, in this order: the photo, the letters, and the
        end of the letters if the game was closed in the middle. Asked once a day. True when it begins.
        """
        story, letters, today = self.tide_story, self.tide_story['letters'], self.life.day(self.now)
        if letters:
            if letters['told']:
                return False
            if letters['shown'] and (self.solo or self.company(i) is not None):
                self.tide_open(i, SAME)
                return True
            if not letters['shown'] and self.tide_cast(i):
                self.qiao_with_paper()
                self.tide_play('write', [0, 1])
                return True
            return False
        if not self.dragon_photo():
            if self.qiao_reminded.get((i, 'photo')) == today or not self.offer_photo(i):
                return False
            self.qiao_reminded[i, 'photo'] = today
            return True
        if story['asked'] == today or not self.tide_cast(i):
            return False
        self.tide_open(i, LETTER)
        self.qiao_with_paper()
        return True

    def qiao_reminds(self, i):
        """What is still waiting while it cannot be done now, once a day; else None. Letters that are
        begun are the goal of the journal, so about them he says so every time."""
        today, letters = self.life.day(self.now), self.tide_story['letters']
        if letters and not letters['told']:
            both = self.solo or self.company(i) is not None
            return LETTER_KEPT_INDOORS if both and self.players[i]['region'] != TOWN else LETTER_KEPT
        if not self.dragon_photo():
            about, line = 'photo', PHOTO_WAIT
        elif self.letters_open() and self.tide_story['asked'] != today:
            about, line = 'letters', LETTER_WAIT if self.players[i]['region'] == TOWN else LETTER_INDOORS
        else:
            return None
        if self.qiao_reminded.get((i, about)) == today:
            return None
        self.qiao_reminded[i, about] = today
        return line

    def letters_open(self):
        """Uncle Qiao still has the paper: the promise to Ampharos and the photo come first."""
        return bool(any(self.tide_story['choice']) and self.dragon_photo() and not self.tide_story['letters'])

    def offer_letters(self, i):
        """Right after the photo. Someone alone is asked when both come back."""
        if (self.letters_open() and self.tide_story['asked'] is None and self.near_dragon(i, 200)
            and self.tide_cast(i) and not (self.panel[1-i] and self.panel[1-i][0] == LETTER)):
            self.tide_open(i, LETTER)
            self.qiao_with_paper()

    def letters_resolve(self, i, cmd):
        story = self.tide_story
        if story['letters']:
            return
        if cmd in ('later', 'write'):  # an answer: what he said about a closed panel is over
            for seat, note in enumerate(self.notices):
                if note and note[1] == LETTER_CLOSED:
                    self.notices[seat] = None
        if cmd == 'later':
            story['asked'] = self.life.day(self.now)
            self.tell(i, LETTER_LATER, '乔叔')
        elif cmd == 'write':
            if not self.tide_cast(i):  # the friend has just left: the paper stays in his pocket
                self.tell(i, (('乔叔', LETTER_WAIT.strip('「」')),), '乔叔')
                return
            story['letters'] = dict(day=self.life.day(self.now), shown=False, told=False)
            self.flags[LETTERS_FLAG] = LETTER_NOTE
            for seat in self.tide_seats():
                self.record(seat, LETTER_NOTE)
            self.tide_play('write', [0, 1])

    def town_words(self, i, n):
        return tide_people.words(self, i, n) if n < 5 else None

    def town_overheard(self, j, i, n):
        """Trainer j beside has just heard this too, and gets another line when asking next.
        Maizi's last bun comes with its line, so whoever has none yet still hears that one."""
        bun = n == tide_people.MAIZI and tide_people.treat_ready(self, j)
        if (i, n) in self.tide_last and not bun:
            self.tide_last[j, n] = self.tide_last[i, n]

    def town_moment(self, i, n, text):
        """What counts as the same words for the friend beside."""
        return tide_people.moment(self, i, n, text)

    def bread_price(self, i, count):
        """The least that trainer i pays for this many honey breads today."""
        from activities import life
        n = life.ROOM_POS['room.bakery']
        rows = shop.offers(self.life, self, i, n, life.GOODS[n])
        each = min(cost/qty for item, qty, cost, tag, _ in rows if item == 'bread' and not tag)
        costs = [count*each]
        for item, qty, cost, tag, _ in rows:
            if item == 'bread' and tag and self.life.deals[i].get('room.bakery') != shop.day(self.life, self.now):
                costs.append(cost+max(0, count-qty)*each)
        return round(min(costs)) if count > 0 else 0

    def bread_short(self, i):
        """How many coins trainer i lacks for the bread still missing. A friend who is here pays for
        what they can; the purses of an absent friend and of the AI companion stay closed."""
        need = AMOUNT-self.team_has(i, 'bread')
        if not self.solo and not self.offline[1-i]:
            need -= max(n for n in range(AMOUNT+1) if self.bread_price(1-i, n) <= self.life.coins[1-i])
        return max(0, self.bread_price(i, need)-self.life.coins[i])

    def tide_errand_words(self, i):
        """What the bakery says to somebody buying for Ampharos, or None."""
        story = self.tide_story
        if (story['active'] and story['accepted'] and not any(story['choice'])
                and self.team_has(0, 'bread') < AMOUNT):
            return '「'+(tide_people.SHORT if self.bread_short(i) else tide_people.BUYING)+'」'

    def town_treat(self, i, n, text):
        return n == tide_people.MAIZI and tide_people.treat(self, i, text)

    def tide_dismiss(self, i):
        panel = self.panel[i]
        if not self.tide_story['active'] or not panel:
            return
        if panel[0] in ('tide_opening', 'tide_departure'):
            self.tide_resolve(i, panel[0], 'continue')
        elif panel[0] == LETTER:  # he does not begin again by himself, but whoever talks to him is asked
            self.tide_story['asked'] = self.life.day(self.now)-1
            self.notice(i, LETTER_CLOSED)
            self.want_save = True

    def tide_in_town(self, i):
        z = self.players[i]['region']
        return (z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]) == TOWN

    def tide_practised(self):
        """Whether they have won a battle: before that the first gym would only be a defeat."""
        return bool(PRACTISED in self.flags or self.tide_seen_gym()
                    or any(m['xp'] > 0 for i in self.tide_seats() for m in self.books[i]))

    def tide_untrained(self, i):
        """Whether to remind trainer i, beaten in the gym, of the wild ones: until their own three
        are up to it (battle/readiness.py). Only a reminder, whatever the friend has."""
        return gym_practice.untrained(self, i, 'tide')

    def tide_advice(self, i, ticket):
        """Coraline's advice after a defeat, on one page only; that page keeps it while it is open."""
        if not self.tide_story['advised'][i]:
            self.tide_story['advised'][i] = True
            self.tide_advised[i] = ticket
            self.want_save = True
        return ([('海音', say(CORALINE_TRAIN, advice=gym_practice.told(self, i, 'tide')))]
                if self.tide_advised[i] == ticket else [])

    def tide_practice_step(self):
        """The first victory: a word of the friend, and the goal goes on to the gym or Uncle Qiao."""
        if (self.tide_story['active'] and PRACTISED not in self.flags and self.tide_practised()
            and not any(self.fights) and not any(self.results[i] and waits_for(self, i) for i in range(2))):
            self.flags[PRACTISED] = PRACTISED_NOTE
            self.want_save = True
            if self.tide_cheer and not self.tide_seen_gym() and self.players[0]['region'] == self.players[1]['region'] == TOWN:
                self.speak_up(1, self.tide_won_line())

    def tide_won_line(self):
        story = self.tide_story
        if story['met'] and not story['heard']:
            return WON_ASK
        if story['accepted'] or any(story['choice']):
            return WON
        if any(story['deferred'][i] for i in self.tide_seats()):
            return WON_GYM
        return WON_CALLED if self.life.post(4)[0] == TOWN else WON  # at night he is at home

    def tide_goal_location(self, i, key):
        story, qiao = self.tide_story, self.life.post(4)
        if key == PRACTICE:
            return dict(id=key, name='去草丛里练一场', z=TOWN, x=GRASS[0], y=GRASS[1],
                        next='镇子北边的草丛里有野生宝可梦。走近一只，按下对战，赢一场再去道馆。')
        if key == LETTER:
            return dict(id=key, name='乔叔的信纸', talk=4, **dict(zip('zxy', qiao)),
                        next='信还没翻开。等两个人都在，去找乔叔一起翻。')
        if key in ('tide', 'tide_rematch') and story['met'] and not story['heard']:
            asks = self.tide_seen_gym()  # with a badge among them she tells it at once (ask_gate)
            train = not asks and self.tide_untrained(i)
            s = dict(zip('zxy', gym_practice.goal_place(self, i, 'tide'))) if train else SPOTS[key]
            step = (say('海音知道电龙在等谁。{hint}', hint=gym_practice.advice(self, i, 'tide'))
                    if train else '她知道电龙在等谁。去潮汐道馆问她。' if asks else
                    '她知道电龙在等谁。去潮汐道馆，先和她打一场。')
            count = self.team_has(0, 'bread')
            if story['accepted'] and count < AMOUNT:  # that errand goes on, before or after
                step = listing([step, say('乔叔要的蜂蜜面包：{n} / 3，在镇子东边的面包房。', n=count)], '\n')
            return dict(id=key, name='问问馆主海音', z=s['z'], x=s['x'], y=s['y'], next=step)
        if key == DRAGON:
            s = SPOTS[key]
            return dict(id=key, name='灯塔下的电龙', z=s['z'], x=s['x'], y=s['y'],
                        next=self.tide_evening_hint(i) if story['choice'][i] else
                        '它在等一个出海的人。把三份蜂蜜面包拿去给它。' if story['heard'] else
                        '三份面包买齐了。拿去灯塔下给电龙。')
        if key == 'tide_quest':
            z, x, y = self.life.post(4)
            return dict(id=key, name='乔叔的委托', talk=4, z=z, x=x, y=y,
                        next='灯塔下的乔叔好像有事要拜托你们。')
        if key == 'tide_bakery':
            short = self.bread_short(i)
            return dict(id=key, name='购买蜂蜜面包', z=Z('room.bakery'),
                        next=say('去镇子东边的面包房。蜂蜜面包：{n} / 3。还差 {short} 金币，去草丛里打赢几场就有了。',
                                 n=self.team_has(0, 'bread'), short=short) if short else
                        say('去镇子东边的面包房。蜂蜜面包：{n} / 3。', n=self.team_has(0, 'bread')),
                        **dict(zip('xy', counter_cell(Z('room.bakery')))))
        return None

    def tide_evening_hint(self, i):
        """What is still open with Ampharos after the bread: the old photo, then the evening beside it."""
        if PHOTO_GIVEN not in self.flags:
            return '把沉船里找到的旧照拿给它看看。它也许认得照片上的人。'
        if not LAMP_KEY <= self.finds[i]:
            return '看看灯塔、照相馆和沉船底舱里的旧物，也许能知道它在等谁。'
        if len(self.finds[i] & LAMP_ROOMS) < 4:
            return '再去风车或面包房看看那里的旧物，然后傍晚来陪它坐一会儿。'
        return '傍晚六点到九点，来灯塔下陪它坐一会儿。'

    def tide_goal(self, i):
        story = self.tide_story
        if not story['active']:
            return None
        if story['choice'][i]:
            letters = story['letters']
            return LETTER if letters and not letters['told'] and self.tide_in_town(i) else None
        # The first thing on the road, and before the leader in any case.
        if not self.tide_practised() and (not story['accepted'] or story['met'] and not story['heard']):
            return PRACTICE if self.tide_in_town(i) else None
        # After "not now" nobody insists. But once the gym is won, the road to the meadow only
        # opens after Ampharos's story is settled, so point back to Uncle Qiao.
        if (story['deferred'][i] and not story['accepted']
            and (not self.tide_seen_gym() or any(story['choice']))):
            return None
        if not story['accepted']:
            # In the evening Uncle Qiao is in his house by the pier. Keep pointing at him indoors,
            # or the goal would jump between inside and outside.
            return 'tide_quest' if self.tide_in_town(i) else None
        if not story['met']:
            return 'tide_bakery' if self.team_has(i, 'bread') < AMOUNT else DRAGON
        if not story['heard']:  # the bread can be bought before or after
            return 'tide_rematch' if self.seen[i].get('tide') == '胜利' else 'tide'
        return 'tide_bakery' if self.team_has(i, 'bread') < AMOUNT else 'lamplight'


# Character cards (format in people.py).
MEADOW = Z('windmill_meadow')
CARDS = {
    'qiao': dict(name='乔叔', look=10, zone=TOWN, line='灯塔亮着，船就找得到家。', moments=[
        ('tide:accepted', '托我们给灯塔下的电龙买三份蜂蜜面包。'),
        ('tide:give', '看见电龙肯吃东西，高兴得送了我们一件赶海雨衣。'),
        (PHOTO_FLAG, '跑上楼拿相机，给我们和电龙拍了合照。'),
        (LETTERS_FLAG, '替我们收着两张信纸，说到时候寄给我们。'),
        ('farm_letter', 'mail', '帮我们把小豆的信捎上了邮船。'),
    ]),
    'ampharos': dict(name='电龙', look='ampharos', zone=TOWN, line='（尾巴上的灯，亮了两下）', moments=[
        ('tide:met', '它一直望着海，头也没回。'),
        ('tide:give', '它闻了闻我们带来的面包，慢慢吃完了。'),
        ('tide:keep', '我们陪它在灯塔下坐了一会儿。'),
        (PHOTO_FLAG, '它挤到我们中间，一起拍了合照。'),
    ]),
    'haiyin': dict(name='海音', look=16, zone=TOWN, line='听，潮水在往回涨。', moments=[
        ('seen:tide', '胜利', '输给我们，把浪花徽章交给了我们。'),
        ('tide:heard', '告诉我们，电龙在等一个出海的人。'),
    ]),
    'xiaosui': dict(name='小穗', look=18, zone=MEADOW, line='面粉可不等人！', moments=[
        ('meadow_mill', '守着一车面粉，在路口急得来回转。'),
        ('road', '路一通，推起车就跑，头都没回。'),
    ]),
    'snorlax': dict(name='卡比兽', look='snorlax', zone=MEADOW, line='呼……呼噜……', moments=[
        ('meadow_met', '躺在麦田小径上，把整条路都挡住了。'),
        ('road_method', 'fight', '跟我们打了一场，还击了个掌，倒在路边又睡了。'),
        ('road_method', 'bread', '闻着面包香醒过来，搬去磨坊旁边住了。'),
        ('road_method', 'flute', '听着竹笛醒过来，踩着拍子走回了自己的窝。'),
    ]),
}


def going(talks):
    """None of these talks fits, and none has a page, in a save where this story never began (panel below)."""
    def still(once):
        return lambda f, i: f.tide_story['active'] and (not once.still or once.still(f, i))
    return {key: replace(once, still=still(once)) for key, once in talks.items()}


def panel(field, i, key, ticket):
    return field.tide_point(i, key, ticket) if field.tide_story['active'] else None


def resolve(field, i, key, cmd):
    if not field.tide_story['active']:
        return COMMON
    field.tide_resolve(i, key, cmd)


def ask_gate(field, i, key, ticket):
    """Haiyin knows whom Ampharos waits for: ask her before anything else at the gym."""
    story = field.tide_story
    if (not story['active'] or key not in ('tide', 'tide_rematch') or not story['met']
        or story['heard'] or not field.tide_seen_gym()):
        return None
    return dict(ticket=ticket, id=key, title='馆主海音', text='「你们想问灯塔下的电龙吧？」',
                buttons=[['ask_dragon', '打听电龙的事情']], form='', level=0)


def leader_words(field, i, point):
    """What Coraline adds before the first battle: that she knows whom Ampharos waits for, or that a
    partner without a single battle should practise outside first, or, once after a defeat, catch some more."""
    story = field.tide_story
    if not story['active'] or point['id'] != 'tide' or not any(cmd == 'fight' for cmd, _ in point['buttons']):
        return point
    if field.tide_untrained(i):  # the tide may be just right, but they are not yet
        point = dict(point, text=field.tide_lines([CORALINE_BACK]))
    more = ([CORALINE_KNOWS] if story['met'] and not story['heard'] else []) + (
        field.tide_advice(i, point['ticket']) if field.tide_untrained(i) else [CORALINE_WAITS] if not field.tide_practised() else [])
    return dict(point, text=listing([point['text'], field.tide_lines(more)], '\n')) if more else point


def after_battle(field, trial, outcome):
    story = field.tide_story
    if (not story['active'] or trial.site['id'] != 'tide' or outcome != 'A' or not story['met']
        or story['heard']):
        return
    field.tide_hear()
    for seat in trial.seats:
        if field.results[seat]:
            field.results[seat]['tideStory'] = True
    field.want_save = True


def settle(field, save):
    """Saves from before gym_practice.py kept a defeat with this story: how many partners there were."""
    story = save.get('tideStory')
    lost = story.get('lost') if isinstance(story, dict) and story.get('active') is True else None
    if isinstance(lost, list) and len(lost) == 2:
        for row, n in zip(field.gym_defeats, lost):
            if type(n) is int:
                row.setdefault('tide', 1)


def crossed(field, i, origin, z):
    """Leaving for the meadow for the first time, the two talk about where to go next."""
    if (origin == TOWN and z == MEADOW and field.tide_story['active'] and field.tide_seen_gym()
        and not field.tide_story['departure'][i]):
        field.tide_open(i, 'tide_departure')


def load(field, value):
    field.load_tide_story(value)
    if not field.tide_story['active']:
        return
    field.tide_cheer = not field.tide_practised()  # a victory from before there was a mark for it is old news
    for i in ([0] if field.solo else [0, 1]):
        if not field.tide_story['opening'][i] and field.players[i]['region'] == TOWN:
            field.tide_open(i, 'tide_opening')


def posts(field, person):
    """The people of this town keep their hours; Uncle Qiao may be running for his camera."""
    if person.n > 4:
        return False
    if person.n == 4 and field.tide_errand:
        field.qiao_step(person, field.now-getattr(person, 'ran', field.now))
        person.ran = field.now
        return True
    person.ran = field.now
    tide_people.place(field, person)
    return False


TOWN_ZONES = {TOWN, *(n+OUTDOORS for n in range(5))}


def tide_view(field, z):
    out = dict(dragonPhoto=field.dragon_photo())
    if z in TOWN_ZONES:
        story = field.tide_story
        out['tide'] = dict(field.tide_stage_view(z), acts=tide_people.acts(field, z) | tide_folk.acts(field, z),
                           letters=bool(story['letters']), met=story['met'], heard=story['heard'],
                           bread=min(3, field.team_has(0, 'bread')),
                           # which words are on the page, for the gestures that go with them
                           asks=not story['accepted'] and not any(story['choice']),
                           kept='keep' in story['choice'], again=all(field.heard_long(n, LETTER) for n in field.tide_seats()))
    return out


def hush(f, i):
    """In a scene, or near Ampharos or one of those it is about; a friend further away goes on. The
    letter, the photo and the outcome only count for who reads them."""
    scene, p, panel = f.tide_scene, f.players[i], f.panel[i]
    if panel and panel[0] in (LETTER, SAME, 'tide_outcome', *PHOTO_PANELS):
        return True
    if i in f.dragon_pats:
        return True
    if not scene:
        return False
    cast = [f.players[n]['pos'] for n in scene['seats'] if f.players[n]['region'] == TOWN]
    return i in scene['seats'] or p['region'] == TOWN and scenes.watches(
        f, 'tide', scene['go'], i, min(dist(p['pos'], at) for at in (center(*f.dragon_cell()), *cast)))


EPISODE = Episode(
    'tide', TideStory,
    talks=frozenset(STORY_SPOTS),
    places=frozenset({'tide'}), dress=leader_words,  # the gym leader before the first battle
    once=going({
        'tide_opening': Once(),
        'tide_reveal': Once(still=lambda f, i: not f.tide_story['choice'][i],
                             ready=lambda f, i: f.tide_hear(), mark='tideStory'),
        'tide_departure': Once(),
        'tide_outcome': Once(still=lambda f, i: not f.dragon_photo()),
        # "Look, it leaves" is for who stood there. The others have the journal and a notice.
        'meadow_result': Once(mark='meadowStory', still=lambda f, i: f.mead_there is None or i in f.mead_there),
        PRINT: Once(),
        SAME: Once(still=lambda f, i: bool(f.tide_story['letters'])),
    }),
    again={
        'tide_quest': 'Uncle Qiao says it whenever he is asked',
        'meadow_mill': 'Xiaosui says it whenever she is asked',
        LETTER: 'Uncle Qiao asks until they have answered',
        LEAD: 'Ampharos offers the photo until it is taken',
    },
    # In old saves. The clue is said once more as long as Ampharos has no bread: it is what matters there.
    told={QUEST_TALK: lambda f, i: f.tide_story['accepted'], MEET_TALK: lambda f, i: f.tide_story['met'],
          CLUE_TALK: lambda f, i: f.tide_story['heard'] and any(f.tide_story['choice']),
          LETTER: lambda f, i: f.tide_story['asked'] is not None},
    panels={key: TOWN for key in STORY_SPOTS},
    dismiss=lambda f, i: f.tide_dismiss(i),
    panel=panel,
    resolve=resolve,
    gate=ask_gate,
    commands={'ask_dragon': lambda f, i, key: f.tide_reveal(i)},
    talk=lambda f, i, resident: f.tide_talk(i, resident),
    start=lambda f: f.init_tide_story(),
    after_battle=after_battle,
    results={'tideStory': lambda f, i, value: f.tide_reveal(i)},
    opens=lambda f: ({MEADOW} if f.tide_seen_gym() and any(f.tide_story['choice']) else set()),
    crossed=crossed,
    view=lambda f, i, z: tide_view(f, z),
    tick=lambda f, dt: f.tide_tick(dt),
    posts=posts,
    holds=lambda f, i: f.tide_held(i),
    engaged=lambda f, i: f.tide_engaged(i),
    playing=lambda f: (TOWN,) if f.tide_scene else (),
    hush=hush,
    later_goal=lambda f, i: f.tide_goal(i),
    goal_location=lambda f, i, key: f.tide_goal_location(i, key),
    save_key='tideStory',
    save=lambda f: f.tide_state(),
    load=load,
    settle=settle,
    cards=CARDS)
