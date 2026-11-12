-- A translucent tint sits below text. Kitty's companion watcher blurs the
-- original wallpaper inside these same panes, before any text is rendered.
-- The split tree stays entirely native.
-- nvim_ui_send serializes the escape codes with the TUI's own output.
local M = {}
local api = vim.api
local enabled, suspended, stopped = false, false, false
local python, script, pending, wanted, rendered, process, cached, published
local image_id = 1800000000 + vim.fn.getpid() % 100000000
local esc = string.char(27)

local function send(data)
  if enabled then api.nvim_ui_send(data) end
end

local function clear()
  send(esc .. "_Ga=d,d=I,i=" .. image_id .. ",q=2;" .. esc .. "\\")
  if published then send(esc .. "]1337;SetUserVar=glass_panes\7") end
  published = nil
  rendered, cached = nil, nil
end

function M.layout()
  local panes, holes = {}, {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local cfg, pos = api.nvim_win_get_config(win), api.nvim_win_get_position(win)
    local rect = { row = pos[1], col = pos[2], width = api.nvim_win_get_width(win), height = api.nvim_win_get_height(win) }
    if cfg.relative == "" then
      -- Include the native blank statusline in the material, but never in the
      -- text viewport. It forms the bottom inset, matching the blank winbar.
      rect.height = rect.height + vim.fn.getwininfo(win)[1].status_height
      panes[#panes + 1] = rect
    elseif not cfg.external and not vim.w[win].glass_dock then
      -- Let popups keep their own backgrounds rather than tinting them.
      if cfg.border and #cfg.border > 0 then
        rect.width, rect.height = rect.width + 2, rect.height + 2
      end
      holes[#holes + 1] = rect
    end
  end
  table.sort(panes, function(a, b) return a.row == b.row and a.col < b.col or a.row < b.row end)
  return { columns = vim.o.columns, lines = vim.o.lines, panes = panes, holes = holes, image_id = image_id }
end

local function draw()
  if pending or not wanted or wanted == rendered or suspended or stopped then return end
  local request = wanted
  pending = true
  process = vim.system({ python, script }, { stdin = request, text = true }, function(result)
    vim.schedule(function()
      pending, process = false, nil
      if suspended or stopped then return end
      if result.code ~= 0 then
        vim.notify("Glass pane rendering failed: " .. (result.stderr or ""), vim.log.levels.WARN)
        return
      end
      -- A resize/tab change may supersede this render while the helper runs.
      if wanted == request then
        send(result.stdout)
        rendered, cached = request, result.stdout
      end
      draw()
    end)
  end)
end

function M.refresh(force)
  if not enabled or suspended or stopped then return end
  if not vim.iter(api.nvim_list_uis()):any(function(ui) return ui.stdout_tty end) then return end
  wanted = vim.json.encode(M.layout())
  if vim.env.NIXVIM_PANE_BLUR == "1" and (force or wanted ~= published) then
    send(esc .. "]1337;SetUserVar=glass_panes=" .. vim.base64.encode(wanted) .. "\7")
    published = wanted
  end
  if force and wanted == rendered and cached then send(cached); return end
  draw()
end

local function pin()
  if not enabled or suspended or stopped or not rendered then return end
  -- Terminal scrolling can move image placements. Re-anchor the existing
  -- surface; this does not regenerate or upload an image on every scroll.
  send(esc .. "7" .. esc .. "[1;1H" .. esc .. "_Ga=d,d=i,i=" .. image_id .. ",q=2;" .. esc .. "\\"
    .. esc .. "_Ga=p,i=" .. image_id .. ",c=" .. vim.o.columns .. ",r=" .. vim.o.lines
    .. ",z=-1,C=1,q=2;" .. esc .. "\\" .. esc .. "8")
end

function M.setup(executable)
  enabled = vim.env.NIXVIM_GLASS == "1" and vim.env.KITTY_WINDOW_ID ~= nil
    and vim.env.TMUX == nil and api.nvim_ui_send ~= nil
  if not enabled then return false end
  python = executable or "python3"
  script = api.nvim_get_runtime_file("render-panes.py", false)[1]
  if not script or vim.fn.executable(python) == 0 then enabled = false; return false end
  suspended, stopped = false, false
  local group = api.nvim_create_augroup("GlassLayer", { clear = true })
  local queued = false
  local function schedule()
    if queued then return end
    queued = true
    vim.defer_fn(function() queued = false; M.refresh() end, 30)
  end
  api.nvim_create_autocmd({ "VimEnter", "UIEnter", "WinNew", "WinClosed", "WinResized", "VimResized",
    "TabEnter", "BufWinEnter", "WinEnter" }, { group = group, callback = schedule })
  api.nvim_create_autocmd("WinScrolled", { group = group, callback = function() vim.schedule(pin) end })
  api.nvim_create_autocmd("VimSuspend", { group = group, callback = function() clear(); suspended = true end })
  api.nvim_create_autocmd("VimResume", { group = group, callback = function() suspended = false; M.refresh(true) end })
  api.nvim_create_autocmd("VimLeavePre", { group = group, callback = function()
    clear()
    stopped = true
    if process then process:kill(15) end
  end })
  -- Neovim/Kitty clear graphics on a full-screen erase (e.g. Ctrl-L). Re-place
  -- the cached image after that key, without changing its existing mapping.
  local key_ns = api.nvim_create_namespace("GlassRedraw")
  vim.on_key(function(key)
    if key == "\12" then vim.defer_fn(function() M.refresh(true) end, 50) end
  end, key_ns)
  schedule()
  return true
end

return M
