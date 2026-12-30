"""What a panel says and what its buttons do.

A story writes the panels of its own talks. The common panels here belong to challenges, clues,
elites and legends, and stories add to them through hooks (stories/episode.py). All of them are read
line by line as a talk, which a friend on the same map hears too (dialogue.py).
"""
from contextlib import contextmanager

from battle.formation import advice
from creatures.field_data import FORMS, ability
from field.dialogue import ALONE, PLAY, REST, WORD
from field.settle import SETTLE
from field.together import HELP
from i18n import listing, say
from stories import scenes
from stories.chapter4 import HOLDING, NO_CATCH
from stories.episode import COMMON
from stories.registry import COMMANDS, TALK_OWNERS, hooks, place_hook
from world.places import (CLUES, DETAIL, GYM_AGAIN, GYM_ASKED, GYM_DIALOGUE, GYM_STAFF, LEGENDS, SETTLED, SKILLS, SPOTS,
                          STEPS, VERBS)
from world.looks import LOOKS
from world.regions import OUTDOORS, REGION_IDS, ROOMS
from world.sky import RAIN


def sky_turned(old, new, snow=False):
    if snow and (new in RAIN) != (old in RAIN):  # where it snows instead (weather.js: skyName)
        return '下雪了，等雪停了再来吧。' if new in RAIN else '雪停了，下次下雪再来吧。'
    if new in RAIN and old not in RAIN:
        return '下雨了，等雨停了再来吧。' if new != '雷雨' else '打雷了，等雷走了再来吧。'
    if new == '雷雨':
        return '打雷了，等雷走了再来吧。'
    if old in RAIN:
        return '雨停了，下次下雨再来吧。'
    return '雾散了，下次起雾再来吧。' if old == '薄雾' else '起雾了，等雾散了再来吧。'


# Places that are about the battle itself. Everywhere else a story is told, and numbers and types
# would talk into it.
ADVISED = {'gym', 'elite', 'legend'}
GOES_ON = 600  # seconds for which a talk left to change the team is still remembered


