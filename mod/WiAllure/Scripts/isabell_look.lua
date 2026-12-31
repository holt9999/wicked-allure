-- ===========================================================================
-- MODULE: IsabellLook (v0.88; v1.95 opt-in per follower) — dresses a chosen human follower as Isabell.
--   Isabell's look (from her exported blueprint BP_UAI_Isabell): the base female body + three clothing skeletal
--   meshes (MageTop / MageLegs / MageBoots) posed from the body mesh, and hair SK_FHair_07 (material MI_Hair_02)
--   attached to the head socket (loc -166,1,0 / pitch -90 / scale 1.2,1.1,1.0).
--   v1.95 (user: "players should be able to decide which followers get the look ... we shouldn't touch players'
--   beloved followers from earlier saves"): OPT-IN PER FOLLOWER, default OFF for everyone (no auto-dressing).
--     * Aim at a customized follower (within aimRangeCm of the camera crosshair) + F6 -> toggles the look for
--       THAT follower only (choice kept per actor for the session). F6 with no follower under the crosshair =
--       hint only. No name gate (the v1.42 onlyIsabelle rule is gone).
--     * clothes: three own SkeletalMeshComponents added to the follower, attached to her body Mesh, skinned to
--       the Mage meshes and posed from the body (leader pose; top = leader with tick, legs/boots follow).
--       Also placed into her AC_AIEquipment slots (BodyMesh / PantsMesh / BootsMesh) when present, so the game's
--       own scene rules can hide the top/bottoms.
--     * hair: her own SM_Hair component gets Isabell's hair mesh + material + head-socket placement. Old mesh /
--       material / placement are saved for restoring on toggle OFF.
--     * v1.95 hair-stack fix: the customized follower's OWN hair cards (the `Hair` comp returned by the
--       customization interface Get Customizable Hair Mesh / Get Customizable References) are hidden while the
--       Isabell hair is on and shown again on OFF (her original hair comes back). Logs tagged `look: ...`.
--   v1.98: per-follower choice keyed by servant UID -> survives area transitions (session); slave cuffs hidden;
--   hair material forced to Isabell's MI_Hair_02 (colour); customization fingerprint -> yields hair/body layer to
--   a Fleshmark/preset overwrite (armour/scale/cuffs stay); morph probe log for the body baseline.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local IsabellLook = {}
local Preset = WI.IsabellPreset -- v1.101: curated Isabelle_base preset (isabell_preset.lua)

local DEFAULTS = {
  enabled = true,
  humanOnly = true,
  equipSlots = true,
  hideOwnHair = true, -- v1.95: hide her own customization hair comp while the Isabell hair is on (stacked-hair fix)
  aimRangeCm = 450.0, -- v1.95: picks the follower under the crosshair within this distance (cm); v1.124: back to 450 (600/160 picked a nearby follower)
  aimSideCm = 110.0,  -- v1.95: max lateral offset of the follower from the camera ray (cm); v1.124: back to 110
  matchScale = true,  -- v1.96: scale her to Isabell's stature while the look is on (restored on OFF)
  isabellScale = 1.0, -- v1.96: BP_UAI_Isabell capsule + CharacterMesh0 relative scale (both 1.0)
  hideCuffs = true,     -- v1.98: hide the slave neckcuff/handcuffL/handcuffR comps while transformed
  yieldToPreset = true, -- v1.98: if Fleshmark/the game changes her customization, keep armour+scale but drop our hair/body layer
  -- v1.103 (user: "hairstyle may not need to be exact. younger isabelle could have a different hairstyle and that
  -- could eliminate some problems"): the preset's own hair (hairTypeIndex 38 + colours + transform, applied
  -- through the game's Set Hair Parameters in isabell_preset.lua) is used; the SM_Hair override to Isabell's
  -- SK_FHair_07 + MI_Hair_02 is OFF by default (no hair-load fight / flicker). Set true to bring it back.
  useIsabellHair = false,
}

local function cfg()
  local o = {}
  for k, v in pairs(DEFAULTS) do o[k] = v end
  for k, v in pairs((WI.Registry and WI.Registry.ISABELL_LOOK) or {}) do o[k] = v end
  return o
end

local function short_name(a)
  local s = tostring(obj_name(a))
  return s:match('^([^%s/]+)') or s
end

local function actor_key(a)
  local addr = nil
  pcall(function() addr = a:GetAddress() end)
  if addr ~= nil then return tostring(addr) end
  return tostring(obj_name(a))
end

-- v1.98: stable per-servant identity (STR_ServantData UID) so a chosen follower stays transformed through area
-- transitions / re-summons for the session (the actor object is recreated on every map change). Name = hints/logs.
local SERVANT_NAME_FIELD = 'Name_18_4CF2D9004F0766CE9F098E94301255FA'
local SERVANT_UID_FIELD = 'UID_15_57592F8F4B98939FC8F559BF91BE265B'
local function servant_record(sd)
  if not valid(sd) then return nil end
  local out = {}
  local ok = pcall(function() sd['Get Servant Data'](sd, out) end)
  if ok and type(out) == 'table' then return out end
  local ret = nil
  pcall(function() ret = sd['Get Servant Data'](sd) end)
  ret = unwrap(ret)
  if type(ret) == 'table' then return ret end
  return nil
end
local function rec_field(rec, key)
  if type(rec) ~= 'table' then return nil end
  local v = rawget(rec, key)
  if v == nil then
    for _, sub in pairs(rec) do
      if type(sub) == 'table' and sub ~= rec then
        local v2 = rawget(sub, key)
        if v2 ~= nil then return v2 end
      end
    end
  end
  return v
end
local function servant_info(actor)
  local uid, name = nil, nil
  local sd = Host.get_comp(actor, 'AC_ServantData')
  if valid(sd) then
    local rec = servant_record(sd)
    local u = rec_field(rec, SERVANT_UID_FIELD)
    if u == nil then u = rec_field(rec, 'UID') end
    if u == nil then pcall(function() u = idx(sd, 'UID') end) end
    u = unwrap(u)
    if type(u) == 'number' then uid = u end
    local n = rec_field(rec, SERVANT_NAME_FIELD)
    if n == nil then n = rec_field(rec, 'Name') end
    name = Host.text_str(n)
  end
  return uid, name
end
-- v1.100: the servant record's UID field is 0 for every follower (v1.99 run: uid=0 collisions -> every follower
-- matched the same key). The real stable id is the servant GUID: AC_ServantHandler (on the player controller):
-- GetGUIDByActorRef(Actor, out GUID {A,B,C,D}). Same GUID across area transitions / re-summons.
local function servant_handler()
  local player = M.player
  if not valid(player) then return nil end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then return nil end
  local sh = Host.get_comp(pc, 'AC_ServantHandler')
  if not valid(sh) then return nil end
  return sh
end
local function servant_guid(actor)
  local sh = servant_handler()
  if not valid(sh) then return nil end
  local o = {}
  local ok = pcall(function() return sh:GetGUIDByActorRef(actor, o) end)
  if not ok or type(o) ~= 'table' then return nil end
  local function gpart(t, k)
    local v = nil
    pcall(function() v = idx(t, k) end)
    return tonumber(unwrap(v))
  end
  local g = nil
  pcall(function() g = unwrap(idx(o, 'GUID')) end)
  if g == nil then g = o end
  local a, b, c, d = gpart(g, 'A'), gpart(g, 'B'), gpart(g, 'C'), gpart(g, 'D')
  if a == nil then a, b, c, d = gpart(o, 'A'), gpart(o, 'B'), gpart(o, 'C'), gpart(o, 'D') end
  if a == nil then return nil end
  return string.format('%d-%d-%d-%d', a, b or 0, c or 0, d or 0)
end
-- key = 'guid:<GUID>' when readable (survives area transitions), else 'actor:<address>' (no cross-area persistence)
local function look_key(actor)
  local _, name = servant_info(actor)
  local g = servant_guid(actor)
  if g ~= nil then return 'guid:' .. g, g, name end
  return 'actor:' .. actor_key(actor), nil, name
end

