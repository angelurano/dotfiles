-- =============================================================================
-- Yazi Plugin & UI Initialization (Arch Linux)
-- =============================================================================

local function setup_plugin(name, opts)
	local ok, mod = pcall(require, name)
	if ok and mod and type(mod.setup) == "function" then
		pcall(mod.setup, mod, opts)
	end
end

-- Sharp 0px YoRHa full borders around panes
setup_plugin("full-border", {
	set = "plain",
})

-- Git file/directory status markers in linemode
setup_plugin("git", {
	order = 1500,
})

-- DuckDB 1.5+ deprecated `c ->` lambda syntax in favor of `lambda c:` and fails preview on stderr warnings.
-- Auto-patch installed duckdb.yazi (atomic rename handles 0444 read-only files from `ya pkg install`).
do
	local cfg = os.getenv("XDG_CONFIG_HOME") or ((os.getenv("HOME") or "") .. "/.config")
	local path = cfg .. "/yazi/plugins/duckdb.yazi/main.lua"
	local f = io.open(path, "r")
	if f then
		local src = f:read("*a")
		f:close()
		if src and src:find("columns(c -> ", 1, true) then
			local patched = src:gsub("columns%(c %-> ", "columns(lambda c: ")
			local tmp = path .. ".tmp"
			local w = io.open(tmp, "w")
			if w then
				w:write(patched)
				w:close()
				os.rename(tmp, path)
			end
		end
	end
end

-- DuckDB tabular previewer for CSV, TSV, JSON, Parquet, Excel, and DuckDB DBs
setup_plugin("duckdb", {
	mode = "standard",
	cache_size = 1000,
	row_id = "dynamic",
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

-- Show symlink target directly in the status bar (handy for GNU Stow dotfiles)
Status:children_add(function(self)
	local h = self._current.hovered
	if h and h.link_to then
		return ui.Span(" -> " .. tostring(h.link_to)):fg("#9E9985"):italic()
	end
	return ""
end, 3300, Status.LEFT)

-- Show a Coral [ROOT] badge in header only when running as root
Header:children_add(function()
	if ya.uid and ya.uid() == 0 then
		return ui.Span(" [ROOT] "):fg("#dedac4"):bg("#cd664d"):bold()
	end
	return ""
end, 500, Header.LEFT)

-- Persist active folder for Hyprland SUPER+E / SUPER+SHIFT+E launcher even if closed via SUPER+Q
do
	local last_cwd_file = os.getenv("YAZI_LAST_CWD_FILE")
	if last_cwd_file and last_cwd_file ~= "" and ps and ps.sub then
		local function save_active_cwd()
			local cwd = cx and cx.active and cx.active.current and cx.active.current.cwd
			if not cwd then
				return
			end
			local s = tostring(cwd)
			if s:sub(1, 1) == "/" then
				local tmp = last_cwd_file .. ".tmp"
				local f = io.open(tmp, "w")
				if f then
					f:write(s)
					f:close()
					os.rename(tmp, last_cwd_file)
				end
			end
		end
		ps.sub("cd", save_active_cwd)
		ps.sub("tab", save_active_cwd)
	end
end
