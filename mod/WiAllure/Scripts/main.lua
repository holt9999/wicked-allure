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
local Statuses = load_module('statuses'); WI.Statuses = Statuses
local Projectiles = load_module('projectiles'); WI.Projectiles = Projectiles
local Raise = load_module('raise'); WI.Raise = Raise
local Tentacle = load_module('tentacle'); WI.Tentacle = Tentacle
local Graverobber = load_module('graverobber'); WI.Graverobber = Graverobber
local CastController = load_module('cast_controller'); WI.CastController = CastController
local StaffFX = load_module('stafffx'); WI.StaffFX = StaffFX -- v0.4: item light (school-coloured GuidingLight glow)
local Flight = load_module('flight'); WI.Flight = Flight -- v0.10: the Flight spell (MOVE_Flying for 12 s, cooldown 45 s)
local Charm = load_module('charm'); WI.Charm = Charm -- v0.34: the Charm spell (living target -> temporary servant)
-- v0.29: probe_attach module no longer loaded/bound (socket-attach experiment finished; F3/F4/F6/F7/PageUp../Home/End
-- keys freed). The file stays in Scripts as a dormant dev tool; load_module('probe_attach') to re-enable + bind keys.

if Registry and Events and Host and Statuses and Projectiles and Raise and Tentacle and Graverobber and CastController and StaffFX and Flight and Charm then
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
        if M.player then log('player found: ' .. tostring(obj_name(M.player))) end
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
      pcall(Graverobber.tick)
      pcall(Flight.tick) -- v0.10: Flight spell auto-land / cooldown
    end)
    if not ok then log('tick error: ' .. tostring(err)) end
  end

  LoopInGameThreadWithDelay(100, tick)
  LoopInGameThreadWithDelay(16, function() -- v0.4 aim-turn window + v0.12 flight vertical steering (pitch-driven climb/dive)
    pcall(CastController.loop)
    pcall(Flight.loop)
  end)
  -- v0.29: socket-attach probe unbound (keys F3/F4/F6/F7/PageUp/PageDown/Insert/Delete/Home/End freed)
  log('script loaded (Wicked Allure v0.35) - spells: Fireball, Storm Bolt, Frost Bolt, Drain Life, Tentacle Bloom, Raise the Dead, Charm, Flight; Graverobber 25% on kill -> Raise Dead | v0.35: temporary ally expiry paused during adult scenes too (AC_Sex Is Having Sex / Is In A Scene) + paused time added back')
else
  log('script loaded with module errors - release kit disabled')
end
