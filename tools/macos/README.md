# macOS app

The app for Apple Silicon and Intel, with macOS 13 or later recommended. The app
opens on the story's title page, a WebKit window that runs the bundled adventure. "Battle Arena" there
opens the Godot program inside the bundle (`Contents/Helpers/Arena.app`) in place of that window, and
"Back to Home" in the arena returns. Closing either window ends the app. In the app's menu ⌘1 plays
locally, ⌘2 online, ⌘3 with two players on one screen, and ⌘4 opens the arena. Online battles, the online adventure and the move gallery need a network connection.

The arena uses the project's normal desktop save folder. The local adventure saves to
`~/Library/Application Support/Rumblefield/Adventure` and runs on a loopback server that the app
manages. Room credentials live in the app's own WebKit store, which belongs to
its bundle identifier (never change it), separate from Safari and Chrome, so
continue a room started in a browser in that browser.

## Building

You need Godot 4.7.2 with the matching macOS and Web export templates, the Apple Command Line Tools,
and the universal Python 3.11 from Python.org (OpenSSL 1.1) with the packages of
`adventure/requirements.txt`. In the project root run:

```sh
bash tools/macos/build.sh
```

- `ADVENTURE_SITE` is the address of the online adventure. It must end in `/prologue/` and defaults to
  `http://127.0.0.1:8080/prologue/`; use https for any other host. The browser link uses `site_url`
  in `data/client_config.json`.
- `ALLOW_STAND_INS=1` builds without the [art package](../../README.md#play). Otherwise a missing sprite
  stops the build.
- `MACOS_TEMPLATE` may point to a downloaded `macos.zip` of the same Godot version.

The build uses the files of the working tree and stops when something there is not committed, so the commit in
the file name tells what is inside. (Ignored files, such as the art package, are not checked.) The result is in `build/macos/<version>-<commit>-<build time>/`. It has a local ad-hoc signature, without a
Developer ID or notarisation, so macOS blocks a downloaded copy the first time. Try to open it once,
then choose Open Anyway under System Settings, Privacy & Security.

`Contents/Resources/Licences` holds the credits and licences of everything inside the app. The menu item
致谢与许可 (Credits and licences) shows them.

<!-- not in the repository: macos.zip -->

## Checking

This unpacks the ZIP into its own folder, checks architectures and signatures, starts the arena,
enters a practice battle and saves screenshots:

```sh
bash tools/macos/check.sh build/macos/<build folder>/Rumblefield-macOS-universal.zip
```

This switches between the home page and the arena in a copy of the app with its own identifier and
save folders, and checks that nothing keeps running afterwards:

```sh
bash tools/macos/check_arena.sh "build/macos/<build folder>/Pokémon Rumblefield.app"
```

This checks the online adventure's home page with isolated web storage, without joining a room:

```sh
bash tools/macos/check_adventure.sh
```
