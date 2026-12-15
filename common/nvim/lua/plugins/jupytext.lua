-- On-demand :NotebookPreview / :NotebookPreviewStop / :NotebookPreviewToggle
-- Works like :MarkdownPreview for both classic .ipynb (jlab) and marimo .py (mlab).
local nb_servers = {} -- kind ("jupyter"|"marimo") -> { job = int, pid = int, pgid = int|nil, root = string, port = int }

local SERVER_CONFIG = {
  jupyter = {
    label = "JupyterLab",
    env_port = "JLAB_PORT",
    default_port = 8888,
    pkill_pattern = "jupyter-lab.*--ServerApp\\.port=%d",
  },
  marimo = {
    label = "marimo",
    env_port = "MLAB_PORT",
    default_port = 2718,
    pkill_pattern = "marimo edit.*--port %d",
  },
}

local function get_port(kind)
  local cfg = SERVER_CONFIG[kind]
  return tonumber(vim.env[cfg.env_port]) or cfg.default_port
end

local function has_preview_runtime()
  for _, bin in ipairs({ "jlab", "mlab", "jupyter-lab", "marimo" }) do
    if vim.fn.executable(bin) == 1 then
      return true
    end
  end
  return false
end

local function url_encode_path(path, keep_slash)
  return (path:gsub("([^%w%-%._~/])", function(c)
    if keep_slash and c == "/" then
      return "/"
    end
    return string.format("%%%02X", string.byte(c))
  end))
end

local function is_port_listening_procfs(port)
  local needle = string.format(":%04X ", port)
  local checked = false
  for _, proc_file in ipairs({ "/proc/net/tcp", "/proc/net/tcp6" }) do
    local fh = io.open(proc_file, "r")
    if fh then
      checked = true
      local first = true
      for line in fh:lines() do
        if first then
          first = false
        else
          -- Fields: sl local_address rem_address st ... (0A = TCP_LISTEN)
          local local_addr, _, state = line:match("^%s*%d+:%s+(%S+)%s+(%S+)%s+(%x+)")
          if state == "0A" and local_addr and (local_addr .. " "):find(needle, 1, true) then
            fh:close()
            return true
          end
        end
      end
      fh:close()
    end
  end
  if checked then
    return false
  end
  return nil
end

local function is_port_open(port, cb)
  local proc_res = is_port_listening_procfs(port)
  if proc_res ~= nil then
    vim.schedule(function()
      cb(proc_res)
    end)
    return
  end

  local uv = vim.uv or vim.loop
  local client = uv.new_tcp()
  local timer = uv.new_timer()
  if not client or not timer then
    cb(false)
    return
  end
  local done = false
  local function finish(open)
    if done then
      return
    end
    done = true
    pcall(timer.stop, timer)
    pcall(timer.close, timer)
    pcall(client.close, client)
    vim.schedule(function()
      cb(open)
    end)
  end
  timer:start(350, 0, function()
    finish(false)
  end)
  client:connect("127.0.0.1", port, function(err)
    finish(err == nil)
  end)
end

local function wait_for_port(port, timeout_ms, cb)
  local uv = vim.uv or vim.loop
  local deadline = uv.now() + timeout_ms
  local function poll()
    is_port_open(port, function(open)
      if open then
        cb(true)
      elseif uv.now() >= deadline then
        cb(false)
      else
        vim.defer_fn(poll, 350)
      end
    end)
  end
  poll()
end

local function find_project_root(file_path)
  local dir = vim.fn.fnamemodify(file_path, ":h")
  local markers = { ".git", "devenv.nix", "pyproject.toml" }
  local found = vim.fs.find(markers, { upward = true, path = dir })[1]
  if found then
    return vim.fn.fnamemodify(found, ":h")
  end
  return dir
end

local function detect_notebook(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == "" then
    return nil
  end
  local real = (vim.uv or vim.loop).fs_realpath(name) or name
  if real:match("%.ipynb$") then
    return "jupyter", real
  end
  if real:match("%.py$") or vim.bo[bufnr].filetype == "python" then
    local head = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, 60, false), "\n")
    if head:match("import%s+marimo") or head:match("from%s+marimo%s+import") or head:match("marimo%.App%s*%(") then
      return "marimo", real
    end
  end
  return nil
