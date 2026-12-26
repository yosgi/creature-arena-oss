# Website

The website of the project: update log, story, characters, Pokédex, moves, how to join in, and how the
code is built. A script reads the game and writes plain HTML files, in Chinese and English. No page is
kept by hand that the game can describe itself: names, numbers, episodes and people come from the same
files the game uses.

```sh
python3 -m pip install -r site/requirements.txt
python3 site/build.py --serve
```

Open <http://127.0.0.1:8870/>. The pages are in `build/site/web`. The script needs Godot, because the
battle core works out the final numbers of a creature; set `GODOT` if it is not in your `PATH`.
`--keep-dex` skips this step and uses the numbers of the last build.

Without the [art package](../README.md#play) the site shows placeholders instead of most creatures.

## Writing an update

Make a folder `site/content/updates/<date>-<short-name>/` with `zh.md` and `en.md`. The first line is the
title (`# Title`), the first paragraph is the summary in the list. Write for players: what is new, and
what they can do with it. Raw HTML is shown as text.

## Changing words, pages and pictures

| Path | Content |
| --- | --- |
| `text/` | Every word of the pages that the game does not have already. Both files hold the same keys |
| `templates/` | One template per page. `base.html` is the frame, `parts.html` holds shared pieces |
| `static/` | Style, scripts, icon, and pictures of the places. A place without one gets `place.svg` |
| `wiki/` | Reads the game and puts the pages together. `pages.py` lists all pages |
| `export/dex.gd` | Asks the battle core for the numbers |
| `export/places.cjs` | Takes the pictures of the places from the running story. Its first lines explain how |
| `tests/` | `python3 -m unittest discover -s site/tests` |

People are drawn in the browser by the story's own code (`adventure/web/trainer_art.js`), so new clothes
in the game show up here too.

## Settings

What is empty in `site.json` is left out of the pages.

| Setting | Meaning |
| --- | --- |
| `url` | Public address of the site, for the feed and the site map |
| `repository` | Address on GitHub, for the links to the source and the forms |
| `art` | Address of the art package, for the installation steps |
| `play.mac` | Where to download the macOS app |
| `play.battle`, `play.adventure` | Addresses of the running games |
| `comments` | IDs from [giscus.app](https://giscus.app/). Comments are kept in the discussions of the repository |

The auto-battler can live on the site itself, because solo play needs no server:

```sh
mkdir -p build/site/game
godot --headless --path . --export-release "Web (Cloudflare Pages)" build/site/game/index.html
python3 site/build.py --game build/site/game
```

The story adventure always needs its Python server.

## Publishing

`.github/workflows/site.yml` builds the site for GitHub Pages after every change on `main`, once the
tests of the site pass. It stays off
until the repository variable `PUBLISH_SITE` is `true`. In the repository settings, choose "GitHub
Actions" as the source of Pages.
