local mod = EdithRebuilt
local enums = mod.Enums
local utils = enums.Utils
local tables = enums.Tables
local misc = enums.Misc
local parryTypes = enums.ParryTypes

local Pallete = mod.Pallete

local game = utils.Game
local sfx = utils.SFX
local room = utils.Room

local jumpTags = tables.JumpTags

local modules = mod.Modules
local VecDir = modules.VEC_DIR
local maths = modules.MATHS
local Land = modules.LAND
local Player = modules.PLAYER
local TargetArrow = modules.TARGET_ARROW
local TEdithMod = modules.TEDITH
local Helpers = modules.HELPERS
local effects = modules.STATUS_EFFECTS
local BitMask = modules.BIT_MASK
local Jump = modules.JUMP
local ParryHop = modules.PARRY_HOP

local data = mod.DataHolder.GetEntityData

local Colors = {
	Cooldown = Color(1, 1, 1, 1, 0.3),
	HopDashStop = Color(1, 1, 1, 1, 0, 0.1, 0.3),
	Redirection = Color(1, 1, 1, 1, 0.3, 0.3, 0.3),
	CoolingComplete = Color(1, 1, 1, 1, 0.1, 0.2, 0.25),
}

local PARRY_KILL_CHECK_DELAY = 3 -- frames de margen antes de comprobar si el enemigo marcado sigue vivo

---@param player EntityPlayer
---@param params TEdithHopParryParams
local function IsTEdithMovingFastEnough(player, params)
	return TEdithMod.GetHopDashCharge(player, false, false) >= 20
end	

---@param ent Entity
mod:AddCallback(enums.Callbacks.PERFECT_PARRY_KILL, function(_, _, ent)
	data(ent).KilledByParry = game:GetFrameCount() -- frame del parry
end)

mod:AddCallback(ModCallbacks.MC_PRE_NPC_UPDATE, function(_, npc)
	local npcData = data(npc)
	local parryFrame = npcData.KilledByParry
	if not parryFrame then return end

	-- Si pasado un margen sigue vivo, el parry no lo mató: se quita la marca
	if game:GetFrameCount() > parryFrame + PARRY_KILL_CHECK_DELAY and not npc:IsDead() and npc.HitPoints > 0 then
		npcData.KilledByParry = nil
		return
	end

	if npc:IsBoss() then return end
	if not effects.EntHasStatusEffect(npc, "Cinder") then return end

	return true
end)

---@param player EntityPlayer
---@param forceStopHops boolean
local function ResetTEdithPlayer(player, forceStopHops)
	data(player).PressCount = 0
	if forceStopHops then
		TEdithMod.StopTEdithHops(player, 0, true, true, true)
	end
end

---@param player EntityPlayer
---@param arrow EntityEffect?
---@param HopParams table
local function ManageHopDashCharge(player, arrow, HopParams)
	if arrow then
		TEdithMod.HopDashChargeManager(player, arrow, HopParams)
	else
		TEdithMod.HopDashMovementManager(player, HopParams)
		if TEdithMod.GetHopDashCharge(player, false) < 10 then
			HopParams.HopMoveCharge = 0
			HopParams.HopStaticCharge = 0
			HopParams.HopDirection = Vector.Zero
		end
	end
end

---@param player EntityPlayer
local function SetEdithSprite(player)
	if player.FrameCount > 0 then return end
	Player.SetCustomSprite(player, true)
end

---@param player EntityPlayer
---@param HopParams TEdithHopParryParams
---@param heat number
local function TEdithCooling(player, HopParams, heat)
	if player.FrameCount % 6 ~= 0 then return end
	if heat <= 0 then return end

	local mult = Player.HasBirthcake(player) ? 1.5 : 1
	local decreaser = (HopParams.IsHoping ? 0.02 : 0.01) * mult

	if heat <= decreaser then
		sfx:Play(SoundEffect.SOUND_STEAM_HALFSEC, 0.25, 2, false, 0.5)
		player:SetColor(Colors.CoolingComplete, 5, 1, true, true)
	end

	TEdithMod.AddParryHeat(player, -decreaser)
