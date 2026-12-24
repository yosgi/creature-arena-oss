"""Starfall Lake."""

PROPS = [('telescope', 10, 7), ('bench', 7, 8)]

DECALS = [('daisies', 4, 4, 16, 11)]

PLAY = [
    dict(id='lake_scope', at=(10, 8), do='look', verb='看一看', name='望远镜'),
    dict(id='lake_bench', at=(7, 9), do='seat', verb='坐下', name='湖边长椅',
         seats=[(1, -26, 'sit', 0, -14), (23, -26, 'sit', 0, -14)]),
]
