"""Where Granny Fei and Ninetales walk in the village without shadows (valley.py)."""
from math import dist

from field.give_way import STOP, give_way, in_the_way, meets
from field.movement import direction
from stories.valley_guest import SEAT, SERVES, called
from stories.valley_words import (
    DAWN, FIELD, FOX_GRAVE, FOX_MOUTH, GRANNY, GRAVE, GRAVE_STAND, GRAVE_TALK, GUEST_FOX, MET, MOUTH, PET_BOTH, PET_JOINED, SEEN_WELL,
    SEND, SENT, STAY, STROLL, TRACK_STAND, VALLEY, WELL)
from world.regions import VILLAGE, cell, center, clear, route


class Walker:
    """The two who walk around the village (the old woman and Ninetales). The server moves them,
    and the client draws and smooths.
    """

    def __init__(self, at):
        self.pos, self.goal, self.path = list(center(*at)), at, []
        self.face, self.moving = 0, False
        self.z, self.aside, self.short = VALLEY, None, False  # as field/give_way.py wants somebody who walks

    @property
    def waypoints(self):
        return self.path

    @waypoints.setter
    def waypoints(self, path):
        self.path = path

    @property
    def direction(self):
        return self.face

    def go(self, at, walls):
        if at == self.goal and (self.path or self.there()):
            return
        self.goal, self.short = at, False
        self.path = route(self.pos, center(*at), VALLEY, True, walls)
        if not self.path:
            self.pos = list(center(*at))

    def there(self):
        return self.short or dist(self.pos, center(*self.goal)) < 1.5

    def at(self, where):
        return self.goal == where and self.there()

    def turn(self, x, y):
        if dist(self.pos, (x, y)) > 1:
            self.face = direction(x-self.pos[0], y-self.pos[1])

    def step(self, length):
        self.moving = False
        while self.path and length > .01:
            u, v = self.path[-1]
            gap = dist(self.pos, (u, v))
            if gap <= .01:
                self.path.pop()
                continue
            k = min(1, length/gap)
            self.turn(u, v)
            self.pos = [self.pos[0]+(u-self.pos[0])*k, self.pos[1]+(v-self.pos[1])*k]
            self.moving = True
            length -= gap*k
            if k == 1:
                self.path.pop()


CALM = 8  # seconds after stroking Ninetales, or after the last word about it, in which it stays quiet
BESIDE = 66  # pixels: so near it is stroked where it stands
STAYS_BESIDE = 3  # seconds it still sits there after the page of the morning
COMES = 12  # seconds after which she is at the grave, however far she had to go


