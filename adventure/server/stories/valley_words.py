"""Keys, places and words of the village without shadows (valley.py)."""
from world.regions import RED_ROCK, VILLAGE

VALLEY = RED_ROCK
FOX, WELL = 'village', 'well'  # old place keys, used by Entei, goals and old saves
GRAVE, GRANNY, ALU, KIDS, GU, GUEST, NOTE, TRACK = (
    'valley_grave', 'valley_granny', 'valley_alu', 'valley_kids', 'valley_gu', 'valley_guest',
    'valley_note', 'valley_track')
AUNTIE, TINDER = 'valley_auntie', 'valley_tinder'  # who really live here (valley_folk.py)
DOORS = tuple('valley_door%d' % n for n in range(len(VILLAGE['houses'])))
SPOT_KEYS = {FOX, WELL, GRAVE, GRANNY, ALU, KIDS, GU, GUEST, NOTE, TRACK, AUNTIE, TINDER, *DOORS}
# Dialogue steps without a place on the map
ENTER, MEAL, LOOK, GRAVE_TALK, MEMORY, FAREWELL, DAWN, STAY, SEND = (
    'valley_enter', 'valley_meal', 'valley_look', 'valley_graveside', 'valley_memory', 'valley_farewell', 'valley_dawn',
    'valley_stay', 'valley_send')
TALKS = {ENTER, MEAL, LOOK, GRAVE_TALK, MEMORY, FAREWELL, DAWN, STAY, SEND}
STORY = SPOT_KEYS | TALKS

# Shared progress (keys of flags; all values are strings)
MET, ODD, SEEN_WELL, SEEN_GRAVE = 'valley_met', 'valley_odd', 'valley_well', 'valley_seen_grave'
CHOICE, FADE, DAY = 'valley_choice', 'valley_fade', 'valley_day'
REST, LAID = 'valley_rest', 'valley_laid'
GUEST_TALK, SENT, VISITED = 'valley_guest_talk', 'valley_sent', 'valley_visited'
BOWL = 'valley_bowl'  # a small bowl is left where the long table stood (valley_guest.py)
TABLE = 'valley_table'  # the thing one sits down at, in world/maps/red_rock_valley.py
FLOWER = 'valley_flower'  # key in seen[i]: this trainer received the flower
STROKED = 'valley_stroked'  # key in seen[i]: has just stroked Ninetales in the morning, and is asked again in a moment
LATE = 'valley_late'  # key in seen[i]: missed the farewell, and is asked about Ninetales after hearing of it
# Names of what each trainer is told in full until they have heard it (f.told_long), besides VISITED.
SHADOWS, WHOSE_GRAVE = 'valley_shadows', 'valley_whose_grave'
STOP, LEAVE = '散去幻境', '保留幻境'  # the two values of flags['village'], unchanged since old saves
STANDING = ('live', 'odd', 'choice', 'farewell', 'fading', 'kept')

LEVEL, POWER = 11, 2.4
# within this distance of the entrance (pixels) one counts as present at the farewell and the
# fading
NEAR = 330
MOUTH, FOX_MOUTH = (29, 34), (30, 34)
FOX_WAITS = (28, 34)  # behind her, seen from the road: on the other side it would hide whoever takes a flower
FIELD, GRAVE_STAND, FOX_GRAVE = (28, 32), (18, 25), (15, 25)
TRACK_STAND, FOX_TRACK = (7, 33), (8, 33)
# Where the two stand while they look at the ground: their long shadows fall on the open paving, and the children stop
# below them, west of the well (web/valley.js).
LOOKING, PLAYING = ((14, 32), (15, 32)), ((14, 35), (15, 36))
GUEST_FOX = (16, 32)  # Ninetales leaves the table to the guest
# Along the houses on the far side: the roofs on the near side would hide her and Ninetales.
STROLL = ((28, 32), (22, 32), (16, 32), (10, 32), (16, 32), (22, 32))
# Timetable of the fading in seconds, also used by web/valley.js. People can walk on once the
# houses are gone.
HOUSE_GAP, HOUSE_TIME = .95, 1.5
LAMPS, PEOPLE, GRANNY_GOES, PETAL = 5.6, 7.6, 11, 14.5
CARRY, LAY, RETURN, FADE_END = 16.5, 22, 23, 27
DAWN_HOUR = 6.6

ALU_LINE = '哎，有客人！正好赶上晚饭，快进来坐！'
ENTER_LINES = (('A', '这种地方居然有个村子？'), ('B', '好香，好像有人在烤饼。'), ('阿禄', ALU_LINE))
GIVE_LINES = (('绯婆婆', '路上累了吧？来，拿一枝。今天的花开得特别好。'),
              ('旁白', '九尾抬头看了你们一眼，又贴回她的脚边。它有九条尾巴，只有一条的尾尖还亮着火。'))
