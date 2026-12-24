"""Elite partners that leave footprints. The rules of following them are in field/trails.py.

Each entry of TRAIL_TEXT holds the text at the second track, at the third track and at the den, and
the line when the elite comes out.
"""
from creatures.field_data import POOLS
from stories.episode import Episode
from world.regions import Z

TRAIL_TEXT = {
    'elite9': ('脚印在鱼篓旁边转了一圈，篓里少了一条小鱼。', '屋檐上传来轻轻的铃铛声，一闪就不见了。',
               '两个木箱之间的缝隙里，有一条尾巴在慢慢地摇。', '猫老大从箱子后面踱出来，叼着的小鱼掉在了地上。', ''),
}
# Terrain in which an elite hides; other elites use any terrain.
TRAIL_COVER = {'elite9': 'TF'}


def register(places):
    # Keep the old place id so that trail progress and results load from existing saves.
    town = Z('tide_town')
    places.spot('elite9', town, 16, 32, '隐秘足迹', 'elite', 'persian', 3, terrain='grass',
                ally=POOLS[town][1], hint='一串湿脚印绕到了灯塔后面。', power=.6)


EPISODE = Episode('elites', register=register)
