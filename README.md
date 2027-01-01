# Wicked Allure - Spell Deck (Alpha)

A magic kit for **Wicked Island** (adult modding community): a **Spell Deck** with **14 spell sigils** (including the two **Effigy** transformation cards), **Pyromancy** spell leveling, the Graverobber greatsword, Warmage gear and a companion Fireball familiar. Built with the game's own systems - no new meshes, no new animation assets, no pak edits. Runtime-only UE4SS mod: everything lives in memory; uninstall by deleting the folder.

**Status: alpha (1.143.0-alpha).** Feedback very welcome - please include the log lines starting with `[WiAllure]` from `Wicked Island\WickedIsland\Binaries\Win64\ue4ss\UE4SS.log`.

**Mod page:** https://ayakamods.com/mods/wicked-allure-spell-deck.6664/ (also mirrored on the GitHub releases page below).

**Discord post:** https://discord.com/channels/949556158564298783/1587840375660220466 (Wicked Island modding forum, #nsfw-modding)

**Always get the newest zip here:** https://github.com/holt9999/wicked-allure/releases/latest

**Direct downloads (always the newest build):** SMM zip - https://github.com/holt9999/wicked-allure/releases/latest/download/WiAllure-smm.zip | manual zip - https://github.com/holt9999/wicked-allure/releases/latest/download/WiAllure-manual.zip

![Wicked Allure - Spell Deck](docs/screenshot-deck.png)

18+ only (made for an adult game; the mod itself adds no explicit assets).

## How the Spell Deck works

