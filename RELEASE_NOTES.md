# Wicked Allure - v1.143.0-alpha (Effigies + Pyromancy)

## What's new in v1.143.0-alpha (since v1.93.0-alpha)

- **Constant asset names (v1.143):** every release now ships `WiAllure-smm.zip` and `WiAllure-manual.zip`, so the direct links `https://github.com/holt9999/wicked-allure/releases/latest/download/WiAllure-smm.zip` (and `-manual.zip`) always download the newest build - one click, no release page hunting (now used in the Discord OP).
- **Docs (v1.142):** Spell Deck right-click on a utility card is a two-step: the first right-click raises the card above the rest of the hand, a second right-click casts it (READMEs + Discord OP corrected).
- **Tome on hotbar fix (v1.141):** the Tome of Pyromancy is now found and updated in your backpack, hotbar or equipment slots - dragging it onto the hotbar no longer makes the mod think it is missing and auto-grant a duplicate Tome; duplicates across containers merge into one fresh Tome on load (highest XP kept).
- **Keys cleanup (v1.141):** F4 (native-ranged override) and F6 (Isabell-look probe) are no longer bound. F7 (aim facing) and F10 (companion Fireballs) stay as compatibility toggles - F7 for body-facing / camera-lock mods, F10 to keep a follower melee (e.g. a Slave Outfit sword). The Effigy: Young Isabelle card replaces the old F6 look toggle.
- **Tome of Pyromancy duplicate cleanup (v1.140):** if a save ends up with more than one Tome (e.g. from the hot-fix test builds), the mod collapses them on load into a single fresh Tome carrying the highest Charges value (your XP) and logs it - no more stray zero-XP spares.
- **Docs (v1.140):** Spell Deck usage notes - left-click a card, then left-click an EMPTY hotbar slot; don't rearrange the cards while the deck is open.
- **Warmage armour equip fix #2 - the real cause (v1.139):** the Warmage pieces showed no stats and could not be right-clicked / dragged into the equipment slots when running the **official UE4SS 4.0.0 release** (the build most players install). Root cause: on that build, assigning a whole struct from a Lua table drops nested arrays - the item tag container's `GameplayTags` ended up empty, so the game did not classify the item as equipment (no `Equipment: Body`, no stat lines, no Equip button). The patch writer now sets struct fields one by one on the existing struct and assigns it back. Verified on the official UE4SS 4.0.0 release: the Warmage set shows `Equipment: Body` + Armor/Evasion/Move Speed and equips normally. (Experimental 4.0.0 build supported too.)
- **Docs - UE4SS install (v1.138):** the Install sections now explain how to install UE4SS 4.0.0+ when WiAllure is your only mod (the zips ship the mod folder only; Slate Mod Manager does not install UE4SS, and its "Possible missing UE4SS loader" warning means the loader is missing).
- **Effigy spells (2 new sigils, 14 total):**
  - **Effigy: Young Isabelle** - aim at a customized follower and left-click to call Young Isabelle onto her (Isabell outfit, preset face/body/skin/eyes/hair, Isabell stature, slave collars hidden). Cast again to let the effigy fade.
  - **Effigy: Goddess** - layers the Goddess's look (skin, glowing magenta eyes, hair `SK_FHairA10`, Velyra's jewellery pieces) over the follower while keeping her own armor; hides her collars; grants Velyra's floating staff idle (`ABP_Godess` idle played as a slot montage on her own anim BP) that steps aside for attacks and scenes so combat/cast/scene animations play. No aura particles.
  - Both effigies: one per follower (casting the other swaps them), session-persistent per follower (servant GUID), yield to a Fleshmark/preset, and grant **Velyra armour base stats** (+255 Armor, +0.39 Evasion, +0.40 Move Speed) while active - only if the follower has no equipment bonuses from another mod (that gear wins and the effigy stats step aside).
