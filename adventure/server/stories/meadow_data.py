"""Places, times and words of the windmill meadow (stories/meadow.py, stories/meadow_folk.py)."""
from world.regions import TILE, Z

MEADOW, RANCH, MILL = Z('windmill_meadow'), Z('ranch'), Z('room.windmill')

# ---- Snorlax ----
# Its head, where one talks to it. The picture is five cells wide and fills the lane.
ROAD = (54, 24)
BODY = [(x, y) for x in range(54, 59) for y in (23, 24)]
MIDDLE = (56, 24)
SIDE = (54, 23)  # where one pushes
ENTRANCE = 53  # column in front of its head
# Where it sleeps afterwards, by the way it was woken. Saves without a way use 'fight'.
NAPS = {'fight': (51, 28), 'bread': (28, 19), 'flute': (54, 13), 'lullaby': (9, 30)}
# What its picture covers there, in cells from that place: rows above it and columns. Whoever stood on
# them would stand inside its body. NAP_HEAD: the row of its head where it also sits up (AWAKE).
NAP_BODY = [(dx, dy) for dy, columns in ((0, range(-3, 4)), (-1, range(-3, 3)), (-2, range(-1, 3))) for dx in columns]
NAP_HEAD = [(dx, -3) for dx in (-1, 0, 1)]


def painted(way=None, up=False):
    """The box of its picture on the ground in pixels, [left, top, right, bottom]: asleep in the lane, or where it
    has gone to (LANE and NAPS in web/maps/windmill_meadow_story.js). Whoever stands right at its edge has a button."""
    x, y = (NAPS[way][0]*TILE+TILE/2, NAPS[way][1]*TILE+19) if way else (56.7*TILE+TILE/2, 24*TILE+19)
    return [x-46, y-34, x+46, y] if up else [x-100, y-34, x+72, y]
WALK_SPEED = 58  # pixels a second

# Ways with something to do first: how many presses, and what each of the two does.
HANDS = 4
HAND_VERBS = {'bread': ('递近一点', '喊它起来'), 'flute': ('吹一声', '跟着跳一跳')}
HAND_AT = {'bread': (53, 24), 'flute': (52, 24)}
HAND_GAP = .45  # seconds between two presses of one trainer
HAND_WAIT = (3.5, 2)  # after so long without a press it goes on by itself; the first time they read the button
# Seconds from the last press until it gets up and leaves.
# Where the two watch it get up. STEP_ASIDE seconds before it goes they step back, so that it passes
# behind them; after a battle it lies down right there, and they make room to the west.
FRONT = ((50, 25), (52, 25))
BACK = ((50, 26), (52, 26))
ASIDE = {'fight': ((47, 26), (47, 27))}
STEP_ASIDE = 1.7
XIAOSUI_ASIDE = {'fight': (48, 24)}  # and Xiaosui; else (48, 26)
CROWD = 12*24  # how near one stands to belong to the scene, in pixels: one picture can hold them all (FAR in the browser)
MEETS = (300, 240)  # a friend who comes as near as this to the one who watches: their halves are about to become one picture
PAGE_TIME = 9  # so long the breaking of the bread or the playing waits for somebody who reads a page, not counted there
CROWD_TIME = 30  # seconds after which everybody may walk again in any case; the longest scene takes about 24 when nobody presses
SETTLED = 1  # seconds after it lies down, or is far away, before anybody speaks
SHOW = {'bread': 9.2, 'flute': 9.4, 'fight': 7.6, 'lullaby': 7.0}

# ---- Pushing ----
SHOVE = 1.5
SLIDE = .7
REACT = 2.6
# Patting a head: the trainer steps under the paw, one after the other when both pushed.
PAT = 2.2
# Where one stands to say hello, beside its paw, from the ground point of the sleeping Snorlax, and the way one
# looks: east of the hand, in the lane in front of it, since the cart stands on the other side.
PAW_AT, PAW_LANE = (15, 8, 2), (-25, 15, 4)
PAW_CHEEK = 75  # pixels to the left of that place, below its whole face
PAW_REACH, HELLO = 26, 2.4  # how near its paw this comes first of all buttons; seconds it takes
LANE_AT = (1372, 595)  # that ground point in the lane (LANE in windmill_meadow_story.js)
PAT_AT = (1356, 601)  # under the raised paw, beside its cheek (pat() in windmill_meadow_snorlax.js)
PAT_LEAVE = (54, 26)  # and out of the way of the next one
ALONE_RESULTS = ('pat', 'boing', 'giggle')
BOTH_RESULTS = ('roll', 'boing', 'pat', 'giggle')

