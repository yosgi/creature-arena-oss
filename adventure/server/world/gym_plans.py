"""Floor plans and furniture of the rebuilt gyms. Data only: furniture.py builds the rooms from it,
gyms.py runs the puzzles and web/gyms.js draws it.

Plan characters:
#  wall          .  floor
=  passable only once the puzzle opens it (Tide: stones at low tide; Wind: a boardwalk; Maple: the
dining-room door)
+  the Tide raft, which floats only at high tide
Other lowercase letters are solid and only matter to the drawing and the puzzles:
~ water   w water wheel   h pasture   b hay bale   m mud   s sled start   g sled goal   v wind
vane
f fence   k conveyor   c cutting table   t serving table   o stove   x decoration

To add a gym, write one entry in PLANS, register its puzzle in PUZZLES (gyms.py) and draw the room
in web/gyms.js.
entry        row of the entrance (the door is one cell below); door is its column
stage        cell of the leader; checkpoints are the students, who stand at (x, y-1)
props        furniture to look at: name, x, y, width, height, text; its cells become solid
inspect      the room's search spot, read from one cell below
"""

TIDE = """
#######################
#######################
#######################
#~~~~.............~~~~#
#~~~~.............~~~~#
#~~~~.............~~~~#
#~~~~.............~~~~#
#~~~~~~~~~~~~++~~~~~~~#
#~~~~~~~~~~~~++~~~~~~~#
#~~~~~~~~~~~~++~~~~~~~#
#~~~~~~~~~~~~++~~~~~~~#
#~~~~~~....w....~~~~~~#
#~~~~~~.........~~~~~~#
#~~~~~~.........~~~~~~#
#~~~~~~~==~~~~~~~~~~~~#
#~~~~~~~==~~~~~~~~~~~~#
#~~~~~~~==~~~~~~~~~~~~#
#~~~~~~~==~~~~~~~~~~~~#
#....w................#
#.....................#
#.....................#
#.....................#
###########.###########
#######################
"""

# A 15x8 pasture (x 4..18, y 8..15) chosen by a script: the goal takes at least five moves, stays
# reachable from every stop, and all three mud pits get hit. test_gyms.py checks this.
WIND = """
#########################
#########################
#########################
#.......bb..............#
#.......................#
#.......................#
#.......................#
#.......................#
#fffhhhhhhmhhhghhhhff==f#
#fffhbhhhhhhhhhbhhhff==f#
#fffhhhbhhhhhhhhhhhff==f#
#fffhhhhhhhhhhhhhhhff==f#
#fffhhhhhhhhhhhhhhhff==f#
#fffhhbhhhhhmhhhhhhff==f#
#fffhhhhhhbhhhhbhhbff==f#
#fffhhshbhhhhmhhhhhff==f#
#..................v....#
#.......................#
#.......................#
#.......................#
#.......................#
############.############
#########################
"""

MAPLE = """
#########################
#########################
#########################
#.......................#
#.......................#
#........ttttttt........#
#.......................#
#.......................#
############=############
#..ooooo.........ooooo..#
#.......................#
#.......................#
#..kkkkkkkkkkkkkkkkkkk..#
#..ccccccccccccccccccc..#
#.......................#
#.......................#
#.......................#
#.......................#
#.......................#
############.############
#########################
"""


def rows(text):
    out = text.strip().split('\n')
    assert len({len(r) for r in out}) == 1, 'uneven plan'
    return out


PLANS = {
    'room.tide_gym': dict(
        leader='tide', width=23, entry=21, door=11, stage=(11, 4), checkpoints=((9, 20),),
        plan=rows(TIDE), inspect=(18, 18),
        props=[('潮位钟', 5, 3, 2, 2, '钟面上没有数字，只画着「涨」和「退」。指针跟着水车走。'),
               ('救生圈架', 13, 18, 3, 1, '三只救生圈，最小的一只写着「玛力露专用」。'),
               ('贝壳柜', 1, 20, 1, 2, '每只贝壳下面压着一张纸条，写着是谁第一次走过石头路。')]),
    'room.wind_gym': dict(
        leader='wind', width=25, entry=20, door=12, stage=(12, 4), checkpoints=((9, 18), (18, 6)),
        plan=rows(WIND), inspect=(3, 16),
        props=[('风向仪', 2, 4, 2, 2, '铜制的风向仪跟着草场上的风转。背面刻着「别跟它犟，跟它走」。'),
               ('备用风铃', 21, 4, 2, 2, '铃身的刻线记录着历次比赛的风速。')]),
    'room.maple_gym': dict(
        leader='maple', width=25, entry=18, door=12, stage=(12, 6), checkpoints=((8, 17), (19, 5)),
        plan=rows(MAPLE), inspect=(3, 15),
        props=[('保温柜', 1, 3, 2, 2, '玻璃柜里摆着两份一模一样的枫叶便当。'), ('长凳', 19, 7, 3, 1, '两个坐垫挨在一起，中间放着一副筷子。'),
               ('票价牌', 21, 15, 2, 1, '「枫桥 → 潮汐镇　末班 18:10　首班 6:10」')]),
}
# Passable only through the puzzle: blocked according to its state until the room is solved.
GATED = '=+'


def cells(plan, kinds):
    """Cells of a plan that hold any of these characters."""
    return [(x, y) for y, row in enumerate(plan) for x, k in enumerate(row) if k in kinds]
