---@diagnostic disable: undefined-global, param-type-mismatch, missing-return-value
local mod = EdithRebuilt
local enums = mod.Enums
local utils = enums.Utils
local game = utils.Game
local sfx = utils.SFX
local misc = enums.Misc
local ConfigDataTypes = enums.ConfigDataTypes
local callbacks = enums.Callbacks
local status = enums.EdithStatusEffects
local VecOne = Vector.One
local data = mod.DataHolder.GetEntityData
local ParryType = enums.ParryTypes

local Parry = {}

local PARRY_BASE_MULTIPLIER = 1.5
local PARRY_HEAT_MULTIPLIER = 1

local IMPRECISE_COOLDOWN = 20
local PERFECT_COOLDOWN = 15
local HEAT_COOLDOWN_PENALTY = 45

local IMPRECISE_IFRAMES = 15
local PERFECT_IFRAMES = 30

local IMPRECISE_DAMAGE_MULT = 0.25
local IMPRECISE_PUSH = 20
local CINDER_PUSH_MULT = 1.5
local CINDER_DAMAGE_MULT = 1.25

local TEAR_BOOST_SPEED = 20
local TEAR_BOOST_DAMAGE = 1.5

---@param player EntityPlayer
---@param HopParams TEdithHopParryParams
function Parry.TaintedEdithHop(player, HopParams)
    local modules = mod.Modules
    local Land = modules.LAND

    local moveCharge = HopParams.HopMoveCharge / 100
    local birthrightCharge = HopParams.HopMoveBRCharge / 100
    local burnDamage = birthrightCharge * player.Damage / 2
    local burnDuration = math.ceil(birthrightCharge * 123)
    local playerRef = EntityRef(player)
    local cinderDuration = modules.MATHS.SecondsToFrames(
        4 * (moveCharge + birthrightCharge)
    )
    local playerPosition = player.Position

    local capsules = {
        hop = Capsule(playerPosition, VecOne, 0, HopParams.HopRadius),
        slot = Capsule(playerPosition, VecOne, 0, player.Size),
        pickup = Capsule(playerPosition, VecOne, 0, 30),
        shopItem = Capsule(playerPosition, VecOne, 0, player.Size),
    }

    for _, entity in ipairs(Isaac.FindInCapsule(capsules.shopItem, EntityPartition.PICKUP)) do
        Land.PickupManager(player, entity, true)
    end

    for _, entity in ipairs(Isaac.FindInCapsule(capsules.pickup, EntityPartition.PICKUP)) do
        Land.PickupManager(player, entity, nil, true)
    end

    for _, entity in ipairs(Isaac.FindInCapsule(capsules.slot)) do
        Land.SlotLandManager(player, entity)
    end

    for _, entity in ipairs(Isaac.FindInCapsule(capsules.hop)) do
        Land.HandleEntityInteraction(entity, player, HopParams.HopKnockback)
        Land.LandDamage(entity, player, HopParams.HopDamage, HopParams.HopKnockback)

        if not modules.HELPERS.IsEnemy(entity) then continue end

        modules.STATUS_EFFECTS.SetStatusEffect(
            status.CINDER,
            entity,
            cinderDuration,
            player
        )

        if birthrightCharge > 0 then
            entity:AddBurn(playerRef, burnDuration, burnDamage)
        end
    end
end

---@param ent Entity
---@return boolean
local function IsLudoTear(ent)
    return ent:ToTear() ~= nil and data(ent).LudoTear == true
end

---@param list Entity[]
---@return integer entities
---@return integer tears
local function CountParried(list)
    local entities = 0
    local tears = 0

    for _, ent in ipairs(list) do
        if not ent:ToTear() then
            entities = entities + 1
        elseif not IsLudoTear(ent) then
            tears = tears + 1
        end
    end

    return entities, tears
end

---@param hopParams TEdithHopParryParams
---@return ParryTypes
function Parry.GetParryType(hopParams)
    local perfectEntities, perfectTears = CountParried(hopParams.ParriedEnemies)

    if perfectEntities > 0 then return ParryType.PERFECT end
    if perfectTears > 0 then return ParryType.PERFECT_TEAR end

    local impreciseEntities = CountParried(hopParams.ImpreciseParriedEnemies)

    if impreciseEntities > 0 then return ParryType.IMPRECISE end

    return ParryType.FAILED