end

local function build_notebook_url(kind, port, root, file_path)
  local prefix = root:gsub("/+$", "") .. "/"
  local rel = nil
  if file_path:sub(1, #prefix) == prefix then
    rel = file_path:sub(#prefix + 1)
  end
  if kind == "jupyter" then
    if rel then
      return string.format("http://localhost:%d/lab/tree/%s", port, url_encode_path(rel, true)), true
    end
    return string.format("http://localhost:%d/lab", port), false
  end
  if rel then
    return string.format("http://localhost:%d/?file=%s", port, url_encode_path(rel, false)), true
  end
  return string.format("http://localhost:%d/", port), false
end

local function build_server_cmd(kind, port)
  if kind == "jupyter" then
    if vim.fn.executable("jlab") == 1 then
      return { "jlab" }
    elseif vim.fn.executable("jupyter-lab") == 1 then
      return {
        "jupyter-lab",
        "--no-browser",
        "--ServerApp.ip=127.0.0.1",
        "--ServerApp.port=" .. tostring(port),
        "--IdentityProvider.token=",
      }
    end
    return nil, "No se encontró 'jlab' ni 'jupyter-lab' en PATH."
  end

  if vim.fn.executable("mlab") == 1 then
    return { "mlab", "." }
  elseif vim.fn.executable("marimo") == 1 then
    return {
      "marimo",
      "edit",
      ".",
      "--watch",
      "--headless",
      "--no-token",
      "--host",
      "127.0.0.1",
      "--port",
      tostring(port),
    }
  end
  return nil, "No se encontró 'mlab' ni 'marimo' en PATH."
end

local function open_browser(url, label, level)
  -- Prefer xdg-open directly on Unix/WSL so our smart open.sock -> Arch browser bridge
  -- is used instead of Neovim's built-in vim.ui.open WSL fallback to Windows.
  if vim.fn.has("unix") == 1 and vim.fn.executable("xdg-open") == 1 then
    vim.fn.jobstart({ "xdg-open", url }, { detach = true })
  elseif vim.ui and vim.ui.open then
    vim.ui.open(url)
  end
  vim.notify(label or url, level or vim.log.levels.INFO, { title = "Notebook Preview" })
end

local function get_pgid(pid)
  if not pid or pid <= 0 or vim.fn.has("unix") ~= 1 then
    return nil
  end
  local out = vim.fn.system({ "ps", "-o", "pgid=", "-p", tostring(pid) })
  return tonumber((out or ""):match("%d+"))
end

local function is_pgid_alive(pgid)
  vim.fn.system({ "kill", "-0", "--", "-" .. tostring(pgid) })
  return vim.v.shell_error == 0
end

local function kill_process_tree(s, sync)
  if not s then
    return
  end
  local my_pgid = get_pgid(vim.fn.getpid())
  local pgid = s.pgid or get_pgid(s.pid)

  if vim.fn.has("unix") == 1 and pgid and pgid > 1 and pgid ~= my_pgid then
    -- Kill entire process group (uv + child python jupyter-lab/marimo + kernels)
    vim.fn.system({ "kill", "-TERM", "--", "-" .. tostring(pgid) })
    if sync then
      local uv = vim.uv or vim.loop
      local deadline = uv.now() + 600
      while uv.now() < deadline and is_pgid_alive(pgid) do
        vim.wait(40)
      end
      if is_pgid_alive(pgid) then
        vim.fn.system({ "kill", "-KILL", "--", "-" .. tostring(pgid) })
      end
    else
      vim.defer_fn(function()
        if is_pgid_alive(pgid) then
          vim.fn.system({ "kill", "-KILL", "--", "-" .. tostring(pgid) })
        end
      end, 800)
    end
  elseif s.pid and s.pid > 0 and vim.fn.has("unix") == 1 then
    vim.fn.system({ "pkill", "-TERM", "-P", tostring(s.pid) })
    vim.fn.system({ "kill", "-TERM", tostring(s.pid) })
  end

  if s.job then
    pcall(vim.fn.jobstop, s.job)
  end
end

local function stop_server(kind, sync)
  local s = nb_servers[kind]
  if s then
    s.stopping = true
    nb_servers[kind] = nil
    kill_process_tree(s, sync == true)
    return true
  end
  return false
end

local function stop_external_server(kind)
  if vim.fn.has("unix") ~= 1 then
    return false
  end
  local pat = string.format(SERVER_CONFIG[kind].pkill_pattern, get_port(kind))
  vim.fn.system({ "pkill", "-TERM", "-f", pat })
  return vim.v.shell_error == 0
end

local function start_notebook_preview(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local kind, file_path = detect_notebook(bufnr)
  if not kind then
    vim.notify(
      "Buffer actual no es un .ipynb ni un notebook .py de marimo.",
      vim.log.levels.WARN,
      { title = "Notebook Preview" }
    )
    return
  end

  local name_label = SERVER_CONFIG[kind].label
  local file_base = vim.fn.fnamemodify(file_path, ":t")
  local port = get_port(kind)
  local existing = nb_servers[kind]
  local root = (existing and existing.root) or find_project_root(file_path)

  is_port_open(port, function(already_running)
    if already_running then
      local url, in_root = build_notebook_url(kind, port, root, file_path)
      local msg = string.format("%s activo — abriendo %s", name_label, file_base)
      local level = vim.log.levels.INFO
      if not in_root then
        msg = string.format(
          "%s ya está activo en %s (archivo fuera de esa raíz)",
          name_label,
          vim.fn.fnamemodify(root, ":t")
        )
        level = vim.log.levels.WARN
      end
      open_browser(url, msg, level)
      return
    end

    local cmd, cmd_err = build_server_cmd(kind, port)
    if not cmd then
      vim.notify(cmd_err, vim.log.levels.ERROR, { title = "Notebook Preview" })
      return
    end

    vim.notify(
      string.format("Iniciando %s en %s (puerto %d)...", name_label, vim.fn.fnamemodify(root, ":t"), port),
      vim.log.levels.INFO,
      { title = "Notebook Preview" }
    )

    local stderr_tail = {}
    local server_entry = { job = nil, pid = nil, pgid = nil, root = root, port = port, stopping = false }

    local job_id = vim.fn.jobstart(cmd, {
      cwd = root,
      on_stderr = function(_, data)
        if not data then
          return
        end
        for _, line in ipairs(data) do
          if line and line ~= "" then
            table.insert(stderr_tail, line)
            if #stderr_tail > 6 then
              table.remove(stderr_tail, 1)
            end
          end
        end
      end,
      on_exit = function(_, code)
        local was_stopping = server_entry.stopping
        if nb_servers[kind] == server_entry then
          nb_servers[kind] = nil
        end
        if not was_stopping and code ~= 0 and code ~= 143 and code ~= 130 then
          vim.schedule(function()
            local detail = #stderr_tail > 0 and ("\n" .. table.concat(stderr_tail, "\n")) or ""
            vim.notify(
              string.format("%s terminó con código %d%s", name_label, code, detail),
              vim.log.levels.ERROR,
              { title = "Notebook Preview" }
            )
          end)
        end
      end,
    })

    if job_id <= 0 then
      vim.notify("Error al iniciar servidor de notebook.", vim.log.levels.ERROR, { title = "Notebook Preview" })
      return
    end

    local ok_pid, pid = pcall(vim.fn.jobpid, job_id)
    server_entry.job = job_id
    server_entry.pid = ok_pid and pid or nil
    server_entry.pgid = ok_pid and (get_pgid(pid) or pid) or nil
    nb_servers[kind] = server_entry

    wait_for_port(port, 90000, function(ready)
      if server_entry.stopping or nb_servers[kind] ~= server_entry then
        return
      end
      if ready then
        local url = build_notebook_url(kind, port, root, file_path)
        open_browser(url, string.format("%s iniciado — abriendo %s", name_label, file_base))
      else
        stop_server(kind, false)
        vim.notify(
          string.format("Timeout esperando a que %s escuche en puerto %d.", name_label, port),
          vim.log.levels.ERROR,
          { title = "Notebook Preview" }
        )
      end
    end)
  end)
end

local function register_preview_commands()
if not vim.g.vscode and not vim.g._notebook_preview_loaded then
  vim.api.nvim_create_autocmd("User", {
    pattern = "DirenvLoaded",
    callback = register_preview_commands,
  })
end
  if vim.g.vscode or vim.g._notebook_preview_loaded or not has_preview_runtime() then
    return
  end
  vim.g._notebook_preview_loaded = true

  vim.api.nvim_create_user_command("NotebookPreview", function()
    start_notebook_preview(0)
  end, { desc = "Open current .ipynb or marimo .py notebook in browser" })

  vim.api.nvim_create_user_command("NotebookPreviewStop", function()
    local stopped = {}
    for _, kind in ipairs({ "jupyter", "marimo" }) do
      if stop_server(kind, false) or stop_external_server(kind) then
        table.insert(stopped, SERVER_CONFIG[kind].label)
      end
    end
    if #stopped > 0 then
      vim.notify("Detenido: " .. table.concat(stopped, ", "), vim.log.levels.INFO, { title = "Notebook Preview" })
    else
      vim.notify("No hay servidores de notebook activos.", vim.log.levels.INFO, { title = "Notebook Preview" })
    end
  end, { desc = "Stop background notebook preview servers" })

  vim.api.nvim_create_user_command("NotebookPreviewToggle", function()
    local kind = detect_notebook(0)
    if kind and (stop_server(kind, false) or stop_external_server(kind)) then
      vim.notify("Detenido: " .. SERVER_CONFIG[kind].label, vim.log.levels.INFO, { title = "Notebook Preview" })
    else
      start_notebook_preview(0)
    end
  end, { desc = "Toggle Notebook Preview server for current notebook" })

  vim.keymap.set("n", "<leader>jp", "<cmd>NotebookPreview<cr>", { desc = "Notebook Preview" })
  vim.keymap.set("n", "<leader>jS", "<cmd>NotebookPreviewStop<cr>", { desc = "Notebook Preview Stop" })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = vim.api.nvim_create_augroup("notebook-preview-cleanup", { clear = true }),
    callback = function()
      stop_server("jupyter", true)
      stop_server("marimo", true)
    end,
  })
end

register_preview_commands()
if not vim.g.vscode and not vim.g._notebook_preview_loaded then
  vim.api.nvim_create_autocmd("User", {
    pattern = "DirenvLoaded",
    callback = register_preview_commands,
  })
end

return {
  "goerz/jupytext.nvim",
  version = "*",
  cond = function()
    return not vim.g.vscode and vim.fn.executable("jupytext") == 1
  end,
  opts = {
    format = "py:percent",
    update = true,
    autosync = true,
    async_write = false,
  },
  config = function(_, opts)
    local jupytext = require("jupytext")
    jupytext.setup(opts)

    -- Route jupytext's verbose full-path print() calls to non-blocking vim.notify
    -- with short basenames so long paths never trigger Neovim's "Press ENTER" prompt.
    local pack_fn = table.pack or function(...)
      return { n = select("#", ...), ... }
    end
    local unpack_fn = table.unpack or unpack

    local function with_quiet_print(fn)
      return function(...)
        local orig_print = _G.print
        local in_notify = false
        _G.print = function(...)
          if in_notify then
            return orig_print(...)
          end
          local parts = {}
          for i = 1, select("#", ...) do
            parts[i] = tostring(select(i, ...))
          end
          local msg = table.concat(parts, " ")
          if msg:find("Loading via jupytext", 1, true) then
            return
          end
          msg = msg:gsub('"([^"]+)"', function(path)
            return '"' .. vim.fn.fnamemodify(path, ":t") .. '"'
          end)
          in_notify = true
          pcall(vim.notify, msg, vim.log.levels.INFO, { title = "Jupytext" })
          in_notify = false
        end
        local args = pack_fn(...)
        local ok, res = pcall(function()
          return pack_fn(fn(unpack_fn(args, 1, args.n)))
        end)
        _G.print = orig_print
        if not ok then
          error(res, 0)
        end
        return unpack_fn(res, 1, res.n)
      end
    end

    jupytext.open_notebook = with_quiet_print(jupytext.open_notebook)
    jupytext.write_notebook = with_quiet_print(jupytext.write_notebook)
  end,
}
