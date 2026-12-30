-- ===========================================================================
-- MODULE: Warmage (v0.98 -> v0.99) — the Mage outfit look for the crafted Warmage gear (PLAYER side).
--   History: v0.97 wrote the DT_Items SkeletalMeshes (FSoftObjectPath map) through the patch → game CRASH on
--   startup. v0.98 tried the same at runtime (MakeSoftObjectPath + TMap:Add) → CRASH again (FSoftObjectPath on
--   UE 5.6+ is FTopLevelAssetPath + Utf8 sub-path; UE4SS can't build/copy that value safely on this engine).
--   v0.99 NEVER touches FSoftObjectPath. The Warmage items stay the Nomads-cloned rows from the patch (names,
--   Velyra stats, light weights, own Warmage tag, Artificer's Bench recipes). This module gives the PLAYER the
--   Mage look instead: while a Warmage piece is in the player's EquipmentContainer, the game's own clothing
--   component for that slot (player.AC_AIEquipment BodyMesh / PantsMesh / BootsMesh - the Nomads mesh) is hidden
--   and our own SkeletalMeshComponent with the Mage mesh (MageTop / MageLegs / MageBoots, leader-posed from
--   player.Mesh - the same recipe isabell_look uses on the follower) is shown in its place.
--   In an AC_Sex scene the top + legs comps are hidden, boots stay. Taking the piece off removes our comp and
--   shows the game's comp again. Logs `warmage: ...`.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local Warmage = {}

local HANDLE_KEY = 'ItemHandle_60_EFC3446F4BEB3A00026CE2A9EAC341F7'
local IDENT = {
  Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 },
  Translation = { X = 0.0, Y = 0.0, Z = 0.0 },
  Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 },
}

-- v1.00: the PLAYER has no AC_AIEquipment component - the game's clothing comps are direct properties on
-- BP_Character_Player: BodyMesh / PantsMesh / FeetMesh (+ HandsMesh gloves, HeadMesh ...). The follower (AI)
-- actors use AC_AIEquipment (BodyMesh / PantsMesh / BootsMesh) - player_comp() checks both.
local PIECES = {
  { row = 'Equipment_WarmageTop',   var = 'BodyMesh',  game = { 'BodyMesh' },              mesh = '/Game/_Game/Models/Clothing/Mage/MageTop',   hideInScene = true },
  { row = 'Equipment_WarmageLegs',  var = 'PantsMesh', game = { 'PantsMesh' },             mesh = '/Game/_Game/Models/Clothing/Mage/MageLegs',  hideInScene = true },
  { row = 'Equipment_WarmageBoots', var = 'FeetMesh',  game = { 'FeetMesh', 'BootsMesh' }, mesh = '/Game/_Game/Models/Clothing/Mage/MageBoots', hideInScene = false },
}

local function player_comp(player, names)
  for _, nm in ipairs(names or {}) do
    local c = Host.get_comp(player, nm)
    if valid(c) then return c end
  end
  local equip = Host.get_comp(player, 'AC_AIEquipment')
  if valid(equip) then
    for _, nm in ipairs(names or {}) do
      local c = nil
      pcall(function() c = unwrap(idx(equip, nm)) end)
      if valid(c) then return c end
    end
  end
  return nil
end

-- BP bool-returning function with an out param
local function call_bool_fn(obj, fname)
  if obj == nil then return nil end
  local out = {}
  local ok, ret = pcall(function() return obj[fname](obj, out) end)
  if ok then
    local v = unwrap(idx(out, 'Result'))
    if v == nil then v = unwrap(idx(out, fname)) end
    if v == nil then
      for _, val in pairs(out) do
        local u = unwrap(val)
        if type(u) == 'boolean' then v = u; break end
      end
    end
    if v == nil then v = unwrap(ret) end
    return v
  end
  local ok2, ret2 = pcall(function() return obj[fname](obj) end)
  if ok2 then return unwrap(ret2) end
  return nil
end

-- AC_Sex scene check (same as charm.lua / isabell_look.lua): 'Is Having Sex' / 'Is In A Scene ' -> Runtime Scene Running
local function scene_comp_of(actor)
  if not valid(actor) then return nil end
  local c = Host.get_comp(actor, 'AC_Sex')
  if valid(c) then return c end
  local pc = unwrap(Host.call_first(actor, { 'GetController' }))
  if valid(pc) then c = Host.get_comp(pc, 'AC_Sex') end
  return valid(c) and c or nil
end

local function in_scene(actor)
  local c = scene_comp_of(actor)
  if not valid(c) then return false end
  local ok, res = pcall(function() return call_bool_fn(c, 'Is Having Sex') end)
  if ok and res == true then return true end
  local out = {}
  local ok2, ret = pcall(function() return c['Is In A Scene '](c, out) end)
  if ok2 then
    local v = unwrap(idx(out, 'Runtime Scene Running'))
    if v == nil then v = unwrap(idx(out, 'Result')) end
    if v == nil then for _, val in pairs(out) do local u = unwrap(val); if type(u) == 'boolean' then v = u; break end end end
    if v == nil then v = unwrap(ret) end
    if v == true then return true end
  end
  return false
end

local function asset_path(p)
  if p == nil or p == '' then return nil end
  if p:find('%.') then return p end
  return p .. '.' .. (p:match('([^/]+)$') or p)
end

local function load_asset(path)
  local full = asset_path(path)
  if full == nil then return nil end
  local ok1, a = pcall(StaticFindObject, full)
  a = ok1 and unwrap(a) or nil
  if valid(a) then return a end
  local ok2, b = pcall(LoadAsset, full)
  b = ok2 and unwrap(b) or nil
  if valid(b) then return b end
  return nil
