Wicked Allure v1.93 (alpha) - adult magic kit for Wicked Island (UE4SS 4.0.0+ / Lua 5.4)
================================================================================

WHAT IT IS
A small spell pack for Wicked Island, built around a SPELL DECK. Use the Spell Deck to open the card
hand: every spell shows as a card. Drag a card onto a hotbar slot to deploy its sigil; selecting that
hotbar slot equips the sigil and LEFT-CLICK casts the spell. Drag a sigil back into your pack and its
card returns to the deck. Your character casts open-handed (the sigil's mesh is hidden while held).

RIGHT-CLICK a utility card in the deck - Feast, Veil, Mend, Return Home or Tentacle Bloom - to cast it
straight from the deck: the deck stays open (Return Home's teleport dismisses it) and no hotbar slot is
needed (Tentacle still grows where your camera points). Left-click / drag still deploys the sigil to the
hotbar. Combat spells (Fireball, Storm Bolt, Frost Bolt, Drain Life, Charm, Raise the Dead) and Flight
(you cannot take off with the deck open) stay hotbar-only.

SPELLS AND GEAR
- Fireball        -> fire burst that burns the target
- Storm Bolt      -> lightning strike; stuns and sets off burns
- Frost Bolt      -> ice bolt that slows the target
- Drain Life      -> bleeding wound that heals you
- Tentacle Bloom  -> grows a tentacle flower where you aim (10 s cooldown, max 3 out)
- Raise the Dead  -> raises a fallen enemy as a temporary ally for 30 s
- Charm           -> charms a living creature at your aim for 30 s: it turns on its own kind and fights at
                      your side (the same creature - no swap, look and HP kept). When the charm ends it turns
                      on you again (3 s re-charm cooldown).
- Flight          -> lifts you into the air for 30 s; hold W and look up or down to climb or dive; cast again to land (20 s cooldown)
- Return Home     -> teleports you to your bed (at home) or to the nearest area exit (away from home)
- Feast            -> heals a small burst (50 HP x your Level) on every cast (60 s cooldown) to you and your
                      nearby followers/servants, and once per 35 min buff window serves a real feast: fills
                      your hunger, clears tiredness (Tired / Weary / Exhausted), and grants Demon burger
                      (+250 Max HP, +5 HP regen) and Deathbread (+60 Max Energy, +7 energy regen) to you
                      and your companions. While those buffs are active, casts only heal.
- Mend            -> 4 hammer strikes (hammer-on-anvil sound); the repair lands once on the final strike:
                      +50% max durability to every damaged item you carry (pack, hotbar, equipped). Walking
                      away cancels it; 60 s cooldown after the channel. (The sit-down animation idea is
                      parked for now - Mend runs standing.)
- Veil            -> out of combat only (the game's Combat state, or an enemy targeting you - mere Tension is fine): hide from sight and sound
                      for up to 30 s and pacify enemies within 25 m.
                      Unlocked boxes/chests can be looted unseen. Footstep dust puffs show where you are
                      while hidden. Breaks when you are hit, attack or cast another spell (Return Home is
                      fine) or open a locked chest; cast again to drop it (30 s cooldown starts when the veil ends)
- Graverobber (greatsword) -> 25% chance on kill to Raise Dead on the enemy you just killed

WARMAGE GEAR (craftable, Artificer's Bench)
- Warmage Top / Legs / Boots / Gloves -> light mage clothing with Velyra-style stats (armor, evasion,
  move speed). Equipping them shows the Mage outfit on your character. The player's own craftable set.

ISABELL LOOK + FAMILIAR (human followers / customized slave followers)
- Every customized-slave human follower is dressed as Isabell (Mage top/legs/boots + hair). Purely
  cosmetic; it yields to real gear from outfit mods. F6 toggles it ON/OFF.
- Familiar: your human follower casts a companion Fireball at enemies in line of sight (F10 ON/OFF).

HOTKEYS
- F6  = Isabell look ON/OFF
- F7  = aim facing ON/OFF (body faces the crosshair while a spell is in hand)
- F10 = Familiar companion Fireball ON/OFF
- right-click on a utility card in the open Spell Deck = cast it (no key needed; see above)
(no other keys are bound by this mod)

HOW TO GET THE ITEMS
- Artificer's Bench: craft the Spell Deck (Crystal x1, Black Steel Ingot x1, Resin x5, Cloth x5), the
  Graverobber greatsword and the Warmage gear. The twelve spell sigils come from the Spell Deck itself -
  no recipes needed.
- Cheat menu: search "Spell Deck", "Sigil" (e.g. "Sigil Fireball"), "Graverobber" or "Warmage".

INSTALL
1. Copy the "WiAllure" folder into the game's UE4SS Mods folder:
   Wicked Island\WickedIsland\Binaries\Win64\ue4ss\Mods\
2. Make sure UE4SS is installed and running (the same as for other UE4SS mods).
3. This is a standalone build - don't run another copy of this mod (or older lab builds of it) at the same time.

UNINSTALL
Delete the WiAllure folder. Nothing is written to game files; everything is in memory only.

KNOWN QUIRKS (alpha)
- Raise the Dead allies are dismissed when you change areas; Charm ends (the creature's faction is
  restored) when you change areas.
- Charm: the creature's own faction is flipped to yours for 30 s - it fights your enemies and they fight
  it; when the charm ends its faction is restored (it can turn hostile again), with a 3 s re-charm cooldown.
  If the charmed creature dies, the charm ends at once and you can charm another right away.
- Saving and reloading while a Raise the Dead ally is active can leave its servant token in your pack.
- Charm works on any living creature (no follower bond needed).
- Feast: sleeping in a bed clears the food buffs (Demon burger / Deathbread) and resets Feast's cooldown,
  so the next Feast serves a full feast again (buffs + satiation fill) without waiting out the 35-minute
  window.
- Mend: sit-down animation parked (v1.90); the hammer-strike channel runs standing.
- Flight has no cast swing animation, so it fires after a short (~0.55 s) fallback.

NOTES (18+)
- Adult content: this mod only uses the game's own existing scenes/animations through the game's
  own abilities and servants. No new explicit assets are added.
- Runtime only: no pak/asset edits, no disk writes. Restart the game to undo everything.
- AI note: I use AI as a coding and log-analysis assistant. Design, decisions and in-game testing are mine.

CREDITS / THANKS
- SlaveOutfit (CannedMeatAddict): reading the installed mod's Lua helped while developing a companion
  feature that is parked in this release (how the game's servant list and attribute records can be
  reached from UE4SS). No SlaveOutfit code is used here.

Log prefix in Win64\ue4ss\UE4SS.log: [WiAllure]
