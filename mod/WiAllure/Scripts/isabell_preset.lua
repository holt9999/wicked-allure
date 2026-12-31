-- ===========================================================================
-- MODULE: IsabellPreset (v1.101) — applies the curated "Isabelle_base" appearance preset to a transformed
--   follower through her own CustomizationComponent setters, and restores her original look exactly on OFF.
--   Registry.ISABELL_PRESET (generated from %LOCALAPPDATA%\WickedIsland\Saved\Isabelle_base.json):
--     skin (index + tint), eyes (index + emissive strength/colour), makeup (mask index + colour),
--     lipstick (colour + intensity), pubic hair (index + colour), currentMorphs + longTermMorphs.
--   Hair is NOT applied here: the transformation overrides SM_Hair with Isabell's hair (SK_FHair_07 +
--   MI_Hair_02) after this; the preset's hair fields are only for normal (creator / Fleshmark) use.
--   Ownership: before writing anything we snapshot the component's live values (maps + scalars + colours);
--   restore() writes the snapshot back (morph union: preset-only keys -> 0, old keys -> old value).
--   The transform shell (isabell_look.lua) calls apply() after clothes, then reads the customization guard;
--   if Fleshmark changes the look later the entry yields and this snapshot is dropped (never restored over
--   the player's preset).
-- ===========================================================================
local WI = WI
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx = Host.valid, Host.unwrap, Host.idx
local IsabellPreset = {}

local function cfg()
  return (WI.Registry and WI.Registry.ISABELL_PRESET) or nil
end

local function lin(col)
  if type(col) ~= 'table' then return nil end
  return { R = tonumber(col.R) or 0.0, G = tonumber(col.G) or 0.0, B = tonumber(col.B) or 0.0, A = tonumber(col.A) or 0.0 }
end

local function read_lin(cc, prop)
  local c = nil
  pcall(function() c = idx(cc, prop) end)
  if c == nil then return nil end
  local r, g, b, a = nil, nil, nil, nil
  pcall(function() r = tonumber(unwrap(idx(c, 'R'))) end)
  pcall(function() g = tonumber(unwrap(idx(c, 'G'))) end)
  pcall(function() b = tonumber(unwrap(idx(c, 'B'))) end)
  pcall(function() a = tonumber(unwrap(idx(c, 'A'))) end)
  if r == nil or g == nil or b == nil then return nil end
  return { R = r, G = g, B = b, A = a or 0.0 }
end

local function read_num(cc, prop)
  local v = nil
  pcall(function() v = idx(cc, prop) end)
  return tonumber(unwrap(v))
end

-- v1.102 hair transform ({Rotation{X,Y,Z,W}, Translation{X,Y,Z}, Scale3D{X,Y,Z}})
local function read_quat(v)
  local out = nil
  if v == nil then return nil end
  pcall(function()
    local x, y, z, w = tonumber(unwrap(idx(v, 'X'))), tonumber(unwrap(idx(v, 'Y'))), tonumber(unwrap(idx(v, 'Z'))), tonumber(unwrap(idx(v, 'W')))
    if x and y and z and w then out = { X = x, Y = y, Z = z, W = w } end
  end)
  return out
end
local function read_vec(v)
  local out = nil
  if v == nil then return nil end
  pcall(function()
    local x, y, z = tonumber(unwrap(idx(v, 'X'))), tonumber(unwrap(idx(v, 'Y'))), tonumber(unwrap(idx(v, 'Z')))
    if x and y and z then out = { X = x, Y = y, Z = z } end
  end)
  return out
end
local function read_transform(cc, prop)
  local t = nil
  pcall(function() t = idx(cc, prop) end)
  if t == nil then return nil end
  local r, tr, sc = nil, nil, nil
  pcall(function() r = idx(t, 'Rotation') end)
  pcall(function() tr = idx(t, 'Translation') end)
  pcall(function() sc = idx(t, 'Scale3D') end)
  local rot, trans, scale = read_quat(r), read_vec(tr), read_vec(sc)
  if rot and trans and scale then return { Rotation = rot, Translation = trans, Scale3D = scale } end
  return nil
end
local function lin_close(a, b)
  if a == nil or b == nil then return false end
  return math.abs((a.R or 0) - (b.R or 0)) < 0.01 and math.abs((a.G or 0) - (b.G or 0)) < 0.01
    and math.abs((a.B or 0) - (b.B or 0)) < 0.01 and math.abs((a.A or 0) - (b.A or 0)) < 0.01
end

-- TMap<FName, double> -> plain { [name] = value }. ForEach keys arrive as RemoteUnrealParam<FName>.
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

local function read_map(cc, prop)
  local m = nil
  pcall(function() m = idx(cc, prop) end)
  local out = {}
  if m == nil then return out, false end
  local ok = false
  if type(m) == 'table' then
    for k, v in pairs(m) do out[morph_key(k)] = tonumber(unwrap(v)) or 0.0 end
    ok = true
  else
    ok = pcall(function()
      m:ForEach(function(k, v) out[morph_key(k)] = tonumber(unwrap(v)) or 0.0 end)
    end)
  end
  return out, ok
end

local function snapshot(cc)
  local old = {}
  old.skinTextureIndex = read_num(cc, 'Skin Texture index')
  old.skinTint = read_lin(cc, 'Skin tint')
  old.eyeColorIndex = read_num(cc, 'Eye color Index')
  old.eyeGlow = read_num(cc, 'EyeGlow')
  old.eyeGlowColor = read_lin(cc, 'GlowColor')
  old.makeupMaskIndex = read_num(cc, 'MakeupMaskIndex')
  old.makeupColor = read_lin(cc, 'Makeup Color')
  old.lipstickIntensity = read_num(cc, 'LipstickIntensity')
  old.lipstickColor = read_lin(cc, 'LipstickColor')
  old.pubicHairIndex = read_num(cc, 'PubicHairIndex')
  old.pubicHairColor = read_lin(cc, 'PubicHairColor')
  old.currentMorphs, old.curOk = read_map(cc, 'CurrentMorphs')
  old.longTermMorphs, old.ltOk = read_map(cc, 'LongTermMorphs')
  -- v1.102 hair fields (Fleshmark flow showed preset hair state matters for the final colour)
  old.hairTypeIndex = read_num(cc, 'HairTypeIndex')
  old.hairRootColor = read_lin(cc, 'Hair root color')
  old.hairTipColor = read_lin(cc, 'Hair tip color')
  old.hairTransform = read_transform(cc, 'Hair Transform')
  return old
end

-- one morph map: set every key of `target`; zero keys that exist only in `prior` (followers' own morphs the
-- preset does not use). longTerm = true writes the LongTermMorphs map.
local function apply_morph_map(cc, target, prior, longTerm, label)
  local names, seen = {}, {}
  for k in pairs(target or {}) do if not seen[k] then seen[k] = true; names[#names + 1] = k end end
  for k in pairs(prior or {}) do if not seen[k] then seen[k] = true; names[#names + 1] = k end end
  local okN, failN = 0, 0
  local fails = {}
  for _, nm in ipairs(names) do
    local v = (target and target[nm]) or 0.0
    local fn = nil
    pcall(function() fn = cc['Apply Morph'] end)
    local ok, err = pcall(function() return cc['Apply Morph'](cc, FName(nm), v, longTerm == true, true) end)
    if ok then okN = okN + 1 else
      failN = failN + 1
      if #fails < 3 then fails[#fails + 1] = tostring(nm) .. ':' .. tostring(err):sub(1, 70) end
    end
  end
  log(string.format('preset: %s morphs - %d set, %d failed%s', label, okN, failN, failN > 0 and (' [' .. table.concat(fails, ' ; ') .. ']') or ''))
  return okN, failN
end

local function write_fields(cc, src, prior, tag)
  apply_morph_map(cc, src.currentMorphs, prior and prior.currentMorphs, false, tag .. ' current')
  apply_morph_map(cc, src.longTermMorphs, prior and prior.longTermMorphs, true, tag .. ' longTerm')
  local notes = {}
  local function call(fn, ...)
    local args = { ... }
    local ok, err = pcall(function() return cc[fn](cc, table.unpack(args)) end)
    notes[#notes + 1] = fn .. '=' .. tostring(ok) .. (ok and '' or ('(' .. tostring(err):sub(1, 60) .. ')'))
    return ok
  end
  if src.skinTextureIndex ~= nil then call('Set Skin Parameters', math.floor(src.skinTextureIndex), lin(src.skinTint) or { R = 1, G = 1, B = 1, A = 1 }) end
  if src.eyeColorIndex ~= nil then call('Set Eyes Parameters', math.floor(src.eyeColorIndex), tonumber(src.eyeGlow) or 0.0, lin(src.eyeGlowColor) or { R = 0, G = 0, B = 0, A = 0 }) end
  if src.makeupMaskIndex ~= nil then call('Set Makeup Parameters', math.floor(src.makeupMaskIndex), lin(src.makeupColor) or { R = 0, G = 0, B = 0, A = 0 }) end
  if src.lipstickIntensity ~= nil then call('Set Lipstick Parameters', lin(src.lipstickColor) or { R = 0, G = 0, B = 0, A = 1 }, tonumber(src.lipstickIntensity) or 0.0) end
  if src.pubicHairIndex ~= nil then call('Set Pubic Hair Parameters', math.floor(src.pubicHairIndex), lin(src.pubicHairColor) or { R = 0, G = 0, B = 0, A = 1 }) end
  -- v1.102 hair: only call Set Hair Parameters when the hair state actually differs (it triggers an async hair
  -- load; skipping when already equal keeps a re-apply from restarting that load)
  if src.hairTypeIndex ~= nil and src.hairTransform ~= nil then
    local curIdx = read_num(cc, 'HairTypeIndex')
    local curRoot = read_lin(cc, 'Hair root color')
    local curTip = read_lin(cc, 'Hair tip color')
    local same = curIdx ~= nil and math.floor(curIdx) == math.floor(src.hairTypeIndex)
      and lin_close(curRoot, src.hairRootColor) and lin_close(curTip, src.hairTipColor)
    if same then
      notes[#notes + 1] = 'Set Hair Parameters=skipped(already ' .. tostring(src.hairTypeIndex) .. ')'
    else
      call('Set Hair Parameters', math.floor(src.hairTypeIndex), lin(src.hairTipColor) or { R = 0, G = 0, B = 0, A = 1 },
        lin(src.hairRootColor) or { R = 0, G = 0, B = 0, A = 1 }, src.hairTransform)
    end
  end
  log(string.format('preset: %s fields - %s', tag, table.concat(notes, ' ')))
end

-- apply the curated preset to the follower; entry.presetOld keeps her original snapshot for restore
function IsabellPreset.apply(actor, entry, c)
  local p = cfg()
  if p == nil then return 'no preset config' end
  local cc = nil
  pcall(function() cc = unwrap(idx(actor, 'CustomizationComponent')) end)
  if not valid(cc) then return 'no CustomizationComponent' end
  local old = snapshot(cc)
  entry.presetOld = old
  write_fields(cc, p, old, 'apply')
  -- readback
  local ski = read_num(cc, 'Skin Texture index')
  local eci = read_num(cc, 'Eye color Index')
  local mki = read_num(cc, 'MakeupMaskIndex')
  local lip = read_num(cc, 'LipstickIntensity')
  local eg = read_num(cc, 'EyeGlow')
  local hci = read_num(cc, 'HairTypeIndex')
  log(string.format('preset: apply readback skin=%s eye=%s eyeGlow=%s makeup=%s lipstick=%s hair=%s (want %s/%s/%s/%s/%s/%s)', tostring(ski), tostring(eci), tostring(eg), tostring(mki), tostring(lip), tostring(hci),
    tostring(p.skinTextureIndex), tostring(p.eyeColorIndex), tostring(p.eyeGlow), tostring(p.makeupMaskIndex), tostring(p.lipstickIntensity), tostring(p.hairTypeIndex)))
  return 'applied'
end

-- restore the follower's original customization from the snapshot taken at apply()
function IsabellPreset.restore(actor, old)
  if old == nil then return false end
  local cc = nil
  pcall(function() cc = unwrap(idx(actor, 'CustomizationComponent')) end)
  if not valid(cc) then return false end
  local cur = snapshot(cc)
  write_fields(cc, old, cur, 'restore')
  local ski = read_num(cc, 'Skin Texture index')
  local eci = read_num(cc, 'Eye color Index')
  local mki = read_num(cc, 'MakeupMaskIndex')
  local lip = read_num(cc, 'LipstickIntensity')
  local hci = read_num(cc, 'HairTypeIndex')
  log(string.format('preset: restore readback skin=%s eye=%s makeup=%s lipstick=%s hair=%s (orig %s/%s/%s/%s/%s)', tostring(ski), tostring(eci), tostring(mki), tostring(lip), tostring(hci),
    tostring(old.skinTextureIndex), tostring(old.eyeColorIndex), tostring(old.makeupMaskIndex), tostring(old.lipstickIntensity), tostring(old.hairTypeIndex)))
  return true
end

return IsabellPreset
