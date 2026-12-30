"""What the people of shipwreck bay say and what their buttons do."""
from math import dist

from field.dialogue import EACH
from i18n import listing, say
from stories.bay_folk import KEYS
from stories.bay_data import (TABLE_DAY, AGAIN_LINES, ASK, ASK_LINES, AUNT, AUNT_LINES, AUNT_MORE, BACK, BAY,
                              BELL, BOX, BOX_LINES, BYE, CARP, DOUSED, DOWN,
                              DOWN_LINES, EAST, EAST_FIRST, EAST_MORE, ELDER, FAREWELL,
                              FAREWELL_LINES, FED, FIRE, FREE, GIVEN, GYARADOS, HOMECOMING,
                              HOME_LINES, HOUSES, HOUSE_LINES, INTRO, INTRO_LINES, JOINED, LAMP, LEAVE,
                              LAMP_LINES, LIZI, MAN, MAST, MAST_STRANGER, NORTH, NORTHWARD, NORTH_LINES, PARTING, PARTING_LINES, PATCH, WATERED,
                              PHOTO, PHOTO_LINES, PHOTO_MORE, PLACE, RAINED, RAINED_LINES,
                              READY_LINES, REPAIR, SITES, SITE_AGAIN, SITE_LINES, TRIED, SLEPT, SLEPT_LINES, SOON_LINES, TALK, TUGS, TUG_REST, WEST,
                              WON, WON_LINES)
from world.places import SPOTS
from world.regions import center, clear

SEEN_BY_ALL = {INTRO, ASK, GYARADOS, DOWN, RAINED, PARTING, FAREWELL, HOMECOMING}
NEAR = 300  # pixels, as far as talks open for both
EACH.add(CARP)  # one may feed it while the other invites it


