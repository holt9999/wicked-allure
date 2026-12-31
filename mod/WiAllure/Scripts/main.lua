-- Wicked Allure (release kit v0.2) — runtime-only magic kit for Wicked Island (UE4SS 4.0.0+)
-- The casting items are SPELLS in the inventory (spell icons); equip one and LEFT-CLICK to cast — the item's
-- mesh is hidden while held/stowed (open-hand casting look). Drop a spell on the ground to see its staff
-- (the rows are still Staff* items internally). Nothing is written to disk; delete the folder to remove.
-- Modules: patch_apply (applies wi_release_patch.json rows in memory), registry, events, host, statuses,
--   projectiles, cast_controller, raise (Raise the Dead), tentacle (Tentacle Bloom), graverobber (Graverobber).
local TAG = '[WiAllure] '
local PROBE = false
local HERE = ((debug.getinfo(1, 'S') or {}).source or ''):match('^@(.*)[/\\][^/\\]+$') or '.'

local WI = { TAG = TAG, PROBE = PROBE, HERE = HERE }
_G.WI = WI
function WI.log(msg) print(WI.TAG .. tostring(msg) .. '\n') end
local log = WI.log

-- v1.97: RegisterKeyBind callbacks run OFF the game thread. Engine calls from there fail or are unsafe:
--   * F4 native-ranged probe: LoadAsset(class) failed -> 'familiar-native: fireball class not resolved'
--   * F6 Isabell look in a map where SK_FHair_07 was not loaded yet: LoadAsset(mesh) failed ->
--     'hair=FAILED: hair mesh asset not found' (worked only where the asset was already in memory)
-- Every keybind callback now bounces onto the game thread via ExecuteInGameThread (inline when already there).
local function on_game_thread(label, fn)
  local function guarded()
    local okk, err = pcall(fn)
    if not okk then log((label or 'keybind') .. ' error ' .. tostring(err)) end
  end
  if type(ExecuteInGameThread) == 'function' then
    local inNow = nil
    if type(IsInGameThread) == 'function' then
      local okI, vI = pcall(IsInGameThread)
      if okI then inNow = vI end
    end
    if inNow ~= true then
      local okE, errE = pcall(ExecuteInGameThread, guarded)
      if okE then return end
      log('keybind: ExecuteInGameThread failed (' .. tostring(errE) .. ') - running inline')
    end
  end
  guarded()
end

WI.M = {
  player = nil,
  ticks = 0,
  hooksRegistered = false,
  -- cast gate state (16 ms loop)
  castWanted = false,
  castWantedUntil = 0,
  handOut = false,
  gateTickN = 0,
  killBalls = {},
  ballTTL = {},
  ballDirZ = {},
  ballPrevZ = {},
}

local function load_module(name)
  local ok, res = pcall(dofile, HERE .. '/' .. name .. '.lua')
  if not ok then
    log('module load FAILED: ' .. name .. ' :: ' .. tostring(res))
    return nil
  end
  return res
end