end

---@param player EntityPlayer
---@param heat number
---@param pData table
local function SmokeParticles(player, heat, pData)
	pData.Clouds = pData.Clouds or Pallete:CreateParticleEmitter("gfx/effects/Cloud.png")
	
	local rng = player:GetDropRNG()
	local clouds = pData.Clouds

	if clouds:IsDestroyed() then
		pData.Clouds = Pallete:CreateParticleEmitter("gfx/effects/Cloud.png")
	end

	if not clouds:IsPlaying() then
		clouds:Play()
	end

	local playerScale = player.SpriteScale

	local smokeColor = 1 - (0.5 * heat)
	local smokeSize = 0.5 + (0.1 * heat)

	local randomSize = modules.RNG.RandomFloat(rng, 0.7, 1.3)

	clouds.ParticleRate = 1 + (5 * heat) + (math.ceil(rng:RandomInt(2, 4) * heat))
	clouds.StartSpeed = (rng:RandomInt(3, 6) + (5 * (heat))) * math.min(randomSize, 1)
	clouds.Position = player.Position - Vector(0, 30 * playerScale.Y)
	clouds.DirectionSpread = 15
	clouds.StartColor = KColor(smokeColor, smokeColor, smokeColor, 1)
	clouds.StartScale = Vector(smokeSize * randomSize, smokeSize * modules.RNG.RandomFloat(rng, 0.9, 1.1)) * playerScale * modules.RNG.RandomFloat(rng, 0.9, 1.1)
	clouds.Lifetime = 20 + (5 * heat)
	clouds.StartRotation = modules.RNG.RandomFloat(rng, 0, 360)
	clouds.IsWorldSpace = true
	clouds.Orientation = player.Velocity.X * 3
 
	clouds.ColorOverLifetime.Enabled = true
	clouds.ColorOverLifetime.Gradient = {
		AlphaKeys = {
			{ Time = 0, Value = 0 },
			{ Time = 0.3, Value = 1 },
			{ Time = 1, Value = 0 },
		},
		ColorKeys = {
			{ Time = 0, Value = KColor(1, 1, 1, 1) },
			{ Time = 1, Value = KColor(1, 1, 1, 1) }
		}
	}

	clouds.ScaleOverLifetime.Enabled = true 
	clouds.ScaleOverLifetime.Keys = {
		{ Time = 0, Value = Vector(1, 1) },
		{ Time = 1, Value = Vector(1.5, 1.5) }
	}
end

---@param player EntityPlayer
---@param heat number
---@param pData table
local function EmberParticles(player, heat, pData)	
	pData.Embers = pData.Embers or Pallete:CreateParticleEmitter("gfx/effects/TinyBug.png")

	local rng = player:GetDropRNG()
	local embers = pData.Embers 

	if embers:IsDestroyed() then
		pData.Embers = Pallete:CreateParticleEmitter("gfx/effects/TinyBug.png")
	end

	if not embers:IsPlaying() then
		embers:Play()
	end

	local playerScale = player.SpriteScale

	embers.ParticleRate = 2 + (8 * heat) + (math.ceil(rng:RandomInt(2, 4) * heat))
	embers.StartSpeed = 3
	embers.Position = player.Position - Vector(0, 40 * playerScale.Y) + (RandomVector() * 10)
	embers.DirectionSpread = 10
	embers.StartColor = KColor(1, 0.9, 0, 1)
	embers.Lifetime = 10 + (10 * heat)
	embers.IsWorldSpace = true
	embers.Orientation = player.Velocity.X * 3

	embers.ColorOverLifetime.Enabled = true
	embers.ColorOverLifetime.Gradient = {
		AlphaKeys = {
			{ Time = 0, Value = 0 },
			{ Time = 0.03, Value = 1 },
			{ Time = 1, Value = 0.3 },
		},
		ColorKeys = {
			{ Time = 0, Value = KColor(1, 1, 1, 1) },
			{ Time = 0.7, Value = KColor(1, 0, 0, 1) },
			{ Time = 0.8, Value = KColor(0, 0, 0, 1) }
		}
	}
