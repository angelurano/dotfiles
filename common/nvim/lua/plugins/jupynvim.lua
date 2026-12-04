return {
  "sheng-tse/jupynvim",
  event = { "BufReadCmd *.ipynb", "BufNewFile *.ipynb" },
  cmd = { "JupynvimOpen", "JupynvimOpenRemote", "JupynvimInstall", "JupynvimConnect" },
  cond = function()
    if vim.fn.executable("jupynvim-core") == 1 or vim.fn.executable("cargo") == 1 then
      return true
    end
    local is_win = vim.fn.has("win32") == 1 or vim.fn.has("win64") == 1
    if is_win then
      return false
    end
    -- Prebuilt release download on Linux/macOS requires curl + ssh-keygen for signature verification
    return vim.fn.executable("curl") == 1 and vim.fn.executable("ssh-keygen") == 1
  end,
  build = function(plugin)
    local is_win = vim.fn.has("win32") == 1 or vim.fn.has("win64") == 1
    local can_cargo = vim.fn.executable("cargo") == 1
    local can_download = (not is_win) and vim.fn.executable("curl") == 1 and vim.fn.executable("ssh-keygen") == 1
    if not can_cargo and not can_download then
      return
    end
    local chunk = loadfile(plugin.dir .. "/lua/jupynvim/install.lua")
    if not chunk then
      return
    end
    local ok, install = pcall(chunk)
    if ok and install and install.run then
      pcall(install.run, plugin)
    end
  end,
  opts = {
    log_level = "info",
    image_renderer = "placeholder", -- "placeholder" uses Kitty Unicode placeholders (required for animated GIFs)
  },
  config = function(_, opts)
    require("jupynvim").setup(opts)
  end,
}
