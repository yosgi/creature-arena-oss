"""Names, numbers, dialogue and memory cards of shipwreck bay (stories/bay.py)."""
from world.regions import GATES, OUTDOORS, VILLAGE_PIER, Z

BAY = Z('shipwreck_bay')
HOLD = Z('room.wreck_hold')


def inside_of(z):
    """This map and every room that can only be reached through it, new ones included."""
    found, todo = {z}, [z]
    while todo:
        rooms = {g['to'] for g in GATES[todo.pop()] if g['to'] >= OUTDOORS}-found
        found |= rooms
        todo += rooms
    return frozenset(found)


# Whoever is in one of these has not left the bay.
WITHIN = inside_of(BAY)
GYARADOS = 'bay'
WEST, MAST, EAST = SITES = ('bay_west', 'bay_mast', 'bay_east')
AUNT, MAN, ELDER = VILLAGERS = ('bay_aunt', 'bay_man', 'bay_elder')
FIRE, CARP = 'bay_fire', 'bay_carp'
HOUSES = tuple('bay_house%d' % n for n in range(5))
BOX, BELL = 'hold_box', 'hold_bell'
# Panels without a place on the map, which can open anywhere.
PANELS = INTRO, ASK, DOWN, RAINED, PARTING, FAREWELL, LAMP, LIZI, HOMECOMING, NORTH = (
    'bay_intro', 'bay_ask', 'bay_down', 'bay_rained', 'bay_parting', 'bay_farewell', 'bay_lamp',
    'bay_lizi', 'bay_homecoming', 'bay_north')
STORY = {GYARADOS, *SITES, *VILLAGERS, FIRE, 'bay_patch', CARP, *HOUSES, BOX, BELL, *PANELS}
# Things only looked at: no journal line, and no "something is nearby".
QUIET = {FIRE, 'bay_patch', *HOUSES}
# Saved progress (flags).
MET = 'bay_met'  # saw the arrival scene
TALK = 'bay_talk'  # heard the aunt
DAY = 'bay_day'  # the day it calmed down; saves solved under the older story do not have it
RAIN = 'bay_rain'  # the rain came and the fire is out
BYE = 'bay_bye'  # said goodbye
SENT = 'bay_sent'  # Gyarados watched them leave
# left for another map and came back: Gyarados waits by the pier
HOME = 'bay_home'
# Gyarados joined (one for the whole team); not set for one caught in an old save
JOINED = 'bay_gyarados'
SLEPT = 'bay_slept'  # HOME came with a night under a roof of the bay: nobody was away
DOUSED = 'bay_doused'  # the small fire at the crossroads is out
BRIGADE = 'bay_brigade'  # a Water partner leads the fire brigade (bay_brigade.py)
SAVED = 'bay_saved'  # with the number of a house the brigade has saved: how it looks since then
LIVED_IN = {'whole', 'saved', 'fixed'}  # looks of a house that has a roof and a door
SAVABLE = (1, 3, 4)  # the houses that still stand when the trainers arrive
# In which order Auntie Pearl runs ahead to those that are left, and where she calls from.
NEXT_HOUSE = (3, 1, 4)
CALLS_FROM = {3: (41, 37), 1: (53, 30), 4: (57, 36)}
# The walls of each of them in cells: left, top, right, bottom. Water reaches the house from every side.
WALLS = {3: (41, 32, 46, 36), 1: (49, 26, 54, 29), 4: (57, 32, 62, 35)}
WATERED = 'bay_watered'  # flag: the day somebody last watered the patch
PAIL = 'bay_pail'  # flag: seats whose partner wears the bucket, until they leave the bay
PATCH = 'bay_patch'  # the vegetable patch of the aunt
FED = 'bay_fed'  # fed the little Magikarp
PHOTO = 'bay_photo'  # the old photo from the wreck, shared by both
GIVEN = 'bay_photo_given'
NORTHWARD = 'bay_northward'  # the photo was found with the talk about the way north still to come
LOST = '_lost'  # suffix in the mark of a result: the man there won
WON = '_won'  # suffix: the man there is beaten but the Magikarp is still tied
BACK = 'bay_back'  # in seen: came back after the farewell
CARP_LEVEL = 8
# Afterwards the little Magikarp waits in the water west of the pier (WAIT in web/bay.js). It and
# Gyarados are in the water while people stand on the shore or the pier, so they can be reached
# from more than two cells. The Magikarp's range is a little larger and includes the first plank
# of the pier.
WAIT_AT, WATER_REACH, CARP_REACH = (45, 39), 66, 94
# How a burnt house comes back, one look after the other. The work goes on while no trainer is on the map
# (bay_works); BUILT counts its steps, and each house is done after REPAIR of them.
BUILT = 'bay_built'  # flag: steps done so far
LOOKED = 'bay_looked'  # flag: 'morning:hour' when somebody was last out of doors here
WORKS = ('out', 'tent', 'frame', 'mend', 'fixed')
REPAIR = (4, 5, 5, 4, 4)
# Older saves counted the days after the rain; their houses stood after (2, 3, 4, 3, 2). By such a day, the step at which
# every house that stood then still stands.
WAS_BUILT = (0, 3, 4, 5)
# So many steps are done during an absence of at least so many mornings: never the whole village at once.
PROGRESS = ((6, 3), (3, 2), (1, 1))
# Each rescue leaves the houses a little worse; the look changes the moment the beam passes.
BEFORE = ('whole', 'burning', 'charred', 'burning', 'whole')
DAMAGE = (('collapsed', 'burning', 'charred', 'burning', 'whole'),
          ('collapsed', 'burning', 'charred', 'collapsed', 'burning'),
          ('collapsed', 'collapsed', 'charred', 'collapsed', 'burning'),
          ('collapsed', 'collapsed', 'charred', 'collapsed', 'burning'))
