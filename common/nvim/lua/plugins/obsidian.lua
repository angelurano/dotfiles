local vault_path = vim.fs.normalize("~/data")

return {
  "obsidian-nvim/obsidian.nvim",
  version = "*",
  cond = function()
    return not vim.g.vscode and vim.fn.isdirectory(vault_path) == 1
  end,
  event = {
    "BufReadPre " .. vault_path .. "/**.md",
    "BufNewFile " .. vault_path .. "/**.md",
  },
  cmd = { "Obsidian" },
  dependencies = {
    { "nvim-lua/plenary.nvim", lazy = true },
  },
  keys = {
    { "<leader>oq", "<cmd>Obsidian quick_switch<cr>", desc = "Obsidian: Quick Switch" },
    { "<leader>os", "<cmd>Obsidian search<cr>", desc = "Obsidian: Search Vault" },
    { "<leader>on", "<cmd>Obsidian new<cr>", desc = "Obsidian: New Note" },
    { "<leader>ot", "<cmd>Obsidian new_from_template<cr>", desc = "Obsidian: New from Template" },
    { "<leader>ob", "<cmd>Obsidian backlinks<cr>", desc = "Obsidian: Backlinks" },
    { "<leader>oo", "<cmd>Obsidian open<cr>", desc = "Obsidian: Open in App" },
    { "<leader>ol", "<cmd>Obsidian follow_link<cr>", desc = "Obsidian: Follow Link" },
    { "<leader>od", "<cmd>Obsidian today<cr>", desc = "Obsidian: Daily Note" },
  },
  opts = function()
    local builtin = require("obsidian.builtin")
    return {
      legacy_commands = false,
      workspaces = {
        {
          name = "data",
          path = vault_path,
        },
      },
      notes_subdir = "00-Inbox",
      new_notes_location = "notes_subdir",
      note_id_func = builtin.title_id,
      preferred_link_style = "wiki",
      picker = {
        name = "snacks.picker",
      },
      completion = {
        blink = true,
        min_chars = 2,
      },
      templates = {
        folder = "_templates",
        date_format = "%Y-%m-%d",
        time_format = "%H:%M",
      },
      attachments = {
        folder = "_assets",
      },
      -- Preserve custom YAML properties (origen, institucion, estado, temas) from Notion/Bases
      frontmatter = {
        enabled = false,
      },
    }
  end,
}
