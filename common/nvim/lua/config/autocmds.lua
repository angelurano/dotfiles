-- Register compound filetypes natively in Neovim filetype system
vim.filetype.add({
  extension = {
    mdx = "markdown.mdx",
  },
  filename = {
    ["docker-compose.yml"] = "yaml.docker-compose",
    ["docker-compose.yaml"] = "yaml.docker-compose",
    ["compose.yml"] = "yaml.docker-compose",
    ["compose.yaml"] = "yaml.docker-compose",
    [".gitlab-ci.yml"] = "yaml.gitlab",
    [".gitlab-ci.yaml"] = "yaml.gitlab",
  },
  pattern = {
    [".*/values%.yaml"] = "yaml.helm-values",
    [".*/values%.yml"] = "yaml.helm-values",
    [".*%.doxygen"] = "cpp.doxygen",
  },
})

vim.api.nvim_create_autocmd('TextYankPost', {
  desc = 'Highlight when yanking (copying) text',
  group = vim.api.nvim_create_augroup('highlight-yank', { clear = true }),
  callback = function()
    vim.hl.on_yank()
  end,
})

vim.api.nvim_create_autocmd('CursorHold', {
  desc = 'Show diagnostics in a floating window on hover',
  callback = function()
    -- Only show diagnostics in Normal mode
    if vim.api.nvim_get_mode().mode ~= 'n' then
      return
    end

    local buf = vim.api.nvim_get_current_buf()
    if not vim.api.nvim_buf_is_valid(buf) then return end
    local ft = vim.bo[buf].filetype
    local bt = vim.bo[buf].buftype
    if bt == "terminal" or ft == "terminal" or ft == "sidekick" or ft == "sidekick_terminal" then
      return
    end

    -- Skip if blink.cmp completion menu is visible
    local blink_ok, blink = pcall(require, "blink.cmp")
    if blink_ok and blink.is_visible() then
      return
    end

    -- Skip if any floating window showing documentation/hover is already open
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local config = vim.api.nvim_win_get_config(win)
      if config.relative ~= "" then
        local win_buf = vim.api.nvim_win_get_buf(win)
        local win_ft = vim.bo[win_buf].filetype
        -- "markdown" is used by LSP hover and signature help.
        -- blink-cmp windows use filetypes starting with "blink" (e.g. blink-cmp-doc).
        if win_ft == "markdown" or win_ft:match("^blink%-cmp") then
          return
        end
      end
    end

    -- Only open if there are diagnostics on the current line
    local line = vim.api.nvim_win_get_cursor(0)[1] - 1
    local diagnostics = vim.diagnostic.get(buf, { lnum = line })
    if #diagnostics == 0 then
      return
    end

    pcall(vim.diagnostic.open_float, nil, { focusable = false })
  end,
})

vim.api.nvim_create_autocmd("BufEnter", {
  desc = "Disable automatic comment insertion on enter or o/O",
  callback = function()
    vim.opt.formatoptions:remove({ "c", "r", "o" })
  end,
})

vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold" }, {
  desc = "Reload buffer when file changes on disk",
  callback = function()
    if vim.fn.getcmdwintype() == "" then
      vim.cmd("checktime")
    end
  end,
})

vim.api.nvim_create_autocmd("TermOpen", {
  desc = "Configure terminal buffers and disable accidental jump keys",
  group = vim.api.nvim_create_augroup("terminal-settings", { clear = true }),
  callback = function()
    vim.opt_local.number = false
    vim.opt_local.relativenumber = false
    vim.opt_local.signcolumn = "no"

    vim.keymap.set("n", "<C-o>", "<Nop>", { buffer = true, silent = true })
    vim.keymap.set("n", "<C-i>", "<Nop>", { buffer = true, silent = true })
    vim.keymap.set("n", "<C-^>", "<Nop>", { buffer = true, silent = true })
    vim.keymap.set("n", "<leader>q", "<cmd>close<CR>", { buffer = true, silent = true, desc = "Close Terminal Window" })
  end,
})

vim.api.nvim_create_autocmd("BufWinEnter", {
  desc = "Automatically position Sidekick at the far right with full height on first open",
  callback = function(ev)
    if vim.bo[ev.buf].filetype == "sidekick_terminal" then
      vim.schedule(function()
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == ev.buf then
            if vim.w[win].sidekick_docked then
              break
            end
            local saved_w = {}
            for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
              if w ~= win and vim.api.nvim_win_get_config(w).relative == "" then
                saved_w[w] = vim.api.nvim_get_option_value("winfixwidth", { scope = "local", win = w })
                vim.api.nvim_set_option_value("winfixwidth", true, { scope = "local", win = w })
              end
            end
            pcall(vim.api.nvim_win_call, win, function()
              vim.cmd("wincmd L")
              local width = vim.g.sidekick_last_width
              if not width then
                pcall(function()
                  width = require("sidekick.config").cli.win.split.width
                end)
              end
              vim.api.nvim_win_set_width(win, width or 40)
              vim.w[win].sidekick_docked = true
            end)
            for w, orig in pairs(saved_w) do
              if vim.api.nvim_win_is_valid(w) then
                vim.api.nvim_set_option_value("winfixwidth", orig, { scope = "local", win = w })
              end
            end
            break
          end
        end
      end)
    end
  end,
})

vim.api.nvim_create_autocmd("TermClose", {
  desc = "Automatically close terminal windows when the process exits without distorting splits",
  group = vim.api.nvim_create_augroup("terminal-close", { clear = true }),
  callback = function(args)
    local to_close = {}
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == args.buf then
        to_close[win] = true
      end
    end
    if not next(to_close) then return end

    local saved_w = {}
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if not to_close[w] and vim.api.nvim_win_get_config(w).relative == "" then
        local b = vim.api.nvim_win_get_buf(w)
        local is_term = vim.bo[b].buftype == "terminal" or vim.bo[b].filetype == "terminal"
        if not is_term then
          saved_w[w] = vim.api.nvim_get_option_value("winfixwidth", { scope = "local", win = w })
          vim.api.nvim_set_option_value("winfixwidth", true, { scope = "local", win = w })
        end
      end
    end

    for win in pairs(to_close) do
      if vim.api.nvim_win_is_valid(win) then
        pcall(vim.api.nvim_win_close, win, true)
      end
    end

    for w, orig in pairs(saved_w) do
      if vim.api.nvim_win_is_valid(w) then
        vim.api.nvim_set_option_value("winfixwidth", orig, { scope = "local", win = w })
      end
    end

    local ft = vim.api.nvim_buf_is_valid(args.buf) and vim.bo[args.buf].filetype or ""
    if ft ~= "sidekick" and ft ~= "sidekick_terminal" and not (vim.api.nvim_buf_is_valid(args.buf) and vim.b[args.buf].sidekick_cli ~= nil) then
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(args.buf) then
          pcall(vim.api.nvim_buf_delete, args.buf, { force = true })
        end
      end)
    end

    if type(vim.g._snacks_equalize_terminals) == "function" then
      vim.g._snacks_equalize_terminals()
    end
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown",
  desc = "Conceal markdown escape characters and format cleanly in hover/docs",
  callback = function()
    vim.opt_local.conceallevel = 2
    vim.opt_local.concealcursor = "nc"
  end,
})

