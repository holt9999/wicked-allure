Wicked Allure v0.36 (alpha) - adult magic kit for Wicked Island (UE4SS 4.0.0+ / Lua 5.4)
================================================================================

WHAT IT IS
A small spell pack for Wicked Island. The spells are items in your pack that look like spells -
no crafting chain, no spell book, no extra systems. Equip a spell and LEFT-CLICK to cast it.
Your character casts open-handed (the item's mesh is hidden while it is held or on your back -
drop it on the ground if you want to see the staff inside).

SPELLS AND GEAR
- Fireball        -> fire burst that burns the target
- Storm Bolt      -> lightning strike; stuns and sets off burns
- Frost Bolt      -> ice bolt that slows the target
- Drain Life      -> bleeding wound that heals you
- Tentacle Bloom  -> grows a tentacle flower where you aim (10 s cooldown, max 3 out)
- Raise the Dead  -> raises a fallen enemy as a temporary ally for 30 s
- Charm           -> charms a living creature at your aim into a temporary ally for 30 s (creatures that can be followers, e.g. werewolf, satyr, minotaur)
- Flight          -> lifts you into the air for 30 s; hold W and look up or down to climb or dive; cast again to land (20 s cooldown)
- Graverobber (greatsword) -> 25% chance on kill to Raise Dead on the enemy you just killed

The Aluring Staff and Fleshmark Staff are the game's own quest rewards and are left untouched.
The Aluring Staff's scene ability also works on creatures raised with Raise the Dead or Charmed.

HOW TO GET THE ITEMS
- Cheat menu: search for the spell name (e.g. "Fireball", "Tentacle Bloom", "Flight") or "Graverobber".
- Artificer's Bench: the eight spells and Graverobber have recipes there (accessory-tier mats: crystal, black steel, resin + a themed reagent).

INSTALL
1. Copy the "WiAllure" folder into the game's UE4SS Mods folder:
   Wicked Island\WickedIsland\Binaries\Win64\ue4ss\Mods\
2. Make sure UE4SS is installed and running (the same as for other UE4SS mods).
3. Do not run the full WiMagicTest / WiEditorPatch mods at the same time - this is its own build.

UNINSTALL
Delete the WiAllure folder. Nothing is written to game files; everything is in memory only.

NOTES (18+)
- Adult content: this mod only uses the game's own existing scenes/animations through the game's
  own abilities and servants. No new explicit assets are added.
- Runtime only: no pak/asset edits, no disk writes. Restart the game to undo everything.
- AI note: I use AI as a coding and log-analysis assistant. Design, decisions and in-game testing are mine.

Log prefix in Win64\ue4ss\UE4SS.log: [WiAllure]
