EdithRebuilt.Epiphany.Enums = {
    PlayerType = {
        PLAYER_EDITH_C = Isaac.GetPlayerTypeByName("Edith​​​​"),
    },
    CollectibleType = {
        COLLECTIBLE_SPICE_CHAMBER = Isaac.GetItemIdByName("Spice Chamber"),
    },
    EffectVariant = {
        EFFECT_EDITH_C_TARGET = Isaac.GetEntityVariantByName("TR. Edith Target"),
    },
    Callbacks = {
        -- Called everytime TR. Edith hits a grid entity
		---* player `EntityPlayer`
		---* grid `GridEntity`
		---* params `TREdithFlingStrikeParams`
		STRIKE_HIT_GRID = "EdithRebuilt_STRIKE_HIT_GRID", --(player: EntityPlayer, grid: GridEntity, params)

		--- Called everytime TR. Edith hits an enemy
		---* player `EntityPlayer`
		---* ent `Entity`
		---* params `TREdithFlingStrikeParams`
		STRIKE_HIT_ENEMY = "EdithRebuilt_STRIKE_HIT_ENEMY",

		--- Called everytime TR. Edith kills an enemy with the Strike
		---* player `EntityPlayer`
		---* ent `Entity`
		---* params `TREdithFlingStrikeParams`
		STRIKE_KILL_ENEMY = "EdithRebuilt_STRIKE_KILL_ENEMY",

		--- Called everytime TR. Edith triggers a Burst
		---* player `EntityPlayer`
		---* params `TREdithFlingStrikeParams`
		BURST_TRIGGER = "EdithRebuilt_BURST_TRIGGER",

		--- Called everytime TR. Edith triggers a Burst
		---* player `EntityPlayer`
		---* params `TREdithFlingStrikeParams`
		BURST_PUSH_ENEMY = "EdithRebuilt_BURST_PUSH_ENEMY",
    }, --[=[@as ModCallbacks[]]=] 
    SoundEffect = {
		SOUND_JARONA = Isaac.GetSoundIdByName("Jarona"),
		SOUND_REVOLVER_CHANGE_GENERIC = Isaac.GetSoundIdByName("RevolverChangeGeneric")
    }
}