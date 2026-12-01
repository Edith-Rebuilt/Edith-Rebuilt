
return function ()
    local mod = EdithRebuilt
    local enums = mod.Enums
    local items = enums.CollectibleType

    FiendFolio:AddStackableItems({
        items.COLLECTIBLE_MOLTEN_CORE,
        items.COLLECTIBLE_SALT_HEART,
    })
end