end

---@param player EntityPlayer
---@param heat number
local function TEdithColorHeat(player, heat)
	local color = player.Color

	color:SetOffset(color.RO + 0.5 * heat, color.GO + 0.05 * heat, 0)
	player:SetColor(color, 1, 10, true, false)
end

---@param player EntityPlayer
---@param heat number
local function TEdithHeatVFX(player, heat)
	local pData = data(player)
	if heat <= 0 then
		if pData.Clouds then
			pData.Clouds:Stop()
		end
		if pData.Embers then
			pData.Embers:Stop()
		end

		return
	end

	TEdithColorHeat(player, heat)
	EmberParticles(player, heat, pData)
	SmokeParticles(player, heat, pData)
end

Pseudotrail.RegisterShader("EdithRebuilt.Rainbow", "shaders/edith_rainbow_afterimage", {
	Hue = 0,
	Strength = 1,
	Glow = 0.25,
})

---@param player EntityPlayer
---@param params TEdithHopParryParams
local function ManageTEdithAfterImages(player, params)
	if not params.IsHoping or not IsTEdithMovingFastEnough(player, params) then 
		Pseudotrail.Stop(player)
		return
	end

	if Pseudotrail.IsActive(player) then return end

	local charge = TEdithMod.GetHopDashCharge(player, false) / 100

	Pseudotrail.Start(player, { 
		Spacing = math.ceil(20 * charge), 
		Lifetime = math.ceil(10 * charge),
		MaxImages = 16,
		StartAlpha = 1,
		-- Shader = "EdithRebuilt.Rainbow",
		-- ShaderParams = {
		-- 	Hue = function(image, t) return (image.SpawnFrame * 0.01) % 1 end,
		-- 	Glow = charge / 2,
		-- 	Strength = charge
		-- }
	})
end

---@param player EntityPlayer
mod:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, function(_, player)
	if not Player.IsEdith(player, true) then return end	

	local HopParams = TEdithMod.GetHopParryParams(player)
	local arrow = TargetArrow.GetEdithTarget(player, true)
	local heat = TEdithMod.GetParryHeat(player)

	Player.ManageLeoEffect(player)

	TEdithCooling(player, HopParams, heat)
	SetEdithSprite(player)
	TEdithHeatVFX(player, heat)
	ManageHopDashCharge(player, arrow, HopParams)
	ManageTEdithAfterImages(player, HopParams)
	TEdithMod.ParryCooldownManager(player, HopParams)
end)

---@param player EntityPlayer
---@param playerData table
---@param HopParams table
---@param IsGrudge boolean
---@param jumpData JumpData
local function ManageParryInput(player, playerData, HopParams, IsGrudge, jumpData)
	if Helpers.IsKeyStompTriggered(player) then
		local isCurrentJumpParry = Jump.IsSpecificJump(JumpLib:GetData(player), jumpTags.TEdithJump)
		local cooldown = HopParams.ParryCooldown
		local maxCooldown = playerData.MaxParryCooldown

		if cooldown == 0 and not isCurrentJumpParry and not HopParams.IsParryJump then
			TEdithMod.ParryTriggerManager(player, IsGrudge, HopParams, jumpData)
		elseif maxCooldown and (cooldown > 0 and cooldown >= maxCooldown - 6) then
			player:SetColor(Colors.Cooldown, 3, 1, true, false)
			playerData.StoredInput = true
		end
	elseif playerData.StoredInput and HopParams.ParryCooldown <= 0 then
		TEdithMod.ParryTriggerManager(player, IsGrudge, HopParams, jumpData)
		playerData.StoredInput = false
	end
end

