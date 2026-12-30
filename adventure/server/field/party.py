"""The partners of each trainer: the book, the team of up to six, story partners and the journal."""
from battle.encounter import capped
from battle.formation import improve
from creatures.field_data import CATALOG, FORMS, partner_rarity
from creatures.growth import legend_level, level_cap
from field.release import Release
from i18n import listing, say
from stories.registry import SHARES, hooks
from world.places import SPOTS

# Keepsakes are kept per trainer, unique by id, and saved in data.keepsakes.
KEEPSAKE_LIMIT = 40
TEMPER = ['好奇', '谨慎', '悠闲', '活泼']


def traits(m):
    return {k: m[k] for k in ('size', 'nature', 'shiny') if k in m}


class Party(Release):
    """Mixed into Expedition."""

    def give_traits(self, m):
        m.update(size=self.eco.choice([.82, .94, 1, 1, 1, 1.12, 1.22]),
                 nature=self.eco.choice(TEMPER), shiny=self.eco.randrange(128) == 0)

    def record(self, i, line):
        """A memory for the album. It stays for ever and is told once; whatever happens again and again without
        a story (a wild one beaten or caught, a lost battle) is none."""
        if line not in self.log[i]:
            self.log[i].append(line)

    def memories(self, i):
        """All of them while a menu is open, else only the last: this goes out with every state."""
        return self.log[i] if self.in_menu(i) else self.log[i][-30:]

    def clean_log(self):
        """Older saves kept the last hundred lines, wild battles among them, which pushed the story out."""
        wild = {str(say('击败了{mon}', mon=name)) for name in FORMS.values()}
        self.log = [[line for line in dict.fromkeys(log) if str(line) not in wild] for log in self.log]

    def keep(self, i, key, title, text, **extra):
        """Write a keepsake page. The same id keeps its position and is overwritten. Return the
        page.
        """
        book = self.keepsakes[i]
        page = dict(id=key, title=title, text=text, at=round(self.now, 1), **extra)
        for n, old in enumerate(book):
            if old.get('id') == key:
                book[n] = page
                return page
        book.append(page)
        del book[:-KEEPSAKE_LIMIT]
        return page

    def keepsake(self, i, key):
        return next((p for p in self.keepsakes[i] if p.get('id') == key), None)

    def partner_name(self, i):
        return self.players[1-i].get('name') or ('同伴' if self.solo else '好友')

    def badge_count(self, i):
        """Badges held: every place with a badge that `seen` records as won."""
        return sum(1 for k, s in SPOTS.items() if s.get('badge') and self.seen[i].get(k) == '胜利')

    def level_cap(self, i):
        return level_cap(self.badge_count(i), bool(self.seen[i].get('champion')))

    def refresh_caps(self, i):
        """A new badge can raise the level cap, so recompute the experience each partner needs
        next.
        """
        cap = self.level_cap(i)
        self.books[i] = [capped(m, cap) for m in self.books[i]]

    def spot_level(self, i, s):
        """Level of a place. Legends follow the trainer's badge tier (growth.legend_level)."""
        if s.get('kind') == 'legend':
            return legend_level(s['id'], s['level'], self.badge_count(i))
        return s['level']

    def story_claimed(self, i, key):
        return 'caught:'+key in self.seen[i] or any(m.get('bond') == key for m in self.books[i])

    def shared_story_claimed(self, key):
        """Whether this partner of the story travels with the team."""
        if key in SHARES and SHARES[key] in self.flags:
            return True
        return any(self.story_claimed(i, key) for i in range(len(self.books)))

    def add_mon(self, i, m, source='gift', rare=False, card=True):
        """Add a partner to the book. source is throw, fish, befriend or gift. Everything except a
        throw, whose ball animation shows its own reward, also goes into `gains` so that the
        client opens the same reward dialog. card=False: the caller shows it later (show_gain).
        """
        m = capped(m, self.level_cap(i))
        self.books[i].append(m)
        n = len(self.books[i])-1
        if len(self.party[i]) < 6:
            self.party[i].append(n)
        joined = '{mon}加入队伍' if n in self.party[i] else '{mon}传送到电脑箱'
        shiny = '异色 · {mon}加入队伍' if n in self.party[i] else '异色 · {mon}传送到电脑箱'
        if source not in ('throw', 'fish') or m.get('shiny'):
            self.record(i, say(shiny if m.get('shiny') else joined, mon=FORMS[m['form']]))
        if card and source != 'throw' and hasattr(self, 'gains'):
            self.show_gain(i, n, source, rare)

    def show_gain(self, i, n, source, rare):
        """The card of partner n in this trainer's book."""
        self.gain_serial += 1
        book = self.books[i]
        m = book[n]
        # [serial, time, form, level, shiny, new species, sent to the box, book size then, source, rare,
        # rarity, number of this partner]
        self.gains[i] = [self.gain_serial, self.now, m['form'], m['level'], bool(m.get('shiny')),
                         sum(b['key'] == m['key'] for b in book) == 1, n not in self.party[i],
                         len(book), source, bool(rare),
                         partner_rarity(m['form'], 5 if rare else None), n]

    # How many partner indexes each operation takes: [op, n], or [op, a, b] for a swap or a
    # replacement.
    TEAM_ARGS = {'auto': 0, 'box': 1, 'up': 1, 'down': 1, 'in': 1, 'lead': 1, 'swap': 2,
                 'replace': 2}

    def away(self, i):
        """Partners of this trainer who are on an errand for a story: indexes in the book. They
        keep their place there, but nobody can call, sort or release them until they are back.
        """
        return set().union(*(gone(self, i) for gone in hooks('away')))

    def away_why(self, i, n):
        """What the partner on its errand is doing just now, in a sentence of its story, or ''."""
        return next((gone(self, i)[n] for gone in hooks('away') if n in gone(self, i)), '')

    def manage(self, i, v):
        """Arrange the team. v is [op, index..., (team as the client saw it)], or ['auto'] /
        ['auto', team].
        The optional last item is the order on screen when the player acted. If it no longer
        matches, the whole request is dropped, so a double tap, a resend or a stale panel takes
        effect only once.
        The team always keeps 1 to 6 distinct partners, and the one that follows the trainer
        (slot) is always the first.
        """
        if not isinstance(v, list) or not v:
            return
        # Release operations carry a list of indexes; see release.py.
        if v[0] in ('release', 'quote'):
            return self.release(i, v)
        team = self.party[i]
        book = self.books[i]
        op = v[0]
        size = self.TEAM_ARGS.get(op) if isinstance(op, str) else None
        if size is None or len(v) not in (size+1, size+2):
            return
        ids = v[1:size+1]
        if not all(type(n) is int and 0 <= n < len(book) for n in ids):
            return
        # A released partner is no longer in the book, so nothing may touch it.
        if any(book[n].get('released') for n in ids):
            return
        if len(v) == size+2 and v[-1] != team:
            return
        for n in self.away(i).intersection(ids):
            return self.notice(i, say('{mon}：{why}', mon=FORMS[book[n]['form']], why=self.away_why(i, n)))
        if op == 'auto':
            ordered = sorted(self.kept(i),
                             key=lambda n: (book[n]['level'], sum(CATALOG[book[n]['form']][3:6])),
                             reverse=True)
            team[:] = ordered[:6]
        else:
            n = ids[0]
            if op == 'box' and n in team and len(team) > 1:
                team.remove(n)
            elif op == 'up' and n in team and team.index(n):
                # Swap with the partner in front.
                j = team.index(n)
                team[j-1], team[j] = team[j], team[j-1]
            elif op == 'down' and n in team and team.index(n) < len(team)-1:
                j = team.index(n)
                team[j], team[j+1] = team[j+1], team[j]
            elif op == 'in' and n not in team:
                if len(team) >= 6:
                    return self.notice(i, '队伍已满，先选一只换下来。')
                team.append(n)
            elif op == 'lead' and n in team:
                team.remove(n)
                team.insert(0, n)
            elif op == 'swap' and n in team and ids[1] in team and n != ids[1]:
                a, b = team.index(n), team.index(ids[1])
                team[a], team[b] = team[b], team[a]
            elif op == 'replace' and n not in team and ids[1] in team:
                # Box partner n takes the exact position of ids[1], which goes to the box.
                team[team.index(ids[1])] = n
            else:
                return
        self.sync_lead(i)

    def sync_lead(self, i):
        """The first partner in the team is the one that walks along and opens a battle; both read
        `slot`. There is always one: an empty team would stop the whole room.
        """
        team = self.party[i]
        if not team:
            team[:] = self.kept(i)[:1] or [0]
        mon = self.books[i][team[0]]
        self.players[i].update(slot=team[0], lead=mon['form'], shiny=mon.get('shiny', False),
                               scale=mon.get('size', 1))

    def clean_party(self):
        """Repair the team after loading: drop duplicates and invalid indexes, fall back to the
        starter when it is empty, and point the follower at the first partner again.
        """
        for migrate in hooks('migrate'):
            migrate(self)
        self.clean_log()
        self.clean_release()
        for i in range(2):
            book, away = self.books[i], self.away(i)
            seen = []
            for n in self.party[i] if isinstance(self.party[i], list) else []:
                # A released partner cannot stay in the team. The starter cannot be released, so
                # the [0] fallback is always valid.
                if (type(n) is int and 0 <= n < len(book) and n not in seen
                    and not book[n].get('released') and n not in away):
                    seen.append(n)
            self.party[i] = seen[:6] or self.kept(i)[:1] or [0]
            if (self.players[i].get('slot') != self.party[i][0]
                or self.players[i].get('lead') != book[self.party[i][0]]['form']):
                self.sync_lead(i)

    def on_page(self, i):
        """Who has the page of trainer i open: a friend who reads along as well."""
        return (i, 1-i) if self.listen[1-i] == i else (i,)

    def could_suggest(self, i, key):
        """Whether "suggested team" would change anything for somebody who can press it."""
        return any(len(self.kept(seat)) > 1 and self.party[seat] != self.suggested(seat, key) for seat in self.on_page(i))

    def use_suggested(self, i, key):
        """The team of whoever pressed it, also in a talk that the friend began."""
        who = i if self.pressing is None else self.pressing
        team = self.suggested(who, key)
        if self.party[who] == team:
            return self.notice(who, '你的编队已经是推荐的样子了。')
        was = list(self.party[who])
        self.party[who][:] = team
        self.manage(who, ['lead', team[0]])
        def names(slots):
            return listing(listing([FORMS[self.books[who][n]['form']], 'Lv.%d' % self.books[who][n]['level']], ' ') for n in slots)
        came, left = [n for n in team if n not in was], [n for n in was if n not in team]
        lines = [say('已调整编队，首发{mon}。', mon=FORMS[self.players[who]['lead']])]
        if came:
            lines.append(say('换上：{names}。', names=names(came)))
        if left:
            lines.append(say('回电脑箱：{names}。', names=names(left)))
        self.notice(who, listing(lines, '\n'))

    def suggested(self, i, key):
        s = SPOTS[key]
        team = self.party[i]
        return improve(self.books[i], [s['form']]+s.get('bench', []), team, [n for n in self.kept(i) if n not in team])