- **Pyromancy leveling:** the **Tome of Pyromancy** (weight 0, auto-granted) carries your spell XP in its Charges inside the game's own save. Any spell cast = small XP (+40); any spell-related kill = bigger XP (+350) - spell hits, burn/bleed ticks, charmed-creature kills and raised-dead kills all count the same. Gains scale with the game's **Experience Multiplier** slider and use the vanilla skill rank curve (next rank at rank L = 2300 + (L-1)x300). Each rank = +5% spell damage (up to +100%). Rank-up hint on screen.
- **Damage rebalance:** direct-damage spells now share a similar baseline - Fireball ~46/bolt, Storm Bolt 45, Frost Bolt 40, Drain Life 44 (3 bolts each) plus their burn/bleed/slow/stun effects; Firebomb 120; stronger burn/bleed ticks (faster kills, less "damage is weak").
- **Follower fireballs reworked:** your customized human follower's melee swings now also loose a companion Fireball (Lua-driven single bolt, her own 22 base damage, ~1 per second, 25 m, line of sight, never targets passive wildlife) and plays the staff cast animation; she still fights in melee.
- **Return Home in dungeons:** lands you in the exit doorway (inside the room) instead of at the transition actor origin; optional manual per-level exit spots in `registry.lua`.
- **Fixes:** Effigy card icons (smitten / GodessIcon), effigy stat persistence, effigy appearance holding through scenes, follower stat recalculation, charm/raise kill credit, and a bunch of cleanup.
- **Item tags completion (v1.137):** modded item rows now also carry the GameplayTagContainer parent-tag cache (`ParentTags`) - proper container for parent-tag checks (equipment classification) - second pass at the Warmage armour equip report.
- **Crash hardening (v1.136):** Pyromancy XP is now written to the Tome once per tick - no inventory writes inside cast/kill callbacks (fixes the reported crash after the second Fireball cast).
- **Warmage gear equip fix (v1.135):** the Warmage armour rows now use the exact vanilla item tags of their base gear (an unregistered custom tag was dropped) - right-click / drag equip behaves like any other LightArmor piece, also with other mods loaded.

## Parked for now

- Goddess locomotion animations (she floats in idle pose while moving) - animation/pak work.
- Effigy use on followers inside the breeding station / bench (vanilla can't target bench thralls either) - pak work.
- Mend sit-down animation; Harvest.
- Spell Deck drag placement can land a card in a neighbouring hotbar slot - workaround: click the card, then click the slot.

## Install

- **AyakaMods page:** https://ayakamods.com/mods/wicked-allure-spell-deck.6664/
- **Discord post:** https://discord.com/channels/949556158564298783/1587840375660220466
- **Slate Mod Manager:** Import `WiAllure-1.143.0-alpha-smm.zip` -> switch on -> Launch modded.
- **Manual:** extract `WiAllure-1.143.0-alpha-manual.zip` into the Wicked Island folder; `WickedIsland\Binaries\Win64\ue4ss\Mods\WiAllure\` appears under it.
- **UE4SS 4.0.0+ is required and NOT included in the zips:** if WiAllure is your only mod, install UE4SS first - https://github.com/UE4SS-RE/RE4-UE4SS/releases - extract into `WickedIsland\Binaries\Win64\` (`dwmapi.dll` next to the game exe + `ue4ss\` folder beside it).
- Always get the newest release from: https://github.com/holt9999/wicked-allure/releases/latest

Requires UE4SS 4.0.0+. Standalone build - don't run another copy of this mod at the same time. Runtime only: no paks, no asset edits, no disk writes (Pyromancy progress lives in the Tome item inside your save).

## Known quirks

- Saving while a Raise the Dead ally is active can leave its servant token in your pack as a permanent one.
- Raise the Dead / Charm allies end when you change areas.
- Charmed creatures are friendly to you (your attacks don't hurt them) - intended.
- Flight has no swing animation; fires after the 0.55 s fallback.
- The older companion Fireball caster (F10) is OFF by default - follower fireballs are triggered automatically by their melee swings.
- Spell Deck drag can land a card in a neighbouring hotbar slot; click-card-then-click-slot is exact.
- Goddess effigy: no locomotion anims yet (pak work), and she can't be targeted inside the breeding station.

## Feedback

Please post in the mod page / issue tracker with the `[WiAllure]` log lines from `WickedIsland\Binaries\Win64\ue4ss\UE4SS.log` (what you did, what happened, and those lines).
