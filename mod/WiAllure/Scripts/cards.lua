-- release v0.38 (ported from the lab cards.lua): Spell Deck cards + drag-to-hotbar sigil deploy.
-- Release differences: NO grimoire/book, NO Sigil Codex ledger - every spell in SPELL_ORDER is known from the
-- start, so the deck simply shows all spells whose sigil is not currently deployed on the hotbar.
-- ===========================================================================
-- MODULE: Cards (v1.98) â€” spell cards inside the game's own card-hand UI (CardHandTemplate)
--   The game's card deck item (Collectible_Deck -> BP_Ability_DisplayCard.Use) asks the player
--   BP_Character_Player:GetCurrentCards(Cards out) for the S_Example_CardData array and builds a WB_Example_Card
--   widget per element inside WB_CardHand. We post-hook GetCurrentCards (same pattern as GetChapters in book.lua)
--   and overwrite the card structs in place with SPELL cards of the currently equipped staff's school:
--     Name = spell name | Number = cost amount | Description = blurb + numbers | Color = school colour
--     Rarity = school display name | Image = existing card-art texture (nearest candidate)
--   First pass: only overrides existing elements (1 .. len of the game's returned array).
-- ===========================================================================
local WI = WI
local M = WI.M
local Host = WI.Host
local log = WI.log
local valid, unwrap, idx, obj_name = Host.valid, Host.unwrap, Host.idx, Host.obj_name
local Cards = {}

local HOOK = '/Game/EasySurvivalRPG/Blueprints/Characters/Base/BP_Character_Player.BP_Character_Player_C:GetCurrentCards'
-- S_Example_CardData field keys (CardHandTemplate\Data\S_Example_CardData)
local F = {
  name = 'Name_10_90F34D9D4756E3FAA4AF16A876D8164D',
  number = 'Number_12_E387C23E40A2A046D8E172BBC1B7C0A0',
  desc = 'Description_13_91A5E5414C084655F9798BA9AE719991',
  color = 'Color_14_B0D271AA4A2F9D4C97D1C4ABB38788AC',
  image = 'Image_17_A93F4D6246E690D5402BB9AE56821681',
  rarity = 'Rarity_20_9F3E821A49ADC5F418B8C0B7BBADF5B9',
}
-- school colours (SlateColor.SpecifiedColor) + card-art textures (existing /Game textures only)
local SCHOOL_COLOR = {
  pyromancer = { R = 0.95, G = 0.35, B = 0.10, A = 1.0 },
  sanguine   = { R = 0.65, G = 0.08, B = 0.12, A = 1.0 },
  allure     = { R = 0.25, G = 0.55, B = 0.85, A = 1.0 },
  tempest    = { R = 0.45, G = 0.35, B = 0.85, A = 1.0 },
  hedge      = { R = 0.30, G = 0.60, B = 0.30, A = 1.0 },
  trinity    = { R = 0.85, G = 0.70, B = 0.25, A = 1.0 },
}
-- v1.100: MAGIC card art (existing icons/thumbnails - no lewd card art on our spell cards).
-- per-spell first (SPELL_ART), then school fallback (CARD_ART).
-- v1.105: RUNE = CARD ART â€” these same textures are the sigil item icons (Icon_11_ on the Sigil* rows in
-- wi_patch.json, "for now lets just match rune to card"); keep SPELL_ART and the patch icons in sync.
local SPELL_ART = {
  fireball       = '/Game/CustomAssets/Icons2/effects/thermometer-hot-red',
  storm_bolt     = '/Game/CustomAssets/Icons2/embrassed-energy',
  frost_snare    = '/Game/CustomAssets/Icons2/effects/thermometer-cold-blue',
  sanguine_lance = '/Game/CustomAssets/Icons2/effects/bleeding-wound__1_',
  tentacle       = '/Game/CustomAssets/Icons2/tentacle-heart',
  reanimate      = '/Game/CustomAssets/Icons2/daemon-skull',
  charm          = '/Game/CustomAssets/Icons2/charm',
  flight         = '/Game/CustomAssets/Icons2/meditation',
  return_home    = '/Game/CustomAssets/Icons2/magic-portal', -- v0.86: Return Home (same icon as SigilReturnHome in the patch)
  feast          = '/Game/CustomAssets/Icons2/chicken-leg', -- v1.62: Feast (same icon as SigilFeast in the patch)
  mend           = '/Game/CustomAssets/Icons2/effects/hand-bandage__1_', -- v1.63: Mend item repair (same icon as SigilMend in the patch)
  veil           = '/Game/CustomAssets/Icons2/bat', -- v1.63: Veil invisibility (same icon as SigilVeil in the patch)
  harvest        = '/Game/CustomAssets/Icons2/oak-leaf__1_', -- v1.64: Harvest placeholder icon (same icon as SigilHarvest in the patch)
  effigy         = '/Game/CustomAssets/Icons2/effects/smitten__1_', -- v1.115/v1.119: Effigy: Young Isabelle (icon lives under Icons2/effects/; same as SigilEffigy in the patch)
  effigy_goddess = '/Game/CustomAssets/Icons2/GodessIcon', -- v1.117: Effigy: Goddess (same icon as SigilEffigyGoddess in the patch)
}
local CARD_ART = {
  pyromancer = '/Game/Thumbnails/Thumb_Fire',
  sanguine   = '/Game/CustomAssets/Icons2/effects/bleeding-wound__1_',
  allure     = '/Game/CustomAssets/Icons2/effects/thermometer-cold-blue',
  tempest    = '/Game/CustomAssets/Icons2/steam-icon-19',
  hedge      = '/Game/Thumbnails/Thumb_Open_Book_C_01',
  trinity    = '/Game/CustomAssets/Icons2/magic-portal',
}
local texCache = {}
local function load_texture(assetPath)
  if assetPath == nil then return nil end
  local name = assetPath:match('([^/]+)$')
  local full = assetPath .. '.' .. tostring(name)
  local cached = texCache[assetPath]
  if cached ~= nil and valid(cached) then return cached end
  local tex = nil
  local ok1, f = pcall(StaticFindObject, full)
  if ok1 and f ~= nil and valid(f) then tex = f end
  if tex == nil then
    local ok2, r = pcall(LoadAsset, full)
    if ok2 and r ~= nil and valid(r) then tex = r end
  end
  if tex ~= nil then
    texCache[assetPath] = tex
  else
    Cards.texMissLogged = Cards.texMissLogged or {}
    if not Cards.texMissLogged[assetPath] then
      Cards.texMissLogged[assetPath] = true
      log('cards: art texture not found: ' .. tostring(full))
    end
  end
  return tex
end

local function fmt_num(v)
  local n = tonumber(v)
  if n == nil then return tostring(v) end
  if math.abs(n - math.floor(n + 0.5)) < 0.001 then return tostring(math.floor(n + 0.5)) end
  return string.format('%.1f', n)
end

-- short card text: blurb on line 1, numbers on the following lines
local function card_desc(sp)
  local lines = {}
  if sp.blurb then lines[#lines + 1] = tostring(sp.blurb) end
  if sp.scatter then
    lines[#lines + 1] = string.format('%d bolts, %s damage each.', sp.scatter.count or 5, fmt_num(sp.scatter.baseDamage or sp.baseDamage or 0))
  elseif sp.shower then
    lines[#lines + 1] = string.format('%d + %d meteors called down on the aim point.',
      sp.shower.count or 9, (sp.shower.finale and sp.shower.finale.count or 0))
  elseif sp.baseDamage then
    lines[#lines + 1] = 'Direct hit: ' .. fmt_num(sp.baseDamage) .. ' damage.'
  end
  if sp.burn then
    lines[#lines + 1] = string.format('Burn: %s /s for %ss (max %d stacks).', fmt_num(sp.burn.damage), fmt_num(sp.burn.durationSec), sp.burn.maxStacks or 1)
  end
  if sp.bleed then
    lines[#lines + 1] = string.format('Bleed: %s /s for %ss (max %d stacks), lifesteal %d%%.',
      fmt_num(sp.bleed.damage), fmt_num(sp.bleed.durationSec), sp.bleed.maxStacks or 1, math.floor((sp.bleed.healFrac or 0) * 100 + 0.5))
  end
  if sp.frost then
    lines[#lines + 1] = string.format('Frost: slows to %d%% for %ss.', math.floor((sp.frost.slowFactor or 0) * 100 + 0.5), fmt_num(sp.frost.durationSec))
  end
  if sp.shock then
    lines[#lines + 1] = string.format('Shock: stagger %ss%s.', fmt_num(sp.shock.durationSec), sp.shock.detonateBurn and ', detonates Burn' or '')
  end
  if sp.kind == 'raise' then
    lines[#lines + 1] = string.format('Raises the fallen as a temporary servant for %ss.', fmt_num((sp.raise or {}).durationSec or 0))
  end
  if sp.kind == 'feast' then
    local f = sp.feast or {}
    lines[#lines + 1] = string.format('Burst heal: %s HP x your Level. Feast once per buff window: Demon burger + Deathbread buffs (%d min), fills hunger, clears tiredness.',
      fmt_num(f.healPerLevel or 0), math.floor((tonumber(f.buffDurationSec) or 2100) / 60 + 0.5))
  end
  if sp.kind == 'mend' then
    local m = sp.mend or {}
    lines[#lines + 1] = string.format('Sit and hammer: after %s hammer strikes restores %s%% of max durability to every damaged item you carry (pack, hotbar, equipped). Standing up or walking cancels.',
      fmt_num(m.channelTicks or 1), fmt_num(m.repairPercent or 0))
  end
  if sp.kind == 'veil' then
    local v = sp.veil or {}
    lines[#lines + 1] = string.format('Out of combat only: hide from sight for up to %ss and pacify enemies within %sm. Breaks when you are hit, attack or cast another spell (Return Home is fine) or open a locked chest. Unlocked chests are safe to loot. Cast again to drop it.',
      fmt_num(v.durationSec or 0), fmt_num((v.radius or 2500) / 100))
  end
  if sp.kind == 'harvest' then
    local h = sp.harvest or {}
    lines[#lines + 1] = string.format('Breaks the tree or rock you aim at and the nearest same-kind node (%s targets max). Costs %s stamina.',
      fmt_num(h.maxTargets or 1), fmt_num(h.energyCost or 0))
  end
  local cost = sp.cost or {}
  if cost.resource then lines[#lines + 1] = 'Cost: ' .. tostring(cost.amount or '?') .. ' ' .. tostring(cost.resource) end
  return table.concat(lines, '\n')
end

-- v1.138: LEARNED-SIGIL LEDGER ON THE "SIGIL CODEX" ITEM (Charges int = bitmask).
--   History: v1.130-1.133 stored the ledger in a synthetic journal note -> the game CRASHED (null-deref) when the
--   journal was opened / the game saved -> retracted (v1.134). v1.136/1.137 proved instead: an item's Charges
--   field (STR_ItemData Charges_71_A809... int, saved in STR_SaveData_Item.Charges) keeps any value we give it
--   as long as the row's MaxCharges > 0 (SigilCodex has MaxCharges=31), survives take+re-give updates and
--   survives save/reload. So the "Sigil Codex" item (book icon, lives in the backpack) is the spellbook:
--     bit i (SPELL_ORDER index, 0-based) set in Codex.Charges = spell learned (inscribed in the grimoire).
--   Loop: book inscribe -> sets the bit in the codex (no sigil item given); Spell Deck hand shows a card per
--   learned sigil not deployed; dragging a card onto a hotbar slot CONJURES the sigil item into that slot; a
--   sigil item that leaves the hotbar (lands in the backpack) is deleted by the tick -> its card returns.
--   (Journal helpers LEDGER_NOTE_ID / SNOTE / ledger_mgr / find_ledger_note stay: journal_cleanup still removes
--   any leftover "WiMagic.SigilLedger" note from saves of the crashed test builds.)
local LEDGER_NOTE_ID = 'WiMagic.SigilLedger'
local SNOTE = {
  noteId = 'NoteID_24_896351474EC3E4689C09069EB14687FB',
  noteType = 'NoteType_22_CDA6733644AD1B867264F0987FE9BD1B',
  name = 'Name_6_F18685A540FC465C47AD03A02D634457',
  text = 'Text_8_3D1E30674B832E2506FE44AFC61ADE5A',
}
local function note_field_str(el, key)
  local s = nil
  pcall(function()
    local v = unwrap(idx(el, key))
    if v ~= nil then s = v:ToString() end
  end)
  return s
end
local function ledger_mgr(player)
  player = player or M.player
  if not valid(player) then return nil, nil end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
  if not valid(pc) then return nil, nil end
  local mgr = unwrap(idx(pc, 'ManagerComponent'))
  if valid(mgr) then return mgr, pc end
  return nil, pc
end
local function find_ledger_note(mgr)
  if not valid(mgr) then return nil, 0 end
  local notes = idx(mgr, 'JournalNotes')
  local n = 0
  pcall(function() n = #notes end)
  for i = 1, n do
    local el = nil
    pcall(function() el = notes[i] end)
    if el ~= nil and note_field_str(el, SNOTE.noteId) == LEDGER_NOTE_ID then return el, n end
  end
  return nil, n
end

-- --- codex ledger -----------------------------------------------------------
local CODEX_ROW = 'SigilCodex'
local CHARGE_KEY = 'Charges_71_A809A459457F6D92E0E74AB2D742ADB8'
-- v1.140: SigilCodex MaxCharges raised 31 -> 65535 (16 bits: bit5=32 meteor, bit6=64 reanimate were above 31!).
-- A codex whose Charges >= this value is a freshly generated/crafted default = blank (no bits).
local CODEX_MAXCHARGES = 65535
local function item_num(raw, key)
  local v = nil
  pcall(function() v = tonumber(idx(raw, key)) end)
  return v
end
local function codex_entry(player)
  local Inv = WI.Inventory
  player = player or M.player
  if not (Inv and Inv.list and valid(player)) then return nil end
  local _, list = Inv.list(player)
  for i, e in ipairs(list) do
    if e.row == CODEX_ROW then return e, i end
  end
  return nil
end
local function spell_bit_index(spellId)
  for i, id in ipairs((WI.Registry and WI.Registry.SPELL_ORDER) or {}) do
    if id == spellId then return i - 1 end
  end
  return nil
end
local function mask_has(mask, spellId)
  local b = spell_bit_index(spellId)
  if b == nil then return false end
  return (math.floor((tonumber(mask) or 0) / (2 ^ b)) % 2) == 1
end
-- current learned bitmask (0 if no codex yet)
local function ledger_mask(player)
  local e = codex_entry(player)
  if e == nil then return 0 end
  local v = math.floor(tonumber(item_num(e.raw, CHARGE_KEY)) or 0)
  if v < 0 or v >= CODEX_MAXCHARGES then v = 0 end
  return v
end
-- write the bitmask: create the codex with charges or take + re-give it with the new charges (verified path)
local function ledger_write(player, mask)
  local Inv = WI.Inventory
  if not (Inv and valid(player)) then return false, nil end
  mask = math.floor(tonumber(mask) or 0)
  local e = codex_entry(player)
  if e == nil then
    local okG, noteG = Inv.give({ { row = CODEX_ROW, amount = 1, charges = mask } }, player)
    local e2 = codex_entry(player)
    local rb = e2 and item_num(e2.raw, CHARGE_KEY) or nil
    log(string.format('codex: create charges=%d give=%s (%s) readback=%s', mask, tostring(okG), tostring(noteG), tostring(rb)))
    return (tonumber(rb) == mask), rb
  end
  local before = item_num(e.raw, CHARGE_KEY)
  local okT, noteT = Inv.take({ { row = CODEX_ROW, amount = 1 } }, player)
  local okG, noteG = Inv.give({ { row = CODEX_ROW, amount = 1, charges = mask } }, player)
  local e2 = codex_entry(player)
  local rb = e2 and item_num(e2.raw, CHARGE_KEY) or nil
  local okW = (tonumber(rb) == mask)
  log(string.format('codex: write charges %s -> %d (take=%s give=%s) readback=%s ok=%s', tostring(before), mask,
    tostring(okT), tostring(okG), tostring(rb), tostring(okW)))
  return okW, rb
end
function Cards.is_learned(spellId, player)
  return mask_has(ledger_mask(player or M.player), spellId)
end
function Cards.learn(spellId, player)
  player = player or M.player
  local b = spell_bit_index(spellId)
  if b == nil then return false, 'no ledger bit for ' .. tostring(spellId) end
  local mask = ledger_mask(player)
  if mask_has(mask, spellId) then return true, 'already learned' end
  local newMask = mask + math.floor(2 ^ b)
  local ok, rb = ledger_write(player, newMask)
  return ok, ok and 'ok' or ('codex write failed (readback=' .. tostring(rb) .. ')')
end
-- v1.140: the Spell Deck page (book XV) hands out the Sigil Codex (the ledger item) when the player has none —
-- the codex is a companion of the deck, not an unexplained auto-item. ensure_codex still creates a blank one as
-- a safety net if the codex goes missing entirely.
function Cards.give_codex(player)
  player = player or M.player
  if not valid(player) then return false, 'no player' end
  local Inv = WI.Inventory
  local e = codex_entry(player)
  if e ~= nil then return true, 'have one' end
  local okG, noteG = Inv.give({ { row = CODEX_ROW, amount = 1, charges = 0 } }, player)
  local e2 = codex_entry(player)
  log(string.format('codex: given by the Spell Deck page give=%s (%s) readback=%s', tostring(okG), tostring(noteG),
    tostring(e2 and item_num(e2.raw, CHARGE_KEY) or 'nil')))
  return e2 ~= nil, 'given'
end
-- v1.139: a codex was created at player-found before the saved inventory finished loading, leaving a dupe
-- (v1.138 log: `codex: create charges=0 â€¦ ensure codex=false` 29 ms after player found, then the saved codex
-- with 9 charges appeared) -> merge duplicate codex items: OR their bits, delete the extras, write the merged mask.
local function codex_entries(player)
  local Inv = WI.Inventory
  local out = {}
  if not (Inv and Inv.list and valid(player)) then return out end
  local _, list = Inv.list(player)
  for i, e in ipairs(list) do
    if e.row == CODEX_ROW then
      out[#out + 1] = { i = i, charges = math.floor(tonumber(item_num(e.raw, CHARGE_KEY)) or 0) }
    end
  end
  return out
end
local function mask_or(a, b)
  local r = 0
  for bit = 0, 30 do
    local v = 2 ^ bit
    if (math.floor(a / v) % 2 == 1) or (math.floor(b / v) % 2 == 1) then r = r + v end
  end
  return r
end
-- v1.140: merge duplicates AND blank a default-charged (>= MaxCharges) fresh codex: OR the real bits, delete
-- the extras, keep one codex with the merged mask. (A freshly crafted / granted codex must not mean "all spells".)
local function normalize_codex(player)
  local es = codex_entries(player)
  if #es == 0 then return false end
  local anyDefault = false
  for _, e in ipairs(es) do
    if e.charges >= CODEX_MAXCHARGES then anyDefault = true end
  end
  if #es == 1 and not anyDefault then return false end
  local merged = 0
  for _, e in ipairs(es) do
    if e.charges > 0 and e.charges < CODEX_MAXCHARGES then merged = mask_or(merged, e.charges) end
  end
  local Inv = WI.Inventory
  local took = 0
  for _ = 2, #es do
    local okT = pcall(Inv.take, { { row = CODEX_ROW, amount = 1 } }, player)
    if okT then took = took + 1 end
  end
  local okW, rb = ledger_write(player, merged)
  log(string.format('codex: merge %d codex items (default=%s) -> merged=%d took=%d write=%s readback=%s', #es,
    tostring(anyDefault), merged, took, tostring(okW), tostring(rb)))
  return true
end
-- release v0.38: sigil items found in the backpack (= they left the hotbar) are deleted -> their card returns
local function cleanup_backpack(player, reason)
  player = player or M.player
  local Inv, Reg = WI.Inventory, WI.Registry
  if not (Inv and Inv.list and valid(player)) then return 0 end
  local _, list = Inv.list(player)
  local removed = 0
  for _, e in ipairs(list) do
    if type(e.row) == 'string' and Reg.SIGILS and Reg.SIGILS[e.row] ~= nil and (tonumber(e.amount) or 0) > 0 then
      local okT, noteT = pcall(Inv.take, { { row = e.row, amount = e.amount } }, player)
      log(string.format('deck: returned %s x%d from backpack to the deck (%s) take=%s %s', e.row, tonumber(e.amount) or 0,
        tostring(reason), tostring(okT), tostring(noteT)))
      removed = removed + 1
    end
  end
  return removed
end
-- v1.78 (user 2026-12-30: "sigils need to be removed when dropped on the ground"): a dropped item is a
-- BP_Item_C world actor (ItemHandle.RowName = the row). If it is a sigil row (Registry.SIGILS), destroy the
-- actor - the card already returns to the deck when the sigil leaves the inventory, so the ground item would
-- be a duplicate.
local function cleanup_dropped_sigils(reason)
  local Reg = WI.Registry
  if not (Reg and Reg.SIGILS) then return 0 end
  local okA, arr = pcall(FindAllOf, 'BP_Item_C')
  if not (okA and type(arr) == 'table') then return 0 end
  local function name_str(v)
    if v == nil then return nil end
    local u = unwrap(v)
    if type(u) == 'string' then return u end
    local ok, t = pcall(function() return u:ToString() end)
    if ok and type(t) == 'string' and t ~= '' then return t end
    return nil
  end
  local destroyed = 0
  for _, raw in ipairs(arr) do
    local a = unwrap(raw)
    if valid(a) then
      local row = nil
      pcall(function()
        local h = unwrap(idx(a, 'ItemHandle'))
        row = name_str(idx(h, 'RowName'))
      end)
      if row == nil then
        pcall(function()
          local d = unwrap(idx(a, 'ItemData'))
          local h = unwrap(idx(d, 'ItemHandle_60_EFC3446F4BEB3A00026CE2A9EAC341F7'))
          row = name_str(idx(h, 'RowName'))
        end)
      end
      if row ~= nil and Reg.SIGILS[row] ~= nil then
        local how = 'DestroyItem'
        local ok = pcall(function() a:DestroyItem() end)
        if not ok then
          how = 'DestroySelf'
          ok = pcall(function() a:DestroySelf() end)
        end
        if not ok then
          how = 'K2_DestroyActor'
          ok = pcall(function() a:K2_DestroyActor() end)
        end
        if ok then destroyed = destroyed + 1 end
        log(string.format('deck: removed dropped sigil %s from the ground (%s ok=%s, %s)', tostring(row), tostring(how), tostring(ok), tostring(reason)))
      end
    end
  end
  return destroyed
end

-- once per session after the player exists: migrate carried sigil items into the ledger (+ create the codex)
local function ensure_codex(player)
  if Cards.codexReady or not valid(player) then return end
  local Inv, Reg = WI.Inventory, WI.Registry
  if not (Inv and Inv.list) then return end
  local n0 = tonumber((Inv.list(player))) or 0
  if n0 == 0 then return end -- inventory container not loaded yet -> retry next tick
  -- v1.139: the saved inventory fills in a moment AFTER player-found (v1.138: still empty 29 ms later, codex
  -- seen a few seconds on) -> wait ~4 s after the first player tick before deciding the codex is missing.
  if Cards.firstPlayerTick == nil then Cards.firstPlayerTick = Cards.tickN end
  if (Cards.tickN - Cards.firstPlayerTick) < 40 then return end
  normalize_codex(player)
  Cards.codexReady = true
  local mask = ledger_mask(player)
  local newMask = mask
  local carried = {}
  for row, sid in pairs(Reg.SIGILS or {}) do
    local okc, c = pcall(Inv.carried, player, row)
    if okc and (tonumber(c) or 0) > 0 then
      carried[#carried + 1] = row
      local b = spell_bit_index(sid)
      if b ~= nil and not mask_has(newMask, sid) then newMask = newMask + math.floor(2 ^ b) end
    end
  end
  local has = codex_entry(player) ~= nil
  if (not has) or newMask ~= mask then ledger_write(player, newMask) end
  log(string.format('ledger: ensure codex=%s mask %d -> %d carriedSigils=[%s]', tostring(has), mask, newMask,
    table.concat(carried, ',')))
  cleanup_backpack(player, 'migrate')
end
-- release v0.38: ALL spells known from the start (no codex) - every spell in SPELL_ORDER with a sigil row that is
-- not currently DEPLOYED (carried minus backpack count > 0) shows a card in the Spell Deck.
local function owned_sigil_cards()
  local out, owned = {}, {}
  local Reg = WI.Registry
  local Inv = WI.Inventory
  local player = M.player
  for _, id in ipairs(Reg.SPELL_ORDER or {}) do
    local sp = Reg.SPELLS[id]
    local sigRow = Reg.sigil_for_spell and Reg.sigil_for_spell(id) or nil
    if sp and sigRow ~= nil and Inv and valid(player) then
      local okc, carried = pcall(Inv.carried, player, sigRow)
      local oki, inPack = pcall(Inv.count, player, sigRow)
      local deployed = ((tonumber(carried) or 0) - (tonumber(inPack) or 0)) > 0
      if not deployed then
        out[#out + 1] = sp
        owned[#owned + 1] = sigRow
      end
    end
  end
  return out, table.concat(owned, ',')
end

local function apply_card(el, sp, i)
  pcall(function() el[F.name] = FText(tostring(sp.name or sp.id)) end)
  pcall(function() el[F.number] = tonumber((sp.cost or {}).amount) or i end)
  pcall(function() el[F.desc] = FText(card_desc(sp)) end)
  local col = SCHOOL_COLOR[sp.school]
  if col then
    pcall(function() el[F.color] = { SpecifiedColor = { R = col.R, G = col.G, B = col.B, A = col.A }, ColorUseRule = 0 } end)
  end
  pcall(function() el[F.rarity] = FText(tostring(WI.Registry.school_name(sp.school))) end)
  local tex = load_texture(SPELL_ART[sp.id])
  if tex == nil then tex = load_texture(CARD_ART[sp.school]) end
  if tex then pcall(function() el[F.image] = tex end) end
end

-- v1.99: ONLY our own Spell Deck item (row SpellDeck, a separate copy of the card deck) shows the spell cards.
-- Any other item (the player's own Collectible_Deck card collection) leaves the game's returned card array
-- completely untouched - nothing of the player's cardbook is overwritten.
local SPELL_DECK_ROW = 'SpellDeck'

local function arr_len(arr)
  local okL, len = pcall(function() return #arr end)
  if okL and type(len) == 'number' then return len end
  local okN, ln = pcall(function() return arr:GetArrayNum() end)
  if okN and type(ln) == 'number' then return ln end
  return 0
end

-- v1.119: grow the out array when the player has fewer real cards than owned sigils. Log evidence (v1.118):
-- `arr:Add(...)` raises "TArray index out of range" on this TArray wrapper (no :Add), so the form that works is
-- the INDEX ASSIGNMENT arr[cur+1] = arr[cur] (that is what grew 2 -> 3 in the v1.99 test; the v1.100 rewrite had
-- dropped it and the deck was capped at the real card count -> Meteor Shower card missing).
local function try_grow(arr, target, player)
  local cur = arr_len(arr)
  local errs = {}
  while cur < target do
    local ok, err = false, nil
    if cur >= 1 then
      ok, err = pcall(function() arr[cur + 1] = arr[cur] end) -- copy the last element into the next slot
      if not ok then errs[#errs + 1] = 'arr[cur+1]=arr[cur]=' .. tostring(err) end
      if not ok then
        local ok2, err2 = pcall(function() arr[cur + 1] = arr[1] end)
        if ok2 then ok = true else errs[#errs + 1] = 'arr[cur+1]=arr[1]=' .. tostring(err2) end
      end
      if not ok then
        local ok3, err3 = pcall(function() arr:Add(arr[cur]) end) -- (kept as a fallback; errored in v1.118)
        if ok3 then ok = true else errs[#errs + 1] = 'Add(copy)=' .. tostring(err3) end
      end
    else
      -- completely empty array - no element to copy: borrow one from the player's PotentialDeckOfCards (the pool)
      local src = nil
      if player ~= nil then
        local pot = unwrap(idx(player, 'PotentialDeckOfCards'))
        if pot ~= nil then pcall(function() src = pot[1] end) end
      end
      if src ~= nil then
        ok, err = pcall(function() arr[1] = src end)
        if ok then log('cards: seeded empty out array from PotentialDeckOfCards[1]') else errs[#errs + 1] = 'arr[1]=src=' .. tostring(err) end
      end
      if not ok then ok, err = pcall(function() arr[1] = {} end); if not ok then errs[#errs + 1] = 'arr[1]={}=' .. tostring(err) end end
    end
    local now = arr_len(arr)
    if now <= cur then
      if #errs == 0 then errs[#errs + 1] = string.format('call returned ok but len %d -> %d', cur, now) end
      break
    end
    cur = now
  end
  return cur, table.concat(errs, ' ; ')
end

-- v1.119: when the Spell Deck has no owned sigils, fill its slots with this placeholder instead of leaving the
-- player's own (card collection) cards on screen ("before crafting the spelldeck showed a couple of lewd cards").
local PLACEHOLDER = {
  name = 'No sigils carried',
  desc = 'All sigils are deployed to your hotbar.',
  color = { R = 0.35, G = 0.35, B = 0.42, A = 1.0 },
  rarity = 'Spell Deck',
  art = '/Game/Thumbnails/Thumb_Open_Book_C_01',
}
local function apply_placeholder(el)
  pcall(function() el[F.name] = FText(PLACEHOLDER.name) end)
  pcall(function() el[F.number] = 0 end)
  pcall(function() el[F.desc] = FText(PLACEHOLDER.desc) end)
  pcall(function() el[F.color] = { SpecifiedColor = PLACEHOLDER.color, ColorUseRule = 0 } end)
  pcall(function() el[F.rarity] = FText(PLACEHOLDER.rarity) end)
  local tex = load_texture(PLACEHOLDER.art)
  if tex then pcall(function() el[F.image] = tex end) end
end

function Cards.on_get_cards(param)
  -- gate: which item is in hand right now? (SpellDeck = our copy; anything else = the player's own cards)
  local held = nil
  if valid(M.player) then held = Host.read_held(M.player) end
  if held ~= SPELL_DECK_ROW then
    Cards.otherUses = (Cards.otherUses or 0) + 1
    if Cards.otherUses == 1 or Cards.otherUses % 25 == 0 then
      log('cards: GetCurrentCards with held row=' .. tostring(held) .. ' (not SpellDeck) - player cards left untouched (' .. tostring(Cards.otherUses) .. 'x)')
    end
    return
  end
  Cards.lastHandAt = os.clock() -- v1.14: deck open timestamp (see keep_hotbar_visible)
  local ok, arr = pcall(function() return param:get() end)
  if not ok or arr == nil then
    log('cards: GetCurrentCards out param :get() failed (' .. tostring(arr) .. ')')
    return
  end
  local n = arr_len(arr)
  local cards, owned = owned_sigil_cards()
  log(string.format('cards: SpellDeck use -> GetCurrentCards out array len=%d (type=%s) -> %d owned sigil card(s)%s',
    n, type(arr), #cards, (owned ~= '') and (' [' .. owned .. ']') or ' (no sigils carried)'))
  if #cards == 0 then
    -- v1.119: no owned sigils -> show our placeholder cards, never the player's own cards
    local filled = 0
    for i = 1, n do
      local okI, el = pcall(function() return arr[i] end)
      if okI and el ~= nil then apply_placeholder(el); filled = filled + 1 end
    end
    log('cards: 0 owned sigils -> replaced ' .. tostring(filled) .. '/' .. tostring(n) .. ' slot(s) with the placeholder card')
    return
  end
  if n < #cards then
    local grown, gerr = try_grow(arr, #cards, M.player)
    log(string.format('cards: out array too short (%d < %d) -> grow attempt len=%d%s%s', n, #cards, grown,
      grown < #cards and ' (growing not supported -> cards limited to existing deck size)' or '',
      (gerr and gerr ~= '') and (' errs: ' .. gerr) or ''))
    n = grown
  end
  if n == 0 then
    log('cards: no card slots (player has 0 real cards and array growth failed) - need the own-widget route next')
    return
  end
  local changed = 0
  for i = 1, math.min(n, #cards) do
    local okI, el = pcall(function() return arr[i] end)
    if okI and el ~= nil then
      apply_card(el, cards[i], i)
      changed = changed + 1
    end
  end
  -- v1.120: spare slots (more card slots than owned sigils) -> placeholder, so a player card never shows in the
  -- Spell Deck (e.g. 1 owned sigil with a 2-slot deck showed the player's own card in slot 2)
  local filled = 0
  for i = math.min(n, #cards) + 1, n do
    local okI, el = pcall(function() return arr[i] end)
    if okI and el ~= nil then apply_placeholder(el); filled = filled + 1 end
  end
  log('cards: overrode ' .. tostring(changed) .. '/' .. tostring(n) .. ' card(s) with spell cards'
    .. (filled > 0 and (' (+ ' .. tostring(filled) .. ' spare slot(s) -> placeholder)') or ''))
end

function Cards.install()
  if Cards.hooked then return end
  local ok, ret = pcall(RegisterHook, HOOK, function(Context, CardsParam)
    local okh, errh = pcall(Cards.on_get_cards, CardsParam)
    if not okh then log('cards: GetCurrentCards hook err: ' .. tostring(errh)) end
  end)
  if ok then Cards.hooked = true end
  log('cards: GetCurrentCards hook registered=' .. tostring(ok) .. ' id=' .. tostring(ret))
end

-- v1.124: drag -> hotbar deploy probes (log-only). v1.123 findings: the in-hand card is WB_Example_Card (its
-- On Drag Start / On Drag End / UseCard fire); WB_Card (base) fires On Focused / On Unfocused / On Dragged
-- Released In; WB_CardHand:Select Card(Index, IsFromRemove) = hovered card index (-1 = none).
-- New: the hotbar slot widgets UI_ItemSlot (SlotNumber, Container, ItemSlotType, IsHovered) â€” hook their mouse +
-- drag/drop events and snapshot the HUD hotbar (UI_HUD.HotBar.ItemSlotsBox.ItemSlots[i]) at drag end, to find
-- which hotbar slot the cursor is on when a card is released (and whether UMG drop events fire for a card drag).
-- Only logs while the Spell Deck is held.
local CARD_WIDGETS = '/Game/CardHandTemplate/Widgets/'
local UI_ELEMENTS = '/Game/EasySurvivalRPG/Blueprints/UserInterface/Elements/'
local PROBE_SPECS = {
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Drag Start' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Drag End' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Dragged In' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Dragged Out' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Dragged Released In' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Dragged Released Out' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'UseCard' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'RemoveCard' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Focused' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Unfocused' },
  { cls = 'WB_Card', folder = CARD_WIDGETS, fn = 'On Activate' },
  { cls = 'WB_CardHand', folder = CARD_WIDGETS, fn = 'Release Card' },
  { cls = 'WB_CardHand', folder = CARD_WIDGETS, fn = 'Card Navigation' },
  { cls = 'WB_Example_Card', folder = CARD_WIDGETS, fn = 'On Drag Start' },
  { cls = 'WB_Example_Card', folder = CARD_WIDGETS, fn = 'On Drag End' },
  { cls = 'WB_Example_Card', folder = CARD_WIDGETS, fn = 'UseCard' },
  { cls = 'WB_Example_Card', folder = CARD_WIDGETS, fn = 'PickUpCard' },
  { cls = 'UI_ItemSlot', folder = UI_ELEMENTS, fn = 'OnMouseEnter' },
  { cls = 'UI_ItemSlot', folder = UI_ELEMENTS, fn = 'OnMouseLeave' },
  { cls = 'UI_ItemSlot', folder = UI_ELEMENTS, fn = 'OnDrop' },
  { cls = 'UI_ItemSlot', folder = UI_ELEMENTS, fn = 'OnDragEnter' },
  { cls = 'UI_ItemSlot', folder = UI_ELEMENTS, fn = 'OnDragLeave' },
}
local function probe_val(p)
  if p == nil then return 'nil' end
  local ok, v = pcall(function() return p:get() end)
  if ok then
    if v == nil then return 'nil' end
    local ok2, n = pcall(function() return tonumber(v) end)
    if ok2 and n ~= nil then return tostring(n) end
    return tostring(v)
  end
  return tostring(p)
end

local function card_probe_active()
  if not valid(M.player) then return false end
  local ok, held = pcall(Host.read_held, M.player)
  return ok and held == SPELL_DECK_ROW
end

-- Select Card index -> spell name (cards are built in owned_sigil_cards() order, 0-based index)
local function spell_for_index(i)
  local n = tonumber(i)
  if n == nil or n < 0 then return '?' end
  local cards = owned_sigil_cards()
  local sp = cards[n + 1]
  if sp then return tostring(sp.name or sp.id) end
  return '?'
end

-- UI_ItemSlot context -> "slot=N container=<name> type=N hover=bool"
local function slot_info(Context)
  local w = unwrap(Context)
  if not valid(w) then return 'ctx=' .. tostring(Context) end
  local sn, ctn, it, hov = '?', '?', '?', '?'
  pcall(function() sn = tostring(idx(w, 'SlotNumber')) end)
  pcall(function() local c = unwrap(idx(w, 'Container')); if c ~= nil then ctn = obj_name(c) end end)
  pcall(function() it = tostring(idx(w, 'ItemSlotType')) end)
  pcall(function() hov = tostring(w:IsHovered()) end)
  return string.format('slot=%s container=%s type=%s hover=%s', sn, ctn, it, hov)
end

-- snapshot the HUD hotbar slots: [i:SlotNumber h=IsHovered v=IsVisible]
local function hotbar_snapshot(tag)
  local parts = {}
  local ok, err = pcall(function()
    local player = M.player
    local hbc = unwrap(idx(player, 'HotbarContainer'))
    parts[#parts + 1] = 'hbc=' .. ((hbc ~= nil) and obj_name(hbc) or 'nil')
    local hud = (Host.get_hud ~= nil) and Host.get_hud(player) or nil
    if not valid(hud) then parts[#parts + 1] = 'hud=nil'; return end
    local hb = unwrap(idx(hud, 'HotBar'))
    if not valid(hb) then parts[#parts + 1] = 'HotBar=nil'; return end
    local box = unwrap(idx(hb, 'ItemSlotsBox'))
    if not valid(box) then parts[#parts + 1] = 'ItemSlotsBox=nil'; return end
    local slots = idx(box, 'ItemSlots')
    local n = 0
    pcall(function() n = #slots end)
    parts[#parts + 1] = 'slots=' .. tostring(n)
    for i = 1, n do
      local s = nil
      pcall(function() s = slots[i] end)
      if s ~= nil then
        local sn, hov, vis = '?', '?', '?'
        pcall(function() sn = tostring(idx(s, 'SlotNumber')) end)
        pcall(function() hov = tostring(s:IsHovered()) end)
        pcall(function() vis = tostring(s:IsVisible()) end)
        parts[#parts + 1] = string.format('[%d:%s h=%s v=%s]', i, sn, hov, vis)
      end
    end
  end)
  if not ok then parts[#parts + 1] = 'err=' .. tostring(err) end
  log('cardprobe: hotbar @' .. tostring(tag) .. ' ' .. table.concat(parts, ' '))
end

-- v1.126: geometry probe fixed â€” v1.125 showed mouseAbs == mouseVp == viewport pixels (dpi 1.0, 1920x1080) and
-- SlateBlueprintLibrary resolved at /Script/UMG.Default__SlateBlueprintLibrary, but GetAbsolutePosition is not a
-- USlateBlueprintLibrary function (pos=ERR) -> use LocalToAbsolute(geo,{0,0}) for the top-left, GetAbsoluteSize
-- for the size and IsUnderLocation(geo, mouse) for the hit test. Also reads the dragged card's spell straight from
-- its widget (`Card Data` -> Name, S_Example_CardData) so drag identity does not depend on On Drag Start (which
-- does not fire on every drag).
local function fmt2(v)
  if v == nil then return 'nil' end
  local x, y = idx(v, 'X'), idx(v, 'Y')
  if x ~= nil or y ~= nil then
    return string.format('%.0f,%.0f', tonumber(x) or -1, tonumber(y) or -1)
  end
  return tostring(v)
end

local function get_slate_lib()
  for _, p in ipairs({ '/Script/SlateCore.Default__SlateBlueprintLibrary', '/Script/Engine.Default__SlateBlueprintLibrary', '/Script/UMG.Default__SlateBlueprintLibrary' }) do
    local ok, o = pcall(StaticFindObject, p)
    if ok and o ~= nil and valid(o) then return o, p end
  end
  return nil, nil
end

-- dragged card widget -> spell name + 0-based owned-card index (from its Card Data.Name FText)
local function card_from_ctx(Context)
  local w = unwrap(Context)
  if not valid(w) then return nil, nil end
  local nm = nil
  pcall(function()
    local cd = unwrap(idx(w, 'Card Data'))
    if cd == nil then return end
    local ft = unwrap(idx(cd, F.name))
    if ft == nil then return end
    local okS, s = pcall(function() return ft:ToString() end)
    if okS and type(s) == 'string' then nm = s end
  end)
  if nm == nil then return nil, nil end
  local cards = owned_sigil_cards()
  for i, sp in ipairs(cards) do
    if tostring(sp.name or sp.id) == nm then return nm, i - 1 end
  end
  return nm, nil
end

local function hotbar_geom_probe(tag)
  local parts = {}
  local ok, err = pcall(function()
    local player = M.player
    local pc = unwrap(Host.call_first(player, { 'GetController' }))
    if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
    local mx, my = nil, nil
    if valid(pc) then
      local vx, vy = {}, {}
      pcall(function() pc:GetViewportSize(vx, vy) end)
      parts[#parts + 1] = string.format('vp=%sx%s', tostring(vx.SizeX), tostring(vy.SizeY))
      local ox, oy = {}, {}
      local okm, rm = pcall(function() return pc:GetMousePosition(ox, oy) end)
      mx, my = tonumber(ox.LocationX), tonumber(oy.LocationY)
      parts[#parts + 1] = string.format('mouseAbs=%s,%s(%s,%s)', tostring(ox.LocationX), tostring(oy.LocationY), tostring(okm), tostring(rm))
      local wlib = StaticFindObject('/Script/UMG.Default__WidgetLayoutLibrary')
      if valid(wlib) then
        local ok1, mp = pcall(function() return wlib:GetMousePositionOnViewport(pc) end)
        parts[#parts + 1] = 'mouseVp=' .. (ok1 and fmt2(mp) or 'ERR')
        local ok2, dpi = pcall(function() return wlib:GetViewportScale(pc) end)
        parts[#parts + 1] = 'dpi=' .. (ok2 and tostring(dpi) or 'ERR')
      end
    else
      parts[#parts + 1] = 'pc=nil'
    end
    local slate, spath = get_slate_lib()
    parts[#parts + 1] = 'slate=' .. tostring(spath or 'nil')
    local hud = (Host.get_hud ~= nil) and Host.get_hud(player) or nil
    if not valid(hud) then parts[#parts + 1] = 'hud=nil'; return end
    local hb = unwrap(idx(hud, 'HotBar'))
    if not valid(hb) then parts[#parts + 1] = 'HotBar=nil'; return end
    -- v1.12: new-UI layout dump (the rebuilt HUD's HotBar reports DesiredSize 0x0 -> read its slot layout data)
    parts[#parts + 1] = 'hud=' .. tostring(obj_name(hud)) .. ' hb=' .. tostring(obj_name(hb))
    local par = nil
    pcall(function() par = unwrap(hb:GetParent()) end)
    parts[#parts + 1] = 'hbParent=' .. tostring(valid(par) and obj_name(par) or 'nil')
    local slotObj = unwrap(idx(hb, 'Slot'))
    parts[#parts + 1] = 'hbSlot=' .. tostring(valid(slotObj) and obj_name(slotObj) or 'nil')
    if valid(slotObj) then
      local function pair(s)
        if s == nil then return 'nil' end
        return tostring(idx(s, 'X')) .. ',' .. tostring(idx(s, 'Y'))
      end
      local lay = nil
      pcall(function() lay = idx(slotObj, 'LayoutData') end)
      if lay ~= nil then
        local an = idx(lay, 'Anchors'); local of = idx(lay, 'Offsets'); local al = idx(lay, 'Alignment')
        local mn = an and idx(an, 'Minimum'); local mx2 = an and idx(an, 'Maximum')
        parts[#parts + 1] = string.format('hbLayout anchors=[%s..%s] offsets=[%s/%s/%s/%s] align=[%s] auto=%s',
          pair(mn), pair(mx2), tostring(idx(of, 'Left')), tostring(idx(of, 'Top')), tostring(idx(of, 'Right')), tostring(idx(of, 'Bottom')),
          pair(al), tostring(idx(lay, 'bAutoSize')))
      else
        parts[#parts + 1] = 'hbLayout=nil'
      end
    end
    local rt = idx(hb, 'RenderTransform')
    if rt ~= nil then
      local tr = idx(rt, 'Translation'); local sc = idx(rt, 'Scale')
      parts[#parts + 1] = string.format('hbRT tr=%s,%s scale=%s,%s', tostring(idx(tr, 'X')), tostring(idx(tr, 'Y')), tostring(idx(sc, 'X')), tostring(idx(sc, 'Y')))
    end
    local box = unwrap(idx(hb, 'ItemSlotsBox'))
    if not valid(box) then parts[#parts + 1] = 'ItemSlotsBox=nil'; return end
    local slots = idx(box, 'ItemSlots')
    local n = 0
    pcall(function() n = #slots end)
    -- v1.127: FGeometry round-trips returned zeros (v1.126 [tl=0,0 sz=0,0]) -> probe widget-level layout instead:
    -- desired sizes + the hotbar's CanvasPanelSlot (GetPosition/GetSize/GetAutoSize/GetAlignment) + slot 0's GridSlot
    local function pcall_fmt(label, fn)
      local okc, r = pcall(fn)
      local out
      if okc then
        if r ~= nil and (idx(r, 'X') ~= nil or idx(r, 'Y') ~= nil) then out = fmt2(r)
        else out = tostring(r) end
      else
        out = 'ERR(' .. tostring(r) .. ')'
      end
      parts[#parts + 1] = label .. '=' .. out
    end
    pcall_fmt('hbDesired', function() return hb:GetDesiredSize() end)
    pcall_fmt('hslotCls', function() return obj_name(unwrap(idx(hb, 'Slot'))) end)
    pcall_fmt('hslotPos', function() return unwrap(idx(hb, 'Slot')):GetPosition() end)
    pcall_fmt('hslotSize', function() return unwrap(idx(hb, 'Slot')):GetSize() end)
    pcall_fmt('hslotAuto', function() return unwrap(idx(hb, 'Slot')):GetAutoSize() end)
    pcall_fmt('hslotAlign', function() return unwrap(idx(hb, 'Slot')):GetAlignment() end)
    local s0 = nil
    pcall(function() s0 = slots[1] end)
    if s0 ~= nil then
      pcall_fmt('s0Desired', function() return s0:GetDesiredSize() end)
      pcall_fmt('s0SlotCls', function() return obj_name(unwrap(idx(s0, 'Slot'))) end)
      pcall_fmt('s0Row', function() return unwrap(idx(s0, 'Slot')):GetRow() end)
      pcall_fmt('s0Col', function() return unwrap(idx(s0, 'Slot')):GetColumn() end)
      pcall_fmt('s0Pad', function() return unwrap(idx(s0, 'Slot')):GetPadding() end)
    end
    for i = 1, n do
      local s = nil
      pcall(function() s = slots[i] end)
      if s ~= nil then
        local sn = tostring(idx(s, 'SlotNumber'))
        local okd, ds = pcall(function() return s:GetDesiredSize() end)
        local okp, ps = pcall(function() return unwrap(idx(s, 'Slot')):GetRow() end)
        parts[#parts + 1] = string.format('[%s des=%s row=%s]', sn, okd and fmt2(ds) or 'ERR', okp and tostring(ps) or 'ERR')
      end
    end
  end)
  if not ok then parts[#parts + 1] = 'err=' .. tostring(err) end
  log('cardprobe: geom @' .. tostring(tag) .. ' ' .. table.concat(parts, ' '))
end

-- v1.128: DEPLOY â€” release a card over a hotbar slot -> move that sigil item from the backpack to that slot.
--   drag identity = the card widget's Card Data.Name (v1.126, works even when On Drag Start does not fire)
--   mouse = PC:GetMousePosition (viewport px, v1.125: == WidgetLayoutLibrary:GetMousePositionOnViewport, dpi 1)
--   hotbar rect (v1.127 numbers at 1920x1080): hb:GetDesiredSize() = 600x75 (8 slots x 75), CanvasPanelSlot
--     GetPosition() = 0,430, anchors (0.5,0.5) + alignment (0.5,0) from UI_HUD's HotBar slot -> left=660, top=970
--   move = player controller BPI TryMoveItemToHotbarSlot_BPI(FromContainer, FromSlot, FromSlotType, ToHotbarSlot, Amount)
--     (E_ItemSlotType: Container=0, Equipment=1, Hotbar=2; container slots are 0-based -> Items[i] = slot i-1)
local HB_HANDLE = 'ItemHandle_60_EFC3446F4BEB3A00026CE2A9EAC341F7'
local HB_AMOUNT = 'Amount_63_A266101D46331E1C405B5BBCCD66B5AB'
local DEPLOY_MARGIN = 18
local function container_rows(cont)
  local out = {}
  if not valid(cont) then return out end
  local its = idx(cont, 'Items')
  local m = 0
  pcall(function() m = #its end)
  for i = 1, m do
    local row = '-'
    pcall(function()
      local h = unwrap(idx(its[i], HB_HANDLE))
      local rn = unwrap(idx(h, 'RowName'))
      local s = nil
      if rn ~= nil then s = rn:ToString() end
      if type(s) == 'string' and s ~= '' then row = s end
    end)
    out[#out + 1] = row
  end
  return out
end

local function deploy_on_drag_end(Context)
  local player = M.player
  if not valid(player) then return end
  local name = card_from_ctx(Context)
  if name == nil or name == '' then log('deploy: dragged card has no readable name'); return end
  local pc = unwrap(Host.call_first(player, { 'GetController' }))
  if not valid(pc) then pc = unwrap(idx(player, 'Controller')) end
  if not valid(pc) then log('deploy: no player controller'); return end
  local ox, oy = {}, {}
  local okm, rm = pcall(function() return pc:GetMousePosition(ox, oy) end)
  local mx, my = tonumber(ox.LocationX), tonumber(oy.LocationY)
  if not okm or mx == nil or my == nil then log('deploy: no mouse position'); return end
  local vx, vy = {}, {}
  pcall(function() pc:GetViewportSize(vx, vy) end)
  local W, H = tonumber(vx.SizeX) or 1920, tonumber(vy.SizeY) or 1080
  local hud = (Host.get_hud ~= nil) and Host.get_hud(player) or nil
  local hb = valid(hud) and unwrap(idx(hud, 'HotBar')) or nil
  if not valid(hb) then log('deploy: no HotBar widget'); return end
  local box = unwrap(idx(hb, 'ItemSlotsBox'))
  local slots = valid(box) and idx(box, 'ItemSlots') or nil
  local n = 0
  if slots ~= nil then pcall(function() n = #slots end) end
  local hd = nil
  pcall(function() hd = hb:GetDesiredSize() end)
  local hw = tonumber(idx(hd, 'X')) or 0
  local hh = tonumber(idx(hd, 'Y')) or 0
  local pos = nil
  pcall(function() pos = unwrap(idx(hb, 'Slot')):GetPosition() end)
  local px = tonumber(idx(pos, 'X')) or 0
  local py = tonumber(idx(pos, 'Y')) or 0
  -- v1.12 (new UI after the 2026-12-29 game update): the rebuilt HUD's HotBar reports GetDesiredSize() = 0x0 and
  -- slot position 0,0 -> the old rect collapsed to [960..960 x 970..970] (inside=false, deploy did nothing).
  -- When that happens: try the slot widgets' own desired sizes, then a bottom-centre estimate; dump the HUD
  -- layout (hotbar_geom_probe) so the real numbers can be read from the log.
  local rectSrc = 'desired'
  if hw <= 0 or hh <= 0 then
    local sw, sh = 0, 0
    for i = 1, n do
      local s = nil
      pcall(function() s = slots[i] end)
      if s ~= nil then
        local ds = nil
        pcall(function() ds = s:GetDesiredSize() end)
        local w2, h2 = tonumber(idx(ds, 'X')) or 0, tonumber(idx(ds, 'Y')) or 0
        if w2 > 0 then sw = sw + w2 end
        if h2 > sh then sh = h2 end
      end
    end
    if sw > 0 and sh > 0 then
      hw, hh = sw, sh
      rectSrc = 'slots-desired'
    else
      local ns = (n > 0) and n or 8
      hw, hh = ns * 80, 100
      rectSrc = 'estimate'
    end
    local nowT = os.clock()
    if M.hudGeomLogAt == nil or (nowT - M.hudGeomLogAt) > 3.0 then
      M.hudGeomLogAt = nowT
      pcall(hotbar_geom_probe, 'deploy-newui')
    end
  end
  local left, top
  if rectSrc == 'desired' then
    -- HUD HotBar canvas slot: anchors (0.5,0.5), alignment (0.5, 0.0)  -> bottom-centre, x centred
    left = W * 0.5 + px - hw * 0.5
    top = H * 0.5 + py
  else
    left = W * 0.5 - hw * 0.5
    top = H - hh - 30
  end
  local right, bottom = left + hw, top + hh
  local inside = (n > 0 and hw > 0) and mx >= (left - DEPLOY_MARGIN) and mx <= (right + DEPLOY_MARGIN)
    and my >= (top - DEPLOY_MARGIN) and my <= (bottom + DEPLOY_MARGIN)
  -- v1.13 (user: "the layout makes it harder to see the hotbar"): the rebuilt deck hides the hotbar behind the
  -- cards -> accept a release anywhere in the bottom band of the screen and map x onto the nearest slot
  local band = false
  if (not inside) and n > 0 and hw > 0 and my >= H * 0.80 then
    inside = true
    band = true
    if mx < left then mx = left + 1 end
    if mx > right - 1 then mx = right - 1 end
  end
  log(string.format('deploy: card=%s mouse=%.0f,%.0f hotbar=[%.0f..%.0f x %.0f..%.0f] slots=%d inside=%s rect=%s%s',
    tostring(name), mx, my, left, right, top, bottom, n, tostring(inside), rectSrc, band and ' zone=bottom-band' or ''))
  if not inside then return end
  local slotIdx = math.floor((mx - left) / (hw / n))
  if slotIdx < 0 then slotIdx = 0 end
  if slotIdx > n - 1 then slotIdx = n - 1 end
  local Reg = WI.Registry
  local spId = nil
  for _, sp in ipairs(owned_sigil_cards()) do
    if tostring(sp.name or sp.id) == name then spId = sp.id break end
  end
  if spId == nil then
    for id, sp in pairs(Reg.SPELLS or {}) do
      if tostring(sp.name or id) == name then spId = id break end
    end
  end
  local sigRow = (spId ~= nil and Reg.sigil_for_spell ~= nil) and Reg.sigil_for_spell(spId) or nil
  if sigRow == nil then log('deploy: no sigil row for spell ' .. tostring(name)); return end
  local Inv = WI.Inventory
  local inv = Inv.container(player)
  if inv == nil then log('deploy: no inventory container'); return end
  -- v1.138: CONJURE â€” a learned sigil has no item until it is deployed: scrub any stray sigil out of the pack,
  -- give the sigil item to the pack and immediately move it into the hotbar slot (same tick, never visible).
  cleanup_backpack(player, 'pre-deploy')
  local okG0, noteG0 = Inv.give({ { row = sigRow, amount = 1 } }, player)
  local _, list = Inv.list(player)
  local fromSlot = nil
  for i, e in ipairs(list) do
    if e.row == sigRow and (tonumber(e.amount) or 0) > 0 then fromSlot = i - 1 break end
  end
  log(string.format('deploy: conjure %s give=%s (%s) packSlot=%s', sigRow, tostring(okG0), tostring(noteG0), tostring(fromSlot)))
  if fromSlot == nil then log('deploy: could not conjure ' .. tostring(sigRow) .. ' (pack full?)'); return end
  local hbc = unwrap(idx(player, 'HotbarContainer'))
  local fn = pc['TryMoveItemToHotbarSlot_BPI']
  if fn == nil then log('deploy: TryMoveItemToHotbarSlot_BPI not found on player controller'); return end
  local before = container_rows(hbc)
  local invSlots = tostring(idx(inv, 'Slots'))
  log(string.format('deploy: %s -> hotbar slot %d | inv slots=%s items=%d fromSlot=%d | hotbar before=[%s]',
    sigRow, slotIdx, invSlots, #list, fromSlot, table.concat(before, ',')))
  local ok, err = pcall(function() fn(pc, inv, fromSlot, 0, slotIdx, 1) end)
  local after = container_rows(hbc)
  local landed = (after[slotIdx + 1] == sigRow)
  log(string.format('deploy: TryMoveItemToHotbarSlot_BPI(from=%d type=0 to=%d amount=1) ok=%s err=%s | hotbar after=[%s] landed=%s',
    fromSlot, slotIdx, tostring(ok), tostring(err), table.concat(after, ','), tostring(landed)))
  if landed then
    Host.hint(player, string.format('%s deployed to hotbar slot %d', tostring(name), slotIdx + 1), 3.0)
  else
    Host.hint(player, string.format('Deploy failed: %s (see log)', tostring(name)), 3.0)
  end
end

-- v1.87/v1.88: spell entry for a card display name (matched against owned_sigil_cards, then all SPELLS)
local function spell_by_name(name)
  if type(name) ~= 'string' or name == '' then return nil end
  for _, sp in ipairs(owned_sigil_cards()) do
    if tostring(sp.name or sp.id) == name then return sp end
  end
  for id, sp in pairs((WI.Registry and WI.Registry.SPELLS) or {}) do
    if tostring(sp.name or id) == name then return sp end
  end
  return nil
end

-- v1.88 (user: "doesnt a reorder occur when you drag a card to either end of the list?"): resolve the hovered
-- card by its OWN displayed name (hand.CurrentCard widget -> Card Data.Name, read in the Select Card hook),
-- so a reorder of the hand's list cannot shift which spell a right-click casts. Index lookup = fallback only.
local function hovered_card()
  local i = tonumber(Cards.lastSelected)
  if Cards.hoverSpell ~= nil then return Cards.hoverSpell, i end
  if i == nil or i < 0 then return nil, i end
  local cards = owned_sigil_cards()
  return cards[i + 1], i
end

-- v1.87: right-click on the hovered deck card -> DeckCast (utility spells cast at once, combat spells = hint)
function Cards.right_click_cast(source)
  local dc = WI.DeckCast
  if dc == nil or dc.try_cast == nil then
    if Cards.deckCastErrLogged ~= true then Cards.deckCastErrLogged = true; log('deck: right-click - DeckCast module missing') end
    return false
  end
  local sp, i = hovered_card()
  return dc.try_cast(sp, source, i)
end

-- v1.87/v1.88: the Spell Deck hand is up (Select Card heartbeat < 0.8 s) and our SpellDeck item is held
function Cards.deck_open()
  local open = (Cards.lastHandAt ~= nil) and ((os.clock() - Cards.lastHandAt) < 0.8)
  if not open then return false end
  local player = M.player
  if not valid(player) then return false end
  local okH, held = pcall(Host.read_held, player)
  return okH and held == SPELL_DECK_ROW
end

-- v1.88: RegisterKeyBind(Key.RIGHT_MOUSE_BUTTON) route (main.lua) - only acts while the deck is open.
function Cards.on_right_mouse(source)
  if not Cards.deck_open() then return false end
  return Cards.right_click_cast(source or 'keybind')
end

-- v1.88: 60 Hz poll fallback: pc:IsInputKeyDown(FKey{KeyName=FName('RightMouseButton')}) while the deck is up.
-- (live v1.87 log: Key.RightMouseButton was nil - the UE4SS Key table uses Key.RIGHT_MOUSE_BUTTON instead.)
function Cards.right_click_loop()
  if not Cards.deck_open() then Cards.rcWasDown = false; return end
  if Cards.rcPollInit ~= true then
    Cards.rcPollInit = true
    local fkey, fname = nil, nil
    pcall(function() fname = FName('RightMouseButton'); if fname ~= nil then fkey = { KeyName = fname } end end)
    Cards.rcFKey, Cards.rcFName = fkey, fname
    log('deck: right-click poll init - FKey=' .. tostring(fkey ~= nil) .. ' Key.RIGHT_MOUSE_BUTTON=' .. tostring(Key ~= nil and Key.RIGHT_MOUSE_BUTTON ~= nil))
  end
  local fkey, fname = Cards.rcFKey, Cards.rcFName
  if fkey == nil and fname == nil then return end
  local player = M.player
  local pc = unwrap(Host.call_first(player, { 'GetController' })) or unwrap(idx(player, 'Controller'))
  if not valid(pc) then return end
  local okD, res = false, nil
  if fkey ~= nil then okD, res = pcall(function() return pc:IsInputKeyDown(fkey) end) end
  if not okD and fname ~= nil then okD, res = pcall(function() return pc:IsInputKeyDown(fname) end) end
  if not okD then
    if Cards.rcPollErrLogged ~= true then Cards.rcPollErrLogged = true; log('deck: right-click poll IsInputKeyDown err=' .. tostring(res)) end
    return
  end
  local down = (res == true)
  if down and not Cards.rcWasDown then
    Cards.rcWasDown = true
    Cards.right_click_cast('poll')
  elseif not down then
    Cards.rcWasDown = false
  end
end

local function install_card_probes()
  if Cards.probesInstalled then return end
  Cards.probesInstalled = true
  -- Select Card(Index, IsFromRemove): fires every frame from the hand's Update Focus; log only on change
  local selLast, selCount = nil, 0
  local okS = pcall(RegisterHook, '/Game/CardHandTemplate/Widgets/WB_CardHand.WB_CardHand_C:Select Card', function(Context, A, B)
    pcall(function()
      if not card_probe_active() then return end
      Cards.lastHandAt = os.clock() -- v1.14: fires every frame while the deck hand is up -> deck-open heartbeat
      selCount = selCount + 1
      local iv, fromRemove = probe_val(A), probe_val(B)
      -- v1.89: the hand has no member 'CurrentCard' (those export names are function params) -> the hovered
      -- card's name comes from the WB_Card:On Focused hook instead (see the PROBE_SPECS loop below).
      local key = tostring(iv) .. '|' .. tostring(fromRemove)
      if key ~= selLast then
        selLast = key
        Cards.lastSelected = tonumber(iv) or Cards.lastSelected
        log(string.format('cardprobe: Select Card index=%s fromRemove=%s (call #%d)', tostring(iv), tostring(fromRemove), selCount))
      end
    end)
  end)
  log('cardprobe: hook WB_CardHand:Select Card registered=' .. tostring(okS))
  -- v1.87/v1.88: right-click on a deck card -> cast utility spells straight from the deck (deck_cast.lua).
  -- WB_CardHand implements OnMouseButtonDown(MyGeometry, MouseEvent) -> EventReply; the hook fires for every
  -- click (live v1.87 log: 22 fires, but the MouseEvent arg could not be read the first way tried). v1.88:
  -- vararg capture + one-time arg dump (first 5 fires) so the MouseEvent struct can be read
  -- (EffectingButton / GetEffectingButton); the keybind route in main.lua is the primary detector.
  local mbCount = 0
  local okMB = pcall(RegisterHook, '/Game/CardHandTemplate/Widgets/WB_CardHand.WB_CardHand_C:OnMouseButtonDown', function(...)
    local n = select('#', ...)
    local args = {}
    for i = 1, n do args[i] = select(i, ...) end
    pcall(function()
      if not card_probe_active() then return end
      local dc = WI.DeckCast
      local btn, argi = nil, nil
      if dc and dc.mouse_button then btn, argi = dc.mouse_button({ args[2], args[3], args[4], args[5] }) end
      mbCount = mbCount + 1
      if mbCount <= 40 then
        local extra = ''
        if mbCount <= 5 and dc and dc.arg_info then
          local parts = {}
          for i = 2, math.min(n, 5) do parts[#parts + 1] = '[' .. (i - 1) .. '] ' .. dc.arg_info(args[i]) end
          extra = ' | ' .. table.concat(parts, ' || ')
        end
        log(string.format('cardprobe: WB_CardHand:OnMouseButtonDown fired #%d nargs=%d arg=%s button=%s lastSelect=%s%s',
          mbCount, n, tostring(argi), tostring(btn), tostring(Cards.lastSelected), extra))
      end
      if btn == 'RightMouseButton' then Cards.right_click_cast('hook') end
    end)
  end)
  log('cardprobe: hook WB_CardHand:OnMouseButtonDown registered=' .. tostring(okMB))
  local counts = {}
  for _, p in ipairs(PROBE_SPECS) do
    local cls, fn = p.cls, p.fn
    local path = p.folder .. cls .. '.' .. cls .. '_C:' .. fn
    local name = cls .. ':' .. fn
    local ok = pcall(RegisterHook, path, function(Context, A, B, C)
      pcall(function()
        if not card_probe_active() then return end
        counts[name] = (counts[name] or 0) + 1
        if counts[name] > 60 then return end -- cap noisy events
        local extra = ''
        if cls == 'UI_ItemSlot' then extra = ' ' .. slot_info(Context) end
        -- v1.89: hovered card by NAME (the focused widget is the card itself -> card_from_ctx reads Card Data.Name)
        if cls == 'WB_Card' and (fn == 'On Focused' or fn == 'On Unfocused') then
          local nm, oi = card_from_ctx(Context)
          if fn == 'On Focused' and nm ~= nil then
            Cards.hoverName = nm
            Cards.hoverSpell = spell_by_name(nm)
            extra = extra .. string.format(' card=%s ownedIdx=%s', tostring(nm), tostring(oi))
          elseif fn == 'On Unfocused' and nm ~= nil and nm == Cards.hoverName then
            Cards.hoverName = nil
            Cards.hoverSpell = nil
            extra = extra .. string.format(' card=%s (hover cleared)', tostring(nm))
          elseif nm ~= nil then
            extra = extra .. string.format(' card=%s', tostring(nm))
          end
        end
        if cls == 'WB_Example_Card' and fn == 'On Drag Start' then
          Cards.dragFrom = Cards.lastSelected
        end
        if cls == 'WB_Example_Card' and (fn == 'On Drag Start' or fn == 'On Drag End') then
          local from = (fn == 'On Drag Start') and Cards.lastSelected or Cards.dragFrom
          extra = extra .. string.format(' dragIdx=%s spell=%s', tostring(from), spell_for_index(from))
        end
        log(string.format('cardprobe: %s fired #%d lastSelect=%s a=%s b=%s%s', name, counts[name],
          tostring(Cards.lastSelected), probe_val(A), probe_val(B), extra))
        if cls == 'WB_Example_Card' and fn == 'On Drag End' then
          local cname, cidx = card_from_ctx(Context)
          log('deploy: drag end card=' .. tostring(cname) .. ' ownedIdx=' .. tostring(cidx))
          local okd, ed = pcall(deploy_on_drag_end, Context)
          if not okd then log('deploy: error ' .. tostring(ed)) end
          Cards.dragFrom = nil
        end
        if fn == 'On Dragged Released Out' then
          hotbar_snapshot('released out')
        end
      end)
    end)
    log('cardprobe: hook ' .. name .. ' registered=' .. tostring(ok))
  end
  -- v1.143: prettier Sigil Codex tooltip: the raw Charges bitmask ("Charges: 25 / 65535") -> "N sigils inscribed"
  local okTT = pcall(RegisterHook, '/Game/EasySurvivalRPG/Blueprints/UserInterface/Elements/UI_ItemToolTip.UI_ItemToolTip_C:UpdateCharges', function(Context)
    pcall(function()
      local w = unwrap(Context)
      if not valid(w) then return end
      local nameTb = unwrap(idx(w, 'ItemNameText'))
      local chTb = unwrap(idx(w, 'ChargesText'))
      if not (valid(nameTb) and valid(chTb)) then return end
      local nm = nil
      pcall(function() local ft = nameTb:GetText(); if ft ~= nil then nm = ft:ToString() end end)
      if type(nm) ~= 'string' or not nm:find('Sigil Codex', 1, true) then return end
      local cs = nil
      pcall(function() local ft = chTb:GetText(); if ft ~= nil then cs = ft:ToString() end end)
      local mask = tonumber(tostring(cs or ''):match('(%d+)%s*/')) or 0
      local n = 0
      for b = 0, 15 do
        if (math.floor(mask / (2 ^ b)) % 2) == 1 then n = n + 1 end
      end
      local label = (n == 1) and '1 sigil inscribed' or (tostring(n) .. ' sigils inscribed')
      pcall(function() chTb:SetText(FText(label)) end)
    end)
  end)
  log('cardprobe: tooltip UpdateCharges hook registered=' .. tostring(okTT))
  -- v1.147: hide the Sigil Codex in the inventory grid — the ledger is background bookkeeping and its slot
  -- showed the raw bitmask ("25 / 65535"). Hooks on UI_ItemSlot: if the slot's item is SigilCodex -> collapse
  -- the slot widget (looks like an empty cell; no hover / drag / tooltip):
  --   * UpdateItemData(ItemData) — row straight from the ItemData param
  --   * UpdateVisibility()       — row read back from Container.Items[SlotNumber + 1] (any refresh path)
  local ITEM_HANDLE = 'ItemHandle_60_EFC3446F4BEB3A00026CE2A9EAC341F7'
  local function row_of_item_data(d)
    local dd = unwrap(d)
    if dd == nil then return nil end
    local h = unwrap(idx(dd, ITEM_HANDLE))
    if h == nil then return nil end
    local rn = unwrap(idx(h, 'RowName'))
    if rn == nil then return nil end
    local ok, s = pcall(function() return rn:ToString() end)
    return ok and s or nil
  end
  local function hide_slot_if_codex(w)
    if valid(w) then pcall(function() w:SetVisibility(1) end) end -- ESlateVisibility::Collapsed
  end
  local okSD = pcall(RegisterHook, '/Game/EasySurvivalRPG/Blueprints/UserInterface/Elements/UI_ItemSlot.UI_ItemSlot_C:UpdateItemData', function(Context, ItemData)
    pcall(function()
      local w = unwrap(Context)
      if valid(w) and row_of_item_data(ItemData) == 'SigilCodex' then hide_slot_if_codex(w) end
    end)
  end)
  local okSV = pcall(RegisterHook, '/Game/EasySurvivalRPG/Blueprints/UserInterface/Elements/UI_ItemSlot.UI_ItemSlot_C:UpdateVisibility', function(Context)
    pcall(function()
      local w = unwrap(Context)
      if not valid(w) then return end
      local cont = unwrap(idx(w, 'Container'))
      local slot = tonumber(idx(w, 'SlotNumber'))
      if not valid(cont) or slot == nil then return end
      local items = idx(cont, 'Items')
      local it = nil
      pcall(function() it = items[slot + 1] end)
      if it ~= nil and row_of_item_data(it) == 'SigilCodex' then hide_slot_if_codex(w) end
    end)
  end)
  log('cardprobe: UI_ItemSlot codex-hide hooks UpdateItemData=' .. tostring(okSD) .. ' UpdateVisibility=' .. tostring(okSV))
  -- v1.148: after the container Sort (weight-based) push the hidden Sigil Codex to the slot right after the last
  -- item, so its blank cell blends in with the empty cells at the end of the grid instead of sitting between
  -- your items (codex weight is 0.1 = very light -> sorts to the front otherwise).
  local okSS = pcall(RegisterHook, '/Game/EasySurvivalRPG/Blueprints/Components/BP_ContainerComponent.BP_ContainerComponent_C:SortItems', function(Context)
    pcall(function()
      local cont = unwrap(Context)
      if not valid(cont) then return end
      local items = idx(cont, 'Items')
      local n = 0
      pcall(function() n = #items end)
      if n == 0 then return end
      local codexIdx, lastFilled = nil, 0
      for i = 1, n do
        local it = nil
        pcall(function() it = items[i] end)
        if it ~= nil then
          local rn = row_of_item_data(it)
          if type(rn) == 'string' and rn ~= '' and rn ~= 'None' then
            lastFilled = i
            if rn == 'SigilCodex' then codexIdx = i end
          end
        end
      end
      if codexIdx == nil then return end
      if codexIdx >= lastFilled then
        log(string.format('codex: sort push — codex already last-ish idx=%d lastFilled=%d', codexIdx, lastFilled))
        return
      end
      local okM, errM = pcall(function() cont:TryMoveItemToContainerSlot(codexIdx - 1, cont, lastFilled, 1) end)
      log(string.format('codex: sort push codex slot %d -> %d ok=%s err=%s', codexIdx - 1, lastFilled, tostring(okM), tostring(errM)))
    end)
  end)
  log('cardprobe: SortItems hook (codex push) registered=' .. tostring(okSS))
end

-- called from the main 10 Hz tick: install the hooks once the player exists
-- v1.134: the journal-note ledger is RETRACTED: with our synthetic note in PlayerManagerComponent.JournalNotes
-- the game crashed (null-deref) when the journal was opened / the game saved. Remove the leftover note from the
-- journal (it is persisted in the save data of the v1.130-1.133 test builds) until it stays gone.
local function journal_types_hist(mgr)
  local notes = idx(mgr, 'JournalNotes')
  local n = 0
  pcall(function() n = #notes end)
  local hist = {}
  for i = 1, n do
    local el = nil
    pcall(function() el = notes[i] end)
    if el ~= nil then
      local t = '?'
      pcall(function() t = tostring(idx(el, SNOTE.noteType)) end)
      hist[t] = (hist[t] or 0) + 1
    end
  end
  local hs = {}
  for k, v in pairs(hist) do hs[#hs + 1] = tostring(k) .. '=' .. tostring(v) end
  table.sort(hs)
  return n, table.concat(hs, ',')
end

local function journal_cleanup(player)
  local mgr, pc = ledger_mgr(player)
  if not valid(mgr) then return end
  local el, n = find_ledger_note(mgr)
  if el == nil then
    if not Cards.journalTypesLogged then
      local nn, hs = journal_types_hist(mgr)
      if nn > 0 then
        Cards.journalTypesLogged = true
        log(string.format('ledger: journal clean (no ledger note) n=%d types={%s}', nn, hs))
      end
    end
    return
  end
  local okR, errR = false, nil
  if valid(pc) then
    okR, errR = pcall(function() pc:RemoveJournalNote_BPI(FName(LEDGER_NOTE_ID)) end)
  end
  local el2, n2 = find_ledger_note(mgr)
  local nn, hs = journal_types_hist(mgr)
  log(string.format('ledger: journal cleanup - RemoveJournalNote_BPI ok=%s err=%s | note gone=%s | n %s -> %d types={%s}',
    tostring(okR), tostring(errR), tostring(el2 == nil), tostring(n), nn, hs))
end

-- v1.141: the grimoire (Collectible_Library) is the ONLY way into the book UI (reagent / sigil / Spell Deck
-- pages) and vanilla hands out exactly one — a player who drops/sells it after collecting every page would be
-- soft-locked out of magic progression. Guard: if no Collectible_Library is carried (backpack/hotbar/equipment),
-- give one back. Runs only after codexReady (inventory loaded, 4 s after player found) every 50 ticks (5 s).
local function book_guard(player)
  local Inv = WI.Inventory
  if not (Inv and Inv.carried and valid(player)) then return end
  local okc, c = pcall(Inv.carried, player, 'Collectible_Library')
  if not okc or (tonumber(c) or 0) > 0 then return end
  local okG, noteG = Inv.give({ { row = 'Collectible_Library', amount = 1 } }, player)
  local ok2, c2 = pcall(Inv.carried, player, 'Collectible_Library')
  log(string.format('book: returned Collectible_Library (none carried) give=%s (%s) now carried=%s',
    tostring(okG), tostring(noteG), tostring(c2)))
end

-- v1.14 (user: the new deck layout makes it hard to see what is where on the hotbar when planning a layout):
-- while the Spell Deck hand is up (Select Card / GetCurrentCards heartbeat < 0.8 s ago), raise the hotbar's
-- canvas ZOrder so it draws above the dim overlay / card fan; restore the original ZOrder when the deck closes.
function Cards.keep_hotbar_visible()
  local player = M.player
  if not valid(player) then return end
  local open = (Cards.lastHandAt ~= nil) and ((os.clock() - Cards.lastHandAt) < 0.8)
  local st = Cards.hbZ
  if open and st == nil then
    local hud = (Host.get_hud ~= nil) and Host.get_hud(player) or nil
    local hb = valid(hud) and unwrap(idx(hud, 'HotBar')) or nil
    local slot = valid(hb) and unwrap(idx(hb, 'Slot')) or nil
    if not valid(slot) then return end
    local orig = tonumber(idx(slot, 'ZOrder'))
    pcall(function()
      local g = slot:GetZOrder()
      if tonumber(g) ~= nil then orig = tonumber(g) end
    end)
    if orig == nil then orig = 0 end
    pcall(function() slot:SetZOrder(400) end)
    local rb = nil
    pcall(function() local g = slot:GetZOrder(); if tonumber(g) ~= nil then rb = tonumber(g) end end)
    if rb == nil then pcall(function() rb = tonumber(idx(slot, 'ZOrder')) end) end
    if rb ~= 400 then
      pcall(function() slot.ZOrder = 400 end)
      pcall(function() rb = tonumber(idx(slot, 'ZOrder')) end)
    end
    Cards.hbZ = { slot = slot, orig = orig }
    log(string.format('deck: hotbar on top -> ZOrder %s -> %s (ok=%s)', tostring(orig), tostring(rb), tostring(rb == 400)))
  elseif (not open) and st ~= nil then
    if valid(st.slot) then
      local okr = pcall(function() st.slot:SetZOrder(st.orig) end)
      if not okr then pcall(function() st.slot.ZOrder = st.orig end) end
      local rb = nil
      pcall(function() local g = st.slot:GetZOrder(); if tonumber(g) ~= nil then rb = tonumber(g) end end)
      log(string.format('deck: hotbar ZOrder restored -> %s (orig %s)', tostring(rb), tostring(st.orig)))
    end
    Cards.hbZ = nil
  end
end

-- release v0.38 tick: install the GetCurrentCards hook, scrub sigils that drop back into the backpack (returns
-- their card to the deck), install the drag-to-hotbar deploy hooks.
function Cards.tick()
  Cards.tickN = (Cards.tickN or 0) + 1
  if not Cards.hooked and valid(M.player) then Cards.install() end
  pcall(Cards.keep_hotbar_visible) -- v1.14: raise the hotbar while the deck is open
  if valid(M.player) and (Cards.tickN % 3) == 0 then
    local okC, eC = pcall(cleanup_backpack, M.player, 'tick')
    if not okC and not Cards.cleanupErrLogged then
      Cards.cleanupErrLogged = true
      log('deck: cleanup error ' .. tostring(eC))
    end
    local okD, eD = pcall(cleanup_dropped_sigils, 'tick')
    if not okD and not Cards.cleanupErrLogged then
      Cards.cleanupErrLogged = true
      log('deck: dropped-sigil cleanup error ' .. tostring(eD))
    end
  end
  if valid(M.player) and not Cards.probesInstalled then
    local okp, ep = pcall(install_card_probes)
    if not okp then log('cardprobe: install error ' .. tostring(ep)) end
  end
end

return Cards