---@param player EntityPlayer
---@param HopParams TEdithHopParryParams
---@param MiscConfig MiscData
local function ManageGrudgeEffects(player, HopParams, MiscConfig)
	if not Helpers.IsGrudgeChallenge() then return end
	if not HopParams.GrudgeDash then return end
	if data(player).IsRedirectioningMove then return end

	if MiscConfig and MiscConfig.EnableShakescreen and HopParams.HopMoveCharge > 50 then
		game:ShakeScreen(2)
	end
	sfx:Play(SoundEffect.SOUND_STONE_IMPACT, 0.3, 0, false, 1.2)
end

---@param player EntityPlayer
---@param HopParams TEdithHopParryParams
---@param arrow EntityEffect?
local function ManageHeadDirection(player, HopParams, arrow)
	if Player.IsPlayerShooting(player) then return end

	local faceDirection = VecDir.VectorToDirection(HopParams.HopDirection)
	local chosenDir = faceDirection or Direction.DOWN

	if HopParams.IsHoping or (arrow and arrow.Visible == true) then
		chosenDir = faceDirection or Direction.DOWN
	elseif VecDir.VectorEquals(HopParams.HopDirection, Vector.Zero) then
		chosenDir = Direction.DOWN
	end

	player:SetHeadDirection(chosenDir, 1, true)
end

local StopDashAnimations = {
	["MinecartEnter"] = true,
	["TeleportUp"] = true,
	["TeleportDown"] = true,
}

local function ManageStopAnimations(player)
	if not Helpers.When(player:GetSprite():GetAnimation(), StopDashAnimations, false) then return end

	TEdithMod.StopTEdithHops(player, 0, true, true)
end

---@param player EntityPlayer
---@param pData table
---@param arrow EntityEffect?
---@param isArrowMoving boolean
local function ManageTargetCleanup(player, pData, arrow, isArrowMoving)
	if not arrow or isArrowMoving then return end

	TargetArrow.RemoveEdithTarget(player, true)

	if (pData.IsRedirectioningMove and pData.PressCount <= 10) then
		TEdithMod.StopTEdithHops(player, 20, false, true, true)
		player:MultiplyFriction(0.05)
		player:SetColor(Colors.HopDashStop, 5, 1000, true, false)
	end

	pData.PressCount = 0
end

---@param player EntityPlayer
---@param pData table
---@param isArrowMoving boolean
local function ManageRedirectionInput(player, pData, isArrowMoving)
	if not isArrowMoving then return end

	pData.PressCount = pData.PressCount + 1

	if not pData.IsRedirectioningMove then return end

	if pData.PressCount == 5 then
		player:SetColor(Colors.Redirection, 5, 1000, true, false)
	elseif pData.PressCount <= 2 then
		player:SetMinDamageCooldown(15)
		player:MultiplyFriction(0.05)
	end
end

---@param player EntityPlayer
---@param isArrowMoving boolean
local function ArrowSpawnManager(player, isArrowMoving)
	if not isArrowMoving then return end 
	if player.ControlsCooldown > 0 then return end

	TargetArrow.SpawnEdithTarget(player, true)
end

---@param player EntityPlayer
---@param pData table
---@param arrow EntityEffect
local function SetRedirectValues(player, pData, arrow)
	local CanRedirectMove = TEdithMod.GetHopDashCharge(player, false) > 0 and TEdithMod.GetHopDashCharge(player, true) <= 0

	pData.IsRedirectioningMove = CanRedirectMove and (arrow ~= nil)
	pData.PressCount = pData.PressCount or 0
end

---@param player EntityPlayer
local function PitfallJumpStop(player)
	if not player:GetSprite():IsPlaying("FallIn") then return end
	TEdithMod.StopTEdithHops(player, 9, true, true, true)
end

