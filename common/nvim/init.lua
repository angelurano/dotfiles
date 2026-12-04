if vim.env.VSCODE then
  vim.g.vscode = true
end

if vim.loader then
  vim.loader.enable()
end

require('config.options')
require('config.keymaps')
require('config.autocmds')
if not vim.g.vscode then
  require('config.better_comments').setup()
end

if not vim.g.vscode then
  if vim.fn.has('win32') == 1 then
    if not vim.env.SSH_TTY and not vim.env.SSH_CONNECTION then
      vim.g.termfeatures = { osc52 = false }
    end

    local uv = vim.uv or vim.loop
    local shim_win32yank = vim.fn.expand('~/scoop/shims/win32yank.exe')
    local exe = (uv.fs_stat(shim_win32yank) and shim_win32yank)
      or (vim.fn.executable('win32yank.exe') == 1 and 'win32yank.exe')
      or nil
    if exe then
      vim.g.clipboard = {
        name = 'win32yank-direct',
        copy = {
          ['+'] = { exe, '-i', '--crlf' },
          ['*'] = { exe, '-i', '--crlf' },
        },
        paste = {
          ['+'] = { exe, '-o', '--lf' },
          ['*'] = { exe, '-o', '--lf' },
        },
        cache_enabled = 1,
      }
    end
  elseif vim.fn.has('wsl') == 1 and vim.fn.executable('wsl-clip') == 1 then
    vim.g.clipboard = {
      name = 'wsl-clip-dynamic',
      copy = {
        ['+'] = { 'wsl-clip', 'copy' },
        ['*'] = { 'wsl-clip', 'copy' },
      },
      paste = {
        ['+'] = { 'wsl-clip', 'paste' },
        ['*'] = { 'wsl-clip', 'paste' },
      },
      cache_enabled = 0,
    }
  end

  vim.api.nvim_create_autocmd('User', {
    pattern = 'VeryLazy',
    once = true,
    callback = function()
      vim.opt.clipboard = 'unnamedplus'
    end,
  })
end

-- [[ Install `lazy.nvim` plugin manager ]]
--    See https://github.com/folke/lazy.nvim for more info
local lazypath = vim.fn.stdpath 'data' .. '/lazy/lazy.nvim'
if not (vim.uv or vim.loop).fs_stat(lazypath) then
  if vim.fn.executable 'git' ~= 1 then
    vim.schedule(function()
      vim.notify('git is not installed — skipping lazy.nvim bootstrap', vim.log.levels.WARN)
    end)
    return
  end
  local lazyrepo = 'https://github.com/folke/lazy.nvim.git'
  local out = vim.fn.system { 'git', 'clone', '--filter=blob:none', '--branch=stable', lazyrepo, lazypath }
  if vim.v.shell_error ~= 0 then
    vim.schedule(function()
      vim.notify('Failed to clone lazy.nvim:\n' .. out, vim.log.levels.ERROR)
    end)
    return
  end
end
vim.opt.rtp:prepend(lazypath)

require('lazy').setup('plugins', {
  ui = {
    border = 'rounded',
  },
  defaults = {
    cond = function(plugin)
      if vim.g.vscode then
        return plugin.vscode == true
      end
      return true
    end,
  },
  performance = {
    cache = { enabled = true },
    rtp = {
      disabled_plugins = {
        "gzip",
        "matchit",
        "matchparen",
        "netrwPlugin",
        "tarPlugin",
        "tohtml",
        "tutor",
        "zipPlugin",
      },
    },
  },
})