# The beam.
# Each lane: from where to where it sweeps (cells), which house it hits, and the column of
# Gyarados while firing (sideways, mouth towards the target). Lanes stay more than one and a half
# cells away from villagers and things to inspect (test_bay_story checks this).
LANES = {
    'house0': dict(a=(48.6, 30.6), b=(45.4, 27.4), house=0, gx=52.6),
    'house1': dict(a=(47.8, 30.4), b=(51.2, 27.2), house=1, gx=50.8),
    'house2': dict(a=(56.4, 30.4), b=(57.2, 27.2), house=2, gx=50.8),
    'house3': dict(a=(47.8, 34.4), b=(43.4, 33.4), house=3, gx=52.6),
    'house4': dict(a=(56.6, 30.2), b=(59.2, 32.4), house=4, gx=50.8),
    'pier': dict(a=(48.8, 37.7), b=(45.2, 37.7), house=None, gx=52.6),
}
CHARGE, SWEEP, COOL, REST = 2.2, 1.3, 1.0, 4.5
GUARD_CHARGE, GUARD_SWEEP = 1.2, .8
# This close to the point (pixels) counts as hit; a push ends at least this far from the lane.
HIT, SAFE = 22, 50
PUSH_TIME, PUSH_REST = .38, 1.2
PIER_HEAD = (47, 36)
# Scenes.
# Length in seconds. In intro the beam charges from INTRO_BEAM; in rain it starts raining at
# RAIN_FALL.
SCENES = {'intro': 7.6, 'guard': 4.2, 'rain': 12.0, 'plank': 5.6, 'part': 3.0, 'sendoff': 4.4, 'home': 5.0}
INTRO_BEAM = 1.3
GUARD_BEAM = .9  # in guard, once the picture has reached the pier
LEAVE = 1.6  # how long it takes to swim over as a ball of light after agreeing to come along
RAIN_FALL = 3.2
# Where the villagers stand while they thank it for the rain: at the foot of the pier, in one picture with it.
# The first of these places where no trainer stands in front of them.
COME = {AUNT: ((46, 34), (48, 35), (48, 33), (45, 32)), ELDER: ((49, 34), (50, 33), (52, 33)), MAN: ((52, 31), (50, 31), (54, 31))}
# Once someone has read a talk, wait at most this long for the other one.
WAIT = 25
# Hours indoors across a sunrise that count as a night, and the least absence in which any work is done.
NIGHT_IN = 3
# The trainers walk to the pier for the talk with Gyarados: where they stand, how fast, and at most how long.
PIER_PLACES, TO_PIER, WALK_MOST = VILLAGE_PIER[2::-2], 170, 7
GATHER = 60  # so long the first one there waits for a friend elsewhere in the bay
# Work by hand.
# Cutting ropes, opening the cage, moving stones and spraying water take this many presses; two
# players can press together.
TUGS = 3
TUG_REST = .12  # only a key that bounces; every press one means counts
INTRO_LINES = (
    ('旁白', '一道光从海面扫过来，屋顶塌了半边，火一下子蹿了起来。'),
    ('B', '村子里还有人！'),
    ('A', '是暴鲤龙。我去拦住它！'),
)
ASK_LINES = (
    ('旁白', '又一道光打在栈桥前面，海水溅起来，谁也过不去。'),
    ('B', '先找人问问，它为什么要这样。'),
)
AUNT_LINES = (
    ('海生婶', '别过去！它从早上闹到现在，谁靠近海边它就打谁。'),
    ('海生婶', '昨天来了一伙穿黑衣服的人，在滩上撒网。我听见小鱼扑腾了一晚上。'),
    ('B', '是它的孩子。它在找它的孩子。'),
)
AUNT_MORE = (
    ('A', '它以前也这样吗？'),
    ('海生婶', '从来没有。它在这湾里住了好多年，还会帮我们把漂走的船推回来。'),
    ('A', '又是那伙黑衣人。'),
)
PLACE = {WEST: '西滩', MAST: '断桅下', EAST: '东岸'}
SITE_LINES = {
    WEST: (
        ('黑衣人', '看什么看？这是我们的宝可梦。'),
        ('B', '你们把它们绑成这样，还说是你们的？'),
        ('黑衣人', '上面交代的，抓到就算我们的。想要？自己来拿。'),
    ),
    MAST: (
        ('黑衣人', '你们就是在星落湖捣乱的那两个？'),
        ('A', '拉普拉斯我们救了，这几只也一样。'),
    ),
    EAST: (
        ('黑衣人头目', '前两处都丢了？没用的东西。'),
        ('黑衣人头目', '这只最小，它一叫，外面那只就听话。你们不能带走。'),
        ('A', '它没有听话，它把整个村子都烧了。'),
    ),
}
TRIED = 'bay_tried:'  # with the place: a battle there was not won
# After such a battle: they do not tell it all again.
SITE_AGAIN = {
    WEST: (('黑衣人', '还来？说了，这是我们的宝可梦。'),),
    MAST: (('黑衣人', '还没走？那就再来一次。'),),
    EAST: (('黑衣人头目', '又是你们？这只最小，你们也带不走。'),),
}
EAST_MORE = (('黑衣人头目', '那是村子的事，跟我有什么关系？'),)
# The man at the broken mast speaks differently when Lapras was not rescued yet (old saves, or
# another route).
MAST_STRANGER = (
    ('黑衣人', '哪来的小鬼？走走走，我们还没下班呢。'),
    ('A', '把笼子打开，放它们回去。'),
)
# The boss's first line only makes sense once the other two places are really lost.
EAST_FIRST = ('黑衣人头目', '又是来找鱼的？西滩和断桅那边的人是干什么吃的。')
WON_LINES = {
    WEST: (('黑衣人', '行，行，这几只你拿走。反正大的那只我们也管不住了。'),),
    MAST: (
        ('黑衣人', '沉船里的东西太重，上面又催得紧……就想让那只大的帮忙拖一下。'),
        ('B', '所以你们抓了它的孩子？'),
        ('黑衣人', '上面可没说它会疯成这样……'),
    ),
    EAST: (('黑衣人头目', '东西不要了，走。'),),
}
# After a battle lost to one of them; nothing is taken, and one can try again at once.
LOST_LINES = {
    WEST: ('黑衣人', '就这点本事？回去歇着吧，别踩到我的网。'),
    MAST: ('黑衣人', '走吧走吧，我还得看笼子呢。……下次叫它别咬我裤腿。'),
    EAST: ('黑衣人头目', '回去吧。这只，你们带不走。'),
}
# Action name, record after freeing, how many, and the reaction to each press.
FREE = {
    WEST: ('剪断绳子', '剪断', '绳子', '剪断了西滩的绳子，三只小鲤鱼王跳回了水里。', 3),
    MAST: ('撬开笼子', '撬开', '笼子', '撬开了断桅下的铁笼，两只小鲤鱼王游了出来。', 2),
    EAST: ('搬开石头', '搬开', '石头', '搬开了桶口的石头。最小的那只游到一半，又回头看了看。', 1),
}
READY_LINES = (
    ('旁白', '小鲤鱼王一只一只游回来了。暴鲤龙低头看了看它们，又抬起头，眼睛还是红的。'),
    ('B', '它停不下来了。它闹得太久了。'),
    ('A', '那就陪它打一场，打到它冷静为止。'),
)
AGAIN_LINES = (('A', '再来一次。这次一定让它冷静下来。'),)
DOWN_LINES = (
    ('旁白', '暴鲤龙趴在浅滩上喘气。最小的那只鲤鱼王游过去，贴着它的下巴。'),
    ('旁白', '它慢慢抬起头，看见了身后烧着的村子。'),
)
RAINED_LINES = (
    ('海生婶', '下雨了……火灭了！'),
    ('老船工', '我就说，它心里清楚。'),
    ('海生婶', '房子还能再盖，人都在就好。它要是愿意，就还住在这湾里吧。'),
)
PARTING_LINES = (
    ('旁白', '暴鲤龙游到栈桥边，用头把漂走的木板推了回来。'),
    ('旁白', '最小的那只鲤鱼王没有回去。它在你脚边的水里打转。'),
    ('B', '你想跟我们走？'),
)
FAREWELL_LINES = (
    ('旁白', '暴鲤龙看了它很久，往后退了半步，让出了一条水路。'),
    ('A', '放心，饿不着它！'),
)
HOME_LINES = (
    ('海生婶', '你们可算来了！它天天往你们走的那边望，鱼都不好好吃。'),
    ('老船工', '村子我们自己守得住。当爹的，也该出去看看孩子长多大了。'),
    ('旁白', '暴鲤龙靠到栈桥边，慢慢伏低身子，把背靠到木板边上。'),
)
# The same after less than two mornings.
SOON_LINES = (('海生婶', '这么快就回来啦？你们前脚走，它后脚就守到栈桥边来了。'), *HOME_LINES[1:])
# The same after a night in the bay, when nobody was away.
SLEPT_LINES = (('海生婶', '睡醒啦？它天没亮就守在栈桥边，一直朝你们的门口望。'), *HOME_LINES[1:])
BOX_LINES = (
    ('旁白', '木箱少了一整排，地上只剩拖过的印子。留下的那只空箱子里，全是小小的抓痕。'),
    ('B', '这里面装过宝可梦。'),
    ('旁白', '剩下的箱子后面铺着一条毯子，有人在这里躲了好几天。'),
)
PHOTO_LINES = (
    ('旁白', '一个人抱着一只咩利羊，站在灯塔下面。脸被海水泡花了。'),
    ('A', '电龙的主人来过这里。他一直在盯着那伙黑衣人。'),
    ('旁白', '照片背面有一行字，墨水晕开了。写的是「他们往北去了，我跟过去看看。」'),
)
PHOTO_MORE = (('B', '这张照片，灯塔里也有一张一样的。'),)
# Said once in the hold, after the photo has been read: it opens the way north.
NORTH_LINES = (
    ('A', '头一批箱子往北运，他就跟过去了。'),
    ('B', '往北。那我们也往北。'),
    ('A', '先回潮汐镇一趟吧。灯塔下的电龙等的，会不会就是他？'),
)
LAMP_LINES = (
    ('旁白', '电龙闻了闻照片，把它压在爪子下面，很久没有动。'),
    ('旁白', '天黑以后，灯塔台阶上亮起一道光，一直照着北边。'),
)
HOUSE_NAME = ('村口的木屋', '街边的木屋', '东头的木屋', '湾边的木屋', '帆顶的木屋')
HOUSE_LINES = {
    'whole': '门窗都关严了，屋里没人。火还没烧到这一间。',
    'wet': '墙和屋顶都浇透了，火星落上来就灭。',
    'saved': '保住了！屋檐熏黑了一圈，门还是好好的。',
    'burning': '火已经烧到屋顶了，门口烫得站不住人，进不去。',
    'collapsed': '屋顶塌了半边，梁木还在烧。屋里的人早就跑出来了。',
    'charred': '墙和屋顶都烧黑了，灰还是烫的。',
    'out': '火灭了。焦黑的木板摸上去还是潮的。',
    'tent': '地上扫干净了，先搭了一顶帐篷。木料码在旁边。',
    'frame': '新柱子、新房梁，都是从大船上拆下来的旧船木。还没有墙。',
    'mend': '新木板的味道很好闻。梯子靠在墙边，今天还要接着修。',
    'fixed': '门上换了新木板，窗台上晾着一排小鱼干。',
}
# The long table on the east shore, once the last roof is mended (drawn by web/maps/shipwreck_bay.js).
TABLE, TABLE_DAY = ((57, 37), (58, 37), (59, 37)), max(REPAIR)  # (60, 37) stays free: the only way to the shore south of it
# Villagers: look, outfit and where they stand in each stage (cells). Without an entry they stay
# at the registered place.
LOOKS = {AUNT: (3, 'baker'), MAN: (0, 'explorer'), ELDER: (4, 'fisher')}
HIDE = {MAN: (37, 29), ELDER: (40, 37)}  # the beam has stopped: Manny rests, the boatman goes to look at the water
AFTER = {ELDER: (49, 34)}  # after the rain the old boatman watches it from the inlet
# Where Aman stands while repairing: step of the work -> cell.
MEND_AT = {0: (48, 30), 1: (48, 30), 2: (54, 30), 3: (54, 30), 4: (54, 30)}
# Character cards (format in people.py).
CARDS = {
    GYARADOS: dict(name='暴鲤龙', look='gyarados', zone=BAY, line='在这湾里住了好多年，会把漂走的船推回来。', moments=[
        (MET, '它在烧渔村，谁靠近海边就打谁。'),
        (GYARADOS, '陪它打了一场，它终于安静下来。'),
        (RAIN, '它仰头长啸，叫来一场大雨，把火都浇灭了。'),
        (SENT, '你们离开的时候，它在栈桥外抬头看了很久。'),
        (JOINED, '它把背靠到栈桥边，跟你们出海去了。')]),
    CARP: dict(name='小鲤鱼王', look='magikarp', zone=BAY, line='六只里最小的一只，走到哪都要回头看看。', moments=[
        (EAST, '它被关在木桶里，你们搬开了桶口的石头。'),
        (FED, '在栈桥边喂它吃东西，它高兴得跳出水面。'),
        (CARP, '它跟着你们一起旅行了。')]),
    AUNT: dict(name='海生婶', look=list(LOOKS[AUNT]), zone=BAY, line='总举着一条白布巾，站在村口朝人挥。', moments=[
        (TALK, '她听见小鱼在滩上扑腾了一晚上。'),
        (RAIN, '雨落下来的时候，她说人都在就好。')]),
    MAN: dict(name='阿满', look=list(LOOKS[MAN]), zone=BAY, line='拎着水桶来回跑，一刻也停不下来。', moments=[
        (MET, '井水快打光了，他还在提。'),
        (DOUSED, '你们帮他浇灭了路口的火。')]),
    ELDER: dict(name='老船工', look=list(LOOKS[ELDER]), zone=BAY, line='叼着烟斗，掰着手指头数小鱼回来了几只。', moments=[
        (MET, '他说暴鲤龙从没往人身上打。'),
        (GYARADOS, '六只都回来了，一只不少。')]),
    EAST: dict(name='黑衣人头目', look=15, zone=BAY, line='一枚硬币抛起来又接住，从不看别人。', moments=[
        (EAST+WON, '输了以后坐小船走了，东西都没要。')]),
}
