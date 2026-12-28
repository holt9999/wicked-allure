-- ===========================================================================
-- MODULE: Registry — spell definitions + catalyst / sigil row mapping (MAGIC.md §4, §7, §11.3)
-- ===========================================================================
-- Adding a spell = add an entry here + its catalyst/sigil row names (rows authored in WiEditor).
-- Fields mirror MAGIC.md §7. Spells today: `fireball` (Staff of Fireball) + `meteor` (Staff of Allure).
local Registry = {}
-- v1.94 TESTING AID (not balance): multiplies every spell's final BaseDamage after the game's attribute calc
-- (Fireball 40 -> 100 at 2.5, Firebomb 45 -> 112, scatter pellet 18 -> 45, Lance 14 -> 35 ...). Set 1.0 for normal
-- play. Levels do not raise BaseDamage (it tracks the Base.Damage attribute = base + gear only), so this keeps
-- feature tests short.
Registry.DEV_DAMAGE_MULT = 2.5
-- v1.78 (2026-12-26): SCHOOL DISPLAY NAMES — familiar fantasy names for players; internal ids stay as they are
-- (`school = 'pyromancer' / 'sanguine' / 'allure' / 'tempest'` in the data, reagents, pages, docs).
-- Edit the display name here only: grimoire page titles, labels, reagent headings and the index all read this table.
Registry.SCHOOL_INFO = {
  pyromancer = { name = 'Pyromancy',   resource = 'Mana',   blurb = 'Fire and flame.' },
  sanguine   = { name = 'Necromancy',  resource = 'Health', blurb = 'Blood and bone.' },
  allure     = { name = 'Illusion',    resource = 'Mana',   blurb = 'Mind and shadow.' },
  tempest    = { name = 'Storm',       resource = 'Energy', blurb = 'Lightning and motion.' },
  hedge      = { name = 'Conjuration', resource = 'Mana',   blurb = 'Everyday workings.' },
  trinity    = { name = 'Trinity',     resource = 'All',    blurb = 'The three-cost school.' },
}
function Registry.school_name(id)
  local info = Registry.SCHOOL_INFO[id]
  if info and info.name then return info.name end
  return tostring(id or '')
