"""Battles against places, students and each other: invitations, the battle itself, its result."""
from math import dist

from battle.encounter import member
from battle.readiness import BATTLE_SIZE, GOALS, lack
from battle.trainers import player_names, rival_name
from battle.trials import POWER, Trial, active_slots
from creatures.field_data import FORMS, ROOT
from field.awake import dozes
from field.dialogue import PRESS
from field.rewards import NO_XP, STARTER_ONLY_RULE, share_rule
from i18n import listing, say
from stories.chapter5 import PARTNER_WAIT
from stories.fog import FAR
from stories import scenes
from stories.registry import FOES, hooks
from world.places import AFTER, GYM_STAFF, HELP, SPOTS
from world.regions import center

# Each loss against a story boss or gym leader lowers its own health a little, so repeated
# attempts get through. A win resets the count, which is not saved. A story can set its own rule
# (Episode.foes).
EASE, EASE_FLOOR = .88, .55

DUEL = dict(id='duel', kind='duel', name='劲敌对战')
DUELS = {'duel': DUEL}
DUEL_COOLDOWN = 30
OPEN = 35  # seconds an invitation stays open
MOMENT = 1.5  # seconds in which a press on a page the friend has just closed still counts
AGAIN = 15  # at least this many are left when it shows again after a scene
REFUSED = 30  # after a no, or no answer, one can go alone for so long although the friend stands there
STEPPED = 8  # pixels the one who asked may have moved meanwhile
HIDDEN = 120  # seconds that scenes can add to it in all


def plain_duel(invite):
    # A casual rival duel in the field, not one of the story duels at the root bridge or the iron
    # bridge.
    return invite['id'] == 'duel' and not invite.get('rival2') and not invite.get('rival3')


