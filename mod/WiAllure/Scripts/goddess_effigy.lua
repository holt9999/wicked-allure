-- ===========================================================================
-- MODULE: GoddessEffigy (v1.117) — "Effigy: Goddess" layer for an aimed customized follower.
--   The "Godess" (Velyra) look is just stock BaseFemale UE5 parts (exports verified 2026-12-31):
--     body material slots on SM_BaseFemale_UE5_Optimized: MI_Skin_{Torso,Face,Legs,Arms}_Godess + MI_EyeDaz_Godess
--     hair: SK_FHairA10 + MI_Hair, relative placement from BP_Godess (-166, 3, 0 / pitch -90 / scale 1,1,1)
--   No jewelry parts (GodessArmor/EO*) and no aura VFX (NS_Aura_Custom* = FPS killer; maybe genie-only later).
--   Layering: the follower keeps her own armour / outfit / scale; we only override the 5 body material slots
--   (SetMaterial, snapshot + restore) and the SM_Hair comp (mesh/material/placement, snapshot + restore), and
--   hide her own customization hair cards while the Goddess hair is on. The customization fingerprint (same
--   read_guard as isabell_look.lua) makes the layer YIELD to a Fleshmark/preset: our materials + hair are
--   restored and the new preset look stays; her armour etc. is never touched.
--   One effigy per follower: casting this on a Young Isabelle follower releases the Isabelle layer first and
--   isabell_look.toggle releases this layer when Young Isabelle is cast on a Goddess follower.
--   Session-only (servant GUID key, survives area transitions; not written to disk).
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx = Host.valid, Host.unwrap, Host.idx

local LOOK = WI.IsabellLook -- loaded before this module in main.lua; exports helpers in isabell_look.lua

local Goddess = {}

local DEFAULTS = {
  enabled = true,
  humanOnly = true,
  aimRangeCm = 450.0, -- v1.124: back to 450 (600/160 picked a nearby follower when aiming at a bench follower; stations = pak)
  aimSideCm = 110.0,  -- v1.124: back to 110
  yieldToPreset = true,
  hideOwnHair = true,
  hideCuffs = true,
  animClass = nil,
  idleAnim = nil,
  armor = nil,
  materials = {},
  materialRoles = { 'Torso', 'Face', 'Legs', 'Arms', 'Eye' },
  hair = nil,
}

local function cfg()
  local o = {}
  for k, v in pairs(DEFAULTS) do o[k] = v end
  for k, v in pairs((WI.Registry and WI.Registry.GODDESS_EFFIGY) or {}) do o[k] = v end
  return o
end

local function tag() return 'goddess: ' end

