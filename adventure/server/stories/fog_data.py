"""The misty woods in words: names of places and flags, every line that is read there, the journal and the
memory cards. fog.py, fog_apart.py and fog_dream.py act on them; nothing here has any logic.
"""
from world.regions import Z

WOODS = Z('fog_woods')
LAKE = Z('starfall_lake')
HARBOR = Z('fog_harbor')
BAY = Z('shipwreck_bay')
HALL = Z('room.homing_hall')

# Places.
LEAD = 'fog_lead'
GRANNY = 'fog_granny'
BRIDGE = 'fog_bridge'
HOLLOW = 'fog_hollow'
PRINTS = ('fog_print0', 'fog_print1')
DITCH = 'fog_ditch'
TAG = 'fog_tag'  # the stake at the ditch, with the orange tag
BELL = 'fog_bell'  # goal of whoever waits: a bell of the road, which the friend hears through the mist
# The bells of the road (activities/map_play.py) and where they stand.
BELLS = (('fw_bell0', 15, 23), ('fw_bell1', 23, 25), ('fw_bell2', 35, 23), ('fw_bell3', 49, 23))
SEA = 'fog_sea'  # step of the journal after the woods: along the wheel tracks
KNOCK = 'fog_knock'  # button of whoever plays the old woman in an evening that came back
# What whoever is done first can do until the friend is: send home the little ones who drifted off, or gather
# the hair the fox left on the twigs.
STRAYS = ('fog_stray0', 'fog_stray1', 'fog_stray2')
TUFTS = ('fog_tuft0', 'fog_tuft1', 'fog_tuft2')
SPOT_KEYS = {LEAD, GRANNY, BRIDGE, HOLLOW, *PRINTS, DITCH, TAG, KNOCK, *STRAYS, *TUFTS}
# Dialogue steps without a place on the map.
ENTER, ASIDE, THIN_TALK, FADE, GROOM, ENDING, CHANGE = (
    'fog_enter', 'fog_aside', 'fog_thin', 'fog_fade', 'fog_groom', 'fog_ending', 'fog_change')
TALKS = {ENTER, ASIDE, THIN_TALK, FADE, GROOM, ENDING, CHANGE}
STORY = SPOT_KEYS | TALKS

# Shared progress (keys of flags). HEARD holds which seat had the talk ('0' or '1').
START = 'fog_started'
HEARD = {LEAD: 'fog_heard_lead', GRANNY: 'fog_heard_granny'}
THIN = 'fog_thinned'
ROUTE = 'fog_route'
WON = 'fog_lead_gone'
FOUND = ('fog_found0', 'fog_found1')
FOX = 'fog_fox'
COMBED = 'fog_combed'  # strokes of the comb for the mist fox, '1' to '3'; combing is optional
END = 'fog_end'
HOME = 'fog_strays_home'  # numbers of the little ones sent home, such as '02'
HAIR = 'fog_tufts_found'  # the same for the tufts of hair
LEAF = 'fog_leaf'  # Celebi left a leaf beside the comb and may be asked again
STRAIGHT, DETOUR = 'straight', 'detour'
# Easter egg 6: its two scenes, and the choice at the bridge.
EVENING, FRONT = 'fog_evening', 'fog_front'
AGAIN, STAY = 'again', 'stay'
MOURN = 'fog_mourn'  # flag: the morning (egg_morning) on which the quiet after her death ends

LEVEL = 9
POWER = 2.3
# Whoever has had a talk may have the other one as well once the friend has been away or disconnected for this
# many seconds (a door or a short dropout does not count), or has let them wait for so long.
MATE_GRACE = 12
PATIENCE = 60
# For the talk at the bridge, a friend within this distance (pixels) listens too.
TOGETHER = 300
KEEPER_LOOK = 9
HOST_LOOK = 8
HOST = '槐叔'
TANGLES = 3

