"""The house of the windmill meadow."""

ROOMS = {
    # Eight sides under the cap of the mill. The stones on the left below the great wheel, the hoist for
    # the sacks on the right.
    'room.windmill': dict(
        plan=[
            '#############',
            '#############',
            '#############',
            '#############',
            '###.......###',
            '#...........#',
            '#...........#',
            '#...........#',
            '#...........#',
            '##.........##',
            '######.######',
            '#############',
        ],
        inspect=(6, 3), post=(4, 5),
        furniture=[
            ('磨盘', 1, 5, 3, 3, '谷子从中间掉进去，面粉从边上跑出来。'),
            ('谷仓', 10, 5, 2, 2, '袋口缝着面包房的名字。'),
            ('齿轮', 8, 8, 3, 1, '小齿轮一转，屋顶就吱呀一声。'),
            ('楼梯', 8, 4, 1, 1, '台阶上全是面粉脚印，只有上去的，没有下来的。……哦，扶手擦得可亮了。'),
        ]),
}