-- ---------------------------------------------------------------------------
-- body material slots: map the 5 Goddess MIs onto the current slots by role (label match), positional fallback
-- ---------------------------------------------------------------------------
local function plan_slots(body, mats, roles)
  local n = 0
  pcall(function() n = body:GetNumMaterials() end)
  n = tonumber(n) or 0
  if n <= 0 then n = #mats end
  local labels = {}
  for i = 0, n - 1 do
    local m = nil
    pcall(function() m = body:GetMaterial(i) end)
    labels[i] = LOOK.obj_label(unwrap(m))
  end
  local slots, used = {}, {}
  for r, role in ipairs(roles or {}) do
    local mat = mats[r]
    if mat ~= nil then
      local low = tostring(role):lower()
      local found = nil
      for i = 0, n - 1 do
        local lb = labels[i]
        if not used[i] and type(lb) == 'string' and lb:lower():find(low, 1, true) then found = i; break end
      end
      if found == nil then
        local pos = r - 1
        if pos < n and not used[pos] then found = pos end
      end
      if found ~= nil then
        used[found] = true
        slots[#slots + 1] = { index = found, role = tostring(role), mat = mat, want = tostring(LOOK.obj_label(mat)) }
      end
    end
  end
  return slots, labels, n
end

local function restore_body(entry)
  local n = 0
  for _, s in ipairs(entry.slots or {}) do
    if valid(s.comp) and valid(s.old) then
      pcall(function() s.comp:SetMaterial(s.index, s.old) end)
      n = n + 1
    end
  end
  return n
end

-- ---------------------------------------------------------------------------
-- hair: swap the follower's SM_Hair comp to SK_FHairA10 + MI_Hair at BP_Godess's placement (snapshot/restore)
-- ---------------------------------------------------------------------------
local function find_hair_comp(actor)
  for _, nm in ipairs({ 'SM_Hair', 'Hair', 'HairMesh' }) do
    local x = Host.get_comp(actor, nm)
    if valid(x) then return x end
  end
  return LOOK.own_hair_comp(actor)
end

local function snapshot_hair(hc)
  local old = { mats = {} }
  local rel = LOOK.read_rel(hc)
  old.loc, old.rot, old.scale = rel.loc, rel.rot, rel.scale
  pcall(function() old.mesh = unwrap(idx(hc, 'SkeletalMeshAsset')) or unwrap(idx(hc, 'SkinnedAsset')) or unwrap(idx(hc, 'SkeletalMesh')) end)
  pcall(function() old.anim = unwrap(hc:GetAnimInstanceClass()) end)
  local n = 0
  pcall(function() n = hc:GetNumMaterials() end)
  n = tonumber(n) or 0
  for i = 0, n - 1 do
    local m = nil
    pcall(function() m = hc:GetMaterial(i) end)
    old.mats[i] = unwrap(m)
  end
  old.n = n
  return old
end

local function apply_hair_g(actor, entry, c)
  local h = c.hair
  if h == nil or h.mesh == nil then return false, 'no hair config' end
  local hc = find_hair_comp(actor)
  if not valid(hc) then return false, 'hair comp not found' end
  local mesh = LOOK.load_asset(h.mesh)
  if mesh == nil then return false, 'hair mesh asset not found (' .. tostring(h.mesh) .. ')' end
  local mat = LOOK.load_asset(h.material)
  if not valid(mat) then return false, 'hair material asset not found (' .. tostring(h.material) .. ')' end
  entry.hairComp = hc
  entry.hairOld = snapshot_hair(hc)
  local okM = LOOK.set_skinned_mesh(hc, mesh)
  local n = 0
  pcall(function() n = hc:GetNumMaterials() end)
  n = tonumber(n) or 0
  if n <= 0 then n = 1 end
  for i = 0, n - 1 do pcall(function() hc:SetMaterial(i, mat) end) end
  LOOK.set_rel(hc, h.loc, h.rot, h.scale)
  local meshName = LOOK.hair_mesh_name(hc)
  local matName = LOOK.mat_name(hc)
  local want = tostring(h.material):match('([^/]+)$') or 'MI_Hair'
  entry.hairMeshName = meshName
  entry.hairMatName = (LOOK.mat_is(matName, want)) and want or nil
  entry.ownHair = LOOK.hide_own_hair(actor, entry, c) -- hide her own customization hair cards (if separate comp)
  log(string.format('%shair -> mesh=%s (set=%s) mat=%s (want %s) slots=%d ownHair=%s', tag(),
    tostring(meshName), tostring(okM), tostring(matName), tostring(want), n, tostring(entry.ownHair)))
  if not okM then return false, 'hair mesh set failed' end
  return true, 'ok'
end

local function restore_hair_g(entry)
  LOOK.show_own_hair(entry)
  local hc, old = entry.hairComp, entry.hairOld
  if not (valid(hc) and old ~= nil) then return false end
  if valid(old.mesh) then LOOK.set_skinned_mesh(hc, old.mesh) end
  for i = 0, (old.n or 0) - 1 do
    local m = old.mats[i]
    if valid(m) then pcall(function() hc:SetMaterial(i, m) end) end
  end
  if valid(old.anim) then pcall(function() hc:SetAnimInstanceClass(old.anim) end) end
  LOOK.set_rel(hc, old.loc, old.rot, old.scale)
  return true
end

-- ---------------------------------------------------------------------------
-- v1.122: Velyra's jewellery/armour (GodessArmor: EONeck, EOThighRight, EOShinLeft, EOForearmLeft) as own skeletal
-- mesh components leader-posed from her body (same pattern as isabell_look's Mage clothes). Their mesh materials
-- are already MI_LegendaryGodess_*; no aura/particles (user: "cosmetically without the particles").
-- ---------------------------------------------------------------------------
local function add_armor(actor, body, entry, c)
  local pieces = c.armor or {}
  if #pieces == 0 then return 0, 0, '' end
  local skc = nil
  pcall(function() skc = StaticFindObject('/Script/Engine.SkeletalMeshComponent') end)
  skc = unwrap(skc)
  if not valid(skc) then return 0, #pieces, 'SkeletalMeshComponent class not found' end
  local IDENT = {
    Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 },
    Translation = { X = 0.0, Y = 0.0, Z = 0.0 },
    Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 },
  }
  local n, errs = 0, {}
  for _, piece in ipairs(pieces) do
    local mesh = LOOK.load_asset(piece.mesh)
    if mesh == nil then
      errs[#errs + 1] = tostring(piece.name) .. ': asset not found'
    else
      local comp = nil
      local okA, errA = pcall(function() comp = unwrap(actor:AddComponentByClass(skc, false, IDENT, false)) end)
      if not (okA and valid(comp)) then
        errs[#errs + 1] = tostring(piece.name) .. ': AddComponentByClass failed (' .. tostring(errA) .. ')'
      else
        pcall(function() comp:K2_AttachToComponent(body, FName('None'), 0, 0, 0, true) end)
        local okS = LOOK.set_skinned_mesh(comp, mesh)
        pcall(function() comp:SetLeaderPoseComponent(body, true, true) end)
        pcall(function() comp:SetCollisionEnabled(0) end)
        pcall(function() comp:SetVisibility(true, true) end)
        if not okS then errs[#errs + 1] = tostring(piece.name) .. ': mesh set failed' end
        entry.parts[#entry.parts + 1] = { comp = comp, name = tostring(piece.name) }
        n = n + 1
      end
    end
  end
  return n, #pieces, table.concat(errs, '; ')
end

local function destroy_armor(entry)
  for _, p in ipairs(entry.parts or {}) do
    local comp = p.comp
    if valid(comp) then
      local ok = pcall(function() comp:K2_DestroyComponent(comp:GetOwner()) end)
      if not ok then pcall(function() comp:DestroyComponent(true) end) end
    end
  end
  entry.parts = {}
end

-- ---------------------------------------------------------------------------
-- entry lifecycle
-- ---------------------------------------------------------------------------
-- v1.121: read the current anim class robustly (GetAnimInstanceClass returned nil in the live 05:45 run ->
-- old anim class was never snapshotted!) - property fallback 'AnimClass'
local function read_anim_class(body)
  if not valid(body) then return nil end
  local c = nil
  pcall(function() c = unwrap(body:GetAnimInstanceClass()) end)
  if not valid(c) then pcall(function() c = unwrap(idx(body, 'AnimClass')) end) end
  if valid(c) then return c end
  return nil
end

local function anim_short(lab)
  local s = tostring(lab or '')
  return s:match('([%w_]+_C)$') or s
end

local function set_anim_mode(entry, mode)
  if entry == nil or entry.animTarget == nil or entry.animMode == mode then return end
  if not valid(entry.actor) then return end
  local body = unwrap(idx(entry.actor, 'Mesh'))
  if not valid(body) or LOOK.set_anim_class == nil then return end
  local want = (mode == 'fight') and entry.animOld or entry.animTarget
  if not valid(want) then return end
  local ok = LOOK.set_anim_class(body, want)
  entry.animMode = mode
  log(tag() .. tostring(entry.name) .. ' anim mode -> ' .. tostring(mode) .. ' (' .. tostring(anim_short((mode == 'fight') and entry.animOldLabel or entry.animLabel)) .. ', ok=' .. tostring(ok) .. ')')
end

local function restore_anim(entry)
  local body = nil
  if valid(entry.actor) then body = unwrap(idx(entry.actor, 'Mesh')) end
  if valid(body) and valid(entry.animOld) and LOOK.set_anim_class ~= nil then
    local ok = LOOK.set_anim_class(body, entry.animOld)
    log(tag() .. 'anim class restored for ' .. tostring(entry.name) .. ' (' .. tostring(anim_short(entry.animLabel)) .. ' -> ' .. tostring(anim_short(entry.animOldLabel)) .. ', ok=' .. tostring(ok) .. ')')
  end
  entry.animOld, entry.animTarget, entry.animLabel, entry.animOldLabel, entry.animMode = nil, nil, nil, nil, nil
end

-- ---------------------------------------------------------------------------
-- v1.126 (user: 'the goddess didnt play the proper anim during the scene. she just played idle anim'):
-- keep her own ABP_NPC (so attack + scene montages always work) and play Velyra's floating idle AnimSequence
-- 01_idle as a looping dynamic montage on ABP_NPC's DefaultSlot (same call familiar.lua uses for the staff cast
-- anim). Scene / attack montages go to the same slot -> they replace the idle overlay automatically; when they
-- end (current active montage no longer ours) the tick starts the idle overlay again.
-- ---------------------------------------------------------------------------
local function same_obj(a, b)
  if a == nil or b == nil then return false end
  local aa, ab = nil, nil
  pcall(function() aa = a:GetAddress() end)
  pcall(function() ab = b:GetAddress() end)
  if aa ~= nil and ab ~= nil then return aa == ab end
  return a == b
end

local function anim_inst_of(entry)
  local mesh = nil
  if valid(entry.actor) then mesh = unwrap(idx(entry.actor, 'Mesh')) end
  if not valid(mesh) then return nil, nil end
  local inst = nil
  pcall(function() inst = unwrap(Host.call_first(mesh, { 'GetAnimInstance' })) end)
  if not valid(inst) then return mesh, nil end
  return mesh, inst
end

local function active_montage(entry)
  local mesh, inst = anim_inst_of(entry)
  if not valid(inst) then return nil, nil end
  local m = nil
  pcall(function() m = unwrap(inst:GetCurrentActiveMontage()) end)
  return inst, m
end

local function idle_stop(entry, c)
  if entry == nil then return end
  local ia = (c and c.idleAnim) or (WI.Registry and WI.Registry.GODDESS_EFFIGY and WI.Registry.GODDESS_EFFIGY.idleAnim) or {}
  local _, inst = anim_inst_of(entry)
  if valid(inst) then
    pcall(function() inst:StopSlotAnimation(tonumber(ia.blendOut) or 0.25, FName(ia.slot or 'DefaultSlot')) end)
  end
  entry.idleMontage, entry.idlePlaying = nil, false
end

local function idle_start(entry, c)
  local ia = c.idleAnim
  if ia == nil or ia.seq == nil then return false end
  local _, inst = anim_inst_of(entry)
  if not valid(inst) then return false end
  local seq = LOOK.load_asset(ia.seq)
  if seq == nil then
    if not entry.idleErrLogged then
      entry.idleErrLogged = true
      log(tag() .. 'idle anim asset not found (' .. tostring(ia.seq) .. ')')
    end
    return false
  end
  local montage = nil
  local ok = pcall(function()
    montage = inst:PlaySlotAnimationAsDynamicMontage(seq, FName(ia.slot or 'DefaultSlot'), tonumber(ia.blendIn) or 0.2,
      tonumber(ia.blendOut) or 0.25, tonumber(ia.rate) or 1.0, math.floor(tonumber(ia.loops) or 999), -1.0, 0.0)
  end)
  if ok and montage ~= nil then
    entry.idleMontage = unwrap(montage)
    entry.idlePlaying = true
    if not entry.idleLogged then
      entry.idleLogged = true
      log(tag() .. tostring(entry.name) .. ' floating idle overlay started (01_idle on DefaultSlot; scene/attack montages replace it and the overlay returns after)')
    end
    return true
  end
  if not entry.idleFailLogged then
    entry.idleFailLogged = true
    log(tag() .. 'floating idle overlay FAILED to start on ' .. tostring(entry.name) .. ' (PlaySlotAnimationAsDynamicMontage ok=' .. tostring(ok) .. ')')
  end
  return false
end

local function revert_entry(entry)
  if entry == nil then return end
  if not entry.yielded then
    idle_stop(entry, nil)
    restore_body(entry)
    restore_hair_g(entry)
    restore_anim(entry)
  end
  destroy_armor(entry)
  if LOOK.restore_cuffs ~= nil then LOOK.restore_cuffs(entry) end
  entry.cuffsHidden = 0
  -- v1.118: effigy stats back out on cancel (no-op after a yield already released them)
  if WI.EffigyStats ~= nil then pcall(WI.EffigyStats.restore, entry.actor, entry, tag()) end
  entry.slots = {}
  entry.hairOld = nil
end

local function check_entry(entry, c)
  if not valid(entry.actor) then return false, 'actor invalid' end
  local body = unwrap(idx(entry.actor, 'Mesh'))
  if not valid(body) then return false, 'no body Mesh comp' end
  -- Fleshmark / preset overwrite -> yield our layer (restore her own materials + hair; new preset look stays)
  if entry.guard ~= nil and c.yieldToPreset ~= false then
    local cur = LOOK.read_guard(entry.actor)
    if cur ~= nil and cur ~= entry.guard then
      if entry.guardDeferTick ~= nil and (M.ticks or 0) < entry.guardDeferTick then
        entry.guard = cur -- fresh spawn: the game's customization/hair load may still settle
      else
        entry.guard = cur
        entry.yielded = true
        idle_stop(entry, c)
        restore_body(entry)
        restore_hair_g(entry)
        restore_anim(entry)
        destroy_armor(entry)
        if LOOK.restore_cuffs ~= nil then LOOK.restore_cuffs(entry) end
        entry.cuffsHidden = 0
        -- v1.118: the Goddess layer yields fully -> its base stats go too
        if WI.EffigyStats ~= nil then pcall(WI.EffigyStats.restore, entry.actor, entry, tag()) end
        entry.slots = {}
        entry.hairOld = nil
        entry.hairComp = nil
        entry.hairMeshName, entry.hairMatName = nil, nil
        log(tag() .. tostring(entry.name) .. ' customization changed by game/Fleshmark - yielding the Goddess layer (her own/new preset look stays) (' .. tostring(cur) .. ')')
        return true
      end
    end
  end
  if not entry.yielded then
    for _, s in ipairs(entry.slots or {}) do
      local cur = nil
      if valid(s.comp) then pcall(function() cur = s.comp:GetMaterial(s.index) end) end
      local label = LOOK.obj_label(unwrap(cur))
      if not (label ~= nil and tostring(label):find(s.want, 1, true)) then
        return false, 'material slot ' .. tostring(s.index) .. ' (' .. tostring(s.role) .. ') replaced (' .. tostring(label) .. ')'
      end
    end
    if entry.hairComp ~= nil and (M.ticks or 0) >= (entry.hairDeferTick or 0) then
      if not valid(entry.hairComp) then return false, 'hair comp invalid' end
      local curName = LOOK.hair_mesh_name(entry.hairComp)
      if entry.hairMeshName ~= nil and curName ~= nil and curName ~= entry.hairMeshName then
        return false, 'hair mesh replaced by game (' .. tostring(curName) .. ')'
      end
      if entry.hairMatName ~= nil then
        local curMat = LOOK.mat_name(entry.hairComp)
        if curMat ~= nil and not LOOK.mat_is(curMat, entry.hairMatName) then
          return false, 'hair material replaced by game (' .. tostring(curMat) .. ')'
        end
      end
    end
    if entry.ownHairComp ~= nil and entry.ownHairHidden and entry.ownHairWasVisible ~= false then
      if not valid(entry.ownHairComp) then return false, 'own hair comp invalid' end
      local okv, vis = pcall(function() return entry.ownHairComp:IsVisible() end)
      if okv and vis == true then return false, 'own hair comp shown by game' end
    end
    -- v1.122: slave collars/cuffs stay hidden + the Velyra armour pieces stay present
    if type(entry.cuffs) == 'table' and entry.cuffsHidden ~= nil and entry.cuffsHidden > 0 and LOOK.cuffs_intact ~= nil then
      local okc, cwhy = LOOK.cuffs_intact(entry)
      if not okc then return false, cwhy end
    end
    local wantArmor = #(c.armor or {})
    if wantArmor > 0 then
      if #(entry.parts or {}) < wantArmor then return false, 'armour parts ' .. #(entry.parts or {}) .. '/' .. wantArmor end
      for _, p in ipairs(entry.parts) do
        if not valid(p.comp) then return false, 'armour comp ' .. tostring(p.name) .. ' invalid' end
      end
    end
    -- v1.120/v1.121: expected anim class on the body mesh: ABP_Godess when idle, her own (ABP_NPC) in 'fight'
    -- mode so her punch/cast montages can play (the game can also reset anim classes on stuns etc.)
    if entry.animTarget ~= nil and (M.ticks or 0) >= (entry.hairDeferTick or 0) then
      local body2 = unwrap(idx(entry.actor, 'Mesh'))
      if valid(body2) then
        local cur = read_anim_class(body2)
        local lab = cur ~= nil and LOOK.obj_label(cur) or nil
        if lab ~= nil then
          local want = anim_short(entry.animMode == 'fight' and entry.animOldLabel or entry.animLabel)
          if want ~= '' and not tostring(lab):find(want, 1, true) then
            return false, 'anim class replaced by game (' .. tostring(lab) .. ')'
          end
        end
      end
    end
  end
  -- v1.118: effigy base stats - concede to other-mod gear / re-grant when it is gone
  if WI.EffigyStats ~= nil then pcall(WI.EffigyStats.verify, entry.actor, entry, c.stats or (WI.Registry and WI.Registry.EFFIGY_STATS), tag()) end
  return true
end

local function apply_layer(f, key, c, why)
  local _, guid, sname = LOOK.look_key(f)
  local entry = { actor = f, name = sname or LOOK.short_name(f), slots = {}, parts = {}, guid = guid }
  local body = unwrap(idx(f, 'Mesh'))
  if not valid(body) then
    log(tag() .. 'follower ' .. tostring(entry.name) .. ' has no Mesh component - effigy skipped')
    return nil
  end
  local mats = {}
  for i, path in ipairs(c.materials or {}) do
    local m = LOOK.load_asset(path)
    if not valid(m) then
      log(tag() .. 'material asset not found: ' .. tostring(path))
      return nil
    end
    mats[i] = m
  end
  entry.guardBefore = LOOK.read_guard(f)
  local plan, labels, n = plan_slots(body, mats, c.materialRoles)
  if #plan < #mats then
    log(string.format('%sonly mapped %d/%d material slots (mesh has %d slots)', tag(), #plan, #mats, n))
  end
  for _, s in ipairs(plan) do
    local old = nil
    pcall(function() old = unwrap(body:GetMaterial(s.index)) end)
    s.comp, s.old = body, old
    local ok = pcall(function() body:SetMaterial(s.index, s.mat) end)
    local cur = nil
    pcall(function() cur = unwrap(body:GetMaterial(s.index)) end)
    entry.slots[#entry.slots + 1] = s
    log(string.format('%sslot %d (%s) %s -> %s (ok=%s)', tag(), s.index, s.role, tostring(labels[s.index]), tostring(LOOK.obj_label(cur)), tostring(ok)))
  end
  local hOk, hErr = false, 'no hair'
  if c.hair ~= nil and c.hair.mesh ~= nil then
    entry.hairDeferTick = (M.ticks or 0) + 15 -- 1.5 s: don't judge the hair comp while the mesh swap settles
    hOk, hErr = apply_hair_g(f, entry, c)
  else
    hOk, hErr = true, 'off'
  end
  entry.hairOk, entry.hairErr = hOk, hErr
  -- v1.122: hide the slave collars/cuffs + add the Velyra armour pieces (cosmetic, no aura particles)
  if LOOK.hide_cuffs ~= nil then entry.cuffState = LOOK.hide_cuffs(f, entry, c) end
  local armN, armWant, armErr = add_armor(f, body, entry, c)
  entry.armorN, entry.armorErr = armN, armErr
  -- v1.120: Velyra's AnimBP ABP_Godess_C on the body mesh = floating staff idle (01_idle). No locomotion in it.
  -- v1.121: snapshot the old anim class via read_anim_class (+ ABP_NPC fallback = every follower's own anim BP);
  -- 'fight' mode (Goddess.on_attack) puts her own anim class back for a few seconds so punch/cast montages play.
  local aOk, aErr = true, 'off'
  if c.animClass ~= nil and c.animClass ~= '' and LOOK.resolve_anim_class ~= nil then
    local cls = LOOK.resolve_anim_class(c.animClass)
    if valid(cls) then
      local old = read_anim_class(body)
      if not valid(old) and c.animClassBase ~= nil and c.animClassBase ~= '' then
        old = LOOK.resolve_anim_class(c.animClassBase) -- fallback: the followers' own ABP_NPC
      end
      entry.animOld = old
      entry.animOldLabel = LOOK.obj_label(old)
      entry.animTarget = cls
      entry.animLabel = LOOK.obj_label(cls)
      entry.animMode = 'goddess'
      aOk = LOOK.set_anim_class(body, cls)
      aErr = aOk and 'set' or 'set failed'
      local cur = read_anim_class(body)
      log(string.format('%sanim class %s -> %s (ok=%s, readback=%s)', tag(), tostring(anim_short(entry.animOldLabel)),
        tostring(anim_short(entry.animLabel)), tostring(aOk), tostring(anim_short(cur ~= nil and LOOK.obj_label(cur) or nil))))
    else
      aOk, aErr = false, 'anim class asset not resolved (' .. tostring(c.animClass) .. ')'
      log(tag() .. aErr)
    end
  end
  entry.animOk, entry.animErr = aOk, aErr
  entry.guard = LOOK.read_guard(f)
  entry.guardDeferTick = (M.ticks or 0) + 25 -- 2.5 s spawn-settle window (adopt customization changes)
  entry.sceneOn = nil
  -- v1.118: Velyra base stats for survival (granted only when she has no other-mod equipment bonuses)
  if WI.EffigyStats ~= nil then
    pcall(WI.EffigyStats.apply, f, entry, c.stats or (WI.Registry and WI.Registry.EFFIGY_STATS), tag())
  end
  M.goddessApplied[key] = entry
  log(string.format('%sEffigy: Goddess applied to %s [%s] - slots %d/%d, hair=%s (%s), armour=%d/%d (%s), cuffs=%s, anim=%s (%s)', tag(),
    entry.name, tostring(why), #entry.slots, #mats, tostring(hOk), tostring(hErr), armN, armWant, armErr ~= '' and armErr or 'ok',
    tostring(entry.cuffState), tostring(aOk), tostring(aErr)))
  return entry
end

-- ---------------------------------------------------------------------------
-- public API
-- ---------------------------------------------------------------------------
-- release the Goddess layer from one follower (used when Young Isabelle is cast on her)
function Goddess.release_follower(actor, why)
  if LOOK == nil or not valid(actor) then return false end
  M.goddessChosen = M.goddessChosen or {}
  M.goddessApplied = M.goddessApplied or {}
  M.goddessReapply = M.goddessReapply or {}
  local key, _, sname = LOOK.look_key(actor)
  local entry = M.goddessApplied[key]
  if not M.goddessChosen[key] and entry == nil then return false end
  M.goddessChosen[key] = nil
  if entry ~= nil then revert_entry(entry) end
  M.goddessApplied[key] = nil
  M.goddessReapply[key] = nil
  log(tag() .. 'the Goddess effigy is released from ' .. tostring(sname or LOOK.short_name(actor)) .. ' (' .. tostring(why) .. ')')
  return true
end

-- cast / cancel on the follower under the crosshair (projectiles.cast -> IsabellLook.cast_effigy -> here)
function Goddess.toggle(player, how)
  if LOOK == nil then log(tag() .. 'IsabellLook helpers missing - effigy disabled'); return false end
  local c = cfg()
  if c.enabled == false then return false end
  player = player or M.player
  M.goddessChosen = M.goddessChosen or {}
  M.goddessApplied = M.goddessApplied or {}
  local f = LOOK.aim_pick(player, c)
  if f == nil then
    log(string.format('%seffigy - no follower under the crosshair (aim at a follower within ~%.1f m)', tag(), (tonumber(c.aimRangeCm) or 450.0) / 100.0))
    if valid(player) then pcall(function() Host.hint(player, 'Effigy: aim at a follower', 2.0) end) end
    return false
  end
  local key, guid, sname = LOOK.look_key(f)
  local nm = sname or LOOK.short_name(f)
  if M.goddessChosen[key] then
    M.goddessChosen[key] = nil
    local entry = M.goddessApplied[key]
    if entry ~= nil then revert_entry(entry) end
    M.goddessApplied[key] = nil
    if M.goddessReapply ~= nil then M.goddessReapply[key] = nil end
    log(tag() .. 'the effigy fades - the Goddess leaves ' .. nm .. ' (cast cancelled)')
    if valid(player) then pcall(function() Host.hint(player, 'The effigy fades', 2.0) end) end
    return true
  end
  -- one effigy per follower: drop Young Isabelle first if she wears it
  if LOOK.release_follower ~= nil then pcall(LOOK.release_follower, f, 'Effigy: Goddess cast on her') end
  local entry = M.goddessApplied[key]
  if not (entry ~= nil and valid(entry.actor)) then entry = apply_layer(f, key, c, 'Effigy') end
  if entry == nil then
    M.goddessChosen[key] = nil
    log(tag() .. 'effigy for ' .. nm .. ' could NOT be applied (see log above)')
    if valid(player) then pcall(function() Host.hint(player, 'Effigy: could not be applied', 2.5) end) end
    return false
  end
  M.goddessChosen[key] = true
  log(tag() .. 'Effigy: Goddess answers - applied to ' .. nm .. ' (cast)')
  if valid(player) then pcall(function() Host.hint(player, 'The Goddess answers', 2.0) end) end
  return true
end

-- v1.121 (user: 'make sure what we have works in a fight'): called from familiar_native.lua on every follower
-- AttackMelee (before Familiar.cast_for) - switches the Goddess follower's body AnimClass back to her own anim
-- BP (+ABP_NPC) for 2.5 s so the punch / staff cast montage can play; the floating ABP_Godess idle returns after.
function Goddess.on_attack(actor)
  if not valid(actor) then return end
  local ak = nil
  pcall(function() ak = tostring(actor:GetAddress()) end)
  if ak == nil then return end
  M.goddessFightUntil = M.goddessFightUntil or {}
  M.goddessFightUntil[ak] = os.clock() + 2.5
  for _, entry in pairs(M.goddessApplied or {}) do
    if entry.animTarget ~= nil and valid(entry.actor) then
      local a2 = nil
      pcall(function() a2 = tostring(entry.actor:GetAddress()) end)
      if a2 == ak then set_anim_mode(entry, 'fight') end
    end
  end
end

-- 10 Hz tick from main.lua (same scan/throttle/spawn-settle shape as IsabellLook.tick)
function Goddess.tick()
  if LOOK == nil then return end
  local c = cfg()
  M.goddessChosen = M.goddessChosen or {}
  M.goddessApplied = M.goddessApplied or {}
  -- v1.125 (user: 'the goddess didnt play the proper anim during the scene. she just played idle anim'):
  -- anim mode sync at FULL 10 Hz and for every applied entry (even ones the 0.5 s scan doesn't see while a scene
  -- plays). 'fight' mode = her own ABP_NPC so punch/cast montages AND scene montages play; ABP_Godess (floating
  -- idle loop) otherwise. Fight = 2.5 s window after AttackMelee; scene = LOOK.in_scene(follower, player).
  for _, entry in pairs(M.goddessApplied) do
    if c.idleAnim ~= nil and valid(entry.actor) and not entry.yielded then
      local ak = nil
      pcall(function() ak = tostring(entry.actor:GetAddress()) end)
      local untilT = (M.goddessFightUntil ~= nil and ak ~= nil) and (M.goddessFightUntil[ak] or 0) or 0
      local fighting = os.clock() < untilT
      local inScene = false
      if LOOK.in_scene ~= nil then pcall(function() inScene = LOOK.in_scene(entry.actor, M.player) end) end
      local _, cur = active_montage(entry)
      local oursActive = entry.idleMontage ~= nil and same_obj(cur, entry.idleMontage)
      entry.idlePlaying = oursActive
      if inScene or fighting then
        -- scene / attack montages own the slot now: log once per scene; idle overlay resumes when it is over
        if inScene and not entry.sceneAnimLogged then
          entry.sceneAnimLogged = true
          log(tag() .. tostring(entry.name) .. ' in a scene - idle overlay paused (scene animation plays on her own anims; overlay returns after)')
        elseif fighting and not inScene and not entry.fightAnimLogged then
          entry.fightAnimLogged = true
        end
      else
        if entry.sceneAnimLogged then
          entry.sceneAnimLogged = nil
          log(tag() .. tostring(entry.name) .. ' scene over - floating idle overlay back')
        end
        entry.fightAnimLogged = nil
        if not oursActive then idle_start(entry, c) end
      end
    end
  end
  if next(M.goddessChosen) == nil and next(M.goddessApplied) == nil then return end
  if ((M.ticks or 0) % 5) ~= 0 then return end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return end
  local player = M.player
  local seen = {}
  M.goddessReapply = M.goddessReapply or {}
  M.goddessSpawnTick = M.goddessSpawnTick or {}
  local function throttle(key)
    local nowT = os.clock()
    local rt = M.goddessReapply[key]
    if rt == nil or (nowT - rt.first) > 15.0 then
      rt = { n = 0, first = nowT }
      M.goddessReapply[key] = rt
    end
    return rt
  end
  for _, cand in ipairs(arr) do
    local f = unwrap(cand)
    if valid(f) and f ~= player then
      local nm = tostring(Host.obj_name(f))
      local isHuman = nm:find('Customized', 1, true) ~= nil
      if (c.humanOnly == false) or isHuman then
        local key = LOOK.look_key(f)
        if M.goddessChosen[key] then
          seen[key] = true
          local entry = M.goddessApplied[key]
          if entry ~= nil and valid(entry.actor) then
            local okNow, why = check_entry(entry, c)
            if not okNow then
              local rt = throttle(key)
              rt.n = rt.n + 1
              if rt.n <= 3 then
                log(tag() .. tostring(entry.name) .. ' lost the Goddess layer (' .. tostring(why) .. ') - re-applying [' .. rt.n .. '/3]')
                revert_entry(entry)
                M.goddessApplied[key] = nil
                entry = apply_layer(f, key, c, 're-apply: ' .. tostring(why))
              elseif rt.n == 4 then
                log(tag() .. tostring(entry.name) .. ' re-apply throttled (still: ' .. tostring(why) .. ') - no more re-applies for 15s')
              end
            elseif entry.yielded and M.goddessApplied[key] == entry then
              -- yield (Fleshmark/preset): our layer is already gone (materials + hair restored; her armour/scale
              -- were never touched) -> release the choice so the NEXT cast calls the Goddess onto her anew
              -- (one cast re-applies; without this the first cast only cleared the yielded state)
              M.goddessChosen[key] = nil
              M.goddessApplied[key] = nil
              M.goddessReapply[key] = nil
              M.goddessSpawnTick[key] = nil
              log(tag() .. 'effigy released after yield - cast again to call the Goddess onto her anew')
            end
            -- (v1.125: anim mode sync moved to the top of tick so it also runs for entries the scan doesn't see,
            -- e.g. during scenes, and at full 10 Hz)
          else
            if entry ~= nil then M.goddessApplied[key] = nil end
            if M.goddessSpawnTick[key] == nil then M.goddessSpawnTick[key] = (M.ticks or 0) end
            if (M.ticks or 0) - M.goddessSpawnTick[key] >= 10 then
              local rt = throttle(key)
              if rt.n < 3 then
                rt.n = rt.n + 1
                local e2 = apply_layer(f, key, c, 'chosen')
                if e2 ~= nil then
                  M.goddessReapply[key] = nil
                  M.goddessSpawnTick[key] = nil
                else
                  log(tag() .. 'could not dress chosen follower ' .. tostring(LOOK.short_name(f)) .. ' (attempt ' .. rt.n .. '/3)')
                end
              elseif rt.n == 3 then
                rt.n = 4
                log(tag() .. 'could not dress chosen follower ' .. tostring(LOOK.short_name(f)) .. ' - retry paused for 15s')
              end
            end
          end
        end
      end
    end
  end
  for key, entry in pairs(M.goddessApplied) do
    if not seen[key] or not valid(entry.actor) then
      if valid(entry.actor) then
        -- v1.123: temporarily out of the FindAllOf scan (scene playing) -> KEEP the layer; only a gone actor clears
      else
        -- actor gone (area transition / despawn): GUID choices are kept so the tick re-dresses her in the new area;
        -- actor-address fallback choices are dropped (address recycling)
        M.goddessApplied[key] = nil
        if tostring(key):sub(1, 6) == 'actor:' then M.goddessChosen[key] = nil end
        M.goddessReapply[key] = nil
      end
    end
  end
  for key in pairs(M.goddessChosen) do
    if tostring(key):sub(1, 6) == 'actor:' and not seen[key] then
      M.goddessChosen[key] = nil
      M.goddessReapply[key] = nil
    end
  end
  for key in pairs(M.goddessSpawnTick) do
    if not seen[key] then M.goddessSpawnTick[key] = nil end
  end
end

return Goddess
