"""Xiaodou's letter to the father at sea: it flew away with the kite. The two let it fly again, take
it to the lighthouse, or ask a flying partner to carry it (easter egg 4 in ranch_eggs.py). The
answer comes with the next morning, at sunrise.

The partner that carries it is really away until then: it is in nobody's party (Party.away), and it
comes back by itself, after a morning's sleep at the door of the cheese cellar.
"""
from math import dist

from creatures.field_data import FORMS
from field.dialogue import ALONE, JOINT
from field.together import WITNESS
from i18n import say
from stories import ranch_lines
from stories.egg_cast import CLOSE
from stories.ranch_eggs import BIRD, BIRDS
from stories.ranch_stage import perform
from world.places import SPOTS
from world.regions import center

DAIRYMAID, KITE_KID, KITE = 'farm_dairy', 'farm_kid', 'farm_kite'
# How the letter was sent ("way:morning"), and the answer.
LETTER, REPLY = 'farm_letter', 'farm_reply'
FLOWN = 'farm_bird'  # form of the partner that carried it
# "seat:index in the book" of that partner, then 'home'. Saves from before it never left the party
# have no such entry.
AWAY = 'farm_bird_from'
SUNRISE = 6  # when egg_morning() changes
NOON = 12  # it sleeps until then, unless the two have heard the answer before
# How the letter travels is decided by both; a later letter only waits for a partner that flies.
JOINT[KITE_KID] = (('bird', 'fly', 'mail'), ('fly', 'mail'), ('bird', 'later'))
ALONE.add(KITE_KID)


def letter_open(f):
    """Whether a partner may set out now: by day, not in a thunderstorm, and once in a lifetime.
    After the kite or the boat has brought an answer there is a next letter."""
    return (KITE in f.flags and f.farm_time() != 'night' and f.sky != '雷雨' and not f.egg_seen(BIRD)
            and (LETTER not in f.flags or REPLY in f.flags and f.farm_letter()[0] != 'bird'))


def letter_heard(f, words):
    """The easter eggs tell the owner of the partner and whoever is near that trainer. The friend may
    stay beside Xiaodou while the owner has left or gone offline, so everybody there is told."""
    s = SPOTS[KITE_KID]
    for seat in f.farm_seats():
        p = f.players[seat]
        if (p['region'] == s['z'] and dist(p['pos'], center(s['x'], s['y'])) <= WITNESS
            and not (f.offline[seat] or f.fights[seat] or f.results[seat])):
            f.notice(seat, words)


def letter_turns_back(f, seat):
    """Asked once more when it is up: in the few seconds before, its trainer may have put every other
    partner into the box, or a thunderstorm may have come."""
    s = f.egg_scene
    mon = FORMS[s['cast']['partner']['form']]
    alone = not any(n != s['slot'] for n in f.party[s['seat']])
    if alone or f.sky == '雷雨':
        f.ranch_acts.pop('bird', None)  # nobody sees it fly on
    if alone:
        return (say('{mon}又飞回来了。它不放心留你一个人。', mon=mon) if seat == s['seat'] else
                say('{mon}又飞回来了。它不放心丢下{name}。', mon=mon, name=f.partner_name(seat)))
    return say('打雷了，{mon}又飞回来了。', mon=mon) if f.sky == '雷雨' else ''


def letter_broken_off(f, swapped):
    f.ranch_acts.pop('bird', None)
    words = ('换了伙伴，信没送成，还在小豆手里。让会飞的伙伴走在最前面，再去找小豆吧。' if swapped else
             '信没送成，还在小豆手里。想送的时候，再去找小豆吧。')
    letter_heard(f, words)
    return words


def letter_sent(f, seats):
    """It is up in the sky: the same step as the kite or the boat, and it is on its way."""
    scene = f.egg_scene
    f.flags.pop(REPLY, None)  # the answer to this letter is still to come
    f.flags[LETTER] = f'bird:{f.egg_morning()}'
    f.flags[FLOWN] = scene['cast']['partner']['form']
    f.flags[AWAY] = f"{scene['seat']}:{scene['slot']}"
    f.egg_sent()
    f.farm_note('它叼着小豆的信，往海那边飞走了。')