# ---- Its belly, once it sleeps somewhere else ----
HOP = 3.0

# ---- Flour ----
CART = (51, 21)
CART_CELLS = [(50, 21), (51, 21), (52, 21)]
CART_WAY = [(51, 21), (51, 23), (59, 24)]
CART_SPEED = 38
PACE = ((49, 24), (52, 24))
WAITS_AT = 5  # number of Xiaosui among the residents

# What stays on a head: how long, in seconds. A moustache stays until the next morning.
BIRD_TIME, STRAW_TIME = 45, 60

SLEEPING = (('旁白', '一只卡比兽，把整条路都睡满了。'),)
XIAOSUI = ('你们也过不去？那只卡比兽，平时睡草原上，这两天非要睡路中间！我推了，推不动。',
           '牧场还等着我的面粉呢，再晚就吃不上面包了。帮帮忙帮帮忙！')
THINK = (('A', '这么大一只宝可梦？正好检验一下我们最近的训练成果！'),
         ('B', '可它又没有攻击我们。能不能想办法叫醒它？'))
# '*' is who reads it, '~' the friend, who is far away and shouts.
THINK_ALONE = (('*', '这么大一只，打一场？可它又没惹我们。'), ('*', '先想想，有没有办法叫醒它。'))
THINK_FAR = (('~', '喂——！你那边怎么打雷啦——？'), ('*', '不是打雷——！是呼噜——！'))
NOTE = (('旁白', '路边停着一车面粉，上面压着张纸条，「别偷吃。说的就是你，卡比兽。小穗」。'),)
# From Xiaosui in the talk beside it, when she has told her trouble before.
XIAOSUI_AGAIN = ('就是它！我刚才又喊了三声，它回了我三声呼噜。',)
# "Think of something else": what the friend has in mind, one thing after the other.
THINK_FLUTE = (('B', '蒲爷爷的笛子不是丢在磨坊那边了吗？先去草里找找。'),)
IDEAS = (
    (('B', '草原上的人天天听它打呼噜，肯定有谁知道它怎么醒。'), ('A', '有道理。先去问问。')),
    (('B', '你看，它嘴角有面包渣。要是闻见镇上的蜂蜜面包，它会不会自己爬起来？'), ('A', '换成我，我会。')),
)
THINK_FLUTE_ALONE = (('*', '蒲爷爷的笛子不是丢在磨坊那边了吗？先去草里找找。'),)
IDEAS_ALONE = (
    (('*', '草原上的人天天听它打呼噜，肯定有谁知道它怎么醒。先去问问。'),),
    (('*', '它嘴角有面包渣。要是闻见镇上的蜂蜜面包，它会不会自己爬起来？'),),
)
# The next step in the journal, by how much the two know (road_step in meadow.py).
STEPS = {
    'met': '它睡得真沉。草原上的人天天听它打呼噜，说不定有谁知道它怎么醒。',
    'crumbs': '它嘴角沾着面包渣。包里正好有蜂蜜面包，拿过去让它闻闻？',
    'told': '蒲爷爷的笛子丢在磨坊那边了。去草里找找看。',
    'whose': '捡到一支竹笛，尾巴上刻着一个「蒲」字。草原上有谁姓蒲呢？',
    'his': '捡到的竹笛上刻着一个「蒲」字。是蒲爷爷的吧？去问问他。',
    'try': '蒲爷爷的笛子还在包里。在它耳朵边吹一声，会怎么样？',
    'play': '蒲爷爷说，卡比兽小时候就听这支笛子睡，也听它醒。去吹给它听听！',
}
AGAIN = (
    (('旁白', '呼——噜——。地上的小石子跟着跳了一下。'),),
    (('B', '它嘴角有面包渣。'), ('A', '睡着了还在嚼？')),
    (('A', '喂！起床啦！'), ('旁白', '呼——噜——。'), ('B', '它好像睡得更香了。')),
)
AGAIN_ALONE = (
    AGAIN[0],
    (('*', '它嘴角有面包渣。睡着了还在嚼？'),),
    (('*', '喂！起床啦！'), ('旁白', '呼——噜——。'), ('*', '它好像睡得更香了。')),
)
# With the flute in the bag, or bread: said to who carries it, or by them when they are alone.
HINTS = {'flute': '要不……吹给它听听？', 'bread': '你包里的面包，它的鼻子已经闻见了。'}
HINTS_ALONE = {'flute': HINTS['flute'], 'bread': '它的鼻子在动。闻见我包里的面包了？'}
LOST = (
    (('旁白', '卡比兽翻了个身。就翻了一个身。'), ('A', '……它刚才是不是根本没醒？'), ('B', '还说梦话了。它说「再来一碗」。')),
    (('A', '又是翻身！'), ('B', '这回是往右翻的。'), ('A', '……有进步。')),
    (('B', '要不换个办法吧。它好像很喜欢吃。'), ('A', '那我也很喜欢吃啊，也没人让我睡马路。')),
)
LOST_ALONE = (
    (('旁白', '卡比兽翻了个身。就翻了一个身。'), ('*', '……它刚才是不是根本没醒？还说梦话，「再来一碗」。')),
    (('*', '又是翻身！这回是往右翻的。……有进步。'),),
    (('*', '要不换个办法吧。它好像很喜欢吃。'),),
)
FLUTE = (('旁白', '一支竹笛，吹口磨得发亮，尾巴上刻着一个「蒲」字。'),)
# Bubbles over the heads after picking it up: seconds, who (0 has the flute, 1 the friend beside
# them), words. The toots sound in between.
FLUTE_TRY = ((.2, 0, '我试试。噗——'), (2.4, 1, '……你吹的是笛子吗？'), (4.8, 0, '再来！噗、噗呜——'))
FLUTE_HEARD = {True: '呼噜声停了一下。它听见了！', False: '听，远处有谁跟着哼了一声。'}  # still in the lane or not
TOOTS = (.9, 5.4)