-- data rows (spell items, Graverobber, Workbench recipes) — this module schedules its own 500 ms tick
load_module('patch_apply')
local Registry = load_module('registry'); WI.Registry = Registry
WI.SPELL = Registry and Registry.SPELLS and Registry.SPELLS.fireball
local Events = load_module('events'); WI.Events = Events
local Host = load_module('host'); WI.Host = Host
local EffigyStats = load_module('effigy_stats'); WI.EffigyStats = EffigyStats -- v1.118: Velyra base stats for both effigies (concede to other-mod gear)
local Statuses = load_module('statuses'); WI.Statuses = Statuses
local Projectiles = load_module('projectiles'); WI.Projectiles = Projectiles
local Raise = load_module('raise'); WI.Raise = Raise
local Tentacle = load_module('tentacle'); WI.Tentacle = Tentacle
local Graverobber = load_module('graverobber'); WI.Graverobber = Graverobber
local CastController = load_module('cast_controller'); WI.CastController = CastController
local StaffFX = load_module('stafffx'); WI.StaffFX = StaffFX -- v0.4: item light (school-coloured GuidingLight glow)
local Flight = load_module('flight'); WI.Flight = Flight -- v0.10: the Flight spell (MOVE_Flying for 12 s, cooldown 45 s)
local Charm = load_module('charm'); WI.Charm = Charm -- v0.34: the Charm spell (living target -> temporary servant)
local Inventory = load_module('inventory'); WI.Inventory = Inventory -- v0.38: container access for the Spell Deck
local Cards = load_module('cards'); WI.Cards = Cards -- v0.38: Spell Deck cards + drag-to-hotbar sigil deploy
local DeckCast = load_module('deck_cast'); WI.DeckCast = DeckCast -- v1.87: right-click a deck card to cast utility spells from the deck
local Familiar = load_module('familiar'); WI.Familiar = Familiar -- v0.83: companion Fireball caster (human follower throws fireballs at enemies, F12)
local ReturnHome = load_module('return_home'); WI.ReturnHome = ReturnHome -- v0.86: Return Home spell (teleport to the bed / respawn point)
local Feast = load_module('feast'); WI.Feast = Feast -- v1.62: Feast spell (food buffs + hunger + clears tiredness + burst heal)
local Mend = load_module('mend'); WI.Mend = Mend -- v1.63: Mend spell (repairs durability of items in the player's containers)
local Veil = load_module('veil'); WI.Veil = Veil -- v1.63: Veil spell (unseen: AIDetector off + nearby hostiles lose target/threat)
-- v1.76: Harvest PARKED (harvest.lua moved to Scripts_parked; SigilHarvest row removed from wi_release_patch.json - Lua could not reach the FoliagePlugin harvest; pak-project concept)
local IsabellPreset = load_module('isabell_preset'); WI.IsabellPreset = IsabellPreset -- v1.101: curated Isabelle_base preset applied by the transformation
local IsabellLook = load_module('isabell_look'); WI.IsabellLook = IsabellLook -- v0.88: dresses the human follower as Isabell (Mage outfit + hair, F6 toggles); v1.93 RESTORED (v1.91 park was a misunderstanding)
local GoddessEffigy = load_module('goddess_effigy'); WI.GoddessEffigy = GoddessEffigy -- v1.117: Effigy: Goddess layer (Godess/Velyra materials + hair on the aimed follower)
local Pyromancy = load_module('pyromancy'); WI.Pyromancy = Pyromancy -- v1.127 PROBE: vanilla AC_SkillProficiency XP probe + Tome of Pyromancy scaffold (leveling, design in progress)
local FamiliarNative = load_module('familiar_native'); WI.FamiliarNative = FamiliarNative -- v1.94 PROBE (F4): native ranged follower (Satyr-style Ranged=true + fireball projectile)
local Warmage = load_module('warmage'); WI.Warmage = Warmage -- v0.98: sets the Mage outfit mesh on the crafted Warmage gear rows at runtime (TMap:Add MakeSoftObjectPath)
-- v1.61: Isabelle's Collar (isabelle.lua) PARKED out of the release (record-write risk + one good playtest only; see STATUS
-- v1.61). The file lives in runtime/WiAllure/Scripts_parked/; its item row + recipe are no longer in wi_release_patch.json.
-- v1.107 tidy-up: its unused Registry.ISABELLE config block was moved out of registry.lua to
-- Scripts_parked/isabelle_registry_block.lua (live kit carries no collar leftovers; parked files are not shipped).
-- v1.40 CLEANUP: parked modules are NOT loaded and have NO hotkeys (files live in runtime/WiAllure/Scripts_parked/):
--   lockon.lua (parked lock-on), polymorph_probe.lua (F5/ESC/F4 polymorph probe), isabelle_probe.lua (F3 collar probe),
--   isabelle.lua (v1.41-1.60 Isabelle's Collar - needs Registry.ISABELLE + its Collar_Isabelle/Workbench_CollarIsabelle patch rows),
--   isabell_probe.lua (old F9/F10 Isabell NPC probe), slave_probe.lua (old F11 probe).
--   harvest.lua (v1.64-v1.75 Harvest spell - PARKED v1.76: FoliagePlugin harvest not reachable from Lua; SigilHarvest row removed; data = Registry.SPELLS.harvest + cards.lua entry kept for the pak project).
--   To re-enable one: move the file back into Scripts/ and add load_module(...) + its keybind here.
-- v0.29: probe_attach module no longer loaded/bound (socket-attach experiment finished; F3/F4/F6/F7/PageUp../Home/End
-- keys freed). The file stays in Scripts as a dormant dev tool; load_module('probe_attach') to re-enable + bind keys.

if Registry and Events and Host and EffigyStats and Statuses and Projectiles and Raise and Tentacle and Graverobber and CastController and StaffFX and Flight and Charm and Inventory and Cards and DeckCast and Familiar and IsabellLook and GoddessEffigy and Pyromancy and ReturnHome and Feast and Mend and Veil and Warmage then
  local M = WI.M
  local valid, read_held, find_player, obj_name, get_comp = Host.valid, Host.read_held, Host.find_player, Host.obj_name, Host.get_comp
  local HIDE_MESH_ROWS = Registry.HIDE_MESH_ROWS or {}

  -- hide/show the item actor's meshes (open-hand casting look for spell items; v1.112: also while stowed)
  local function set_held_mesh_visible(itemActor, vis)
    if not valid(itemActor) then return false end
    local n = 0
    for _, nm in ipairs({ 'SkeletalMeshComponent', 'StaticMeshComponent' }) do
      local c = get_comp(itemActor, nm)
      if c then
        local ok = pcall(function() c:SetVisibility(vis, false) end)
        if not ok then pcall(function() c:SetHiddenInGame(not vis, false) end) end
        n = n + 1
      end
    end
    return n > 0
  end

  -- v1.153: hide in the same frame the item actor updates (no flash of the cloned staff mesh on equip)
  local function hide_now(Context)
    pcall(function()
      local a = Host.unwrap(Context)
      if valid(a) then
        local r = Host.row_from_item_data(Host.idx(a, 'ItemData'))
        if r and HIDE_MESH_ROWS[r] then set_held_mesh_visible(a, false) end
      end
    end)
    pcall(function()
      local player = M.player
      if not valid(player) then return end
      local row, _, _, actor = read_held(player)
      if row and HIDE_MESH_ROWS[row] and valid(actor) then set_held_mesh_visible(actor, false) end
    end)
  end

  local MESH_HOOKS = {
    '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/UsableItems/Base/BP_UsableItem_Base.BP_UsableItem_Base_C:UpdateItemData',
    '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/UsableItems/Base/BP_UsableItem_Base.BP_UsableItem_Base_C:UpdateSkeletalMesh',
    '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/UsableItems/Base/BP_UsableItem_Base.BP_UsableItem_Base_C:UpdateStaticMesh',
    '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/UsableItems/Base/BP_UsableItem_Base.BP_UsableItem_Base_C:OnRep_SkeletalMesh',
    '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/UsableItems/Base/BP_UsableItem_Base.BP_UsableItem_Base_C:SetItemHiddenInGame_BPI',
    '/Game/EasySurvivalRPG/Blueprints/Characters/Base/BP_Character_Player.BP_Character_Player_C:AttachUsableItemToSocket',
  }
  local function register_mesh_hooks()
    if M.meshHooksDone then return end
    M.meshHooksDone = true
    for _, path in ipairs(MESH_HOOKS) do
      local ok = pcall(RegisterHook, path, function(Context) hide_now(Context) end)
      log('spellmesh: hook ' .. tostring(path:match('([^.:]+)$') or path) .. ' registered=' .. tostring(ok))
    end
  end

  local function tick()
    M.ticks = M.ticks + 1
    local ok, err = pcall(function()
      if not valid(M.player) then M.player = nil end
      if M.player == nil then
        M.player = find_player()
        if M.player then
          log('player found: ' .. tostring(obj_name(M.player)))
          -- v0.37: new player actor = level/area transition; clear our temporary servants on the new handler
          -- (the game re-loads servants across level loads -> temp allies stayed as permanent followers)
          pcall(function() if Charm.on_level_change then Charm.on_level_change(M.player) end end)
          pcall(function() if Raise.on_level_change then Raise.on_level_change(M.player) end end)
  pcall(function() if Veil.on_level_change then Veil.on_level_change(M.player) end end)
        end
      end
      if M.player == nil then return end
      CastController.register_hooks()
      pcall(register_mesh_hooks)
      pcall(StaffFX.tick) -- v0.4: coloured point-light glow for the spell in hand (same table as the lab, halved)
      local row, src, equipped, actor = read_held(M.player)
      -- floating hint when a spell item comes to hand: "Spell: <name>"
      if equipped and row and row ~= M.lastRow then
        M.lastRow = row
        local spellId = Registry.CATALYSTS[row]
        local sp = spellId and Registry.SPELLS[spellId] or nil
        if sp then Host.hint(M.player, 'Spell: ' .. tostring(sp.name or sp.id), 2.5) end
      elseif not equipped then
        M.lastRow = nil
      end
      -- open-hand casting look: hide the item mesh of every spell row (equipped OR stowed), restore others
      local hideNow = (row and HIDE_MESH_ROWS[row] and valid(actor)) and true or false
      if hideNow then
        if M.hiddenActor ~= actor then
          if M.hiddenActor ~= nil then set_held_mesh_visible(M.hiddenActor, true) end
          M.hiddenActor = actor
        end
        set_held_mesh_visible(actor, false)
      elseif M.hiddenActor ~= nil then
        set_held_mesh_visible(M.hiddenActor, true)
        M.hiddenActor = nil
      end
      Projectiles.tick_shower()
      Projectiles.tick_burst() -- v0.30: spawn queued burst-fire shots
      Projectiles.cleanup()
      Statuses.tick()
      pcall(Raise.tick)
      pcall(Charm.tick) -- v0.34: expiry of charmed servants
      pcall(Cards.tick) -- v0.38: Spell Deck hook + sigil cleanup + deploy probes
      pcall(Graverobber.tick)
      pcall(Familiar.tick) -- v0.83: companion Fireball caster (human follower -> fireballs at enemies, F12 toggles)
      pcall(FamiliarNative.tick) -- v1.99: native ranged fireballs are the DEFAULT for customized followers (auto; F4 = manual override)
      local okLk, errLk = pcall(IsabellLook.tick) -- v0.88: Isabell look on the human follower (Mage outfit + hair, F6 toggles); v1.93 restored
      if not okLk then log('look: tick error ' .. tostring(errLk)) end -- v1.50: never swallow look errors again
      local okGd, errGd = pcall(GoddessEffigy.tick) -- v1.117: Effigy: Goddess layer (yield/re-apply per servant GUID)
      if not okGd then log('goddess: tick error ' .. tostring(errGd)) end
      pcall(Pyromancy.tick) -- v1.127 PROBE: vanilla skill XP probe + Tome scaffold
      pcall(Warmage.tick) -- v0.98: Mage outfit meshes on the Warmage gear rows (runtime TMap:Add)
      pcall(Flight.tick) -- v0.10: Flight spell auto-land / cooldown
      pcall(Feast.tick) -- v1.62: Feast burst VFX cleanup (ttl)
      pcall(Mend.tick) -- v1.63: Mend channel ticks (hammer strikes + repair)
      pcall(Veil.tick) -- v1.63: Veil expiry + periodic aggro suppression while veiled
    end)
    if not ok then log('tick error: ' .. tostring(err)) end
  end

  LoopInGameThreadWithDelay(100, tick)
  LoopInGameThreadWithDelay(16, function() -- v0.4 aim-turn window + v0.12 flight vertical steering (pitch-driven climb/dive)
    pcall(CastController.loop)
    pcall(Flight.loop)
    pcall(Cards.right_click_loop) -- v1.87: right-click fallback poll for the Spell Deck (deck_cast.lua)
  end)
  -- v1.94 PROBE (F4): native ranged follower (Satyr-style Ranged=true + fireball projectile) - familiar_native.lua
  log('keybinds: ExecuteInGameThread=' .. tostring(type(ExecuteInGameThread) == 'function') .. ' IsInGameThread=' .. tostring(type(IsInGameThread) == 'function'))
  if Key.F4 ~= nil and FamiliarNative ~= nil then
    local ok4 = pcall(RegisterKeyBind, Key.F4, function()
      on_game_thread('familiar-native: F4', function()
        FamiliarNative.toggle()
        local inT = '?'
        if type(IsInGameThread) == 'function' then
          local okI, vI = pcall(IsInGameThread)
          if okI then inT = tostring(vI) end
        end
        log('familiar-native: F4 handled on game thread (IsInGameThread=' .. inT .. ')')
      end)
    end)
    log('familiar-native: F4 native-ranged probe registered=' .. tostring(ok4))
  end
  -- v1.92 RELEASE CLEANUP: the dev/test hotkeys F5 (Feast VFX cycle) and F8 (Feast test clear) are NO LONGER
  -- BOUND in the public build (Feast.cycle_vfx / Feast.dev_clear_buffs stay in feast.lua, callable from a dev
  -- build). Shipped keys: F6 Isabell look (v1.93 restored), F7 aim facing, F10 Familiar (+ right-click = deck cast via deck_cast.lua).
  -- (earlier: F3 collar probe, F4 scene cycle, F5 polymorph, F6 Isabell look, ESC end form, MMB lock-on parked)
  if RegisterKeyBind ~= nil and Key ~= nil then
    -- v1.88: right-click while the Spell Deck is open -> cast the utility card under the cursor
    -- (deck_cast.lua). UE4SS Key table: mouse buttons are Key.RIGHT_MOUSE_BUTTON (Key.RightMouseButton was nil).
    if Key.RIGHT_MOUSE_BUTTON ~= nil then
      local okr = pcall(RegisterKeyBind, Key.RIGHT_MOUSE_BUTTON, function()
        on_game_thread('deck: right-mouse keybind', function() Cards.on_right_mouse('keybind') end)
      end)
      log('deck: right-mouse keybind registered=' .. tostring(okr))
    else
      log('deck: Key.RIGHT_MOUSE_BUTTON missing - keybind not registered (OnMouseButtonDown hook + poll still active)')
    end
    -- v0.93 (user: "f12 is a screen shot hotkey so getting the last ss turned fireball off"): companion Fireball
    -- toggle moved F12 -> F10; F12 left alone (Steam screenshot); old dev probes (F10 isabell / F11 slave) unbound.
    if Key.F10 ~= nil then
      local ok10 = pcall(RegisterKeyBind, Key.F10, function()
        on_game_thread('familiar: toggle', Familiar.toggle)
      end)
      log('familiar: F10 companion fireball toggle registered=' .. tostring(ok10))
    end
    if Key.F6 ~= nil then -- v0.88: Isabell look; v1.95: per-follower opt-in toggle for the follower under the crosshair
      local ok6 = pcall(RegisterKeyBind, Key.F6, function()
        on_game_thread('look: toggle', IsabellLook.toggle)
      end)
      log('look: F6 Isabell-look toggle registered=' .. tostring(ok6))
    end
    if Key.F7 ~= nil then
      local okf = pcall(RegisterKeyBind, Key.F7, function()
        on_game_thread('face: F7', CastController.toggle_face) -- v0.82: F7 = aim-facing ON/OFF (was the parked lock-on facing lock)
      end)
      log('face: F7 aim-facing toggle registered=' .. tostring(okf))
    end
  end
  -- v0.29: socket-attach probe unbound (keys F3/F4/F6/F7/PageUp/PageDown/Insert/Delete/Home/End freed)
  log('script loaded (Wicked Allure v1.134) - WiAllure release kit: Spell Deck (14 sigils; right-click a utility card = cast from the deck (deck_cast.lua): + Feast (heal + DemonBurger/Deathbread buffs also on companions, Well Rested removed v1.86, bed sleep clears food buffs; flowers vfx), + Mend (4 hammer strikes + hammer-on-anvil sound, one-time item repair, standing - sit gate parked v1.90; no vfx), + Veil (out-of-combat only: Combat state or an enemy targeting you - Tension allowed, passive wildlife excluded by faction/name; hide mesh + noise muffle (PawnNoiseEmitter SetActive(false,false)/compat off + AI hearing sense off - v1.77 lookup fixes) + footstep dust markers + ash-puff cast/end vfx + 5s-left warning + 25 m pacify bubble, breaks on hit/attack/other spell [not Return Home]/locked chest, unlocked chests ok); Harvest PARKED v1.76 (Lua could not reach the FoliagePlugin harvest; harvest.lua in Scripts_parked)) + Charm (FACTION-FLIP: same creature fights for you 30 s, faction restored on expiry; v1.80 nudge chain: clear aggro + force nearest enemy each second) + Graverobber + Warmage gear (Top/Legs/Boots/Gloves, Artificer\'s Bench) + Familiar companion Fireball (F10) + Isabell look (F6) + aim facing (F7) | v1.64c fixes: sound arg counts, Mend sitDelaySec 0.4 s + VFX height, Feast RemoveStatusEffectByID 1-arg, Return Home home = bed near RespawnPoint (+ no-home guard) | hotkeys: F4 native-ranged probe, F6 Isabell look, F7 aim facing, F10 Familiar, right-click = deck cast (right-mouse on a utility card while the Spell Deck is open) | dev probes parked')
else
  log('script loaded with module errors - release kit disabled')
end
