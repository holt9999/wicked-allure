Wicked Allure v1.143 (alpha) - adult magic kit for Wicked Island (requires UE4SS 4.0.0+ - NOT included, see INSTALL / Lua 5.4)
================================================================================

WHAT IT IS
A small spell pack for Wicked Island, built around a SPELL DECK. Use the Spell Deck to open the card
hand: every spell shows as a card. Drag a card onto a hotbar slot to deploy its sigil; selecting that
hotbar slot equips the sigil and LEFT-CLICK casts the spell. Drag a sigil back into your pack and its
card returns to the deck. Your character casts open-handed (the sigil's mesh is hidden while held).

RIGHT-CLICK a utility card in the deck to cast it: the first right-click raises the card above the rest of
the hand, a second right-click casts the spell. Works for Feast, Veil, Mend, Return Home and Tentacle Bloom.
The deck stays open (Return Home's teleport dismisses it) and no hotbar slot is needed (Tentacle still
grows where your camera points). Left-click / drag still deploys the sigil to the hotbar. Combat spells
(Fireball, Storm Bolt, Frost Bolt, Drain Life, Charm, Raise the Dead) and Flight (you cannot take off with
the deck open) stay hotbar-only.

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
- Effigy: Young Isabelle -> utility sigil: aim at a customized follower (within ~4.5 m) and left-click to call
                       Young Isabelle onto her (Isabell look + curated appearance); cast again to let the effigy fade
- Effigy: Goddess   -> utility sigil: aim at a customized follower and left-click to layer the Goddess's look
                       (her skin, glowing eyes and hair) over her; she keeps her own armor. Cast again to
                       dismiss it. One effigy per follower (casting one replaces the other). If you apply a
                       character preset with the Fleshmark Staff, the Goddess layer yields to your preset.
                       Both effigies also grant the follower Velyra's armour base stats (Armour +255,
                       Evasion +0.39, Move Speed +0.40) while active - only if she has no equipment
                       bonuses from another mod; that gear wins and the effigy stats step aside.
                       The Goddess effigy also adds Velyra's jewellery/armour pieces cosmetically (no aura
                       particles), and hides her slave collars/cuffs.
                       The Goddess effigy also gives the follower Velyra's floating staff idle animation
                       (her own anim blueprint). Locomotion anims for her are pak work for later.
                       While she attacks, her own combat animations play for the swing and the floating
                       idle returns right after. The same happens during scenes, so scene animations play on her too.
- Graverobber (greatsword) -> 25% chance on kill to Raise Dead on the enemy you just killed

