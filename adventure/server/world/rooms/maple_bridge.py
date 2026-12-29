"""The hall of the central station of Maple Town. Its other rooms have no plan of their own yet."""

ROOMS = {
    # A wide hall under the glass arch: tickets on the left, the model railway on the right, benches on both
    # sides of the way to the doors. The board with the fares hangs under the clock.
    'room.maple_station': dict(
        plan=[
            '#################',
            '#################',
            '#################',
            '#...............#',
            '#...............#',
            '#...............#',
            '#...............#',
            '#...............#',
            '#...............#',
            '##.............##',
            '########.########',
            '#################',
        ],
        inspect=(8, 3),
        furniture=[
            ('售票窗', 1, 3, 3, 1, '窗口后面挂着一排剪票钳。有一把特别小，给个子矮的客人自己剪。'),
            ('线路图', 4, 3, 2, 1, '一圈轨道弯成枫叶的样子。最上面还画了一条虚线，出了图的边。'),
            ('火车模型', 12, 3, 2, 2, '小火车跑得和外面那列一样慢。车厢里坐着豆子大的老爷爷，也在打瞌睡。'),
            ('候车长椅', 2, 6, 4, 1, '椅背上刻着「给等人的人」。'),
            ('候车长椅', 11, 6, 4, 1, '坐垫有一块磨得最亮，正对着出站口。'),
            ('行李堆', 1, 8, 2, 1, '最上面的箱子贴满了车站的贴纸，一张压着一张。'),
            ('失物招领架', 14, 8, 2, 1, '一只手套、三把伞、半块枫糖饼。饼上插着小纸条：「还要，请不要吃」。'),
        ]),
}
