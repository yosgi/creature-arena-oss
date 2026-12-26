"""The reed hut at Starfall Lake."""

ROOMS = {
    # Where Auntie Sedge weaves, and where Dipper has his bed. One small, warm room with reeds
    # up to the roof. She is in it from nine in the evening to five in the morning (stories/lake_hut.py).
    'room.reed_hut': dict(
        plan=[
            '###########',
            '###########',
            '###########',
            '##.......##',
            '#.........#',
            '#.........#',
            '#.........#',
            '###.....###',
            '#####.#####',
            '###########',
        ],
        inspect=(7, 2), post=(4, 4),
        furniture=[
            ('织席子的架子', 3, 3, 3, 1, '席子织到一半。绿的一道，黄的一道，凑近闻，是晒过太阳的味道。'),
            ('小泥炉', 2, 3, 1, 1, '炉子上煨着一锅莲子汤。勺子有两把，一把特别长，不知道是盛汤的还是捞星星的。'),
            ('阿勺的小床', 8, 5, 2, 1, '席子中间睡出一个小小的坑。枕头底下压着一张湖的地图，画满了星星。'),
            ('芦苇捆', 1, 5, 1, 2, '一捆一捆顶到房梁。碰一下，整间屋子都跟着沙沙响。'),
            ('矮桌', 3, 6, 1, 1, '两只碗，一只扣着盖子。盖子上搁了张纸条：「给阿勺，凉了自己热」。'),
        ],
        other={2: {'night': '被子铺好了，床是空的。这个点，他在湖上捞星星呢。'}}),
}
