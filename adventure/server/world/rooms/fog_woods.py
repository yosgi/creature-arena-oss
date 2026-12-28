"""The cabin at the halt in the misty woods."""

ROOMS = {
    # Where Uncle Wick waits for the little train and keeps a lamp for whoever is still out in the fog.
    # Nobody lives here: small, old, warm, and everything stands ready for somebody passing through.
    'room.fog_halt': dict(
        plan=[
            '###########',
            '###########',
            '###########',
            '#.........#',
            '#.........#',
            '#.........#',
            '#.........#',
            '###.....###',
            '#####.#####',
            '###########',
        ],
        inspect=(5, 2),
        furniture=[
            ('小炉子', 2, 3, 1, 1, '水壶咕嘟咕嘟的。旁边倒扣着三只杯子，都擦干了。'),
            ('窗台的灯', 7, 3, 1, 1, '灯朝着林子。玻璃罩擦得比窗户还亮。'),
            ('露水罐', 8, 3, 2, 1, '一罐一罐贴着纸条：「一早的」「雨后的」「泡茶最好的」。'),
            ('旧毛垫', 8, 6, 1, 1, '垫子中间睡出了一个圆圆的坑，沾着好几种颜色的毛。小碗里的水是新换的。'),
            ('长凳', 1, 6, 2, 1, '三条毯子叠得整整齐齐。最短的那条，边上绣了一片叶子。'),
        ],
        other={1: {'night': '灯亮着，照出去一小段路。再远，就是雾了。',
                   'mist': '灯朝着林子。玻璃上全是雾，有人用手指擦出了一个圆。',
                   'rain': '雨顺着玻璃往下淌，灯在里面一点也不晃。'}}),
}
