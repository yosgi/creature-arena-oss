# Writing an episode

An episode is one story of the adventure: some places on the map, what people say there, what
changes afterwards, and what is saved. Each story is a Python module in `server/stories/` that ends
with one record:

```python
EPISODE = Episode('name', ...)
```

`server/stories/registry.py` lists the records. The shared code (places, panels, battles, signposts,
saves, the main loop) asks the registry, so a new story needs its own module and one line in the
registry. A few rules of the first stories are [called directly](#what-the-interface-does-not-cover).

## A small complete example

<!-- not in the repository: server/stories/kite_seller.py, tests/test_kite_seller.py -->

`server/stories/kite_seller.py`:

```python
"""A kite seller on the windmill meadow gives each trainer one ball."""
from stories.episode import Episode
from world.regions import Z

MEADOW = Z('windmill_meadow')
SELLER = 'kite_seller'
GIFT = 'kite_gift'  # noted per trainer once the ball was taken
CARDS = {
    SELLER: dict(name='风筝摊主', look=5, zone=MEADOW, line='风大的时候，线要松一点。',
                 moments=[('kite_met', '在草原上看他放了一次风筝。')]),
}


def register(places):
    # key, zone, column, row, name, kind; more arguments: form, level and battle settings
    places.spot(SELLER, MEADOW, 30, 30, '风筝摊', 'story', trainer=5)


def visible(field, key):
    return not field.life.night(field.now)


def panel(field, i, key, ticket):
    if GIFT in field.seen[i]:
        text, buttons = '「拿好线，别回头看我。」', []
    else:
        text, buttons = '「第一次来？这个送你。」', [['take', '收下精灵球']]
    return dict(ticket=ticket, id=key, title='风筝摊主', text=text, buttons=buttons, form='', level=0)


def resolve(field, i, key, command):
    # A button can arrive twice (a double press, a resend), so check before giving anything.
    if command != 'take' or GIFT in field.seen[i]:
        return
    field.seen[i][GIFT] = '1'
    field.flags['kite_met'] = '1'
    bag = field.life.bags[i]
    bag['balls'] = min(30, bag['balls']+1)
    field.record(i, '风筝摊主送了一个精灵球。')
    field.want_save = True
    field.inspect(i, key)  # show the panel again with its new text


EPISODE = Episode(
    'kite_seller',
    register=register,
    places=frozenset({SELLER}),
    talks=frozenset({SELLER}),
    visible=visible,
    panel=panel,
    resolve=resolve,
    cards=CARDS)
```

In `server/stories/registry.py`, import the module and append it to the end of `EPISODES`.

Then write `tests/test_kite_seller.py` and run:

```
tools/ci/test_adventure.sh test_kite_seller test_layout test_story_audio test_people
```

`test_layout` checks that every place can be reached and does not cover something else.

## The state a story works with

| Name | Meaning |
| --- | --- |
| `field.flags` | dict shared by both trainers, saved. Use it for everything that happened in the world. |
| `field.seen[i]` | dict of one trainer, saved. Use it for what this trainer did or read. Opening a panel already notes the key of the place here. |
| `field.players[i]` | zone (`region`), position and look of a trainer, saved. |
| `field.books[i]`, `field.party[i]` | all partners of a trainer, and the indexes of the team. |
| `field.life` | clock, money, bags and residents: `life.night(now)`, `life.hour(now)`, `life.coins[i]`, `life.bags[i]`. |
| `field.now` | seconds of game time. Never use the wall clock. |
| `field.solo` | one human player; seat 1 is then the AI companion. |

Useful methods: `notice(i, text)` shows a short line, `record(i, text)` writes to the journal,
`inspect(i, key)` opens the panel of a nearby place, `tide_open(i, key)` opens a talk that has no
place, `request(i, key, together)` starts the battle of a place, `add_mon(i, member)` gives a
partner. Set `field.want_save = True` after something the player must not lose.

Write texts in Chinese where you use them. A text with a name or number in it is written
`say('{name}听到了动静！', name=FORMS[key])` with `from i18n import say`. Afterwards run
`python3 adventure/tools/translations.py sync` and commit the files it changes. Writing a story in
English and everything about translation: [translating.md](translating.md).

A flag needs no save code. Flags and keys end up in save files, so never rename one that was
released.

A story with much state or many methods can put them into a class and pass it as `rules`; `Field`
then inherits from it. Give all its methods and attributes one prefix (`fog_`, `north_`), because all
stories share one object. Hooks should then call the method, as in
`tick=lambda f, dt: f.tick_fog()`.

## Every field of the record

Everything except `name` is optional. `i` is a seat (0 or 1), `z` a region index, `key` a place or a
talk. Two stories may not claim the same key in `places` or `talks`: the server refuses to start.

**Places and talks**

| Field | Purpose |
| --- | --- |
| `register(places)` | Add places with `places.spot(...)` and texts to the tables of `world/places.py`: `DETAIL` (text of a battle), `CLUES`, `SETTLED` and `VERBS` (clues), `AFTER` (line after a win), `STEPS` (clues to find before a challenge opens), `HELP` (flags that make a battle calmer), `GYM_DIALOGUE`, `gym_staff(...)`. |
| `places` | Keys of `SPOTS` whose place hooks below belong to this story. |
| `talks` | Keys whose whole panel this story writes. A talk may have no place on the map. |
| `panels` | `{talk without a place: zone}`, sent to the browser with the static data. |
| `visible(f, key)` | Whether the place exists now; `None` leaves it to the common rules. |
| `visible_to(f, i, key)` | Hide a visible place from one trainer. |
| `point(f, point)` | Change the copy of the place sent to the browser, or return `None` to hide it. With this hook, a finished clue only disappears if the hook returns `None` (see `f.settled`). |
| `extra_points(f, z)`, `actions_here(f, i, z)` | More places, for both trainers or for one. |
| `legends` | `{key: f -> bool}`: when a legend of this story is there. |
| `visit(f, i, key, spot)` | The trainer chose the place. `True`: handled, do not walk there. |
| `touch(f, i, key)` | The trainer stands there. `True`: handled, open no panel. |
| `open(f, i, key)`, `opened(f, i, key)` | Open the panel in the story's own way; run after the common code opened it. |
| `dismiss(f, i)` | A panel is about to close without a choice. |
| `once` | `{talk: Once()}`: the talks that are told only once, see below. |
| `again` | `{talk: why}`: talks the story opens by itself whose words the player can hear again. |
| `told` | `{name: (f, i) -> bool}`: who has heard a long talk, for old saves, see "Long talks". |

**Talks told only once**

A story writes down that a talk was told and then opens it, or the other way round. If the connection
of the reader breaks at that moment, nobody would read it any more. List such a talk in `once`:

```python
once={
    LETTER: Once(),
    CALL: Once(still=lambda f, i: DONE not in f.flags),
},
again={SELLER: 'she says it whenever she is asked'},
```

It comes back from its first line when the trainer is there again and has no battle, no scene and no
other page open. Only the page opens again: write gifts, flags and journal lines before you open it, or
in `resolve` and `dismiss`, never in `panel`. A friend who still reads goes on, and one who has read it
is not called. On another map it waits until they are back on its own. It does not come back after the
trainer closed it.

With two players such a talk is for both, and each reads it once (`server/field/both.py`). Open it with
`f.tide_open(i, key)` as always. It may not be open right after that: when the friend looks at a result,
reads something else, fishes or has a menu open, it waits for them, for a minute at most. So do not use
`f.panel[i]` right after it, and before the next step of a story ask `f.attends(i, key)` (open, or about
to open on this map) or `f.owes(i)`. A friend who is elsewhere or offline reads it later alone. `seen`
keeps `once:<talk>` for whoever has read it, and the story cannot open it for them again by itself; the
trainer can, by pressing its place. A talk meant for one trainer only gets `both=False`.

Steps of a scene keep the same rule with `server/field/awake.py`: ask `waits_for(f, i)` before you wait for
the free hands of a trainer. Somebody offline, or who has pressed nothing for a minute, holds up nobody,
also with a menu or a result open. Nobody who is not there speaks: give their words to the other trainer or
to the narrator, and in an easter egg write `line('B', text, either=True)` where A may say it instead.

On one screen the card of a new partner comes first: a talk for both waits until neither card is open.

A talk is given up when its page fails, when it is open while a step of the room fails, or when it came
back five times without being closed: a save can always be opened.

The words of `f.tell`, `f.big` and `f.big_all` wait for a trainer who is away, but only in memory: after
a restart of the server they are gone. What the player must know also belongs in the journal
(`f.record`) or in a talk in `once`.

| Part of `Once` | Purpose |
| --- | --- |
| `still(f, i)` | `False` when the story went on or the person left, so that the words no longer fit. |
| `first(f, i, ticket)` | Whether this panel holds the words told once, for a talk that says something else later. |
| `ready(f, i)` | The panel is open again: restore what else it needs, such as the page of "talk more". |
| `both` | `False` for a talk that only one trainer is told, or where each has a part of their own. |
| `near(f, i)` | Whether this trainer is close enough to hear it. Until then it waits for them. |
| `mark` | The mark in `results` after which it opens. A save made at the result then keeps the talk. |
| `cast(f, i)` | Boxes in pixels of all who matter in it, see below. |

**Everybody in the picture**

A scene that matters names its cast, and `server/field/staging.py` does the rest, wherever the friend was:

```python
from world.boxes import creature, person

once={HOME: Once(cast=lambda f, i: [person(12, 8), creature(14, 9, 60, 50)])},  # cells; the size in pixels
```

It begins when both have their hands free (a result, a menu or a battle of the friend is waited for, a minute at
most). Whoever is too far away for one picture comes over at once, to a free place beside the others and never in
front of the cast. The page shows the cast and both trainers above the dialogue, in one picture without a line
through it, and puts a large partner away meanwhile. Return `None` once the people of the scene are gone: then the
talk is shown where its reader stands. The cast and two trainers must fit in 400 x 150 pixels; of something higher
only its head is counted. While a cast is shown, the story's own camera in `web/` is not asked.

A scene that runs by itself asks `seats = f.gather_scene('home', REGION, boxes)` in every step before it starts, and starts
with those seats as soon as there are any. While it runs, the hook `stage(f, i)` returns the boxes, afterwards
`None`.

`tests/test_unread_talks.py` reads the source of the stories and fails for a talk that a story opens by
itself and that is in neither table. It cannot see a talk the player opens at a place and that says
something else the next time; think of `first` there. If the person walks away afterwards, ask
`f.attends(i, key)`, or `f.reads(i, key)` to wait also for a trainer who is on another map.

A mark in `results` may also carry a number, such as how often the battle was lost
(`self.results[seat]['meadowLost'] = n`). The test then looks at what the hook of the mark opens. Write
the hook as a lambda with three arguments in `results`, or the test cannot tell.

**Long talks**

What matters is told in full to each trainer until they have heard it to its end, not once to the team.
Ask in `panel` with a name of your own; the hearing is counted for you:

```python
if self.told_long(i, 'farm_reply', ticket):
    return LONG_ROWS
return SHORT_ROWS
```

A talk counts as heard when its last page was on the trainer's own screen and it was then closed, with a
button or without. Closing it earlier does not count. Two who read along are counted one by one, since
one of them may read faster. All of it is told when the reader or the friend beside, who listens too, has
not heard it. That is settled when the panel opens: a friend who joins later does not change its words,
and hears all of it when asking for it.

- Whoever missed a clue is told it elsewhere: use the same name in another panel and put the clue in front
  of its text. Hearing it in one of them is enough.
- `f.told_long(i, name, ticket, *same)`: `same` names other talks in which one hears the same.
- `f.heard_long(i, name)`: whether this trainer has heard it, for conditions outside a panel. Do not read
  `told:` in `seen`: it is written a moment later. In `resolve` the talk just answered counts already.
- `f.tells_long(ticket)`: the names of what is told in full in this panel.

Set no flag that shortens the talk for the friend, and give rewards by a flag, never by `told_long`.

With `once` and `again`: when the connection breaks, also on the last page, the talk does not count as
heard. One in `once` comes back from its first line with all its words; one in `again` is told in full
when the trainer asks again. If only the long words are told once, write
`Once(first=lambda f, i, ticket: f.tells_long(ticket))`.

Old saves know nothing of such a talk, so it is told once more in full. If that would be wrong because
the team has long moved on, say who has heard it: `told={'farm_reply': lambda f, i: REPLY in f.flags}`.
It is asked once for each save and each trainer; for a step the team has done, both have heard it.

`tests/test_long_talks.py` has examples. A test that plays a talk has to report the last page as the
browser does: `f.act(i, 'heard', ticket)` before the button.

**Panels**

| Field | Purpose |
| --- | --- |
| `panel(f, i, key, ticket)` | The panel of a talk: `ticket, id, title, text, buttons, form, level`. `None` means the common panel. |
| `resolve(f, i, key, command)` | A button of a talk was pressed. Return `COMMON` to leave it to the common rules. |
| `beside` | Set to `True` when a button must only work while the trainer still stands there. |
| `gate(f, i, key, ticket)` | A panel shown instead of a battle panel, for example "not yet". |
| `clues(f, i, key, text, buttons, found)` | Text of a battle whose `STEPS` are still open. May append buttons. |
| `dress(f, i, panel)` | Last change to a common panel. |
| `solve(f, i, key, command)` | A clue was used. `True`: done here, otherwise the common note is written. |
| `commands` | `{button: (f, i, key)}` for extra buttons on common panels. |
| `shares` | `{place: flag}` for a partner who joins the team once: `f.join_team(i, key, ...)` gives one to every trainer and sets the flag. |
| `partners` | `{key: (form, level, zone)}` of a partner who joins this way and is not the one of its place. |
| `search(f, i, room)`, `talk(f, i, resident)` | `True` when the story answered for this room or resident. |

**Time and battles**

| Field | Purpose |
| --- | --- |
| `start(f)` | State of a new game. Also runs before a save is loaded. |
| `tick(f, dt)` | Every step. A step is 75 ms, or 25 ms on a LAN or direct connection, so measure time with `dt` and never count steps. Return true only while something moves that the browser must see at full rate. |
| `tick_first(f)` | Runs earlier in the step, before invitations and gym staff. |
| `refuses(f, i, key)` | `True` when this battle must not begin now. |
| `foes` | `{key: (f, site) -> site}` to change the opponents at the start of a battle. |
| `after_battle(f, trial, outcome)` | Runs after every battle at a place. Check `trial.site['id']` and that `outcome` is `'A'` (won). |
| `results` | `{mark: (f, i, value)}`: set `f.results[i][mark]` in `after_battle` to go on when the trainer closes the result. |

**Moving around**

| Field | Purpose |
| --- | --- |
| `walls(f, z)`, `wild_walls(f, z)` | Cells closed to trainers or to wild partners. |
| `opens(f)` | Outdoor zones that this story has revealed. |
| `shuts(f, gate)` | `True` while a door is closed: the browser shows neither its name nor a prompt. Use `bars` as well. |
| `bars(f, i, gate)` | `True` keeps the trainer on this side. |
| `crossed(f, i, origin, z)` | The trainer entered another zone. |
| `skip(f, i, action, value)` | Asked while `holds` keeps this trainer still. `True` when the input ended that scene. |
| `act(f, i, action, value)` | `True` when the story used up an input. |
| `holds`, `seated`, `busy` (`f, i`) | The trainer can do nothing; can act but not walk; must not be interrupted. |
| `playing` (`f`) | The regions, in a tuple, where a scene is still being watched, the gaps between its parts included; else something false. The news of an open road waits for it, and nothing wild attacks there. |
| `hands` (`f, i`) | Words while this trainer has both hands full, for a few seconds: no prompts, and nothing but walking away and menus works. Let go when they take a step. |
| `hush` (`f, i`) | `True`, or a sentence of the story's own, while this trainer takes part in a scene or watches it from near. Wild battles, balls, duels, invitations, races, meals and a new fishing line wait until it is over, and the buttons for wild battles are gone; what has already begun, such as reeling in a fish, is never refused. The friend cannot be pulled out of it: a talk of somebody else stays with them. Without this hook it holds for everybody in the regions of `playing`; give it when a friend on the same map may go on, or when something runs by itself without `playing`. Return it from the state of the scene, so that it always ends. An easter egg needs no hook, only the words `hush=` if it wants its own. `stories/scenes.py` lists what every action does meanwhile; a new action needs a place there. |
| `attends` (`f, i`) | The point `[x, y]` in pixels that this trainer handles, talks to or watches in a scene, or `None`. While it is given, their partner steps out of the way of it and of the faces, and follows again afterwards. Talks, places with a panel, easter eggs, fishing and things of `map_detail.PLAY` are known already; give it for actions of the story's own, such as feeding or writing. |
| `people` (`f, z`) | The points `[x, y]` in pixels of the people, or sleeping creatures, that this story draws itself and that stand, sit or sleep right now. Trainers walk round them and never stop inside them, unless that would close a way. Residents and places with a `trainer` look are known already. |
| `posts(f, resident)` | `True` when the story places this resident itself. |
| `away(f, i)` | Partners of trainer `i` on an errand, as indexes in the book: nobody can call, sort or release them until they are back. |
| `folk(first, hour, sky)` | More people for the map, numbered from `first`: objects like `Resident` in `activities/life.py` with `shown`, `z`, `pos`, `step(f, dt, held)` and `words(f, i)`. See `tide_folk.py`. |
| `calls_rain(f)` | The story wants rain where its trainers are. |

**What the browser sees**

| Field | Purpose |
| --- | --- |
| `view(f, i, z)` | Entries for `trip` in the view. Use a name of your own; the page has to know it. |
| `decorate(f, i, spots)` | Labels and marks of the places in sight. |
| `escort(f)` | `[look, seat]` of someone who walks along. |
| `eggs` | Small optional scenes for certain partners: a tuple of `Egg` records from `stories/eggs.py`. `tests/sample_egg.py` is a complete one. The server does not start with a name that nobody knows or can draw (`eggs.check`), and a mistake during a scene ends the scene, not the room. |
| `cards` | Memory cards of people, see `stories/people.py`. |

**Goals and saves**

| Field | Purpose |
| --- | --- |
| `goal(f, i, home)` | The next place, for trainers in this outdoor zone. The first story that answers wins. |
| `later_goal(f, i)` | The next place when nothing nearer is open. |
| `goal_location(f, i, key)` | Where that goal is, if it is not simply the place. |
| `goals_over` | `{goal: (f, i) -> bool}` when a win is not the end of a goal in `field/signs.py`. |
| `chapter`, `chapter_goals(f, i)` | A chapter's number and its open goals. |
| `save_key`, `save(f)`, `load(f, value)` | An entry of its own in the save file. `value` is `None` in older saves and may be damaged. |
| `migrate(f)`, `settle(f, save)` | Correct old flags; move old saves on after everything is loaded. |

## Rules

- Keep the order of `EPISODES`. A place moves aside for one registered earlier in the same zone, and
  the first goal wins. The old stories also share random numbers, so `TICK_ORDER` is fixed. A new
  story goes last.
- Draw random numbers from `field.rng` or `field.eco`, never from the module `random`.
- The browser sends requests, not facts. Check in `resolve` and `act` that the step is allowed, that
  it was not done before, and that the bag holds what is spent.
- Nobody should only watch. Give rewards to `f.team(i)`, tell news with `f.tell` or `f.big_all`, and
  small finds with `f.share`, which reaches a friend standing beside. A decision for both goes into
  `JOINT` (`field/dialogue.py`): both hold the same button. Add its key to `ALONE` when one trainer
  may decide while the friend is on another map.
- With two trainers, think of one who is offline or in another zone. In solo play seat 1 cannot
  press anything.
- An exception in `tick` closes the whole room, and players return to the last autosave. An
  exception in `view` is logged and freezes the screen of that seat only. Do not index with keys
  from a save.

## On the website

The [website](../../site/README.md) reads places, people and titles from the server, so it shows a new
story without extra work. A new place gets a drawn landscape at first. If you want a real picture, add
its camera position to `VIEWS` in `site/export/places.cjs` and run that script; this is optional.

## What the interface does not cover

All stories and three activities (`gyms`, `map_play` and `mounts`) are registered this way. Some
rules reach so deep into shared code that a hook would have only one user, so shared modules still
call them directly:

| Rule | Where it is called | Why |
| --- | --- | --- |
| Held days without balls (chapter 4: `ch4_holding`, `ch4_gain_balls`, `ch4_shop_ok`, `ch4_team_ok`, `ch4_request_ok`) | throwing, shop, team, rewards | They change what a ball is, in every place that gives or takes one. |
| The pair is separated in the woods (`fog_apart`, `fog_mask`) | invitations, items, view, `rooms/session.py` | Hides the whole view of the friend, not one entry of it. |
| Rival duels (`ch3_rival_away`, `ch5_partner_blocked`, `ch5_rival_team`) | `field/challenges.py` | They belong to the shared duel, which has no place on the map. |
| Roads at the lake (`lake_roads_open`) and past Snorlax (`road_ready`, `road_blocked`) | `field/roads.py`, `field/signs.py`, `field/trip.py` | The road rules depend on both at once. |
| Riding order (`tick_steeds`, `tick_reins`) | `activities/mounts.py` | They have to run inside the step of the mounts. |
| Opening of a new journey (`start_tide_story`) | `rooms/session.py` | Runs when the partner is chosen, not when the field is created. |
| Order of the main story after the lake (`STAGES` in `stories/story_order.py`) | `field/roads.py` through `opens` | One table says what must be over before the next zones open. A new main story adds its zones there. |
| Fixed goals of the main road (`GOALS`) | `field/signs.py` | One list keeps the order of the story readable. |

The browser side of a story (drawings, sounds, small scenes) lives in `web/` and is not part of this
record. A place of kind `story` with a person, a partner form or a clue needs no code there.
