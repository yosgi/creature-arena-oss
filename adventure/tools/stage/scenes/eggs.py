"""The shared parts of the easter eggs, shown with the egg of the tests (tests/sample_egg.py)."""


def place(s, x=28, y=27, hour=10):
    s.new(s.solo)
    s.station(0)
    s.at('windmill_meadow', x, y)
    s.clock(hour)
    s.quiet()
    for seen in s.f.title_seen:
        seen.add('windmill_meadow')


def noticed(s):
    """The leading partner suits: "!" and a look at the place."""
    place(s)
    s.lead('charmander')
    s.quiet()


def ball(s):
    """The partner who suits is further back in the party."""
    place(s)
    s.lead('charmander')
    s.lead('pidgey')
    s.quiet()


def nobody(s):
    """Nobody suits: the local says something."""
    place(s)
    for seat in (0, 1):
        s.lead('pidgey', seat=seat)
        s.f.party[seat] = s.f.party[seat][:1]
    s.quiet()


def found(s):
    """Both takes are in the journal."""
    noticed(s)
    day = s.f.life.day(s.f.now)
    s.f.egg_log['sample_fire'] = {'small': dict(form='charmander', shiny=False, day=day),
                                  'big': dict(form='charizard', shiny=False, day=day)}
    s.f.egg_props['sample_fire.fire'] = ['campfire', None]


SCENES = {'egg-notice': noticed, 'egg-ball': ball, 'egg-nobody': nobody, 'egg-found': found}
