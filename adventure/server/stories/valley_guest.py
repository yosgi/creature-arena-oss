"""Easter egg 8, the guest without a shadow (docs/story_script.md, eggs.py): a Ghost type who walks in front is asked to
the long table. Granny Fei takes it for one of the village and lays a place for it. It has never been asked to sit
down anywhere, sits up very straight and does not touch a thing. The bowl is real: when the village has gone it still
lies there (web/valley.js draws it, on the table and afterwards on the ground).
"""
from stories import eggs
from stories.eggs import Egg, Picture, Take
from stories.valley_words import BOWL, GRAVE_STAND, MET

RED_TABLE = 'red_table'
SEAT, SERVES = (20, 33), (22, 34)  # where the guest sits; where she stands and lays the table
WALK = 9  # seconds the scene waits for her at most


def called(f):
    """Whether she is on her way to the table, or there."""
    return bool(f.egg_scene and f.egg_scene['egg'].id == RED_TABLE and f.egg_scene['home'] is None)


def arrives(f, scene):
    scene.setdefault('called', f.now)
    if not f.valley_granny.at(SERVES) and f.now-scene['called'] < WALK:
        scene['next'] -= 2  # the step before this one is a short wait


def lays(f, scene):
    scene['bowl'] = True
    f.refresh = 0


def left(f, seats):
    f.flags[BOWL] = '1'


def supper(sits, last):
    p = eggs.PARTNER
    return (eggs.go(p, *SEAT), eggs.face(p, 'south'), eggs.pose(p, 'gaze', 1), eggs.wait(.2), eggs.run(arrives),
            eggs.line('', '「这位小客人，也是我们村的吧？来，坐下吃饭。」'), eggs.wait(.3), eggs.run(lays), eggs.sound('confirm'),
            eggs.emote(p, 'alert'), eggs.line('', '绯婆婆又摆上一副碗筷，小小的一副。'), *sits,
            eggs.line('B', '它看得好认真。', either=True), eggs.mark(), eggs.pose(p, 'nod', 1), eggs.line('', last),
            eggs.emote(p, 'heart'), eggs.wait(1.4))


def ready(f):
    return (f.valley_phase() in ('live', 'odd') and MET in f.flags and not f.valley_come
            and f.valley_granny.goal != GRAVE_STAND)


def take(sits, last, note, at=(80, 60, 'south')):
    return Take(supper(sits, last), note, done=left, picture=Picture(ground='stone', sky='dusk', things=(('rv_table', 56, 84), ('rv_bowl', 80, 72)), partner=at))


P = eggs.PARTNER
FORMS = {**eggs.of_type('ghost', 'other'), 'gastly': 'small', 'haunter': 'hands', 'gengar': 'big'}
EGGS = (Egg(
    RED_TABLE, '没有影子的客人', 'red_rock_valley', at=(20, 34), who=FORMS, when=ready, label='长桌', verb='请它入座',
    local=('阿禄', '桌上今天多摆了一副碗筷，也不知道是给谁的。', '绯姨说，来的都是客，坐下就是自家人。'), local_at=(23, 34),
    takes={
        'small': take((eggs.pose(P, 'hop', .7), eggs.pose(P, 'hop', .7), eggs.pose(P, 'hop', .7), eggs.pose(P, 'sit', 1.4)),
                      '它端端正正地飘在凳子上，一口也没舍得穿过去。', '坐在凳子上老是飘起来。它往下按了三回。'),
        'hands': take((eggs.pose(P, 'sit', 2),), '两只手规规矩矩地放在碗边，一口也没舍得动。', '两只手规规矩矩地放在碗边。'),
        'big': take((eggs.pose(P, 'shake', .8), eggs.pose(P, 'sit', 2)), '凳子太小，它就坐在地上。碗是桌上最小的那一只，它捧了很久。',
                    '它坐在地上，还是比桌子高。'),
        'other': take((eggs.pose(P, 'sit', 2),), '它坐得端端正正，点了一下头。从来没有谁请它上过桌。', '从来没有谁请它上过桌。'),
    }),)