WARMAGE GEAR (craftable, Artificer's Bench)
- Warmage Top / Legs / Boots / Gloves -> light mage clothing with Velyra-style stats (armor, evasion,
  move speed). Equipping them shows the Mage outfit on your character. The player's own craftable set.

ISABELL LOOK + FAMILIAR (human followers / customized slave followers)
- Isabell look (Mage top/legs/boots + hair): applied with the Effigy: Young Isabelle card - cast it on a
  customized human follower (within ~4.5 m, crosshair on her); cast it again to let the effigy fade.
  While the look is on she is also scaled to Isabell's own
  stature (the customized-follower blueprint is 1.1406x larger: capsule 1.068 x mesh 1.068), wears the
  preset's own hairstyle/colour (younger Isabell), and her slave cuffs/collar mesh are hidden. Everything
  returns on toggle off. Purely cosmetic; it yields to real gear from outfit mods.
  The transformation also applies the curated "Isabelle" appearance (dark skin tone, glowing violet eyes,
  makeup + red lipstick, the younger Isabell body/head morphs) through the follower's own customization
  component; her original face/body/skin are snapshotted first and restored exactly when you toggle off.
  The choice is remembered per follower (servant UID) for the session, so it follows her across area
  transitions. If you apply a character preset with the game's Fleshmark Staff,
  she keeps the Isabell armour + stature and adopts your preset's hair/body look (our look is released).
- Familiar: your customized human follower fights with fire - every melee swing also looses a companion
  Fireball at the enemy she is fighting (Lua-driven, single bolt, her own 22 base damage, ~1 per second with a 25 m
  range and line-of-sight), while still punching in melee; the swing plays the staff cast animation. Never targets
  passive wildlife (deer, rabbits, chickens, livestock, horses...). Companion fireballs are automatic; F10
  toggles them OFF/ON for the whole follower kit (compatibility - e.g. keep a follower melee when she has a
  Slave Outfit sword equipped).

PYROMANCY (spell leveling)
- Tome of Pyromancy (weight 0) is added to your pack; it carries your Pyromancy progress inside the
  game's own save (nothing is written to disk). The Tome works from your pack, hotbar or equipment slots;
  duplicate Tomes (e.g. from old test builds) are merged into one on load, keeping the highest XP.
- Any spell cast grants a little XP. Any kill scored by your magic grants more - spell hits, burn/bleed
  ticks, your charmed creatures and your raised dead all count the same.
- XP gains scale with the game's Experience Multiplier (cheat menu), and the rank curve matches vanilla
  skill levels. Each rank adds +5% spell damage (up to +100%).
- Direct-damage spells share a similar baseline now: Fireball ~46/bolt, Storm Bolt 45/bolt, Drain Life 44/bolt, Frost Bolt 40/bolt (3 bolts each) + their burn/bleed/slow/stun effects; Firebomb 120.

KEYS (compatibility toggles - normal play needs no keys)
- F7  = aim facing ON/OFF (body faces the crosshair while a spell is in hand) - handy with body-facing / camera-lock mods
- F10 = companion Fireballs ON/OFF (toggle off if you want your follower to stay melee, e.g. a sword via Slave Outfit)
- right-click a utility card in the open Spell Deck (raises it above the rest), right-click again to cast it (mouse action, not a keybind)
(only F7 and F10 are bound; the old F4 / F6 dev keys were removed in v1.141)

HOW TO GET THE ITEMS
- Artificer's Bench: craft the Spell Deck (Crystal x1, Black Steel Ingot x1, Resin x5, Cloth x5), the
  Graverobber greatsword and the Warmage gear. The fourteen spell sigils come from the Spell Deck itself -
  no recipes needed.
- Cheat menu: search "Spell Deck", "Sigil" (e.g. "Sigil Fireball"), "Graverobber" or "Warmage".

INSTALL
STEP 1 - UE4SS 4.0.0+ (NOT included in this zip)
WiAllure is a pure UE4SS Lua mod, so it only runs when UE4SS is installed in the game. If WiAllure is
your ONLY mod, nothing else has put UE4SS there - install it yourself first:
  a. Download UE4SS 4.0.0 (or newer 4.x) from https://github.com/UE4SS-RE/RE4-UE4SS/releases
  b. Extract it into:  Wicked Island\WickedIsland\Binaries\Win64\
     so that dwmapi.dll sits next to WickedIsland-Win64-Shipping.exe and the ue4ss\ folder is beside them.
  c. Launch the game once. The log WickedIsland\Binaries\Win64\ue4ss\UE4SS.log should appear and
     start with "UE4SS - v4.0.0" (older UE4SS like 3.0.1 is not supported).
  Note: Slate Mod Manager only deploys mod folders - it does not install UE4SS. If SMM warns
  "Possible missing UE4SS loader", this step is what's missing.

STEP 2 - the mod itself
1. Copy the "WiAllure" folder into the game's UE4SS Mods folder:
   Wicked Island\WickedIsland\Binaries\Win64\ue4ss\Mods\
   (Slate Mod Manager: import the -smm.zip instead and switch Wicked Allure on.)
2. Launch the game and look for this line in UE4SS.log:
   [WiAllure] script loaded (Wicked Allure v1.143)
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
- Spell Deck: left-click a card, then left-click the hotbar slot you want its sigil in - the slot must be empty.
  (Dragging a card onto the hotbar can land it in a neighbouring slot - the hotbar rectangle is estimated.)
  Don't rearrange the cards while the deck is open - that can cause issues.
- Effigies: Goddess locomotion anims (she floats in idle pose while moving), effigy use on followers inside the
  breeding station / bench (vanilla can't target bench thralls either) - both parked for later.
- Return Home in dungeons lands you near the area-exit doorway (walk through it); if a dungeon landing is off,
  the exit spot can be pinned per level in registry.lua (SPELLS.return_home.return_home.spotsByLevel).
- Pyromancy: the Tome of Pyromancy carries XP in its Charges field inside your save; it is auto-granted if missing.
  If a save has more than one Tome (e.g. from the hot-fix test builds), the mod collapses them on load into one
  fresh Tome carrying the highest Charges value (your XP), and logs it.

NOTES (18+)
- Adult content: this mod only uses the game's own existing scenes/animations through the game's
  own abilities and servants. No new explicit assets are added.
- Runtime only: no pak/asset edits, no disk writes (Pyromancy progress lives in the Tome item, inside the game's own save). Restart the game to undo everything else.
- AI note: I use AI as a coding and log-analysis assistant. Design, decisions and in-game testing are mine.

CREDITS / THANKS
- SlaveOutfit (CannedMeatAddict): reading the installed mod's Lua helped while developing a companion
  feature that is parked in this release (how the game's servant list and attribute records can be
  reached from UE4SS). No SlaveOutfit code is used here.

Log prefix in Win64\ue4ss\UE4SS.log: [WiAllure]
