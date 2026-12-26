"""Scenes 6 to 9 of the script, on the ranch: the lamb, old Damai, the wind badge and the kite."""


def ranch(x, y, hour=10, flags=None, seen=None):
    """The ranch right after the road to it opened; flags: how far the stories are."""
    def play(s):
        from stories.ranch import CALL
        s.new(s.solo)
        f = s.f
        s.station(0)
        for key in ('ranch_fraud',):
            f.flags.pop(key, None)
        for row in f.seen:
            row.pop('wind', None)
            row[CALL] = 1
            row.update(seen or {})
        f.flags.update(flags or {})
        s.at('ranch', x, y)
        s.clock(hour)
        s.quiet()
        f.life.coins[:] = [60, 60]
    return play


def coming(s):
    """Walking in from the meadow: he starts to wave once he is in sight."""
    ranch(23, 26)(s)
    for row in s.f.seen:
        row.pop('ranch_call', None)


def room(name, flags=None, hour=10, x=3, y=6):
    def play(s):
        ranch(10, 24, hour, flags)(s)
        s.at('room.'+name, x, y)
    return play


def counting(lead, flags=None, hour=10):
    """Easter egg 3 with this partner in front."""
    def play(s):
        ranch(*((45, 32) if flags else (13, 26)), hour, flags)(s)
        s.lead(lead)
        s.f.players[0]['face'] = 4  # towards the dog
        s.quiet()
    return play


def bird(form, more=None):
    """Easter egg 4."""
    def play(s):
        ranch(39, 18, flags=dict({'farm_kite': '1'}, **more or {}))(s)
        if more:
            from activities.life import HOUR
            s.f.life.offset += 24*HOUR  # the next morning
        else:
            s.lead(form)
        s.quiet()
    return play


NOTE = {'ranch_choice': 'refused', 'ranch_evidence': '1', 'ranch_lead': '0'}
PAID = {'ranch_choice': 'both', 'ranch_paid': '40,40', 'ranch_evidence': '1', 'ranch_lead': '0'}
OVER = {'ranch_fraud': '1', 'ranch_choice': 'refused'}
STRAP = {'farm_heard': '1', 'farm_rope': '1'}

SCENES = {
    # 7, the lamb that will not wake
    'ranch-call': coming,
    'ranch-lamb': ranch(33, 30),
    'ranch-idle': ranch(28, 32),
    'ranch-paid': ranch(29, 33, flags={'ranch_choice': 'both', 'ranch_paid': '40,40'}),
    'ranch-hut': ranch(27, 22, flags={'ranch_choice': 'refused'}),
    'ranch-expose': ranch(33, 30, flags=PAID),
    'ranch-expose-refused': ranch(33, 30, flags=NOTE),
    'ranch-home': ranch(24, 24, flags=OVER),
    # 6, the old dog who counts sheep
    'ranch-dog': ranch(12, 27),
    'ranch-dog-evening': ranch(12, 27, hour=17),
    'ranch-dog-night': ranch(12, 27, hour=21),
    'ranch-shepherd': ranch(54, 22),
    'ranch-ewe': ranch(43, 30, flags={'farm_heard': '1'}),
    'ranch-strap': ranch(13, 26, flags=STRAP),
    'ranch-together': ranch(43, 32, flags=dict(STRAP, farm_counted='1')),
    'ranch-together-evening': ranch(43, 32, hour=17.1, flags=dict(STRAP, farm_counted='1',
                                                                  farm_blanket='ewe')),
    # 8, the wind from the lake
    'ranch-wind': ranch(45, 25, flags=OVER, seen={'wind': '胜利', 'reins': '收到了'}),
    # 9, the kite that broke loose
    'ranch-kid': ranch(39, 18),
    'ranch-kid-night': ranch(39, 18, hour=21),
    'ranch-kite': ranch(57, 33),
    'ranch-letter': ranch(39, 18, flags={'farm_kite': '1'}),
    # Easter eggs
    'egg-sheep': counting('growlithe'),
    'egg-sheep-big': counting('arcanine', hour=17),
    'egg-sheep-home': counting('growlithe', flags=dict(STRAP, farm_counted='1')),
    'egg-letter': bird('pidgeot'),
    'egg-letter-back': bird('', {'farm_letter': 'bird:0', 'farm_bird': 'pidgeot'}),
    # At home
    'ranch-shed': room('wool_shed'),
    'ranch-shed-wool': room('wool_shed', {'farm_wool0': '1', 'farm_wool1': '1', 'farm_wool2': '1'}),
    'ranch-kennel': room('dog_house'),
    'ranch-dairy': room('cheese_house'),
    'ranch-herder': room('herder_hut', {'ranch_choice': 'refused'}, x=3, y=5),
    'ranch-herbs': room('herbalist'),
    'ranch-blanket-lamb': ranch(30, 32, flags=dict(farm_carry='lamb:0')),
    'ranch-blanket-ewe': ranch(41, 32, flags=dict(farm_carry='ewe:0')),
    'ranch-weaver': ranch(9, 22, flags={'farm_wool0': '1', 'farm_wool1': '1', 'farm_wool2': '1'}),
}