class BayTalks:
    """Mixed into BayStory."""

    def bay_inspect(self, i, key):
        """Work by hand starts at once without a dialogue; everything else opens one."""
        self.bay_mode[i] = None
        if key in KEYS:
            self.bay_folk_heard(i, KEYS.index(key))
        elif key in (AUNT, MAN, ELDER):
            self.bay_folk_heard(i, key)
        if key in SITES and key+WON in self.flags and key not in self.flags:
            return self.bay_tug(i, key)
        if key == FIRE and self.bay_can_pour(i):
            return self.bay_wait_fire(i)
        if key in HOUSES:
            if self.bay_can_save(HOUSES.index(key)):
                return self.bay_tug(i, key)
            if self.now-self.bay_work.get(key, (0, -9))[1] < 1.5:
                return  # the friend was a moment faster
        if key == PATCH and self.bay_waters(i):
            return self.bay_tug(i, key)
        if key == CARP and self.shared_story_claimed(CARP):
            return self.bay_feed_carp(i)
        if key == AUNT and TALK not in self.flags and self.bay_phase() in ('before', 'burn'):
            self.flags[TALK] = '黑衣人抓走了暴鲤龙的孩子，关在西滩、断桅下和东岸。'
            self.bay_mode[i] = 'first'
            self.bay_note(self.flags[TALK])
        if key == GYARADOS and self.bay_calm():
            self.bay_pet = self.now
        self.tide_open(i, key)

    def bay_visit(self, i, key, s):
        """"Go now" in the journal only leads there. Work by hand is done by a press of their own: water is thrown and
        a rope cut by nothing else. A hut is reached at its door, where the button shows, from behind it as well."""
        hut = key in HOUSES and self.bay_can_save(HOUSES.index(key))
        if not s or not self.on_way[i] or not hut and not (key in SITES and key+WON in self.flags and key not in self.flags):
            return False
        door = center(s['x'], s['y'])
        if self.stands_at(i, s) and (not hut or dist(self.players[i]['pos'], door) < 36):
            self.end_way(i)
            self.notice(i, '到了！选「浇水」，按三下就能浇灭。' if hut else '到了！一下一下来，三下就能放开它们。')
            return True
        self.stop(i)
        cells = ((0, 0), (-1, 0), (1, 0), (0, 1)) if hut else [(a, b) for a in range(-2, 3) for b in range(-2, 3)]
        beside = [q for q in (center(s['x']+a, s['y']+b) for a, b in cells)
                  if clear(q, BAY, self.walls(i, BAY)) and dist(q, door) <= s.get('reach', 46)-6]
        if not beside:
            return False
        friend = self.taken(i)
        free = [q for q in beside if not friend or dist(q, friend) > 22] or beside  # on a cell, where the button shows
        # Only the way: with an errand the arrival would count as a press (arrive_at in field/interact.py).
        self.paths[i] = self.guide(i, min(free, key=lambda q: dist(q, self.players[i]['pos'])), BAY)
        return True

    def bay_tug(self, i, key):
        """Cut ropes, open the cage, move stones, spray water: each press shows, and TUGS presses
        finish it. Two players can press together.
        """
        count, at = self.bay_work.get(key, (0, -9))
        if self.now-at < TUG_REST:
            return
        count += 1
        self.bay_work[key] = [count, self.now]
        self.changes[i] += 1
        if count < TUGS:
            return
        if key in HOUSES:
            return self.bay_save_house(i, HOUSES.index(key))
        if key == PATCH:
            del self.bay_work[key]
            self.flags[WATERED] = str(self.life.day(self.now))
            self.bay_wear(i)
            return self.tell(i, (('旁白', '秆子喝饱了水，一根一根直了起来。' if self.bay_days() < 2 else '叶子一片一片精神起来，水珠往下滚。'),
                                 ('旁白', '地头搁着海生婶的空水桶，先借给它玩。走的时候再还。')), '菜地')
        _, _, _, text, n = FREE[key]
        self.flags[key] = text
        self.bay_freed[key] = self.now
        if key in self.bay_leave and self.bay_leave[key] is None:
            self.bay_leave[key] = self.now
        self.stats[i]['rescues'] += n
        self.bay_note(text)
        left = len(SITES)-self.bay_rescued()
        self.announce(text+(say('还剩 {left} 处。', left=left) if left else '死光停了，去栈桥看看暴鲤龙吧。'))

    def bay_feed_carp(self, i):
        self.bay_feed = self.now
        if FED not in self.flags:
            self.flags[FED] = '在栈桥边喂了小鲤鱼王。'
            self.bay_note(self.flags[FED])
        self.changes[i] += 1

    def bay_panel(self, i, key, ticket):
        title = SPOTS[key]['name'] if key in SPOTS else '沉船湾'
        rows, buttons, more, level = (), [], (), 0
        form = SPOTS[key]['form'] if key in (GYARADOS, CARP) else ''
        if key in (INTRO, ASK):
            title, rows = '烧起来的渔村', INTRO_LINES if key == INTRO else ASK_LINES
        elif key == AUNT:
            rows = self.bay_pair_words(i, key) or self.bay_aunt(i)
            if self.bay_days() >= TABLE_DAY and self.bay_calm() and not self.bay_supper():
                rows = (*rows, ('海生婶', '晚饭摆在东边的长桌上，天黑前后都有热汤。你们一定要来！'))
            if self.bay_next_house() is not None and TALK in self.flags and self.bay_mode[i] not in ('first', 'more'):
                rows = self.bay_calls()
            more = AUNT_MORE if rows is AUNT_LINES else ()
        elif key in KEYS:
            rows = self.bay_folk_words(i, KEYS.index(key))
        elif key == MAN:
            rows = self.bay_pair_words(i, key) or self.bay_man(i)
        elif key == ELDER:
            rows = self.bay_pair_words(i, key) or self.bay_elder(i)
        elif key in SITES:
            title = '黑衣人头目' if key == EAST else '黑衣人'
            if key+WON in self.flags:
                rows = WON_LINES[key]
            else:
                rows = self.bay_guard(i, key)
                more = EAST_MORE if key == EAST and len(rows) > 1 else ()
                buttons = self.fight_buttons(i)
        elif key == GYARADOS:
            if self.bay_offer():
                rows = (('旁白', '暴鲤龙一直等在栈桥边。它把背低下来，回头看着你。'),)
                buttons = [['join', '一起走吧'], ['later', '再陪陪村子']]
            elif self.bay_calm():
                grown = self.bay_child() == 'gyarados'
                rows = (('旁白', '暴鲤龙低下头，用鼻子碰了碰你。它看见你身边长大的孩子，轻轻叫了一声。' if grown else
                         '暴鲤龙游到栈桥边，低下头，用鼻子轻轻碰了碰你的手。'),)
            else:
                level = SPOTS[key]['level']
                rows = AGAIN_LINES if 'bay_tried' in self.seen[i] else READY_LINES[-1:] if 'bay_ready' in self.seen[i] else READY_LINES
                buttons = [*self.fight_buttons(i), ['later', '再准备一下']]
        elif key == HOMECOMING:
            title, rows = '栈桥边', (SLEPT_LINES if SLEPT in self.flags else
                                      HOME_LINES if self.bay_apart > 1 or self.bay_legacy() else SOON_LINES)
            if self.bay_offer():
                buttons = [['join', '一起走吧'], ['later', '再陪陪村子']]
        elif key == DOWN:
            title, rows = '暴鲤龙', DOWN_LINES
        elif key == RAINED:
            title, rows = '雨', RAINED_LINES
        elif key == PARTING:
            title, rows = '栈桥边', PARTING_LINES
        elif key in (FAREWELL, CARP):
            title = '小鲤鱼王'
            rows = FAREWELL_LINES if key == FAREWELL else (
                ('旁白', '最小的那只鲤鱼王还在栈桥边等着，一看见你就跳了起来。'),)
            if not self.shared_story_claimed(CARP):
                buttons = [['join', '邀请小鲤鱼王同行'], ['later', '以后再说']]
                if key == CARP:
                    buttons.insert(1, ['feed', '喂它吃点东西'])
            elif key == CARP:  # the friend invited it while this page was open: whoever wants to feed it still can
                rows = (('旁白', '最小的那只鲤鱼王要跟你们一起走了。它绕着栈桥转圈，张着嘴等吃的。'),)
                buttons = [['feed', '喂它吃点东西'], ['later', '以后再说']]
        elif key == FIRE:
            rows = (('旁白', '路口的草垛烧着了。让水系的伙伴走在最前面，也许能把它浇灭。'),)
        elif key == PATCH:
            rows = (('旁白', '叶子都烧没了，秆子还立着。海生婶说，根活着就行。' if self.bay_days() < 2 else
                     '一垄豆子，一垄卷心菜，一垄葱。海生婶每天都来数一遍。'),)
        elif key in HOUSES:
            n = HOUSES.index(key)
            rows = (('旁白', HOUSE_LINES['wet' if self.bay_saved(n) == 'whole' else self.bay_state(n)]),)
        elif key == BELL:
            rows = (('旁白', '钟舌用布裹住了，布还是新的。有人不想让它响。'),)
        elif key == BOX:
            found = PHOTO in self.flags
            rows, more = (PHOTO_LINES, PHOTO_MORE) if found else (BOX_LINES, ())
            if not found:
                buttons = [['lift', '掀开毯子']]
        elif key == NORTH:
            title, rows = '沉船底舱', NORTH_LINES
        elif key == LAMP:
            # What comes next is said at once: nobody thinks of asking it a second time.
            title, rows = '电龙', LAMP_LINES
            if self.page(ticket, lambda: self.lamp_open(i), 'next'):
                rows = (*rows, ('旁白', self.page(ticket, self.lamp_hint, 'hint')))
        elif key == LIZI:
            title = '砾子'
            rows = (('砾子', '那伙人走得急，舱门都没关。里面好像还有别人待过。'),)
        if more and self.bay_mode[i] == 'more':
            rows = more
        elif more:
            buttons = [*buttons, ['more', '再聊聊' if key in (AUNT, EAST) else '再看看']]
        point = dict(ticket=ticket, id=key, title=title, text=self.bay_say(i, key, ticket, rows), buttons=buttons, form=form, level=level)
        if key in (BOX, LAMP) and PHOTO in self.flags:
            point['photo'] = 'old'  # shown above the words (showPhoto in web/field/dialogue.js)
        return self.story_panel(point)

    def bay_say(self, i, key, ticket, rows):
        """The words as they fit who is there: without the friend whoever reads says the lines of both."""
        if not self.page(ticket, lambda: self.bay_with(i, key), 'both'):
            rows = [('AB'[i] if row[0] in ('A', 'B') else row[0], *row[1:]) for row in rows]
        return self.tide_lines(rows)

    def bay_with(self, i, key):
        """Whether the friend takes part: anywhere in the bay in what the whole bay sees, else beside this trainer."""
        if self.solo:
            return True
        j = self.company(i)
        return j is not None and (key in SEEN_BY_ALL or dist(self.players[i]['pos'], self.players[j]['pos']) <= NEAR)

    def bay_guard(self, i, key):
        from stories.lake import NET
        if TRIED+key in self.seen[i]:
            return SITE_AGAIN[key]
        if key == MAST and NET not in self.flags:
            return MAST_STRANGER
        rows = SITE_LINES[key]
        if key == EAST and not all(k+WON in self.flags for k in (WEST, MAST)):
            rows = (EAST_FIRST, *rows[1:])
        return rows

    def bay_back(self, i):
        return BACK in self.seen[i]

    def bay_aunt(self, i):
        phase = self.bay_phase()
        if phase in ('before', 'burn'):
            if self.bay_mode[i] in ('first', 'more'):
                return AUNT_LINES
            left = listing(PLACE[k] for k in SITES if k not in self.flags)
            return (('海生婶', say('那伙人还在{left}。夜里那边一直有扑腾的声音。', left=left)),
                    ('海生婶', '千万别走栈桥，它盯着那儿呢。'))
        if phase == 'ready':
            return (('海生婶', '那道光停了，小鱼都回去了吧？它就在栈桥外头，你们去看看它。'),)
        if self.bay_burning():
            return (('海生婶', '它不动了……它没事吧？'),)
        if self.shared_story_claimed(GYARADOS):
            return (('海生婶', '回来啦！它在外头吃得惯吗？瘦了我可要说你们的。'),)
        if self.bay_offer():
            return (('海生婶', '汤一直温着，先喝一碗。它？还在栈桥那头等你们呢。'),)
        if self.bay_days() >= max(REPAIR):
            return (('海生婶', '你们回来啦！屋子都修好了，进来坐坐，汤一直温着。' if self.bay_back(i) else
                     '屋子都修好了。它天天在栈桥外头转，孩子们喂它小鱼干。'),)
        if self.bay_back(i):
            return (('海生婶', '你们回来啦！刚才它又推回来两块木板，正好留着补屋顶。'),)
        return (('海生婶', '房子还能再盖，人都在就好。谢谢你们。'),)

    def bay_man(self, i):
        phase = self.bay_phase()
        if phase in ('before', 'burn'):
            return (('阿满', '井水快打光了，火还是压不下去。'),)
        if phase == 'ready' or self.bay_burning():
            return (('阿满', '它不往屋子上打了。你们是怎么做到的？'),)
        if self.shared_story_claimed(GYARADOS):
            return (('阿满', '它不在，漂走的船得我自己追。嗨，正好练练腿！'),)
        if self.bay_offer() and self.bay_days() >= max(REPAIR):
            return (('阿满', '屋顶全补好了！它驮木板，我钉钉子，没几天就干完了。'),)
        if self.bay_days() >= max(REPAIR):
            return (('阿满', '井水又满了。上回路口那堆火是你们浇灭的，我都记着呢。' if DOUSED in self.flags else
                     '井水又满了。下回真着了火，我可不怕。'),)
        if self.bay_back(i) and 'mend' not in (self.bay_state(n) for n in range(5)):
            return (('阿满', '又来帮忙啦？先搭个棚子遮雨，梁和柱子一根一根来，急不得。'),)
        return (('阿满', '又来帮忙啦？这块板子钉好，今晚就能住人了。' if self.bay_back(i) else
                 '火灭了，剩下的就是力气活。'),)

    def bay_elder(self, i):
        phase = self.bay_phase()
        if phase in ('before', 'burn'):
            return (('老船工', '它每次都打在屋子上，没往人身上打。它心里还是清楚的。'),)
        if phase == 'ready' or self.bay_burning():
            return (('老船工', '它在数呢。一只，两只……六只，都回来了。'),)
        if self.shared_story_claimed(GYARADOS):
            return (('老船工', '湾里一下空了一块。小的们倒精神，一听见你们的脚步就往栈桥游。'),)
        if self.bay_offer():
            return (('老船工', '去吧，去跟它说一声。它脸皮薄，不会先开口。'),)
        if self.shared_story_claimed(CARP) and self.bay_back(i):
            return (('老船工', '最小的那只跟着你们，长高了没有？那只大的老朝你们走的那条路看。'),)
        if self.bay_back(i):
            return (('老船工', '刚才我的船没拴牢，又是它推回来的。跟从前一样。'),)
        if self.shared_story_claimed(CARP):
            return (('老船工', '五只小的，一只大的，都在湾里。最小的那只跟着你们，我放心。'),)
        return (('老船工', '六只小的，一只大的，都在湾里。今晚我睡得着了。'),)

    def bay_resolve(self, i, key, cmd):
        if cmd == 'more':
            self.bay_mode[i] = 'more'
            return self.tide_open(i, key)
        p = self.players[i]
        if key == FAREWELL:
            if p['region'] == BAY:
                self.bay_farewell(i, cmd)
            return
        if key == HOMECOMING:
            return self.bay_ride_along(i) if cmd == 'join' else None
        s = self.nearest(i, key)
        if not s or dist(p['pos'], center(s['x'], s['y'])) > s.get('reach', 46) or cmd == 'later':
            return
        if cmd in ('fight', 'coop') and key in SITES and key+WON not in self.flags:
            self.story_fight(i, key, cmd == 'coop')
        elif cmd in ('fight', 'coop') and key == GYARADOS and self.bay_phase() == 'ready':
            self.mark(i, 'bay_ready', 1)  # heard; tried only once the battle was fought (bay_trial_result)
            self.story_fight(i, key, cmd == 'coop')
        elif cmd == 'join':
            self.bay_ride_along(i) if key == GYARADOS else self.bay_join(i)
        elif cmd == 'feed':
            self.bay_feed_carp(i)
        elif cmd == 'lift' and key == BOX:
            self.tide_open(i, BOX) if PHOTO in self.flags else self.bay_find_photo(i)

    def bay_join(self, i):
        """Whoever invites it, it goes with both."""
        if (self.players[i]['region'] != BAY or self.bay_phase() not in ('calm', 'rain')
            or self.shared_story_claimed(CARP)):
            return
        self.flags[CARP] = '最小的那只鲤鱼王跟着我们一起旅行了。'
        self.join_team(i, CARP)
        self.bay_note(self.flags[CARP])

    def bay_ride_along(self, i):
        """Gyarados comes along without a battle or a ball. Its level is that of the battle, not
        above the trainer's current cap. Its cards wait until it swam over.
        """
        if self.players[i]['region'] != BAY or not self.bay_offer():
            return
        self.flags[JOINED] = '暴鲤龙离开沉船湾，跟着我们一起旅行了。'
        self.bay_left = self.now
        self.join_team(i, GYARADOS, wait=LEAVE)
        self.bay_note(self.flags[JOINED])
        # Whoever has the page open is not told it again. A friend who was away hears it once they are back.
        for n in range(2):
            if n == i or self.panel[n] and self.panel[n][0] in (HOMECOMING, GYARADOS):
                self.note_read(n, HOMECOMING)
                self.panel[n] = None
            self.changes[n] += 1

    def bay_farewell(self, i, cmd):
        if cmd == 'join':
            self.bay_join(i)
        # What one of them decides, both have decided: whoever is in this talk, too, is not told it from
        # the start again. A friend who is away hears it once they are back (field/both.py).
        for j in self.bay_here():
            if j == i or self.attends(j, FAREWELL):
                self.note_read(j, FAREWELL)
                if j != i and self.panel[j] and self.panel[j][0] == FAREWELL:
                    self.panel[j] = None
                    self.changes[j] += 1
        if BYE not in self.flags:
            self.flags[BYE] = '暴鲤龙留在沉船湾，守着渔村。'
            self.bay_note(self.flags[BYE])
            self.bay_shower = self.now+6

    def bay_dismiss(self, i):
        """Leaving the farewell without choosing equals "later": the little Magikarp waits by the
        pier.
        """
        if self.panel[i] and self.panel[i][0] == FAREWELL:
            self.bay_farewell(i, 'later')

    def bay_find_photo(self, i):
        self.flags[PHOTO] = '沉船底舱的旧照：有人抱着一只咩利羊，站在灯塔下面。'
        self.flags[NORTHWARD] = '1'
        self.bay_note(self.flags[PHOTO])
        self.bay_note('照片上是潮汐镇的灯塔。拿给灯塔下的电龙看看，它也许认得他。')
        self.bay_keep_photo()
        for seat in self.bay_seats():
            self.big(seat, '旧照收进了纪念册。')
        self.bay_mode[i] = None
        self.tide_open(i, BOX)

    def bay_keep_photo(self):
        text = '一个人抱着一只咩利羊，站在灯塔下面。脸被海水泡花了。背面写着：「他们往北去了，我跟过去看看。」'
        if GIVEN in self.flags:
            text += '原件留给了电龙，这一页是临下来的。'
        # With the lighthouse photo already taken, say that both are kept on one page. If that
        # photo comes later, dragon_photo calls bay_keep_photo() again.
        if 'tide_photo' in self.flags:
            text += '旁边夹着你们和电龙的合照。'
        for seat in self.bay_seats():
            self.keep(seat, 'bay_photo', '毯子下的旧照', text)

    def bay_lamp_button(self, point):
        """Ampharos at the lighthouse: one more option for whoever holds the old photo. The panels
        of both kinds of journeys pass through here.
        """
        # It stays on a page that is open already: the friend may choose it a moment earlier.
        if self.page(point['ticket'], lambda: PHOTO in self.flags and GIVEN not in self.flags, 'photo'):
            point['buttons'] = [*point['buttons'], ['give_photo', '把旧照拿给电龙看']]
        return point

    def bay_give_photo(self, i):
        if PHOTO not in self.flags:
            return
        if GIVEN in self.flags:
            # when both look together, the one who presses second sees this part too
            return self.tide_open(i, LAMP)
        self.flags[GIVEN] = '把旧照交给了电龙。天黑以后，灯塔台阶上有一道光照着北边。'
        self.bay_note(self.flags[GIVEN])
        self.bay_keep_photo()
        self.tide_open(i, LAMP)

    def bay_talk_to(self, i, n):
        """Lizi mentions the wreck when met outside after the men left, unless the old photo was
        already seen.
        """
        from activities.life import PEOPLE
        if PEOPLE[n][0] != '砾子' or self.players[i]['region'] != BAY or PHOTO in self.flags:
            return False
        if not (self.bay_calm() or self.bay_cleared()):
            return False
        self.tide_open(i, LIZI)
        return True