class RanchLetter:
    """Mixed into RanchLife."""

    def init_letter(self):
        self.farm_tale = None  # ticket of the one talk about the answer

    def farm_letter(self):
        """How and on which morning the letter was sent, or (None, 0)."""
        how, _, day = str(self.flags.get(LETTER, '')).partition(':')
        return (how, int(day)) if how and day.isdigit() else (None, 0)

    def farm_replied(self):
        how, day = self.farm_letter()
        return bool(how) and self.egg_morning() > day

    # ---- The partner on its way ----
    def letter_away(self, i):
        """{index in the book: where it is} of the partner that carries the letter."""
        seat, _, slot = str(self.flags.get(AWAY, '')).partition(':')
        if seat != str(i) or not slot.isdigit() or int(slot) >= len(self.books[i]):
            return {}
        return {int(slot): '它送完信回来了，正在奶酪窖门口睡觉。睡醒就回队伍。' if self.farm_replied() else
                '它还在外面送信，天一亮就回来。' if self.life.hour(self.now) < SUNRISE else
                '它还在外面送信，明天早上才回来。'}

    def letter_sleeper(self):
        """Form of the partner asleep at the cellar door, or None."""
        if self.farm_letter()[0] != 'bird' or not self.farm_replied():
            return None
        form = self.flags.get(FLOWN)
        if AWAY in self.flags:
            return form if self.flags[AWAY] != 'home' else None
        telling = self.farm_tale in [p[1] for p in self.panel if p]
        return form if (REPLY not in self.flags or telling) and form not in [
            p.get('lead') for p in self.players] else None

    def tick_letter(self):
        """Rested, it goes back to its trainer."""
        if self.flags.get(AWAY, 'home') == 'home' or not self.farm_replied():
            return
        late = self.life.hour(self.now) >= NOON or self.egg_morning() > self.farm_letter()[1]+1
        told = REPLY in self.flags and self.farm_tale not in [p[1] for p in self.panel if p]
        seat = 0 if self.letter_away(0) else 1
        if not (late or told) or self.fights[seat] or self.results[seat]:
            return
        gone, self.flags[AWAY] = self.letter_away(seat), 'home'
        self.want_save = True
        for n in gone:
            if len(self.party[seat]) < 6:
                self.party[seat].append(n)
            line = say('{mon}睡醒了，回到了队伍里。' if n in self.party[seat] else
                       '{mon}睡醒了，回到了电脑箱。', mon=FORMS[self.books[seat][n]['form']])
            self.record(seat, line)
            self.notice(seat, line)

    def letter_carrier(self, i):
        """(seat, why not) of the leading partner that could carry the letter for trainer i, who
        comes first; the friend's counts beside them. (None, '') when none flies."""
        j = 1-i
        a, b = self.players[i], self.players[j]
        near = (not self.offline[j] and a['region'] == b['region'] and dist(a['pos'], b['pos']) <= CLOSE)
        rows = [seat for seat in ([i, j] if near else [i])
                if self.players[seat]['lead'] in BIRDS and not self.players[seat].get('ride')]
        for seat in rows:
            if len(self.party[seat]) > 1:
                return seat, '' if letter_open(self) else 'sky'
        return (rows[0], 'alone') if rows else (None, '')

    # ---- What they say ----
    def letter_point(self, point):
        how = self.farm_letter()[0]
        point['kite'] = how == 'fly' and not self.farm_replied()
        if how == 'bird':
            point['button'] = REPLY in self.flags
            form = self.letter_sleeper()
            if form:
                point['bird'] = form
        # Waiting for the kite, holding it, or done with it.
        point['state'] = 'sent' if how else 'found' if KITE in self.flags else 'waiting'

    def letter_met(self):
        if self.farm_replied() and REPLY not in self.flags:
            self.flags[REPLY] = '1'
            self.farm_tale = self.ticket
            self.farm_note('送信的伙伴带回一颗船员的扣子，是小豆爸爸袖子上少的那一颗。' if self.farm_letter()[0] == 'bird'
                           else '小豆收到爸爸的回音了。')

    def letter_resolve(self, i, cmd):
        if cmd == 'bird':
            seat, why = self.letter_carrier(i)
            if seat is None or why or not self.egg_tell(BIRD, i, seat):
                self.notice(i, '先等一等，再请它送吧。')
        elif cmd in ('fly', 'mail') and KITE in self.flags and LETTER not in self.flags:
            self.flags[LETTER] = f'{cmd}:{self.egg_morning()}'
            self.farm_note('我们接上长线，把小豆的信放上了天。' if cmd == 'fly' else '我们托乔叔把小豆的信捎上了邮船。')
            self.tide_open(i, KITE_KID)
            perform(self, 'letter', way=cmd, seat=i)
            self.farm_gift('小豆', ('bait', 3))

    def letter_ways(self, i):
        """Lines and buttons about a partner that could carry it."""
        seat, why = self.letter_carrier(i)
        if seat is None:
            return (), []
        mon = FORMS[self.players[seat]['lead']]
        if why == 'alone':
            return (('小豆', say('{mon}会飞！！……不行不行，它走了就没人陪你啦。', mon=mon)),), []
        if why == 'sky':
            return (('小豆', say('{mon}会飞！！可是天上在打雷。等雷走了再问它。' if self.sky == '雷雨' else
                               '{mon}会飞！！可是天黑了看不清路，等天亮了再问它。', mon=mon)),), []
        return (('小豆', say('咦，{mon}会飞！！它能一直飞到海上吗？', mon=mon), 'kid:jump'),), [
            ['bird', say('请{mon}叼着信飞过去', mon=mon)]]

    def farm_kid(self, i, ticket):
        rows, buttons = self.kid_rows(i, ticket)
        if (KITE in self.flags and not self.egg_seen(BIRD)
            and (LETTER not in self.flags or REPLY in self.flags and ticket != self.farm_tale
                 and not self.tells_long(ticket))):
            more, ask = self.letter_ways(i)
            if not buttons and ask:
                more = (('小豆', '我又写了一封！这封写了两页！'),)+more
                buttons = [['later', '下次再送吧']]
            elif not buttons:
                more = ()
            rows, buttons = rows+more, ask+buttons
        return rows, buttons

    def kid_rows(self, i, ticket):
        how, _ = self.farm_letter()
        if how == 'bird':
            if not self.farm_replied():
                return (('小豆', '它飞得比风筝还高！！它认得路的，我看出来了！', 'kid:look'),), []
            if self.told_long(i, 'farm_reply', ticket):
                return (('旁白', '奶酪窖门口，它累得睡着了。脚上系着一颗船员的扣子。') if self.letter_sleeper() else
                        ('旁白', '小豆给你们看一颗船员的扣子。是送信的伙伴带回来的。'),
                        ('小豆', '是爸爸的！！他左边袖子老是少一颗！！', 'kid:jump')), []
            return (('小豆', '扣子缝在我袖子上啦！等爸爸回来，我还给他。', 'kid:jump'),), []
        if how and self.farm_replied():
            if how == 'fly':
                return (('小豆', '昨天晚上海那边有盏灯，亮了三下！妈妈说是船灯。'),
                        ('小豆', '三下就是「看见了」。我跟爸爸说好的！')), []
            return (('小豆', '乔叔托人捎信回来了！你看你看！'),
                    ('旁白', '信纸上有一圈水渍，字写得很大，「这边刮北风。告诉小羊站稳一点，爸爸回来要跟它比高。」'),
                    ('小豆', '我已经跟小卷说了。它睡着了，不过它肯定听见了。')), []
        if how == 'fly':
            return (('小豆', '嘘！它正往上飞呢！再高一点点，爸爸就看得见啦！'),), []
        if how == 'mail':
            return (('小豆', '乔叔说晚上的邮船会带上我的信。那爸爸明天就能看到啦！'),), []
        if KITE in self.flags:
            return (('小豆', '我的风筝！你们在哪儿找到的？', 'kid:jump'), ('A', '东南边的树上。信也在，一个字都没湿。'),
                    ('小豆', '线太短了，它飞不到海上。你们说，怎么才能让爸爸看见呀？', 'kid:look')), [
                        ['fly', '接上长线，放得高高的'], ['mail', '把信交给灯塔的乔叔']]
        if not self.told_long(i, KITE_KID, ticket):
            return (('小豆', '伞我还打着呢！找到了吗？' if ranch_lines.rains(self) else '找到了吗？我没睡，我在等！'
                     if self.farm_time() == 'night' else '找到了吗？', 'kid:jump'),
                    ('小豆', '蓝色的，尾巴上绑着信！往东南边飞走了，就是那边！', 'kid:point')), []
        if ranch_lines.rains(self) and self.farm_time() == 'night':
            return (('旁白', '夜里还下着雨。小豆撑着伞，团嫂开着门，在屋里望着他。', 'kid:look'),
                    ('小豆', '妈妈说再等一小会儿就进屋。风筝也会冷的，对吧？'),
                    ('B', '蓝色的，尾巴上绑着信，对吧？东南边有几棵树，我们去看看。'),
                    ('小豆', '找到了要叫我！我把窗开一条缝，听得见！', 'kid:jump')), []
        if ranch_lines.rains(self):
            return (('小豆', '下雨了！我的风筝要淋湿啦！它是蓝色的，你们看见没有？', 'kid:jump'),
                    ('小豆', '尾巴上绑着给爸爸的信。昨天线「啪」地断了，它往那边飞走了。', 'kid:point'),
                    ('B', '东南边有几棵树，树底下淋不着。我们去看看。'),
                    ('小豆', '那我在这儿给它打着伞！')), []
        if self.farm_time() == 'night':
            return (('旁白', '小豆披着毯子，提着一盏小灯，还仰着头。', 'kid:look'),
                    ('小豆', '妈妈说风筝晚上也要睡觉。那它睡在哪儿呀？', 'kid:look'),
                    ('B', '蓝色的，尾巴上绑着信，对吧？东南边有几棵树，我们去看看。'),
                    ('小豆', '找到了要叫我！我没睡！我就是闭一下眼睛！', 'kid:jump')), []
        return (('小豆', '你们看见一只蓝色的风筝没有？尾巴上绑着信的！', 'kid:jump'),
                ('小豆', '昨天刮大风，线「啪」地断了，它往那边飞走了。'),
                ('旁白', '小豆转过身，望着东南边。', 'kid:point'),
                ('B', '那边有几棵树。我们去看看，说不定挂在上头。')), []

    def farm_dairy(self):
        how, _ = self.farm_letter()
        milk = ('团嫂', '锅里有热牛奶，自己倒。杯子在架子上，别用最小的那只，那是小豆的。')
        if how == 'bird' and self.farm_replied():
            if REPLY in self.flags:
                return (('团嫂', '小豆让我把那颗扣子缝在他袖子上。左边，跟他爸爸少的那颗一边。'), milk)
            if self.letter_sleeper():
                return (('团嫂', '窖门口那只飞累的，我给它盖了块擦奶酪的布。脚上系着东西呢，快叫小豆去看。'),)
            return (('团嫂', '送信的那只回来过，在窖门口睡了一早上，睡醒就找你们去了。它带回来的东西在小豆手里，快去看。'),)
        if self.farm_replied():
            return (('团嫂', '小豆今天多吃了一碗饭。说要快点长高，下次自己爬树取风筝。'), milk)
        if how:
            return (('团嫂', '信送出去了？谢谢你们。这孩子今晚怕是睡不着喽。'),)
        if KITE in self.flags:
            return (('团嫂', '风筝找着啦？快给小豆送去，他还站在门口等呢。'), milk)
        return (('团嫂', '鞋底蹭一蹭再进来。……算了算了，先进来，喝口热牛奶。' if ranch_lines.rains(self)
                 else '小心脚下，刚拖过地。奶酪还要再放两个月，现在只有热牛奶。'),
                ('团嫂', '门口那个是我家小豆。他爸爸跟船出海了，他一刮南风就写信，绑在风筝上。'),
                ('团嫂', '昨天线断了，风筝往东南飞了。他站在那儿等它自己飞回来，怎么叫都不进屋。'))
