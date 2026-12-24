"""Tide Town: scenes 1 to 4 and the town over the day."""


def _team(s, **story):
    """The first morning is over; the story of the town stands where `story` says."""
    s.new(s.solo)
    s.quiet()
    s.f.tide_story.update(dict(active=True, opening=[True, True], accepted=True), **story)
    s.clock(9.5)


def _dragon(s, dx=-1):
    from world.places import SPOTS
    p = SPOTS['lamplight']
    s.at('tide_town', p['x']+dx, p['y'], 0)
    s.at('tide_town', p['x']+dx+(2 if dx < 0 else 1), p['y'], 1)


def _bread(s):
    s.f.life.bags[0]['bread'] = 3


def opening(s):
    s.new(s.solo)
    s.clock(8.2)


def quest(s):
    _team(s, accepted=False)
    _qiao(s)
    s.f.life.speak(s.f, 0, 4, False)


def _qiao(s):
    from world.regions import cell
    x, y = cell(s.f.life.residents[4].pos)
    s.at('tide_town', x+1, y, 0)
    s.at('tide_town', x+1, y-1, 1)


def meet(s):
    _team(s)
    _bread(s)
    _dragon(s)
    s.f.act(0, 'site', 'lamplight')


def reveal(s):
    _team(s, met=True, heard=True)
    from world.places import SPOTS
    p = SPOTS['tide']
    s.at('room.tide_gym', p['x']-1, p['y']+3)
    for row in s.f.seen:
        row['tide'] = '胜利'
    s.f.gym_room(0).act_out('won', '')  # she has just lost the battle
    for i in s.f.tide_seats():
        s.f.tide_open(i, 'tide_reveal')


def back(s, bread=True):
    _team(s, met=True, heard=True)
    for row in s.f.seen:
        row['tide'] = '胜利'
    if bread:
        _bread(s)
    _dragon(s)
    s.f.act(0, 'site', 'lamplight')


def choose(cmd):
    def play(s):
        back(s)
        s.f.agreed = True
        s.f.resolve(0, [s.f.panel[0][1], cmd])
        s.f.agreed = False
    return play


def photo(s):
    _team(s, met=True, heard=True, choice=['give', 'give'])
    _dragon(s)
    for i in s.f.tide_seats():
        s.f.tide_open(i, 'dragon_photo')
    s.f.qiao_for_camera()


def shoot(s):
    photo(s)
    s.f.resolve(0, [s.f.panel[0][1], 'shoot'])


def _photo_done(s):
    _team(s, met=True, heard=True, choice=['give', 'give'])
    _dragon(s)
    s.f.take_photo(0)
    s.f.tide_scene = None


def letter(s):
    _photo_done(s)
    s.f.offer_letters(0)


def write(s):
    letter(s)
    s.f.agreed = True
    s.f.resolve(0, [s.f.panel[0][1], 'write'])
    s.f.agreed = False


def same(s):
    write(s)
    s.f.tide_scene['at'] -= 7.5


def after(hour, sky=''):
    def play(s):
        write(s)
        s.f.tide_scene = None
        s.quiet()
        s.clock(hour)
        _dragon(s, 2)
        if sky:
            s.f.sky = sky
    return play


def pet(*cells):
    """Hands on Ampharos: from these cells beside it."""
    def play(s):
        after(10)(s)
        f = s.f
        f.offline = [False, False]  # both pages are only just loading
        f.dragon_armed, f.dragon_away = [False, False], [False, False]
        from world.places import SPOTS
        p = SPOTS['lamplight']
        for i, (x, y) in enumerate(cells):
            s.at('tide_town', p['x']+x, p['y']+y, i)
        for i in range(len(cells)):
            f.pet_dragon(i)
    return play


def waiting(s):
    _team(s, accepted=False)
    _dragon(s, 3)


SCENES = {
    'tide-opening': opening, 'tide-quest': quest, 'tide-waiting': waiting, 'tide-meet': meet,
    'tide-reveal': reveal, 'tide-back': back, 'tide-back-empty': lambda s: back(s, False),
    'tide-feed': choose('give_bread'), 'tide-sit': choose('keep_bread'), 'tide-photo': photo,
    'tide-shoot': shoot, 'tide-letter': letter, 'tide-write': write, 'tide-same': same,
    'tide-pet-left': pet((-2, 0)), 'tide-pet-right': pet((2, 0)), 'tide-pet-above': pet((0, -1)),
    'tide-pet-below': pet((0, 1)), 'tide-pet-two': pet((-1, 0), (5, 2)),
    'tide-morning': after(9), 'tide-evening': after(16.8), 'tide-night': after(21), 'tide-rain': after(11, '小雨'),
}


def grill(form, again=False):
    def play(s):
        after(11)(s)
        s.at('tide_town', 31, 35, 0)
        s.at('tide_town', 32, 35, 1)
        if form:
            s.lead(form)
        if again:
            s.f.egg_log['skewers'] = {'small': dict(form='charmander', shiny=False, day=0)}
            s.f.egg_props['skewers.grill'] = ['lit', None]
        s.quiet()
    return play


SCENES.update({'tide-grill-small': grill('charmander'), 'tide-grill-middle': grill('charmeleon'),
               'tide-grill-big': grill('charizard', again=True), 'tide-grill-nobody': grill('pidgey')})
