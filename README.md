# Wicked Allure - Spell Deck (Alpha)

A magic kit for **Wicked Island** (adult modding community): a **Spell Deck** with **12 spell sigils**, the Graverobber greatsword, Warmage gear and a companion Fireball Familiar. Built with the game's own systems - no new meshes, no new animation assets, no pak edits. Runtime-only UE4SS mod: everything lives in memory; uninstall by deleting the folder.

**Status: alpha (1.93.0-alpha).** Feedback very welcome - please include the log lines starting with `[WiAllure]` from `Wicked Island\WickedIsland\Binaries\Win64\ue4ss\UE4SS.log`.

**Mod page:** https://ayakamods.com/mods/wicked-allure-spell-deck.6664/ (also mirrored on the GitHub releases page below).

**Discord post:** https://discord.com/channels/949556158564298783/1587840375660220466 (Wicked Island modding forum, #nsfw-modding)

![Wicked Allure - Spell Deck](docs/screenshot-deck.png)

18+ only (made for an adult game; the mod itself adds no explicit assets).

## How the Spell Deck works

- Open the **Spell Deck** (an item - craft it at the Artificer's Bench or grab it from the cheat menu). Every spell you own shows as a card in your hand.
- **Drag a card onto a hotbar slot** -> its sigil is conjured into that slot. Select the slot to equip the sigil and **LEFT-CLICK to cast** (open-handed cast animation).
- **RIGHT-CLICK a utility card in the open deck** -> casts that spell straight from the deck. The deck stays open and no hotbar slot is needed. Utility cards: **Feast, Veil, Mend, Return Home, Tentacle Bloom**. Combat spells (Fireball, Storm Bolt, Frost Bolt, Drain Life, Charm, Raise the Dead) and Flight stay hotbar-only.
- Drag a sigil back into your pack -> its card returns to the deck.

## What's in the pack

| Spell | What it does |
|---|---|
| **Fireball** | Fire burst that burns the target. |
| **Storm Bolt** | Lightning strike; stuns and sets off burns. |
| **Frost Bolt** | Ice bolt that slows the target. |
| **Drain Life** | Bleeding wound that heals you. |
| **Tentacle Bloom** | Grows a tentacle flower where you aim (10 s cooldown, max 3 out). |
| **Raise the Dead** | Raises a fallen enemy as a temporary ally for 30 s. |
| **Charm** | Flips a living creature's faction to yours for 30 s - it turns on its own kind and fights at your side (same creature, look and HP kept). 3 s re-charm cooldown; if it dies the slot frees at once. |
| **Flight** | Lifts you into the air for 30 s; hold W and look up/down to climb or dive; cast again to land (20 s cooldown). |
| **Return Home** | Teleports you to your bed (at home) or to the nearest area exit (away from home). |
| **Feast** | Heals a burst (50 HP x your Level, 60 s cooldown) to you and nearby followers, and once per 35 min buff window serves a real feast: fills your hunger, clears tiredness, and grants Demon burger (+250 Max HP, +5 HP regen) and Deathbread (+60 Max Energy, +7 energy regen). While those buffs are active, casts only heal. |
| **Mend** | 4 hammer strikes (hammer-on-anvil sound); the repair lands once on the final strike: +50% max durability to every damaged item you carry (pack, hotbar, equipped). Walking away cancels it; 60 s cooldown. |
| **Veil** | Out of combat only: hide from sight and sound for up to 30 s and pacify enemies within 25 m. Unlocked chests can be looted unseen. Footstep dust shows where you are; breaks when hit, when you attack, cast another spell (Return Home is fine) or open a locked chest. |
| **Graverobber** (greatsword) | 25% chance on kill to Raise Dead on the enemy you just killed. |

**Gear & followers**

- **Warmage gear** (Artificer's Bench): Top / Legs / Boots / Gloves - light mage clothing with Velyra-style stats (armor, evasion, move speed); equipping them shows the Mage outfit on your character.
- **Familiar** (F10 ON/OFF): your human follower casts a companion Fireball at enemies in sight.
- **Aim facing** (F7 ON/OFF): while a spell is in hand your body faces the crosshair.
- **Isabell look** (F6 ON/OFF): your customized-slave human followers are dressed as Isabell (Mage top/legs/boots + hair); purely cosmetic, yields to real gear.

## Hotkeys

- **F7** = aim facing ON/OFF
- **F6** = Isabell look ON/OFF
- **F10** = Familiar companion Fireball ON/OFF

(Right-click on a utility card in the open Spell Deck casts it - a mouse action, not a keybind.)

## Getting the items

- **Artificer's Bench**: craft the Spell Deck (Crystal x1, Black Steel Ingot x1, Resin x5, Cloth x5), the Graverobber greatsword and the Warmage gear. The twelve spell sigils come from the Spell Deck itself - no recipes needed.
- **Cheat menu**: search "Spell Deck", "Sigil" (e.g. "Sigil Fireball"), "Graverobber" or "Warmage".

## Install

### Slate Mod Manager (recommended)

1. Download `WiAllure-1.93.0-alpha-smm.zip` from the Releases page.
2. Open Slate Mod Manager, click **Import mod** (or drag the ZIP in).
3. Switch the **Wicked Allure** card on and click **Launch modded**.

### Manual

1. Download `WiAllure-1.93.0-alpha-manual.zip` and extract it into your main Wicked Island folder (`...\Steam\steamapps\common\Wicked Island\`), so that `WickedIsland\Binaries\Win64\ue4ss\Mods\WiAllure\` ends up under the game folder.
2. Make sure UE4SS is installed and running (the mod ships its own `enabled.txt`).
3. Uninstall: delete the `WiAllure` folder.

**Requirements:** Wicked Island (tested on the v1.0 / UE 5.8 build, including the Dec 29 2026 update), UE4SS 4.0.0+.
This is a standalone build - don't run another copy of this mod at the same time.

## Known quirks (alpha)

- Raise the Dead allies are dismissed when you change areas; Charm ends (faction restored) when you change areas.
- Charm: the creature's faction is flipped to yours for 30 s - it fights your enemies and they fight it; when the charm ends its faction is restored (it can turn hostile again), with a 3 s re-charm cooldown. If the charmed creature dies the charm ends at once and you can charm another right away. Charmed creatures are friendly to you (your own attacks don't hurt them) - that's intended.
- Saving and reloading while a Raise the Dead ally is active can leave its servant token in your pack.
- Feast: sleeping in a bed clears the food buffs (Demon burger / Deathbread) and resets Feast's cooldown, so the next Feast serves a full feast again without waiting out the 35-minute window.
- Mend runs standing (the sit-down animation is parked for now).
- Veil is out of combat only; breaks when hit, when you attack, cast another spell (Return Home is fine) or open a locked chest.
- Flight has no cast swing animation, so it fires after a short (~0.55 s) fallback.
- Harvest is not part of this release (parked for later).

## Notes

- **Runtime only:** no pak/asset edits, no new adult assets, no disk writes. Everything is applied in memory when the game starts; restart (or delete the folder) to undo.
- **AI note:** built with AI as a coding and log-analysis assistant. Design, decisions and in-game testing are the author's.
- **Credits:** Wicked Island by RawDarkness; UE4SS by the UE4SS team; thanks to the Wicked Island modding community (Slate Mod Manager by NineSlates, AyakaMods) for the modding groundwork.

## License

MIT - see [LICENSE](LICENSE).
