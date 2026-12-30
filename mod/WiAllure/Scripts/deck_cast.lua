-- ===========================================================================
-- MODULE: DeckCast (v1.87/v1.88) — right-click a card in the Spell Deck to cast that spell straight from the deck.
--   User design 2026-12-30: "spells that dont aim only. you prbly arent going to fight with a deck in your
--   face. the deck could stay open so you could mend and feast. return home may close it for you. the left
--   click already does something it places it in your hotbar" + "we can add tentacle to the list" +
--   "imo pure combat spells should be on the hotbar".
--     * Eligible spells = Registry.DECK_CAST (utility only): feast, veil, mend, return_home, flight, tentacle.
--       Pure combat spells (Fireball, Storm Bolt, Frost Bolt, Sanguine Lance, Charm, Raise) stay hotbar-only:
--       right-click on their card only logs + shows a hint.
--     * Cast goes through WI.Projectiles.cast(spellId) - the same module cast path as a normal arm/cast, so
--       cooldown / costs / hints / logs are unchanged. No sigil item is needed: the deck stays open, nothing
--       is deployed to the hotbar. Return Home's teleport dismisses the deck by itself (no special code).
--     * Left-click / drag on a card = deploy to hotbar (cards.lua, unchanged).
--     * v1.88: three detection routes, all debounced by try_cast (0.35 s): (1) RegisterKeyBind(
--       Key.RIGHT_MOUSE_BUTTON) in main.lua -> Cards.on_right_mouse (only while the deck is open) [WORKS -
--       live v1.88 log: every right-click cast came in via 'keybind']; (2) the WB_CardHand:OnMouseButtonDown
--       hook (diagnostic: LocalUnrealParam args; EffectingButton not readable yet); (3) 60 Hz poll
--       pc:IsInputKeyDown(FKey{KeyName=FName('RightMouseButton')}).
--     * v1.89: hovered card resolved by NAME via Cards.hoverSpell/hoverName (set from the WB_Card:On Focused
--       hook's Context -> Card Data.Name, cleared on On Unfocused / deck close). Live v1.88: dragging a card
--       to the right end REORDERED the hand (Select Card index=5 showed Mend after Storm Bolt moved) and the
--       index fallback then cast the wrong spell.
--   Config: Registry.DECK_CAST (spell id list). Logs tagged `deck: ...`. Tests: test_v187_deck_cast.js.
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx = Host.valid, Host.unwrap, Host.idx
local DeckCast = {}

local DEBOUNCE_SEC = 0.35
local lastAt = nil

local function eligible(id)
  local Reg = WI.Registry or {}
  for _, e in ipairs(Reg.DECK_CAST or {}) do
    if e == id then return true end
  end
  return false
end

DeckCast.eligible = eligible

local function short(v, n)
  local s = tostring(v)
  n = n or 70
  if #s > n then s = s:sub(1, n) .. '..' end
  return s
end

-- FKey struct (KeyName FName) or FName/string -> key name ("RightMouseButton" ...), nil when unreadable
local function fkey_name(fk)
  if fk == nil then return nil end
  if type(fk) == 'string' then if fk:match('^[%w_]+$') then return fk end return nil end
  local kn = idx(fk, 'KeyName')
  if kn == nil then
    local okU, u = pcall(unwrap, fk)
    if okU and u ~= nil and u ~= fk then kn = idx(u, 'KeyName') end
  end
  if kn == nil then return nil end
  if type(kn) == 'string' then return kn end
  local s = nil
  pcall(function()
    if kn.ToString ~= nil then s = kn:ToString() else s = tostring(kn) end
  end)
  if type(s) ~= 'string' or s == '' or s:match('^FName') then
    pcall(function() s = tostring(kn) end)
  end
  -- v1.89: only accept real key names (RightMouseButton ...). Live v1.88: indexing the Context arg returned a
  -- 'TrivialObject: 0x...' pseudo-value that used to slip through here.
  if type(s) == 'string' and s:match('^[%w_]+$') and s ~= 'nil' then return s end
  return nil
end

-- the struct behind a hook parameter (RemoteUnrealParam / LocalUnrealParam / plain value)
local function param_value(c)
  if c == nil then return nil end
  local tc = type(c)
  if tc == 'userdata' or (tc == 'table' and type(c.get) == 'function') then
    local ok, got = pcall(function() return c:get() end)
    if ok and got ~= nil then return got end
  end
  return c
end

local function effecting_button_of(o)
  if o == nil then return nil end
  local eb = idx(o, 'EffectingButton')
  if eb ~= nil then return eb end
  local okM, m = pcall(function() return o:GetEffectingButton() end)
  if okM and m ~= nil then return m end
  return nil
end

-- FPointerEvent struct (or any arg table) -> button name ("RightMouseButton" / "LeftMouseButton" ...), arg index
-- Reads EffectingButton (FKey) -> KeyName, or calls :GetEffectingButton() when the field is not exposed.
function DeckCast.mouse_button(cands)
  if type(cands) ~= 'table' then return nil, nil end
  for i = 1, 8 do
    local c = cands[i]
    if c ~= nil then
      local g = param_value(c)
      local eb = effecting_button_of(g)
      if eb == nil and g ~= c then eb = effecting_button_of(c) end
      if eb ~= nil then
        local s = fkey_name(eb)
        if s ~= nil then return s, i end
        return nil, i
      end
    end
  end
  return nil, nil
end

-- diagnostic dump of one hook argument (first few OnMouseButtonDown fires only; helps if the struct reads fail)
function DeckCast.arg_info(c)
  if c == nil then return 'nil' end
  local t = type(c)
  local parts = { t }
  if t ~= 'userdata' then parts[#parts + 1] = 'val=' .. short(c, 60) end
  if t == 'userdata' then
    local okT, ut = pcall(function() return c:type() end)
    parts[#parts + 1] = 'utype=' .. tostring(okT and ut or 'ERR')
  end
  local g = param_value(c)
  if g ~= c then parts[#parts + 1] = 'get=' .. type(g) .. ':' .. short(g, 50) end
  for _, tg in ipairs({ { 'c', c }, { 'g', g } }) do
    local tag, o = tg[1], tg[2]
    if o ~= nil and not (tag == 'g' and o == c) then
      local okE, eb = pcall(function() return o.EffectingButton end)
      if okE and eb ~= nil then
        local okK, kn = pcall(function() return eb.KeyName end)
        local kns = nil
        if okK and kn ~= nil then pcall(function() kns = kn:ToString() end) end
        parts[#parts + 1] = tag .. '.EffectingButton.KeyName=' .. tostring(kns or kn)
      end
      local okM, m = pcall(function() return o:GetEffectingButton() end)
      if okM and m ~= nil then parts[#parts + 1] = tag .. ':GetEffectingButton=' .. short(m, 50) end
      local okK2, kn2 = pcall(function() return o.KeyName end)
      if okK2 and kn2 ~= nil then parts[#parts + 1] = tag .. '.KeyName=' .. short(kn2, 50) end
    end
  end
  return table.concat(parts, ' ')
end

-- sp = Registry.SPELLS entry of the card under the cursor (cards.owned_sigil_cards()[idx + 1]); nil = no card
function DeckCast.try_cast(sp, source, idxCard)
  local player = M.player
  if not (valid and valid(player)) then return false, 'no player' end
  local now = os.clock()
  if lastAt ~= nil and (now - lastAt) < DEBOUNCE_SEC then return false, 'debounce' end
  lastAt = now
  if sp == nil then
    log(string.format('deck: right-click - no card under the cursor (idx=%s, %s)', tostring(idxCard), tostring(source)))
    return false, 'no card'
  end
  local id = tostring(sp.id or '')
  local name = tostring(sp.name or id)
  if not eligible(id) then
    log(string.format('deck: right-click %s (%s) - combat spell, hotbar only (idx=%s, %s)',
      name, id, tostring(idxCard), tostring(source)))
    pcall(function() Host.hint(player, name .. ': combat spell - drag it to the hotbar', 2.0) end)
    return false, 'combat'
  end
  log(string.format('deck: right-click cast %s (%s) from the deck (idx=%s, %s)',
    name, id, tostring(idxCard), tostring(source)))
  local Proj = WI.Projectiles
  if Proj == nil or Proj.cast == nil then log('deck: right-click cast FAILED - Projectiles.cast missing'); return false, 'error' end
  local ok, err = pcall(Proj.cast, id)
  if not ok then
    log('deck: right-click cast FAILED ' .. tostring(err))
    return false, 'error'
  end
  return true, id
end

function DeckCast.reset_debounce()
  lastAt = nil
end

return DeckCast
