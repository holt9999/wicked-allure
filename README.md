# Wicked Allure — Basic Magic (Alpha)

A small spell pack for **Wicked Island** (adult modding community). Eight spells and one sword, built with the game's own systems — no new meshes, no new animation assets, no pak edits. Runtime-only UE4SS mod: everything lives in memory, uninstall by deleting the folder.

**Status: alpha (v0.36.0-alpha).** Feedback very welcome — please include the log lines starting with `[WiAllure]` from `Wicked Island\WickedIsland\Binaries\Win64\ue4ss\UE4SS.log`.

18+ only (contains adult-game content references; the mod itself adds no explicit assets).

## What's in the pack

| Item | What it does |
|---|---|
| **Fireball** | Fire burst; applies Burn (stacks). |
| **Storm Bolt** | Fast lightning burst; staggers and sets off Burn. |
| **Frost Bolt** | Ice burst; slows the target. |
| **Drain Life** | Bleeding burst; heals you for part of the damage. |
| **Tentacle Bloom** | Grows a tentacle flower where you aim (10 s cooldown, max 3 out). |
| **Raise the Dead** | Raises a fallen follower-capable creature at your aim as a temporary ally for 30 s. |
| **Charm** | Charms a living follower-capable creature at your aim as a temporary ally for 30 s (werewolf, satyr, minotaur, ...). |
| **Flight** | 30 s of flight; hold W and look up/down to climb or dive, LeftShift to sprint, LeftCtrl to descend; cast again to land (20 s cooldown). |
| **Graverobber** (greatsword) | 25% chance on kill to Raise Dead on the enemy you just killed. |

**How casting works:** the spells are items in your pack. Equip one and **left-click** to cast — your character casts open-handed using the normal attack animation (the item's mesh is hidden while held/stowed; drop it on the ground to see the staff mesh). Projectile spells fire a 3-bolt burst per swing.

- **Temporary allies** (Raise the Dead / Charm) stay through dialogue and adult scenes; their 30 s timer only runs during normal play.
- **The game's Aluring Staff scene ability works on raised and charmed creatures too.**
- The vanilla Aluring Staff and Fleshmark Staff are untouched.

## Getting the items

- **Artificer's Bench** (the accessory bench): recipes for all eight spells and Graverobber. Accessory-tier materials: `Crystal ×1, Black Steel Ingot ×1, Resin ×5` + a themed reagent (e.g. Fireball: Brimstone ×5; Storm Bolt: Copper ×5; Frost Bolt: Blue Flowers ×5; Drain Life: Deathroot ×5; Tentacle Bloom: Mushroom ×5; Raise the Dead: Herbs ×5; Flight: Cloth ×5; Charm: Red Flowers ×5). Graverobber: Crystal ×1, Black Steel Ingot ×4, Resin ×5, Iron Ingot ×8.
- **Cheat menu**: search the spell name ("Fireball", "Tentacle Bloom", "Charm", ...) or "Graverobber".

## Install

### Slate Mod Manager (recommended)

1. Download `WiAllure-0.36.0-alpha-smm.zip` from the Releases page.
2. Open Slate Mod Manager, click **Import mod** (or drag the ZIP in).
3. Switch the **Wicked Allure** card on and click **Launch modded**.

### Manual

1. Download `WiAllure-0.36.0-alpha-manual.zip` and extract it into your main Wicked Island folder (`...\Steam\steamapps\common\Wicked Island\`), so that `WickedIsland\Binaries\Win64\ue4ss\Mods\WiAllure\` ends up under the game folder.
2. Make sure UE4SS is installed and loading (the mod has its `enabled.txt`).
3. Uninstall: delete the `WiAllure` folder.

**Requirements:** Wicked Island (tested on the Nov 2026 v1.0 / UE 5.8 build), UE4SS 4.0.0+.

**Do not run the full `WiMagicTest` / `WiEditorPatch` mods at the same time** — this is its own build and uses the same item row names.

## Known quirks (alpha)

- **Save while a temporary ally is active:** if you save and reload during Charm/Raise the ally's servant token can stay in your inventory as a permanent one. Single-player—decide for yourself whether that's a feature.
- **Non-follower NPCs** (named townsfolk, wererats, ...) say "cannot be charmed" — Charm only works on creature types that have a follower bond in the game (werewolf, werebear, wereboar, satyr, minotaur, troll, ogre, drake, nightmare, reaper, archdemon, dragon).
- **Flight** has no cast animation, so it fires after the short fallback delay (~0.55 s) instead of syncing to a swing.
- While rolling/moving during a cast the character is turned toward your aim automatically; edge cases around dodge-rolling may still feel slightly off.

## Notes

- **Runtime only:** no pak/asset edits, no new adult assets, no disk writes. Everything is applied in memory when the game starts; restart (or delete the folder) to undo.
- **AI note:** built with AI as a coding and log-analysis assistant. Design, decisions and in-game testing are the author's.
- **Credits:** Wicked Island by RawDarkness; UE4SS by the UE4SS team; thanks to the Wicked Island modding community (Slate Mod Manager by NineSlates, AyakaMods) for the modding groundwork.

## License

MIT — see [LICENSE](LICENSE).
