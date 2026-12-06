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
	EdithRebuilt.FiendFolio = RegisterMod("Edith: Rebuilt (Fiend Folio)", 1)

	loader.ApplyScripts(entries, EdithRebuilt.FiendFolio)

	EdithRebuilt.LogVersion("Fiend Folio Module ", {1, 0, 0, ""}, true, EdithRebuilt.FiendFolio)
end

EdithRebuilt.PatchesLoader.RegisterPatch("FiendFolio", FiendFolioCompat)