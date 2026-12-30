# Wicked Allure - v1.93.0-alpha (Spell Deck)

## What's new in v1.93.0-alpha

- **Isabell look is back (F6):** the 1.92 build accidentally parked the cosmetic Isabell look for human followers - your customized-slave followers are dressed as Isabell again (Mage top/legs/boots + hair), toggled with F6. Cosmetic only, yields to real gear.

Second public alpha. The 8-spell "Basic Magic" pack grew into the **Spell Deck** release: 12 sigils, a card-hand UI, and big reworks of Charm, Feast and the stealth kit.

## What's new since v0.36.0-alpha

- **Spell Deck + sigils** (replaces equipping spell items directly): open the deck, drag a card to a hotbar slot to conjure its sigil, select the slot and left-click to cast. Drag a sigil back into your pack and its card returns to the deck.
- **Right-click cast from the deck** for utility spells - Feast, Veil, Mend, Return Home, Tentacle Bloom - straight from the open deck, no hotbar slot needed. Combat spells and Flight stay hotbar-only.
- **4 new spells (12 total):** **Return Home** (teleport to your bed at home, or the nearest area exit), **Feast** (burst heal + Demon burger & Deathbread buffs + clears tiredness + fills hunger; heals you and nearby followers), **Mend** (4 hammer strikes, one-time +50% max durability repair for every damaged item you carry), **Veil** (out-of-combat stealth: hides you, muffles footsteps, pacifies enemies within 25 m, breaks on hit / attack / other spell / locked chest).
- **Charm rework:** faction flip on the same creature - it turns on its own kind for 30 s and fights for you, then its faction is restored. Works on any living creature; 3 s re-charm cooldown; if the charmed creature dies the slot frees immediately.
- **Dropped sigils** are removed from the ground and go back to your deck.
- **Warmage gear** (Top / Legs / Boots / Gloves - mage look + Velyra-style stats) and the **Familiar** companion Fireball (F10) for human followers.
- **Aim facing** (F7): your body follows the crosshair while a spell is in hand.
- **Sleeping in a bed** clears the Feast food buffs and resets Feast's cooldown, so a fresh Feast can be served right after resting.

## Parked for now

- Mend sit-down animation - parked; Mend channels standing.
- Harvest - not included in this release.
- Lab/test hotkeys (F5, F8) are not bound in the public build.

## Install

- **AyakaMods page:** https://ayakamods.com/mods/wicked-allure-spell-deck.6664/
- **Discord post:** https://discord.com/channels/949556158564298783/1587840375660220466
- **Slate Mod Manager:** Import `WiAllure-1.93.0-alpha-smm.zip` -> switch on -> Launch modded.
- **Manual:** extract `WiAllure-1.93.0-alpha-manual.zip` into the Wicked Island folder; `WickedIsland\Binaries\Win64\ue4ss\Mods\WiAllure\` appears under it.

Requires UE4SS 4.0.0+. Standalone build - don't run another copy of this mod at the same time.

## Known quirks

- Saving while a Raise the Dead ally is active can leave its servant token in your pack as a permanent one.
- Raise the Dead / Charm allies end when you change areas.
- Charmed creatures are friendly to you (your attacks don't hurt them) - intended.
- Flight has no swing animation; fires after the 0.55 s fallback.
- Feast does not grant the game's "Well Rested" sleep buff (the bed's own rest system does that).

## Feedback

Please post in the mod page / issue tracker with the `[WiAllure]` log lines from `WickedIsland\Binaries\Win64\ue4ss\UE4SS.log` (what you did, what happened, and those lines).