class Panels:
    """Mixed into Expedition. A panel is (key, ticket); the ticket makes each button work once."""

    opened = (None, None)  # by seat: (ticket, clock and sky when that panel was first read)
    # By seat, the last talk: (ticket, place, region, team, when, whether only the team changed since it was left).
    page_team = (None, None)
    advised = (None, None)  # by seat: (ticket, whose partners the advice on that page is about)

    def actions(self, i):
        """The panel in front of this trainer: text and buttons.

        Many stories choose their words by the hour and the weather. The words must not change under
        somebody who is reading them, so a panel keeps the hour and the sky it was opened with.
        """
        ticket = self.panel[i][1]
        if not self.opened[i] or self.opened[i][0] != ticket:
            mine = (ticket, self.life.offset+self.now, self.sky)
            self.opened = (mine, self.opened[1]) if i == 0 else (self.opened[0], mine)
        with self.as_of(*self.opened[i][1:]):
            self.long_page = False
            point = self.panel_now(i)
        if on := self.goes_on(i):
            point = dict(point, on=on)
        # The client reports the last page of a long talk (heard_out in dialogue.py).
        return dict(point, long=True) if self.long_page else point

    def goes_on(self, i):
        """Whether this is the talk from before, left only to change the team: the page then goes on where
        it was read (web/field/dialogue.js) instead of telling everything again. 'end' after it was settled
        who chooses (settle.py): both had read it to the choice."""
        key, ticket = self.panel[i]
        was = self.page_team[i]
        if not was or was[0] != ticket:
            # Of both: who read it together goes on together, whoever of them changed something.
            team = tuple((p['slot'], *party) for p, party in zip(self.players, self.party))
            z = self.players[i]['region']
            on = bool(was and was[1:3] == (key, z) and was[3] != team and self.now-was[4] < GOES_ON)
            self.keep_talk(i, (ticket, key, z, team, self.now, 'end' if self.chief(key) is not None else on))
        return self.page_team[i][5]

    def keep_talk(self, i, talk):
        """Remember the talk this trainer reads; None once it has led to a battle."""
        self.page_team = (talk, self.page_team[1]) if i == 0 else (self.page_team[0], talk)

    @contextmanager
    def as_of(self, clock, sky):
        """The world with this time on its clock and this sky."""
        now = self.life.offset, self.sky
        self.life.offset, self.sky = clock-self.now, sky
        try:
            yield
        finally:
            self.life.offset, self.sky = now

    def too_late(self, i, cmd):
        """Why a button that was still on the screen can no longer be used, or ''. The words stand
        still while somebody reads; the rain and the hour do not."""
        key, ticket = self.panel[i]
        if not self.opened[i] or self.opened[i][0] != ticket:
            return ''  # nobody has read it yet
        _, then, sky = self.opened[i]
        with self.as_of(then, sky):
            placed = key in SPOTS and bool(self.nearest(i, key))
        def offered(clock, weather):
            with self.as_of(clock, weather):
                return (any(a == cmd for a, b in self.panel_now(i)['buttons'])
                        and (not placed or bool(self.nearest(i, key))))
        clock, new = self.life.offset+self.now, self.sky
        if offered(clock, new):
            return ''
        if sky != new and not offered(then, new):
            return sky_turned(sky, new, self.snows(i))
        night = self.life.night(self.now)
        return ('时间过了，下次早一点来吧。' if self.life.night(then-self.life.offset) == night else
                '天黑了，等天亮了再来吧。' if night else '天亮了，等天黑了再来吧。')

    def snows(self, i):
        z = self.players[i]['region']
        z = z if z < OUTDOORS else ROOMS[z-OUTDOORS][0]
        return LOOKS[REGION_IDS[z]].get('particles') == 'snow'

    def panel_now(self, i):
        key, ticket = self.panel[i]
        if key == WORD:
            return self.word_panel(i, ticket)
        if key == PLAY:
            return self.asking_panel(ticket)
        if key == REST:
            return self.rest_panel(ticket)
        if key == SETTLE:
            return self.settle_panel(i, ticket)
        if key == HELP:
            return self.help_panel(i, ticket)
        if key in self.busy_sites and not self.fights[i]:
            return self.watching_panel(i, key, ticket)
        owner = TALK_OWNERS.get(key)
        point = owner.panel(self, i, key, ticket) if owner else None
        if point is None:
            point = self.common_panel(i, key, ticket)
        return point if 'dialogue' in point else self.story_panel(point)

    def watching_panel(self, i, key, ticket):
        """While the friend fights here, nothing of the talk goes on."""
        s = SPOTS.get(key) or GYM_STAFF[key]
        return self.story_panel(dict(
            ticket=ticket, id=key, title=s['name'], buttons=[], form='', level=0,
            text=say('{name}正在这里对战，等这一场打完再来吧。', name=self.partner_name(i))))

    def common_panel(self, i, key, ticket):
        s = SPOTS[key]
        kind = s['kind']
        stage = self.trail_stage(i, key) if kind == 'elite' else 4
        if s.get('after') and self.seen[i].get(s['after']) != '胜利':
            # A rematch needs an earlier win at the original gym.
            return dict(ticket=ticket, id=key, title=s['name'],
                        text=say('先赢下{name}，再来复赛吧。', name=SPOTS[s['after']]['name']), buttons=[],
                        form=s['form'],
                        level=s['level'])
        for gate in hooks('gate'):
            closed = gate(self, i, key, ticket)
            if closed:
                return closed
        if self.gym_staff_remaining(i, key):
            return dict(ticket=ticket, id=key, title=s['name'], text=self.gym_staff_notice(i, key),
                        buttons=[], form=s['form'], level=s['level'])
        if not self.nearest(i, key):
            text, buttons = '动静消失了。', []
        elif stage < 4:
            return self.trail_panel(i, key, ticket, stage)
        elif kind == 'clue':
            text, buttons = self.clue_panel(i, key)
        else:
            text, buttons = self.challenge_panel(i, key)
        point = dict(ticket=ticket, id=key, title=s['name'], text=text, buttons=buttons,
                     form=s['form'], level=self.spot_level(i, s))
        dress = place_hook(key, 'dress')
        if dress:
            point = dress(self, i, point)
        # The advice about the lead partner changes with the team; it is no news to a friend who
        # heard the rest (tick_dialogue).
        point['news'] = point['text']
        if s['form'] and kind in ADVISED:
            point['text'] += '\n'+self.battle_advice(i, s, buttons)
        return point

    def battle_advice(self, i, s, buttons):
        """The opponent, and how the partner in front stands against it. With the friend beside: of both,
        in the same order for both, for they may be reading it together."""
        ticket = self.panel[i] and self.panel[i][1]
        # It stays so while somebody reads: a page more would take the choice out of their hands.
        seats = next((seats for t, seats in filter(None, (self.advised[i], self.advised[1-i])) if t == ticket), None)
        if ticket is None or seats is None:
            seats = sorted(self.witnesses(i))
        mine = ticket, seats
        self.advised = (mine, self.advised[1]) if i == 0 else (self.advised[0], mine)
        first, *rest = dict.fromkeys(self.players[n]['lead'] for n in seats)
        text = say('对手是 Lv.{level} 的{foe}。{advice}', foe=FORMS[s['form']], level=self.spot_level(i, s),
                   advice=advice(first, s['form']))
        for lead in rest:
            text += '\n'+advice(lead, s['form'])
        if s['kind'] == 'gym' and any(cmd in ('fight', 'coop') for cmd, _ in buttons):
            text += '\n馆主战开打以后就不能撤退了。落败会扣除一半金币。'
        return text

    def clue_panel(self, i, key):
        if key in SKILLS:
            if key in self.flags:
                return SETTLED.get(key) or ('路已经通了。' if key != 'reed' else '只剩几根芦苇。'), []
            tag, own = SKILLS[key], ability(self.players[i]['lead'])
            if tag == own:
                return listing([*([CLUES[key]] if key in CLUES else []),
                                say('{mon}擅长「{tag}」，正好能帮上忙。', mon=FORMS[self.players[i]['lead']], tag=tag)], '\n'), [['help', tag]]
            other = next((self.books[i][n] for n in self.party[i] if ability(self.books[i][n]['form']) == tag), None)
            theirs = None if self.solo else next(
                (self.books[1-i][n] for n in self.party[1-i] if ability(self.books[1-i][n]['form']) == tag), None)
            need = (say('这儿得擅长「{tag}」的伙伴来。让{mon}走在最前面，再来试试。', tag=tag, mon=FORMS[other['form']]) if other else
                    say('这儿得擅长「{tag}」的伙伴来。{name}队里的{mon}就擅长，让它走在最前面来试试。', tag=tag,
                        name=self.partner_name(i), mon=FORMS[theirs['form']]) if theirs else
                    say('这儿得擅长「{tag}」的伙伴来。队伍里还没有，先记着，以后再来。', tag=tag))
            return listing([CLUES[key], need], '\n') if key in CLUES else need, []
        if key in self.flags and key in SETTLED:
            # Used up but still in sight, such as the nest while its swarm is out.
            return SETTLED[key], []
        text = DETAIL.get(key, SPOTS[key].get('hint', CLUES.get(key, '')))
        return text, [['help', VERBS.get(key, '仔细查看')]]

    def challenge_panel(self, i, key):
        """Text and buttons of a boss, gym or legend, and of travellers who only talk."""
        s = SPOTS[key]
        kind = s['kind']
        text = (LEGENDS[key][1] if kind == 'legend'
                else DETAIL.get(key, s.get('hint', CLUES.get(key, ''))))
        buttons = []
        if key in STEPS:
            found = sum(n in self.flags for n in STEPS[key])
            clues = place_hook(key, 'clues')
            if key in self.flags:
                text = self.flags[key]
            elif clues:
                text = clues(self, i, key, text, buttons, found)
            elif found:
                text += say('\n已找到 {found} / {count}', found=found, count=len(STEPS[key]))
        if s['form']:
            fights = self.battle_buttons(i, s)
            buttons += fights
            if key in GYM_DIALOGUE and fights:
                # The leader told about themselves before the first try; after a loss, or once the friend was asked, a
                # word is enough.
                again = (GYM_AGAIN.get(key) if self.tries.get(key) else
                         GYM_ASKED.get(key) if self.refused and self.refused[0] == key else None)
                text = self.tide_lines((again,) if again else GYM_DIALOGUE[key])
        won, claimed = self.seen[i].get(key) == '胜利', self.shared_story_claimed(key)
        if kind in ('legend', 'boss') and claimed:
            text += '\n已经加入了队伍。'
        if (kind in ('legend', 'boss') and won and not claimed and key not in self.busy_sites
            and not s.get('no_catch') and not self.ch4_holding(i)):
            buttons.append(['befriend', '邀请同行 · 1 球'])
        return text, buttons

    def battle_buttons(self, i, s):
        key, buttons = s['id'], []
        alone = self.solo or self.offline[1-i]
        beside = self.side_by_side(i, key) or self.takes_along(i, key)
        if s.get('duo'):
            # The twin gym has no solo option: the AI companion fills the second seat when the
            # friend is away.
            buttons.append(['coop', '和 AI 同伴一起挑战' if alone else '和好友一起上' if beside
                            else '邀请好友一起挑战'])
        else:
            # Together comes first when there is a friend. No invitation while the friend has not
            # finished trail A for Thundrel.
            ways = [['coop', '邀请同伴' if alone else '和好友一起上' if beside else '邀请好友']]
            if self.ch5_partner_blocked(i, key):
                ways = []
            if not s.get('coop_only'):
                ways.insert(0 if self.solo else len(ways), ['fight', '独自挑战'])
            buttons += ways
        if s.get('feed') and key not in self.flags and self.team_has(i, 'bread') >= 1:
            buttons.append(['feed', s['feed']])
        # Last, for it is not always there: the other answers keep their keys (web/choices.js).
        if self.could_suggest(i, key):
            buttons.append(['recommend', '推荐编队'])
        return buttons

    def resolve(self, i, value):
        """A button was pressed: value is [ticket, command]."""
        if not self.panel[i] or not isinstance(value, list) or len(value) != 2:
            return
        key, ticket = self.panel[i]
        if value[0] != ticket or not any(a == value[1] for a, b in self.actions(i)['buttons']):
            return
        cmd = value[1]
        if key in ALONE and not self.agreed and cmd in (self.joint(i) or ()):
            return  # for both to hold (dialogue.py)
        if cmd == 'coop' and (hush := scenes.cuts(self, i)):
            return self.notice(i, hush)  # the page stays open for when the friend is free
        why = self.too_late(i, cmd)
        self.panel[i] = None
        if why:
            # A friend who heard the talk may be the one who pressed.
            for seat in (0, 1) if self.agreed or self.listen[1-i] == i else (i,):
                self.notice(seat, why)
            return
        owner = TALK_OWNERS.get(key)
        if owner and not owner.beside and owner.resolve(self, i, key, cmd) is not COMMON:
            return
        s = self.beside(i, key)
        if not s:
            return
        if owner and owner.beside:
            return owner.resolve(self, i, key, cmd)
        if cmd in COMMANDS:
            return COMMANDS[cmd](self, i, key)
        if cmd == 'wait':
            return self.trail_wait(i, key)
        if cmd in ('fight', 'coop'):
            return self.story_fight(i, key, cmd == 'coop')
        if cmd == 'recommend':
            self.use_suggested(i, key)
            return self.inspect(i, key)
        if cmd == 'befriend':
            return self.befriend(i, key, s)
        if key in self.flags or key in self.busy_sites:
            return
        solve = place_hook(key, 'solve')
        if not solve or not solve(self, i, key, cmd):
            self.settle_clue(i, key, SETTLED.get(key, say('{name} · 已调查', name=s['name'])))

    def settle_clue(self, i, key, note):
        self.flags[key] = note
        self.record(i, note)
        self.announce(note)

    def befriend(self, i, key, s):
        """A beaten boss or legend is asked to come along with the team. The ball is spent once, by
        the trainer who asks: whoever pressed it, or the one who began the talk when they have none.
        """
        asks = i if self.pressing is None else self.pressing
        if self.life.bags[asks]['balls']:
            i = asks
        if self.shared_story_claimed(key):
            return
        # The ball-free gym and the starter's own battle cannot be answered with a befriend
        # offer; on a held day the balls are not at hand.
        if s.get('no_catch'):
            return self.notice(asks, NO_CATCH)
        if self.ch4_holding(i):
            return self.notice(asks, HOLDING)
        bag = self.life.bags[i]
        if not bag['balls']:
            return self.notice(asks, '还差一个精灵球。')
        bag['balls'] -= 1
        self.join_team(i, key, 'befriend')
        for seat in self.team(i):
            line = say('{mon}愿意同行了。', mon=FORMS[s['form']])
            if i != asks:  # not the one who asked: both read whose ball it was
                line = listing([line, '用的是你的精灵球。' if seat == i else
                                say('用的是{name}的精灵球。', name=self.partner_name(seat))], '\n')
            self.notice(seat, line)
