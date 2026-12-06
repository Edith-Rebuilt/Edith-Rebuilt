
local function BirthwrongCompat()
    include("resources.scripts.compat.Birthwrong.Edith")
    include("resources.scripts.compat.Birthwrong.TEdith")

    EdithRebuilt.LogVersion("Birthwrong module ", {1, 0, 0, ""})
end

EdithRebuilt.PatchesLoader.RegisterPatch("Birthwrong", BirthwrongCompat)