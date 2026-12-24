"""One small complete egg, used only by the tests and by tools/stage: a campfire that the wind blew
out on the meadow, and an old Growlithe who lies beside it."""
from stories import eggs
from stories.eggs import Cast, Egg, Picture, Take

SAMPLE = Egg(
    'sample_fire', '吹灭的营火', 'windmill_meadow', at=(30, 26),
    who=eggs.family('charmander', 'small', 'small', 'big'),
    label=lambda f: '营火' if f.egg_seen('sample_fire') else '灭了的营火', verb='借个火',
    local=('看火的人', '谁能借个火？'), local_at=(32, 25),
    other=lambda f, i: (('旁白', '火烧得正好。手伸过去，一会儿就暖了。' if f.egg_seen('sample_fire')
                         else '炭还是黑的。风一吹，灰就飞起来。'),),
    cast={'keeper': Cast(look=3, outfit='baker', at=(32, 25), face='west'),
          'dog': Cast(form='growlithe', at=(28, 25), face='east', bond='sample_dog')},
    props={'fire': (30, 25)},
    takes={
        'small': Take(
            steps=(
                eggs.go('partner', 30, 26), eggs.face('partner', 'north'), eggs.pose('partner', 'lean', 1),
                eggs.prop('fire', 'campfire'), eggs.sound('confirm'),
                eggs.together(eggs.emote('dog', 'heart'), eggs.line('keeper', '着了！')),
                eggs.mark(),
                eggs.together(eggs.pose('partner', 'hop', .9), eggs.pose('dog', 'nod', .9)),
                eggs.line('A', '好暖和呀。'), eggs.line('', '火苗稳稳地烧着。')),
            short=(eggs.go('partner', 30, 26), eggs.pose('partner', 'nod', .8)),
            note='它把尾巴尖凑过去，火就着了。', stays={'fire': 'campfire'}, gift=(('bread', 1),),
            picture=Picture(sky='dusk', things=(('campfire', 82, 66),),
                            cast=(('keeper', 116, 74, 'west'), ('dog', 126, 88, 'west')), partner=(50, 80, 'east'))),
        'big': Take(
            steps=(eggs.go('partner', 30, 26), eggs.pose('partner', 'puff', 1), eggs.prop('fire', 'logstack'),
                   eggs.line('keeper', '……柴都没了。')),
            note='轻轻哈了一口气，柴都没了。', stays={'fire': 'logstack'}, until='day',
            picture=Picture(things=(('logstack', 92, 66),), cast=(('keeper', 126, 76, 'west'),),
                            partner=(48, 80, 'east'))),
    }, again='day')


def install():
    if SAMPLE.id not in eggs.TABLE:
        eggs.install((SAMPLE,))