end

---@param parryType ParryTypes
---@return boolean
local function IsPerfectType(parryType)
    return parryType == ParryType.PERFECT or parryType == ParryType.PERFECT_TEAR
end

---@param player EntityPlayer
---@param hopParams TEdithHopParryParams
---@param isTaintedEdith boolean
---@return number
local function CalcParryDamage(player, hopParams, isTaintedEdith)
    local modules = mod.Modules
    local Maths = modules.MATHS
    local Player = modules.PLAYER

    local rawFormula = (13.5 + player.Damage) / 1.5
    local birthrightMultiplier = Player.PlayerHasBirthright(player) ? 1.25 : 1
    local multishotMultiplier = Maths.Round(
        Maths.exp(Player.GetNumTears(player), 1, 0.5),
        2
    )
    local damage = rawFormula * birthrightMultiplier * multishotMultiplier

    if not isTaintedEdith then return damage end

    return damage * (PARRY_BASE_MULTIPLIER + PARRY_HEAT_MULTIPLIER * hopParams.ParryHeat ^ 2)
end

---@param hopParams TEdithHopParryParams
---@param isTaintedEdith boolean
---@param perfectParry boolean
---@return integer
local function CalcParryCooldown(hopParams, isTaintedEdith, perfectParry)
    local heatPenalty = perfectParry ? math.ceil(HEAT_COOLDOWN_PENALTY * hopParams.ParryHeat ^ 2) : 0

    if not isTaintedEdith then return 0 end

    return (perfectParry ? PERFECT_COOLDOWN : IMPRECISE_COOLDOWN) + heatPenalty
end

---@param entities Entity[]
---@return table<integer, boolean>
local function BuildEntityHashSet(entities)
    local entitySet = {}

    for _, entity in ipairs(entities) do
        entitySet[GetPtrHash(entity)] = true
    end

    return entitySet
end

---@param position Vector
---@param radius number
---@return Entity[]
local function FindParryEntities(position, radius)
    return Isaac.FindInCapsule(Capsule(position, VecOne, 0, radius), misc.ParryPartitions)
end

---@param player EntityPlayer
local function ParryLandInteractions(player)
    local Land = mod.Modules.LAND
    local playerPos = player.Position

    for _, entity in ipairs(Isaac.FindInCapsule(Capsule(playerPos, VecOne, 0, 20))) do
        Land.PickupManager(player, entity, false)
    end

    for _, entity in ipairs(Isaac.FindInCapsule(Capsule(playerPos, VecOne, 0, player.Size))) do
        Land.SlotLandManager(player, entity)
    end
end

---@param player EntityPlayer
---@param ent Entity
---@param HopParams TEdithHopParryParams
---@param isInsidePerfectCapsule boolean
local function ImpreciseParryManager(player, ent, HopParams, isInsidePerfectCapsule)
    if ent:ToTear() then return end

    local modules = mod.Modules
    local Helpers = modules.HELPERS
    local StatusEffect = modules.STATUS_EFFECTS
    local tearsMultiplier = modules.PLAYER.GetplayerTears(player) / 2.73
    local cinderTime = modules.MATHS.SecondsToFrames(math.min(4 * tearsMultiplier, 12))

    local pushMultiplier = StatusEffect.EntHasStatusEffect(ent, status.CINDER) ? CINDER_PUSH_MULT : 1

    Helpers.TriggerPush(ent, player, IMPRECISE_PUSH * pushMultiplier)

    if not Helpers.IsEnemy(ent) then return end
    if isInsidePerfectCapsule then return end

    if HopParams.IsBlazingParry then
        ent:AddBurn(EntityRef(player), 123, 5)
    end

    ent:TakeDamage(HopParams.ParryDamage * IMPRECISE_DAMAGE_MULT, 0, EntityRef(player), 0)

    StatusEffect.SetStatusEffect(status.CINDER, ent, cinderTime, player)
