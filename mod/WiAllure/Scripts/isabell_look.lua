-- ===========================================================================
-- MODULE: IsabellLook (v0.88) — dresses the human follower (customized slave) as Isabell.
--   Isabell's look (from her exported blueprint BP_UAI_Isabell): the base female body + three clothing skeletal
--   meshes (MageTop / MageLegs / MageBoots) posed from the body mesh, and hair SK_FHair_07 (material MI_Hair_02)
--   attached to the head socket (loc -166,1,0 / pitch -90 / scale 1.2,1.1,1.0).
--   For each human follower (class name contains 'Customized', GetIsFollower or Is Entity Servant):
--     * clothes: three own SkeletalMeshComponents added to the follower, attached to her body Mesh, skinned to
--       the Mage meshes and posed from the body (leader pose; top = leader with tick, legs/boots follow).
--       Also placed into her AC_AIEquipment slots (BodyMesh / PantsMesh / BootsMesh) when present, so the game's
--       own scene rules can hide the top/bottoms.
--     * hair: her own SM_Hair component gets Isabell's hair mesh + material + head-socket placement. Old mesh /
--       material / placement are saved for restoring on toggle OFF.
--   F6 toggles the look ON/OFF live (default Registry.ISABELL_LOOK.enabled). Applied automatically when a human
--   follower is present (re-applied after a re-summon). Logs tagged `look: ...`.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local IsabellLook = {}

