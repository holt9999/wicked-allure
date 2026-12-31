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
    damageMult = 2.0, -- v1.128-129 baseline damage (complaint: weak + direct spells should be similar): BP-computed ~23 -> ~46/bolt x3 = ~138 + burn
    burn = { durationSec = 3.0, tickSec = 1.0, damage = 5.0, maxStacks = 3 }, -- v1.128 burn 3 -> 5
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
    cast = { hand = 'hand_l', reachOn = 45.0, reachOff = 32.0, wantedTtlTicks = 200, turnRate = 450.0, turnMaxSpeed = 40.0,
             turnBackpedalMaxSpeed = 700.0, turnBackpedalMinDot = -0.2, turnBackpedalRate = 1400.0,
             turnLockRate = 1800.0, turnLockMaxSpeed = 1000.0,
             minIntervalSec = 0.9, -- v0.44: hard cast cadence cap (new cast can't start within 0.9 s of the last release)
             turnMaxAngle = 90.0, -- v0.45: don't pirouette the character on a click if the aim is more than 90 deg off
             faceGateDeg = 0.0, -- v0.48: DISABLED - the game faces the character toward movement keys and shots go to the crosshair (same as patched bows); 0 = no facing gate
             swingBufferSec = 0.3, -- v0.46: extra cooldown after the swing montage completes (hand back down)
             aimFace = true, -- v0.82: engine aim facing (bUseControllerRotationYaw=true while a spell is in hand; F7 toggles live)
             aimFaceMaxSpeed = 700.0 }, -- v0.82: aim facing skipped above this speed (dodge/roll bursts keep the roll facing)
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
    burn = { durationSec = 4.0, tickSec = 1.0, damage = 6.0, maxStacks = 3 }, -- v1.128 burn 4 -> 6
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
    baseDamage = 120.0,    -- v1.129 normalized single-hit baseline (~120 + burn)
    ttlSeconds = 4,
    aimDistance = 2500.0,
    gravityScale = 0.0,    -- straight flight like Fireball (no lob)
    smokeTrailAsset = '/Game/Viking_Village/VFXUpdate/Niagara/NS_ChimneySmoke_02',
    smokeTrailScale = 0.9,
    -- v1.26 status pilot: each pellet hit adds a short low burn stack (5 pellets -> 5 stacks max, 1.5 dmg/tick)
    burn = { durationSec = 2.0, tickSec = 1.0, damage = 2.5, maxStacks = 5 }, -- v1.128 burn 1.5 -> 2.5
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
      baseDamage = 26.0,     -- per pellet (v1.129 normalized: 5 x 26 = ~130)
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
    baseDamage = 44.0,     -- v1.129 normalized baseline (user: direct damage spells similar): ~44/bolt x3 = ~132
    ttlSeconds = 2.5,
    aimDistance = 2500.0,
    gravityScale = 0.0,
    muzzle = { handFwd = 20.0, handUp = 10.0, bodyFwd = 70.0, bodyUp = 20.0 },
    cast = { hand = 'hand_l', reachOn = 45.0, reachOff = 32.0, wantedTtlTicks = 200, turnRate = 900.0, turnMaxSpeed = 40.0 },
    -- v1.27 Sanguine status: BLEED — damage over time that heals the caster a fraction (lifesteal)
    bleed = { durationSec = 4.0, tickSec = 1.0, damage = 5.0, maxStacks = 3, healFrac = 0.5 }, -- v1.128 bleed 3 -> 5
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
    baseDamage = 40.0,     -- v1.129 normalized baseline: ~40/bolt x3 = ~120 (+ slow)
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
    baseDamage = 45.0, -- v1.129 normalized baseline: ~45/bolt x3 = ~135 (+ stun/detonate)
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
  -- v1.79: Charm — Allure / Illusion (charm.lua rewritten, FACTION-FLIP redesign): the target creature itself
  -- is charmed for 30 s — its own Faction bytes (E_Faction: Faction + GroupFaction) are flipped to Player(0)
  -- so GetAttitude/TargetIsEnemy turn it friendly to you and hostile to your enemies; restored on expiry
  -- (it turns on you again). No spawn/summon/servant token (v0.34-v0.91 summoned a servant substitute and
  -- respawned a fresh copy on expiry). Any living creature (no servant-bond list), cap 1, 10 s re-charm cooldown.
  charm = {
    id = 'charm',
    name = 'Charm',
    blurb = 'Charms a living creature at your aim to fight at your side for 30 seconds.',
    school = 'allure',
    cost = { resource = 'mana', amount = 20 }, -- cost model not enforced yet
    kind = 'charm',
    -- v1.79 FACTION-FLIP redesign (user 2026-12-30: "if you could simply flip the faction of a target creature
    -- without spawning a new one. that would be golden"): the target's own Faction byte -> Player (0) for
    -- durationSec; restored on expiry; no spawn/servant token. maxActive = how many can be charmed at once.
    -- v1.80 (user: "maybe clear aggro as part of the chain"): nudge chain every nudgeIntervalSec while charmed -
    -- ClearTarget+ClearThreat, then AssignTarget/ForceSetTarget/AlertLocation on the nearest Player-enemy
    -- within nudgeRadius of the charmed creature (when its current target is not already an enemy);
    -- statusLogSec = diagnostic status line cadence while charmed (current target, vs player, nearest peer).
    -- v1.81 (user 2026-12-30: "its already usable, lets get the kinks worked out, maybe lower cd so i can use it more"):
    -- recharmCooldownSec 10 -> 3 s (per-creature re-charm cooldown after expiry; no global cast cooldown).
    charm = { durationSec = 30.0, recharmCooldownSec = 3.0, maxActive = 1,
              nudgeIntervalSec = 1.0, nudgeRadius = 3000.0, statusLogSec = 2.0 },
  },
  -- v0.86 (user spell idea "return home"): teleports the caster back to their bed / respawn point
  -- (BP_PlayerController.RespawnPoint SaveGame transform, fallback a bed's GetRespawnTransform_BPI; return_home.lua).
  -- v0.87: away from home (dungeon / other area: no bed here near the respawn point) -> teleports to the area
  -- exit / level-transition doorway instead; walk through it, then cast again at home.
  return_home = {
    id = 'return_home',
    name = 'Return Home',
    blurb = 'Returns you to your bed at home. Away from home, takes you to the area exit.',
    school = 'tempest',
    cost = { resource = 'mana', amount = 25 }, -- cost model not enforced yet
    kind = 'return_home',
    return_home = { cooldownSec = 30.0, exitCooldownSec = 3.0, exitOffset = 180.0, bedNearRadius = 1500.0, preferRespawnBed = true, -- v1.64b: bed near RespawnPoint = home when any (multi-bed levels)
      -- v1.134 (user: 'might have to set coordinates manually from each dungeon'): optional per-level exit spots for the
      -- 'away from home' teleport. Key = level name (return_home logs `level=<name>`), value = { X=, Y=, Z= } capsule
      -- centre on the dungeon floor near the exit portal. If a level has an entry here it WINS over the computed
      -- portal rim spot (180 cm inside) - pin a spot only for levels where the rim spot misbehaves. Z may be omitted
      -- (manual X/Y from the dungeon HUD coords) -> a downward ground trace picks the floor.
      spotsByLevel = {}, -- e.g. hidden_crypt = { X = -2200.0, Y = -1553.0, Z = 111.0 },
    },
  },
  -- v1.62 (user 2026-12-29): Feast — Conjuration (hedge) support spell (feast.lua). Applies the game's own
  -- food buffs (Effect_DemonBurger + Effect_Deathbread, 35 min), fills hunger and clears Tired/Weary/Exhausted
  -- ONCE per buff window (CheckStatusEffectByID FoodHP/FoodEnergy; inside the 35-min window a cast only
  -- heals), plus a small burst heal on every cast: healPerLevel x Level skill (50/lvl to start). Heal stays
  -- its own spell for later. 60 s cooldown = heal cadence. VFX: stock rune + magic glow at the caster's feet.
  feast = {
    id = 'feast',
    name = 'Feast',
    blurb = 'A conjured feast: fills your hunger, clears weariness and grants the demon burger and deathbread buffs. Also heals a small burst.',
    school = 'hedge',
    cost = { resource = 'mana', amount = 20 }, -- cost model not enforced yet
    kind = 'feast',
    feast = {
      cooldownSec = 60.0,       -- cast cooldown (burst heal cadence; the feast itself repeats only when the buffs are gone)
      healPerLevel = 50.0,      -- burst heal = healPerLevel x Level skill (E_ActivitySkill 25 "Level")
      fallbackLevel = 1,        -- only used if the Level skill cannot be read
      buffDurationSec = 2100,   -- 35 min (the food effects' own Duration; only for our fallback buff clock)
      -- v1.86 (user 2026-12-30: "just remove well rested for now"): Effect_WellRested is REMOVED from Feast.
      -- It is a sleep-state effect (EffectID 'sleep', Duration 0, class BP_StatusEffect_ChangeState_C) owned by
      -- SurvivalComponent (RestedState / CheckSleepLevel / ApplyRestedBuff): the game strips it on its next
      -- sleep-state check when the rest bar is low (it showed +4/+4 then wore off at once in the v1.85 run).
      -- The served feast now applies the two real timed food buffs only (DemonBurger + Deathbread, 35 min each).
      effects = { 'Effect_DemonBurger', 'Effect_Deathbread' }, -- DT_StatusEffects rows applied via ApplyStatusEffect
      companionRadius = 2500.0, -- v1.78: followers/servants within this range also get the heal + served buffs (user: "add the healing and buffs to companions if possible")
      clearFoodOnWake = true,   -- v1.85/v1.86 (user: "thats why i was suggesting rest removes it" / "have resting remove the buff entirely so the pc can fill satiated after resting"): bed sleep clears FoodHP/FoodEnergy (when falling asleep + on waking) -> the next Feast serves again (buffs + satiation fill, no 35-min wait)
      effectIDs = { 'FoodHP', 'FoodEnergy' }, -- their EffectIDs (the CheckStatusEffectByID gate)
      clearSleep = true,        -- RemoveStatusEffectByID('sleep') -> clears Tired / Weary / Exhausted
      sleepID = 'sleep',
      hungerFill = 100.0,       -- after the effects: if hunger is still below this, ChangeHunger_BPI tops it up
      -- v1.62 (user 2026-12-29): AoE burst VFX candidates. F5 cycles through them (Feast.cycle_vfx: plays the
      -- selected one at your feet right away + logs it, visual check); Feast casts use the selected candidate
      -- until the game restarts. Candidate 1 = the default. Each vfx entry = { asset, scale, zOffset, ttl }.
      -- v1.74 (user 2026-12-30: "the vfx for feast is overkill" -> "oooh lets try the flowers"): the DEFAULT
      -- candidate (index 1) is now `flowers` (PS_Flowers); the old rune-of-fate + glow default moved to 2nd.
      -- F5 still cycles all 12 candidates for a look; casts use the selected one until restart.
      vfxCandidates = {
        { name = 'flowers', vfx = {
          { asset = '/Game/EasySurvivalRPG/Effects/PS_Flowers', scale = 1.0, zOffset = 0.0, ttl = 3.0 },
        } },
        { name = 'rune-of-fate + glow', vfx = {
          { asset = '/Game/MagicRuneVFX/VFX/Systems/RuneOfFate/N_RuneOfFate3', scale = 1.0, zOffset = -5.0, ttl = 3.0 },
          { asset = '/Game/VFX/RPGEffects/ParticlesNiagara/StatusEffects/MagicGlow/NS_Status_Magic_Glow', scale = 1.0, zOffset = 0.0, ttl = 2.5 },
        } },
        { name = 'glow only', vfx = {
          { asset = '/Game/VFX/RPGEffects/ParticlesNiagara/StatusEffects/MagicGlow/NS_Status_Magic_Glow', scale = 1.0, zOffset = 0.0, ttl = 2.5 },
        } },
        { name = 'tame-arena + glow', vfx = {
          { asset = '/Game/MagicRuneVFX/VFX/Systems/MysticRune/N_TameArena', scale = 1.0, zOffset = -5.0, ttl = 3.0 },
          { asset = '/Game/VFX/RPGEffects/ParticlesNiagara/StatusEffects/MagicGlow/NS_Status_Magic_Glow', scale = 1.0, zOffset = 0.0, ttl = 2.5 },
        } },
        { name = 'levelup burst', vfx = {
          { asset = '/Game/VFX/RPGEffects/Particles/P_Status_LevelUp', scale = 1.0, zOffset = 0.0, ttl = 2.5 },
        } },
        { name = 'aura custom', vfx = {
          { asset = '/Game/DynamicAuraVFX2/Niagara/SkeletalMesh/NS_Aura_Custom', scale = 1.0, zOffset = 0.0, ttl = 3.0 },
        } },
        { name = 'aura custom body', vfx = {
          { asset = '/Game/DynamicAuraVFX2/Niagara/SkeletalMesh/NS_Aura_Custom_Body', scale = 1.0, zOffset = 0.0, ttl = 3.0 },
        } },
        { name = 'aura 19', vfx = {
          { asset = '/Game/DynamicAuraVFX2/Niagara/SkeletalMesh/NS_Aura19_SKM', scale = 1.0, zOffset = 0.0, ttl = 3.0 },
        } },
        { name = 'aura 20', vfx = {
          { asset = '/Game/DynamicAuraVFX2/Niagara/SkeletalMesh/NS_Aura20_SKM', scale = 1.0, zOffset = 0.0, ttl = 3.0 },
        } },
        { name = 'portal vortex 11', vfx = {
          { asset = '/Game/AdvancedPortalsSystemVFX/VFX/Vortex/NS_Portal_Vortex_11', scale = 1.0, zOffset = 0.0, ttl = 2.5 },
        } },
        { name = 'portal vortex 12', vfx = {
          { asset = '/Game/AdvancedPortalsSystemVFX/VFX/Vortex/NS_Portal_Vortex_12', scale = 1.0, zOffset = 0.0, ttl = 2.5 },
        } },
        { name = 'stun burst', vfx = {
          { asset = '/Game/VFX/RPGEffects/ParticlesNiagara/StatusEffects/Stun/NS_Status_Stun', scale = 1.0, zOffset = 0.0, ttl = 2.5 },
        } },
      },
    },
  },
  -- v1.63 / v1.63b (user 2026-12-29 "spell idea...mend. repairs items in player inventories" + "mend has a tick
  -- while using that is accompanied by the hammer strike on anvil sound" + "a simple one time effect for the
  -- mend ... the mend could trigger the sit animation (be careful there is a sit/hotkey mod already) so its not
  -- abused on the fly"): Mend — Conjuration (hedge) ITEM REPAIR spell (mend.lua): a short CHANNEL of
  -- channelTicks hammer strikes (one every tickSec, hammer-on-anvil sound each strike); the whole repair
  -- (repairPercent % of MaxDurability for every damaged item in InventoryContainer / HotbarContainer /
  -- EquipmentContainer via the container's own ChangeItemDurability(Slot, +Value)) lands ONCE on the final
  -- strike. SIT GATE: caster must sit (player:ToggleSitting) - Mend sits them if standing and stands them back
  -- up afterwards; standing up mid-channel (sit hotkey) or moving > maxMoveCm cancels without repair or
  -- cooldown. 60 s cooldown starts when the channel finishes. VFX: glow + level-up sparkle on completion.
  mend = {
    id = 'mend',
    name = 'Mend',
    blurb = 'Hammer out the damage: restores 50% durability to every damaged item you carry - pack, hotbar and equipped gear.',
    school = 'hedge',
    cost = { resource = 'mana', amount = 20 }, -- cost model not enforced yet
    kind = 'mend',
    mend = {
      cooldownSec = 60.0,       -- starts when the channel finishes (only when something was repaired)
      repairPercent = 50.0,     -- ONE-TIME repair on the final strike: % of MaxDurability restored per damaged item
      channelTicks = 4,         -- hammer strikes (the first one after sitDelaySec, the rest every tickSec)
      tickSec = 0.5,            -- seconds between hammer strikes (channel = (channelTicks-1) x tickSec)
      sitDelaySec = 0.4,        -- v1.64b: ToggleSitting is called this long AFTER the cast release (the cast swing
                                -- animation swallowed the sit animation when called in the same frame)
      sitGate = false,          -- v1.90 PARKED (user 2026-12-30: "just park the sit idea for mend until we can focus on it"): no ToggleSitting / sit gate - Mend channels standing. true re-enables the v1.64b sit gate
      maxMoveCm = 150.0,        -- moving further than this from the cast spot cancels the channel (no repair, no cooldown)
      sound = {                 -- hammer strike on the anvil, played on every strike (first candidate that works wins)
        candidates = {
          '/Game/_Game/Audio/Smithing/MS_Smithing_Impact', -- the game's smithing impact sound (MetaSound)
          '/Game/_Game/Audio/Smithing/-01',
          '/Game/_Game/Audio/Smithing/-02',
          '/Game/_Game/Audio/Smithing/-03',
        },
        volume = 1.0,
        pitch = 1.0,
        pitchJitter = 0.06,     -- random +- pitch variation per strike
      },
      -- v1.78 (user 2026-12-30: "drop the mend vxf for now, its using the guiding light vfx"): Mend cast VFX
      -- dropped (was NS_Status_Magic_Glow + P_Status_LevelUp). Empty list -> mend.lua spawn_burst does nothing.
      vfx = {},
    },
  },
  -- v1.63 / v1.63c / v1.65: Veil — Illusion (allure) stealth utility (veil.lua; queue idea (c)). Redesigned after the
  -- live v1.64 test (AIDetectorCollision was the player's own awareness comp; clearing target/threat could not hold
  -- aggro; no mesh hiding existed): (1) CAST GATE - only out of combat (hostile with a target in radius -> refuse,
  -- hint `Veil: cannot vanish in combat`); (2) while veiled (up to 30 s) the caster actor is hidden
  -- (SetActorHiddenInGame, restored on end - translucent needs a pak) and a PACIFY BUBBLE runs every 0.5 s in
  -- radius 25 m: hostiles get ClearTargetActor_BPI + ClearThreatActor_BPI + `Pacify Entity(true, 1.0)` (fallback
  -- `Set Pacified`), refreshed, released on end; (3) breaks on hit (Health drops), casting any other spell,
  -- opening a LOCKED chest (UI_HUD:OpenContainer hook -> BP_LockedChest IsLocked == true), or recast; UNLOCKED
  -- containers never break it (loot while unseen); 30 s cooldown starts when the veil ends.
  veil = {
    id = 'veil',
    name = 'Veil',
    blurb = 'Wraps you in shadow for 30 seconds: hide from sight and pacify enemies nearby. Cannot be cast in combat; breaks when you are hit, attack or cast another spell (Return Home is fine) or open a locked chest.',
    school = 'allure',
    cost = { resource = 'mana', amount = 25 }, -- cost model not enforced yet
    kind = 'veil',
    veil = {
      durationSec = 30.0,       -- timer: the veil fades after 30 s at most
      cooldownSec = 30.0,       -- starts when the veil ends (expiry, hit, cast, locked chest or manual drop)
      requireOutOfCombat = true, -- cast gate: game combat state (Combat Status != Peaceful / In Combat) or an enemy targeting you
      -- v1.72 (user 2026-12-30: "there is only so much wildlife in the game. can we exclude them by name to
      -- workaround the broader tag issue?"): passive wildlife (TargetIsEnemy_BPI returns true for deer/stag;
      -- they also target the player when fleeing) is excluded from the Veil hostile scan (combat gate +
      -- pacify bubble) by Faction enum E_Faction (SmallAnimals=2, Chickens=4, Pigs=5, FriendlyToPlayer=12,
      -- Slave=13) or by class name.
      nonHostileFactions = { [2] = 'SmallAnimals', [4] = 'Chickens', [5] = 'Pigs', [12] = 'FriendlyToPlayer', [13] = 'Slave' },
      nonHostileClasses = { 'BP_UAI_Deer_C', 'BP_UAI_Stag_C', 'BP_UAI_Rabbit_C', 'BP_UAI_Goat_C', 'BP_UAI_Pig_C',
        'BP_UAI_Boar_C', 'BP_UAI_SimpleHorse_C', 'BP_UAI_Wolf_Passive_C' },
      hideMesh = true,          -- hide the caster actor while veiled (SetActorHiddenInGame, restored on end)
      muffleNoise = true,       -- v1.75: while veiled mute the player's PawnNoiseEmitter + disable every UAI AIPerception
                                -- hearing sense (UE hearing has no wall occlusion -> no more heard-through-walls); restored on end
      pacifySec = 1.0,          -- pacify bubble refresh window per hostile ('Pacify Entity(true, 1.0)')
      breakOnHit = true,        -- breaks when the caster's Health drops (hit)
      breakOnCast = true,       -- breaks when the caster casts any other spell
      castKeep = { return_home = true }, -- v1.65: Return Home does not break the veil (Veil itself never does)
      breakOnAttack = true,     -- v1.65: an offensive weapon/tool/fist swing breaks the veil (CastController.on_attack)
      breakOnLockedContainer = true, -- breaks when opening a LOCKED chest (BP_LockedChest IsLocked == true); unlocked = fine
      radius = 2500.0,          -- cm: pacify bubble / combat gate radius
      tickSec = 0.5,            -- pacify bubble refresh cadence
      -- v1.66 hidden-caster position cues (user 2026-12-30: "footsteps for sure, maaaybe the orb too" ->
      -- "the orb is going to be difficult to track with the diffusion going on"): footstep dust puffs while
      -- moving = ON; the glow orb = opt-in only (markerOrb = true to try it).
      markerFootsteps = true,
      markerStepSec = 0.45,     -- seconds between footstep dust puffs while moving
      markerMoveMinSpeed = 30.0, -- cm/s: only puff while moving at least this fast
      markerFootVfx = { { scale = 1.0, ttl = 1.2, assets = { '/Game/EasySurvivalRPG/Effects/PS_FootDust', '/Game/EasySurvivalRPG/Effects/PS_Dust' } } },
      markerOrb = false,        -- optional small persistent glow that follows the caster (off: diffuse, hard to track)
      markerOrbAsset = '/Game/VFX/RPGEffects/ParticlesNiagara/StatusEffects/MagicGlow/NS_Status_Magic_Glow',
      markerOrbScale = 0.35,
      markerOrbZ = 5.0,
      -- v1.69 (user 2026-12-30: "need to drop the current vfx on veil start and maybe replace it with some kind
      -- of smoke to stay with the puffy footprints motif" -> "lets try that with the vanish in a puff vfx"):
      -- drop the glow + vortex/stun burst; a puff of ash/smoke (NS_DE_14_Ashes) plays at cast AND when the veil
      -- ends / drops (same spec.vfx list; spawn_burst in Veil.cast + end_veil).
      vfx = {
        { scale = 1.0, ttl = 2.5, assets = { '/Game/NiagaraDeathEffects_Vol2/Fx/SkeletalMesh/NS_DE_14_Ashes' } },
      },
      warnSec = 5.0,            -- v1.69: HUD hint `Veil: Ns left` once when this many seconds remain (0 = off)
    },
  },
  -- PARKED v1.76 (user 2026-12-30: "guess we should shelve harvest for now. it was more of an experiment than a need"):
  -- harvest.lua lives in Scripts_parked\; SigilHarvest row removed from wi_release_patch.json; data kept for the pak project.
  -- v1.64 (user 2026-12-29 harvest design, STATUS design draft): Harvest — Conjuration (hedge) gathering spell
  -- (harvest.lua). Aimed cluster, ORES + TREES ONLY, max 2 targets (same family), fires on the normal
  -- cast-animation release. Limiter = STAMINA: energyCost 50 per cast (checked with GetEnergyInfo_BPI, spent
  -- with ChangeEnergy_BPI(-cost, false); nothing spent if nothing was harvested) + short cooldown 2 s. Same
  -- loot + XP as manual gathering (the game's own harvest calls). Placeholder icon/sounds/VFX (alpha; asset
  -- index picks): icon CustomAssets/Icons2/oak-leaf__1_, pickaxe/axe sounds, PS_Gather_* bursts per node.
  harvest = {
    id = 'harvest',
    name = 'Harvest',
    blurb = 'Coaxes the land: breaks the tree or rock you aim at and its nearest neighbour. Costs stamina.',
    school = 'hedge',
    cost = { resource = 'energy', amount = 50 },
    kind = 'harvest',
    harvest = {
      energyCost = 50.0,        -- stamina cost per successful cast (energy check before, ChangeEnergy_BPI(-cost) after)
      cooldownSec = 2.0,        -- short cooldown only (stamina is the real limiter; cast cadence 0.9 s still applies)
      maxTargets = 2,           -- primary node + nearest same-family node within clusterRadius
      aimRange = 900.0,         -- cm: camera-ray aim trace max distance
      searchRadius = 350.0,     -- cm around the aim hit point: candidate nodes
      clusterRadius = 350.0,    -- cm around the primary node: 2nd target search
      damage = { tree = 200.0, ore = 1000.0 }, -- applied damage per node (foliage tree Health 100 / mine Health 500)
      soundVolume = 1.0,
      families = {
        tree = {
          damageType = '/Game/EasySurvivalRPG/Blueprints/Misc/DamageTypes/BP_DamageType_WoodCutting',
          placedClasses = { 'BP_Tree_Base_C' },
          foliageClasses = { 'BP_FoliageTree_Large_C', 'BP_FoliageTree_Medium_C', 'BP_FoliageTree_Small_C', 'BP_FoliageTree_Cactus_C' },
          instancedClasses = { 'BP_InstancedComponent_Tree_Base_C', 'BP_InstancedComponent_Tree_LeafLarge1_C' },
          sounds = {
            '/Game/_Game/Audio/Misc/MS_AxeWood',
            '/Game/_Game/Audio/Misc/MS_PickaxeWood',
            '/Game/EasySurvivalRPG/Audio/Sounds/Interactions/Chopping/SC_Palm_CutDown',
            '/Game/EasySurvivalRPG/Audio/Sounds/Interactions/Chopping/SFX_Palm_CutDown_001',
            '/Game/EasySurvivalRPG/Audio/Sounds/Interactions/Chopping/SFX_Palm_CutDown_002',
          },
          vfx = { { scale = 1.0, ttl = 2.0, assets = { '/Game/VFX/SurvivalFX/Particles/Gather/PS_Gather_Tree', '/Game/SurvivalFX/Particles/Gather/PS_Gather_Leaves' } } },
        },
        ore = {
          damageType = '/Game/EasySurvivalRPG/Blueprints/Misc/DamageTypes/BP_DamageType_OreMining',
          placedClasses = { 'BP_Mine_Base_C' },
          foliageClasses = { 'BP_Mine_Coal_C', 'BP_Mine_Copper_C', 'BP_Mine_Brimstone_C', 'BP_Mine_DeepIron_C', 'BP_Mine_Iron_C', 'BP_Mine_Stone_C', 'BP_Mine_Tin_C' },
          instancedClasses = { 'BP_InstancedComponent_Mine_Base_C' },
          sounds = {
            '/Game/EasySurvivalRPG/Audio/Sounds/Interactions/Mining/SFX_Pickaxe_Stone_001',
            '/Game/EasySurvivalRPG/Audio/Sounds/Interactions/Mining/SFX_Pickaxe_Stone_002',
            '/Game/EasySurvivalRPG/Audio/Sounds/Interactions/Mining/SFX_Pickaxe_Stone_003',
            '/Game/EasySurvivalRPG/Audio/Sounds/Interactions/Mining/SFX_Pickaxe_Stone_004',
            '/Game/EasySurvivalRPG/Audio/Sounds/Interactions/Mining/SC_Mining_Stone',
          },
          vfx = { { scale = 1.0, ttl = 2.0, assets = { '/Game/SurvivalFX/Particles/Gather/PS_Gather_Rock', '/Game/VFX/SurvivalFX/Particles/Gather/PS_Gather_Rock' } } },
        },
      },
    },
  },
  -- v1.116 FIX: v1.115 inserted this block INSIDE the parked `harvest` table (anchor matched the end of harvest,
  -- not the end of SPELLS) -> Registry.SPELLS.effigy was nil and the card never appeared in the Spell Deck.
  -- v1.115 (user: 'guess we can make it a sigil and test'): Effigy: Young Isabelle — utility spell cast on the
  -- aimed customized follower (aim picker in isabell_look.lua); cast once = call Young Isabelle onto her,
  -- cast again = the effigy fades. No cost, no cooldown; persists for the session (servant GUID) until cancelled.
  effigy = {
    id = 'effigy',
    name = 'Effigy: Young Isabelle',
    blurb = 'An effigy is a likeness called onto another\'s flesh.',
    school = 'allure',
    kind = 'effigy',
  },
  -- v1.117: Effigy: Goddess — second effigy (same descriptor). Layers the "Godess" (Velyra) look onto the aimed
  -- follower: body + eye material overrides + hair SK_FHairA10 / MI_Hair; no jewelry parts, no aura (FPS cost).
  -- Keeps her own armour; yields to a Fleshmark/preset. One effigy per follower (swaps Young Isabelle).
  effigy_goddess = {
    id = 'effigy_goddess',
    name = 'Effigy: Goddess',
    blurb = 'An effigy is a likeness called onto another\'s flesh.',
    school = 'allure',
    kind = 'effigy',
  },
}
-- dev / display order for the spell list (F6 dev cycle in main.lua walks this)
-- v1.36: the two spells tested back to back are adjacent in the cycle — F6: 1 Fireball -> 2 Storm Bolt
-- (Storm Bolt right after Fireball: burn + detonation pair) -> 3 Sanguine Lance -> 4 Frost Snare -> 5 Firebomb
-- -> 6 Meteor Shower -> catalyst default (fresh launch / no F6 = catalyst default = Fireball with Staff of Fireball)
-- v1.89: + reanimate (7th in the F6 cycle; Ctrl+F1..F6 still pick indices 1..6)
-- v0.38: release Spell Deck card order = the 8 release spells (all known from the start; no codex)
Registry.SPELL_ORDER = { 'fireball', 'storm_bolt', 'frost_snare', 'sanguine_lance', 'tentacle', 'reanimate', 'charm', 'flight', 'return_home', 'feast', 'mend', 'veil', 'effigy', 'effigy_goddess' } -- v0.86: + Return Home; v1.62: + Feast (10); v1.63: + Mend + Veil (12); v1.64: + Harvest (13) PARKED v1.76 (harvest.lua in Scripts_parked, SigilHarvest row removed from the release patch - Lua cannot reach the FoliagePlugin harvest; pak project)
-- v1.87 DECK RIGHT-CLICK CAST (deck_cast.lua; user 2026-12-30): spells that can be cast with a RIGHT-CLICK on
-- their card in the Spell Deck (utility / non-combat only; the deck stays open, no hotbar slot needed).
-- Pure combat spells (fireball, storm_bolt, frost_snare, sanguine_lance, charm, reanimate) stay hotbar-only.
-- v1.89 (user 2026-12-30: "if you could fly when you close the book, but the animation was all screwed up...
-- we'll just take that one off the list"): flight REMOVED - the deck stays open so you cannot take off while
-- it is up, and closing it mid-flight broke the flight animation. Flight stays a hotbar sigil.
Registry.DECK_CAST = { 'feast', 'veil', 'mend', 'return_home', 'tentacle' }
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
  SigilFrostSnare = 'frost_snare',
  SigilSanguineLance = 'sanguine_lance',
  SigilTentacle = 'tentacle',
  SigilReanimate = 'reanimate',
  SigilCharm = 'charm',
  SigilFlight = 'flight',
  SigilReturnHome = 'return_home', -- v0.86: Return Home spell
  SigilFeast = 'feast', -- v1.62: Feast spell
  SigilMend = 'mend', -- v1.63: Mend spell (item repair)
  SigilVeil = 'veil', -- v1.63: Veil spell (invisibility-style utility)
  SigilEffigy = 'effigy', -- v1.115: Effigy: Young Isabelle (Isabell look transformation)
  SigilEffigyGoddess = 'effigy_goddess', -- v1.117: Effigy: Goddess (Godess/Velyra look layer)
  -- SigilHarvest = 'harvest', -- v1.64-v1.75: PARKED v1.76 (row removed from wi_release_patch.json; harvest.lua in Scripts_parked)
}
-- v1.104: sigil rows hide their mesh while equipped (bare-handed casting look); staffs stay visible in hand.
for row in pairs(Registry.SIGILS) do Registry.HIDE_MESH_ROWS[row] = true end
-- v0.38: sigils are castable items too (cast_controller reads CATALYSTS; projectiles.cast_held_ok checks SIGILS)
for row, sid in pairs(Registry.SIGILS) do Registry.CATALYSTS[row] = sid end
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
-- ---------------------------------------------------------------------------
-- v0.83 FAMILIAR — companion Fireball caster (familiar.lua). The game's human followers (customizable slaves,
-- BP_UAI_Customized_*_C) only fight in melee, so the mod casts for them: every cooldownSec a human follower
-- (GetIsFollower or Is Entity Servant) throws one real BP_Projectile_Fireball_C at the nearest living enemy
-- within range of her (aim = capsule centre - 28% half height, same bias as lock-on). F10 toggles live
-- (v0.93: was F12 = Steam screenshot key).
-- Tune freely here; baseDamage is before Registry.DEV_DAMAGE_MULT (spawn_ball applies the multiplier).
-- ---------------------------------------------------------------------------
Registry.FAMILIAR = {
  -- v1.109 (user: 'can we have her trigger our spell chain with her melee attack?'): the Lua companion fireball
  -- (proven damage, v0.83) is cast from the AttackMelee hook (familiar_native.lua -> Familiar.cast_for); the
  -- autonomous 0.5 s tick is OFF (enabled=false). Set true to also cast on a timer (F10 toggles at runtime).
  enabled = false,
  humanOnly = true,         -- only BP_UAI_Customized_* followers (the Isabell-look-alike route); false = any follower
  cooldownSec = 2.5,
  -- v1.110 (user: 'lets go with every swing to be safe'): the melee-triggered cast (Familiar.cast_for from the
  -- AttackMelee hook) uses this tiny throttle instead of cooldownSec -> her AI melee cadence (~0.55 s) drives the
  -- cast cadence, so every swing triggers a fireball + cast anim while a valid target exists.
  -- v1.113 (user: staff anim + 'slow down the attacks or lessen the damage'): 1.0 s throttle = roughly every other
  -- melee swing casts (AI swing cadence ~0.55 s), reading like the player's own fireball cast
  triggerCooldownSec = 1.0,
  triggerRange = 3000.0,
  triggerCastAnim = true, -- v1.113: melee-triggered casts play the staff cast animation again (looks like the player's fireball cast); false = punch anim (flaming punches) -- v1.111: melee-triggered fireball range (her AI swings from ~26 m while running in; pick_target's 2500 + aggro filter left most swings without a cast)
  range = 2500.0,           -- cm, follower -> target
  minRange = 200.0,
  speed = 1500.0,           -- cm/s
  -- NOTE (user 2026-12-31): the follower gets her OWN fireball (companion_spell = copy of the fireball spell with
  -- these values) and its damage is set specifically for followers here - independent of the player's spell
  -- damage / DEV_DAMAGE_MULT / future spell progression.
  baseDamage = 22.0, -- v1.114 (user: 'set the damage back to where it was. the slower attacks seem to offset that')
  ttlSec = 4.0,
  hint = false,             -- floating text 'Familiar: Fireball' on every cast (log line is always written)
  -- v0.85: cast animation on the follower when she throws a fireball. Isabell's own blueprint has NO dedicated
  -- fireball-cast anim (only RangedProjectile + talk/guard anims); the game's only base-female magic cast anim
  -- is the player's staff magic attack (MagicFirstAttackAnim), same skeleton -> play it on her mesh slot.
  castAnimOn = true,
  castAnim = '/Game/_Game/Animations/Combat/Magic/Staff/UE5_BM_Attack_07_Seq',
  castAnimBlend = 0.15,
  -- v0.89 (user: "either she's casting for no reason or targeting through walls at creatures i dont see yet"):
  -- only cast at creatures that are actually fighting us (their AI target is the player or the follower) and
  -- have a clear line of sight from her hand (no shooting through walls). Turn either off to compare.
  requireLineOfSight = true,
  requireAggro = true,
  losToleranceCm = 90.0,
  -- v1.94 (feedback - Izrok: followers "attack everything in range, including peaceful animals"): the same
  -- passive-wildlife fence Veil uses (Registry.SPELLS.veil.veil.nonHostileFactions / nonHostileClasses) so
  -- the companion fireballs never pick deer / stag / rabbit / goat / pig / boar / horse / passive wolf etc.
  nonHostileFactions = { [2] = 'SmallAnimals', [4] = 'Chickens', [5] = 'Pigs', [12] = 'FriendlyToPlayer', [13] = 'Slave' },
  nonHostileClasses = { 'BP_UAI_Deer_C', 'BP_UAI_Stag_C', 'BP_UAI_Rabbit_C', 'BP_UAI_Goat_C', 'BP_UAI_Pig_C',
    'BP_UAI_Boar_C', 'BP_UAI_SimpleHorse_C', 'BP_UAI_Wolf_Passive_C' },
}

-- v1.94 PROBE (F4, familiar_native.lua): make a follower a NATIVE ranged attacker like the Satyr/Troll/Wildling
-- archers - BP_UAI_Base has bool `Ranged` + class `RangedProjectile` + `RangedRange` + `RangedAttackDelayBase`.
-- The probe sets Ranged=true + RangedProjectile=BP_Projectile_Fireball_C on the customized human follower(s).
Registry.FAMILIAR_NATIVE = {
  -- v1.99: auto = true -> applied to every customized follower as soon as she is found (F4 = manual override)
  auto = true,
  -- v1.108: stop forcing AttackRanged (its game projectile did no damage); Ranged/MeleeRange props stay on her
  forceCast = false,
  -- v1.105 PROBE (user idea: trick the AI into using a ranged attack by thinking it's doing a melee):
  -- MeleeRange is inflated 200 -> 1200 so the melee task may trigger from fireball distance; hook AttackMelee logs
  -- dist=<cm from player> to see whether the AI calls AttackMelee at range (then the hook can fire the fireball
  -- instead of the whiffing punch + a cast anim). Set to nil/200 to disable the probe.
  meleeRange = 1200.0,
  projectile = '/Game/EasySurvivalRPG/Blueprints/InteractionObjects/Projectiles/Presets/BP_Projectile_Fireball',
  range = 1500.0,
  attackDelay = 2.5,
  -- v1.106 (user: 'lets swap the anim'): forced AttackRanged plays her MeleeAttack fist anim at range ->
  -- play the player's staff magic cast anim on her mesh right after the AttackRanged call instead
  castAnim = '/Game/_Game/Animations/Combat/Magic/Staff/UE5_BM_Attack_07_Seq',
  castAnimOn = true,
  castAnimBlend = 0.15,
}
-- ---------------------------------------------------------------------------
-- v0.88 ISABELL LOOK — dresses the human follower (customized slave) as Isabell (isabell_look.lua, F6 toggles).
-- v1.91 parked, v1.93 RESTORED (user: "isabell lost her look, i think i misunderstood earlier") - active again.
-- From BP_UAI_Isabell: base female body + MageTop / MageLegs / MageBoots clothing meshes (leader-posed from
-- her body) + hair SK_FHair_07 (MI_Hair_02) on the head socket (loc -166,1,0; pitch -90; scale 1.2,1.1,1.0).
-- ---------------------------------------------------------------------------
Registry.ISABELL_LOOK = {
  enabled = true,
  humanOnly = true,   -- only BP_UAI_Customized_* followers
  equipSlots = true,  -- also place the pieces in her AC_AIEquipment slots (BodyMesh / PantsMesh / BootsMesh)
  -- v1.95 (user: "players should be able to decide which followers get the look ... we shouldn't touch players'
  -- beloved followers from earlier saves"): OPT-IN PER FOLLOWER, default OFF for everyone. Aim at a follower +
  -- F6 toggles the Isabell look for THAT follower only (session). Old onlyIsabelle name gate is gone.
  hideOwnHair = true, -- hide her own customization hair comp while Isabell's hair mesh is on (stacked-hair fix)
  aimRangeCm = 450.0, -- v1.124: back to 450 (600/160 in the live test picked a NEARBY follower when aiming at a bench follower; stations = pak)
  aimSideCm = 110.0,  -- v1.124: back to 110
  -- v1.96 (user: "the height difference is very noticable ... perhaps we are creating her younger self"): both use
  -- SM_BaseFemale_UE5_Optimized, but BP_UAI_Customized_Human_Female scales capsule AND mesh by 1.068 each ->
  -- mesh world 1.068*1.068 = 1.1406x; real Isabell (BP_UAI_Isabell) is 1.0 / 1.0. While the look is on: capsule
  -- + body relative scale = isabellScale (1.0), saved and restored on OFF. Clothes/hair follow the body.
  matchScale = true,
  isabellScale = 1.0,
  -- v1.98: transformation polish - slave cuffs (neckcuff/handcuffL/handcuffR) hidden while transformed; hair
  -- material forced to Isabell's MI_Hair_02 (colour); per-follower choice keyed by servant UID so it survives
  -- area transitions (session); if Fleshmark/a preset changes her customization, yield our hair/body layer but
  -- keep armour + scale + cuffs.
  hideCuffs = true,
  yieldToPreset = true,
  applyPreset = true, -- v1.101: apply Registry.ISABELL_PRESET (curated Isabelle_base look) while the look is on (snapshot/restore)
  useIsabellHair = false, -- v1.103: use the preset's own hair (Set Hair Parameters) instead of overriding SM_Hair to SK_FHair_07/MI_Hair_02

  clothes = {
    -- hideInScene = true: our tick hides the piece while the follower or the player is in an AC_Sex scene
    -- (v0.89: scenes started by other mods didn't trigger the game's own gear removal)
    { name = 'Top',   mesh = '/Game/_Game/Models/Clothing/Mage/MageTop',   slot = 'BodyMesh',  lead = true,  hideInScene = true },
    { name = 'Legs',  mesh = '/Game/_Game/Models/Clothing/Mage/MageLegs',  slot = 'PantsMesh', lead = false, hideInScene = true },
    { name = 'Boots', mesh = '/Game/_Game/Models/Clothing/Mage/MageBoots', slot = 'BootsMesh', lead = false, hideInScene = false },
  },
  hair = {
    mesh = '/Game/_Game/Models/Hair/G2_HairCards_01/Meshes/Hairs/Females/SK_FHair_07',
    material = '/Game/_Game/Models/Hair/HairPack01/Materials/MI_Hair_02',
    -- v1.43: BP_UAI_Isabell's own SM_Hair component also runs the hair skeleton's own anim blueprint
    -- (AnimClass SK_Hair_Loose_Skeleton_AnimBlueprint_C) - we only swapped mesh/material/transform before.
    anim = '/Game/_Game/Models/Hair/HairPack01/Mesh/SK_Hair_Loose_Skeleton_AnimBlueprint',
    loc = { X = -166.0, Y = 1.0, Z = 0.0 },
    rot = { Pitch = -90.0, Yaw = 0.0, Roll = 0.0 },
    scale = { X = 1.2, Y = 1.1, Z = 1.0 },
  },
}

-- ---------------------------------------------------------------------------
-- v1.117 GODDESS EFFIGY (goddess_effigy.lua) — "Effigy: Goddess" layer for the aimed customized follower.
--   Exports verified 2026-12-31: BP_Godess = SM_BaseFemale_UE5_Optimized with 5 override materials (this order:
--   Torso, Face, Legs, Arms, Eye) + hair SK_FHairA10 / MI_Hair at relative (-166, 3, 0 / pitch -90 / scale 1,1,1).
--   The effigy keeps the follower's own armor/scale; only these materials + the hair are layered on top and
--   are restored on cancel or when a Fleshmark/preset overwrites her (yield). No jewelry (GodessArmor/EO*) and
--   no aura VFX (NS_Aura_Custom* = heavy; maybe for the genie only).
Registry.GODDESS_EFFIGY = {
  enabled = true,
  humanOnly = true,   -- only BP_UAI_Customized_* followers (same aim picker as IsabellLook)
  aimRangeCm = 450.0, -- v1.124: back to 450 (wider cone picked a nearby follower)
  aimSideCm = 110.0,  -- v1.124: back to 110
  yieldToPreset = true, -- Fleshmark/preset change -> restore our materials/hair, keep the new preset look
  hideOwnHair = true,   -- hide her own customization hair cards while the Goddess hair is on
  -- body material slots by role (matched against the current slot material names; falls back to slot order)
  materials = {
    '/Game/_Game/Materials/HumanSKin/LayeredSkin/Common/RevampedSkin/MI_Skin_Torso_Godess',
    '/Game/_Game/Materials/HumanSKin/LayeredSkin/Common/RevampedSkin/MI_Skin_Face_Godess',
    '/Game/_Game/Materials/HumanSKin/LayeredSkin/Common/RevampedSkin/MI_Skin_Legs_Godess',
    '/Game/_Game/Materials/HumanSKin/LayeredSkin/Common/RevampedSkin/MI_Skin_Arms_Godess',
    '/Game/_Game/Models/Character/BaseFemale/MI_EyeDaz_Godess',
  },
  materialRoles = { 'Torso', 'Face', 'Legs', 'Arms', 'Eye' },
  -- v1.120 (user: "the godes needs the staff idle and locomotion anims if you can add them"): Velyra's AnimBP
  -- ABP_Godess_C on the follower's body mesh while the effigy is on = the floating staff idle (AnimSequence 01_idle
  -- + DragonAimSolver). It has NO locomotion (that lives in BS_BaseFemaleUE5_Magic -> only the player's
  -- ABP_BaseFemaleUE5_BlendSpaces uses it; followers use ABP_NPC -> locomotion needs a pak anim layer).
  -- Set to nil/'' to disable the anim override.
  -- v1.126: animClass override DISABLED: ABP_Godess has no montage slot, so swapping the whole AnimClass killed
  -- scene (and attack) montages - even switching back at scene start lost the already-started scene montage.
  -- Instead: keep her own ABP_NPC and layer Velyra's floating idle (AnimSequence 01_idle) on its DefaultSlot as a
  -- looping dynamic montage (same call familiar.lua uses for the staff cast anim). Scene / attack montages play on
  -- the same slot, replace it automatically, and the idle overlay comes back when they end (tick).
  animClass = nil,
  animClassBase = '/Game/_Game/Models/Character/BaseFemale/UE5/ABP_NPC',
  idleAnim = {
    seq = '/Game/_Game/Animations/Locomotion/Magic/Floating/01_idle',
    slot = 'DefaultSlot', blendIn = 0.2, blendOut = 0.25, rate = 1.0, loops = 999,
  },
  hideCuffs = true, -- v1.122 (user: 'hide the collars'): hide neckcuff/handcuffL/handcuffR while the effigy is on
  -- v1.122 (user: 'add the velyra armor set cosmetically without the particles'): BP_Godess' four GodessArmor
  -- jewellery/armour skeletal meshes, added as own components leader-posed from her body (their mesh materials are
  -- already MI_LegendaryGodess_*). No aura/particles (NS_Aura_Custom* stays off). Empty list disables.
  armor = {
    { name = 'EONeck', mesh = '/Game/_Game/Models/Clothing/GodessArmor/EONeck' },
    { name = 'EOThighRight', mesh = '/Game/_Game/Models/Clothing/GodessArmor/EOThighRight' },
    { name = 'EOShinLeft', mesh = '/Game/_Game/Models/Clothing/GodessArmor/EOShinLeft' },
    { name = 'EOForearmLeft', mesh = '/Game/_Game/Models/Clothing/GodessArmor/EOForearmLeft' },
  },
  hair = {
    mesh = '/Game/_Game/Models/Hair/G2_HairCard_03/Meshes/Hairs/Female/SK_FHairA10',
    material = '/Game/_Game/Models/Hair/G2_HairCards_01/Materials/Hairs/MI_Hair',
    loc = { X = -166.0, Y = 3.0, Z = 0.0 },
    rot = { Pitch = -90.0, Yaw = 0.0, Roll = 0.0 },
    scale = { X = 1.0, Y = 1.0, Z = 1.0 },
  },
}
-- ---------------------------------------------------------------------------
-- v1.118 EFFIGY STATS (effigy_stats.lua) — Velyra base stats for survival, shared by BOTH effigies
--   (Effigy: Young Isabelle + Effigy: Goddess). User 2026-12-31: "effigies need those base stats for survival.
--   if they have equipment added via another mod, they should concede those bonuses."
--   Values = the Velyra/Warmage 3-piece set Isabell wears (Top 105/.16/.15 + Legs 105/.16/.15 + Boots 45/.07/.10).
--   For the 4-piece total incl. gloves (45/.07/.10) use Armor 300.0, Evasion 0.46, MoveSpeed 0.50.
--   Written to the follower's AttributesComponent_Old.EquipmentAttributes (never BaseAttributes) ONLY when she
--   has no other equipment bonuses; another mod's gear (SlaveOutfit etc.) wins and the effigy stats are
--   removed / not added until that gear is gone.
Registry.EFFIGY_STATS = {
  { tag = 'EasyRPG.Attributes.Base.Armor', value = 255.0 },
  { tag = 'EasyRPG.Attributes.Base.Evasion', value = 0.39 },
  { tag = 'EasyRPG.Attributes.Base.MoveSpeed', value = 0.40 },
}

-- ---------------------------------------------------------------------------
-- v1.127 PYROMANCY (pyromancy.lua) — leveling system scaffold + vanilla skill probe.
--   Progress = "Tome of Pyromancy" (DT_Items row PyromancyTome, weight 0; XP carried in the item's Charges) ->
--   stays inside the game's own save, no disk writes. XP rules (design locked 2026-12-31): any spell cast = small
--   XP; any spell-related kill = bigger XP the SAME from every source (direct hit, burn/bleed, tentacle, charmed
--   creature kill, raised dead kill); gains multiplied by the player's AC_SkillProficiency 'Global Exp Multiplier'
--   (cheat-menu Experience Multiplier); cast/kill XP + rank curve to be calibrated from the v1.127 probe log.
Registry.PYROMANCY = {
  -- v1.128: leveling v1 live. Progress = Tome of Pyromancy item (XP in Charges, pure save); rank curve = vanilla skill
  -- formula (XP to next rank at rank L = 2300 + (L-1)*300, probed v1.127); gains x player AC_SkillProficiency
  -- 'Global Exp Multiplier' (cheat-menu Experience Multiplier slider).
  probe = false, -- v1.127 vanilla skill probe (set true to log vanilla skill XP changes again)
  probeEveryTicks = 30,
  giveTome = true,
  tomeRow = 'PyromancyTome',
  giveTomeDelayTicks = 40,
  xpCast = 40.0,   -- any spell cast = small XP (base, before global multiplier)
  xpKill = 350.0,  -- any spell-related kill = bigger XP (same from every source)
  baseThreshold = 2300.0, -- vanilla formula: XP to next rank at rank L = base + step*(L-1)
  thresholdStep = 300.0,
  damagePerRank = 0.05, -- +5% spell damage per rank
  maxDamageMult = 2.0,  -- cap at rank ~21
  killMarkSec = 6.0,    -- a kill counts as spell-related if our spell/DoT hit the victim within this many seconds
  useGlobalXpMult = true,
}
-- ---------------------------------------------------------------------------
-- v1.56 ISABELLE - data for the parked collar module (Scripts_parked/isabelle.lua; the collar is not in the v1.61
-- release - this table is unused until it is re-enabled). What the collar-woven Isabelle gets on her servant record:
--   traits: the game's own AC_NPCTraits CDO lists (DT_Attributes rows EasyRPG.Attributes.Traits.<Name>).
--     badTraits are never kept: each bad trait she rolled is swapped for a good one she does not have yet;
--     goodTraits she rolled stay; she never ends up without a trait (minGoodTraits) - "not every one, but no bad ones".
--   baseStats: Velyra's armour set = our Warmage Top/Legs/Boots/Gloves (105+105+45+45 Armor = 300,
--     0.16+0.16+0.07+0.07 Evasion = 0.46, 0.15+0.15+0.10+0.10 MoveSpeed = 0.50) added to her base attributes.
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

-- ---------------------------------------------------------------------------
-- v1.101 ISABELL PRESET (generated from %LOCALAPPDATA%\WickedIsland\Saved\Isabelle_base.json, saved 2026-12-31
-- 00:52): the curated "younger Isabell" look applied by the transformation through the follower's own
-- CustomizationComponent (isabell_preset.lua): dark skin (texture 2), glowing eyes (index 3, emissive 205),
-- makeup mask 1, red lipstick (intensity 0.3), skinny+jA Daenestra body + breast size 0.2, jA Kimm head.
-- Hair (hairTypeIndex 38, near-black, hairTransform) is NOT applied by the transform: Isabell's own hair
-- (SK_FHair_07 + MI_Hair_02) overrides SM_Hair. Restore writes the follower's snapshot back on OFF.
-- ---------------------------------------------------------------------------
Registry.ISABELL_PRESET = {
  name = 'Isabelle_base',
  -- regenerated from Isabelle_base.json saved 2026-12-31 01:59 (hair type 1 with identity transform, skin texture 0,
  -- nose morphs added: angle up -1, curve in 0.25, curve out 0.55, style Indian A 0.15 / Nordic 0.45 / Perky 0.25)
  skinTextureIndex = 0,
  skinTint = { R = 0.370366, G = 0.271115, B = 0.255672, A = 1.000000 },
  eyeColorIndex = 3,
  eyeGlow = 500.0,
  eyeGlowColor = { R = 0.002325, G = 0.000471, B = 0.001962, A = 0.000000 },
  makeupMaskIndex = 1,
  makeupColor = { R = 0.007372, G = 0.004577, B = 0.006134, A = 0.000000 },
  lipstickIntensity = 0.30000000000000004,
  lipstickColor = { R = 0.308273, G = 0.055628, B = 0.105970, A = 1.000000 },
  pubicHairIndex = 0,
  pubicHairColor = { R = 0.000000, G = 0.000000, B = 0.000000, A = 1.000000 },
  hairTypeIndex = 1,
  hairRootColor = { R = 0.011768, G = 0.004275, B = 0.003253, A = 1.000000 },
  hairTipColor = { R = 0.006025, G = 0.003775, B = 0.002578, A = 1.000000 },
  hairTransform = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } },
  currentMorphs = {
    ['adductors Left'] = 0.500000,
    ['adductors Right'] = 0.500000,
    ['areolae Diameter'] = -1.000000,
    ['areolae Perk'] = 0.709006,
    ['audrey Head'] = 0.150000,
    ['breasts Size'] = 0.050000,
    ['captivating Head 01 Amber'] = 0.250000,
    ['captivating Head 03 Lida'] = 0.150000,
    ['captivating Head 05 Kensington'] = -0.550000,
    ['daisy 8 Head'] = -0.150000,
    ['fitness Size'] = 0.200000,
    ['glutes Size'] = 0.298912,
    ['gluteus Maximus Left'] = 0.500000,
    ['gluteus Maximus Right'] = 0.500000,
    ['jA Daenestra Body'] = 1.000000,
    ['jA Daenestra Head'] = 0.950000,
    ['jA Kimm Body'] = 0.100000,
    ['jA Kimm Head'] = 0.500000,
    ['mSO Sharon Head 8_1'] = 0.200000,
    ['mouth Close'] = 0.100000,
    ['nicolette Head'] = 0.350000,
    ['nipples'] = 1.000000,
    ['nose Angle Up'] = -1.000000,
    ['nose Curve In'] = 0.250000,
    ['nose Curve Out'] = 0.550000,
    ['nose Style Indian A'] = 0.150000,
    ['nose Style Nordic'] = 0.450000,
    ['nose Style Perky'] = 0.250000,
    ['nylyssa Body'] = -0.550000,
    ['shu Head'] = 0.150000,
    ['slim HD'] = 0.592390,
    ['tika 8 Head'] = 0.100000,
    ['xeya - Xelphy Body'] = 0.350000,
    ['xeya - Xelphy Head'] = -0.200000
  },
  longTermMorphs = {
    ['areolae Diameter'] = -1.000000,
    ['areolae Perk'] = 0.709006,
    ['audrey Head'] = 0.150000,
    ['breasts Size'] = 0.050000,
    ['captivating Head 01 Amber'] = 0.250000,
    ['captivating Head 03 Lida'] = 0.150000,
    ['captivating Head 05 Kensington'] = -0.550000,
    ['daisy 8 Head'] = -0.150000,
    ['glutes Size'] = 0.298912,
    ['jA Daenestra Head'] = 0.950000,
    ['jA Kimm Body'] = 0.100000,
    ['jA Kimm Head'] = 0.500000,
    ['mSO Sharon Head 8_1'] = 0.200000,
    ['nicolette Head'] = 0.350000,
    ['nose Angle Up'] = -1.000000,
    ['nose Curve In'] = 0.250000,
    ['nose Curve Out'] = 0.550000,
    ['nose Style Indian A'] = 0.150000,
    ['nose Style Nordic'] = 0.450000,
    ['nose Style Perky'] = 0.250000,
    ['nylyssa Body'] = -0.550000,
    ['shu Head'] = 0.150000,
    ['slim HD'] = 0.592390,
    ['tika 8 Head'] = 0.100000,
    ['xeya - Xelphy Body'] = 0.350000,
    ['xeya - Xelphy Head'] = -0.200000
  },
}
return Registry