end

local function set_skinned_mesh(comp, mesh)
  if not (valid(comp) and valid(mesh)) then return false end
  local tries = {
    function() comp:SetSkinnedAssetAndUpdate(mesh, true) end,
    function() comp:SetSkinnedAsset(mesh) end,
    function() comp:SetSkeletalMeshAsset(mesh) end,
    function() comp.SkinnedAsset = mesh end,
    function() comp.SkeletalMesh = mesh end,
  }
  for _, fn in ipairs(tries) do
    if pcall(fn) then return true end
  end
  return false
end

-- rows currently in the player's EquipmentContainer (worn armor) -> { [row] = true }
local function equipped_rows(player)
  local worn = {}
  local ec = Host.get_comp(player, 'EquipmentContainer')
  if not valid(ec) then return worn end
  local items = idx(ec, 'Items')
  if items == nil then return worn end
  local n = 0
  pcall(function() n = #items end)
  if type(n) ~= 'number' or n == 0 then pcall(function() n = items:GetArrayNum() end) end
  n = tonumber(n) or 0
  for i = 1, n do
    local it = nil
    pcall(function() it = unwrap(items[i]) end)
    if it ~= nil then
      local rn = nil
      pcall(function()
        local h = unwrap(idx(it, HANDLE_KEY))
        rn = tostring(unwrap(idx(h, 'RowName')):ToString())
      end)
      if rn ~= nil and rn ~= '' then worn[rn] = true end
    end
  end
  return worn
end

local function destroy_comp(comp)
  if valid(comp) then pcall(function() comp:K2_DestroyComponent(comp:GetOwner()) end) end
end

-- v1.02: two Lua handles of the same UObject don't compare equal -> compare engine addresses for change tests
local function addr_of(o)
  if not valid(o) then return nil end
  local a = nil
  pcall(function() a = o:GetAddress() end)
  return a
end

function Warmage.tick()
  local player = M.player
  if not valid(player) then return end
  -- v1.04: while the player is polymorphed (polymorph_probe.lua) hide our Mage look comps and pause
  if M.polymorphActive then
    for _, st in pairs(M.warmageShown or {}) do
      if valid(st.comp) then pcall(function() st.comp:SetVisibility(false, true) end) end
    end
    return
  end
  if M.warmageOwner ~= nil and M.warmageOwner ~= player then
    M.warmageShown = {} -- level/player change: old comps belong to the old player actor
    M.warmageScene = nil
    log('warmage: player changed - look state reset')
  end
  M.warmageOwner = player
  M.warmageShown = M.warmageShown or {}
  local worn = equipped_rows(player)
  local sc = in_scene(player)
  if sc ~= M.warmageScene then
    M.warmageScene = sc
    log(string.format('warmage: scene %s - top/legs %s', sc and 'started' or 'ended', sc and 'hidden' or 'shown again'))
  end
  local body = unwrap(idx(player, 'Mesh'))
  for _, piece in ipairs(PIECES) do
    local st = M.warmageShown[piece.var]
    local gameComp = player_comp(player, piece.game)
    local gameOk = valid(gameComp)
    local gameAddr = gameOk and addr_of(gameComp) or nil
    if worn[piece.row] then
      if st == nil or not valid(st.comp) or (gameOk and st.gameAddr ~= gameAddr) then
        if st ~= nil and valid(st.comp) then destroy_comp(st.comp) end
        M.warmageShown[piece.var] = nil
        st = nil
        local mesh = load_asset(piece.mesh)
        if mesh == nil then
          if not M.warmageMeshErr then
            M.warmageMeshErr = true
            log('warmage: mesh asset not found: ' .. tostring(piece.mesh))
          end
        elseif valid(body) then
          local skc = nil
          pcall(function() skc = unwrap(StaticFindObject('/Script/Engine.SkeletalMeshComponent')) end)
          if valid(skc) then
            local comp = nil
            pcall(function() comp = unwrap(player:AddComponentByClass(skc, false, IDENT, false)) end)
            if valid(comp) then
              pcall(function() comp:K2_AttachToComponent(body, FName('None'), 0, 0, 0, true) end)
              local okMesh = set_skinned_mesh(comp, mesh)
              pcall(function() comp:SetLeaderPoseComponent(body, true, true) end)
              pcall(function() comp:SetCollisionEnabled(0) end)
              pcall(function() comp:SetVisibility(true, true) end)
              st = { comp = comp, gameComp = gameComp, gameAddr = gameAddr, row = piece.row }
              M.warmageShown[piece.var] = st
              log(string.format('warmage: %s worn -> Mage mesh attached on %s (meshSet=%s, game comp %s)',
                piece.row, piece.var, tostring(okMesh), gameOk and 'hidden' or 'NOT FOUND'))
            else
              log(string.format('warmage: %s worn but AddComponentByClass failed', piece.row))
            end
          end
        end
      end
      if st ~= nil then
        if gameOk then pcall(function() gameComp:SetVisibility(false, true) end) end
        local hideNow = (sc == true) and piece.hideInScene == true
        if valid(st.comp) then pcall(function() st.comp:SetVisibility(not hideNow, true) end) end
      end
    elseif st ~= nil then
      destroy_comp(st.comp)
      if valid(st.gameComp) then pcall(function() st.gameComp:SetVisibility(true, true) end) end
      M.warmageShown[piece.var] = nil
      log('warmage: ' .. piece.var .. ' look removed (taken off)')
    end
  end
end

return Warmage