---@param player EntityPlayer
mod:AddCallback(ModCallbacks.MC_POST_PLAYER_UPDATE, function(_, player)	
	if not Player.IsEdith(player, true) then return end

	local HopParams = TEdithMod.GetHopParryParams(player)
	local MiscConfig = Helpers.GetConfigData("MiscData") ---@cast MiscConfig MiscData
	local arrow = TargetArrow.GetEdithTarget(player, true)
	local IsGrudge = Helpers.IsGrudgeChallenge()
	local isArrowMoving = TargetArrow.IsEdithTargetMoving(player)
	local pData = data(player)

	TEdithMod.ArrowMovementManager(player, HopParams)

	ManageParryInput(player, data(player), HopParams, IsGrudge, JumpLib:GetData(player))
	if HopParams.IsHoping then
		TEdithMod.ResetHopDashCharge(player, false, true)
	end

	PitfallJumpStop(player)
	SetRedirectValues(player, pData, arrow)
	ManageTargetCleanup(player, pData, arrow, isArrowMoving)
	ArrowSpawnManager(player, isArrowMoving)	
	ManageRedirectionInput(player, pData, isArrowMoving)
	ManageGrudgeEffects(player, HopParams, MiscConfig)
	ManageHeadDirection(player, HopParams, arrow)
	ManageStopAnimations(player)
end)

---@param isLevelCallback boolean
local function RoomFloorStopManager(isLevelCallback)
	local isDungeon = room:GetType() == RoomType.ROOM_DUNGEON
	local forceStop = isLevelCallback or isDungeon

	Player.ForEachPlayerType(function(player)
		ResetTEdithPlayer(player, forceStop or TEdithMod.GetHopDashCharge(player, false) < 50)
	end, enums.PlayerType.PLAYER_EDITH_B)
end

mod:AddCallback(ModCallbacks.MC_POST_PLAYER_NEW_ROOM_TEMP_EFFECTS, function ()
	Player.ForEachPlayerType(function (player)
		if utils.Level:GetCurrentRoomDesc().Data.Name ~= "Mirror Room" then return end

		local params = TEdithMod.GetHopParryParams(player)

		for i = 0, DoorSlot.NUM_DOOR_SLOTS do
			local door = room:GetDoor(i)

			if not door then continue end
			if not string.find(door:GetSprite():GetLayer(0):GetSpritesheetPath(), "mirror") then break end
			if door.Position:DistanceSquared(player.Position) > 1600 then break end			

			params.HopDirection.X = -params.HopDirection.X
			player:SetHeadDirection(VecDir.VectorToDirection(params.HopDirection), 2, true)
		end
	end, enums.PlayerType.PLAYER_EDITH_B)

	RoomFloorStopManager(false)
end)
mod:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, function ()
	RoomFloorStopManager(true)
end)

local damageBase = 5.25
local VecOne = Vector.One

---@param player EntityPlayer
---@param jumpData JumpData
---@param params TEdithHopParryParams
local function OnHopLand(player, jumpData, params)
	if not Jump.IsSpecificJump(jumpData, jumpTags.TEdithHop) then return end

	local tearRange = player.TearRange / 40
	local Knockbackbase = (player.ShotSpeed * 10) + 8
	local Charge = TEdithMod.GetHopDashCharge(player, false, false)
	local chargeDiv = Charge / 100
	local BRCharge = params.HopMoveBRCharge / 100
	local BRMult = 1 + BRCharge
	local damageFormula = (((damageBase + player.Damage) / 2) * (TEdithMod.HopCurve(chargeDiv))) * BRMult

	params.HopDamage = damageFormula
	params.HopKnockback = Knockbackbase * maths.exp(chargeDiv, 1, 1.5)
	params.HopRadius = math.min((30 + (tearRange - 9)), 35)

	player:SpawnWaterImpactEffects(player.Position, VecOne, 1)
	Land.LandFeedbackManager(player, Land.GetLandSoundTable(true), misc.BurntSaltColor, jumpData)
	ParryHop.TaintedEdithHop(player, params)
end

