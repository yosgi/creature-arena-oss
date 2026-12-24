"""Easter eggs of the ranch (eggs.py): a Growlithe or an Arcanine counts the sheep with old Damai,
and a flying partner carries Xiaodou's letter to the sea. ranch_life.py hands them over and says
when they may begin.
"""
from stories import eggs
from stories.eggs import Cast, Egg, Picture, Take

COUNT, COUNT_HOME, BIRD = 'count_sheep', 'count_sheep_home', 'letter_bird'
DOGS = eggs.family('growlithe', 'small', 'big')
# They have wings, but swim or run.
GROUNDED = {'gyarados', 'mantine', 'doduo', 'dodrio'}
BIRDS = {form: take for form, take in eggs.of_type('flying').items() if form not in GROUNDED}


def nods(first, last):
    """Both heads dip at every sheep; the thought over them shows the number (maps/ranch_eggs.js)."""
    out = []
    for n in range(first, last+1):
        out += [eggs.prop('count', str(n)),
                eggs.together(eggs.pose('dog', 'nod', .7), eggs.pose('partner', 'nod', .7))]
    return tuple(out)


def beside(x, y, big):
    """The partner takes its place next to him. A grown one lies down, so as not to tower over him."""
    low = (eggs.face('dog', 'partner'), eggs.pose('partner', 'sit', 1.6),
           eggs.line('', '它比大麦高出一大截，就趴了下来，把头放得跟他一样低。')) if big else (
        eggs.pose('partner', 'sit', 1),)
    return (eggs.go('partner', x, y), eggs.face('partner', 'east'), *low,
            eggs.face('dog', 'east'), eggs.wait(.4))


def twelfth():
    """At eleven the old dog stops; the partner nods once more."""
    return (eggs.wait(1), eggs.pose('partner', 'nod', .7), eggs.prop('count', '12'),
            eggs.face('dog', 'partner'), eggs.emote('dog', 'question', 1.4), eggs.line('B', '……十二。'),
            eggs.mark(), eggs.pose('dog', 'hop', .8), eggs.emote('dog', 'heart'), eggs.wait(1.2))


def counting(big):
    note = ('它趴得很低，好让大麦不用抬头。' if big else '十一只，它多点了一下头。')
    return Take(steps=beside(11 if big else 12, 25, big)+nods(1, 11)+twelfth(),
                short=beside(11 if big else 12, 25, False)[:2]+nods(9, 11)+(eggs.pose('partner', 'nod', .7),
                                                             eggs.prop('count', '12'), eggs.wait(1)),
                note=note, gift=(('snack', 1),),
                picture=Picture(ground='grass', sky='dusk', cast=(('dog', 84, 74, 'east'),),
                                partner=(54, 70, 'east')))


def together(big):
    return Take(steps=(*beside(46, 31, big)[:1], eggs.face('partner', 'west'),
                       eggs.pose('partner', 'sit', 1), *nods(1, 12), eggs.emote('ewe', 'heart'),
                       eggs.line('B', '十二只，一只不少。'), eggs.mark(),
                       eggs.together(eggs.emote('dog', 'heart'), eggs.pose('partner', 'hop', .8)),
                       eggs.wait(1)),
                short=(eggs.go('partner', 46, 31), eggs.face('partner', 'west'), *nods(10, 12)),
                note='三只挨在一起，从一数到十二。', gift=(('snack', 1),),
                picture=Picture(ground='grass', sky='dusk',
                                cast=(('ewe', 52, 66, 'east'), ('dog', 80, 76, 'west')),
                                partner=(110, 74, 'west')))


def fly_off(field, scene):
    """It is on its way for the day: the next partner in the party walks in front meanwhile."""
    seat, slot = scene['seat'], scene['slot']
    others = [n for n in field.party[seat] if n != slot]
    if others:
        field.manage(seat, ['lead', others[0]])


def letter(sent):
    return Take(
        steps=(eggs.go('partner', 41, 16), eggs.face('partner', 'kid'), eggs.pose('partner', 'lean', 1),
               eggs.line('', '它叼起那封信，看看小豆，又看看海的方向。'),
               eggs.together(eggs.pose('kid', 'hop', 1.4),
                             eggs.line('kid', '你认识我爸爸吗？！他很高！！声音很大！！')),
               eggs.pose('partner', 'nod', .8), eggs.mark(), eggs.sound('confirm'), eggs.hide('partner'),
               eggs.line('', '它越飞越高，越飞越小，看不见了。'), eggs.run(fly_off)),
        note='它叼着小豆的信，往海上飞去了。', gift=(('bait', 3),), done=sent,
        picture=Picture(ground='grass', cast=(('kid', 56, 80, 'east'),), partner=(104, 44, 'east')))


def ranch_eggs(dog, ewe, kid, dog_home, open_, sent):
    """The records; keys of the places and what decides come from ranch_life.py. open_: egg -> a
    condition on the field.
    """
    return (
        Egg(COUNT, '一起数羊', 'ranch', at=(13, 25), who=DOGS, place=dog, verb='一起数',
            when=open_(COUNT), again='day', cast={'dog': Cast(spot=dog, face='east')},
            props={'count': (13, 25)}, takes={'small': counting(False), 'big': counting(True)}),
        Egg(COUNT_HOME, '十二只，一只不少', 'ranch', at=dog_home, who=eggs.family('growlithe', 'any'),
            place=dog, verb='一起数', when=open_(COUNT_HOME), again='day', grows=False,
            cast={'dog': Cast(spot=dog, face='west'), 'ewe': Cast(spot=ewe, face='west')},
            props={'count': dog_home}, takes={'any': together(False)}),
        Egg(BIRD, '送信的鸟', 'ranch', at=(39, 17), who=BIRDS, place=kid, verb='让它去送',
            when=open_(BIRD), grows=False, cast={'kid': Cast(spot=kid, face='east', scale=.86)},
            takes={'any': letter(sent)}))
