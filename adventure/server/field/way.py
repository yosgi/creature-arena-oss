"""On the way to the next goal ("go now" in the journal): what the friend chats about with others does not
stop it, and after a talk of the story it goes on by itself. So it does outside the door of a room."""
from world.regions import OUTDOORS

# What a trainer does while reading: none of it means going somewhere else.
READING = {'here', 'heard', 'dismiss', 'resolve', 'pledge', 'ok'}


class Way:
    """Mixed into Field."""

    def init_way(self):
        self.on_way = [None, None]  # where they were going: goal, region, and whether a talk stopped them

    def way_goal(self, i):
        goal = self.travel_view(i)['goal']
        return goal and (goal['id'], goal['z'])

    def note_way(self, i):
        self.on_way[i] = dict(goal=self.way_goal(i), region=self.players[i]['region'], stopped=False)

    def walks_past(self, j, i):
        """Whether j is on the way and what i hears or decides now is nothing to do with them."""
        key, ticket = self.panel[i]
        return bool(self.on_way[j]) and not self.joint(i) and not (
            self.for_both(key) and self.says_once(i, key, ticket))

    def tick_way(self):
        for i, way in enumerate(self.on_way):
            if not way:
                continue
            z = self.players[i]['region']
            if z != way['region'] and way['region'] >= OUTDOORS:
                way.update(region=z, stopped=True)  # out of the room: on from here
            if z != way['region'] or self.fights[i] or self.results[i]:
                self.on_way[i] = None
            elif self.panel[i]:
                way['stopped'] = True
            elif self.walk_to[i] or self.paths[i]:
                way['stopped'] = False
            elif not way['stopped']:
                self.on_way[i] = None  # they are there, or stopped
            elif self.hands_free(i) and not self.owes(i) and self.can_read(i):
                self.on_way[i] = None
                if self.way_goal(i) == way['goal'] and (step := self.goal_way(i)):  # not when the story now leads elsewhere
                    self.note_way(i)
                    self.carry_on(i, *step)

    def carry_on(self, i, action, value):
        """The same as pressing it, except that nobody pressed anything."""
        way, pressed = self.on_way[i], self.pressed_at[i]
        self.act(i, action, value)
        self.on_way[i], self.pressed_at[i] = way, pressed
