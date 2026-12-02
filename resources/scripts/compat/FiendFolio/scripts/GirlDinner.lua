local mod = EdithRebuilt

local Player = mod.Modules.PLAYER

return {
    {
        ---@param pickup EntityPickup
        ---@param collider Entity
        func = function (_, pickup, collider)
            if pickup.SubType ~= FiendFolio.ITEM.COLLECTIBLE.GIRL_DINNER then return end

            local player = collider:ToPlayer()

            if not player then return end
            if not Player.IsAnyEdith(player) then return end
            FiendFolio:GetEntityData(player).randomGirlDecided = true
        end,
        priority = CallbackPriority.IMPORTANT,
        callback = ModCallbacks.MC_PRE_PICKUP_COLLISION,
        param = PickupVariant.PICKUP_COLLECTIBLE
    }
}