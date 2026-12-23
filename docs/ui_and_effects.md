# Screens and effects

The game is built for a phone held upright. The base size is 720 × 1280 and scales to the window.

## Battle HUD

`scripts/ui/battle_hud.gd` draws the whole HUD in one control and handles input. The `hud_*.gd` files
next to it hold layout, cards, dragging, events and the result screen.

A player drags a card to its target:

| Card | Target |
| --- | --- |
| Swap, partner | A benched creature in the target strip |
| Shield, evolve | The own active creature. In 2v2 a shield may also go to the teammate's |
| Signature | A point in the arena |

Letting go anywhere else returns the card. All targets are within reach of the thumb that holds the
card. A target that cannot be used stays visible and shows the reason.

Rules for changes:

- The HUD never changes the battle. It emits `card_play_requested`.
- Legal targets come from `sim.card_targets`. Do not repeat the rules in the HUD.
- Font sizes are checked in physical pixels. Text wraps, then shrinks to `MIN_FONT_PX`, then is cut.
- Text is stored as a key with parameters and resolved while drawing, so a language change works at once.
- Scrollable lists use `scripts/ui_kit/touch_list.gd`, which tells a tap from a scroll.

`scripts/ui/pad_battle_hud.gd` is the variant for gamepads and shared screens. Each kind of card has a
fixed button.

## Arena

`scripts/view/arena_view.gd` draws the battlefield. It describes its node order and lists its helper
modules at the top. Each viewer sees the own team at the bottom: positions are turned, sprites and text
are not.

Online, the view smooths positions between snapshots. Damage numbers, names and countdowns are drawn
in screen space and avoid each other.

Colour is never the only sign. Each role has its own badge shape, dangerous zones have a dashed
outline, and egg tiers have stars.

## Move effects

A move names an effect profile in `data/vfx_profiles.json`. A profile combines simple drawn shapes for
up to five phases:

| Phase | Shows |
| --- | --- |
| `cast` | Windup |
| `travel` | Projectile: shape, trail and size. Moves without one may draw a `beam` |
| `impact` | Hit |
| `aura` | A status on the target, while it lasts |
| `low` | The part that remains when effects are reduced |

`scripts/view/vfx_library.gd` looks for the move's `vfx_profile`, then a profile with the move's name,
then a default for its kind, then one for its type. A missing profile never causes an error. The file
itself lists all shapes with their parameters. Moves of the same type need different outlines; a test
in `tests/view/test_view_arena.gd` compares them.

Sprite effects add to the drawn shapes. `scripts/view/asset_vfx.gd` chooses them by what the move does
first (attack, boost, weaken, heal, guard) and by its type second. Add a rule there instead of naming
single creatures. The atlases are described in `assets/effects/layered/catalog.json`. Some may not be
redistributed and are missing from this repository; the drawn shapes then stand alone. See the
[asset inventory](../assets/ASSETS.md).

When many units are on screen, the view draws fewer particles (`set_effect_density`). At a low density
only the `low` shapes remain. Warnings, danger zones and damage numbers always stay, because players act
on them. Players have no setting for this yet.

Strong hits freeze the picture for a moment. This affects only the view's clock. The battle goes on,
and rapid hits do not add up to a long freeze.

## Adventure client

The browser client draws the story world itself on a canvas and uses the Godot view only for battles.
Trainers, houses and props are drawn by code in `adventure/web/`. See the
[adventure guide](../adventure/README.md#code).
