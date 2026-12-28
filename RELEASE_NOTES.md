# Wicked Allure — Basic Magic (v0.36.0-alpha)

First public alpha of the lean **Wicked Allure** spell pack for Wicked Island.

## What's included alpha

- **8 spells + 1 sword:** Fireball, Storm Bolt, Frost Bolt, Drain Life, Tentacle Bloom, Raise the Dead, Charm, Flight, Graverobber (greatsword).
- **Casting:** equip a spell item and left-click. Open-hand casting animation; projectile spells fire a 3-bolt burst per swing, synced to the attack animation via a hand-reach gate (short 0.55 s fallback when no swing plays).
- **Aiming:** projectiles aim at what the crosshair is actually on (camera-ray trace), and while casting/moving your character turns toward your aim (backpedal, strafe, forward; dodge/roll keeps the game's facing).
- **Raise the Dead / Charm:** temporary allies for 30 s; expiry pauses while a dialogue/UI or an adult scene is running, and paused time is added back afterwards.
- **Charm:** works on living follower-capable creatures (werewolf, werebear, wereboar, satyr, minotaur, troll, ogre, drake, nightmare, reaper, archdemon, dragon). Non-follower NPCs refuse cleanly ("cannot be charmed").
- **Aluring Staff** scene ability works on raised and charmed allies (the vanilla staff is untouched).
- **Artificer's Bench recipes** for all eight spells and Graverobber, accessory-tier materials (Crystal, Black Steel Ingot, Resin, + themed reagent), 20 s, 1000–1500 XP. Items are also in the cheat menu.
- **Icons:** Fireball (red thermometer), Storm Bolt (energy), etc. Items are presented as spells, not staffs (mesh hidden while held).

## Install

- **Slate Mod Manager:** Import `WiAllure-0.36.0-alpha-smm.zip` → switch on → Launch modded.
- **Manual:** extract `WiAllure-0.36.0-alpha-manual.zip` into the Wicked Island folder; `WickedIsland\Binaries\Win64\ue4ss\Mods\WiAllure\` appears under it.

Requires UE4SS 4.0.0+. Do not enable `WiMagicTest` / `WiEditorPatch` at the same time.

## Known quirks

- Saving during an active Raise/Charm can leave the ally's servant token in your inventory as a permanent one.
- Non-follower NPCs (named townsfolk, wererats) cannot be charmed.
- Flight has no swing animation; fires after the 0.55 s fallback.
- Alpha build — expect tuning.

## Feedback

Please post in the mod page / issue tracker with the `[WiAllure]` log lines from `WickedIsland\Binaries\Win64\ue4ss\UE4SS.log` (what you did, what happened, and those lines).