---@param player EntityPlayer
---@param jumpData JumpData
---@param params TEdithHopParryParams
local function OnParryLand(player, jumpData, params)
	if not Jump.IsSpecificJump(jumpData, jumpTags.TEdithJump) then return end

	if TargetArrow.GetEdithTarget(player, true) then
		TEdithMod.ResetHopDashCharge(player, true, true)
	end

	local perfectParry, _ = ParryHop.ParryLandManager(player, params, true)

	Land.LandFeedbackManager(player, Land.GetLandSoundTable(true, perfectParry), misc.BurntSaltColor, jumpData, perfectParry)
end

local HeatAdders = {
	[parryTypes.IMPRECISE] = 0.1,
	[parryTypes.PERFECT] = 0.25,
	[parryTypes.PERFECT_TEAR] = 0.35,
}

---@param player EntityPlayer
---@param parryType ParryTypes
local function OverHeatManager(player, parryType)
	local adder = Helpers.When(parryType, HeatAdders)
	if not adder then return end

	local mult = Player.HasBirthcake(player) ? 0.75 : 1

	TEdithMod.AddParryHeat(player, adder * mult)
end

mod:AddCallback(enums.Callbacks.POST_PARRY_LAND, function(_, player)
	local parryType = ParryHop.GetParryType(TEdithMod.GetHopParryParams(player))
	OverHeatManager(player, parryType)
end)

---@param ent Entity
---@param jumpData JumpData
mod:AddCallback(JumpLib.Callbacks.ENTITY_LAND, function(_, ent, jumpData)
	local player = ent:ToPlayer()

	if not player then return end

	local HopParams = TEdithMod.GetHopParryParams(player)

	TEdithMod.BlazingParryManager(player, HopParams)
	OnHopLand(player, jumpData, HopParams)
	OnParryLand(player, jumpData, HopParams)
end)

---@param player EntityPlayer
---@param flags DamageFlag
---@param source EntityRef
---@return boolean?
mod:AddCallback(ModCallbacks.MC_PRE_PLAYER_TAKE_DMG, function (_, player, _, flags, source)
	if source.Type == EntityType.ENTITY_SLOT then return end
	if not Player.IsEdith(player, true) then return end

	local HopParams = TEdithMod.GetHopParryParams(player)

	if data(player).IsRedirectioningMove then return end
	if not (HopParams.IsHoping == true and HopParams.HopMoveCharge >= 20) then return end
	if BitMask.HasBitFlags(flags, DamageFlag.DAMAGE_RED_HEARTS --[[@as BitSet128]]) then return end
	return false
end)

---@param playerData table
local function SetChargeBars(playerData)
	playerData.ChargeBar = playerData.ChargeBar or Sprite("gfx/TEdithChargebar.anm2", true)
	playerData.BRChargeBar = playerData.BRChargeBar or Sprite("gfx/TEdithBRChargebar.anm2", true)
end	

local function GetMainChargeOffset(player, playerData)
	local isBRChargeBarAnimFinished = Player.PlayerHasBirthright(player) and not playerData.BRChargeBar:IsFinished("Disappear")

	return isBRChargeBarAnimFinished ? misc.ChargeBarleftVector : misc.ChargeBarcenterVector
end

local function RenderChargeBars(playerData, playerpos, offset, dashCharge, dashBRCharge)
	HudHelper.RenderChargeBar(playerData.ChargeBar, dashCharge, 100, playerpos + offset)
	HudHelper.RenderChargeBar(playerData.BRChargeBar, dashBRCharge, 100, playerpos + misc.ChargeBarrightVector)
end

mod:AddCallback(ModCallbacks.MC_POST_RENDER, function()
	Player.ForEachPlayerType(function(player)
		if RoomTransition:GetTransitionMode() == 3 then return end

		local hopParams = TEdithMod.GetHopParryParams(player)
		local playerData = data(player)
		local dashCharge = hopParams.HopStaticCharge
		local dashBRCharge = hopParams.HopStaticBRCharge

		if not dashCharge or not dashBRCharge then return end

		SetChargeBars(playerData)
		local playerpos = Player.GetPlayerRenderPos(player)
		local offset = GetMainChargeOffset(player, playerData)

		RenderChargeBars(playerData, playerpos, offset, dashCharge, dashBRCharge)
	end, enums.PlayerType.PLAYER_EDITH_B)
end)