# At most three lines at a time; the rest is behind "talk more" (MORE). The pictures and the
# journal goal are enough to go on without reading.
ENTER_LINES = (
    ('A', '跟紧我。过了这座桥，应该就能看见路了。'),
    ('B', '等等，你的声音——'),
    ('旁白', '雾从桥底涌上来。等两人再开口时，谁也没有听见回答。'),
)
# For whoever comes in without the friend, or after them.
ENTER_ALONE = (
    ('me', '喂——？……有人吗？'),
    ('旁白', '雾从桥底涌上来。喊出去的话，一声也没有回来。'),
)
# When the mist lifts, and nobody else is there.
LOST_AT = {
    LEAD: '……这不是桥头。前面有嗡嗡的声音。',
    GRANNY: '……这不是桥头。有人在喊谁的名字。',
}
# me: the one who went there.
LEAD_LINES = (
    ('双弹瓦斯', '这儿是我们的家。——对，我们的。小家伙们一出浓雾，气都喘不匀。'),
    ('me', '我朋友走丢了。你们熟悉这里，能不能帮我找找？'),
    ('双弹瓦斯', '有人在桥那边叫。——叫得可急了。桥边的雾我们先收一收，你快去。'),
)
GRANNY_LINES = (
    ('栖婆婆', '雾面狐跟了我好多年。这次我喊了半天，连脚步声都听不见。'),
    ('me', '我去找它。您别一直站着，先到桥边歇一会儿。'),
    ('栖婆婆', '你带上这把梳子。它眼睛不好了，听见我拿指甲敲两下梳背，就知道是我来了。'),
)
# The friend's talk, added after the line about the other side.
ASIDE_LINES = {
    LEAD: (('旁白', '另一边，{who}在林子中央遇见了双弹瓦斯，请它帮忙找你。'), LEAD_LINES[0], LEAD_LINES[2]),
    GRANNY: (('旁白', '另一边，{who}在林边遇见了栖婆婆，答应替她找雾面狐。'), GRANNY_LINES[0], GRANNY_LINES[2]),
}
THIN_LINE = '桥边的雾开始变薄。树与树之间，慢慢露出了一条路。'
# Playing alone, when the two have found each other by the bells.
FOUND_YOU = (('B', '找到你了。我一直听着铃走。'),)
# Two players: the first time they stand beside each other again, in two small bubbles that stop nobody.
AGAIN_HERE = '你在这儿！刚才一转身，就看不见你了。', '我也在找你。走，这回挨着走。'
# lead: who met Weezing; comb: who met the old woman and holds the comb.
ARGUE_LINES = (
    ('comb', '她刚才连梳子都握不住了。只要双弹瓦斯肯把路让开，我们就能从这里直着过去找雾面狐。',
     '从这里直着过去最快。可那得让双弹瓦斯把路让开。'),
    ('栖婆婆', '我这身子，自己知道，走不了几步了。就想再听听它的脚步声。'),
    ('lead', '再往里就是幼崽待的地方。那些孩子刚换了窝，经不起再搬一次。',
     '再往里是幼崽待的地方，它们刚换了窝。绕着走，就得让您多等一会儿。'),
)
TAG_LINES = (
    ('B', '等一下，你看。跟湖边那张网上的一样。'),
    ('A', '又是那伙人！雾散了，他们的车才好走。'),
    ('B', '车辙往海边去了。'),
)
TAG_AGAIN = (('旁白', '沟是新挖的，土还湿着，林子里的雾就是从这里漏光的。木桩上的橘色标签一晃一晃，车辙往海边去了。'),)
# What the friend hears of a bell rung at the bridge.
RUNG = '铛——。雾里有铃声，从{bearing}边传来。'
# For whoever waits and may now have the other talk as well.
MAY_GO = {
    LEAD: '同伴那边一直没有回音。林子中央有嗡嗡的声音，过去看看吧。',
    GRANNY: '同伴那边一直没有回音。林边还有人在喊，过去看看吧。',
}
SENT_HOME = ('一只。它贴着地，朝嗡嗡响的地方飘回去了。', '两只。这只走走停停，回头看了你好几眼。', '三只，齐了。林子中央传来一句：「数过了。——又数了一遍。」')
GATHERED = ('树枝上挂着一小撮毛，灰白的，还很软。', '又是一撮，挂得很低。它是贴着树根走的。', '第三撮。毛上沾着一点河泥。')
FADE_LINES = (
    ('双弹瓦斯', '我们守到这儿了。——往里躲，一个跟一个，别落下。'),
    ('旁白', '它把最小的一只瓦斯弹推到同伴身边，和最后一团雾一起不见了。往南的路露了出来。'),
)
HOLLOW_LINES = (
    ('旁白', '雾面狐缩在背风的树根下，竖着耳朵，一动不动。'),
    ('comb', '是婆婆让我们来的。你听。', '是婆婆让我来的。你听。'),
)
PRINT0_LINES = (
    ('旁白', '水边的软泥上有一串小脚印，走到水里就断了。'),
    ('lead', '它下水了，多半在下游上的岸。得从桥的另一头绕过去。'),
    ('旁白', '沿着脚印追下去，就不能再回头改走林子中间了。'),
)
PRINT1_LINES = (
    ('旁白', '下游的岸边又有了脚印，三深一浅，往南边去了。'),
    ('comb', '有一条腿使不上劲。它走不远了。'),
)
DITCH_LINES = (
    ('旁白', '雾面狐的一条后腿陷在浅沟里。有人走近，它就往后缩。'),
    ('comb', '它看不清我们。给，用指甲敲两下梳背。', '它看不清我。用指甲敲两下梳背试试。'),
)
# Kneel down and comb the fox: each stroke removes some mud and leaves (followFox in the drawing).
WALK_SOFTLY = '……慢点走吧。', '嗯。'  # all that the two say on that day by themselves
GROOM_LINES = {
    0: (('旁白', '两声轻响，它不躲了。它身上缠着泥和枯叶。'),),
    1: (('旁白', '一团湿泥掉了下来。它抖了抖耳朵，往你这边挪了半步。'),),
    2: (('旁白', '枯叶也梳掉了。它眯起眼睛，把下巴搁在你的鞋上。'),),
    3: (('旁白', '毛都梳顺了。它站起来，等着你带路。'), ('lead', '走吧。婆婆在桥边等你。')),
}
STRAIGHT_END = (
    ('comb', '婆婆，它回来了。梳子也还给您。'),
    ('栖婆婆', '你今天走了好远吧。来，靠一会儿。这回不用赶路了。'),
    ('旁白', '雾面狐把头搁在她的膝上。没过多久，栖婆婆也靠着桥栏睡着了，轻轻打着呼噜。'),
)
DETOUR_END = (
    ('旁白', '回到桥边时，栖婆婆已经去世了。'),
    ('旁白', '雾面狐走到她脚边，低下头，像每次回来那样，等她敲两下梳背。桥上一直很安静。'),
    ('旁白', '{lead}把梳子递了过去。两下轻响以后，它趴到婆婆脚边，把下巴搁在她的鞋上。'),
)
MORE = {
    LEAD: (
        ('me', '那雾为什么一直漫到桥上？'),
        ('双弹瓦斯', '林子砍开了。——水也放干了。以前的雾能睡一整天，现在天一亮就没了。'),
        ('双弹瓦斯', '回来的孩子，一年比一年少。——我们每天数，数得可快了。'),
    ),
    GRANNY: (
        ('me', '您最后一次看见它，是在哪儿？'),
        ('栖婆婆', '就在水边。它年轻的时候，一进林子就跑得没影。这几年走到桥上，就要停下来喘一阵。'),
        ('栖婆婆', '昨晚它头一回没跟我回家。'),
    ),
    BRIDGE: (
        ('comb', '那你先回桥上看看她。看完了，再跟我说绕远路来得及。'),
        ('lead', '那你也跟我进去看看。它老挡在最前头，后面那几只小的，还不会飞呢。'),
        ('lead', '我问过它。桥上的雾已经是它让开的了。'),
    ),
    STRAIGHT: (
        ('comb', '让她睡吧。等她醒了，会带它回会馆的。'),
        ('lead', '……我想再去看看那几只小的。'),
    ),
    DETOUR: (
        ('comb', '她说，它现在看不清了。每次隔得远，她就敲给它听。'),
        ('旁白', '两个人在桥上陪它待了一会儿。', '{who}在桥上陪它待了一会儿。'),
    ),
}
# Said first when they come to the two once more after the ending, by whoever gathered all the hair of the fox.
HAIR_END = {
    STRAIGHT: (('comb', '路上捡的这几撮毛，也放在她手边吧。'),),
    DETOUR: (('comb', '这几撮毛，也放在梳子旁边吧。'),),
}
LOGS = {
    START: '过了湖东雾桥，两个人在雾里走散了。',
    STRAIGHT: '决定从雾林中间过去，挑战双弹瓦斯。',
    DETOUR: '决定让双弹瓦斯守着幼崽，沿脚印绕过去找雾面狐。',
    WON: '双弹瓦斯把最小的瓦斯弹推到同伴身边，和最后一团雾一起不见了。',
    FOX: '找到了雾面狐，带它回湖东雾桥。',
}
# Said once more when it is chosen: until when it can be changed (FogStory.fog_locked).
UNTIL = {
    STRAIGHT: '挑战赢了之前，想改主意，还能去桥边说。',
    DETOUR: '追上第一处脚印之前，想改主意，还能去桥边说。',
}
END_LOGS = {
    STRAIGHT: '雾面狐回到了栖婆婆身边。她靠着桥栏睡着了，手搭在它背上。林子中央，领头的双弹瓦斯不在了。',
    DETOUR: '带雾面狐回到桥边时，栖婆婆已经去世了。雾面狐趴在她脚边，等着那两下梳子声。',
}
FAR = '雾太浓，看不见同伴在哪儿。'
# Character cards (format in people.py). The old woman's portrait is drawn separately
# (grannyPortrait in web/fog_art.js).
CARDS = {
    'qi_popo': dict(name='栖婆婆', look=KEEPER_LOOK, zone='fog_harbor', line='敲两下梳背，它就知道是我来了。',
                    moments=[
        (HEARD[GRANNY], '在雾林边上喊了雾面狐半天，把旧梳子交给了你们。'),
        (END, STRAIGHT, '靠着桥栏睡着了，雾面狐枕着她的膝盖。醒来后，它跟她一起回了会馆。'),
        (END, DETOUR, '没能等到雾面狐回来。会馆的名册上，都是她一笔一笔写的字。'),
    ]),
    'fog_weezing': dict(name='双弹瓦斯', look='weezing', zone='fog_woods', line='往里躲，跟紧前面的。', moments=[
        (HEARD[LEAD], '总有小的往外飘，它每次都绕过去，把它们拢回身后。'),
        (WON, '把最小的瓦斯弹推到同伴身边，和最后一团雾一起不见了。'),
        (END, DETOUR, '还守在林子中央。它认得你们了，不再往前挡。'),
    ]),
    'fog_hazefox': dict(name='雾面狐', look='hazefox', zone='fog_woods', line='眼睛不好，喜欢把下巴搁在熟人的鞋上。',
                        moments=[
        (FOX, '听见两下梳背声，跟着你们走了。'),
        (COMBED, str(TANGLES), '你们蹲下来，把它身上的泥和枯叶都梳掉了。'),
        (END, STRAIGHT, '回到了栖婆婆身边，在会馆里趴在她脚边打盹。'),
        (END, DETOUR, '守在湖东雾桥的桥头。听见你的脚步，会过来把下巴搁在你的鞋上。'),
    ]),
    'huai_shu': dict(name=HOST, look=HOST_LOOK, zone='fog_harbor', line='往后托球日由我来办。', moments=[
        (END, DETOUR, '替栖婆婆接着办托球日，木柜上的名字一个也没有换。'),
    ]),
}
# At the bridge, when Celebi walks in front.
ASK_LINES = (
    ('旁白', '雾面狐抬了一下头，不是她，又趴下了。时拉比落在梳子旁边，回头看着你们。'),
    ('me', '你还在等她呀。'),
    ('旁白', '雾面狐用鼻子把梳子往时拉比那边推了推。'),
)
LEAF_LEFT = '挨着它坐了一会儿。时拉比把一片叶子放在梳子旁边。'
NOW_YOU = {
    'fox': '你的眼睛看不清，前面一片白。嗒——，声音从桥那边来。',
    'granny': '它就在雾里。敲两下梳背，它就知道是你。',
    'little': '你是最小的那只。前面空着一个位置，挡上去。',
    'second': '你也是小瓦斯弹。左边也空着一个位置，和它一起挡上去。',
}