class ValleyWalk:
    """Mixed into ValleyStory."""

    def valley_facing(self, a, b):
        return direction(b[0]-a[0], b[1]-a[1])

    def valley_step(self, who, length, must=False):
        """One step round whoever is in the way (field/give_way.py). If she has to stop short of a place because
        somebody stands on it, or in the only way there, that is where she stays this time. must: the story needs them
        at that very place, so after a while they go there all the same."""
        way = list(who.path)
        if way and give_way(self, who, self.valley_walls()):
            who.moving = False
            if who.aside and must:
                who.path, who.aside = way, None
                return who.step(length)
            if who.aside:
                who.goal, who.pos, who.aside = cell(who.pos), list(who.pos), None
                who.short = True
            return
        if way and not must and self.valley_blocked(who):
            who.moving = False
            if who is self.valley_granny:
                who.goal, who.path, who.short = cell(who.pos), [], True
            return
        who.step(length)

    def valley_blocked(self, who):
        """Whether the next steps lead through somebody. Ninetales may come close to the old woman."""
        others = [q for q in in_the_way(self, VALLEY) if who is not self.valley_fox or dist(q[0], self.valley_granny.pos) > 6]
        far = meets(who, who.path, others)
        return far is not None and far <= STOP

    def valley_talking(self, *keys):
        """Whether someone is talking to her or walking up to her."""
        for i in self.valley_here():
            if (self.panel[i] and self.panel[i][0] in keys or self.walk_to[i]
                and self.walk_to[i][1] == ('spot', keys[0])):
                return i
        return None

    def valley_pet_now(self, i):
        self.valley_pet, self.valley_pet_at, self.valley_pet_far = (i, self.now), self.now, False
        self.valley_calm = self.now+CALM

    def valley_beside(self, i):
        return dist(self.valley_fox.pos, self.players[i]['pos']) <= BESIDE

    def valley_stroke(self, i):
        """In the morning. When the friend strokes it as well it goes to one after the other, or sits beside both."""
        both = False
        if self.valley_pet and self.now-self.valley_pet[1] < 4:
            j = self.valley_pet[0]
            both = i != j
            if i != j and not (self.valley_beside(i) and self.valley_beside(j)):
                self.valley_pet_next = [i]
                return
        self.valley_pet_now(i)
        self.valley_pet_told = self.valley_beside(i)
        if self.valley_pet_told:  # else when it has come to them
            self.valley_pet_say(i, both)

    def valley_pet_say(self, i, both=False):
        """The friend reads it too, unless it still comes to them. With both hands on it other words: the same ones again
        looked as if the second stroke had been lost."""
        for j in self.witnesses(i):
            if j not in self.valley_pet_next:
                self.notice(j, PET_BOTH if both else PET_JOINED)

    def valley_pet_turns(self):
        """Who waits for it is asked nothing yet, nor is the one before them: both questions come together."""
        stroked = self.valley_pet and self.now-self.valley_pet[1] < 4
        self.valley_pet_next = [i for i in self.valley_pet_next if i in self.valley_here() and not (
            stroked and self.valley_pet_told and self.valley_beside(i))]  # it sits beside both
        if not self.valley_pet_next:
            return
        self.valley_ask = [None if since is None else self.now for since in self.valley_ask]
        if not stroked:
            self.valley_pet_now(self.valley_pet_next.pop(0))
            self.valley_pet_told = False

    def valley_move(self, phase, dt):
        granny, fox, walls = self.valley_granny, self.valley_fox, self.valley_walls()
        granny.moving = fox.moving = False
        nearest = min(self.valley_here(), key=lambda i: dist(self.players[i]['pos'], granny.pos))
        face = self.players[nearest]['pos']
        if phase in ('ruin', 'rest'):
            if phase == 'ruin':
                self.valley_pet_turns()
            if phase == 'ruin' and self.valley_pet and self.now-self.valley_pet[1] < 4:
                # being petted, so it stays; it comes first when it is not beside them yet
                seat, since = self.valley_pet
                at = self.players[seat]['pos']
                x, y = cell(at)
                beside = [q for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1)) if clear(center(*q), VALLEY, walls)]
                far = self.valley_pet_far and not (fox.goal in beside and fox.there()) or dist(fox.pos, at) > BESIDE
                self.valley_pet_far = bool(far and beside and seat in self.valley_here() and self.now-self.valley_pet_at < 8)
                if self.valley_pet_far:
                    self.valley_pet_told = False  # said when it is there, also when they walked on meanwhile
                    if fox.goal not in beside:
                        fox.go(min(beside, key=lambda q: dist(center(*q), fox.pos)), walls)
                    self.valley_step(fox, 130*dt, must=True)
                    self.valley_pet = (seat, self.now)
                    # They are asked when it has been stroked.
                    self.valley_ask = [None if since is None else self.now for since in self.valley_ask]
                    return
                if not self.valley_pet_told and seat in self.valley_here():
                    self.valley_pet_told = True
                    self.valley_pet_say(seat)
                return fox.turn(*at)
            seat = next((i for i in self.valley_here() if self.panel[i]
                         and self.panel[i][0] == DAWN), None)
            if seat is not None:
                # Walks up, sits down and waits to be petted.
                x, y = cell(self.players[seat]['pos'])
                beside = [q for q in ((x+1, y), (x-1, y), (x, y+1), (x, y-1))
                          if clear(center(*q), VALLEY, walls)]
                if beside and fox.goal not in beside:
                    fox.go(beside[0], walls)
                self.valley_step(fox, 84*dt, must=True)
                if fox.there():
                    fox.turn(*self.players[seat]['pos'])
                self.valley_stays = self.now+STAYS_BESIDE
                return
            if phase == 'ruin' and self.now < self.valley_stays:
                # However that page was closed, it does not leave the same moment, and nobody has other news yet.
                self.valley_calm = max(self.valley_calm, self.now+STAYS_BESIDE)
                return
            fox.go(FOX_GRAVE, walls)
            self.valley_step(fox, 64*dt, must=True)
            if fox.there():
                fox.turn(*center(*VILLAGE['grave']))
            return
        if phase == 'fading':
            return
        if phase in ('choice', 'farewell'):
            if phase == 'choice' and self.valley_talking(GRAVE_TALK) is not None:
                return  # her words at the grave were the last clue: she finishes them there
            granny.go(MOUTH, walls)
            fox.go(FOX_MOUTH, walls)
            self.valley_step(granny, 52*dt, must=True)
            self.valley_step(fox, 84*dt, must=True)
            for a in (granny, fox):
                if a.there():
                    a.turn(*face)
            return
        seat = self.valley_talking(GRANNY, GRAVE_TALK, STAY)
        if seat is not None:
            granny.turn(*self.players[seat]['pos'])
            return self.valley_heel(dt, walls)
        if phase == 'kept':
            granny.go(TRACK_STAND, walls)
            self.valley_step(granny, 46*dt, must=True)
            if granny.there():
                granny.turn(*face)
                for i in self.valley_here():
                    if (SENT not in self.seen[i] and self.valley_free(i)
                        and dist(self.players[i]['pos'], granny.pos) < 90):
                        self.tell_team(i, SENT, self.valley_free,
                                       lambda j, _: self.valley_tell(j, SEND))
            return self.valley_heel(dt, walls)
        if called(self):  # the guest at the long table (valley_guest.py)
            granny.go(SERVES, walls)
            self.valley_step(granny, 70*dt, must=True)
            if granny.there():
                granny.turn(*center(*SEAT))
            self.valley_wait = self.now+2
            fox.go(GUEST_FOX, walls)
            self.valley_step(fox, 80*dt)
            if fox.there():
                fox.turn(*center(*SEAT))
            return
        leads = phase == 'odd' and SEEN_WELL in self.flags
        if phase == 'live':
            if MET not in self.flags:
                granny.go(MOUTH, walls)
                self.valley_step(granny, 34*dt, must=True)
                if granny.there():
                    granny.turn(*face)
                return self.valley_heel(dt, walls)
            stops = STROLL
        else:
            stops = (FIELD, GRAVE_STAND)
            if leads and granny.goal != GRAVE_STAND and self.valley_talking(WELL) is None:
                # Now they know: she goes to the grave, and they may follow her.
                self.valley_wait, self.valley_stop = 0, 1
                granny.go(GRAVE_STAND, walls)
                for i in self.valley_here():
                    self.notice(i, '绯婆婆提着花篮，慢慢往屋后的石阶走去了。')
            elif self.valley_come and granny.goal != GRAVE_STAND:
                self.valley_wait, self.valley_stop = 0, 0
            elif self.valley_come and granny.path and self.now-self.valley_come > COMES:
                granny.pos, granny.path = list(center(*GRAVE_STAND)), []
                fox.pos, fox.path, fox.goal = list(center(*FOX_GRAVE)), [], FOX_GRAVE
        if granny.there() and not granny.path:
            if granny.goal == GRAVE_STAND:
                granny.turn(*center(*VILLAGE['grave']))
                if (self.valley_come or leads) and fox.at(FOX_GRAVE):
                    for i in self.valley_here():
                        if (dist(self.players[i]['pos'], center(*VILLAGE['grave'])) <= 110
                            and self.valley_free(i)):
                            self.valley_meet_grave(i)
                            break
                    else:
                        if self.valley_talking(GRAVE) is None:
                            self.valley_come = 0
            if self.now >= self.valley_wait and not (leads and granny.goal == GRAVE_STAND):
                self.valley_stop = (self.valley_stop+1) % len(stops)
                granny.go(stops[self.valley_stop], walls)
                self.valley_wait = 0
        self.valley_step(granny, (62 if self.valley_come else 46 if leads else 34)*dt, must=bool(self.valley_come or leads))
        if granny.there() and not granny.path and not self.valley_wait:
            self.valley_wait = self.now+(7 if granny.goal == GRAVE_STAND else 4)
        self.valley_heel(dt, walls)

    def valley_heel(self, dt, walls):
        """Ninetales follows the old woman. At the grave it lies down and only follows a while
        after she left.
        """
        granny, fox = self.valley_granny, self.valley_fox
        if granny.goal == GRAVE_STAND and dist(granny.pos, center(*GRAVE_STAND)) < 90:
            fox.go(FOX_GRAVE, walls)
            self.valley_step(fox, 60*dt, must=True)  # the words at the grave are about it
            if fox.there():
                fox.turn(*center(*VILLAGE['grave']))
                self.valley_fox_wait = self.now+2.5
            return
        if self.now < self.valley_fox_wait:
            return
        gap = dist(fox.pos, granny.pos)
        if gap > 27:
            at = cell(granny.pos)
            if clear(center(*at), VALLEY, walls):
                fox.go(at, walls)
            if gap > 60:
                self.valley_step(fox, 80*dt)
            elif not self.valley_blocked(fox):
                fox.step(min(gap-25, 40*dt))
        else:
            fox.path, fox.goal = [], cell(fox.pos)