end

---@param tear EntityTear
---@param HopParams TEdithHopParryParams
---@param hasBirthright boolean
local function ParryTear(tear, HopParams, hasBirthright)
    local chargeBonus = (HopParams.HopStaticCharge + HopParams.HopStaticBRCharge) / 100

    mod.Modules.HELPERS.BoostTear(tear, TEAR_BOOST_SPEED, TEAR_BOOST_DAMAGE + chargeBonus)

    if hasBirthright then
        tear:AddTearFlags(TearFlags.TEAR_BURN)
    end
end

---@param player EntityPlayer
---@param projectile EntityProjectile
---@param shouldTriggerFireJets boolean
local function ParryProjectile(player, projectile, shouldTriggerFireJets)
    local spawner = projectile.Parent or projectile.SpawnerEntity
    local target = spawner or mod.Modules.HELPERS.GetNearestEnemy(player) or projectile

    projectile.FallingAccel = -0.1
    projectile.FallingSpeed = 0
    projectile.Height = -23
    projectile:Deflect((target.Position - player.Position):Resized(25))

    if shouldTriggerFireJets then
        projectile:AddProjectileFlags(ProjectileFlags.FIRE_SPAWN)
    end
end

---@param ent Entity
---@param hpBefore number
---@param totalDamage number
---@return boolean
local function IsKillingParry(ent, hpBefore, totalDamage)
    if ent:IsDead() or ent.HitPoints <= 0 then return true end
    if ent.HitPoints < hpBefore then return false end

    return totalDamage >= hpBefore
end

---@param player EntityPlayer
---@param ent Entity
---@param HopParams TEdithHopParryParams
---@param hasBirthright boolean
local function ParryEnemy(player, ent, HopParams, hasBirthright)
    local modules = mod.Modules
    local playerRef = EntityRef(player)
    local damageFlag = hasBirthright ? DamageFlag.DAMAGE_FIRE : 0
    local cinderMultiplier = modules.STATUS_EFFECTS.EntHasStatusEffect(ent, status.CINDER) ? CINDER_DAMAGE_MULT : 1
    local hitDamage = HopParams.ParryDamage * cinderMultiplier
    local numTears = modules.PLAYER.GetNumTears(player)
    local hpBefore = ent.HitPoints

    sfx:Play(SoundEffect.SOUND_MEATY_DEATHS)

    for _ = 1, numTears do
        ent:TakeDamage(hitDamage, damageFlag, playerRef, 0)
    end

    if hasBirthright then
        ent:AddBurn(playerRef, 123, 5)
    end

    if IsKillingParry(ent, hpBefore, hitDamage * numTears) then
        Isaac.RunCallback(callbacks.PERFECT_PARRY_KILL, player, ent)
        modules.LAND.AddExtraGore(ent, player)
    end

    if HopParams.IsBlazingParry then
        modules.HELPERS.SpawnFireJet(ent.Position, HopParams.ParryDamage, 1, 1)
    end

    if ent.Type == EntityType.ENTITY_FIREPLACE and ent.Variant ~= 4 then
        ent:Kill()
    end
end

---@param ent Entity
local function ParryNeutralEntity(ent)
    if ent.Type == EntityType.ENTITY_STONEY then
        local npc = ent:ToNPC()
        if npc then
            npc.State = NpcState.STATE_SPECIAL
        end
    end

    if ent.Type == EntityType.ENTITY_SHOPKEEPER then
        ent:Kill()
    end

    local bomb = ent:ToBomb()
    if not bomb then return end

    bomb:SetExplosionCountdown(0)
    bomb.ExplosionDamage = bomb.ExplosionDamage * 1.25
end

