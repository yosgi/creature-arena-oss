"""The shared parts of the easter eggs, shown with the egg of the tests (tests/sample_egg.py).
They need a stage opened with --egg."""


def place(s, x=28, y=27, hour=10):
    from stories import eggs
    if 'sample_fire' not in eggs.TABLE:
        raise SystemExit('This scene shows the egg of the tests: open the stage with --egg.')
    from sample_egg import SAMPLE
    eggs.TABLE[SAMPLE.id] = SAMPLE  # another scene may have changed it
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


def other(s, steps, zone='windmill_meadow', **more):
    """The same egg with other steps, ready to press with E (couch: F)."""
    import dataclasses

    from sample_egg import SAMPLE
    from stories import eggs
    takes = {name: dataclasses.replace(take, steps=steps, picture=eggs.Picture()) for name, take in SAMPLE.takes.items()}
    eggs.TABLE[SAMPLE.id] = dataclasses.replace(SAMPLE, zone=zone, takes=takes, **more)
    eggs.check(eggs.TABLE[SAMPLE.id])


def fly(s):
    """Somebody flies off and comes back, flies over things, and lies down to sleep."""
    from stories import eggs
    from stories.eggs import Cast
    noticed(s)
    other(s, (eggs.hide('bird'), eggs.wait(.4), eggs.show('bird', 28, 25), eggs.go('bird', 33, 25, straight=True),
              eggs.go('bird', 28, 25, straight=True), eggs.pose('partner', 'sleep', 5)),
          cast={'bird': Cast(form='pidgeot', at=(28, 25), face='east')})


def travel(s):
    """The old Growlithe has joined the team, has grown and walks out of the party."""
    from sample_egg import SAMPLE
    noticed(s)
    other(s, SAMPLE.takes['small'].steps)
    s.lead('arcanine')
    s.f.books[0][-1].update(bond='sample_dog', shiny=True)
    s.lead('charmander')
    s.quiet()


def spot(s):
    """The dog of the farm plays along, so its place is hidden meanwhile."""
    from stories import eggs
    from stories.eggs import Cast
    noticed(s)
    s.at('ranch', 13, 27)
    for seen in s.f.title_seen:
        seen.add('ranch')
    other(s, (eggs.wait(1.5), eggs.pose('dog', 'hop', 1.5), eggs.line('dog', '汪！'), eggs.wait(1.5)), zone='ranch',
          at=(13, 26), local=(), local_at=(), props={'fire': (15, 26)}, cast={'dog': Cast(spot='farm_dog', face='east')})


LONG = 'The wind blew it out again and the wood is wet. A warm tail would be a real help right now!'


def edge(s):
    """Long lines beside the upper edge of the map; for --lang en and large text."""
    from stories import eggs
    from stories.eggs import Cast
    noticed(s)
    s.at('windmill_meadow', 20, 3)
    other(s, (eggs.together(eggs.line('keeper', LONG), eggs.line('B', LONG[:47])), eggs.line('', LONG), eggs.line('keeper', LONG)),
          at=(20, 2), local_at=(22, 2), props={'fire': (18, 2)}, cast={'keeper': Cast(look=3, outfit='baker', at=(22, 2), face='west')})


def apart(s):
    """The two trainers are in different regions."""
    noticed(s)
    for seen in s.f.title_seen:
        seen.add('ranch')
    s.at('ranch', 13, 27, seat=1)


SCENES = {'egg-notice': noticed, 'egg-ball': ball, 'egg-nobody': nobody, 'egg-found': found, 'egg-fly': fly,
          'egg-travel': travel, 'egg-spot': spot, 'egg-edge': edge, 'egg-apart': apart}
