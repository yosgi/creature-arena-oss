# Contributing

English | [简体中文](CONTRIBUTING.zh-CN.md)

Creature Arena is a world that its fans build together. Think of the story as a long cartoon: many
short episodes, by many people, in one shared world. You can help without writing code.

## Ways to join

| You want to | Do this | Coding |
| --- | --- | --- |
| Suggest an episode | Fill in the [episode idea form](../../issues/new?template=episode_idea.yml) | None |
| Suggest a creature or a move | Fill in the [creature idea form](../../issues/new?template=creature_idea.yml) | None |
| Report something broken | Fill in the [bug form](../../issues/new?template=bug_report.yml) | None |
| Correct or translate text | Edit the text and open a pull request | None |
| Add a creature with its moves | Write one data file: [Adding a creature](docs/adding_creatures.md) | Little |
| Draw or compose | Attach it to an idea, or open a pull request | None |
| Write an episode | Write one Python module: [Writing an episode](adventure/docs/episodes.md) | Some |
| Write a post for the website, or improve it | Two short Markdown files, or a page: [Website](site/README.md) | None or some |
| Improve the game itself | Read [the code style](docs/code_style.md), then open a pull request | Yes |

If an idea is chosen and someone else builds it, your name is credited with it.

## From idea to episode

1. **Idea.** Post it with the form. One or two paragraphs are enough: who, where, what goes wrong,
   how it ends.
2. **Talk.** Others add to it. A maintainer checks that it fits the world and says what is missing.
3. **Accepted.** The idea gets the label `accepted`. Anyone can now say that they want to build it.
4. **Build.** One pull request, with tests. Small steps are welcome: places and people first, a
   battle or a puzzle later.
5. **Review.** Someone who did not write it plays it and reads the code.
6. **Release.** The episode is in the game and in the update log.

## What fits the world

- The tone is warm. Something can be sad, strange or a little scary, but players should feel better
  at the end, and children play too.
- Characters are remembered for what they do, more than for long speeches. Give the player something
  to do with their hands.
- An episode stands alone. A player who missed the others can follow it.
- It must work alone, with two players on one screen and with a friend online.
- Do not change what earlier episodes established without talking to people first.

Not accepted: hateful or sexual content, graphic violence, advertising, real people, and anything
that asks players for money or personal data.

## Rights

Only contribute what you made or may share.

- **Code, data and text** you contribute are released under the [MIT licence](LICENSE).
- **Art and audio** you contribute are released under
  [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/), unless you name another licence
  that allows sharing in this project.
- **Do not add** ripped sprites, official artwork, music or sounds from games or shows.
- **Say so if you used an AI tool** for art, audio or text, and which one.
- Name the author and the licence of every file in the same pull request.

This is an unofficial, non-commercial fan project. Pokémon names and characters belong to their
owners, and contributing gives nobody rights to them. We prefer original creatures.

## Sending a pull request

1. Fork the repository and create a branch from `main`.
2. Follow the [setup steps](README.md#play).
3. Keep it to one thing: one creature, one episode or one fix.
4. Run the checks for what you changed:

   | Changed | Run |
   | --- | --- |
   | A creature pack | `python3 tools/check_creatures.py` |
   | Story adventure | `tools/ci/test_adventure.sh` |
   | Auto-battler or server | `tools/ci/run_tests.sh` |

5. Describe what a player will notice. Add a screenshot or a short clip if something looks different.

The checks also run on GitHub. Tests that need the Pokémon sprites are skipped when the art package
is not available, so a maintainer runs those before merging.

A reviewer who did not write the change must approve it. They mark each remark as *blocking* or
*optional*. Save files and network messages of existing players must keep working.

Please be kind: the [code of conduct](CODE_OF_CONDUCT.md) applies everywhere in this project.