-- BP bool-returning function with an out param (same shape as charm.lua call_bool_fn)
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

-- v0.89 (user 2026-12-28: scenes from another mod worked mesh/skeleton-wise but didn't trigger the game's own
-- gear removal): scene detection, same checks charm.lua uses — AC_Sex on the actor (or its controller):
-- 'Is Having Sex' / 'Is In A Scene ' (trailing space in the BP name) -> Runtime Scene Running.
local function scene_comp_of(actor)
  if not valid(actor) then return nil end
  local c = Host.get_comp(actor, 'AC_Sex')
  if valid(c) then return c end
  local pc = unwrap(Host.call_first(actor, { 'GetController' }))
  if valid(pc) then c = Host.get_comp(pc, 'AC_Sex') end
  return valid(c) and c or nil
end

local function comp_in_scene(c)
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

local function in_scene(follower, player)
  return comp_in_scene(scene_comp_of(follower)) or comp_in_scene(scene_comp_of(player))
end

-- asset path -> LoadAsset with the .AssetName suffix (UE4SS LoadAsset needs it); StaticFindObject fallback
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

-- set the skeletal mesh on a component (UE5.8: SetSkinnedAssetAndUpdate(mesh, bReinitPose); fallbacks)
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

-- relative placement of a component: write the relative transform properties, then re-apply the scale
-- (setting the scale twice makes the engine pick up the new transform; same trick the community mod uses)
local function set_rel(comp, loc, rot, scale)
  if not valid(comp) then return false end
  local L = { X = loc.X + 0.0, Y = loc.Y + 0.0, Z = loc.Z + 0.0 }
  local R = { Pitch = rot.Pitch + 0.0, Yaw = rot.Yaw + 0.0, Roll = rot.Roll + 0.0 }
  local S = { X = scale.X + 0.0, Y = scale.Y + 0.0, Z = scale.Z + 0.0 }
  for _ = 1, 3 do
    local ok = pcall(function()
      comp.RelativeLocation = L
      comp.RelativeRotation = R
      comp:SetRelativeScale3D({ X = S.X * 1.0001 + 0.0001, Y = S.Y, Z = S.Z })
      comp:SetRelativeScale3D(S)
    end)
    if ok then return true end
  end
  pcall(function() comp:SetRelativeScale3D(S) end)
  return false
end