SAME = {ALU: (('阿禄', ALU_LINE),),
        KIDS: (('孩子', '哎哟！又是这块石头！'),),
        GU: (('阿谷', '趁太阳还没下山，把这一架草翻完。'),)}
DOOR_NAMES = ('村尾人家', '石匠家', '染布的人家', '窗边亮灯的人家', '阿禄家', '绯婆婆家')
DOOR_LINES = ('门没锁，自己进来吧！哎，手上全是面，走不开。', '等一等，这块石头马上就敲好了。',
              '别碰外面那几匹布，还没干呢。', '嘘，小的刚睡着。', '阿禄在街上烤饼呢，闻着味就能找到他。',
              '绯姨出门卖花了，天黑前准回来。')
STILL = {ALU: '饼停在半空，没有落下来。九尾的火一晃，阿禄也跟着闪了一下。',
         KIDS: '两个孩子停在石头边上，一个还保持着要摔倒的样子。',
         GU: '草叉停在半空，一根草也没有落下来。'}
MORE_ODD = (('B', '他们踩过去的地方，一点土都没扬起来。'), ('A', '先别声张。我们到处看看。'))
WELL_LINES = (('旁白', '井里映着一片荒地。墙只剩下半截，井边的木桶早就散了架。'), ('A', '这里早就没有人了。'),
              ('旁白', '井沿上刻着一行字。「水干了，我们往南边去。绯姨不肯走，留了三袋米。」'))
GRAVE_LINES = (('绯婆婆', '奇怪，我怎么走到这儿来了？每次走到这儿，它都不肯走。'), ('B', '这是谁的墓？'),
               ('旁白', '九尾趴在墓前，把脸埋进爪子里。石头上刻着一个「绯」字。'))
# The stone before she has been there with them: what is written on it, and whose it is, comes once, in her talk.
GRAVE_MOSS = (('旁白', '小石碑被青苔盖住了一半，旁边的土被趴出了一个浅窝。'),)
GRAVE_BY_ONESELF = (('旁白', '一块小石碑，上面刻着一个「绯」字。'), ('B', '这是谁的墓？'))
MEMORY_LINES = (('旁白', '九尾没有出声。可你们都看见了那一天。搬家的车走远了，绯婆婆坐在门口，把最后半块饼掰给它。'),
                ('旁白', '后来她睡着了，没有再醒。九尾守了一夜，天快亮的时候，它的尾巴一条一条亮了起来。'))
TRUTH_LINES = (('A', '整个村子，都是它拿自己的火撑着的……就剩这一条了。再烧下去，它会死的。'),
               ('B', '可火一停，它就再也见不到她了。'))
MORE_TRUTH = (('旁白', '尾尖的火晃了一下，暗了一点。街尾的一间房子跟着闪了闪，又回来了。'),
              ('A', '我想让它活下去。'), ('B', '这种事……该我们替它决定吗？'))
FAREWELL_LINES = (('绯婆婆', '是你啊。你陪我走了这么远。'), ('绯婆婆', '我想起来了。我那天很暖和，一点也不怕。'),
                  ('绯婆婆', '别守着我了，去看看别的花。'))
DAWN_LINES = (('旁白', '太阳升起来了。这座山谷很久没有过早晨了。'),
              ('旁白', '九尾把花放在墓前，走回来，在你们身边坐下。'))
STAY_LINES = (('B', '我们不打扰你们了。'), ('绯婆婆', '这就走啦？路上当心。我送你们一程。'))
SEND_LINES = (('旁白', '绯婆婆把你们送到古道口。九尾跟在她旁边，走得很慢。'), ('绯婆婆', '下次来，花还开着呢。'))
REST_LINES = (('旁白', '山谷里只剩下墙基。九尾卧在墓边，下巴搁在一枝干了的花上，像是睡着了。'),
              ('A', '……它等到她了吗？'), ('B', '我想，等到了。'))