FLUTE_PUSHED = '早知道吹一声就行，我刚才推它推了半天。'
FLUTE_EASY = '就这么简单？我还以为要打一架呢。'
# Said once the road is free (panel meadow_result).
RESULT = {
    'fight': (('A', '让开了！小穗的面粉能过去了。'), ('B', '等一下，你听。它肚子在叫。'), ('A', '……下次路过，给它带点吃的吧。')),
    'bread': (('B', '原来不是赖床，是饿得没力气了。'), ('A', '这么大个，一份面包也就塞个牙缝吧？'),
              ('B', '你看，它闻着磨坊的味道，自己走了。')),
    'flute': (('B', '它自己让开了！还是踩着拍子走的。'), ('A', FLUTE_PUSHED)),
    'lullaby': (('小穗', '谁画的！……画得还挺像。'), ('A', '噗。你别动，你也有。'), ('B', '你也有。')),
}
# When the friend was somewhere else or in the middle of something and has not seen it.
RESULT_ALONE = {
    'fight': (('*', '让开了！小穗的面粉能过去了。'), ('*', '等一下，它肚子在叫。……下次路过，给它带点吃的吧。')),
    'bread': (('*', '原来不是赖床，是饿得没力气了。'), ('*', '你看它，闻着磨坊的味道，自己走了。')),
    'flute': (('*', '它自己让开了！还是踩着拍子走的。'), ('*', '这一段，回头我得学给{mate}看。')),
}
# The same after the lullaby when only one of the two was near enough to fall asleep.
LULLABY_ONE = (('小穗', '谁画的！……画得还挺像。'), ('*', '噗。你先别照镜子。'), ('小穗', '你也别照。'))
# What Xiaosui calls out while she gets the cart through.
OFF = {'fight': '借过借过！面粉来啦！', 'bread': '原来它跟我一样，没吃早饭！', 'flute': '走咯！走咯！哒、哒、哒！',
       'lullaby': '别看我的脸！看路！'}
