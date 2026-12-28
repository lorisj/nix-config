-- Local statuslines reserve a real bottom inset in every split. The shared
-- Color Wash dock lives below them, in a noninteractive one-row float.
local M = {}
local api = vim.api
local windows, buffer, render, active, queued, hidden = {}, nil, nil, nil, false, false
local ns = api.nvim_create_namespace("GlassDock")

local function normal(win)
  return win and api.nvim_win_is_valid(win) and api.nvim_win_get_config(win).relative == ""
end

local function draw()
  if not render or #api.nvim_list_uis() == 0 then return end
  local tab = api.nvim_get_current_tabpage()
  local current = api.nvim_get_current_win()
  if normal(current) then active = current end
  if not normal(active) or api.nvim_win_get_tabpage(active) ~= tab then
    active = nil
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      if normal(win) then active = win; break end
    end
  end
  local win = windows[tab]
  if hidden or not active or api.nvim_get_mode().blocking then
    if win and api.nvim_win_is_valid(win) then api.nvim_win_set_config(win, { hide = true }) end
    return
  end
  -- Noice initially sets cmdheight=0. Reserve a row after it attaches too.
  if vim.o.cmdheight < 1 then vim.o.cmdheight = 1 end
  local result = api.nvim_eval_statusline(render(active), {
    winid = active, maxwidth = vim.o.columns, highlights = true,
  })
  if not buffer or not api.nvim_buf_is_valid(buffer) then
    buffer = api.nvim_create_buf(false, true)
    vim.bo[buffer].buftype = "nofile"
    vim.bo[buffer].filetype = "glass-dock"
    vim.bo[buffer].undolevels = -1
  end
  local old = api.nvim_buf_get_lines(buffer, 0, 1, false)[1]
  if old ~= result.str then api.nvim_buf_set_lines(buffer, 0, -1, false, { result.str }) end
  api.nvim_buf_clear_namespace(buffer, ns, 0, -1)
  for index, span in ipairs(result.highlights or {}) do
    local stop = result.highlights[index + 1] and result.highlights[index + 1].start or #result.str
    if stop > span.start then
      api.nvim_buf_set_extmark(buffer, ns, 0, span.start, {
        end_col = stop, hl_group = span.groups or span.group,
      })
    end
  end
  local cfg = {
    relative = "editor", row = vim.o.lines - vim.o.cmdheight, col = 0,
    width = vim.o.columns, height = 1, style = "minimal", border = "none",
    -- Lower z-indices are clamped above cmdheight and would cover the pane's
    -- blank footer. This dock occupies the reserved command row, yielding on
    -- CmdlineEnter and blocking prompts so it cannot obscure them.
    focusable = false, mouse = false, zindex = 200, hide = false,
  }
  if not win or not api.nvim_win_is_valid(win) then
    cfg.noautocmd = true
    win = api.nvim_open_win(buffer, false, cfg)
    windows[tab] = win
    vim.w[win].glass_dock = true
    vim.wo[win].winhighlight = "Normal:GlassClear,EndOfBuffer:GlassClear"
    vim.wo[win].winblend = 0
    vim.wo[win].wrap = false
    vim.wo[win].winbar = ""
  else
    local old_cfg = api.nvim_win_get_config(win)
    if old_cfg.row ~= cfg.row or old_cfg.col ~= cfg.col or old_cfg.width ~= cfg.width
      or old_cfg.zindex ~= cfg.zindex or old_cfg.hide then
      api.nvim_win_set_config(win, cfg)
    end
  end
  for owner, id in pairs(windows) do
    if not api.nvim_tabpage_is_valid(owner) or not api.nvim_win_is_valid(id) then windows[owner] = nil end
  end
end

function M.refresh()
  if queued then return end
  queued = true
  vim.schedule(function() queued = false; draw() end)
end

function M.setup(renderer)
  render, hidden = renderer, false
  vim.o.laststatus, vim.o.cmdheight = 2, math.max(1, vim.o.cmdheight)
  local group = api.nvim_create_augroup("GlassDock", { clear = true })
  api.nvim_create_autocmd({ "VimEnter", "UIEnter", "WinEnter", "BufEnter", "TabEnter", "WinClosed",
    "VimResized", "WinResized", "CursorMoved", "CursorMovedI", "ModeChanged", "DiagnosticChanged",
    "BufModifiedSet", "TextChangedT", "ColorScheme" }, { group = group, callback = M.refresh })
  api.nvim_create_autocmd({ "CmdlineEnter", "VimSuspend" }, { group = group, callback = function()
    hidden = true
    M.refresh()
  end })
  api.nvim_create_autocmd({ "CmdlineLeave", "VimResume" }, { group = group, callback = function()
    hidden = false
    M.refresh()
  end })
  M.refresh()
end

return M
