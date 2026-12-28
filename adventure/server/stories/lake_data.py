"""Places and words of scenes 10 and 11 at Starfall Lake (docs/story_script.md)."""
from world.regions import LAKE_ISLAND, LAKE_SHORE, Z  # noqa: F401, the scenes use both

LAKE = Z('starfall_lake')

# ---- Scene 10 ----
# Whoever comes into this part of the west boardwalk (left, top, right, bottom) sees Suicune come. The only
# way from the ranch leads through it, and the lake was in sight long before.
STAGE = (13, 23, 21, 25)
FRONT = (15, 23)  # where one speaks to it, on the planks
WATER = (15, 20)  # where it stands, on open water
ISLE = (33, 13)  # where it lives, on the island
# The way it walks from the island to the boardwalk, open water only. Rings and a light run ahead of it.
TRAIL = (ISLE, (27, 15), (20, 18), WATER)
# Where the two stand when they see it, so that both are in the picture and nobody before it.
WATCH = ((14, 23), (16, 23))
# Ampharos comes running over the boardwalk from the east: from the first of these cells that is in nobody's
# picture, to the first of its places where nobody stands. One step from there it can touch their pockets.
DRAGON_FROM = ((36, 33), (46, 25), (54, 28))
DRAGON_SPOTS = {(18, 24): (17, 24), (12, 24): (13, 24)}
DRAGON_SPOT = (18, 24)
BOARDWALK_ROW = 27  # everything south of it is the southern water, with the planks between it and the island
DRAGON_HOME = (53, 29)  # and slowly back to the east shore, from where one sees the lighthouse
BOLT = (15.6, 21.2)  # where its lightning strikes, on the water between them

# ---- Scene 11 ----
NET_CELL = (27, 33)  # Lapras in the net, in the middle of the cove
HER_WAY = (NET_CELL, (27.6, 29.6))  # freed, she swims this far out, and turns
HER_BANK = (27, 34)  # and comes back to the shore, nearer to them than before
NET_SPOT = (27, 36)  # where one looks at her from
ASIDE = ((26, 36), (28, 36))  # where the two stand meanwhile: below the stone sill, never before her
POSTS = ((24, 33), (30, 33))  # the two posts with the knots
TIES = ((23, 33), (31, 33))  # where one stands to untie them
MEN = ((31, 34), (30, 35))  # the two in black, when they have come out: both inside one half of a shared picture
REEDS = ((33, 34), (34, 34))  # out of the reeds
EAST = ((57, 29), (57, 30))  # and off to the east: not over the bridge, which is being mended, but
THROUGH = ((66, 31.5), (66, 31.8))  # straight on through the tall reeds beside it, past the edge of the map

# ---- Where the two stand in each part of the story ----
# All of these places together are one scene: whoever is at any of them, or a few steps away, takes part and
# speaks, also where they stand further apart than two who just walk side by side (lake.py: lake_together).
BOARDWALK = (FRONT, *WATCH, *DRAGON_SPOTS)
COVE = (NET_SPOT, *ASIDE, *TIES, *MEN)
LANDING = (LAKE_SHORE, LAKE_ISLAND)