---@param player EntityPlayer
---@param ent Entity
---@param HopParams TEdithHopParryParams
---@param isTaintedEdith boolean
---@param hasBirthright boolean
local function PerfectParryManager(player, ent, HopParams, isTaintedEdith, hasBirthright)
    if IsLudoTear(ent) then return end

    Isaac.RunCallback(callbacks.PERFECT_PARRY, player, ent, HopParams)

    local tear = ent:ToTear()
    if tear then
        ParryTear(tear, HopParams, hasBirthright)
        return
    end

    local projectile = ent:ToProjectile()
    if projectile then
        local shouldTriggerFireJets = (isTaintedEdith and hasBirthright) or mod.Modules.PLAYER.IsJudasWithBirthright(player)

        ParryProjectile(player, projectile, shouldTriggerFireJets)
        return
    end

    if mod.Modules.HELPERS.IsEnemy(ent) then
        ParryEnemy(player, ent, HopParams, hasBirthright)
        return
    end

    ParryNeutralEntity(ent)
end

---@param player EntityPlayer
---@param entities Entity[]
---@param knockback number
local function TriggerParryKnockback(player, entities, knockback)
    mod.Modules.LAND.TriggerLandenemyJump(player, entities, knockback, 8, 2)
end

---@param player EntityPlayer
---@param perfectParry boolean
local function PerfectParryFeedback(player, perfectParry)
    if not perfectParry then return end

    game:MakeShockwave(player.Position, 0.035, 0.025, 2)

    local Helpers = mod.Modules.HELPERS
    if not Helpers.GetConfigData(ConfigDataTypes.TEDITH).EnableParryFlash then return end

    Helpers.TriggerPerfectParryFlash(player)
end

---Manages Tainted Edith and Burnt Hood parry landings.
---@param player EntityPlayer
---@param hopParams TEdithHopParryParams
---@param isTaintedEdith? boolean
---@return boolean? perfectParry
---@return boolean? enemiesInImpreciseParry
---@return ParryTypes? parryType
function Parry.ParryLandManager(player, hopParams, isTaintedEdith)
    if not player or not player:ToPlayer() then return end

    isTaintedEdith = isTaintedEdith == true

    local playerPos = player.Position
    local hasBirthright = mod.Modules.PLAYER.PlayerHasBirthright(player)

    hopParams.ParryDamage = CalcParryDamage(player, hopParams, isTaintedEdith)
    hopParams.ParriedEnemies = FindParryEntities(playerPos, misc.PerfectParryRadius)
    hopParams.ImpreciseParriedEnemies = FindParryEntities(playerPos, misc.ImpreciseParryRadius)

    local perfectEntitySet = BuildEntityHashSet(hopParams.ParriedEnemies)

    hopParams.ParryCooldown = nil

    Isaac.RunCallback(callbacks.POST_PARRY_LAND, player, hopParams)

    local parryType = Parry.GetParryType(hopParams)
    local perfectParry = IsPerfectType(parryType)
    local enemiesInImpreciseParry = #hopParams.ImpreciseParriedEnemies > 0

    if enemiesInImpreciseParry then
        ParryLandInteractions(player)
    end

    for _, entity in ipairs(hopParams.ImpreciseParriedEnemies) do
        local isInsidePerfectCapsule = perfectEntitySet[GetPtrHash(entity)] == true
        ImpreciseParryManager(player, entity, hopParams, isInsidePerfectCapsule)
    end

    for _, entity in ipairs(hopParams.ParriedEnemies) do
        PerfectParryManager(player, entity, hopParams, isTaintedEdith, hasBirthright)
    end

    TriggerParryKnockback(player, hopParams.ImpreciseParriedEnemies, hopParams.ParryKnockback)
    TriggerParryKnockback(player, hopParams.ParriedEnemies, hopParams.ParryKnockback)

    hopParams.HasSpeedChargeBonus = perfectParry
    player:SetMinDamageCooldown(perfectParry ? PERFECT_IFRAMES : IMPRECISE_IFRAMES)
    PerfectParryFeedback(player, perfectParry)

    hopParams.ParryCooldown = hopParams.ParryCooldown or CalcParryCooldown(hopParams, isTaintedEdith, perfectParry)
    data(player).MaxParryCooldown = hopParams.ParryCooldown

    hopParams.IsParryJump = false
    hopParams.ParriedEnemies = {}
    hopParams.ImpreciseParriedEnemies = {}

    return perfectParry, enemiesInImpreciseParry, parryType
end

return Parry