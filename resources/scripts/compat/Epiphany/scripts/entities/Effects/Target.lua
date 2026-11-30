local pointerVariant = EdithRebuilt.Epiphany.Enums.EffectVariant.EFFECT_EDITH_C_TARGET
return function ()
    EdithRebuilt.RegisterPointer(pointerVariant, {
        Kind = "Target",
        DoorRadius = 28,
        ConfigType = EdithRebuilt.Enums.ConfigDataTypes.EDITH,
    })
end