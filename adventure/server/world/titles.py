"""Title cards when entering a map, like the opening of a cartoon episode. MapTitles is mixed into
Field; web/titles.js draws them.
- A map with a story shows each player a card on the first visit: episode number, title, one hint
and a small picture. The number counts story maps in the order this world reached them and is
shared by both players, so it has no gaps whatever the route.
- Later visits, and maps without a story, only show a name plate drawn by the client.
- Maps whose story is already over show no card, so old saves do not replay them.
To add a map, add one row to TITLES. done lists flags that mean the story here is over (any of
them counts; empty if there is none). art is a key of SCENES in web/titles.js; without a picture
only the text is shown.
The client holds an opening dialogue back while the card is up. Walking normally closes an open
dialogue, so stroll() keeps a waiting one until the card is gone.
"""
from world.regions import OUTDOORS, REGION_IDS, TOWN, Z

TITLES = {
    'tide_town': dict(title='等待归来的电龙', hint='灯塔下面，有谁一直望着海。', art='lighthouse', done=()),
    'windmill_meadow': dict(title='挡路的大家伙', hint='路中间睡着一座小山。', art='sleeper', done=('road',)),
    'ranch': dict(title='叫不醒的小羊', hint='小卷怎么也不醒，真的是生病了吗？', art='lamb', done=('ranch_fraud',)),
    'starfall_lake': dict(title='湖心的水君', hint='湖水脏了，湖的主人很生气。', art='lake', done=('lake_lapras',)),
    'fog_woods': dict(title='雾是谁的家', hint='过桥以后，别松开同伴的手。', art='fog', done=('fog_end',)),
    'shipwreck_bay': dict(title='烧起来的渔村', hint='暴鲤龙为什么这么生气？', art='fire', done=('bay',)),
    'red_rock_valley': dict(title='没有影子的村庄', hint='这里的傍晚，好像特别长。', art='village', done=('village',)),
    'mist_pines': dict(title='数到十', hint='旧校舍里，有谁还躲着没出来。', art='school', done=('school',)),
    'maple_bridge': dict(title='红叶列车', hint='呜——下一站，想去哪儿玩？', art='train', done=()),
    'north_wind': dict(title='断桥', hint='对岸的雪人，一天比一天多。', art='bridge', done=('bridge',)),
}
# On arrival keep the dialogue this many seconds, until the client reports that the card is up. It
# reports again while the card stays, so a lost connection simply runs out.
ARRIVE_HOLD, CARD_HOLD = 2, 6


def public():
    """Table for the client, keyed by runtime region index."""
    return {Z(k): {f: v[f] for f in ('title', 'hint', 'art')} for k, v in TITLES.items()}


class MapTitles:
    def init_titles(self):
        self.title_order = []  # story maps reached so far (region ids), in order
        self.title_seen = [set(), set()]  # maps whose card each player has seen
        self.title_at = [None, None]
        self.title_until = [0, 0]

    def title_first(self, i, key):
        """Whether this player should still see the card here."""
        return (key in TITLES and key not in self.title_seen[i]
                and not any(k in self.flags for k in TITLES[key]['done']))

    def tick_title(self, i):
        z = self.players[i]['region']
        if z == self.title_at[i] or z >= OUTDOORS:
            return
        self.title_at[i] = z
        key = REGION_IDS[z]
        if key in TITLES and key not in self.title_order:
            self.title_order.append(key)
            self.want_save = True
        if self.title_first(i, key):
            self.title_until[i] = self.now+ARRIVE_HOLD

    def title_view(self, i):
        """[episode number, show the card?], or None for a map without a story. A third entry, True, once the
        story there is over: then the plate no longer says the title, which tells how things were."""
        z = self.players[i]['region']
        key = REGION_IDS[z] if z < OUTDOORS else None
        if key not in TITLES:
            return None
        n = self.title_order.index(key)+1 if key in self.title_order else len(self.title_order)+1
        over = any(k in self.flags for k in TITLES[key]['done'])
        return [n, self.title_first(i, key), *[True]*over]

    def title_report(self, i, value):
        """Report from the client: ['hold', region id] while the card is up or about to be,
        ['seen', region id] when it is over.
        """
        if not isinstance(value, list) or len(value) != 2:
            return
        what, key = value
        if not isinstance(key, str) or key not in TITLES:
            return
        if (what == 'hold' and REGION_IDS[self.players[i]['region']] == key
            and self.title_first(i, key)):
            self.title_until[i] = self.now+CARD_HOLD
        elif what == 'seen' and Z(key) in (self.players[i]['region'], *self.visited[i]):
            self.title_until[i] = 0
            if key not in self.title_seen[i]:
                self.title_seen[i].add(key)
                self.want_save = True

    def stroll(self, i):
        """Walking stops the current activity, but a waiting opening dialogue is kept while the
        title card is up.
        """
        panel = self.panel[i] if self.now < self.title_until[i] else None
        self.stop(i)
        self.panel[i] = panel

    def title_state(self):
        return dict(order=self.title_order.copy(), seen=[sorted(s) for s in self.title_seen])

    def load_titles(self, value):
        self.init_titles()
        old = not isinstance(value, dict)
        value = {} if old else value
        reached = [REGION_IDS[z] for row in self.visited[:2] for z in row if type(z) is int
                   and 0 <= z < OUTDOORS]
        order = value.get('order')
        for key in order if isinstance(order, list) else reached:
            if isinstance(key, str) and key in TITLES and key not in self.title_order:
                self.title_order.append(key)
        seen = value.get('seen')
        for i, row in enumerate(seen[:2] if isinstance(seen, list) else []):
            self.title_seen[i] = ({k for k in row if isinstance(k, str) and k in TITLES}
                                  if isinstance(row, list) else set())
        for i, p in enumerate(self.players[:2]):
            z = p['region']
            if old:
                # Old saves without this field show no card for home or for the current map. Other
                # unfinished stories get theirs on the next visit.
                self.title_seen[i] |= {REGION_IDS[TOWN]} | ({REGION_IDS[z]} & TITLES.keys()
                                                            if z < OUTDOORS else set())
