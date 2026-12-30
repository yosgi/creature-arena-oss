"""Names, numbers, dialogue and memory cards of the broken bridge (stories/north.py)."""
from world import north_map as nm
from world.regions import Z, center

WIND = Z('north_wind')
# Places.
MACHAMP, MUBO, TANG = 'bridge', 'north_mubo', 'north_tang'
QIU, GATE, SHEEP = 'north_rope', 'north_gate', 'north_sheep'
TIE, ARON, DEN = 'stone', 'north_aron', 'north_den'
TRAIL = ('north_t0', 'north_t1', 'north_t2', 'north_t3')
NUAN, TUFTS, PETS = 'timber', ('north_h0', 'north_h1', 'north_h2'), 'north_hops'
BIRD, NEST, CARVE = 'north_bird', 'north_nest', 'north_carve'
MOM, STUMP = 'north_mom', 'north_stump'
SNOW, SOUP, ACT = 'north_snow', 'north_soup', 'north_act'
SPOT_KEYS = {MACHAMP, MUBO, TANG, QIU, GATE, SHEEP, TIE, ARON, DEN, *TRAIL, NUAN, *TUFTS, PETS,
             BIRD, NEST, CARVE, SNOW, SOUP, ACT, MOM, STUMP}
# Dialogue steps without a place on the map.
MEET, ENDING, TOLD = 'north_meet', 'north_ending', 'north_told'
EVENING = 'north_evening'  # flag: the supper goes on while its last words are read
TALKS = {MEET, ENDING, TOLD}
STORY = SPOT_KEYS | TALKS
# Shared progress (keys of flags).
MATERIALS = (QIU, TIE, NUAN)  # rope, nails, beam; 'stone' and 'timber' are keys from old saves
NEED = {QIU: '绳子', TIE: '铁钉', NUAN: '横梁'}
STEP, CHOICE, DAY = 'north_step', 'north_choice', 'north_day'
FOUND, HOME = 'north_trail', 'north_hop'
ORDER = ('gather', 'rope', 'bird', 'beam', 'nail', 'walk', 'soup', 'done')
GO, STAY = 'go', 'stay'
LEVEL = 11  # Skarmory
# about 64 s solo for a team arriving from the pines (levels 11-13); see trials.COOP_TUNING for
# two players
POWER = 1.9
EASE = .85  # each loss multiplies Skarmory's health factor by this
FLOOR = 1.0
# friendly match: with all materials the real factor is 2.6 x 0.75, and any team above level 11
# can win
MACHAMP_LEVEL = 11
# Feel of the games.
SCARE = 84  # distance at which sheep run from people (pixels)
QUIET = 60  # someone this close to the gate does not scare them
SLIP = 6  # after the gate has been open this long (seconds), sheep slip out
CALM_IN = 9, 20  # but one that has come in stays quiet for so long: with two herding, with one alone
WIND_PERIOD, WIND_WARN, WIND_GUST, WIND_EASE = 11.0, 6.2, 8.9, 10.5
BLOW = 74  # how far one gust blows Hoppip (pixels)
SHIELD = 54  # someone this close on the windward side shields it
NAILS = 8
STUDS = 8
# The rope: how far the wind carries the sandbag to the side (pixels), how near one has to stand to catch it, the
# seconds in the air, in the snow before it is pulled back, and until it is tied.
ASIDE, CATCH, FLIGHT, LIES, TIED = 13, 40, 1.1, 1.8, 1.7
LOOK_TIME = 6.0  # Machamp tries once more, before Mubo speaks
NEST_TIME = 9.0  # Skarmory flies up to its nest, and the rest of the rope goes after it
WALK_TIME = 26.0
OPENS_PASS = 20.0  # seconds of it after which Machamp has reached the snow slide in the pass
NEARBY = 430  # distance from which the bridge is in view
FIELD_MID = center(25, 18)
SLOPE_MID = center(16, 32)
SHEEP_START = ((23, 17), (27, 20), (21, 21))
TUFT_START = ((8, 29), (13, 34), (17, 31))
NOOKS = ((51, 33), (43, 30), (54, 27))
DEN_MID = center(49, 30)
SOUTH, NORTH = center(*nm.SOUTH), center(*nm.NORTH)
PEN_MID = center(14, 18)
GATE_POST = center(19, 17)
HATCH = (center(18, 18)[0], (center(18, 18)[1]+center(18, 19)[1])/2)
TEA = center(*nm.TEA)
MEET_LINES = (
    ('木伯', '别逞强了，老伙计。一个人搭不了桥。'),
    ('木伯', '桥断了九天，她就堆了九个。'),
    ('木伯', '绳子、铁钉、横梁，山上三户人家都有。我这双手……唉，走不动，也敲不动了。'),
    ('B', '我们去借。先去哪家都行。'),
)
MEET_ALL = (  # with everything borrowed already
    ('木伯', '别逞强了，老伙计。一个人搭不了桥。'),
    ('木伯', '桥断了九天，她就堆了九个。'),
    ('木伯', '都借来啦？快，老伙计等不及了。'),
)
TOLD_LINES = (
    ('旁白', '桥柱上刻着一座小灯塔：「过桥往北。风很大，灯还亮着吗？」'),
    ('木伯', '大风之前过来过一个人，背着个旅行包。'),
    ('木伯', '他说有个伙伴在海边等他。在桥柱上刻完字，站了很久。'),
)
TOLD_DRAWN = '校舍黑板上那个往北走的人！灯塔下的电龙，等的就是他吧？'
TOLD_KNOWN, TOLD_NEW = '是他！我们离他越来越近了。走走走！', '他说的海边，会是哪儿？'
# What a trainer hears who was not there: what happened meanwhile, from the narrator.
MISSED = {
    'rope': '绳子接上了！可是盔甲鸟叼走了一头，落在桥头。',
    'nest': '柱顶有个没搭完的窝。怪力把剩下的绳子全捧了上去。',
    'walk': '桥通了。木伯自己走了过去，怪力撞开了垭口的雪墙。',
}
# At Machamp's side they hear where the building goes on.
HOW = {'rope': '站到桥头去，看准力道，按「抛绳」。', 'beam': '去桥头，歪了就「扶一把」。', 'nail': '站到桥头来，轮着「敲一下」。'}
CRIES = {QIU: '是绳子——！', TIE: '是钉子——！', NUAN: '好大一根木头——！'}
SOUP_LINES = (
    ('旁白', '三户人家都来了。可可多拉躲在桌子底下，咔嚓咔嚓地啃勺子。'),
    ('木伯', '老伙计，你看人家的眼神，跟当年要跟我上山时一个样。'),
    ('木伯', '想去就去吧。想留下，每天背我过桥也行。你们问问它。'),
)
ENDINGS = {
    GO: (('旁白', '木伯解下自己的旧头巾，系在怪力胳膊上。怪力秀了秀肌肉，差点把结崩开。'),
         ('木伯', '路上冷了，就想想这碗汤。')),
    STAY: (('旁白', '怪力蹲下身，拍了拍自己的背。木伯笑着趴了上去。'),
           ('木伯', '那以后就麻烦你了，老伙计。你们也常来，汤一直热着。')),
}
LOGS = {
    MEET: '北风山的桥断了。木伯见不到对岸的孙女小棠，搭桥还缺绳子、铁钉和横梁。',
    QIU: '帮秋嫂把三只咩利羊赶回了圈里，借到了羊毛绳。',
    TIE: '可可多拉吃了铁叔一冬天的钉子，又一个嗝一个嗝地还了回来。',
    NUAN: '顶着风把三只毽子草领回茶棚，暖婆婆拆下了旧横梁。',
    'rope': '绳子抛过了山谷，却被盔甲鸟叼走了一头。',
    BIRD: '盔甲鸟只是想修好自己的窝。怪力把剩下的绳子都给了它。',
    'nail': '桥搭好了。',
    'walk': '木伯自己走过了桥，陪小棠堆第十一个雪人去了。垭口的雪墙也开了。',
    GO: '怪力和我们同行，胳膊上系着木伯的旧头巾。',
    STAY: '怪力留在桥边，每天背木伯过桥看孙女。',
}
CARVING = '桥柱上刻着一座小小的灯塔，下面有一行字：「过桥往北。风很大，灯还亮着吗？」'
# Character cards (format in people.py).
CARDS = {
    'mubo': dict(name='木伯', look=20, zone='north_wind', line='「我自己走。」', moments=[
        ('north_met', '桥断以后，每天都在桥边搓着手等。'),
        ('bridge', '拄着拐杖，一步一步自己走过了新桥。'),
        (CHOICE, GO, '把旧头巾系在了怪力胳膊上。'),
        (CHOICE, STAY, '怪力每天背着他过桥。')]),
    'tang': dict(name='小棠', look=[3, 'rose_dress'], zone='north_wind', line='「爷爷！你看，十个了！」',
                 moments=[
        ('north_met', '桥断几天，她就堆了几个雪人。'),
        ('bridge', '在桥中间接到了爷爷。')]),
    'qiu': dict(name='秋嫂', look=[7, 'green_dress'], zone='north_wind', line='「羊毛搓的，结实。」', moments=[
        (QIU, '三只咩利羊都回了圈，她给了一捆羊毛绳。')]),
    'tie': dict(name='铁叔', look=[6, 'knight'], zone='north_wind', line='「正好帮我试铁。」', moments=[
        (TIE, '收留了吃掉他一冬天钉子的可可多拉。')]),
    'nuan': dict(name='暖婆婆', look=13, zone='north_wind', line='「桥又不会跑。」', moments=[
        (NUAN, '拆下茶棚的旧横梁，送给了桥。')]),
    'mom': dict(name='阿绒', look=5, zone='north_wind', line='「红的给雪人，蓝的给她爷爷。」', moments=[
        ('bridge', '以前送饭要绕一个钟头。现在汤到了还烫嘴。')]),
    'machamp': dict(name='怪力', look='machamp', zone='north_wind', line='高兴了秀肌肉，着急了四只手乱挥。', moments=[
        ('north_met', '一个人扛着木头，一遍遍往对岸伸。'),
        (CHOICE, GO, '系着旧头巾，和我们一起上路。'),
        (CHOICE, STAY, '留在桥边，做木伯的腿。')]),
    'skarmory': dict(name='盔甲鸟', look='skarmory', zone='north_wind', line='它也在修自己的家。', moments=[
        ('north_nest', '绳子搭完了窝，三只小鸟睡得很暖。')]),
}
