-- ===========================================================================
-- MODULE: StaffFX (v1.108) — item LIGHT: the player's GuidingLight glow follows the item in hand
--   v1.102–v1.107 used WiWeaponFX's sword-aura Niagara (NS_StylizedWeapon_V2_03) on the staff / hand.
--   On the staff it read as "a big sword over the staff" / Stormbringer turned sideways (user,
--   2026-12-27) -> the Niagara FX is DROPPED (v1.108). What is left is just a POINT LIGHT: the game's
--   GuidingLight component on the player (the same light WiWeaponFX uses for Stormbringer/Dawnbringer)
--   is turned on with the look's colour:
--     STAFF MODE (a school staff in hand)  -> school palette light (pyromancer amber, sanguine crimson,
--                                             allure ice cyan, tempest blue-violet, hedge emerald, trinity gold)
--     CAST MODE  (a sigil in hand)         -> the sigil's spell palette light (Fan of Flames deeper
--                                             red-orange, Meteor white-orange, Reanimate necrotic green, ...)
--   Unequip / swap / save switch -> GuidingLight restored to its saved defaults and hidden.
--   Ticked from the main 10 Hz tick (StaffFX.tick). No spawned components, no Niagara.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local StaffFX = {}

-- light presets: colour (sRGB, passed to SetLightColor(col, true)), intensity, attenuation radius
local function lt(r, g, b, intensity, radius)
  return { r = r, g = g, b = b, intensity = intensity, radius = radius }
end
-- per-spell lights = CAST MODE (sigil in hand)
-- v1.151 (user playtest 2026-12-27): gear lights were too bright -> intensity halved and radius x 0.6 across
-- the board (Dawnbringer in WiWeaponFX stays bright on purpose). The three fire spells now share ONE fire
-- light (they used to be 3 different colours/intensities): fireball = firebomb = meteor.
local FIRE_LIGHT = lt(1.00, 0.45, 0.08, 2.5, 312)
local SPELL_LIGHTS = {
  fireball       = FIRE_LIGHT,
  firebomb       = FIRE_LIGHT, -- Fan of Flames
  meteor         = FIRE_LIGHT,
  storm_bolt     = lt(0.48, 0.55, 1.00, 2.75, 324),
  sanguine_lance = lt(0.85, 0.07, 0.09, 2.25, 288),
  reanimate      = lt(0.35, 0.95, 0.40, 2.5, 300),
  frost_snare    = lt(0.45, 0.80, 1.00, 2.25, 294),
  tentacle       = lt(0.30, 0.85, 0.45, 2.25, 294),
  charm          = lt(0.95, 0.45, 0.75, 2.25, 294),
  flight         = lt(0.55, 0.85, 1.00, 2.50, 312),
}
-- per-school lights = STAFF MODE (school staff in hand)
local SCHOOL_LIGHTS = {
  pyromancer = FIRE_LIGHT,
  sanguine   = SPELL_LIGHTS.sanguine_lance,
  allure     = SPELL_LIGHTS.frost_snare,
  tempest    = SPELL_LIGHTS.storm_bolt,
  hedge      = lt(0.18, 0.85, 0.68, 2.25, 294),
  trinity    = lt(1.00, 0.85, 0.55, 2.75, 324),
}
local DEFAULT_LIGHT = lt(0.80, 0.80, 0.85, 2.25, 288)

local LIGHT_DEFAULT_INTENSITY = 20.0
local LIGHT_DEFAULT_RADIUS = 3500.0

local S = { key = nil, lightOn = false, orig = nil, playerName = nil }
StaffFX.state = S
StaffFX.SPELL_LIGHTS = SPELL_LIGHTS
StaffFX.SCHOOL_LIGHTS = SCHOOL_LIGHTS

local function get_light(player)
  return Host.get_comp(player, 'GuidingLight')
end

local function save_orig(light)
  if S.orig ~= nil then return end
  local orig = { intensity = LIGHT_DEFAULT_INTENSITY, radius = LIGHT_DEFAULT_RADIUS, color = nil }
  local i = tonumber(unwrap(idx(light, 'Intensity')))
  local r = tonumber(unwrap(idx(light, 'AttenuationRadius')))
  if i then orig.intensity = i end
  if r then orig.radius = r end
  local okc, lc = pcall(function() return light:GetLightColor() end)
  lc = okc and unwrap(lc) or nil
  if lc ~= nil then
    local cr, cg, cb = tonumber(unwrap(idx(lc, 'R'))), tonumber(unwrap(idx(lc, 'G'))), tonumber(unwrap(idx(lc, 'B')))
    local ca = tonumber(unwrap(idx(lc, 'A')))
    if cr and cg and cb then orig.color = { R = cr, G = cg, B = cb, A = ca or 1.0 } end
  end
  S.orig = orig
  log(string.format('stafffx: saved GuidingLight defaults intensity=%.1f radius=%.0f color=%s',
    orig.intensity, orig.radius, orig.color and 'saved' or 'none'))
