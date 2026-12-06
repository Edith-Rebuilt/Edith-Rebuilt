---@type ModReference | table
EdithRebuilt.Epiphany = RegisterMod("Edith: Rebuilt (Epiphany)", 1)

local epiphanyPath = "resources.scripts.compat.Epiphany.scripts."

EdithRebuilt.Epiphany.Modules = {
    BOUNCE = include("resources.scripts.compat.Epiphany.scripts.functions.Bounce"),
    TARGET = include("resources.scripts.compat.Epiphany.scripts.functions.Target"),
    TR_EDITH = include("resources.scripts.compat.Epiphany.scripts.functions.TREdith"),
}

local loader = EdithRebuilt.PatchesLoader
local entries = loader.PreloadScripts({
	epiphanyPath .. "enums",
	epiphanyPath .. "entities.Players.Edith_C",
	epiphanyPath .. "entities.Effects.Target",

	epiphanyPath .. "collectibles.items.SpiceChamber",
})

local function RegisterTREdith()
    local TREdithID = EdithRebuilt.Epiphany.Enums.PlayerType.PLAYER_EDITH_C

    local table = {
        charName = "EDITH",
        charID = TREdithID,
        taintedID = EdithRebuilt.Enums.PlayerType.PLAYER_EDITH_B,
        playerAnm2 = "gfx/EdithTarnishedAnim.anm2",
        menuGraphics = "gfx/Epiphany/ui/menu_edith.anm2", 
        floorTutorial = "gfx/Epiphany/grid/tutorial_Edith.anm2",
        unlockChecker = function() return true end,
    }
    Epiphany.API.AddCharacter(table)

    EdithRebuilt.Modules.PLAYER.RegisterEdithType(TREdithID)
end

local function EpiphanyCompat()
    if tonumber(Epiphany.WAVE_NUMBER) < 8 then return end

	local version = { 1, 0, 0, "" }
	local beta = true

    RegisterTREdith()

    EdithRebuilt.LogVersion("Epiphany module (Tarnished Edith + unlocks) ", {1, 0, 0, ""}, true, EdithRebuilt.Epiphany)

	loader.ApplyScripts(entries, EdithRebuilt.Epiphany)
end

local function EpiphanyFailsafe()
	EdithRebuilt.Epiphany = nil
end

loader.RegisterPatch("Epiphany", EpiphanyCompat, EpiphanyFailsafe)