local DEFAULTS = {
  enabled = true,
  humanOnly = true,
  equipSlots = true,
  onlyIsabelle = true, -- v1.42: auto-scan dresses only servants whose name is Isabelle (collar-created one is named by isabelle.lua)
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

-- hair: swap her SM_Hair component to Isabell's hair mesh / material / head placement (old look saved)
local function apply_hair(actor, entry, c)
  local h = c.hair
  if h == nil then return false, 'no hair config' end
  local hc = nil
  for _, nm in ipairs({ 'SM_Hair', 'Hair', 'HairMesh' }) do
    local x = Host.get_comp(actor, nm)
    if valid(x) then hc = x; break end
  end
  if not valid(hc) then return false, 'SM_Hair component not found' end
  local mesh = load_asset(h.mesh)
  if mesh == nil then return false, 'hair mesh asset not found' end
  local mat = load_asset(h.material)
  local old = read_rel(hc)
  pcall(function() old.mesh = unwrap(idx(hc, 'SkeletalMeshAsset')) or unwrap(idx(hc, 'SkinnedAsset')) or unwrap(idx(hc, 'SkeletalMesh')) end)
  pcall(function() old.mat = unwrap(hc:GetMaterial(0)) end)
  pcall(function() old.anim = unwrap(hc:GetAnimInstanceClass()) end) -- v1.43: saved so F6 OFF restores her own hair anim
  entry.hairComp = hc
  entry.hairOld = old
  local okM = set_skinned_mesh(hc, mesh)
  if valid(mat) then pcall(function() hc:SetMaterial(0, mat) end) end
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
  return okM, okM and 'ok' or 'hair mesh set failed'
end

local function restore_hair(entry)
  local hc, old = entry.hairComp, entry.hairOld
  if not (valid(hc) and old ~= nil) then return false end
  if valid(old.mesh) then set_skinned_mesh(hc, old.mesh) end
  if valid(old.mat) then pcall(function() hc:SetMaterial(0, old.mat) end) end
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
  restore_hair(entry)
end

-- v0.89: hide / show the scene-hidden pieces (top + pants) for an entry
local function set_scene_hidden(entry, hidden)
  for _, p in ipairs(entry.parts or {}) do
    if type(p) == 'table' and p.hide and valid(p.comp) then
      pcall(function() p.comp:SetVisibility(not hidden, true) end)
    end
  end
end

-- F6 toggle
function IsabellLook.toggle(player)
  player = player or M.player
  local c = cfg()
  if M.isabellLookOn == nil then M.isabellLookOn = (c.enabled ~= false) end
  M.isabellLookOn = not M.isabellLookOn
  if not M.isabellLookOn then
    for _, entry in pairs(M.isabellLookApplied or {}) do revert_entry(entry) end
    M.isabellLookApplied = {}
  end
  log('look: Isabell look = ' .. (M.isabellLookOn and 'ON' or 'OFF') .. ' (F6)')
  if valid(player) then pcall(function() Host.hint(player, 'Isabell look: ' .. (M.isabellLookOn and 'ON' or 'OFF'), 1.5) end) end
end

-- v1.36 (user 2026-12-29: "i place isabelle in a bench and she lost her appearance and f6 didnt bring it
-- back while in the bench"): (1) is the dressed look still intact? The game (bench / worker state / outfit
-- logic) can overwrite the hair mesh or destroy/hide/detach our outfit comps -> detect and re-apply.
local function check_entry(entry, c)
  if not valid(entry.actor) then return false, 'actor invalid' end
  local body = unwrap(idx(entry.actor, 'Mesh'))
  if not valid(body) then return false, 'no body Mesh comp' end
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
  if entry.hairComp ~= nil then
    if not valid(entry.hairComp) then return false, 'hair comp invalid' end
    -- v1.37: compare only when BOTH names were readable (hair_mesh_name returns nil if the getter is unusable)
    local curName = hair_mesh_name(entry.hairComp)
    if entry.hairMeshName ~= nil and curName ~= nil and curName ~= entry.hairMeshName then
      return false, 'hair mesh replaced by game (' .. tostring(curName) .. ')'
    end
  end
  return true
end

-- v1.42: the servant's display name from the record (STR_ServantData; Name_18_... is the name). nil when unreadable.
-- v1.52: the field is an FString userdata (probe log: `Name_18_...=FString: 0x...`; tostring only gives the pointer)
-- -> Host.text_str (:ToString()) turns it into the real name. The out table can be the flat record (UE4SS out tables
-- hold the struct fields directly) or nest the record under the param name.
local SERVANT_NAME_FIELD = 'Name_18_4CF2D9004F0766CE9F098E94301255FA'
local function name_from_data(data)
  if type(data) ~= 'table' then return nil end
  local cands = { data }
  for _, k in ipairs({ 'Servant Data', 'Data', 'ServantData' }) do
    local sub = rawget(data, k)
    if type(sub) == 'table' then cands[#cands + 1] = sub end
  end
  for _, d in ipairs(cands) do
    local nm = nil
    pcall(function() nm = idx(d, SERVANT_NAME_FIELD) end)
    local s = Host.text_str(nm)
    if s ~= nil then return s end
  end
  return nil
end

local function keys_of(t, maxn)
  local out = {}
  if type(t) == 'table' then for k in pairs(t) do out[#out + 1] = tostring(k):sub(1, 34) end end
  return table.concat(out, ','):sub(1, maxn or 240)
end

-- v1.51: v1.50 log showed `look: skip BP_UAI_Customized_Slave_C - servant name "nil" is not Isabelle` -> the
-- handler lookup returned nothing for the player's own follower. Try the actor's own AC_ServantData component
-- first (Get Servant Data(out Servant Data)), then the handler (Get Servant Data From Actor(actor, out Servant
-- Data, out Success)), and log what both return so we can see it.
local function servant_display_name(actor)
  local player = M.player
  if not valid(player) then return nil end
  -- 1) the actor's own AC_ServantData component: Get Servant Data(out Servant Data)
  local sd = Host.get_comp(actor, 'AC_ServantData')
  if valid(sd) then
    local out = {}
    local ok, ret = pcall(function() return sd['Get Servant Data'](sd, out) end)
    local nm = name_from_data(out) or name_from_data(ret)
    if nm ~= nil then return nm end
    local ok2, r2 = pcall(function() return sd['Get Servant Data'](sd) end)
    if ok2 then nm = name_from_data(r2) end
    if nm ~= nil then return nm end
    log('look: name via AC_ServantData nil (ok=' .. tostring(ok) .. ' retType=' .. type(ret) .. ' outKeys=' .. keys_of(out, 200)
      .. ' | no-out ok=' .. tostring(ok2) .. ' retType=' .. type(r2)
      .. (ok and '' or (' err=' .. tostring(ret):gsub('\n', ' '):sub(-120))) .. ')')
  else
    log('look: actor has no AC_ServantData component')
  end
  -- 2) the handler: Get Servant Data From Actor(actor, out Servant Data, out Success) -> o = record fields, b = {Success}
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  local sh = valid(pc) and Host.get_comp(pc, 'AC_ServantHandler') or nil
  if valid(sh) then
    local o, b = {}, {}
    local ok, err = pcall(function() return sh['Get Servant Data From Actor'](sh, actor, o, b) end)
    if not ok then
      log('look: name via handler FAILED err=' .. tostring(err):gsub('\n', ' '):sub(-180))
      return nil
    end
    local nm = name_from_data(o) or name_from_data(b)
    if nm ~= nil then return nm end
    log('look: name via handler nil | dataKeys=' .. keys_of(o, 240) .. ' | successKeys=' .. keys_of(b, 80))
  end
  return nil
end

local function dress_entry(f, key, c, why)
  local entry = { actor = f, name = short_name(f), parts = {} }
  local body = unwrap(idx(f, 'Mesh'))
  if not valid(body) then
    log('look: follower ' .. entry.name .. ' has no Mesh component - look skipped')
    return nil
  end
  local n, err = add_clothes(f, body, entry, c)
  local hOk, hErr = apply_hair(f, entry, c)
  entry.hairOk, entry.hairErr = hOk, hErr
  M.isabellLookApplied[key] = entry
  log(string.format('look: Isabell look applied to %s%s - clothes %d/%d (%s), hair=%s',
    entry.name, why and (' [' .. tostring(why) .. ']') or '', n, #(c.clothes or {}), err ~= '' and err or 'ok',
    hOk and tostring(hErr) or ('FAILED: ' .. tostring(hErr))))
  return entry
end

-- 10 Hz tick from main.lua
function IsabellLook.tick()
  local c = cfg()
  if M.isabellLookOn == nil then M.isabellLookOn = (c.enabled ~= false) end
  if not M.isabellLookOn then return end
  -- v1.03 overhead: the actor scan (FindAllOf + BPI calls per UAI actor) runs every 5th tick (~0.5 s) instead of 10 Hz
  if ((M.ticks or 0) % 5) ~= 0 then return end
  local okA, arr = pcall(FindAllOf, 'BP_UAI_Base_C')
  if not (okA and type(arr) == 'table') then return end
  local player = M.player
  local seen = {}
  M.isabellLookApplied = M.isabellLookApplied or {}
  M.isabellLookKnown = M.isabellLookKnown or {}
  M.isabellLookSkipped = M.isabellLookSkipped or {} -- v1.50 FIX: was nil -> indexing it threw and aborted the whole scan
  M.isabellLookReapply = M.isabellLookReapply or {} -- v1.53 FIX: was nil -> first re-apply after a collar bind threw (line 512)
  for _, cand in ipairs(arr) do
    local f = unwrap(cand)
    if valid(f) and f ~= player then
      local nm = tostring(obj_name(f))
      local isHuman = nm:find('Customized', 1, true) ~= nil
      if (c.humanOnly == false) or isHuman then
        local key = actor_key(f)
        local entry = M.isabellLookApplied[key]
        if entry ~= nil and valid(entry.actor) then
          seen[key] = true -- already dressed: no BPI calls needed (v1.03)
          local okNow, why = check_entry(entry, c)
          if not okNow then
            -- v1.36: the game took the look away (bench/worker/outfit reset) -> rebuild it.
            -- v1.37: throttled - max 3 re-applies per actor per 15 s (v1.36's hair-name comparison misfired every
            -- tick -> endless component rebuilds + log spam -> game froze). Never loop.
            local nowT = os.clock()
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
        else
          if entry ~= nil then M.isabellLookApplied[key] = nil end
        end
        if entry == nil then
          local fol = call_bool_fn(f, 'GetIsFollower')
          local srv = call_bool_fn(f, 'Is Entity Servant')
          local known = M.isabellLookKnown[key] == true
          local flags = (fol == true) or (srv == true)
          local eligible = flags or known
          local why = nil
          if eligible and known and not flags then why = 'known follower, flags off (bench/work?)' end
          -- v1.42 (user 2026-12-29: "other collars in my inventory came out with her clothing"): the automatic
          -- scan only dresses servants whose NAME is Isabelle (the player's own Isabelle + the Collar of Isabelle
          -- follower, which isabelle.lua names Isabelle). Other collared slaves keep their own clothes.
          -- Explicit IsabellLook.dress_actor(actor) (isabelle.lua) always dresses and marks the actor as known.
          if eligible and not known and c.onlyIsabelle ~= false then
            local nm2 = servant_display_name(f)
            if nm2 ~= nil and tostring(nm2):lower():find('isabell', 1, true) then
              M.isabellLookKnown[key] = true
            else
              if M.isabellLookSkipped[key] == nil then
                M.isabellLookSkipped[key] = true
                log('look: skip ' .. tostring(short_name(f)) .. ' - servant name "' .. tostring(nm2) .. '" is not Isabelle')
              end
              eligible = false
            end
          end
          if eligible then
            seen[key] = true
            dress_entry(f, key, c, why)
          end
          -- v1.48 diagnostics: customized actor skipped because it is neither follower nor servant (logged once per actor)
          if (not eligible) and flags ~= true and M.isabellLookSkipped[key] == nil then
            M.isabellLookSkipped[key] = true
            log('look: skip ' .. tostring(nm) .. ' - not a follower/servant (fol=' .. tostring(fol) .. ' srv=' .. tostring(srv) .. ')')
          end
        end
      end
    end
  end
  for key, entry in pairs(M.isabellLookApplied) do
    if not seen[key] or not valid(entry.actor) then
      M.isabellLookApplied[key] = nil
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
end

-- v1.41: force-dress one specific actor right now (isabelle.lua calls this after it spawns/registers the
-- follower; doesn't wait for the next scan or the follower flags). Also remembers her as a known follower.
function IsabellLook.dress_actor(actor)
  if not valid(actor) then return false end
  local c = cfg()
  if M.isabellLookOn == nil then M.isabellLookOn = (c.enabled ~= false) end
  M.isabellLookApplied = M.isabellLookApplied or {}
  M.isabellLookKnown = M.isabellLookKnown or {}
  local key = actor_key(actor)
  M.isabellLookKnown[key] = true
  if M.isabellLookOn == false then return false end
  local entry = M.isabellLookApplied[key]
  if entry ~= nil and valid(entry.actor) then return true end
  return dress_entry(actor, key, c, 'Isabelle bind') ~= nil
end

return IsabellLook