local function read_rel(comp)
  local out = { loc = { X = 0.0, Y = 0.0, Z = 0.0 }, rot = { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, scale = { X = 1.0, Y = 1.0, Z = 1.0 } }
  local l = idx(comp, 'RelativeLocation')
  if l ~= nil then
    out.loc.X = tonumber(idx(l, 'X')) or 0.0
    out.loc.Y = tonumber(idx(l, 'Y')) or 0.0
    out.loc.Z = tonumber(idx(l, 'Z')) or 0.0
  end
  local r = idx(comp, 'RelativeRotation')
  if r ~= nil then
    out.rot.Pitch = tonumber(idx(r, 'Pitch')) or 0.0
    out.rot.Yaw = tonumber(idx(r, 'Yaw')) or 0.0
    out.rot.Roll = tonumber(idx(r, 'Roll')) or 0.0
  end
  local s = idx(comp, 'RelativeScale3D')
  if s ~= nil then
    out.scale.X = tonumber(idx(s, 'X')) or 1.0
    out.scale.Y = tonumber(idx(s, 'Y')) or 1.0
    out.scale.Z = tonumber(idx(s, 'Z')) or 1.0
  end
  return out
end

-- clothes: add the Mage pieces as own skeletal mesh components on the follower, posed from her body
local function add_clothes(actor, body, entry, c)
  local skc = nil
  pcall(function() skc = StaticFindObject('/Script/Engine.SkeletalMeshComponent') end)
  skc = unwrap(skc)
  if not valid(skc) then return 0, 'SkeletalMeshComponent class not found' end
  local IDENT = {
    Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 },
    Translation = { X = 0.0, Y = 0.0, Z = 0.0 },
    Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 },
  }
  local equip = nil
  if c.equipSlots ~= false then pcall(function() equip = unwrap(idx(actor, 'AC_AIEquipment')) end) end
  local n, errs = 0, {}
  for _, piece in ipairs(c.clothes or {}) do
    local mesh = load_asset(piece.mesh)
    if mesh == nil then
      errs[#errs + 1] = tostring(piece.name) .. ': asset not found'
    else
      local comp = nil
      local okA, errA = pcall(function() comp = unwrap(actor:AddComponentByClass(skc, false, IDENT, false)) end)
      if not (okA and valid(comp)) then
        errs[#errs + 1] = tostring(piece.name) .. ': AddComponentByClass failed (' .. tostring(errA) .. ')'
      else
        local lead = (piece.lead == true)
        pcall(function() comp:K2_AttachToComponent(body, FName('None'), 0, 0, 0, true) end)
        local okS = set_skinned_mesh(comp, mesh)
        pcall(function() comp:SetLeaderPoseComponent(body, lead, lead) end)
        pcall(function() comp:SetCollisionEnabled(0) end)
        pcall(function() comp:SetVisibility(true, true) end)
        if not okS then errs[#errs + 1] = tostring(piece.name) .. ': mesh set failed' end
        entry.parts[#entry.parts + 1] = { comp = comp, hide = (piece.hideInScene == true), name = tostring(piece.name) }
        if valid(equip) and piece.slot ~= nil then pcall(function() equip[piece.slot] = comp end) end
        n = n + 1
      end
    end
  end
  return n, table.concat(errs, '; ')
end

-- v1.43: the hair skeleton's own anim blueprint (same as BP_UAI_Isabell's SM_Hair comp AnimClass). The Isabell
-- blueprint's hair comp = mesh SK_FHair_07 + MI_Hair_02 + AnimClass SK_Hair_Loose_Skeleton_AnimBlueprint_C +
-- relative transform (-166,1,0 / pitch -90 / 1.2,1.1,1.0) on the head socket. Before we only swapped mesh/material/
-- transform on the follower's SM_Hair comp and left her old anim class in place -> wrong hair pose (sits low/clips).
local function set_anim_class(comp, cls)
  if not (valid(comp) and valid(cls)) then return false end
  local tries = {
    function() comp:SetAnimInstanceClass(cls) end,
    function() comp.AnimClass = cls end,
    function() comp:SetAnimClass(cls) end,
  }
  for _, fn in ipairs(tries) do
    if pcall(fn) then return true end
  end
  return false
end

local function resolve_hair_anim(path)
  if path == nil or path == '' then return nil end
  local full = Host.resolve_class(path)
  local cls = nil
  if full ~= nil then
    local okf, f = pcall(StaticFindObject, full)
    if okf and f ~= nil and valid(f) then cls = f end
    if cls == nil then
      local okl, r = pcall(LoadAsset, full)
      if okl and r ~= nil and valid(r) then cls = r end
    end
  end
  return cls
end

-- v1.37: safe hair-mesh name reader. idx(hc,'SkeletalMeshAsset') is a TrivialObject wrapper (its tostring address
-- changes on every read and obj_name() fails on it) -> use the component getter, and return nil if unreadable
-- (check_entry then SKIPS the hair comparison instead of misfiring).
local function hair_mesh_name(hc)
  if not valid(hc) then return nil end
  local cur = nil
  pcall(function() cur = hc:GetSkeletalMeshAsset() end)
  if cur == nil then pcall(function() cur = hc:GetSkinnedAsset() end) end
  cur = unwrap(cur)
  if cur == nil then return nil end
  local ok, s = pcall(function() return cur:GetName() end)
  if ok and type(s) == 'string' and s ~= '' then return s end
  local ok2, s2 = pcall(function() return cur:GetFullName() end)
  if ok2 and type(s2) == 'string' and s2 ~= '' then return s2 end
  return nil
end

-- v1.95: same-object check by address (tostring(RemoteObject) is not stable)
local function same_comp(a, b)
  if not (valid(a) and valid(b)) then return false end
  local aa, ab = nil, nil
  pcall(function() aa = a:GetAddress() end)
  pcall(function() ab = b:GetAddress() end)
  if aa ~= nil and ab ~= nil then return aa == ab end
  return a == b
end

-- v1.95: the follower's OWN hair component (the CustomizationComponent hair cards — separate from the SM_Hair
-- component we swap to Isabell's mesh). From the export of BP_UAI_Customized_Human_Base:
--   BPI Get Customizable Hair Mesh(out Hair Mesh: SkeletalMeshComponent)
--   Get Customizable References(out Mesh, out Hair)
local function own_hair_comp(actor)
  if not valid(actor) then return nil end
  local hc = nil
  pcall(function()
    local o = {}
    actor['Get Customizable Hair Mesh'](actor, o)
    hc = unwrap(idx(o, 'Hair Mesh')) or unwrap(idx(o, 'HairMesh'))
  end)
  if not valid(hc) then
    pcall(function()
      local o = {}
      actor['Get Customizable References'](actor, o)
      hc = unwrap(idx(o, 'Hair')) or unwrap(idx(o, 'Hair Mesh'))
    end)
  end
  if not valid(hc) then
    local p = unwrap(idx(actor, 'Hair'))
    if valid(p) then hc = p end
  end
  return valid(hc) and hc or nil
end

-- v1.95 hair-stack fix (user: "the hair ... appears to get stacked on the transformed target"): the look swaps
-- SM_Hair but the follower's customization hair cards live on a different component -> hide that comp while the
-- Isabell hair is on, show it again on OFF. (Original visibility saved in entry.ownHairWasVisible.)
local function hide_own_hair(actor, entry, c)
  if c.hideOwnHair == false then return 'off' end
  local oh = own_hair_comp(actor)
  if not valid(oh) then
    if not entry.ownHairLogged then
      entry.ownHairLogged = true
      log('look: own hair comp not found for ' .. tostring(entry.name) .. ' - hair stack fix skipped')
    end
    return 'not found'
  end
  if same_comp(oh, entry.hairComp) then
    if not entry.ownHairLogged then
      entry.ownHairLogged = true
      log('look: own hair comp is the swapped SM_Hair comp (' .. tostring(entry.name) .. ') - nothing extra to hide')
    end
    return 'same as SM_Hair'
  end
  if entry.ownHairComp == nil then
    local okv, vis = pcall(function() return oh:IsVisible() end)
    entry.ownHairComp = oh
    entry.ownHairWasVisible = (okv and vis ~= false)
  end
  pcall(function() oh:SetVisibility(false, true) end)
  pcall(function() oh:SetHiddenInGame(true) end)
  entry.ownHairHidden = true
  if not entry.ownHairLogged then
    entry.ownHairLogged = true
    log(string.format('look: own hair comp %s (%s) hidden while Isabell hair is on (was visible=%s)',
      tostring(obj_name(oh)), tostring(entry.name), tostring(entry.ownHairWasVisible)))
  end
  return 'hidden'
end

local function show_own_hair(entry)
  if entry.ownHairHidden and valid(entry.ownHairComp) and entry.ownHairWasVisible ~= false then
    pcall(function() entry.ownHairComp:SetVisibility(true, true) end)
    pcall(function() entry.ownHairComp:SetHiddenInGame(false) end)
  end
  entry.ownHairHidden = false
end

-- v1.96 stature fix (user: "the height difference is very noticable ... real isabell is much older in appearance.
-- perhaps we are creating her younger self"): same skeleton/mesh for both (SM_BaseFemale_UE5_Optimized), but
-- BP_UAI_Customized_Human_Female scales its capsule AND its CharacterMesh0 by 1.068 each -> the mesh (child of
-- the capsule) renders at 1.068*1.068 = 1.1406x. Real Isabell (BP_UAI_Isabell) is 1.0 / 1.0. While the look is
-- on: save her capsule + body scale, set both to isabellScale (1.0); restore on OFF. Clothes are attached to the
-- body and the hair to the head socket, so they follow automatically; feet stay at the capsule bottom.
local function read_scale(comp)
  local s = idx(comp, 'RelativeScale3D')
  if s == nil then return nil end
  local x, y, z = tonumber(idx(s, 'X')), tonumber(idx(s, 'Y')), tonumber(idx(s, 'Z'))
  if x == nil or y == nil or z == nil then return nil end
  return { X = x, Y = y, Z = z }
end

local function write_scale(comp, s)
  if not valid(comp) then return false end
  pcall(function() comp:SetRelativeScale3D(s) end)
  local cur = read_scale(comp)
  if cur ~= nil and math.abs(cur.X - s.X) < 0.01 and math.abs(cur.Y - s.Y) < 0.01 and math.abs(cur.Z - s.Z) < 0.01 then
    return true
  end
  pcall(function() comp.RelativeScale3D = s end)
  cur = read_scale(comp)
  return cur ~= nil and math.abs(cur.X - s.X) < 0.01 and math.abs(cur.Y - s.Y) < 0.01 and math.abs(cur.Z - s.Z) < 0.01
end

local function fmt_scale(s)
  if s == nil then return '?' end
  return string.format('%.3f,%.3f,%.3f', s.X, s.Y, s.Z)
end

local function world_scale_of(comp)
  if not valid(comp) then return nil end
  local v = Host.call_first(comp, { 'GetComponentScale', 'K2_GetComponentScale' })
  local ws = Host.vec_table(unwrap(v))
  if ws ~= nil then return ws end
  local v2 = Host.call_first(comp, { 'GetComponentTransform' })
  if v2 ~= nil then
    pcall(function() ws = Host.vec_table(unwrap(v2.Scale3D)) end)
  end
  return ws
end

local function apply_scale(actor, body, entry, c)
  if c.matchScale == false then return 'off' end
  local target = tonumber(c.isabellScale) or 1.0
  local capsule = nil
  pcall(function() capsule = unwrap(idx(actor, 'CapsuleComponent')) end)
  if not valid(capsule) then
    pcall(function() capsule = unwrap(actor:GetRootComponent()) end)
  end
  local capOld = valid(capsule) and read_scale(capsule) or nil
  local bodyOld = read_scale(body)
  if bodyOld == nil then
    log('look: scale fix - could not read relative scale for ' .. tostring(entry.name) .. ' - skipped')
    return 'unreadable'
  end
  local bodyWorld0 = world_scale_of(body)
  entry.scaleOld = { capsule = capOld, body = bodyOld }
  local S = { X = target, Y = target, Z = target }
  local okB = write_scale(body, S)
  local okC = true
  if valid(capsule) and capOld ~= nil then okC = write_scale(capsule, S) end
  entry.scaleApplied = okB
  local bodyWorld1 = world_scale_of(body)
  log(string.format('look: scale %s capsule rel %s -> %s (ok=%s) mesh rel %s -> %s (ok=%s) | mesh world %s -> %s',
    tostring(entry.name), fmt_scale(capOld), fmt_scale(valid(capsule) and read_scale(capsule) or nil), tostring(okC),
    fmt_scale(bodyOld), fmt_scale(read_scale(body)), tostring(okB), fmt_scale(bodyWorld0), fmt_scale(bodyWorld1)))
  return okB and 'scaled' or 'failed'
end

local function restore_scale(entry)
  local old = entry.scaleOld
  if old == nil then return end
  local actor = entry.actor
  if valid(actor) then
    local capsule = nil
    pcall(function() capsule = unwrap(idx(actor, 'CapsuleComponent')) end)
    if not valid(capsule) then pcall(function() capsule = unwrap(actor:GetRootComponent()) end) end
    if valid(capsule) and old.capsule ~= nil then write_scale(capsule, old.capsule) end
    local body = unwrap(idx(actor, 'Mesh'))
    if valid(body) and old.body ~= nil then write_scale(body, old.body) end
  end
  entry.scaleApplied = false
end

-- v1.98: slave cuffs (neckcuff / handcuffL / handcuffR) hidden while transformed, restored on OFF.
local CUFF_COMPS = { 'neckcuff', 'handcuffL', 'handcuffR' }
local function find_cuff(actor, nm)
  local c = Host.get_comp(actor, nm)
  if valid(c) then return c end
  c = Host.get_comp(actor, nm .. '_GEN_VARIABLE')
  if valid(c) then return c end
  return nil
end
local function hide_cuffs(actor, entry, c)
  if c.hideCuffs == false then return 'off' end
  entry.cuffs = entry.cuffs or {}
  local n, found = 0, 0
  for _, nm in ipairs(CUFF_COMPS) do
    local comp = find_cuff(actor, nm)
    if valid(comp) then
      found = found + 1
      local rec = entry.cuffs[nm]
      if rec == nil then
        local okv, vis = pcall(function() return comp:IsVisible() end)
        rec = { comp = comp, wasVisible = (okv and vis ~= false) }
        entry.cuffs[nm] = rec
      else
        rec.comp = comp
      end
      if rec.wasVisible then
        pcall(function() comp:SetVisibility(false, true) end)
        pcall(function() comp:SetHiddenInGame(true) end)
        n = n + 1
      end
    end
  end
  if not entry.cuffsLogged then
    entry.cuffsLogged = true
    if found > 0 then
      log(string.format('look: cuffs on %s - found %d comp(s), hidden %d', tostring(entry.name), found, n))
    else
      log('look: no cuff comps found on ' .. tostring(entry.name) .. ' (neckcuff/handcuffL/handcuffR)')
    end
  end
  entry.cuffsHidden = n
  return n .. '/' .. found
end
local function restore_cuffs(entry)
  for _, rec in pairs(entry.cuffs or {}) do
    if rec.wasVisible and valid(rec.comp) then
      pcall(function() rec.comp:SetVisibility(true, true) end)
      pcall(function() rec.comp:SetHiddenInGame(false) end)
    end
  end
end
local function cuffs_intact(entry)
  for nm, rec in pairs(entry.cuffs or {}) do
    if rec.wasVisible then
      if not valid(rec.comp) then return false, 'cuff comp ' .. tostring(nm) .. ' invalid' end
      local okv, vis = pcall(function() return rec.comp:IsVisible() end)
      if okv and vis == true then return false, 'cuff comp ' .. tostring(nm) .. ' shown by game' end
    end
  end
  return true
end

-- v1.98 hair colour: Isabell's blueprint overrides the hair slot with MI_Hair_02; the customized slave's
-- CustomizationComponent keeps re-applying HER root/tip-coloured material (style changed, colour stayed hers).
-- Set MI_Hair_02 on slot 0 (then slot name 'hair', then OverrideMaterials), read it back; check_entry re-asserts
-- it if the customization replaces it.
-- v1.100: GetName on the material object fails in this runtime (v1.99 run: 'UObject: 0x...' / want=nil) ->
-- try GetName / GetFullName / GetPathName / ToString on the unwrapped object; compare by substring (the path
-- contains MI_Hair_02). One diagnostic line on the first failure shows what each accessor returned.
local MAT_DIAG = { done = false }
local function obj_label(m)
  if m == nil then return nil end
  local u = unwrap(m)
  if u == nil then return nil end
  for _, f in ipairs({
    function() return u:GetName() end,
    function() return u:GetFullName() end,
    function() return u:GetPathName() end,
    function() return u:ToString() end,
  }) do
    local ok, s = pcall(f)
    if ok and type(s) == 'string' and s ~= '' then return s end
  end
  return tostring(u)
end
local function mat_name(hc)
  if not valid(hc) then return nil end
  local m = nil
  pcall(function() m = hc:GetMaterial(0) end)
  if m == nil then return nil end
  return obj_label(m)
end
local function mat_is(label, want)
  if label == nil or want == nil then return false end
  return tostring(label):find(tostring(want), 1, true) ~= nil
end
local function set_hair_mat(hc, mat, wantName)
  if not (valid(hc) and valid(mat)) then return nil, wantName end
  pcall(function() hc:SetMaterial(0, mat) end)
  local cur = mat_name(hc)
  if wantName == nil then return cur, nil end
  if not mat_is(cur, wantName) then
    pcall(function() hc:SetMaterialByName(FName('hair'), mat) end)
    cur = mat_name(hc)
  end
  if not mat_is(cur, wantName) then
    pcall(function() hc.OverrideMaterials = { mat } end)
    cur = mat_name(hc)
  end
  if not mat_is(cur, wantName) and not MAT_DIAG.done then
    MAT_DIAG.done = true
    local m0 = nil
    pcall(function() m0 = hc:GetMaterial(0) end)
    local u = unwrap(m0)
    local parts = {}
    for _, pair in ipairs({
      { 'GetName', function() return u:GetName() end },
      { 'GetFullName', function() return u:GetFullName() end },
      { 'GetPathName', function() return u:GetPathName() end },
      { 'ToString', function() return u:ToString() end },
    }) do
      local ok, r = pcall(pair[2])
      parts[#parts + 1] = pair[1] .. ':ok=' .. tostring(ok) .. ',type=' .. type(r) .. ',val=' .. tostring(r):sub(1, 80)
    end
    log('look: material name diag - unwrapped=' .. type(u) .. ' | ' .. table.concat(parts, ' | '))
  end
  return cur, wantName
end

-- v1.98 Fleshmark yield: customization fingerprint (hair/skin/eyes/makeup/colours + morph digest). The vanilla
-- Fleshmark Staff writes the same fields; if they change while transformed the player stamped a preset -> yield
-- our hair/body layer, keep armour + scale + cuffs.
local GUARD_NUM_FIELDS = { 'HairTypeIndex', 'Hair Index', 'Skin Texture index', 'Eye color Index', 'MakeupMaskIndex', 'PubicHairIndex' }
local function morph_map(cc)
  local m = nil
  pcall(function() m = idx(cc, 'CurrentMorphs') end)
  if m == nil then
    local st = nil
    pcall(function() st = idx(cc, 'STR Char Customization') end)
    if st ~= nil then pcall(function() m = idx(st, 'CurrentMorphs_89_D576B2944C8ECBB8897B049091B2F653') end) end
  end
  return m
end
-- v1.100: TMap:ForEach hands the key as a RemoteUnrealParam<FName> (tostring was "RemoteUnrealParam: 0x...") ->
-- unwrap + ToString for the real morph name.
local function morph_key(k)
  local u = unwrap(k)
  if type(u) ~= 'string' then
    local ok, s = pcall(function() return u:ToString() end)
    if ok and type(s) == 'string' and s ~= '' and not s:match('^FName:') then return s end
    local u2 = unwrap(u)
    if u2 ~= u then
      local ok2, s2 = pcall(function() return u2:ToString() end)
      if ok2 and type(s2) == 'string' and s2 ~= '' and not s2:match('^FName:') then return s2 end
    end
    local t = Host.text_str(u)
    if t ~= nil then return t end
  else
    return u
  end
  return tostring(u)
end
local function each_morph(m, fn)
  if m == nil then return false end
  if type(m) == 'table' then
    for k, v in pairs(m) do fn(morph_key(k), unwrap(v)) end
    return true
  end
  local ok = pcall(function() m:ForEach(function(k, v) fn(morph_key(k), unwrap(v)) end) end)
  return ok
end
local function morph_digest(cc)
  local m = morph_map(cc)
  if m == nil then return 'nil', 0, nil end
  local n, sum, items = 0, 0.0, {}
  local ok = each_morph(m, function(k, v)
    local num = tonumber(v) or 0.0
    n = n + 1
    sum = sum + num
    items[#items + 1] = { k = tostring(k), v = num }
  end)
  return string.format('ok=%s n=%d sum=%.3f', tostring(ok), n, sum), n, items
end
local function read_guard(actor)
  local cc = nil
  pcall(function() cc = unwrap(idx(actor, 'CustomizationComponent')) end)
  if not valid(cc) then return nil, nil end
  local parts = {}
  for _, k in ipairs(GUARD_NUM_FIELDS) do
    local v = nil
    pcall(function() v = idx(cc, k) end)
    parts[#parts + 1] = k .. '=' .. tostring(unwrap(v))
  end
  for _, k in ipairs({ 'Hair root color', 'Hair tip color' }) do
    local c = nil
    pcall(function() c = idx(cc, k) end)
    if c ~= nil then
      local r, g, b = tonumber(idx(c, 'R')) or -1, tonumber(idx(c, 'G')) or -1, tonumber(idx(c, 'B')) or -1
      parts[#parts + 1] = string.format('%s=%.2f/%.2f/%.2f', k, r, g, b)
    else
      parts[#parts + 1] = k .. '=nil'
    end
  end
  local md = morph_digest(cc)
  parts[#parts + 1] = 'morphs[' .. tostring(md) .. ']'
  return table.concat(parts, '|'), cc
end
local function probe_morphs(cc)
  if not valid(cc) then return 'no CustomizationComponent' end
  local md, n, items = morph_digest(cc)
  if type(items) ~= 'table' then return tostring(md) end
  local notes = {}
  for _, it in ipairs(items) do notes[#notes + 1] = string.format('%s=%.2f', it.k, it.v) end
  table.sort(notes)
  local str = table.concat(notes, ', ')
  if #str > 900 then str = str:sub(1, 900) .. '...' end
  return string.format('%s | %s', tostring(md), str)
end

-- hair: swap her SM_Hair component to Isabell's hair mesh / material / head placement (old look saved)
-- v1.102: reassert=true re-applies the override WITHOUT re-capturing hairOld (used after the preset's async hair
-- load overwrites the override: Set Hair Parameters(38..) triggers Load Hair which lands a few frames later)
local function apply_hair(actor, entry, c, reassert)
  local h = c.hair
  if h == nil then return false, 'no hair config' end
  local hc = (reassert and valid(entry.hairComp)) and entry.hairComp or nil
  if hc == nil then
    for _, nm in ipairs({ 'SM_Hair', 'Hair', 'HairMesh' }) do
      local x = Host.get_comp(actor, nm)
      if valid(x) then hc = x; break end
    end
  end
  if not valid(hc) then return false, 'SM_Hair component not found' end
  local mesh = load_asset(h.mesh)
  if mesh == nil then return false, 'hair mesh asset not found' end
  local mat = load_asset(h.material)
  if not reassert then
    local old = read_rel(hc)
    pcall(function() old.mesh = unwrap(idx(hc, 'SkeletalMeshAsset')) or unwrap(idx(hc, 'SkinnedAsset')) or unwrap(idx(hc, 'SkeletalMesh')) end)
    pcall(function() old.mat = unwrap(hc:GetMaterial(0)) end)
    pcall(function() old.anim = unwrap(hc:GetAnimInstanceClass()) end) -- v1.43: saved so F6 OFF restores her own hair anim
    entry.hairComp = hc
    entry.hairOld = old
  end
  local matBefore = mat_name(hc)
  local okM = set_skinned_mesh(hc, mesh)
  local matCur, matWant = nil, nil
  local wantName = tostring(h.material or ''):match('([^/]+)$') or 'MI_Hair_02'
  if valid(mat) then matCur, matWant = set_hair_mat(hc, mat, wantName) end
  entry.hairMatBefore, entry.hairMatCur, entry.hairMatWant = matBefore, matCur, matWant
  local matOk = mat_is(matCur, matWant)
  entry.hairMatName = matOk and matWant or nil
  log(string.format('look: hair material %s -> %s (want %s, ok=%s)', tostring(matBefore), tostring(matCur), tostring(matWant), tostring(matOk)))
  set_rel(hc, h.loc, h.rot, h.scale)
  -- v1.43: run the hair skeleton's own anim blueprint (like Isabell's hair comp does)
  if h.anim ~= nil then
    local acls = resolve_hair_anim(h.anim)
    if valid(acls) then
      local okA = set_anim_class(hc, acls)
      entry.hairAnimSet = okA
      if not entry.hairAnimLogged then
        entry.hairAnimLogged = true
        log('look: hair anim class ' .. tostring(obj_name(acls)) .. ' set=' .. tostring(okA))
      end
    else
      entry.hairAnimSet = false
      if not entry.hairAnimLogged then
        entry.hairAnimLogged = true
        log('look: hair anim class NOT resolved: ' .. tostring(h.anim))
      end
    end
  end
  entry.hairMesh = mesh -- v1.36: kept so the tick can detect the game overwriting the hair mesh
  -- v1.37: read the hair mesh name back through the component accessor (never obj_name of idx(...) - that returned
  -- a TrivialObject wrapper with a changing address -> v1.36 re-applied the whole look every 0.5 s in an endless loop)
  entry.hairMeshName = hair_mesh_name(hc)
  entry.ownHair = hide_own_hair(actor, entry, c) -- v1.95: hide her own hair cards while Isabell's hair is on
  return okM, okM and 'ok' or 'hair mesh set failed'
end

local function restore_hair(entry)
  local hc, old = entry.hairComp, entry.hairOld
  show_own_hair(entry) -- v1.95: her own hair cards back before restoring SM_Hair
  if not (valid(hc) and old ~= nil) then return false end
  if valid(old.mesh) then set_skinned_mesh(hc, old.mesh) end
  if valid(old.mat) then set_hair_mat(hc, old.mat, nil) end
  if valid(old.anim) then set_anim_class(hc, old.anim) end -- v1.43: her own hair anim back
  set_rel(hc, old.loc, old.rot, old.scale)
  return true
end

local function revert_entry(entry)
  if not valid(entry.actor) then return end
  for _, p in ipairs(entry.parts or {}) do
    local comp = (type(p) == 'table') and p.comp or p
    if valid(comp) then
      pcall(function() comp:K2_DestroyComponent(comp:GetOwner()) end)
    end
  end
  entry.parts = {}
  if not entry.yielded then
    if Preset ~= nil and entry.presetOld ~= nil then Preset.restore(entry.actor, entry.presetOld) end -- v1.101: original face/body/skin/eyes back
    restore_hair(entry) -- v1.98: a yielded (Fleshmark) follower's hair is not ours
  end
  entry.presetOld = nil
  restore_cuffs(entry) -- v1.98: slave cuffs visible again
  restore_scale(entry) -- v1.96: her original capsule + mesh scale back
  -- v1.118: take the Velyra base stats back out (keeps any other-mod equipment entries)
  if WI.EffigyStats ~= nil then pcall(WI.EffigyStats.restore, entry.actor, entry, 'look: ') end
end

-- v0.89: hide / show the scene-hidden pieces (top + pants) for an entry
local function set_scene_hidden(entry, hidden)
  for _, p in ipairs(entry.parts or {}) do
    if type(p) == 'table' and p.hide and valid(p.comp) then
      pcall(function() p.comp:SetVisibility(not hidden, true) end)
    end
  end
end

local dress_entry -- forward declaration (defined below; F6 uses it)

-- v1.95: the follower under the camera crosshair (within aimRangeCm, closest to the ray laterally; a follower
-- right next to the crosshair wins over one slightly further away). Only customized followers with a follower /
-- servant flag are candidates (same filter the old scan used).
local function actor_loc(a)
  local v = unwrap(Host.call_first(a, { 'K2_GetActorLocation', 'GetActorLocation' }))
  return Host.vec_table(v)
end

local function aim_pick(player, c)
  if not valid(player) then return nil end
  local cl, cr = Host.get_camera_info(player)
  if cl == nil or cr == nil then return nil end
  local fwd = Host.rot_vec(cr)
  if fwd == nil then return nil end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return nil end
  local maxR = tonumber(c.aimRangeCm) or 450.0
  local maxL = tonumber(c.aimSideCm) or 110.0
  local best, bestLat, bestAlong, bestD = nil, nil, nil, nil
  local near, nearLat, nearD, nearNm = nil, nil, nil, nil -- v1.119: nearest-follower diagnostic when nothing is picked
  for _, cand in ipairs(arr) do
    local f = unwrap(cand)
    if valid(f) and f ~= player then
      local nm = tostring(obj_name(f))
      local isHuman = nm:find('Customized', 1, true) ~= nil
      if (c.humanOnly == false) or isHuman then
        if call_bool_fn(f, 'GetIsFollower') == true or call_bool_fn(f, 'Is Entity Servant') == true then
          local loc = actor_loc(f)
          if loc ~= nil then
            -- actor origin is at the feet -> aim at the torso (~55 cm up)
            local px, py, pz = loc.X - cl.X, loc.Y - cl.Y, (loc.Z + 55.0) - cl.Z
            local along = px * fwd.X + py * fwd.Y + pz * fwd.Z
            if along > 20.0 then
              local d2 = px * px + py * py + pz * pz
              local lat = math.sqrt(math.max(0.0, d2 - along * along))
              local dist = math.sqrt(d2)
              if near == nil or lat < nearLat then near, nearLat, nearD, nearNm = f, lat, dist, tostring(short_name(f)) end
              if dist <= maxR and lat <= maxL then
                if (best == nil) or (lat < bestLat - 0.5) or (math.abs(lat - bestLat) <= 0.5 and along < bestAlong) then
                  best, bestLat, bestAlong, bestD = f, lat, along, dist
                end
              end
            end
          end
        end
      end
    end
  end
  if best ~= nil then
    local _, sname = servant_info(best)
    local g = servant_guid(best)
    log(string.format('look: aim pick %s (%s guid=%s) dist=%.0fcm lateral=%.0fcm', tostring(sname or short_name(best)), tostring(obj_name(best)), tostring(g), bestD, bestLat))
  elseif near ~= nil then
    log(string.format('look: aim miss - nearest follower %s dist=%.0fcm lateral=%.0fcm (limits %.0fcm / %.0fcm)', tostring(nearNm), nearD, nearLat, maxR, maxL))
  end
  return best
end

-- F6: per-follower opt-in toggle for the follower under the crosshair (v1.95; was a global ON/OFF + name gate)
function IsabellLook.toggle(player, how)
  how = how or 'F6'
  local via = (how == 'effigy')
  player = player or M.player
  local c = cfg()
  M.isabellLookChosen = M.isabellLookChosen or {}
  M.isabellLookApplied = M.isabellLookApplied or {}
  local f = aim_pick(player, c)
  if f == nil then
    if via then
      log(string.format('look: effigy - no follower under the crosshair (aim at a follower within ~%.1f m)', (tonumber(c.aimRangeCm) or 450.0) / 100.0))
      if valid(player) then pcall(function() Host.hint(player, 'Effigy: aim at a follower', 2.0) end) end
    else
      log(string.format('look: F6 - no follower under the crosshair (aim at a follower within ~%.1f m to toggle her Isabell look)', (tonumber(c.aimRangeCm) or 450.0) / 100.0))
      if valid(player) then pcall(function() Host.hint(player, 'Isabell look: aim at a follower, then press F6', 2.0) end) end
    end
    return
  end
  local key, uid, sname = look_key(f)
  local nm = sname or short_name(f)
  if M.isabellLookChosen[key] then
    M.isabellLookChosen[key] = nil
    local entry = M.isabellLookApplied[key]
    if entry ~= nil then revert_entry(entry) end
    M.isabellLookApplied[key] = nil
    if via then
      log('look: the effigy fades - Young Isabelle leaves ' .. nm .. ' (cast cancelled)')
      if valid(player) then pcall(function() Host.hint(player, 'The effigy fades', 2.0) end) end
    else
      log('look: Isabell look for ' .. nm .. ': OFF (F6)')
      if valid(player) then pcall(function() Host.hint(player, 'Isabell look for ' .. nm .. ': OFF', 2.0) end) end
    end
  else
    -- v1.117: one effigy per follower - casting Young Isabelle releases the Goddess layer first
    if WI.GoddessEffigy ~= nil and WI.GoddessEffigy.release_follower ~= nil then
      pcall(WI.GoddessEffigy.release_follower, f, 'Effigy: Young Isabelle cast on her')
    end
    local entry = M.isabellLookApplied[key]
    if not (entry ~= nil and valid(entry.actor)) then entry = dress_entry(f, key, c, via and 'Effigy' or 'F6') end
    if entry == nil then
      M.isabellLookChosen[key] = nil
      log('look: ' .. (via and 'effigy' or 'Isabell look') .. ' for ' .. nm .. ' could NOT be applied (see log above)')
      if valid(player) then pcall(function() Host.hint(player, via and 'Effigy: could not be applied' or ('Isabell look for ' .. nm .. ': could not be applied'), 2.5) end) end
      return
    end
    M.isabellLookChosen[key] = true
    if via then
      log('look: Effigy: Young Isabelle answers - applied to ' .. nm .. ' (cast)')
      if valid(player) then pcall(function() Host.hint(player, 'Young Isabelle answers', 2.0) end) end
    else
      log('look: Isabell look for ' .. nm .. ': ON (F6)')
      if valid(player) then pcall(function() Host.hint(player, 'Isabell look for ' .. nm .. ': ON', 2.0) end) end
    end
  end
end

-- v1.115: Spell Deck sigil cast entry (projectiles.cast -> spell.kind 'effigy')
-- v1.117: routes by spell id - 'effigy_goddess' -> goddess_effigy.lua (Effigy: Goddess layer)
function IsabellLook.cast_effigy(spell)
  if spell ~= nil and spell.id == 'effigy_goddess' then
    if WI.GoddessEffigy ~= nil and WI.GoddessEffigy.toggle ~= nil then
      WI.GoddessEffigy.toggle(M.player, 'Effigy')
    else
      log('goddess: effigy cast but the GoddessEffigy module is missing')
    end
    return true
  end
  IsabellLook.toggle(M.player, 'effigy')
  return true
end

-- v1.36 (user 2026-12-29: "i place isabelle in a bench and she lost her appearance and f6 didnt bring it
-- back while in the bench"): (1) is the dressed look still intact? The game (bench / worker state / outfit
-- logic) can overwrite the hair mesh or destroy/hide/detach our outfit comps -> detect and re-apply.
local function check_entry(entry, c)
  if not valid(entry.actor) then return false, 'actor invalid' end
  local body = unwrap(idx(entry.actor, 'Mesh'))
  if not valid(body) then return false, 'no body Mesh comp' end
  -- v1.98: Fleshmark / preset overwrite -> yield our appearance layer (hair + later body morphs), keep the shell
  if entry.guard ~= nil and c.yieldToPreset ~= false then
    local cur = read_guard(entry.actor)
    if cur ~= nil and cur ~= entry.guard then
      if entry.guardDeferTick ~= nil and (M.ticks or 0) < entry.guardDeferTick then
        -- v1.103: fresh spawn / re-summon: the game's own customization/hair load may still settle -> adopt
        -- the new state silently instead of misreading it as a Fleshmark overwrite (v1.102 false yields)
        entry.guard = cur
      else
      if entry.guardBefore ~= nil and cur == entry.guardBefore then
        -- v1.101: the game reset her customization back to her original look -> re-apply the transformation
        return false, 'customization reset by game'
      end
      entry.guard = cur
      entry.yielded = true
      entry.presetOld = nil -- v1.101: the player's preset/Fleshmark owns her appearance now; never restore over it
      -- drop our hair tracking WITHOUT touching the comp: the new preset owns her hair now
      entry.hairComp, entry.hairOld = nil, nil
      entry.hairMeshName, entry.hairMatName = nil, nil
      entry.hairOk = true
      log('look: ' .. tostring(entry.name) .. ' customization changed by game/Fleshmark - yielding hair/body, keeping armour+scale+cuffs (' .. tostring(cur) .. ')')
      return true
      end
    end
  end
  -- v1.96: the game reset her scale -> re-apply the Isabell stature
  if entry.scaleApplied then
    local cur = read_scale(body)
    local target = tonumber(c.isabellScale) or 1.0
    if cur == nil or math.abs(cur.X - target) > 0.01 or math.abs(cur.Y - target) > 0.01 or math.abs(cur.Z - target) > 0.01 then
      return false, 'scale reset by game (' .. fmt_scale(cur) .. ')'
    end
  end
  local want = #(c.clothes or {})
  if #(entry.parts or {}) < want then return false, 'outfit comps ' .. #(entry.parts or {}) .. '/' .. want end
  local bodyAddr = nil
  pcall(function() bodyAddr = body:GetAddress() end)
  for _, p in ipairs(entry.parts or {}) do
    local comp = p.comp
    if not valid(comp) then return false, 'outfit comp ' .. tostring(p.name) .. ' invalid' end
    local par, parAddr = nil, nil
    pcall(function() par = comp:GetAttachParent() end)
    if valid(par) then pcall(function() parAddr = par:GetAddress() end) end
    if bodyAddr ~= nil and parAddr ~= nil and parAddr ~= bodyAddr then
      return false, 'outfit comp ' .. tostring(p.name) .. ' no longer attached to the body'
    end
    if not (p.hide and entry.sceneOn == true) then
      local okv, vis = pcall(function() return comp:IsVisible() end)
      if okv and vis == false then return false, 'outfit comp ' .. tostring(p.name) .. ' hidden by the game' end
    end
  end
  if type(entry.cuffs) == 'table' and entry.cuffsHidden ~= nil and entry.cuffsHidden > 0 then
    local okc, cwhy = cuffs_intact(entry)
    if not okc then return false, cwhy end
  end
  if entry.hairComp ~= nil and (M.ticks or 0) >= (entry.hairDeferTick or 0) then
    if not valid(entry.hairComp) then return false, 'hair comp invalid' end
    -- v1.37: compare only when BOTH names were readable (hair_mesh_name returns nil if the getter is unusable)
    local curName = hair_mesh_name(entry.hairComp)
    if entry.hairMeshName ~= nil and curName ~= nil and curName ~= entry.hairMeshName then
      return false, 'hair mesh replaced by game (' .. tostring(curName) .. ')'
    end
    -- v1.98: hair colour (Isabell's MI_Hair_02) replaced by the customization's coloured material -> re-assert
    if entry.hairMatName ~= nil then
      local curMat = mat_name(entry.hairComp)
      if curMat ~= nil and not mat_is(curMat, entry.hairMatName) then
        return false, 'hair material replaced by game (' .. tostring(curMat) .. ')'
      end
    end
  end
  -- v1.95: the game (customization refresh / outfit update) re-showed her own hair cards -> hide them again
  if entry.ownHairComp ~= nil and entry.ownHairHidden and entry.ownHairWasVisible ~= false then
    if not valid(entry.ownHairComp) then return false, 'own hair comp invalid' end
    local okv, vis = pcall(function() return entry.ownHairComp:IsVisible() end)
    if okv and vis == true then return false, 'own hair comp shown by game' end
  end
  -- v1.118: effigy base stats - concede to other-mod gear / re-grant when it is gone
  if WI.EffigyStats ~= nil then pcall(WI.EffigyStats.verify, entry.actor, entry, c.stats or (WI.Registry and WI.Registry.EFFIGY_STATS), 'look: ') end
  return true
end

dress_entry = function(f, key, c, why)
  local _, sname = servant_info(f)
  local guid = servant_guid(f)
  local entry = { actor = f, name = sname or short_name(f), parts = {}, guid = guid }
  local body = unwrap(idx(f, 'Mesh'))
  if not valid(body) then
    log('look: follower ' .. entry.name .. ' has no Mesh component - look skipped')
    return nil
  end
  entry.scale = apply_scale(f, body, entry, c) -- v1.96: stature = Isabell's 1.0 scale while the look is on
  entry.cuffState = hide_cuffs(f, entry, c) -- v1.98/v1.100: keep entry.cuffs as the TABLE (was overwritten with the string -> tick error loop)
  local n, err = add_clothes(f, body, entry, c)
  local pOk = 'off'
  if Preset ~= nil and c.applyPreset ~= false then
    entry.guardBefore = read_guard(f) -- v1.101: her original fingerprint (to tell a game reset from Fleshmark)
    pOk = Preset.apply(f, entry, c) -- v1.101: apply the curated Isabelle_base look (face/body/skin/eyes/makeup)
  end
  entry.preset = pOk
  local hOk, hErr
  if c.useIsabellHair == true then
    if pOk == 'applied' then
      entry.hairDeferUntil = os.clock() + 1.5 -- v1.102: preset hair Set Hair Parameters loads async; let it land before judging our hair override
      entry.hairDeferTick = (M.ticks or 0) + 15
    end
    hOk, hErr = apply_hair(f, entry, c)
  else
    -- v1.103: preset hair only (isabell_preset Set Hair Parameters); no SM_Hair override
    hOk, hErr = true, 'preset'
    entry.hairSource = 'preset'
  end
  entry.hairOk, entry.hairErr = hOk, hErr
  entry.guard = read_guard(f) -- v1.98: Fleshmark/preset fingerprint (yield signal)
  entry.guardDeferTick = (M.ticks or 0) + 25 -- v1.103: fresh spawn/re-summon customization may still settle for ~2.5 s; adopt guard changes in that window instead of yielding
  -- v1.118: Velyra base stats for survival (granted only when she has no other-mod equipment bonuses; concede rule)
  if WI.EffigyStats ~= nil then
    pcall(WI.EffigyStats.apply, f, entry, c.stats or (WI.Registry and WI.Registry.EFFIGY_STATS), 'look: ')
  end
  local pcc = nil
  pcall(function() pcc = unwrap(idx(f, 'CustomizationComponent')) end)
  log('look: probe ' .. entry.name .. ' guid=' .. tostring(guid) .. ' guard=' .. tostring(entry.guard))
  log('look: probe ' .. entry.name .. ' morphs ' .. probe_morphs(pcc))
  M.isabellLookApplied[key] = entry
  log(string.format('look: Isabell look applied to %s%s - clothes %d/%d (%s), preset=%s, hair=%s, hairMat=%s, cuffs=%s, scale=%s',
    entry.name, why and (' [' .. tostring(why) .. ']') or '', n, #(c.clothes or {}), err ~= '' and err or 'ok', tostring(entry.preset),
    hOk and tostring(hErr) or ('FAILED: ' .. tostring(hErr)), tostring(entry.hairMatCur), tostring(entry.cuffState), tostring(entry.scale)))
  return entry
end

-- 10 Hz tick from main.lua
function IsabellLook.tick()
  local c = cfg()
  M.isabellLookChosen = M.isabellLookChosen or {}
  M.isabellLookApplied = M.isabellLookApplied or {}
  -- v1.95: opt-in per follower - nobody chosen (or nothing left applied) -> zero work, no actor scan, nobody
  -- is auto-dressed (old saves / un-chosen followers keep their own look)
  if next(M.isabellLookChosen) == nil and next(M.isabellLookApplied) == nil then return end
  -- v1.03 overhead: the actor scan (FindAllOf + BPI calls per UAI actor) runs every 5th tick (~0.5 s) instead of 10 Hz
  if ((M.ticks or 0) % 5) ~= 0 then return end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return end
  local player = M.player
  local seen = {}
  M.isabellLookReapply = M.isabellLookReapply or {} -- v1.53 FIX: was nil -> first re-apply after a collar bind threw (line 512)
  for _, cand in ipairs(arr) do
    local f = unwrap(cand)
    if valid(f) and f ~= player then
      local nm = tostring(obj_name(f))
      local isHuman = nm:find('Customized', 1, true) ~= nil
      if (c.humanOnly == false) or isHuman then
        local key = look_key(f) -- v1.98: servant UID (survives area transitions), actor address fallback
        if M.isabellLookChosen[key] then -- v1.95: only followers the player picked with F6 (or dress_actor)
          seen[key] = true
          local entry = M.isabellLookApplied[key]
          if entry ~= nil and valid(entry.actor) then
            local okNow, why = check_entry(entry, c)
            if not okNow then
              -- v1.36: the game took the look away (bench/worker/outfit reset) -> rebuild it.
              -- v1.37: throttled - max 3 re-applies per actor per 15 s (v1.36's hair-name comparison misfired every
              -- tick -> endless component rebuilds + log spam -> game froze). Never loop.
              local nowT = os.clock()
              if (not entry.yielded) and entry.hairOld ~= nil and tostring(why):sub(1, 5) == 'hair ' then
                -- v1.102: only the hair override was overwritten (preset async hair load / customization refresh) ->
                -- re-assert the hair override alone; do NOT revert+re-dress (that would restart the preset hair load)
                entry.hairReassert = (entry.hairReassert or 0) + 1
                if entry.hairReassert <= 6 then
                  log('look: ' .. tostring(entry.name) .. ' hair override replaced (' .. tostring(why) .. ') - re-asserting hair only [' .. entry.hairReassert .. '/6]')
                  local hOk2, hErr2 = apply_hair(f, entry, c, true)
                  entry.hairOk, entry.hairErr = hOk2, hErr2
                end
              else
              local rt = M.isabellLookReapply[key]
              if rt == nil or (nowT - rt.first) > 15.0 then
                rt = { n = 0, first = nowT }
                M.isabellLookReapply[key] = rt
              end
              rt.n = rt.n + 1
              if rt.n <= 3 then
                log('look: ' .. tostring(entry.name) .. ' lost its Isabell look (' .. tostring(why) .. ') - re-applying [' .. rt.n .. '/3]')
                revert_entry(entry)
                M.isabellLookApplied[key] = nil
                entry = dress_entry(f, key, c, 're-apply: ' .. tostring(why))
              elseif rt.n == 4 then
                log('look: ' .. tostring(entry.name) .. ' re-apply throttled (still: ' .. tostring(why) .. ') - no more re-applies for 15s')
              end
              end
            end
          else
            if entry ~= nil then M.isabellLookApplied[key] = nil end
            -- v1.103: wait 1.0 s (10 ticks) after first seeing a freshly spawned/re-summoned actor so the game's
            -- own spawn customization load finishes before we apply the preset (prevents guard races)
            M.isabellLookSpawnTick = M.isabellLookSpawnTick or {}
            if M.isabellLookSpawnTick[key] == nil then M.isabellLookSpawnTick[key] = (M.ticks or 0) end
            if (M.ticks or 0) - M.isabellLookSpawnTick[key] >= 10 then
            local nowT = os.clock()
            local rt = M.isabellLookReapply[key]
            if rt == nil or (nowT - rt.first) > 15.0 then
              rt = { n = 0, first = nowT }
              M.isabellLookReapply[key] = rt
            end
            if rt.n < 3 then
              rt.n = rt.n + 1
              local e2 = dress_entry(f, key, c, 'chosen')
              if e2 ~= nil then
                M.isabellLookReapply[key] = nil
                if M.isabellLookSpawnTick ~= nil then M.isabellLookSpawnTick[key] = nil end
              else
                log('look: could not dress chosen follower ' .. tostring(short_name(f)) .. ' (attempt ' .. rt.n .. '/3)')
              end
            elseif rt.n == 3 then
              rt.n = 4
              log('look: could not dress chosen follower ' .. tostring(short_name(f)) .. ' - retry paused for 15s')
            end
            end -- v1.103 spawn-settle gate
          end
        end
      end
    end
  end
  for key, entry in pairs(M.isabellLookApplied) do
    if not seen[key] or not valid(entry.actor) then
      if valid(entry.actor) then
        -- v1.123 (user 2026-12-31: 'transmog does it hold during the scene'): the actor is temporarily NOT in the
        -- FindAllOf scan while a scene plays -> KEEP the layer (v1.122 reverted it at scene start and re-applied
        -- after the scene). Only a gone (invalid) actor clears the entry.
      else
        -- v1.98: actor gone (area transition / despawn). UID-keyed choices are KEPT so the tick re-dresses the same
        -- servant when she appears in the new area; actor-address fallback choices are dropped (address recycling).
        M.isabellLookApplied[key] = nil
        if tostring(key):sub(1, 6) == 'actor:' then M.isabellLookChosen[key] = nil end
        M.isabellLookReapply[key] = nil
      end
    elseif entry.sceneOn == nil or entry.hairOk ~= nil then
      -- v0.89: scene undress — in a scene hide the pieces flagged hideInScene (top, pants); show again after
      local sc = in_scene(entry.actor, player)
      if sc ~= entry.sceneOn then
        entry.sceneOn = sc
        set_scene_hidden(entry, sc)
        if sc or entry.sceneLogged then
          entry.sceneLogged = true
          log(string.format('look: %s scene %s - top/pants %s', tostring(entry.name), sc and 'started' or 'ended',
            sc and 'hidden' or 'shown again'))
        end
      end
    end
  end
  -- v1.98: stale actor-address fallback choices (no UID) are dropped when the actor is not in the scan
  for key in pairs(M.isabellLookChosen) do
    if tostring(key):sub(1, 6) == 'actor:' and not seen[key] then
      M.isabellLookChosen[key] = nil
      M.isabellLookReapply[key] = nil
    end
  end
  if M.isabellLookSpawnTick ~= nil then
    for key in pairs(M.isabellLookSpawnTick) do
      if not seen[key] then M.isabellLookSpawnTick[key] = nil end
    end
  end
end

-- v1.41: force-dress one specific actor right now (isabelle.lua calls this after it spawns/registers the
-- follower; doesn't wait for the next scan or the follower flags). v1.95: marks her as chosen (opt-in).
function IsabellLook.dress_actor(actor)
  if not valid(actor) then return false end
  local c = cfg()
  if c.enabled == false then return false end
  M.isabellLookChosen = M.isabellLookChosen or {}
  M.isabellLookApplied = M.isabellLookApplied or {}
  local key = look_key(actor)
  M.isabellLookChosen[key] = true
  local entry = M.isabellLookApplied[key]
  if entry ~= nil and valid(entry.actor) then return true end
  return dress_entry(actor, key, c, 'Isabelle bind') ~= nil
end

-- v1.117: another effigy (Effigy: Goddess) takes this follower over -> drop the Young Isabelle layer + choice
-- (reverts armour/preset/hair/scale, then clears the key so the tick stops re-dressing her).
function IsabellLook.release_follower(actor, why)
  if not valid(actor) then return false end
  M.isabellLookChosen = M.isabellLookChosen or {}
  M.isabellLookApplied = M.isabellLookApplied or {}
  M.isabellLookReapply = M.isabellLookReapply or {}
  local key, _, sname = look_key(actor)
  local entry = M.isabellLookApplied[key]
  if not M.isabellLookChosen[key] and entry == nil then return false end
  M.isabellLookChosen[key] = nil
  if entry ~= nil then revert_entry(entry) end
  M.isabellLookApplied[key] = nil
  M.isabellLookReapply[key] = nil
  if M.isabellLookSpawnTick ~= nil then M.isabellLookSpawnTick[key] = nil end
  log('look: Young Isabelle effigy released from ' .. tostring(sname or short_name(actor)) .. ' (' .. tostring(why) .. ')')
  return true
end

-- v1.117: helpers shared with goddess_effigy.lua (second effigy layer reuses the aim picker / identity / guard)
IsabellLook.aim_pick = aim_pick
IsabellLook.look_key = look_key
IsabellLook.read_guard = read_guard
IsabellLook.obj_label = obj_label
IsabellLook.load_asset = load_asset
IsabellLook.short_name = short_name
IsabellLook.hair_mesh_name = hair_mesh_name
IsabellLook.set_skinned_mesh = set_skinned_mesh
IsabellLook.set_rel = set_rel
IsabellLook.read_rel = read_rel
IsabellLook.own_hair_comp = own_hair_comp
IsabellLook.hide_own_hair = hide_own_hair
IsabellLook.show_own_hair = show_own_hair
IsabellLook.mat_name = mat_name
IsabellLook.mat_is = mat_is
IsabellLook.set_anim_class = set_anim_class -- v1.120: used by goddess_effigy.lua for ABP_Godess on the body mesh
IsabellLook.resolve_anim_class = resolve_hair_anim
IsabellLook.hide_cuffs = hide_cuffs -- v1.122: Goddess effigy hides the slave collars/cuffs too
IsabellLook.restore_cuffs = restore_cuffs
IsabellLook.cuffs_intact = cuffs_intact
IsabellLook.in_scene = in_scene -- v1.125: Goddess effigy switches back to her own anim BP during scenes

return IsabellLook