OFF_LATER = '让一让！头一趟！面粉来啦！'  # the next morning

# ---- Xiaosui ----
WAITING = (
    ('我数过了，它一个呼噜，我能跑三个来回。',),
    ('我跟它讲道理了。它放了个屁。',),
    ('牧场的团嫂说，再没有面粉，今天就吃奶酪配奶酪。',),
)
WAITING_NIGHT = ('面粉还在路口！我躺下也睡不着，一闭眼全是呼噜声。', '我数呼噜呢。数到三百了，越数越精神！')
WAITING_RAIN = '面粉盖好了，我也打着伞。其实伞也是给它打的！'
WAITING_FLUTE = '蒲爷爷的笛子？他一吹那个，连毽子草都停下来听！'
# While it wakes up, and once the lane is free but the cart has not left.
WAKING = ('嘘——！它动了！它真的动了！', '别停别停！它睁眼了没有？我不敢看！')
WAY_FREE = ('路通了路通了！等我把车把扶稳，这就走！', '这就走这就走！我再看一眼袋子，它们老爱半路漏！')
TOMORROW = ('路通了！可是天快黑了，我怕把面粉推进沟里。明早头一趟就走！', '急也没用，天一黑，沟比路还宽！明早，头一趟！')
TOMORROW_NIGHT = ('路通了，我听说了！天一亮就走。你看，我鞋都没脱。', '我刚去看了一眼天。……还黑着。待会儿再去看一眼。')
ARRIVED = (
    ('到了到了！团嫂说，再晚半个钟头，她就要拿奶酪和面了。', '袋子漏了个口，白了一路。……回去顺着走，倒是丢不了。'),
    ('卸完这袋还有三袋！', '小豆非要帮忙。现在分不清哪个是小豆，哪个是面粉。'),
)
AFTER = {
    'fight': ('它还睡路边？没事，路边不收钱！', '早上我看见它在做操，举了一下手，又躺下了。'),
    'bread': ('它搬来跟我做邻居了！每炉的头一个归它，我都习惯了。', '有它在也好，面粉车陷进泥里，它拿一根手指就推出来了。'),
    'flute': ('路上不堵了，傍晚还有歌听。它打呼噜都是那个调！', '蒲爷爷说它跑调。蒲爷爷自己才跑调！'),
    'lullaby': ('我洗了三遍脸！三遍！', '它睡到花田里去了，肚皮上还开着花。'),
}
# Snorlax travels with the team.
AFTER_GONE = ('它跟你们走了？！那路边空出来好大一块，我都不习惯了！', '你们带够面包没有？它一顿能吃我半车面粉！')
AFTER_NIGHT = ('嘘。磨盘还在转，明早镇上等着这袋面粉呢。', '夜里磨的面最细。磨盘也不说话，就一圈一圈地走。')
AFTER_RAIN = '下雨天磨出来的面软！麦子说的，她是我最挑剔的主顾。'
PINES = '对了对了，磨坊正南有棵树，老往外冒冷风！穿过去就是雾松林。'