end
Registry.SPELLS = {
  fireball = {
    id = 'fireball',
    name = 'Fireball',
    blurb = 'A bolt of flame that burns what it touches.',
    school = 'pyromancer',
    cost = { resource = 'mana', amount = 10 }, -- cost model not enforced yet (§7.1)
    -- v0.30 (user): release cast gate is animation-based again + the projectile spells are BURST-FIRE: one cast
    -- (one attack animation) releases `count` bolts at `intervalTicks` (10 Hz ticks) with a tight jitter so the
    -- rate of fire stays lively without click-spam. Tune count/interval/jitter here.
    burst = { count = 3, intervalTicks = 1, jitterDeg = 1.5, pitchJitterDeg = 1.0 },
    -- game assets (Host binding values live in the spell def for now)
    projectileAsset = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Projectiles/Presets/BP_Projectile_Fireball',
    hitMeshAsset = '/Game/EasySurvivalRPG/Meshes/Misc/SM_FireBall_001.SM_FireBall_001',
    -- flight / visuals
    speed = 1800.0,        -- cm/s straight along the aim
    visualScale = 0.7,     -- v1.21: flame card cut down (1.7) so the round SM_FireBall_001 mesh reads as the sphere
    hitMeshScale = 0.6,    -- v1.21: round fireball mesh scaled up (was 0.25 — tiny)
    ttlSeconds = 3,        -- stray-fireball lifetime
    aimDistance = 2500.0,  -- aim point along the camera ray (cm) — where the crosshair points
    gravityScale = 0.0,
    -- v1.21: smoke trail like the firebomb/meteors
    smokeTrailAsset = '/Game/Viking_Village/VFXUpdate/Niagara/NS_ChimneySmoke_02',
    smokeTrailScale = 0.7,
    -- v1.26 status effect pilot (MAGIC.md §11.9): BURN damage-over-time on hit (Lua-owned statuses.lua)
    burn = { durationSec = 3.0, tickSec = 1.0, damage = 3.0, maxStacks = 3 },
    -- muzzle offsets (cm): hand socket, body-centre fallback
    muzzle = { handFwd = 12.0, handUp = 2.0, bodyFwd = 70.0, bodyUp = 20.0 },
    -- cast gate (tuned from in-game traces; MAGIC.md §6.2): left hand reaches out; +8..+26 rest, +62..+70 out
    -- turnMaxSpeed: turn toward the aim at full speed while ~standing still (moving/dodging uses the game's own facing)
    -- v1.151/v1.152: while backpedaling (velocity opposite the aim) the aim-turn stays on below turnBackpedalMaxSpeed
    -- (rolls/dodges are faster than this); dot threshold: velocity must point at least ~102° away from the aim yaw.
    -- v1.152 (user: backpedal-cast facing still needs to increase): backpedal turn rate 1400 deg/s (normal 900),
    -- max speed 600 -> 700, dot threshold -0.3 -> -0.2
    -- v0.31 (user: pressing movement while casting makes the cast animation face sideways): while a cast is
    -- active (armed or hand still out) the aim-turn now also runs for any other movement (strafe/forward) at
    -- turnLockRate up to turnLockMaxSpeed (dodge/roll bursts are faster and keep the game's facing).
    cast = { hand = 'hand_l', reachOn = 45.0, reachOff = 32.0, wantedTtlTicks = 200, turnRate = 900.0, turnMaxSpeed = 40.0,
             turnBackpedalMaxSpeed = 700.0, turnBackpedalMinDot = -0.2, turnBackpedalRate = 1400.0,
             turnLockRate = 1800.0, turnLockMaxSpeed = 1000.0 },
  },
  meteor = {
    id = 'meteor',
    name = 'Meteor Shower',
    blurb = 'A shower of meteors called down on the aim point.',
    school = 'pyromancer',
    cost = { resource = 'mana', amount = 45 }, -- cost model not enforced yet (§7.1)
    projectileAsset = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Projectiles/Presets/BP_Projectile_Fireball',
    hitMeshAsset = '/Game/EasySurvivalRPG/Meshes/Misc/SM_FireBall_001.SM_FireBall_001',
    speed = 2600.0,        -- base fall speed (cm/s) of each meteor (shower.speedMin/Max override)
    visualScale = 1.6,     -- flame head size (smaller than before — the trail now sells the meteor look)
    hitMeshScale = 0.3,
    ttlSeconds = 5,        -- signed as os.time() (integer seconds) -> keep >= fall time + 1
    aimDistance = 2500.0,
    gravityScale = 0.0,
    -- v1.26 status pilot: heavier burn on a direct meteor hit (4 dmg/tick x 3 s, up to 3 stacks)
    burn = { durationSec = 4.0, tickSec = 1.0, damage = 4.0, maxStacks = 3 },
    muzzle = { handFwd = 12.0, handUp = 2.0, bodyFwd = 70.0, bodyUp = 20.0 },
    cast = { hand = 'hand_l', reachOn = 45.0, reachOff = 32.0, wantedTtlTicks = 200, turnRate = 900.0, turnMaxSpeed = 40.0 },
    -- Meteor Shower (v1.13 look pass 4 — flaming rock core): each meteor is a visible Rock_Pack rock mesh
    -- (attached StaticMeshComponent, NoCollision) with a small flame head around it + a smoke trail behind.
    -- The ribbon fire trail (NS_Trail_Fire / NS_ArrowTrail) is off: it read as a glowing snake / didn't help.
    -- Tilted shower axis (parallel diagonal rain), scatter disk around traced aim, 9 + 1 finale.
    -- Cost: 10 tiny static meshes (one shared rock mesh per meteor, a few k tris) + 10 smoke systems; no lights.
    shower = {
      count = 9,              -- main meteors
      radius = 650.0,         -- landing scatter radius around the target point (cm)
      height = 2000.0,        -- spawn height above the landing point (cm)
      heightJitter = 400.0,   -- random extra height per meteor (cm)
      tiltDeg = 24.0,         -- shower axis: angle from vertical (0 = straight down)
      tiltYawDeg = 35.0,      -- compass direction the meteors travel toward (degrees)
      tiltJitterDeg = 6.0,    -- per-meteor fan spread around tiltDeg
      yawJitterDeg = 10.0,    -- per-meteor fan spread around tiltYawDeg
      scaleMin = 1.5,         -- flame head world scale per meteor (v1.15: bumped from 1.0-1.3)
      scaleMax = 2.0,
      speedMin = 2600.0,      -- fall speed range (cm/s)
      speedMax = 3300.0,
      startDelayTicks = 5,    -- ticks (10 Hz) after the cast release before the first meteor
      staggerTicks = 2,       -- ticks between meteors (~0.2 s; same density as v1.7)
      traceDistance = 9000.0, -- camera-ray line trace max distance (cm); fallback = fixed aimDistance point
      -- v1.14 (ribbon + heavy smoke, after the rock-core attempts never rendered): previous NS_Trail_Fire
      -- ribbon re-enabled, slightly thinner, with heavier smoke meant to wrap/mask the ribbon's snake look
      trailAsset = '/Game/Vefects/Trails/Shared/Particles/NS_Trail_Fire',
      trailScale = 0.5,       -- v1.16: dialled back from 0.7 (less overdraw, thinner ribbon -> smoke masks it better)
      trailScaleFinale = 0.8,
      -- smoke trail (continuous smoke emitter attached to each meteor -> heavy plume wraps/masks the ribbon)
      smokeTrailAsset = '/Game/Viking_Village/VFXUpdate/Niagara/NS_ChimneySmoke_02',
      smokeTrailScale = 1.8,
      smokeTrailScaleFinale = 2.4,
      -- flaming rock core DISABLED (v1.13c: attach logs OK but no rock ever rendered; see STATUS)
      coreMeshes = nil,
      coreSizeMin = 55.0,
      coreSizeMax = 95.0,
      coreSizeFinale = 150.0,
      -- one capstone meteor at the centre, after the main volley
      finale = { count = 1, delayTicks = 2, scale = 2.6, speed = 3600.0, height = 2400.0, radius = 0.0 },
    },
  },
  firebomb = {
    id = 'firebomb', -- id stays 'firebomb' (code/patch/sigil row); display name v1.101: "Fan of Flames"
    name = 'Fan of Flames',
    blurb = 'Five fireballs fanned out from the hand.',
    school = 'pyromancer',
    cost = { resource = 'mana', amount = 20 }, -- cost model not enforced yet (§7.1)
    projectileAsset = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Projectiles/Presets/BP_Projectile_Fireball',
    hitMeshAsset = '/Game/EasySurvivalRPG/Meshes/Misc/SM_FireBall_001.SM_FireBall_001',
    -- v1.24: straight-line fireball VARIANT (the lob kept tunnelling through terrain); heavier + slower + harder hit
    speed = 1400.0,        -- heavier/slower than Fireball (1800)
    visualScale = 0.5,     -- small flame card; the round SM_FireBall_001 mesh is the visible body
    hitMeshScale = 1.0,    -- big round fireball hit sphere (50 cm radius)
    baseDamage = 45.0,     -- override for the projectile's BaseDamage (fireball base is ~23; gear adds on top)
    ttlSeconds = 4,
    aimDistance = 2500.0,
    gravityScale = 0.0,    -- straight flight like Fireball (no lob)
    smokeTrailAsset = '/Game/Viking_Village/VFXUpdate/Niagara/NS_ChimneySmoke_02',
    smokeTrailScale = 0.9,
    -- v1.26 status pilot: each pellet hit adds a short low burn stack (5 pellets -> 5 stacks max, 1.5 dmg/tick)
    burn = { durationSec = 2.0, tickSec = 1.0, damage = 1.5, maxStacks = 5 },
    muzzle = { handFwd = 30.0, handUp = 20.0, bodyFwd = 70.0, bodyUp = 20.0 },
    cast = { hand = 'hand_l', reachOn = 45.0, reachOff = 32.0, wantedTtlTicks = 200, turnRate = 900.0, turnMaxSpeed = 40.0 },
    -- v1.25 scatter shot: one cast = `count` fireballs fanned out horizontally from the hand (random jitter).
    -- Each pellet uses the scatter overrides below; 5 x 18 dmg = up to 90 at point-blank, falls off with range.
    scatter = {
      count = 5,
      spreadDeg = 22.0,      -- total fan width left-to-right
      jitterDeg = 2.5,       -- random yaw jitter per pellet
      pitchJitterDeg = 1.5,  -- random pitch jitter per pellet
      visualScale = 0.65,    -- pellet flame card
      hitMeshScale = 0.45,   -- pellet round mesh / hit radius (~22.5 cm)
      baseDamage = 18.0,     -- per pellet
      smokeTrailScale = 0.55,
    },
  },
  sanguine_lance = {
    id = 'sanguine_lance',
    name = 'Drain Life', -- renamed from "Sanguine Lance" 2026-12-27 (display only; id stays sanguine_lance)
    blurb = 'A blood bolt that drains the target and mends the caster.',
    school = 'sanguine',
    cost = { resource = 'health', amount = 15 }, -- cost model not enforced yet (§7.1)
    burst = { count = 3, intervalTicks = 1, jitterDeg = 1.5, pitchJitterDeg = 1.0 }, -- v0.30 burst-fire
    -- v1.27 rough: fast bolt on the proven straight-line fireball path (same assets until custom VFX);
    -- light direct hit, the BLEED does the rest (and heals the caster)
    projectileAsset = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Projectiles/Presets/BP_Projectile_Fireball',
    hitMeshAsset = '/Game/EasySurvivalRPG/Meshes/Misc/SM_FireBall_001.SM_FireBall_001',
    speed = 2600.0,        -- fast bolt (Fireball 1800)
    visualScale = 0.45,    -- small flame card
    hitMeshScale = 0.3,    -- small round bolt (~15 cm radius)
    baseDamage = 14.0,     -- lighter direct hit than Fireball (~23)
    ttlSeconds = 2.5,
    aimDistance = 2500.0,
    gravityScale = 0.0,
    muzzle = { handFwd = 20.0, handUp = 10.0, bodyFwd = 70.0, bodyUp = 20.0 },
    cast = { hand = 'hand_l', reachOn = 45.0, reachOff = 32.0, wantedTtlTicks = 200, turnRate = 900.0, turnMaxSpeed = 40.0 },
    -- v1.27 Sanguine status: BLEED — damage over time that heals the caster a fraction (lifesteal)
    bleed = { durationSec = 4.0, tickSec = 1.0, damage = 3.0, maxStacks = 3, healFrac = 0.5 },
    -- v1.34: blood impact instead of the fireball's fire explosion — empty hitVfx list clears the six fire
    -- hit-particle props and spawns nothing extra: the game's own damage system already shows the blood
    -- spatter on creatures (seen on the Storm Bolt test, 2026-12-26)
    hitVfx = {},
    -- v1.35/1.37: flying blood bolt instead of the fireball look — v1.35 swapped the stock flame particle's
    -- template to P_Blood_Trail (called OK, rendered nothing); v1.37 hides the flame card + round fireball
    -- mesh and attaches the blood particles directly: NS_Blood_Splash_Hit (Niagara trail) + P_Blood_Trail
    -- (Cascade, SpawnEmitterAttached). Body stays hidden only if something actually attached.
    particleAsset = '/Game/Blood_Weapon_Spell_VFX/VFX/Blood_Weapon_Trail/P_Blood_Trail',
    particleScale = 1.0,
    trailAsset = '/Game/Blood_Weapon_Spell_VFX/VFX/Blood_Weapon_Trail/NS_Blood_Splash_Hit',
    trailScale = 1.0,
    hideFlame = true,
    hideBody = true,
  },
  frost_snare = {
    id = 'frost_snare',
    name = 'Frost Bolt', -- renamed from "Frost Snare" 2026-12-27 (display only; id stays frost_snare)
    blurb = 'A freezing bolt that slows the target in its tracks.',
    school = 'allure',
    cost = { resource = 'mana', amount = 15 }, -- cost model not enforced yet (§7.1)
    burst = { count = 3, intervalTicks = 1, jitterDeg = 1.5, pitchJitterDeg = 1.0 }, -- v0.30 burst-fire
    -- v1.28 rough: light icy bolt on the proven straight-line fireball path; the SLOW is the point
    projectileAsset = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Projectiles/Presets/BP_Projectile_Fireball',
    hitMeshAsset = '/Game/EasySurvivalRPG/Meshes/Misc/SM_FireBall_001.SM_FireBall_001',
    speed = 1700.0,
    visualScale = 0.4,     -- small flame card (placeholder look until custom VFX)
    hitMeshScale = 0.35,
    baseDamage = 8.0,      -- light direct hit
    ttlSeconds = 2.5,
    aimDistance = 2500.0,
    gravityScale = 0.0,
    -- v1.28: stock ice trail (MythicalAttackTrail NS_Ice) marks the frost bolt
    trailAsset = '/Game/MythicalAttackTrail/Niagara/Trail/NS_Ice',
    trailScale = 1.1,
    -- v1.31/1.32: no stock ice explosion exists -> drop the fireball's fire hit particles and spawn a stock
    -- snow-burst Niagara at the impact point instead (NS_Snow_Land lives in the FootStepSystem plugin:
    -- /FootStepSystem/Footsteps/...; fallback = portal sparks NS_Sparks_06); hide the orange flame card on the bolt
    hitVfx = {
      { scale = 3.0, ttl = 2.0, assets = {
        '/FootStepSystem/Footsteps/Niagara/FootstepEffect/Snow/NS_Snow_Land',
        '/Game/AdvancedPortalsSystemVFX/VFX/Sparks/NS_Sparks_06',
      } },
    },
    hideFlame = true,
    muzzle = { handFwd = 20.0, handUp = 10.0, bodyFwd = 70.0, bodyUp = 20.0 },
    cast = { hand = 'hand_l', reachOn = 45.0, reachOff = 32.0, wantedTtlTicks = 200, turnRate = 900.0, turnMaxSpeed = 40.0 },
    -- v1.28 Allure status: FROST — target MaxWalkSpeed x slowFactor for durationSec, restored on expiry
    frost = { durationSec = 3.0, slowFactor = 0.4 },
  },
  storm_bolt = {
    id = 'storm_bolt',
    name = 'Storm Bolt',
    blurb = 'A crackling bolt that staggers the target and sets off Burn.',
    school = 'tempest',
    cost = { resource = 'energy', amount = 15 }, -- cost model not enforced yet (§7.1)
    burst = { count = 3, intervalTicks = 1, jitterDeg = 2.0, pitchJitterDeg = 1.5 }, -- v0.30 burst-fire
    -- v1.33 rough: fast Tempest bolt on the proven straight-line fireball path (same assets until custom VFX);
    -- light hit, the SHOCK is the point: brief stagger + detonates Burn (remaining burn paid instantly)
    projectileAsset = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Projectiles/Presets/BP_Projectile_Fireball',
    hitMeshAsset = '/Game/EasySurvivalRPG/Meshes/Misc/SM_FireBall_001.SM_FireBall_001',
    speed = 3200.0,        -- fastest bolt yet (Fireball 1800, Drain Life 2600)
    visualScale = 0.4,
    hitMeshScale = 0.3,
    baseDamage = 10.0,
    ttlSeconds = 2.0,
    aimDistance = 2500.0,
    gravityScale = 0.0,
    hideFlame = true,      -- no orange flame card; the lightning burst at impact sells it
    muzzle = { handFwd = 20.0, handUp = 10.0, bodyFwd = 70.0, bodyUp = 20.0 },
    cast = { hand = 'hand_l', reachOn = 45.0, reachOff = 32.0, wantedTtlTicks = 200, turnRate = 900.0, turnMaxSpeed = 40.0 },
    -- v1.33 Tempest status: SHOCK — stagger (MaxWalkSpeed 0 for 0.6 s) + detonates Burn
    shock = { durationSec = 0.6, slowFactor = 0.0, detonateBurn = true },
    -- v1.33/1.39 lightning burst at the impact point: first candidate that loads wins (Cascade or Niagara
    -- auto-detected; Cascade spawn via GameplayStatics:SpawnEmitterAtLocation verified v1.36). GoodFX
    -- PS_GFXLU (Cascade) = chosen look ("a nice lightning strike from above"). REJECTED v1.38:
    -- /Game/UltraDynamicSky/Particles/Lightning_Strike loads + spawns but is just a huge sky light flash
    -- over a very large area - not usable as an impact VFX (maybe an ambient Thunderclap flash later).
    hitVfx = {
      { scale = 1.0, ttl = 2.0, assets = {
        '/Game/GoodFXLevelUp/FX/Particles/PS_GFXLU_Lightning',
        '/Game/AdvancedPortalsSystemVFX/VFX/Sparks/NS_Sparks_06',
      } },
    },
  },
  -- v1.89 — Reanimate (Necromancy / Bone, sub-school: Bone): raises the last enemy your magic struck, if dead,
  -- as a TEMPORARY ally through the game's own servant system (raise.lua: AC_ServantHandler on the player
  -- controller). Not a projectile: no speed/projectile fields. Creature types without a servant class simply
  -- refuse (message, no cost). Values below are first-pass placeholders (duration / how many at once).
  reanimate = {
    id = 'reanimate',
    name = 'Reanimate',
    blurb = 'Calls the fallen back as a temporary servant bound in blood and bone.',
    school = 'sanguine',
    cost = { resource = 'health', amount = 20 }, -- cost model not enforced yet (§7.1)
    kind = 'raise',
    -- v1.93: no separate maxActive - the game's servant cap (Base.MaxServants: 1 + 1 per servant accessory)
    -- decides how many allies (own followers + raised dead) you can hold; a new raise at a full cap releases
    -- our oldest raised dead first (chain raising), never the player's own followers.
    raise = { durationSec = 30.0 },
  },
  -- v0.1 release: Tentacle Bloom — spawns the game's own BP_TentacleFlower at the aim point (tentacle.lua).
  -- Not a projectile: no speed/projectile fields. 10 s cooldown / max 3 alive (the verified F2 dev probe).
  tentacle = {
    id = 'tentacle',
    name = 'Tentacle Bloom',
    blurb = 'Calls a tentacle flower out of the ground where you aim.',
    school = 'hedge',
    cost = { resource = 'mana', amount = 20 },
    kind = 'tentacle',
    cooldownTicks = 100, -- 10 s at the 10 Hz tick
    maxAlive = 3,
  },
  -- v0.10: Flight — self-flight through CharacterMovement MOVE_Flying (probe-verified 2026-12-28: the mode
  -- sticks, W + camera pitch flies, the character keeps its staff locomotion). Short utility, NOT a dragon
  -- replacement: timed flight, cast again to land, cooldown after it ends, StopMovementImmediately on end.
  flight = {
    id = 'flight',
    name = 'Flight',
    blurb = 'Ride the wind for a short time. Hold W and look up or down to climb or dive.',
    school = 'tempest',
    cost = { resource = 'energy', amount = 0 },
    kind = 'flight',
    durationSec = 30.0, -- 30 s flight
    cooldownSec = 20.0, -- v0.22: 20 s cooldown (was 10 for testing). Flight does NOT attack while airborne and
                        -- has no adult scene — the dragon mount stays the endgame unlock (also for its scene).
    -- v0.16 (user): flight speed = the character's CURRENT move speed incl. bonuses (CharacterMovement walking
    -- MaxWalkSpeed / GetMaxSpeed, re-synced once a second while flying); speedMult scales it, flySpeed = fallback
    -- if the speed can't be read.
    matchMoveSpeed = true,
    speedMult = 1.0,
    sprintMult = 1.6, -- v0.17: holding LeftShift (IA_PlayerSprint) while flying multiplies fly speed by this
    -- v0.21 (user: the normal staff stance/"standing with staff" looks better than the calm idle montage, and
    -- the dragon rider pose was too exaggerated): NO hover pose montage — flight uses the normal staff
    -- locomotion (hover + sprint; speed sells the flight). Set a montage path here to re-enable a pose overlay
    -- (the blend trick: play montage on take-off, AnimInstance:Montage_Stop(0.35) on sprint → staff locomotion).
    poseMontage = false,
    flySpeed = 1000.0,
  },
  -- v0.34: Charm — Allure / Illusion. Charms a LIVING creature at your aim into a temporary ally through the
  -- game's own servant system (charm.lua, same verified sequence as Raise the Dead); works on the creature
  -- families that have a servant class (werewolf, satyr, minotaur, ...). Not a projectile. 30 s duration.
  -- removeOriginal: after the game spawns the servant, destroy the original hostile creature.
  charm = {
    id = 'charm',
    name = 'Charm',
    blurb = 'Charms a living creature at your aim to fight at your side for 30 seconds.',
    school = 'allure',
    cost = { resource = 'mana', amount = 20 }, -- cost model not enforced yet
    kind = 'charm',
    charm = { durationSec = 30.0, removeOriginal = true },
  },
}
-- dev / display order for the spell list (F6 dev cycle in main.lua walks this)
-- v1.36: the two spells tested back to back are adjacent in the cycle — F6: 1 Fireball -> 2 Storm Bolt
-- (Storm Bolt right after Fireball: burn + detonation pair) -> 3 Sanguine Lance -> 4 Frost Snare -> 5 Firebomb
-- -> 6 Meteor Shower -> catalyst default (fresh launch / no F6 = catalyst default = Fireball with Staff of Fireball)
-- v1.89: + reanimate (7th in the F6 cycle; Ctrl+F1..F6 still pick indices 1..6)
Registry.SPELL_ORDER = { 'fireball', 'storm_bolt', 'sanguine_lance', 'frost_snare', 'firebomb', 'meteor', 'reanimate' }
-- ---------------------------------------------------------------------------
-- v1.79: ONE STAFF PER SCHOOL (MAGIC.md §11.3). Rows are DT_Items rows added by
-- runtime/WiEditorPatch/wi_patch.json (clones of the game's crystal staff; Workbench-crafted).
--   row                 school       signature spell (catalyst; dev fallback + cards/aura colour)
-- v1.104 (item-in-hand model): a staff in hand = STAFF MODE — mesh VISIBLE with its school aura,
-- LEFT-CLICK = staff strike (strike.lua). Casting is done with a SIGIL item equipped instead (below).
-- ---------------------------------------------------------------------------
Registry.STAFFS = {
  { row = 'PyromancyStaff',   school = 'pyromancer', spell = 'fireball',       name = 'Pyromancy Staff' },
  { row = 'NecromancyStaff',  school = 'sanguine',   spell = 'sanguine_lance', name = 'Necromancy Staff' },
  { row = 'IllusionStaff',    school = 'allure',     spell = 'frost_snare',    name = 'Illusion Staff' },
  { row = 'StormStaff',       school = 'tempest',    spell = 'storm_bolt',     name = 'Storm Staff' },
  { row = 'ConjurationStaff', school = 'hedge',      spell = nil,              name = 'Conjuration Staff' },
  { row = 'TrinityStaff',     school = 'trinity',    spell = nil,              name = 'Trinity Staff' },
  -- v0.1 release kit: the two adult staffs (rows in wi_release_patch.json). Release cast model: a staff in
  -- hand casts its spell on LEFT-CLICK.
  { row = 'StaffTentacle',    school = 'hedge',      spell = 'tentacle',       name = 'Staff of the Tentacle' },
  { row = 'StaffGrave',       school = 'sanguine',   spell = 'reanimate',      name = 'Staff of the Grave' },
  { row = 'StaffFlight',      school = 'tempest',    spell = 'flight',         name = 'Staff of Flight' }, -- v0.10 display "Flight"
  { row = 'StaffCharm',       school = 'allure',     spell = 'charm',          name = 'Charm' }, -- v0.34 Charm spell
}
Registry.STAFF_BY_ROW = {}      -- row -> staff record (school, name, signature spell)
Registry.CATALYSTS = {}         -- DT_Items catalyst rows (staff rows; dev fallback cast) -> spell id
Registry.HIDE_MESH_ROWS = {}    -- held rows whose mesh is hidden while equipped (bare-handed cast look; MAGIC.md P6)
for _, st in ipairs(Registry.STAFFS) do
  Registry.STAFF_BY_ROW[st.row] = st
  if st.spell then Registry.CATALYSTS[st.row] = st.spell end
end
-- release v0.2 (user idea): every casting item is presented as a SPELL, not a staff — its held/stowed item
-- mesh is hidden (open-hand casting look, same as the lab's sigils). Row names still say "Staff…" internally;
-- drop one on the ground to see the staff mesh (the dropped pickup uses the item's Drop mesh).
for row in pairs(Registry.CATALYSTS) do Registry.HIDE_MESH_ROWS[row] = true end
-- function staff_for_school(school) -> staff record (or nil)
function Registry.staff_for_school(school)
  for _, st in ipairs(Registry.STAFFS) do
    if st.school == school then return st end
  end
  return nil
end
-- v1.97: HOTBAR SIGILS. Sigil rows are DT_Items rows added by wi_patch.json (clones of Collectible_Deck:
-- tags Usable + Stance.MagicUse, UseAbilityClass = BP_Ability_Base_C no-op — `Registry.SIGILS[row] = spell id`).
-- v1.104 (item-in-hand model, user design): a sigil is an ordinary item you equip — selecting its hotbar slot
-- equips the sigil (the game unequips the staff by itself). Equipped sigil = CAST MODE: its mesh is hidden
-- (HIDE_MESH_ROWS below = bare-handed cast look), a hand glow plays in the spell's colour (stafffx.lua) and
-- LEFT-CLICK casts the sigil's spell (cast_controller.lua -> castSpell = Registry.SIGILS[row]).
-- Equipping the staff again = STAFF MODE (visible staff, LEFT-CLICK = staff strike). Progression (crafting)
-- is what gates which sigils a player can get (recipes planned), not a staff-in-hand school check.
Registry.SIGILS = {
  SigilFireball = 'fireball',
  SigilStormBolt = 'storm_bolt',
  SigilSanguineLance = 'sanguine_lance',
  SigilFrostSnare = 'frost_snare',
  SigilFirebomb = 'firebomb',
  SigilMeteorShower = 'meteor',
  SigilReanimate = 'reanimate',
}
-- v1.104: sigil rows hide their mesh while equipped (bare-handed casting look); staffs stay visible in hand.
for row in pairs(Registry.SIGILS) do Registry.HIDE_MESH_ROWS[row] = true end
-- sigil row for a spell id (nil if that spell has no sigil yet)
function Registry.sigil_for_spell(spellId)
  for row, sid in pairs(Registry.SIGILS) do
    if sid == spellId then return row end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- v1.153: GRAVEROBBER — weapon proc config (graverobber.lua). Weapon_Graverobber is a DT_Items row added by
-- wi_patch.json (clone of Weapon_BlackSteelGreatsword, Stormbringer-style stats, Workbench recipe): when the
-- player kills a character with it equipped, `chance` roll -> auto-casts Raise Dead (raise.lua) on the slain
-- enemy after `delayTicks` (10 Hz ticks; lets the downed state become dead). Rough first pass, tune freely.
-- ---------------------------------------------------------------------------
Registry.GRAVEROBBER = {
  row = 'Weapon_Graverobber',
  chance = 0.25,
  delayTicks = 3,
  timeoutTicks = 30,
}
-- v0.23 DEV PROBE (not a shipped feature): attach the held item actor to a character socket (probe_attach.lua,
-- F4). socket = attach name on player.Mesh ('pelvis', 'cosmetic', 'head', ...); offsets are relative to the socket.
Registry.PROBE_ATTACH = {
  socket = 'pelvis',
  x = 0.0, y = 0.0, z = 0.0,          -- socket-local extra offset
  forward = 20.0, right = 0.0, up = 0.0, -- v0.27: world-space offset along character facing/right/up (cm); 30 was "a little too far in front" -> 20
  pitch = 180.0, yaw = 0.0, roll = 0.0, -- v0.24: default 180 flip (item is upside down in the hand socket)
  scale = 1.0,
}
-- v1.153c: weapon light presets read by stafffx.lua (Graverobber = sickly grave-green glow while in hand)
Registry.WEAPON_LIGHTS = {
  Weapon_Graverobber = { r = 0.40, g = 0.90, b = 0.55, intensity = 2.5, radius = 300 },
}

-- ---------------------------------------------------------------------------
-- v1.70: magic-only reagents + the grimoire's Inscribe recipes (MAGIC.md §11.10)
--   The reagent rows are added to DT_Items by wi_patch.json (patched in, never in the base table):
--   each clones an existing component row (icon/mesh/stack) and overrides name/description/tags.
--   Inscribe (craft.lua): for the reagent page the reader is on, the book checks the ingredients with the
--   container's own CheckRequiredItems, takes them with RemoveRequiredItems and gives the result with
--   Give Item No Servant. Ingredients are ordinary gatherable materials; the reagents are only ever
--   produced and consumed by the book.
-- ---------------------------------------------------------------------------
Registry.REAGENT_ORDER = { 'ember_dust', 'crimson_ichor', 'frostcap', 'storm_shard', 'prismatic_dust' }
Registry.REAGENTS = {
  ember_dust = {
    id = 'ember_dust', name = 'Ember Dust', school = 'pyromancer', row = 'Component_EmberDust',
    desc = 'Pyromancy reagent. Warm embers ground fine; the spark of every fire spell.',
    need = {
      { row = 'Component_Coal', label = 'Coal', amount = 1 },
      { row = 'Component_Brimstone', label = 'Brimstone', amount = 1 },
    },
  },
  crimson_ichor = {
    id = 'crimson_ichor', name = 'Crimson Ichor', school = 'sanguine', row = 'Component_CrimsonIchor',
    desc = 'Necromancy reagent. Living blood that never clots; it answers a bleeding wound.',
    need = {
      { row = 'Component_RedFlowers', label = 'Red Flowers', amount = 1 },
      { row = 'Component_Dragonscales', label = 'Dragonscales', amount = 1 },
    },
  },
  frostcap = {
    id = 'frostcap', name = 'Frostcap', school = 'allure', row = 'Component_Frostcap',
    desc = 'Illusion reagent. A pale mushroom that chills the fingertips.',
    need = {
      { row = 'Component_BlueFlowers', label = 'Blue Flowers', amount = 1 },
      { row = 'Component_Mushroom', label = 'Mushroom', amount = 1 },
    },
  },
  storm_shard = {
    id = 'storm_shard', name = 'Storm Shard', school = 'tempest', row = 'Component_StormShard',
    desc = 'Storm reagent. A splinter of charged crystal that hums before a storm.',
    need = {
      { row = 'Component_Copper', label = 'Copper', amount = 1 },
      { row = 'Component_Coal', label = 'Coal', amount = 1 },
    },
  },
  prismatic_dust = {
    id = 'prismatic_dust', name = 'Prismatic Dust', school = 'trinity', row = 'Component_PrismaticDust',
    desc = 'Trinity reagent. Ground light that shifts colour as you look at it.',
    need = {
      { row = 'Component_EmberDust', label = 'Ember Dust', amount = 1 },
      { row = 'Component_CrimsonIchor', label = 'Crimson Ichor', amount = 1 },
      { row = 'Component_StormShard', label = 'Storm Shard', amount = 1 },
    },
  },
}

-- ---------------------------------------------------------------------------
-- v1.74: grimoire page UNLOCKS - our own progression only (never the game's collectible pages).
--   Key = page index in the book (1 The Grimoire; 2-5 school pages in SCHOOLS_ORDER order
--   = II Pyromancer, III Sanguine, IV Allure, V Tempest; 6-10 reagent pages in REAGENT_ORDER
--   = VI Ember Dust, VII Crimson Ichor, VIII Frostcap, IX Storm Shard, X Prismatic Dust; 11 The Road Ahead).
--   Value = nil (always unlocked) or { owns = '<row>' } / { any = { rows } }: unlocked while the player
--   holds at least one of those items (items persist in the game save, so progress carries over).
--   Initial chain (tweak freely as content grows):
--     start: I The Grimoire, II Pyromancer, VI Ember Dust (Ember Dust recipe)
--     hold Ember Dust  -> V Tempest + IX Storm Shard
--     hold Storm Shard -> III Sanguine + VII Crimson Ichor
--     hold Crimson Ichor -> IV Allure + VIII Frostcap
--     hold Frostcap    -> X Prismatic Dust
--     hold any reagent -> XI The Road Ahead
-- ---------------------------------------------------------------------------
Registry.PAGE_UNLOCK = {
  [5] = { owns = 'Component_EmberDust' },
  [9] = { owns = 'Component_EmberDust' },
  [3] = { owns = 'Component_StormShard' },
  [7] = { owns = 'Component_StormShard' },
  [4] = { owns = 'Component_CrimsonIchor' },
  [8] = { owns = 'Component_CrimsonIchor' },
  [10] = { owns = 'Component_Frostcap' },
  [11] = { any = { 'Component_EmberDust', 'Component_StormShard', 'Component_CrimsonIchor', 'Component_Frostcap', 'Component_PrismaticDust' } },
  -- v1.118: the sigil inscription pages (XII-XIV) open once the school's reagent is known
  [12] = { owns = 'Component_EmberDust' },
  [13] = { owns = 'Component_EmberDust' },
  [14] = { owns = 'Component_EmberDust' },
}

-- v1.118: SIGIL INSCRIPTION recipes (the grimoire is also where spells are learned: a sigil page + Ctrl+Insert).
--   Each recipe: id (page_recipe key), name (page title), row (sigil item given), spell (Registry.SPELLS id),
--   staffRow/staffName (the school staff that must be CARRIED — backpack/hotbar/equipment — never consumed),
--   need = reagents consumed. Pyromancy first (one page per Pyromancy spell, after The Road Ahead -> pages XII-XIV).
Registry.SIGIL_RECIPE_ORDER = { 'sigil_fireball', 'sigil_fan', 'sigil_meteor' }
Registry.SIGIL_RECIPES = {
  sigil_fireball = {
    id = 'sigil_fireball', name = 'Fireball Sigil', row = 'SigilFireball', spell = 'fireball',
    staffRow = 'PyromancyStaff', staffName = 'Pyromancy Staff',
    need = { { row = 'Component_EmberDust', label = 'Ember Dust', amount = 1 } },
  },
  sigil_fan = {
    id = 'sigil_fan', name = 'Fan of Flames Sigil', row = 'SigilFirebomb', spell = 'firebomb',
    staffRow = 'PyromancyStaff', staffName = 'Pyromancy Staff',
    need = { { row = 'Component_EmberDust', label = 'Ember Dust', amount = 2 } },
  },
  sigil_meteor = {
    id = 'sigil_meteor', name = 'Meteor Shower Sigil', row = 'SigilMeteorShower', spell = 'meteor',
    staffRow = 'PyromancyStaff', staffName = 'Pyromancy Staff',
    need = { { row = 'Component_EmberDust', label = 'Ember Dust', amount = 3 } },
  },
}

-- v1.121: the Spell Deck is inscribed in the book too (page XV) — the hand-craft list path is retired (the
--   patch no longer adds Craft_* recipes; Stormbringer/Dawnbringer/staffs stay on their Workbench recipes).
--   Placeholder cost for now: Fiber x2 + Branch x2 (gatherable materials).
Registry.DECK_RECIPE = {
  id = 'spell_deck', name = 'Spell Deck', row = 'SpellDeck',
  need = {
    { row = 'Component_Fiber', label = 'Fiber', amount = 2 },
    { row = 'Component_Branch', label = 'Branch', amount = 2 },
  },
}

-- display title of grimoire page `idx` (mirrors the page order in book.lua build_pages)
function Registry.page_title(idx)
  if idx == 1 then return 'The Grimoire' end
  local sid = ({ 'pyromancer', 'sanguine', 'allure', 'tempest' })[idx - 1]
  if sid then return Registry.school_name(sid) end
  local rid = Registry.REAGENT_ORDER and Registry.REAGENT_ORDER[idx - 5]
  local rec = rid and Registry.REAGENTS and Registry.REAGENTS[rid]
  if rec then return rec.name end
  if idx == 11 then return 'The Road Ahead' end
  local srid = Registry.SIGIL_RECIPE_ORDER and Registry.SIGIL_RECIPE_ORDER[idx - 11]
  local srec = srid and Registry.SIGIL_RECIPES and Registry.SIGIL_RECIPES[srid]
  if srec then return srec.name end
  if idx == 15 and Registry.DECK_RECIPE then return Registry.DECK_RECIPE.name end
  return nil
end

-- v1.81 (testing): gating switch. false = every grimoire page is unlocked (PAGE_UNLOCK ignored) so all school /
-- reagent pages and the Inscribe actions can be tested without walking the reagent chain. Set true to re-enable.
Registry.GATING_ENABLED = false

-- true = page index `idx` is unlocked for the current player (no rule = always unlocked)
function Registry.page_has_requirements(idx)
  if not Registry.GATING_ENABLED then return true end
  local rule = Registry.PAGE_UNLOCK and Registry.PAGE_UNLOCK[idx]
  if rule == nil then return true end
  local Inv = WI.Inventory
  local player = WI.M and WI.M.player
  if not (Inv and Inv.count and player) then return true end -- no inventory info yet: don't hide pages
  local rows = {}
  if rule.owns then rows[#rows + 1] = rule.owns end
  for _, r in ipairs(rule.any or {}) do rows[#rows + 1] = r end
  for _, row in ipairs(rows) do
    local ok, n = pcall(Inv.count, player, row)
    if ok and (tonumber(n) or 0) > 0 then return true end
  end
  return false
end

function Registry.spell_for_catalyst(row)
  local id = row and Registry.CATALYSTS[row]
  return id and Registry.SPELLS[id] or nil
end
function Registry.spell_for_sigil(row)
  local id = row and Registry.SIGILS[row]
  return id and Registry.SPELLS[id] or nil
end

return Registry
