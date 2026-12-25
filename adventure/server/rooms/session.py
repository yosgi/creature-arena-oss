from battle.formation import effect, types
from battle.trainers import trainers
from creatures.growth import describe
from creatures.roster import PARTNERS, valid
from field.wild import Field
from i18n import Name


def trainer(i):
    return dict(name='', look=i, partner=-1, owned=[], team=[])


def companion_pick(mine):
    """First partner of the solo companion: the next in the row that does not fear water, for the
    first gym is met with these two."""
    row = [(mine+n) % len(PARTNERS) for n in range(1, len(PARTNERS))]
    return next(n for n in row if effect('water', types(PARTNERS[n]['id'])) <= 1)


class Adventure:
    def __init__(self):
        self.players = [trainer(i) for i in range(2)]
        self.solo = False
        self.revision = 1
        self.field = None
        self.kind = 'lobby'
        self.ready = [False, False]
        self.answers = [None, None]

    def open_picker(self):
        self.kind = 'pick'
        self.ready = [False, False]
        self.revision += 1

    def start_solo(self, rev, profile):
        if self.kind != 'lobby' or self.revision != rev or self.solo:
            return
        if not self.ready[0]:
            self.act(0, dict(action='ok', rev=rev, value=profile))
        if not self.ready[0] or self.kind != 'lobby':
            return
        self.solo = True
        host = self.players[0]
        self.players[1].update(name='小岚' if host['name'] != '小岚' else '阿澈', look=host['look'] ^ 1)
        self.open_picker()

    def revision_for(self, i):
        return self.revision + (self.field.changes[i] if self.field else 0)

    def view(self, i):
        scene = self.field.view(i) if self.field else dict(kind=self.kind)
        if self.kind == 'pick':
            scene['pending'] = self.answers[i]
        encounter = self.field.fights[i] if self.field else None
        players = [dict(p, owned=p['owned'].copy(), team=p['team'].copy(),
                        offline=bool(self.field and self.field.offline[k]),
                        # in no battle and at no result: the page of this trainer shows the map
                        onMap=bool(self.field and not (self.field.fights[k] or self.field.results[k])))
                   for k, p in enumerate(self.players)]
        # While the pair is separated in the misty woods, leave out the friend's position, name,
        # arrow and minimap mark: for the client the friend is not in this region.
        if self.field and self.field.fog_apart():
            players[1-i].update(region=-1, pos=[0, 0], moving=False, battling=False, apart=True)
        partner = self.players[i]['partner']
        journal = {partner: describe(partner, 0)} if partner >= 0 else {}
        fight = dict(encounter.meta(i), trainers=trainers(encounter, self.players)
                     ) if encounter else None
        return dict(scene=scene, solo=self.solo, players=players, ready=self.ready.copy(),
                    rev=self.revision_for(i), fight=fight,
                    journal=journal)

    def choose(self, i, picks):
        if self.kind != 'pick' or self.ready[i] or not valid(picks):
            return
        self.answers[i] = picks.copy()
        self.ready[i] = True
        if self.solo:
            self.answers[1] = [companion_pick(picks[0])]
            self.ready[1] = True
        if all(self.ready):
            for player, team in zip(self.players, self.answers):
                player.update(owned=team.copy(), team=team.copy(), partner=team[0])
            self.field = Field(self.players, self.solo)
            self.field.start_tide_story()
            self.kind = 'field'
            self.ready = [False, False]
            self.revision += 1

    def stop(self, i):
        if self.field:
            self.field.stop(i)

    def act(self, i, msg):
        if not isinstance(msg, dict) or msg.get('rev') != self.revision_for(i):
            return
        action, value = msg.get('action'), msg.get('value')
        if self.field:
            return self.field.act(i, action, value)
        if action == 'cancel':
            self.ready[i] = False
            return
        if action != 'ok' or self.ready[i]:
            return
        if self.kind == 'pick':
            return self.choose(i, value)
        if not isinstance(value, dict):
            return
        name, look = value.get('name'), value.get('look')
        if type(look) is not int or not 0 <= look < 8 or not isinstance(name, str):
            return
        name = ''.join(c for c in name if c.isalnum() or c in ' ·_-').strip()[:8]
        if not name:
            return
        self.players[i].update(name=Name(name), look=look)
        self.ready[i] = True
        if all(self.ready):
            self.open_picker()

    def tick(self, dt):
        return self.field.tick(dt) if self.field else False
