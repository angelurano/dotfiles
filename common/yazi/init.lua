-- =============================================================================
-- Yazi Plugin & UI Initialization (Portable: WSL2 / Linux / Windows)
-- =============================================================================

local function setup_plugin(name, opts)
	local ok, mod = pcall(require, name)
	if ok and mod and type(mod.setup) == "function" then
		pcall(mod.setup, mod, opts)
	end
end

-- Sharp 0px full borders around panes
setup_plugin("full-border", {
	set = "plain",
})

-- Git file/directory status markers in linemode
setup_plugin("git", {
	order = 1500,
})

-- Combined Size + Modified Time linemode
function Linemode:size_and_mtime()
	local size = self:size()
	local mtime = self:mtime()
	if size ~= "" and mtime ~= "" then
		return string.format("%s  %s", size, mtime)
	end
	return size ~= "" and size or mtime
end
