# Move VFX and audio pass

This pass changes presentation only. It does not change damage, cooldowns, hit
areas, targeting, or the three Earthquake damage pulses.

| Move / effect | Visual sequence | Sound |
| --- | --- | --- |
| Surf | Advance a directional wave during windup; water impact on resolution | Bubble cue, splash |
| Rock Slide | Stagger falling rocks during windup; impact debris on resolution | Earth cast, short earth impact |
| Earthquake | One jagged ground pulse for each `ultimate_pulse` event | Earth cast, one capped sound per pulse |
| Solar Beam, Hyper Beam | Charged cast; layered beam with moving core and terminal ring at impact | Magic charge, short laser |
| Blizzard | Persistent ice storm at impact | Magic charge, ice crack |
| Psychic | Converging, rotating pressure rings at target | Psychic magic cue |
| Leech Seed | Reverse-flowing tether from target to caster | Drain cue |
| Petal Dance | Rotating pink storm over the target, alongside existing leaf sprites | Higher-pitched magic cue |
| Bubble Beam | Five curved visual bubbles over the real four-shot gameplay burst | Bubble cue, splash on hit |

`data/moves_canon.json` does not currently contain Hyper Beam, Blizzard, or
Leech Seed as playable moves. Their profiles are ready for future learnsets. To
make the same improvements visible now, Icy Wind and the ice ultimate use the
storm treatment, and Bulbasaur's existing `leech_drain` identity event gets the
reverse-flowing tether and drain sound.

All custom shapes use the existing `EffectLayer` cap and no new VFX textures.
Sound clips are limited by per-cue spacing and concurrent-voice counts. The
long earth and drain source clips are stopped with a short fade for mobile
combat. See `assets/audio/moves/README.md` for sources and licensing.