end

-- turn the GuidingLight on with the look's colour/intensity/radius; returns false when the light is missing
local function light_on(player, cfg)
  local light = get_light(player)
  if light == nil then return false end
  save_orig(light)
  local col = { R = cfg.r, G = cfg.g, B = cfg.b, A = 1.0 }
  pcall(function() light:SetVisibility(true, false) end)
  pcall(function() light:SetIntensity(cfg.intensity) end)
  pcall(function() light:SetAttenuationRadius(cfg.radius) end)
  pcall(function() light:SetLightColor(col, true) end)
  S.lightOn = true
  return true
end

local function light_off(player, why)
  if not S.lightOn then return end
  local light = get_light(player)
  if light then
    local o = S.orig or {}
    pcall(function() light:SetIntensity(o.intensity or LIGHT_DEFAULT_INTENSITY) end)
    pcall(function() light:SetAttenuationRadius(o.radius or LIGHT_DEFAULT_RADIUS) end)
    if o.color then pcall(function() light:SetLightColor(o.color, false) end) end
    pcall(function() light:SetVisibility(false, false) end)
  end
  S.lightOn = false
  log('stafffx: light off+restored (' .. tostring(why) .. ')')
end

function StaffFX.turn_off(player, why)
  local was = S.key
  light_off(player, why)
  if was ~= nil then log('stafffx: off (' .. tostring(why) .. ')') end
  S.key = nil
end

-- 10 Hz tick (main.lua): light follows the item in hand (staff = school palette, sigil = spell palette)
function StaffFX.tick()
  local player = M.player
  if not valid(player) then return end
  local pname = obj_name(player)
  if S.playerName == nil then
    S.playerName = pname
  elseif S.playerName ~= pname then
    StaffFX.turn_off(player, 'player changed ' .. tostring(S.playerName) .. ' -> ' .. tostring(pname))
    S.playerName = pname
  end
  local row, src, equipped, actor = Host.read_held(player)
  local staff = (equipped and row) and WI.Registry.STAFF_BY_ROW[row] or nil
  local sigilSpell = (equipped and row) and WI.Registry.SIGILS and WI.Registry.SIGILS[row] or nil
  local weaponCfg = (equipped and row) and WI.Registry.WEAPON_LIGHTS and WI.Registry.WEAPON_LIGHTS[row] or nil
  if staff == nil and sigilSpell == nil and weaponCfg == nil then
    if S.key ~= nil or S.lightOn then
      StaffFX.turn_off(player, 'no staff or sigil equipped (held=' .. tostring(row) .. ' equipped=' .. tostring(equipped) .. ')')
    end
    return
  end
  local castMode = sigilSpell ~= nil
  local cfg, lookKey, label
  if castMode then
    cfg = SPELL_LIGHTS[sigilSpell] or DEFAULT_LIGHT
    lookKey = 'cast:' .. tostring(sigilSpell)
    label = row
  elseif staff ~= nil then
    cfg = SCHOOL_LIGHTS[staff.school] or DEFAULT_LIGHT
    lookKey = 'staff:' .. tostring(staff.school)
    label = staff.name
  else
    cfg = weaponCfg
    lookKey = 'weapon:' .. tostring(row)
    label = tostring(row)
  end
  local key = row .. '|' .. lookKey
  if key ~= S.key then
    S.key = key
    local okL = light_on(player, cfg)
    log(string.format('stafffx: on %s (%s) mode=%s look=%s light r=%.2f g=%.2f b=%.2f intensity=%.1f radius=%.0f ok=%s',
      tostring(label), tostring(row), castMode and 'CAST' or 'STAFF', tostring(lookKey),
      cfg.r, cfg.g, cfg.b, cfg.intensity, cfg.radius, tostring(okL)))
  elseif S.lightOn then
    -- keep the light visible while the item is in hand in case the game's own BP toggles GuidingLight
    local light = get_light(player)
    if light then
      pcall(function() light:SetVisibility(true, false) end)
    else
      S.lightOn = false
    end
  end
end

return StaffFX
