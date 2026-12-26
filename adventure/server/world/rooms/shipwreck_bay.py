"""The hold of the great wreck."""

ROOMS = {
    # Under the deck, between her ribs. The way in is the hatch at the bottom; from there the eye goes along the
    # drag marks to the empty crate, then to the bell, and last to the blanket behind the crates.
    # Bell (9, 6) and blanket (1, 6) belong to the story (stories/bay.py) and are drawn in web/bay.js.
    'room.wreck_hold': dict(
        plan=[
            '###############',
            '###############',
            '###############',
            '###.........###',
            '#.............#',
            '#.............#',
            '#.............#',
            '#.............#',
            '#.............#',
            '##...........##',
            '#######.#######',
            '###############',
        ],
        inspect=(7, 3), post=(12, 6),
        furniture=[
            ('木箱', 1, 5, 2, 1, '箱子上的绳结打得很认真，一个都没松。'),
            ('空木箱', 4, 6, 1, 1, '只剩一把稻草。箱板里面有几道抓痕。'),
            ('水桶', 12, 8, 1, 1, '半桶淡水，桶边搭着一只小勺子。'),
            ('吊床', 11, 3, 1, 1, '补过七八次的旧帆布，还是有人睡。'),
        ]),
}
