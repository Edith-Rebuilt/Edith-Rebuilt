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
    local version = { 1, 1, 0, "" }

    loader.ApplyScripts(entries, EdithRebuilt.SaltHearts)

    local beta = false
    EdithRebuilt.SaltHearts.Version = "v" .. version[1].. "." .. version[2] .. "." .. version[3] .. version[4] .. (beta and "β" or "")

    local message = "Community Remix module (Salt Hearts + Clot) " .. EdithRebuilt.SaltHearts.Version .. " loaded correctly"

    EdithRebuilt.Log(message)
end

local function CRemixFailsafe()
    print("community remix failsafe")
    loader.ApplyScripts(failsafe, EdithRebuilt.SaltHearts)
end

EdithRebuilt.PatchesLoader.RegisterPatch("communityRemix", CRemixCompat, CRemixFailsafe)