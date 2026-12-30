"""Maple Town. Its streets are in world/town_map.py; here are the houses' width, the freight line behind Sprout
Biotech and the small things to do along the streets.
"""
# Cells on each side of the door that a house covers (world/town_map.py SIZE).
SIZE = dict(town_station=3)
SOLID = {
    'mb_bell': [(0, 0)], 'mb_dock': [(0, 0)], 'mb_arch': [(0, 0), (3, 0)],
    'mb_wagon': [(-1, 0), (0, 0), (1, 0)], 'mb_tunnel': [(0, 0), (0, -1)],
    'mb_cabin': [(-1, 0), (0, 0), (1, 0)], 'mb_ties': [(-1, 0), (0, 0)], 'mb_trolley': [(0, 0), (1, 0)], 'mb_signal': [(0, 0)], 'mb_stop': [(-1, 0), (0, 0), (1, 0)], 'mb_engine': [(-1, 0), (0, 0), (1, 0)],
    'mb_books': [(-1, 0), (0, 0), (1, 0)], 'mb_beans': [(0, 0), (1, 0)],
}
PROPS = [
    # The timetable stands against the wall of the station, whose cells are blocked already.
    ('mb_flap', 30, 13), ('mb_bell', 7, 22), ('mb_crumbs', 28, 19), ('mb_arch', 4, 39), ('mb_dock', 58, 28),
    ('mb_engine', 57, 43), ('mb_books', 36, 44), ('mb_beans', 2, 40),
    # The freight wagon under its grey cover on the siding, and the end of the line at the cut in the wood.
    ('mb_wagon', 54, 7), ('mb_stop', 58, 5),
    # Along the main line: the tunnel it comes from, signals, the signal cabin, and what the track workers left.
    ('mb_tunnel', 2, 8), ('mb_signal', 6, 7), ('mb_signal', 60, 9), ('mb_cabin', 41, 6), ('mb_ties', 25, 6),
    ('mb_trolley', 51, 4), *(('mb_cosmos', x, 6, n) for n, x in enumerate((20, 30, 33, 36))),
    ('mb_cosmos', 48, 4, 1), ('mb_cosmos', 47, 5, 2), ('mb_cosmos', 11, 6, 3),
]
PLAY = [
    dict(id='maple_flap', at=(30, 14), do='try', verb='拨一下', name='翻牌时刻板',
         turns=('哗啦啦啦——牌子从头翻到尾，又翻了回来。', '「环线，每圈都停」。那块牌子的边都磨圆了。', '「南线，远途」。翻到一半卡住了，自己又弹了一下。',
                '最下面一行是「往北，货运」。开车时间那格空着。'),
         pair='你拨上面，我拨下面。整块板子哗啦啦响成一片，站长回头看了一眼。'),
    dict(id='maple_bell', at=(6, 22), aim=(1, 0), do='try', verb='拉一下', name='道口的铜铃',
         turns=('当。铃声顺着铁轨跑出去好远。', '当，当。栏杆跟着点了点头。', '当——有只伙伴在哪家窗口里应了一声。'),
         pair='当，当，当！两个人一起拉。小火车在远处鸣了一声笛，算是答应。'),
    dict(id='maple_doves', at=(28, 18), aim=(0, 1), face=0, do='try', verb='撒一把', name='广场上的波波',
         turns=('面包屑撒出去，三只波波一起低下了头。', '最胖的那只站着没动，等你扔到它嘴边。', '吃完了。它们歪着头看你，好像你还藏着一把。'),
         turns_rain=('雨把面包屑打湿了。波波不挑，照吃。',),
         pair='两边一起撒，波波不知道该先去哪边，在中间转了一圈。'),
    dict(id='maple_wish', at=(33, 22), do='try', verb='放一片叶子', name='喷泉',
         turns=('红叶落在水面上，绕着石头鲤鱼王转了一圈。', '又一片。它追着前面那片走。', '这片转得慢，停在鲤鱼王的影子里不肯走。'),
         pair='两片叶子碰了一下，粘在一起，一块儿转。'),
    dict(id='maple_boat', at=(20, 40), aim=(-1, 0), do='try', verb='放叶子船', name='湖边',
         turns=('叶子船晃了两下，稳住了，往湖中间去了。', '这一只有点歪，绕着弯也还在往前。', '风停了，船也停了。等一等，风又来了。'),
         turns_rain=('雨点砸在船上，叮叮咚咚的，像坐满了客人。',),
         pair='两只一起放！左边的先到木桩。……不对，是右边的。算了，都到了。'),
    dict(id='maple_robot', at=(58, 29), do='try', verb='擦擦脸', name='送货机器人的充电桩',
         turns=('屏幕上的灰擦掉了，露出两只弯弯的眼睛。', '它原地转了一圈，又转回来，把脸凑近了一点。', '「谢，谢。」它点了点头。你也点了点头。'),
         pair='一个擦左边，一个擦右边。它转了两圈，一圈给你，一圈给他。'),
    # The old engine out of service, in the grass at the end of the park.
    dict(id='maple_engine', at=(57, 44), do='seat', verb='爬进去', name='退下来的老车头',
         seats=[(-34, -43, 'sit', 0, -14), (-15, -43, 'sit', 0, -14)],
         lines=dict(day='把手磨得发亮，正好是一只手的形状。往前看，铁轨早就没了，长满了草。',
                    night='车头里还留着一点太阳的热气。远处那列小火车过去了，它好像也跟着抖了一下。',
                    rain='雨敲着铁皮顶。坐在里面，像还在跑。')),
    dict(id='maple_books', at=(36, 45), wide=(-1, 1), do='try', verb='翻一页', name='车厢书摊',
         turns=('《走遍环线》。每一页都是同一条铁路，画的季节不一样。', '《怎样和不肯进球的伙伴相处》。只有一页：「别催」。',
                '《枫糖饼的一百种吃法》。前九十九种都是「趁热」。', '一本没有字的书，夹着一片压平的红叶。有人在旁边写：「给下一个翻到的人」。'),
         turns_rain=('雨棚底下挤着几本怕潮的书。你把它们往里推了推。',),
         pair='两个人翻同一本，你看左边，我看右边，翻得比谁都慢。'),
    dict(id='maple_beans', at=(4, 40), aim=(-1, 0), do='build', verb='浇水', name='公共菜地', top=3, face=2,
         steps=('土咕嘟咕嘟喝了下去。豆苗抖了抖叶子。', '再一瓢。最边上那棵直起了腰。', '浇透了。木牌上写着「谁路过谁浇」。'),
         full='今天喝饱了，明天再来看它们长高了多少。', full_rain='今天有雨，天替你浇了。'),
    dict(id='maple_cut', at=(58, 6), do='look', verb='看看', name='铁轨的缺口',
         lines=dict(day='停车牌后面，铁轨钻进树林，一直往北。枕木缝里长着草，中间两道却磨得发亮。',
                    night='停车牌上的红灯亮着。树林那头黑黑的，风是凉的，从北边来。',
                    rain='雨水顺着铁轨往下淌，亮晶晶的两条线，拐过树林就看不见了。')),
]
