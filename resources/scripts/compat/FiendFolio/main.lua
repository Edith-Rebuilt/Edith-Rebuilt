local fiendFolioPath = "resources.scripts.compat.FiendFolio.scripts."

local loader = EdithRebuilt.PatchesLoader

local entries = loader.PreloadScripts({
	fiendFolioPath .. "FuzzyPickle",
	fiendFolioPath .. "GirlDinner",
	fiendFolioPath .. "OldTestament",
	fiendFolioPath .. "StackableItems",

	fiendFolioPath .. "Bombs.ParalellBombs",
	fiendFolioPath .. "Bombs.FabergeBombs",
	fiendFolioPath .. "Bombs.BridgeBombs",
	fiendFolioPath .. "Bombs.Musca",

	fiendFolioPath .. "FiendishMark.SodiumSulfate",
})

local function FiendFolioCompat()
	EdithRebuilt.FiendFolio = RegisterMod("Edith: Rebuilt (Fiend Foloi)", 1)

	loader.ApplyScripts(entries, EdithRebuilt.FiendFolio)

	local version = {
        1,
        0,
        0,
        ""
    }

    local beta = true
    EdithRebuilt.FiendFolio.Version = "v" .. version[1].. "." .. version[2] .. "." .. version[3] .. version[4] .. (beta and "β" or "")

    local message = "Fiend Folio module " .. EdithRebuilt.FiendFolio.Version .. " loaded correctly"

    EdithRebuilt.Log(message)
end

EdithRebuilt.PatchesLoader.RegisterPatch("FiendFolio", FiendFolioCompat)