# (who, words[, words when the friend is not there]). Without the friend whoever reads says the lines of both.
INTRO = (
    ('旁白', '栈道上的水珠逆着风滚了回去。一只水君踏着湖面，停在你们面前。', '栈道上的水珠逆着风滚了回去。一只水君踏着湖面，停在你面前。'),
    ('水君', '（意念）网。污水。现在又是你们。这片湖，还剩什么可拿？'),
    ('A', '我们什么都没拿！这湖到底怎么了？', '我什么都没拿！这湖到底怎么了？'),
    ('水君', '（意念）每个人都这么说。出手吧。'),
)
# Somebody who has read it walked away and comes back.
INTRO_AGAIN = (('水君', '（意念）你们还在。那就出手吧。'),)
# The first encounter cannot be won: hold out until Ampharos comes and drive Suicune back together
# (scripts/battle/story_stand.gd).
DRIVEN_OFF = (
    ('A', '它的伤口一直在合上……要不是电龙，我们撑不到最后。'),
    ('B', '电龙！你怎么会在这儿？'),
    ('电龙', '（轻鸣）'),
)
# Why Ampharos comes: after the photo at the lighthouse (flags['tide_photo']) it knows the people
# in it.
WHY_PHOTO = (
    ('旁白', '电龙用鼻子碰了碰你们的口袋。灯塔下拍的那张合照，就放在里面。', '电龙用鼻子碰了碰你的口袋。灯塔下拍的那张合照，就放在里面。'),
    ('B', '它还记得我们！这么远的路，它是跑过来的？'),
)
WHY_LIGHT = (
    ('旁白', '电龙回头望了望潮汐镇的方向，尾巴上的灯一明一暗。'),
    ('B', '从灯塔上能看见这边变天……这么远的路，它是跑过来的？'),
)
# While Ampharos walks home.
FAREWELL = (
    ('A', '谢啦，电龙。你主人的事，我们没忘。'),
    ('B', '等一下，你听。南岸泉眼那边，有东西在撞木桩。', '等一下，什么声音？南岸泉眼那边，有东西在撞木桩。'),
    ('A', '走走走，过去看看！', '得过去看看！'),
)
# Whoever is at the spring already when it knocks there sees what it is.
AT_THE_NET = (
    ('B', '撞木桩的是它……是只拉普拉斯！'),
    ('A', '网都勒进背里了。得帮它！'),
)
NET_LINES = (
    ('旁白', '一张粗网绕住了拉普拉斯的背和前鳍，网绳还拴在泉眼旁的木桩上。'),
    ('B', '先别拉。它越挣扎，绳子就收得越紧。', '不能硬拉。它越挣扎，绳子就收得越紧。'),
    ('黑衣人', '手拿开。我们先找到的，网也是我们的。'),
    ('A', '绑成这样，还好意思说是你们的？'),
    ('黑衣人', '上面交代的，要一只能过湖的。你们非要管，就先赢了我。',
     '上面交代的，要一只能过湖的。你非要管，就先赢了我。'),
)
NET_AGAIN = (('黑衣人', '还不走？要管闲事，先赢了我。'),)
GIVE_UP = (('黑衣人', '不干了不干了。网扔这儿，路口的人都撤。回去就说，过湖的办法得另找。'),)
LOOSE = (('B', '好啦，前鳍能动了。去吧，回家去。'),)
BACK = (
    ('旁白', '拉普拉斯游出去两步，又掉头靠岸，把背压低了一点。'),
    ('拉普拉斯', '（轻鸣）谢谢。要过湖的话，我带你们去。'),
)
# After her welcome in the south: the island lies beyond the planks.
WAY_NORTH = ('B', '水君就在湖心的小岛上，栈道北边。沿着栈道往北走到头，从那儿骑上拉普拉斯，对面就是。今天不去也没事，它又不会跑。')
WAY_NOTE = '水君在湖心的小岛上。从栈道最北头骑拉普拉斯过去最近。'
WAY_AFLOAT = '小岛在栈道北边。上岸往北走到栈道尽头，再从那儿下水。'
ABOVE = (
    ('B', '「上面交代的」……他们上面是谁？'),
    ('A', '不知道。可是他们说「另找」，那就是还会去抓别的。', '他们还说「另找」，那就是还会去抓别的。'),
)
REMATCH = (
    ('水君', '（意念）泉水又流了。它是自己愿意跟着你们的。'),
    ('B', '网我们拖上岸了，再也缠不到谁了。', '网已经拖上岸了，再也缠不到谁了。'),
    ('A', '再打一场吧！这次我们可不会站不稳。'),
    ('水君', '（意念）……好。让你们的伙伴自己回答我。'),
)
# Whoever has read that and comes back, for instance after a lost battle.
REMATCH_AGAIN = (('水君', '（意念）你们又来了。好，再回答我一次。'),)

# ---- Told later ----
# What somebody reads who was not there: what happened, and what was said.
LATE_SUICUNE = '一只水君踏着湖面来过。它以为污水和网都是你们带来的。'  # to whoever has not met it
LATE_MEN = '泉眼边有个黑衣人，用网缠住了拉普拉斯。他说这是上面交代的，要一只能过湖的。'  # to whoever has not met them
LATE = dict(
    aftermath='电龙顺着栈道跑来，一道闪电落在水上，水君转身去了湖心。它的伤口一直在合上，要不是电龙，谁也撑不到最后。',
    photo='电龙用鼻子碰了碰放合照的那个口袋。它还记得照片里的人，这么远的路，是跑过来的。',
    light='电龙回头望了望潮汐镇，尾巴上的灯一明一暗。它从灯塔上看见这边变天，就一路跑过来了。',
    hear='电龙慢慢走回灯塔去了。它主人的事，谁都没忘。就在那时候，南岸泉眼那边有东西在撞木桩。',
    give_up='黑衣人认输了，扔下网就走，路口的人也都撤了。临走他说，过湖的办法得另找。',
    loose='绳结全解开了，拉普拉斯的前鳍又能动了。')
