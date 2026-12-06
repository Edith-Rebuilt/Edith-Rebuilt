---@type ModReference | table
EdithRebuilt.SaltHearts = RegisterMod("Edith: Rebuilt (Salt Hearts)", 1)

local scriptsPath = "resources.scripts."
local CRemixPath = scriptsPath .. "compat.CommunityRemix.scripts."

local loader = EdithRebuilt.PatchesLoader

local entries = loader.PreloadScripts({
    CRemixPath .. "Enums",
    CRemixPath .. "Clot",
    CRemixPath .. "Health",
    CRemixPath .. "Replace",
    CRemixPath .. "Unlock",
})

local failsafe = loader.PreloadScripts({
    CRemixPath .. "Failsafe"
})

local function CRemixCompat()
    loader.ApplyScripts(entries, EdithRebuilt.SaltHearts)

    EdithRebuilt.LogVersion(
        "Community Remix module (Salt Hearts + Clot) ", 
        {1, 1, 0, ""}, 
        false, 
        EdithRebuilt.SaltHearts
    )
end

local function CRemixFailsafe()
    loader.ApplyScripts(failsafe, EdithRebuilt.SaltHearts)
end

EdithRebuilt.PatchesLoader.RegisterPatch("communityRemix", CRemixCompat, CRemixFailsafe)