MEAL_LINES = (('旁白', '饼热乎乎的。嚼了半天，肚子还是空的。'), ('B', '盘子怎么又满了？'))
AGAIN_LINES = (('B', '……这句话刚才是不是说过一遍了？'),)
LOOK_LINES = (('A', '你看地上。只有我们两个有影子。'), ('B', '那两个孩子脚下……什么都没有。'))
GUEST_LINE = '你们见过一座灯塔吗？有只电龙在下面等我。'
PET_JOINED = '九尾眯起眼睛，把头往你手心里顶了顶。尾尖的火又亮了一点。'
PET_BOTH = '两只手一起落在它头上。九尾看看这个，又看看那个，尾尖的火全亮了。'
PET_REST = '毛还是软的，上面落了一层细细的灰。你一点一点替它拂干净。'
LOGS = {
    MET: '红石头的山谷里有个亮着灯的村子，路口的老婆婆送了每人一枝花。',
    ODD: '村里的人会把同一句话再说一遍，脚下也没有影子。',
    SEEN_WELL: '村里的井照出了山谷真正的样子，这里早就没有人了。',
    SEEN_GRAVE: '房子后面有一座墓，石头上刻着「绯」。',
    'stop': '决定让九尾停下来。它挡在绯婆婆身前。',
    STOP: '九尾的火停了。绯婆婆想起了那一天。',
    LEAVE: '决定不去打扰。绯婆婆把你们送到了古道口。',
    REST: '再回山谷时，那里只剩下墙基。九尾卧在墓边。',
    LAID: '在绯婆婆的墓前放了一枝花。',
}
# Character cards (format in people.py). look is a person or a form drawn by valley.js.
CARDS = {
    GRANNY: dict(name='绯婆婆', look='@granny', zone='red_rock_valley', line='今天的花开得特别好。', moments=[
        (MET, '她踮起脚，把一枝花别在你头上。'),
        (SEEN_GRAVE, '她总会走到屋后的那座墓前，却不记得那是谁。'),
        ('village', STOP, '她想起了那一天，说自己很暖和，一点也不怕。'),
        ('village', LEAVE, '她把你们送到古道口，说下次来花还开着。')]),
    FOX: dict(name='九尾', look='ninetales', zone='red_rock_valley', line='它总靠在绯婆婆的腿边。', moments=[
        (MET, '九条尾巴，只有一条的尾尖还亮着火。'),
        (SEEN_WELL, '整个村子都是它用自己的火撑着的。'),
        ('village', STOP, '它把最后一枝花放在墓前，等到了山谷的早晨。'),
        (REST, '它卧在墓边，像是睡着了。'),
        (LAID, '它的下巴边上，多了一枝新的花。')]),
    ALU: dict(name='阿禄', look=[7, 'baker'], zone='red_rock_valley', line=ALU_LINE, moments=[
        (MET, '每次有人进村，他都把刚出炉的饼往上一抛。'),
        (ODD, '他抛饼的样子，每一次都分毫不差。')]),
    GUEST: dict(name='借住的旅人', look='@guest', zone='red_rock_valley', line=GUEST_LINE, moments=[
        (GUEST_TALK, '他问起一座灯塔，说有只电龙在下面等他。'),
        ('village', '他留下一张纸条，说自己往北走了。')]),
}


# What a trainer says when the friend is not there to hear it ('*', see field/cast.py). A talk that is not here has no
# question and answer in it, so the reader may say all of it.
ALONE_LINES = {
    ENTER_LINES: (('*', '这种地方居然有个村子？……好香，有人在烤饼。'), ('阿禄', ALU_LINE)),
    AGAIN_LINES: (('*', '……这句话刚才是不是说过一遍了？'),),
    MEAL_LINES: (MEAL_LINES[0], ('*', '……盘子怎么又满了？')),
    LOOK_LINES: (('*', '地上只有我的影子。那两个孩子脚下……什么都没有。'),),
    MORE_ODD: (('*', '他们踩过去的地方，一点土都没扬起来。'), ('*', '先别声张。我到处看看。')),
    TRUTH_LINES: (('*', '整个村子，都是它拿自己的火撑着的……就剩这一条了。再烧下去，它会死的。'), ('*', '可火一停，它就再也见不到她了。')),
    MORE_TRUTH: (MORE_TRUTH[0], ('*', '我想让它活下去。可是……这种事，该我替它决定吗？')),
    STAY_LINES: (('*', '我不打扰你们了。'), STAY_LINES[1]),
    REST_LINES: (REST_LINES[0], ('*', '……它等到她了吧。')),
}
# For whoever slept, fought or was away while she said goodbye: told afterwards, as something that has been.
FAREWELL_TOLD = (('旁白', '你错过了那个傍晚。{mate}把它从头讲给你听。'),
                 ('旁白', '绯婆婆蹲下来，摸了摸九尾的头。「你陪我走了这么远。」'),
                 ('旁白', '「我想起来了。我那天很暖和，一点也不怕。」'), ('旁白', '「别守着我了，去看看别的花。」'),
                 ('旁白', '后来灯一盏一盏地灭了。九尾叼着最后一枝花，走上了石阶。'))
