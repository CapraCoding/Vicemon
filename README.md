![Vicemon](images/cover.png)

# Vicemon

**English** | [Português](README.pt-BR.md)

**[Download the latest version](../../releases/latest)**

---
☕ **[BUY ME A COFFEE](https://buymeacoffee.com/marcelohcoe)**

If you enjoy Vicemon, you can buy me a coffee to support my work. It is optional: the mod is free, always will be, and donating unlocks nothing extra.

---

**Vicemon (beta): find, catch and battle creatures across Leonida.**

Vicemon is a free, original creature game that runs inside GTA VI. The animals that already live in Leonida are the wild creatures: each one has a name, a type, a level and health. You carry yours in the Lume Jar: aim, throw, and it comes out where the jar lands. Hit an animal and a turn-based battle starts, with the world slowed almost to a stop around you.

### Features

- **The Lume Jar.** Hold the throw button to see the arc and where the jar will land. The arc turns green and names the creature when you are about to hit one. Attack to call yours back.
- **Turn-based battles.** Up to four moves per creature, four types (Neon, Storm, Mangrove and Wild), accuracy, boosts, experience and levels.
- **Creature wheel.** Hold left or right with the jar in hand, point at a portrait and let go. A quick press still goes to the next one.
- **Catching.** Weaken a wild creature and throw an empty jar. The chance is shown before you try. The creature turns into light and is drawn into the glass, then it stays or breaks free.
- **The wild answers back.** Shots, punches and cars take from a wild creature's health before the battle, which makes it easier to catch. The animals react the way they always do in the game. If one dies, the catch is lost.
- **Info in the world.** Name, level and health show over your creatures and the animals near you.
- **Phone app.** A collection with health, stats and moves, a diary of every creature, and a guide to the types with their moves, strengths and weaknesses. The diary remembers where you saw each creature and can mark the nearest place on your map. Settings turn the name, level and health shown over creatures on or off.
- **Six original creatures** to start: Glimbo, Velumbra, Trovorn, Galerion, Lodrake and Cocorra.
- **Make your own.** Creatures and moves are plain JSON. Pick an animal that is already in the game, add a picture, set the stats, the moves and how hard it is to catch. The mod reads the file when the game starts.
- **English and Portuguese**, following the language of your game.
- **Story-safe.** The jar goes away during missions. Animals that belong to missions or to other mods can't be battled.

### This is a beta

Expect rough edges. Known limits:

- Creatures use animals the game already has. New 3D models are not supported.
- The world runs at 5% speed in battle, so the animals' legs barely move.
- The aiming arc knows the ground, low walls, people and animals, but not tall walls.

### Help is welcome

Bug reports, ideas, translations, creature packs, art and code are all welcome. When you report a bug, say what you were doing and attach `vise.log`.

Vicemon is free and always will be. It is a fan-made mod, not affiliated with or endorsed by Rockstar Games or Take-Two Interactive. All creatures, names, moves, texts and art are original.

**Credits:** VISE and its UI kit (MIT), phone-kit by dazacode (MIT), Roboto (Apache 2.0), animal names from DurtyFree/gta-vi-data-dumps.

| Battle | Choose a move |
|:---:|:---:|
| ![Battle](images/battle.jpg) | ![Choose a move](images/battle-menu.jpg) |

| Creature wheel | Name, level and health in the world | Aim |
|:---:|:---:|:---:|
| ![Creature wheel](images/wheel.jpg) | ![A wild Trovorn](images/tags.jpg) | ![Aim](images/aim.jpg) |

### The app

![Every page of the Vicemon app](images/app.png)

## Installation and controls

### You need

- GTA VI, build 1.0.2.1.
- [VISE](https://github.com/letilav0/VISE) with the `vise-luau.asi` plugin in the `plugins` folder. Made and tested with VISE 1.2.1 on Suspect.
- This line in `vise.ini`:

  ```ini
  enable_luau_watch = true
  ```

### Install

1. Back up your save.
2. Extract the zip.
3. Copy the `scripts` folder into the folder that holds `vise.ini`.
4. If Windows asks to replace `world_nav.luau` or `npc_director.luau`, keep the ones you have. They are VISE libraries that other mods may use.
5. Start the game and load your story save.

### Play

| Action | Controller | Keyboard and mouse |
|---|---|---|
| Take out or put away the Lume Jar | LB / L1 + D-pad down | K |
| Aim, then let go to throw | Hold X / Square | Hold X |
| Aim, then attack to throw | LT / L2, then RT / R2 | Right click, then left click |
| Call your creature back | RT / R2 | Left click |
| Next or previous creature | D-pad left / right | Left / right arrows |
| Creature wheel | Hold D-pad left / right, point with the right stick, let go (LT / RT: page) | Hold left / right arrow, point with W A S D, let go (Q / E: page) |

The app is on the phone's home screen. With many apps installed, press down on the bottom row to reach the next page. K, or LB / L1 + D-pad down, also opens it while the phone is out.

**Add your own creatures:** edit `scripts/.data/vicemon_custom.json`. `vicemon_base.json` shows the format.

**Update:** copy the new `scripts` folder over the old one, but keep your own `vicemon_custom.json`. Your collection is in `scripts/.data/vicemon.json`.

**Uninstall:** delete the files and folders that start with `vicemon` in `scripts`, `scripts/lib` and `scripts/.data`.

## Creature file

A full example for `vicemon_custom.json`:

```json
{
  "moves": [
    { "id": "bico_turbo", "name": "Bico Turbo", "type": "storm", "power": 55, "accuracy": 92 }
  ],
  "regions": [
    { "id": "minha_praia", "x": -3066, "y": -3686, "radius": 400 }
  ],
  "creatures": [
    {
      "id": "patonauta",
      "name": "Patonauta",
      "model": "crb_duck_pekinamerican_m_00",
      "image": "patonauta.png",
      "type": "storm",
      "color": [255, 220, 90],
      "hp": 55, "attack": 52, "defense": 45, "speed": 66,
      "capture_difficulty": 4,
      "moves": [
        { "level": 1, "move": "scuffle" },
        { "level": 4, "move": "bico_turbo" }
      ],
      "spawn": { "regions": ["minha_praia"], "time": "day", "chance": 25, "level_min": 2, "level_max": 6 }
    }
  ]
}
```

`model` is the name of an animal the game already has (the list is in `scripts/lib/vicemon_animals.luau`). `image` is a square PNG in `scripts/vicemon_ui`. `type` is `neon`, `storm`, `mangrove` or `wild`. `capture_difficulty` goes from 1 (easy) to 10. `matches` is a list of name starts, like `["crb_duck_"]`: every animal whose name starts that way becomes this creature. With the jar in hand, F7 shows the x and y of where you stand, for your own regions. A mistake in one creature leaves only that creature out; `vise.log` says why.

**Wild creatures made by the mod** are off for now, so that every wild one is an animal of the game with its own movement. To turn them on, add `"settings": [{ "id": "main", "create_wild": true }]` to `vicemon_custom.json`. Only then do `regions`, `time` and `chance` count, and `when_hurt` (`fight` or `flee`) decides what they do when you hurt them.

## Contributing

Open an issue for bugs and ideas, or a pull request for code, translations (`scripts/lib/vicemon_text.luau`) and creatures (`scripts/.data/vicemon_base.json`). Creatures, names and art must be your own original work.

## License

[MIT](LICENSE). Third-party licenses are in [licenses](licenses).
