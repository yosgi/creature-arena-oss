# Moves per family: family -> [(form, [small move 1, small move 2], signature, partner skill) per
# stage]. Names are PokeAPI api_ids; the generator checks that they are legal, including inherited
# moves.

BATCH1 = ["magnemite", "growlithe", "ponyta", "sandshrew", "machop", "abra", "clefairy", "gastly",
          "geodude", "shellder", "krabby", "doduo", "oddish", "psyduck"]

FAMILIES = {
    "bulbasaur": [
        ("bulbasaur", ["razor-leaf", "synthesis"], "solar-beam", "sleep-powder"),
        ("ivysaur", ["seed-bomb", "synthesis"], "solar-beam", "grassy-terrain"),
        ("venusaur", ["petal-blizzard", "synthesis"], "frenzy-plant", "grassy-terrain"),
    ],
    "charmander": [
        ("charmander", ["scratch", "ember"], "flamethrower", "flame-charge"),
        ("charmeleon", ["fire-fang", "dragon-breath"], "flamethrower", "flame-charge"),
        ("charizard", ["dragon-claw", "air-slash"], "heat-wave", "fly"),
    ],
    "squirtle": [
        ("squirtle", ["water-gun", "withdraw"], "hydro-pump", "rapid-spin"),
        ("wartortle", ["aqua-tail", "protect"], "hydro-pump", "rapid-spin"),
        ("blastoise", ["aqua-tail", "protect"], "hydro-cannon", "wave-crash"),
    ],
    "caterpie": [
        ("caterpie", ["tackle", "string-shot"], "bug-bite", "string-shot"),
        ("metapod", ["tackle", "harden"], "bug-bite", "string-shot"),
        ("butterfree", ["confusion", "sleep-powder"], "bug-buzz", "tailwind"),
    ],
    "weedle": [
        ("weedle", ["poison-sting", "string-shot"], "bug-bite", "string-shot"),
        ("kakuna", ["poison-sting", "harden"], "bug-bite", "string-shot"),
        ("beedrill", ["poison-jab", "focus-energy"], "x-scissor", "pin-missile"),
    ],
    "pidgey": [
        ("pidgey", ["gust", "quick-attack"], "twister", "feather-dance"),
        ("pidgeotto", ["gust", "roost"], "twister", "feather-dance"),
        ("pidgeot", ["air-slash", "roost"], "hurricane", "tailwind"),
    ],
    "rattata": [
        ("rattata", ["quick-attack", "focus-energy"], "super-fang", "take-down"),
        ("raticate", ["crunch", "swords-dance"], "super-fang", "sucker-punch"),
    ],
    "spearow": [
        ("spearow", ["peck", "leer"], "drill-peck", "aerial-ace"),
        ("fearow", ["drill-run", "focus-energy"], "drill-peck", "aerial-ace"),
    ],
    "ekans": [
        ("ekans", ["bite", "glare"], "sludge-bomb", "acid-spray"),
        ("arbok", ["crunch", "glare"], "gunk-shot", "acid-spray"),
    ],
    "pikachu": [
        ("pikachu", ["thunder-shock", "thunder-wave"], "discharge", "electroweb"),
        ("raichu", ["thunderbolt", "agility"], "thunder", "wild-charge"),
    ],
    "sandshrew": [
        ("sandshrew", ["slash", "swords-dance"], "earthquake", "rollout"),
        ("sandslash", ["crush-claw", "swords-dance"], "earthquake", "rapid-spin"),
    ],
    "nidoran-f": [
        ("nidoran-f", ["poison-sting", "tail-whip"], "sludge-bomb", "helping-hand"),
        ("nidorina", ["double-kick", "tail-whip"], "sludge-bomb", "helping-hand"),
        ("nidoqueen", ["superpower", "toxic"], "earth-power", "helping-hand"),
    ],
    "nidoran-m": [
        ("nidoran-m", ["horn-attack", "focus-energy"], "earth-power", "fury-attack"),
        ("nidorino", ["poison-jab", "focus-energy"], "earth-power", "fury-attack"),
        ("nidoking", ["megahorn", "focus-energy"], "earthquake", "fury-attack"),
    ],
    "clefairy": [
        ("clefairy", ["disarming-voice", "moonlight"], "moonblast", "follow-me"),
        ("clefable", ["dazzling-gleam", "moonlight"], "moonblast", "life-dew"),
    ],
    "vulpix": [
        ("vulpix", ["ember", "will-o-wisp"], "flamethrower", "incinerate"),
        ("ninetales", ["fire-spin", "nasty-plot"], "overheat", "incinerate"),
    ],
    "jigglypuff": [
        ("jigglypuff", ["echoed-voice", "sing"], "hyper-voice", "charm"),
        ("wigglytuff", ["dazzling-gleam", "sing"], "play-rough", "helping-hand"),
    ],
    "zubat": [
        ("zubat", ["air-cutter", "poison-fang"], "venoshock", "quick-guard"),
        ("golbat", ["air-slash", "poison-fang"], "venoshock", "quick-guard"),
    ],
    "oddish": [
        ("oddish", ["acid", "moonlight"], "petal-dance", "poison-powder"),
        ("gloom", ["acid", "stun-spore"], "petal-dance", "pollen-puff"),
        ("vileplume", ["petal-blizzard", "moonlight"], "moonblast", "pollen-puff"),
    ],
    "paras": [
        ("paras", ["grass-knot", "stun-spore"], "x-scissor", "aromatherapy"),
        ("parasect", ["energy-ball", "spore"], "x-scissor", "rage-powder"),
    ],
    "venonat": [
        ("venonat", ["confusion", "poison-powder"], "psychic", "struggle-bug"),
        ("venomoth", ["air-slash", "quiver-dance"], "bug-buzz", "struggle-bug"),
    ],
    "diglett": [
        ("diglett", ["scratch", "mud-slap"], "earthquake", "dig"),
        ("dugtrio", ["night-slash", "mud-slap"], "earthquake", "sand-tomb"),
    ],
    "meowth": [
        ("meowth", ["fake-out", "pay-day"], "play-rough", "u-turn"),
        ("persian", ["slash", "nasty-plot"], "power-gem", "u-turn"),
    ],
    "psyduck": [
        ("psyduck", ["confusion", "fury-swipes"], "hydro-pump", "rain-dance"),
        ("golduck", ["water-pulse", "aqua-jet"], "hydro-pump", "rain-dance"),
    ],
    "mankey": [
        ("mankey", ["fury-swipes", "focus-energy"], "close-combat", "u-turn"),
        ("primeape", ["low-kick", "bulk-up"], "rage-fist", "u-turn"),
    ],
    "growlithe": [
        ("growlithe", ["fire-fang", "howl"], "flamethrower", "helping-hand"),
        ("arcanine", ["extreme-speed", "howl"], "flare-blitz", "wild-charge"),
    ],
    "poliwag": [
        ("poliwag", ["bubble-beam", "hypnosis"], "surf", "rain-dance"),
        ("poliwhirl", ["body-slam", "hypnosis"], "surf", "rain-dance"),
        ("poliwrath", ["circle-throw", "bulk-up"], "dynamic-punch", "waterfall"),
    ],
    "abra": [
        ("abra", ["confusion", "calm-mind"], "psychic", "reflect"),
        ("kadabra", ["psybeam", "recover"], "psychic", "reflect"),
        ("alakazam", ["psyshock", "recover"], "future-sight", "light-screen"),
    ],
    "machop": [
        ("machop", ["low-kick", "focus-energy"], "cross-chop", "revenge"),
        ("machoke", ["vital-throw", "focus-energy"], "cross-chop", "revenge"),
        ("machamp", ["strength", "bulk-up"], "dynamic-punch", "wide-guard"),
    ],
    "bellsprout": [
        ("bellsprout", ["acid", "vine-whip"], "power-whip", "bullet-seed"),
        ("weepinbell", ["acid", "synthesis"], "power-whip", "sleep-powder"),
        ("victreebel", ["razor-leaf", "synthesis"], "leaf-storm", "sleep-powder"),
    ],
    "tentacool": [
        ("tentacool", ["water-pulse", "acid-armor"], "sludge-wave", "acid-spray"),
        ("tentacruel", ["bubble-beam", "acid-armor"], "hydro-pump", "acid-spray"),
    ],
    "geodude": [
        ("geodude", ["rock-throw", "defense-curl"], "rock-slide", "rollout"),
        ("graveler", ["smack-down", "rock-polish"], "earthquake", "rollout"),
        ("golem", ["heavy-slam", "rock-polish"], "stone-edge", "rock-blast"),
    ],
    "ponyta": [
        ("ponyta", ["flame-wheel", "agility"], "fire-blast", "flame-charge"),
        ("rapidash", ["smart-strike", "agility"], "inferno", "take-down"),
    ],
    "slowpoke": [
        ("slowpoke", ["headbutt", "slack-off"], "psychic", "heal-pulse"),
        ("slowbro", ["zen-headbutt", "slack-off"], "surf", "heal-pulse"),
    ],
    "magnemite": [
        ("magnemite", ["electro-ball", "thunder-wave"], "zap-cannon", "light-screen"),
        ("magneton", ["flash-cannon", "thunder-wave"], "zap-cannon", "tri-attack"),
    ],
    "farfetchd": [
        ("farfetchd", ["leaf-blade", "swords-dance"], "brave-bird", "aerial-ace"),
    ],
    "doduo": [
        ("doduo", ["pluck", "agility"], "thrash", "double-hit"),
        ("dodrio", ["pluck", "swords-dance"], "thrash", "tri-attack"),
    ],
    "seel": [
        ("seel", ["headbutt", "icy-wind"], "aurora-beam", "aqua-ring"),
        ("dewgong", ["aqua-jet", "icy-wind"], "ice-beam", "aqua-ring"),
    ],
    "grimer": [
        ("grimer", ["sludge", "harden"], "sludge-bomb", "poison-gas"),
        ("muk", ["poison-jab", "acid-armor"], "gunk-shot", "poison-gas"),
    ],
    "shellder": [
        ("shellder", ["ice-shard", "protect"], "ice-beam", "icicle-spear"),
        ("cloyster", ["razor-shell", "protect"], "icicle-crash", "icicle-spear"),
    ],
    "gastly": [
        ("gastly", ["night-shade", "hypnosis"], "dark-pulse", "sucker-punch"),
        ("haunter", ["hex", "hypnosis"], "dark-pulse", "sucker-punch"),
        ("gengar", ["shadow-ball", "hypnosis"], "sludge-wave", "will-o-wisp"),
    ],
    "onix": [
        ("onix", ["slam", "rock-polish"], "rock-slide", "sand-tomb"),
    ],
    "drowzee": [
        ("drowzee", ["confusion", "hypnosis"], "psychic", "light-screen"),
        ("hypno", ["psybeam", "hypnosis"], "future-sight", "light-screen"),
    ],
    "krabby": [
        ("krabby", ["metal-claw", "protect"], "crabhammer", "mud-shot"),
        ("kingler", ["hammer-arm", "swords-dance"], "crabhammer", "wide-guard"),
    ],
    "voltorb": [
        ("voltorb", ["charge-beam", "eerie-impulse"], "discharge", "rollout"),
    ],
}

# Forms whose legal moves are only melee or status get a melee role in roster_001_100.json.
ROLE_FIXES = {
    "caterpie": {1: ("melee", 72)},
    "spearow": {1: ("melee", 72), 2: ("melee", 72)},
}

# First 30 moves: all four classes, the main types and the six sample mechanics.
BATCH1_MOVES = [
    "agility", "swords-dance", "focus-energy", "thunder-wave", "protect", "recover",
    "electro-ball", "zap-cannon", "flamethrower", "fire-fang", "flame-charge", "hydro-pump",
    "confusion", "acid", "petal-dance", "moonlight", "moonblast", "slash", "earthquake", "low-kick",
    "cross-chop", "psybeam", "hypnosis", "night-shade", "rock-throw", "ice-shard", "light-screen",
    "pluck", "metal-claw", "crabhammer",
]