# ---- Snorlax afterwards ----
NAPPING = {
    'fight': (('旁白', '卡比兽在路边睡着。肚皮上落了一只胖胖的麻雀，跟着一上一下。'),),
    'bread': (('旁白', '卡比兽睡在磨坊旁边。胸口放着一只空盘子，舔得比洗过的还干净。'),),
    'flute': (('旁白', '卡比兽睡在自己的窝里。呼——噜——呼噜，是那支曲子的调子。'),),
    'lullaby': (('旁白', '卡比兽睡在花田里。花从它的手指缝里钻出来，它一朵也没压坏。'),),
}
UP_LINES = {
    'fight': (('旁白', '卡比兽在做早操。举手，放下。一次。今天的操做完了。'),),
    'bread': (('旁白', '卡比兽坐得端端正正，望着磨坊的门。快到中午了。'),),
    'flute': (('旁白', '太阳快下山了。卡比兽坐在窝里，左边晃一下，右边晃一下。'),),
}
# Hours when it is awake: morning exercise, lunch, evening song.
AWAKE = {'fight': (6, 9), 'bread': (11, 14), 'flute': (17, 20)}
SNACK = (('旁白', '卡比兽眼睛都没睁，一口吞了。过了一会儿，它抬起一只爪子，朝你点了点。'),)
SNACK_UP = (('旁白', '卡比兽张大嘴，一口吞了。过了一会儿，它伸出一只爪子，朝你点了点。'),)  # it was awake
# What the two make of it. Only after the battle did they promise to bring something.
SNACK_ENDS = {
    'fight': (('B', '这是……盖章？'), ('A', '说好给你带吃的，就给你带。')),
    'bread': (('B', '这是……盖章？'), ('A', '老主顾的章。再攒九个，说不定能换它抱一下。')),
    'flute': (('B', '它在打拍子！'), ('A', '还是那支曲子。它连吃东西都没忘。')),
    'lullaby': (('B', '等等，它是不是想给我画胡子？'), ('A', '没画。它可比那个唱歌的客气。')),
}
SNACK_ALONE = {
    'fight': (('*', '这是……盖章？说好给你带吃的，就给你带。'),),
    'bread': (('*', '这是……盖章？再攒九个，说不定能换它抱一下。'),),
    'flute': (('*', '它在打拍子！还是那支曲子，吃东西都没忘。'),),
    'lullaby': (('*', '等等，你是不是想给我画胡子？'),),
}
# Told to whoever went away in the middle of waking it, and after how many seconds; after AWAY it gets
# up without them.
WAITS, WAITS_AFTER, AWAY = {'bread': '卡比兽的鼻子还在动，它等着那块面包呢。', 'flute': '卡比兽竖着耳朵，等着听后半首呢。'}, 6, 60
LEFT_ALONE = '卡比兽等不到你们，自己起来走了。去牧场的路开了。'
LEFT_AT_ONCE = '卡比兽自己起来走了。去牧场的路开了。'  # both left the map before it had waited
MUMBLES = ('……再来一碗……', '……那个也是我的……', '……左边一点……', '……呼……好吃……')

# Ways out that are not open yet: where they lead, where one stands to look, what lies there and what
# is written on it. Drawn by shutRoads() in windmill_meadow_story.js.
SHUT = {
    'shut_west': (Z('evergreen_wood'), 4, 24, '倒下的大树', '树边插着块木牌，字很大：「在锯。」下面添了一行小的：「别催。」'),
    'shut_north': (Z('north_wind'), 32, 5, '拆开的栈道', '木牌上写着「板子叫风吹跑了三块，追回来再修」。'),
    'shut_ferry': (Z('starfall_lake'), 47, 33, '空空的码头', '木牌上画着一条船，船底写着「我出门啦，回来再载你」。'),
}
# The cells their things lie on, besides that of the closed gate itself.
SHUT_CELLS = {'shut_west': [(x, y) for x in (2, 3) for y in range(21, 27)] + [(4, 26)], 'shut_north': [(31, 5), (33, 5)]}

# When somebody says hello. It sleeps on.
PAWS = ('……唔……谁呀……', '……不给……这块是我的……', '……呼……起风了……')

# ---- Pushing, as Xiaosui sees it ----
CHEERS = {'roll': '动了动了！……它怎么又翻回来了！', 'boing': '小心弹着——哎呀！', 'pat': '它拍你头呢！', 'giggle': '你挠着它痒痒了！'}

# The first bundle of news about the cart in the journal.
JOURNAL = dict(cart='小穗的面粉车过去了，一路漏到了牧场。', push='我们一起推了卡比兽。它翻过去，又翻了回来。')


def swapped(rows):
    """The same talk with the parts of the two exchanged."""
    return tuple(({'A': 'B', 'B': 'A'}.get(who, who), line) for who, line in rows)