- Open the **Spell Deck** (an item - craft it at the Artificer's Bench or grab it from the cheat menu). Every spell shows as a card in your hand.
- **Drag a card onto a hotbar slot** -> its sigil is conjured into that slot. Select the slot to equip the sigil and **LEFT-CLICK to cast** (open-handed cast animation). If a drag lands in the wrong slot, click the card once and then click the hotbar slot for exact placement.
- **RIGHT-CLICK a utility card in the open deck** -> the first right-click raises the card above the rest of the hand, a second right-click casts it. The deck stays open and no hotbar slot is needed. Utility cards: **Feast, Veil, Mend, Return Home, Tentacle Bloom**. Combat spells (Fireball, Storm Bolt, Frost Bolt, Drain Life, Charm, Raise the Dead, the Effigies) and Flight stay hotbar-only.
- Drag a sigil back into your pack -> its card returns to the deck.

## What's in the pack

| Spell | What it does |
|---|---|
| **Fireball** | Fire burst that burns the target (~46/bolt, 3 bolts). |
| **Storm Bolt** | Lightning strike; stuns and sets off burns (~45/bolt). |
| **Frost Bolt** | Ice bolt that slows the target (~40/bolt). |
| **Drain Life** | Bleeding wound that heals you (~44/bolt + bleed lifesteal). |
| **Tentacle Bloom** | Grows a tentacle flower where you aim (10 s cooldown, max 3 out). Scene furniture - harmless. |
| **Raise the Dead** | Raises a fallen enemy as a temporary ally for 30 s. |
| **Charm** | Flips a living creature's faction to yours for 30 s - it turns on its own kind and fights at your side (same creature, look and HP kept). 3 s re-charm cooldown; if it dies the slot frees at once. |
| **Flight** | Lifts you into the air for 30 s; hold W and look up/down to climb or dive; cast again to land (20 s cooldown). |
| **Return Home** | Teleports you to your bed (at home) or to the area exit doorway (away from home). |
| **Feast** | Heals a burst (50 HP x your Level, 60 s cooldown) to you and nearby followers, and once per 35 min buff window serves a real feast: fills your hunger, clears tiredness, and grants Demon burger (+250 Max HP, +5 HP regen) and Deathbread (+60 Max Energy, +7 energy regen). While those buffs are active, casts only heal. |
| **Mend** | 4 hammer strikes (hammer-on-anvil sound); the repair lands once on the final strike: +50% max durability to every damaged item you carry (pack, hotbar, equipped). Walking away cancels it; 60 s cooldown. |
| **Veil** | Out of combat only: hide from sight and sound for up to 30 s and pacify enemies within 25 m. Unlocked chests can be looted unseen. Footstep dust shows where you are; breaks when hit, when you attack, cast another spell (Return Home is fine) or open a locked chest. |
| **Effigy: Young Isabelle** | Aim at a customized follower and left-click: calls Young Isabelle onto her (Isabell outfit, curated face/body/skin/eyes/hair, Isabell stature, collars hidden). Cast again to let the effigy fade. |
| **Effigy: Goddess** | Layers the Goddess's look over a follower (skin, glowing magenta eyes, hair, Velyra's jewellery pieces; keeps her own armour, hides her collars; adds Velyra's floating staff idle that steps aside for attacks and scenes; no aura particles). Cast again to dismiss. Yields to a Fleshmark/preset. |
| **Graverobber** (greatsword) | 25% chance on kill to Raise Dead on the enemy you just killed. |

**Effigy notes:** one effigy per follower (casting the other swaps them); remembered per follower for the session (follows her across area transitions); both effigies grant the follower **Velyra's armour base stats** (+255 Armor, +0.39 Evasion, +0.40 Move Speed) while active - only if she has no equipment bonuses from another mod (that gear wins and the effigy stats step aside).

**Pyromancy (spell leveling):** the **Tome of Pyromancy** (weight 0, added to your pack automatically) carries your spell XP inside the game's own save. Any spell cast = small XP (+40); any spell-related kill = bigger XP (+350) - spell hits, burn/bleed ticks, charmed-creature kills and raised-dead kills all count the same. Gains scale with the game's **Experience Multiplier** (cheat menu), and the rank curve matches vanilla skill levels (next rank at rank L = 2300 + (L-1)x300). Each rank adds +5% spell damage (up to +100%). Rank-up shows a hint on screen.

**Gear & followers**

- **Warmage gear** (Artificer's Bench): Top / Legs / Boots / Gloves - light mage clothing with Velyra-style stats (armor, evasion, move speed); equipping them shows the Mage outfit on your character.
- **Familiar**: your customized human follower fights with fire - every melee swing also looses a companion Fireball at the enemy she is fighting (single bolt, her own 22 base damage, ~1/s, 25 m, line of sight, never targets passive wildlife) and plays the staff cast animation; she still punches in melee.
- **Aim facing** (F7): while a spell is in hand your body faces the crosshair.

## Keys (compatibility toggles - normal play needs no keys)

- **F7** = aim facing ON/OFF (body faces the crosshair while a spell is in hand) - handy with body-facing / camera-lock mods
- **F10** = companion Fireballs ON/OFF (toggle off to keep your follower melee, e.g. a sword via Slave Outfit)
- Right-click a utility card in the open Spell Deck (raises it above the rest), right-click again to cast it (mouse action, not a keybind).

(Only F7 and F10 are bound; the old F4 / F6 dev keys were removed in v1.141. Isabell's look is the **Effigy: Young Isabelle** card.)

## Getting the items

- **Artificer's Bench**: craft the Spell Deck (Crystal x1, Black Steel Ingot x1, Resin x5, Cloth x5), the Graverobber greatsword and the Warmage gear. The fourteen spell sigils come from the Spell Deck itself - no recipes needed. The Tome of Pyromancy is added to your pack automatically.
- **Cheat menu**: search "Spell Deck", "Sigil" (e.g. "Sigil Fireball"), "Effigy", "Graverobber" or "Warmage".

## Install

> **UE4SS 4.0.0+ is required - and it is NOT included in the mod zips.** WiAllure is a pure UE4SS Lua mod; the zips only contain the `WiAllure` mod folder. If WiAllure is your **only** mod, nothing else has installed UE4SS for you, so do this first:
>
> 1. Download UE4SS 4.0.0 (or newer 4.x) from https://github.com/UE4SS-RE/RE4-UE4SS/releases
> 2. Extract it into `...\Steam\steamapps\common\Wicked Island\WickedIsland\Binaries\Win64\` so that `dwmapi.dll` sits next to `WickedIsland-Win64-Shipping.exe` and the `ue4ss\` folder is beside them.
> 3. Launch the game once - `WickedIsland\Binaries\Win64\ue4ss\UE4SS.log` should appear and start with `UE4SS - v4.0.0` (older UE4SS such as 3.0.1 is not supported).
>
> Slate Mod Manager only deploys mod folders, it does not install UE4SS - if SMM warns **"Possible missing UE4SS loader"**, this is the step that is missing.

### Slate Mod Manager (recommended)

1. Download `WiAllure-1.143.0-alpha-smm.zip` from the Releases page.
2. Open Slate Mod Manager, click **Import mod** (or drag the ZIP in).
3. Switch the **Wicked Allure** card on and click **Launch modded**.

### Manual

1. Download `WiAllure-1.143.0-alpha-manual.zip` and extract it into your main Wicked Island folder (`...\Steam\steamapps\common\Wicked Island\`), so that `WickedIsland\Binaries\Win64\ue4ss\Mods\WiAllure\` ends up under the game folder.
2. Make sure UE4SS 4.0.0+ is installed and running (see the note above - the mod ships its own `enabled.txt`, not UE4SS).
3. Uninstall: delete the `WiAllure` folder.

**Requirements:** Wicked Island (tested on the v1.0 / UE 5.8 build, including the Dec 29 2026 update), **UE4SS 4.0.0 (not bundled - see the note at the top of Install)**: tested on the official 4.0.0 release and on the 4.0.0 Experimental build.
This is a standalone build - don't run another copy of this mod at the same time.

## Known quirks (alpha)

- Raise the Dead allies are dismissed when you change areas; Charm ends (faction restored) when you change areas.
- Charm: the creature's faction is flipped to yours for 30 s - it fights your enemies and they fight it; when the charm ends its faction is restored (it can turn hostile again), with a 3 s re-charm cooldown. Charmed creatures are friendly to you (your own attacks don't hurt them) - intended.
- Saving and reloading while a Raise the Dead ally is active can leave its servant token in your pack.
- Feast: sleeping in a bed clears the food buffs and resets Feast's cooldown, so the next Feast serves a full feast again without waiting out the 35-minute window.
- Mend runs standing (sit-down animation parked).
- Spell Deck: left-click a card, then left-click the hotbar slot you want its sigil in - the slot must be empty. (Dragging a card onto the hotbar can land in a neighbouring slot - the rectangle is estimated.) Don't rearrange the cards while the deck is open - that can cause issues.
- Goddess effigy: no locomotion anims yet (she floats in idle pose while moving) and followers in the breeding station / on benches can't be targeted (vanilla can't target bench thralls either) - both parked for animation/pak work.
- Pyromancy: the Tome of Pyromancy is auto-granted if missing; its XP lives in its Charges inside your save. It works from the pack, hotbar or equipment slots; duplicate Tomes across containers merge into one on load (highest XP kept). If a save has more than one Tome (e.g. from the hot-fix test builds), the mod collapses them on load into one fresh Tome carrying the highest Charges value (your XP) and logs it.
- Harvest is not part of this release (parked for later).

## Notes

- **Runtime only:** no pak/asset edits, no new adult assets, no disk writes (Pyromancy progress lives in the Tome item inside the game's own save). Everything is applied in memory when the game starts; restart (or delete the folder) to undo.
- **AI note:** built with AI as a coding and log-analysis assistant. Design, decisions and in-game testing are the author's.
- **Credits:** Wicked Island by RawDarkness; UE4SS by the UE4SS team; thanks to the Wicked Island modding community (Slate Mod Manager by NineSlates, AyakaMods) for the modding groundwork.

## License

MIT - see [LICENSE](LICENSE).