class Challenges:
    """Mixed into Expedition."""

    def eases(self, site):
        return (site.get('kind') in ('boss', 'gym', 'gym_staff') and not site.get('stand')
                and site.get('id') not in FOES)

    def eased(self, site):
        n = self.tries.get(site.get('id'), 0)
        if not n or not self.eases(site):
            return site
        return dict(
            site, power=round(site.get('power', POWER[site['kind']])*max(EASE_FLOOR, EASE**n), 3))

    def helped(self, key):
        """Whether the clues of this challenge were settled, which makes its arena calmer."""
        return key in self.flags or any(n in self.flags for n in HELP.get(key, ()))

    def side_by_side(self, i, key):
        """Whether the friend is on the same map with free hands, so that they can be asked to come along.
        Having the same talk open counts as free. Not for a while after they said no, or nothing: then one can go
        alone. Nor when they put the controller down: nobody would answer.
        """
        if self.refused and self.refused[0] == key and self.now < self.refused[1] or dozes(self, 1-i):
            return False
        return self.at_hand(i, key)

    def at_hand(self, i, key):
        """Whether the friend is here with free hands, whatever they answered before."""
        j = 1-i
        if (self.solo or self.offline[j] or self.invite or any(self.fights) or any(self.results)
            or self.players[j]['region'] != self.players[i]['region']
            or self.players[j].get('ride') or scenes.cuts(self, i)):
            return False
        panel = self.panel[j]
        if panel and panel[0] != key:
            return False
        self.panel[j] = None
        free = not self.busy(j, include_walk=False)
        self.panel[j] = panel
        return free

    def story_fight(self, i, key, team=True):
        """A battle a story leads into. The friend is asked, also when they stand right there: what both do, both
        decide. Whoever is nearby runs over then. In solo play the companion helps.
        """
        beside = team and self.side_by_side(i, key)
        if team and self.both_chose(i):
            self.request(i, key, team)
            if self.fights[1-i]:
                self.come_over(i)
            return
        if team and self.takes_along(i, key):
            self.request(i, key, team, ask=False)
            if self.fights[1-i]:
                self.come_over(i)
            return
        self.request(i, key, team)
        if beside and self.invite and self.invite['before'] == i:
            self.invite['over'] = True

    def both_chose(self, i):
        """Whether the two have just held the same answer (dialogue.agree): nobody is asked again. One whose friend
        sleeps answered alone."""
        j = 1-i
        return self.agreed and not self.offline[j] and not dozes(self, j) and not self.results[j]

    def takes_along(self, i, key):
        """Whether a battle that only two can fight begins without asking: the friend, wherever they are, has put the
        controller down, nobody would answer, and there is no way to go alone. As for a lost connection (request)."""
        j, site = 1-i, SPOTS.get(key, {})
        return bool((site.get('duo') or site.get('coop_only')) and not self.offline[j] and dozes(self, j)
                    and not self.fights[j]
                    and not self.held(j) and not self.players[j].get('battling') and not self.town_busy(j)
                    and not scenes.cuts(self, i))

    def come_over(self, i):
        """The friend runs over, so that both stand at the place when the battle is over."""
        here, friend = self.players[i], self.players[1-i]
        if (friend['region'] == here['region'] and not friend.get('ride')
                and dist(here['pos'], friend['pos']) > 72):
            spot = self.companion_landing(here['pos'], here['region'], 1-i, back=friend['pos'])
            friend['pos'] = self.with_a_way_back(1-i, spot, here['region'])

    def fight_buttons(self, i):
        """The two ways into a story battle, in the order of every battle (ways_in)."""
        return self.ways_in([['coop', '和同伴一起上' if self.solo or self.offline[1-i] else '和好友一起上'],
                             ['fight', '自己上']])

    def ways_in(self, ways):
        """Together comes first with a friend at hand, last for one player alone, everywhere: the same key means the same."""
        return ways[::-1] if self.solo else ways

    def one_way(self, i, point):
        """With a friend at hand a story battle shows only the shared way: nobody is left outside,
        waiting for it to end.
        """
        cmds = [cmd for cmd, _ in point['buttons']]
        host = i if self.listen[i] is None else self.listen[i]
        if host != i and 'fight' in cmds:
            # Nobody sends the friend alone into a battle.
            return dict(point, buttons=[row for row in point['buttons'] if row[0] != 'fight'])
        if 'fight' in cmds and 'coop' in cmds and scenes.cuts(self, host) and not self.joint(i):
            # The friend is in a scene of their own: only the way that goes now.
            return dict(point, buttons=[row for row in point['buttons'] if row[0] != 'coop'])
        if ('fight' not in cmds or 'coop' not in cmds or not self.panel[host]
            or not self.side_by_side(host, self.panel[host][0])
            or SPOTS.get(self.panel[host][0], {}).get('code')
            and not self.solo and not self.ch4_code_ok(1-host)):
            return point
        return dict(point, buttons=[row for row in point['buttons'] if row[0] != 'fight'])

    def keep_places(self, i, point):
        """The answers to a battle keep their places while the page is open. The friend comes near or goes, and a
        press meant for one answer would hit the next: one that does not go now stays where it was, with why, and a
        new one comes after the others. Both trainers see the same rows."""
        rows, cmds, ticket = point['buttons'], [cmd for cmd, _ in point['buttons']], point['ticket']
        kept = self.answer_rows.get(ticket)
        if kept is None and not {'fight', 'coop'} & set(cmds):
            return point
        if kept is None:
            for old in sorted(self.answer_rows)[:-3]:
                del self.answer_rows[old]
            kept = self.answer_rows[ticket] = []
        if not {'fight', 'coop'} & set(cmds):
            return point  # settled, or another question
        labels = dict(map(tuple, rows))
        kept[:] = [[cmd, labels.pop(cmd, label)] for cmd, label in kept]
        kept += [[cmd, label] for cmd, label in rows if cmd in labels]
        shut = {cmd: self.why_shut(i, cmd) for cmd, _ in kept if cmd not in cmds}
        return dict(point, buttons=[list(row) for row in kept], shut=shut) if shut else dict(point, buttons=[list(row) for row in kept])

    def after_loss(self, i, site):
        """One line on where to go on after a lost battle of the story. The leaders of gyms say it themselves.
        Where the journal has a goal for it (readiness.GOALS), the level and whether the team is ready come from there."""
        if site['kind'] not in ('boss', 'gym_staff', 'legend') or site.get('stand') or site.get('starter_only'):
            return None
        team = [self.books[i][n] for n in active_slots(self, i)]
        # Those at home; one that is away on an errand cannot come along.
        home = len(self.books[i])-len({*active_slots(self, i), *self.away(i)})
        if len(team) < BATTLE_SIZE <= len(team)+home:
            return '能带三只上场呢。电脑箱里还有伙伴，在「队伍」里带上它们，一起来。'
        if len(team) < BATTLE_SIZE:
            return say('能带三只上场呢。去草丛里再抓 {n} 只，一起来。', n=BATTLE_SIZE-len(team)-home)
        if site['id'] in GOALS:
            short = lack(self, i, site['id'], team)
            if short and short.what == 'swap':
                return say('换{who}上场，再来一次！', who=listing([FORMS[mon['form']] for mon in short.who]))
            if short:
                return say('先去草丛里练一练，三只都到 {level} 级再来。', level=short.level)
            return '三只都练得够了。歇一口气，再来一次！'
        if min(mon['level'] for mon in team) < site['level']:
            return say('先去草丛里练一练，三只都到 {level} 级再来。', level=site['level'])
        return say('换几只不怕它的伙伴，再来试试。')

    def why_shut(self, i, cmd):
        name = self.partner_name(i)
        if cmd == 'fight':
            return say('{name}就在旁边', name=name)
        return say('{name}走不开', name=name) if cmd == 'coop' else say('现在不行')

    def request(self, i, key, team=True, rival2=False, rival3=False, ask=True):
        # rival2 and rival3 mark the story duels started at the root bridge and the iron bridge.
        # The mark travels with the invitation into the Trial; only a marked duel counts as a
        # story duel.
        duel = key in DUELS
        rival2 = rival2 and key == 'duel'
        rival3 = rival3 and key == 'duel'
        if SPOTS.get(key, {}).get('duo'):
            team = True
        if self.fights[i] or self.results[i] or key in self.busy_sites:
            return
        if self.mate_fights(i):
            return self.think_of_friend(i)
        # The friend is in the middle of a scene that a battle would end.
        if (team or duel) and (hush := scenes.cuts(self, i)):
            return self.notice(i, hush)
        # Nobody can invite a partner while the pair is separated in the misty woods.
        if (team or duel) and self.fog_apart():
            return self.notice(i, FAR)
        if self.gym_staff_remaining(i, key):
            return self.notice(i, self.gym_staff_notice(i, key))
        j = 1-i
        if duel and self.ch3_rival_away():
            return self.notice(i, say('{name}去峡谷练习了，过一阵才回来。', name=self.partner_name(i)))
        # Mist Harbour's gym asks for its rules first, and the starter's battle needs the trainer
        # who handed over the balls and found every mark.
        if not duel and not self.ch4_request_ok(i, key):
            return
        # For a shared challenge the friend must have accepted the harbour rules too; the AI
        # companion is exempt.
        if not duel and team and not self.ch4_team_ok(i, key, j):
            return
        if team and self.fights[j]:
            return self.notice(i, '同伴还没结束对战。')
        # Thundrel is checked per trainer: a friend who has not finished trail A cannot be
        # invited. When offline, begin_trial makes it a solo battle.
        if team and not self.offline[j] and self.ch5_partner_blocked(i, key):
            return self.notice(i, PARTNER_WAIT)
        if not ask:
            if not self.wake(j):
                return
            self.invite = None
        settled = self.both_chose(i)
        if settled and team:
            self.invite = None
        if not team or self.solo or self.offline[j] or not ask or settled:
            if duel and self.offline[j] and not self.solo:
                return self.notice(i, '等好友回来再约战吧。')
            return self.begin_trial(i, key, team, rival2, rival3)
        v = self.invite
        # Whoever reads along can press it too: then they ask, and i, who began the talk, is the one to say yes.
        who = i if self.pressing is None else self.pressing
        j = 1-who
        if v and v['until'] > self.now:
            # Both want the same battle, so nobody has to wait for an answer.
            if v['host'] != who and v['id'] == key:
                return self.reply(who, [v['ticket'], True])
            return self.notice(who, '还有邀请在等待回应。')
        self.ticket += 1
        site = SPOTS.get(key) or GYM_STAFF.get(key) or {}
        # The pages on which the friend may be pressing the same at this moment (yes_at_once).
        pages = {p[1] for p in (*self.panel, *self.mirror) if p and p[0] == key}
        self.asked_on = self.ticket, pages, self.now
        self.invite = dict(host=who, before=i, id=key, ticket=self.ticket, until=self.now+OPEN, rival2=rival2,
                           rival3=rival3, name=DUELS[key]['name'] if duel
                           else say('共同挑战 · {name}', name=site.get('foe') or site['name']))
        held = self.pressing_on[j]
        if held and held[0] in pages and held[1] == 'coop' and self.now-held[2] < PRESS:
            # The friend is holding down the same answer: that is a yes, and their page need not ask them again.
            self.pressing_on[j] = None
            return self.reply(j, [self.ticket, True])
        self.notice(who, '邀请已送到。')
        # An open dialogue hides the invitation bar. Close it when the friend is talking to the
        # same person; otherwise send a notice.
        if self.panel[j]:
            if self.panel[j][0] == key:
                self.panel[j] = None
                self.changes[j] += 1
            else:
                self.notice(j, say('同伴邀请你：{name}。说完话就能回应。', name=self.invite['name']))
        elif self.town_play[j]:
            # A town game covers the invitation bar, so say it in a notice. The client swaps in
            # the button name of that player's device.
            self.notice(j, say('同伴邀请你：{name}。按「接受」上标的键答应。', name=self.invite['name']),
                        cue='invitation')

    def reads_on(self, i):
        """Whether something else fills the page of this trainer: they answer an invitation afterwards."""
        return bool(self.results[i] or self.panel[i] or self.life.talk[i])

    def asked_meanwhile(self, i):
        """What the page of a battle's result says while the friend asks this trainer to come along."""
        v = self.invite
        return v and v['host'] != i and say('{name}邀请你：{what}。看完战果就能回应。', name=self.partner_name(i), what=v['name'])

    def in_scene(self, i):
        """Whether this trainer sees no invitation now: a scene is going on around them. A bell just
        rung is none; it can be answered meanwhile."""
        return bool(self.held(i) or scenes.scene_of(self, i, but='map_play')[1])

    def tick_invite(self):
        """An invitation lapses after a while. Its clock stands still while a scene, a talk or a result hides it from
        the friend, but for HIDDEN seconds of its whole life at most, since nothing else begins
        while one is open.
        """
        v = self.invite
        if not v:
            return
        step, v['at'] = self.now-v.get('at', self.now), self.now
        name = self.players[1-v['host']].get('name')
        if self.in_scene(1-v['host']) or self.reads_on(1-v['host']):
            until = max(v['until']+step, self.now+AGAIN)
            v['more'] = v.get('more', 0)+until-v['until']
            v['until'] = until
            if v['more'] < HIDDEN:
                return
            text = say('{name}那边还没忙完，过一会儿再邀请吧。', name=name) if name else '好友那边还没忙完，过一会儿再邀请吧。'
        else:
            if v['until'] > self.now:
                return
            text = say('{name}没有回应，过一会儿再邀请吧。', name=name) if name else '好友没有回应，过一会儿再邀请吧。'
            if plain_duel(v):
                self.duel_cool = self.now+DUEL_COOLDOWN
        self.invite = None
        self.refused = v['id'], self.now+REFUSED
        self.notice(v['host'], text)

    def yes_at_once(self, i, value):
        """Both pressed "together" in the same moment: the first press asked and closed the page, and the second is the
        answer. True when done."""
        v = self.invite
        if (not v or v['host'] == i or self.panel[i] or not isinstance(value, list) or len(value) != 2 or value[1] != 'coop'
                or type(value[0]) is not int):
            return False
        ticket, pages, at = self.asked_on
        if ticket != v['ticket'] or value[0] not in pages or self.now-at > MOMENT:
            return False
        self.reply(i, [v['ticket'], True])
        return True

    def reply(self, i, value):
        v = self.invite
        if (not v or not isinstance(value, list) or len(value) != 2 or v['ticket'] != value[0]
                or type(value[1]) != bool or v['until'] <= self.now):
            return
        if value[1] and v['host'] == i:
            return
        if value[1] and (any(self.fights) or any(self.results) or v['id'] in self.busy_sites):
            return self.notice(i, '现在还去不了，等这边忙完再接受吧。')
        self.invite = None
        if not value[1]:  # also when the one who asked takes it back: they need not wait for an answer
            self.refused = v['id'], self.now+REFUSED
        if not value[1]:
            if plain_duel(v):
                self.duel_cool = self.now+DUEL_COOLDOWN
            if v['host'] != i:
                self.notice(i, '你婉拒了邀请。')
                name = self.partner_name(v['host'])
                site = SPOTS.get(v['id'], {})
                alone = v['id'] not in DUELS and not (site.get('duo') or site.get('coop_only'))
                return self.notice(v['host'], say('{name}这次不来，你可以自己上。', name=name) if alone
                                   else say('{name}这次不来。', name=name))
            return self.announce('邀请已取消。')
        at = v.get('before', v['host'])  # who stands before the opponent and began the talk
        if self.gym_staff_remaining(at, v['id']):
            return self.notice(v['host'], self.gym_staff_notice(at, v['id']))
        # Check again on acceptance: the host's held day may be over, or the friend may not have
        # accepted the harbour rules.
        if v['id'] not in DUELS and not self.ch4_team_ok(at, v['id'], 1-at):
            return self.announce('这次共同挑战已经开不了了。')
        # Check per trainer again: conditions may have changed since the invitation, or it came
        # from an older version.
        if self.ch5_partner_blocked(at, v['id']):
            return self.announce(PARTNER_WAIT)
        if v['id'] not in DUELS:
            # As far as one can ask from: a large opponent is spoken to from three cells away.
            s = GYM_STAFF.get(v['id']) or self.nearest(at, v['id'])
            if (not s or s.get('z', self.players[at]['region']) != self.players[at]['region']
                    or not self.stands_at(at, dict(s, reach=max(46, s.get('reach', 46))), -STEPPED)):
                return self.announce('发起人离开了挑战地点。')
        self.begin_trial(at, v['id'], True, v.get('rival2', False), v.get('rival3', False))
        if v.get('over') and all(self.fights):
            self.come_over(at)

    def begin_trial(self, i, key, team, rival2=False, rival3=False):
        if SPOTS.get(key, {}).get('kind') == 'elite' and self.elite_captured_this_week(key):
            return
        if any(refuse(self, i, key) for refuse in hooks('refuses')):
            return
        site = DUELS.get(key) or GYM_STAFF.get(key) or SPOTS[key]
        # Last safeguard: if the second seat has not finished trail A, only the host counts, so
        # the other gets no win, coins, experience or bond.
        if team and self.ch5_partner_blocked(i, key):
            team = False
        if site.get('kind') == 'legend':
            # A legend's level follows the host's badges.
            site = dict(site, level=self.spot_level(i, site))
        site = self.eased(site)
        if key in FOES:
            site = FOES[key](self, site)
        # The starter-only battle has its own rules (Trial.member) and leaves the friend's book
        # alone.
        if team and not site.get('starter_only'):
            self.mate_keeps_pace()
        trial = Trial(self, i, site, team)
        # Seats played by a trainer: the AI companion, or the one standing in for an absent
        # friend, catches nothing.
        trial.humans = [n for n in trial.seats if not (self.solo and n == 1 or self.offline[n])]
        trial.rival2 = bool(rival2)
        trial.rival3 = bool(rival3)
        # In the third solo rival duel she brings the team she trained in the canyon
        # (chapter5.RIVAL_TEAM).
        if trial.rival3 and self.solo:
            self.ch5_rival_team(trial)
        if self.invite and not team and not self.solo:
            self.notice(1-i, say('{name}自己先上了。', name=self.partner_name(1-i)))
        self.invite = None
        self.busy_sites.add(key)
        for n in trial.seats:
            self.notices[n] = None
        for n in trial.seats:
            self.stop(n)
            self.fights[n] = trial
            self.keep_talk(n, None)
            self.players[n]['battling'] = True
            self.changes[n] += 1
            self.staff_approach[n] = None
        for n in self.team(i)[1:]:
            # A friend who stays outside does not go on with the old talk.
            if n not in trial.seats and self.panel[n] and self.panel[n][0] == key:
                self.panel[n] = None
                self.changes[n] += 1
                self.notice(n, say('{name}开始对战了。', name=self.partner_name(n)))
        self.set_presence(self.offline)

    def set_presence(self, offline):
        for i, (was, gone) in enumerate(zip(self.offline, offline)):
            if was and not gone:
                self.pressed_at[i] = self.now  # just back
                if not self.walk_to[i] and not self.turn[i]:
                    self.paths[i].clear()  # the way they followed the friend ends in the friend
                self.came_back(i)
        self.offline = offline[:]
        self.menus = [None if gone else at for at, gone in zip(self.menus, offline)]
        self.stick = [None if gone else way for way, gone in zip(self.stick, offline)]
        if any(offline):
            self.invite = None  # nobody there to ask, or to fight
        for i, f in enumerate(self.fights):
            if (not f or getattr(f, 'duel', False)
                or (not isinstance(f, Trial) and len(f.seats) < 2)):
                continue
            side = f.seats.index(i)
            was = f.game.assist[side]
            ai = offline[i] or self.solo and i == 1
            if ai or was:
                for k in ('mounted', 'loaded'):
                    f.game.meta[k][side] = ai
            f.game.assist[side] = ai

    def elite_gone(self, key):
        """This week's elite was beaten: its trail and the talks about it are over."""
        self.flags['elite-week:'+key] = self.elite_week()
        self.want_save = True
        for seat in range(len(self.players)):
            self.seen[seat]['trail:'+key] = 0
            if self.panel[seat] and self.panel[seat][0] == key:
                self.panel[seat] = None
            if self.lurk[seat] and self.lurk[seat][0] == key:
                self.lurk[seat] = None

    def finish_trial(self, trial, outcome):
        trial.game.close()
        away = trial.away or self.offline
        site = trial.site
        k = site['id']
        elite = site['kind'] == 'elite'
        self.busy_sites.discard(k)
        # An elite joins everyone who fought it, once a week.
        caught = elite and outcome == 'A' and not self.elite_captured_this_week(k)
        if caught:
            self.elite_gone(k)
        if self.eases(site):
            if outcome == 'A':
                self.tries.pop(k, None)
            elif outcome not in ('retreat', 'error'):
                self.tries[k] = self.tries.get(k, 0)+1
        for i in trial.seats:
            self.players[i]['battling'] = False
            self.changes[i] += 1
            self.fights[i] = None
            self.pressed_at[i] = self.now  # as in encounters.finish
            if site['kind'] == 'gym_staff' and outcome != 'A':
                self.staff_retry[i][k] = self.now+10
            if outcome == 'retreat':
                self.notice(i, '对战已结束，双方回到原处。' if len(trial.seats) > 1 else '先不打了，你回到了原处。')
                continue
            won = outcome == ('B' if trial.duel and i != trial.host else 'A')
            result = outcome if outcome in ('draw', 'error') else 'victory' if won else 'loss'
            if won and site.get('stand'):
                # The opponent was driven off: no win, coins or experience.
                won, result = False, 'repelled'
            badge = None
            captured = None
            book = self.books[i]
            # The first partner sent out. In the starter-only battle that is index 0 of the book.
            n = trial.slots[i][0]
            before = book[n]
            prize = lost = 0
            if result == 'loss' and trial.locked_gym and not (self.solo and i == 1):
                lost = self.life.coins[i]//2
                self.life.coins[i] -= lost
                self.want_save = True
            teammates = []
            growth = []
            rule = NO_XP['duel'] if trial.duel else NO_XP.get(result, '')
            title = rival_name(site)
            line = say('{name} · {result}', name=title,
                       result={'draw': '平手', 'error': '连接中断', 'victory': '胜利', 'loss': '落败',
                               'repelled': '击退'}[result])
            # What the result screen shows below its banner, which already tells the result.
            heading = line if result == 'error' else title
            if trial.duel and result in ('victory', 'loss'):
                # Two people may look at the same screen, so it names the winner.
                heading = say('{name}赢了这一场！', name=player_names(self.players)[i if won else 1-i])
            if result != 'error':
                self.stats[i]['battles'] += 1
                if trial.duel:
                    self.stats[i]['duels'] += 1
                    if result != 'draw':
                        self.stats[i]['wins' if won else 'losses'] += 1
                    if 'firstDuel' not in self.seen[i]:
                        self.seen[i]['firstDuel'] = line
                if trial.coop:
                    self.stats[i]['coops'] += 1
            need = site.get('after')
            if (won and not trial.duel and need and self.seen[i].get(need) != '胜利'
                and not (self.solo and i == 1)):
                # A rematch only counts for trainers who beat the original gym. An invited friend
                # still plays it, without a win or coins.
                note = say(' · 先赢下{name}，复赛才算数', name=SPOTS[need]['name'])
                line += note
                heading = title+note
                rule = NO_XP['rematch']
            elif won and not trial.duel:
                fresh = self.seen[i].get(k) != '胜利'
                self.seen[i][k] = '胜利'
                if site['kind'] == 'gym_staff':
                    self.want_save = True
                # In solo play the second seat is the AI rival. Its wins count for badges and
                # caps, but it writes no keepsakes and refreshes no level display.
                bot = self.solo and i == 1
                if site['kind'] == 'gym':
                    self.won_at[i] = (k.removesuffix('_rematch'), list(self.players[i]['pos']))
                if site.get('badge') and fresh and not bot:
                    badge = site['badge']
                    line += say(' · 获得{badge}', badge=badge)
                    self.refresh_caps(i)
                    # A seat played by the AI for an absent friend writes no keepsake; that waits
                    # until they win together.
                    if site.get('duo') and not away[i]:
                        # In solo play this is the rival, by name. When the AI stands in for an
                        # absent friend, do not use the friend's name.
                        mate = ('AI 同伴' if not self.solo and away[1-i]
                                else self.partner_name(i))
                        self.keep(i, 'maple_badge', '第一枚双人徽章',
                                  say('{badge} · 和{mate}一起在{name}拿到。', badge=site['badge'],
                                      mate=mate, name=site['name']))
                    self.want_save = True
                if fresh and k in AFTER:
                    self.record(i, AFTER[k])
                prize = site.get('prize', 18) if fresh else 4
                self.life.coins[i] += prize
                # Only the starter fought, so partners at home get no share of the experience.
                alone = bool(trial.site.get('starter_only'))
                teammates, growth = self.grow_team(i, trial.used[i], trial.foe, n, bench=not alone)
                rule = STARTER_ONLY_RULE if alone else share_rule()
                if caught and i in trial.humans:
                    form = site['form']
                    self.add_mon(i, dict(member(ROOT[form], trial.foe['level'], site['z']),
                                         form=form, bond=k), source='elite')
                    joined, self.gains[i] = self.gains[i], None
                    captured = dict(level=trial.foe['level'],
                                    boxed=len(book)-1 not in self.party[i])
            if won or trial.duel:
                self.record(i, line)
            after = self.books[i][n]  # a badge replaces the whole book (refresh_caps)
            if self.solo and i == 1:
                continue
            self.results[i] = dict(kind='wildResult', result=result, trial=line, site=k,
                                   heading=heading,
                                   key=trial.foe['form'], before=before, after=after,
                                   gained=after['xp']-before['xp'], coins=prize,
                                   coinsLost=lost if result == 'loss' and trial.locked_gym
                                   else None, teammates=teammates, badge=badge,
                                   braved=trial.evolved.get(i, []),
                                   **self.growth_result(i, growth, rule))
            if result == 'loss' and not trial.duel and (told := self.after_loss(i, site)):
                self.results[i]['advice'] = told
            if captured:
                self.results[i].update(eliteCapture=captured, joinedCard=joined)
        if outcome == 'A' and not trial.duel and not site.get('stand'):
            self.share_win(trial)
        self.duel_settled(trial, outcome)
        for after in hooks('after_battle'):
            after(self, trial, outcome)