---@param player EntityPlayer
---@param grid GridEntity
mod:AddCallback(ModCallbacks.MC_PRE_PLAYER_GRID_COLLISION, function(_, player, _, grid)
	if not grid then return end
	if not Player.IsEdith(player, true) then return end
	
	local playerData = data(player)
	local params = TEdithMod.GetHopParryParams(player)
	local isMoving = params.IsHoping or params.GrudgeDash
	local rock = grid:ToRock()
	local poop = grid:ToPoop()
	local tnt = grid:ToTNT()
	local IsJumping = Jump.IsJumping(player)

	if not IsTEdithMovingFastEnough(player, params) then return end
	if not isMoving then return end

	if rock or poop or tnt then
		grid:Destroy()
	else
		if not IsJumping then
			TEdithMod.StopTEdithHops(player, 20, true, not playerData.TaintedEdithTarget, true)
		end
	end
end)

---@param player EntityPlayer
---@param collider Entity
mod:AddCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, function(_, player, collider)
	if not Player.IsEdith(player, true) then return end
	if collider.Type ~= EntityType.ENTITY_FIREPLACE then return end
	if collider.Variant ~= 4 then return end
	if player:HasInstantDeathCurse() then return end

	TEdithMod.StopTEdithHops(player, 20, true, true, true)
end)

---@param fam EntityFamiliar
local function IsWisp(fam)
	local var = fam.Variant
	return var == FamiliarVariant.WISP or var == FamiliarVariant.ITEM_WISP
end

---@param player EntityPlayer
---@param ent Entity
local function StopVel(player, ent)
	if not Player.IsEdith(player, true) then return end
	if ent.Velocity:LengthSquared() <= 2500 then return end
	ent.Velocity = Vector.Zero
end

---@param fam EntityFamiliar
mod:AddCallback(ModCallbacks.MC_FAMILIAR_UPDATE, function (_, fam)
	if not IsWisp(fam) then return end
	local player = fam.Player

	if not player then return end

	StopVel(player, fam)
end)

---@param npc EntityNPC
mod:AddCallback(ModCallbacks.MC_NPC_UPDATE, function (_, npc)
	local player = npc:GetPlayerTarget():ToPlayer()

	if not player then return end

	StopVel(player, npc)
end, EntityType.ENTITY_WILLO)

mod:AddCallback(ModCallbacks.MC_POST_RENDER, function()
	if ItemOverlay.GetOverlayID() ~= enums.Giantbook.PERFECT_PARRY then return end

	local overlaySprite = ItemOverlay.GetSprite()
	local frame = overlaySprite:GetFrame()

	if frame == 0 then
		local tEdithConfig = Helpers.GetConfigData(enums.ConfigDataTypes.TEDITH) --[[@as TEdithData]]
		local color = tEdithConfig.ParryFlashColor
		local contrast = tEdithConfig.ParryFlashContrast
		local brightness = tEdithConfig.ParryFlashBrightness

		game:SetColorModifier(ColorModifier(color.r, color.g, color.b, color.a, brightness, contrast), true, 1)
		Isaac.CreateTimer(function ()
			room:UpdateColorModifier(true, true, 0.15)
		end, 1, 1, false)
	elseif frame == 2 then
		overlaySprite:Stop(true)
		overlaySprite:Reset()
	end
end)

mod:AddCallback(ModCallbacks.MC_PRE_PLAYER_COLLISION, function(_, player, collider, low)
	local pickup = collider:ToPickup()

	if not pickup then return end
	if not Player.IsEdith(player, true) then return end
	if not (TEdithMod.GetHopParryParams(player).IsHoping or data(player).IsRedirectioningMove) then return end
	if not Helpers.IsNotMovementPickup(pickup) then return end

	pickup.Wait = 1

	return true
end)