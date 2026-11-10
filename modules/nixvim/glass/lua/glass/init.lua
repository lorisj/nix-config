local M = {}
local api = vim.api
local material, colors
local motion, gpu = true, false
local last_event, event_pending
local git = { root = nil, head = "", pending = false, updated = 0 }
local owned = {}
local layer = require("glass.layer")
local dock = require("glass.dock")
local glass_panes = false
local gutter_prefix = "%#GlassClear#  %*"

local defaults = {
  editor = "#20242c", sidebar = "#232630", terminal = "#22272e", bar = "#1b1c25",
}
local fallbacks = {
  base00 = "#191919", base03 = "#5f5a60", base05 = "#a7a7a7", base07 = "#ffffff",
  base08 = "#dc657d", base0A = "#c3ba63", base0B = "#84b97c", base0C = "#4bb1a7",
  base0D = "#639ee4", base0E = "#b888e2",
}

local function rgb(hex)
  hex = hex:gsub("#", "")
  return tonumber(hex:sub(1, 2), 16), tonumber(hex:sub(3, 4), 16), tonumber(hex:sub(5, 6), 16)
end

local function mix(a, b, weight)
  local ar, ag, ab = rgb(a)
  local br, bg, bb = rgb(b)
  return string.format("#%02x%02x%02x", math.floor(ar + (br - ar) * weight + .5),
    math.floor(ag + (bg - ag) * weight + .5), math.floor(ab + (bb - ab) * weight + .5))
end

local function palette()
  local ok, theme = pcall(require, "base16-colorscheme")
  return vim.tbl_extend("force", fallbacks, ok and theme.colors or {})
end

local function hl(name, value)
  api.nvim_set_hl(0, name, value)
end

local function highlights()
  colors = palette()
  local roles = { Text = colors.base07, Mode = colors.base0E, Git = colors.base0B,
    Info = colors.base0C, Muted = colors.base05, Warn = colors.base0A, Error = colors.base08 }
  hl("GlassClear", { fg = colors.base05, bg = "NONE" })
  hl("GlassSeparator", { fg = colors.base03, bg = "NONE" })
  for name, bg in pairs({ Editor = material.editor, Sidebar = material.sidebar, Terminal = material.terminal }) do
    if glass_panes then bg = "NONE" end
    hl("Glass" .. name, { fg = colors.base05, bg = bg })
    hl("Glass" .. name .. "Header", { fg = colors.base05, bg = bg })
    hl("Glass" .. name .. "LineNr", { fg = colors.base03, bg = bg })
    hl("Glass" .. name .. "CursorLine", glass_panes and { underline = false } or { bg = mix(bg, colors.base0E, .06) })
  end
  if glass_panes then
    -- Notification popups need their own solid surface after Normal is cleared.
    hl("NotifyBackground", { fg = colors.base05, bg = colors.base00 })
    -- NONE alone in a window mapping still inherits Normal's background. Clear
    -- it at the source so the wallpaper shows through the gutters and dock.
    for _, name in ipairs({ "Normal", "NormalNC" }) do
      local value = api.nvim_get_hl(0, { name = name, link = false })
      value.bg, value.ctermbg = nil, nil
      hl(name, value)
    end
  end
  hl("StatusLine", { fg = colors.base05, bg = "NONE" })
  hl("StatusLineNC", { fg = colors.base05, bg = "NONE" })
  hl("WinSeparator", { fg = colors.base03, bg = "NONE" })
  for _, name in ipairs({ "TabLineFill", "BufferTabpageFill", "BufferOffset" }) do
    hl(name, { fg = colors.base03, bg = "NONE" })
  end
  for _, name in ipairs({ "BufferCurrent", "BufferCurrentMod", "BufferCurrentSign", "BufferCurrentIcon" }) do
    hl(name, { fg = colors.base07, bg = glass_panes and "NONE" or material.editor })
  end
  for _, name in ipairs({ "BufferVisible", "BufferInactive", "BufferVisibleSign", "BufferInactiveSign" }) do
    hl(name, { fg = colors.base05, bg = "NONE" })
  end
  for role, fg in pairs(roles) do hl("GlassBar" .. role, { fg = fg, bg = material.bar }) end
  -- Other terminals get a static approximation of the same wash. Rebuild only
  -- on setup/colorscheme changes, never on cursor movement.
  for i = 0, 63 do
    local x = i / 63
    local bg = mix(material.bar, colors.base0E, math.exp(-((x - .28) * 3) ^ 2) * .24)
    bg = mix(bg, colors.base0C, math.exp(-((x - .76) * 3.4) ^ 2) * .24)
    for role, fg in pairs(roles) do hl("GlassWash" .. i .. role, { fg = fg, bg = bg }) end
    if i == 0 then hl("GlassCapLeft", { fg = gpu and material.bar or bg, bg = "NONE" }) end
    if i == 63 then hl("GlassCapRight", { fg = gpu and material.bar or bg, bg = "NONE" }) end
  end
end

local function ordinary(win)
  return api.nvim_win_is_valid(win) and api.nvim_win_get_config(win).relative == ""
end

local function surface(win)
  local buf = api.nvim_win_get_buf(win)
  if vim.bo[buf].filetype == "neo-tree" then return "Sidebar" end
  if vim.bo[buf].buftype == "terminal" then return "Terminal" end
  return "Editor"
end

local function escaped(text)
  return (text:gsub("[\r\n\t]", " "):gsub("%%", "%%%%"))
end

local function filename(buf)
  local ft = vim.bo[buf].filetype
  if ft == "neo-tree" then return "files" end
  if ft == "codex" or ft == "lazygit" then return ft end
  if ft:match("^Neogit") then return "neogit" end
  if vim.bo[buf].buftype == "terminal" then return ft ~= "" and ft or "terminal" end
  local name = api.nvim_buf_get_name(buf)
  return name == "" and "scratch" or vim.fn.fnamemodify(name, ":t")
end

local function decorate(win)
  if not ordinary(win) then return end
  local kind = surface(win)
  local state = owned[win]
  if not state then
    state = { winhighlight = vim.wo[win].winhighlight, winbar = vim.wo[win].winbar }
    state.gutter = {}
    for _, name in ipairs({ "statuscolumn", "signcolumn", "number", "relativenumber", "foldcolumn" }) do
      state.gutter[name] = vim.wo[win][name]
    end
    -- A new split inherits its parent's window options, including our inset.
    if state.gutter.statuscolumn:sub(1, #gutter_prefix) == gutter_prefix then
      state.gutter.statuscolumn = state.gutter.statuscolumn:sub(#gutter_prefix + 1)
    end
    owned[win] = state
  end
  if kind == "Editor" then
    if state.kind and state.kind ~= kind then
      for name, value in pairs(state.gutter) do vim.wo[win][name] = value end
    end
    local column = state.gutter.statuscolumn
    if column == "" then column = "%s%C%l " end
    column = gutter_prefix .. column
    if vim.wo[win].statuscolumn ~= column then vim.wo[win].statuscolumn = column end
  else
    -- A real gutter reserves cells for terminal apps as well as the file tree.
    -- Signcolumn gives a fixed two-cell width without showing line numbers.
    vim.wo[win].number, vim.wo[win].relativenumber = false, false
    vim.wo[win].foldcolumn, vim.wo[win].signcolumn = "0", "yes:1"
    if vim.wo[win].statuscolumn ~= "  " then vim.wo[win].statuscolumn = "  " end
  end
  state.kind = kind
  local mapping = {
    Normal = "Glass" .. kind, NormalNC = "Glass" .. kind,
    EndOfBuffer = "Glass" .. kind, SignColumn = "Glass" .. kind,
    LineNr = "Glass" .. kind .. "LineNr", CursorLine = "Glass" .. kind .. "CursorLine",
    WinSeparator = "GlassSeparator", WinBar = "GlassClear", WinBarNC = "GlassClear",
    NeoTreeNormal = "GlassSidebar", NeoTreeNormalNC = "GlassSidebar",
  }
  -- Retain unrelated plugin mappings.
  for entry in state.winhighlight:gmatch("[^,]+") do
    local from, to = entry:match("^([^:]+):(.+)$")
    if from and not mapping[from] then mapping[from] = to end
  end
  local entries = {}
  for from, to in pairs(mapping) do table.insert(entries, from .. ":" .. to) end
  table.sort(entries)
  -- Buffer tabs already provide titles and close buttons. A blank winbar keeps
  -- the first content row below the rounded corners without repeating a title.
  local mapped, bar = table.concat(entries, ","), "%#GlassClear# "
  if vim.wo[win].winhighlight ~= mapped then vim.wo[win].winhighlight = mapped end
  if vim.wo[win].winbar ~= bar then vim.wo[win].winbar = bar end
  -- This row is outside the buffer viewport, so even a full terminal cannot
  -- write into the bottom padding. The shared dock is rendered below it.
  if vim.wo[win].statusline ~= bar then vim.wo[win].statusline = bar end
end

local function refresh_windows()
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do decorate(win) end
  for win in pairs(owned) do if not api.nvim_win_is_valid(win) then owned[win] = nil end end
end

local function shader_event(on)
  if not gpu or not vim.env.KITTY_LISTEN_ON or vim.fn.executable("kitten") == 0 then return end
  local event = on and "nixvim-wash-on" or "nixvim-wash-off"
  if last_event == event then return end
  last_event = event
  -- No shell, global reload, or changes to another Kitty OS window.
  local command = { "kitten", "@", "--to", vim.env.KITTY_LISTEN_ON, "action", "--match",
    "id:" .. vim.env.KITTY_WINDOW_ID, "shader_event", event }
  event_pending = vim.system(command, { text = true }, function(result)
    if result.code ~= 0 then last_event = nil end
  end)
end

local function update_git()
  if git.pending then return end
  local name = api.nvim_buf_get_name(0)
  local dir = vim.bo.buftype == "" and name ~= "" and vim.fs.dirname(name) or vim.fn.getcwd()
  local root = vim.fs.root(dir, ".git")
  if not root then git.root, git.head = nil, ""; return end
  local now = vim.uv.now()
  if git.root == root and now - git.updated < 3000 then return end
  git.root, git.head, git.pending = root, "", true
  vim.system({ "git", "-C", root, "branch", "--show-current" }, { text = true }, function(result)
    vim.schedule(function()
      git.pending, git.updated = false, vim.uv.now()
      if git.root == root then git.head = result.code == 0 and vim.trim(result.stdout or "") or "" end
      pcall(vim.cmd, "redrawstatus")
      dock.refresh()
    end)
  end)
end

local function truncate(text, width)
  if vim.fn.strdisplaywidth(text) <= width then return text end
  if width < 2 then return "" end
  local result = ""
  for _, char in ipairs(vim.fn.split(text, "\\zs")) do
    if vim.fn.strdisplaywidth(result .. char) > width - 1 then break end
    result = result .. char
  end
  return result .. "…"
end

local function mode_name()
  local mode = api.nvim_get_mode().mode
  if mode:sub(1, 1) == "t" then return "terminal" end
  if mode:sub(1, 1) == "i" then return "insert" end
  if mode:sub(1, 1) == "R" then return "replace" end
  if mode:sub(1, 1) == "c" then return "command" end
  if mode:match("^[vV\22sS\19]") then return "visual" end
  return "normal"
end

function M.statusline(target_win)
  if not material then return "" end
  local win = target_win or tonumber(vim.g.statusline_winid) or api.nvim_get_current_win()
  if not api.nvim_win_is_valid(win) then win = api.nvim_get_current_win() end
  local buf = api.nvim_win_get_buf(win)
  local total_width = math.max(1, vim.o.columns)
  if total_width < 12 then return "%#GlassClear#" .. escaped(truncate(filename(buf), total_width)) end
  local width = math.min(total_width - 4, math.max(58, math.min(100, math.floor(total_width * .56))))
  local chunks = {}
  local function add(text, role) table.insert(chunks, { text, role or "Text" }) end
  add(" " .. mode_name() .. " ", "Mode")
  add(" · ", "Muted")
  local title = filename(buf) .. (vim.bo[buf].modified and " ●" or "")
  add(truncate(title, math.max(6, math.min(30, width - 29))))
  local head = vim.b[buf].gitsigns_head or git.head
  if width >= 58 and head and head ~= "" then add("   " .. truncate(head, 18), "Git") end
  local cursor = api.nvim_win_get_cursor(win)
  local count = math.max(1, api.nvim_buf_line_count(buf))
  local position = string.format("%d%%  %d:%d ", math.floor(cursor[1] / count * 100), cursor[1], cursor[2] + 1)
  local diagnostics = vim.diagnostic.count(buf)
  local errors = diagnostics[vim.diagnostic.severity.ERROR] or 0
  local warnings = diagnostics[vim.diagnostic.severity.WARN] or 0
  local state = errors > 0 and ("● " .. errors .. (errors == 1 and " error" or " errors"))
    or warnings > 0 and ("● " .. warnings .. (warnings == 1 and " warning" or " warnings"))
    or vim.bo[buf].filetype
  if state == "codex" then state = "terminal" end
  local right = (width >= 72 and state ~= "" and (state .. "   ") or "") .. position
  local left_width = 0
  for _, chunk in ipairs(chunks) do left_width = left_width + vim.fn.strdisplaywidth(chunk[1]) end
  if left_width + vim.fn.strdisplaywidth(right) + 2 > width then
    chunks = { { " " .. truncate(title, math.max(1, width - vim.fn.strdisplaywidth(position) - 3)), "Text" } }
    left_width = vim.fn.strdisplaywidth(chunks[1][1])
    right = position
  end
  add(string.rep(" ", math.max(1, width - left_width - vim.fn.strdisplaywidth(right))), "Text")
  add(right, errors > 0 and "Error" or warnings > 0 and "Warn" or "Info")

  local parts, cell, previous = { "%=%#GlassCapLeft#" }, 0, nil
  for _, chunk in ipairs(chunks) do
    for _, char in ipairs(vim.fn.split(chunk[1], "\\zs")) do
      local index = math.min(63, math.floor(cell / math.max(1, width - 1) * 63))
      local name = gpu and ("GlassBar" .. chunk[2]) or ("GlassWash" .. index .. chunk[2])
      if name ~= previous then table.insert(parts, "%#" .. name .. "#"); previous = name end
      table.insert(parts, escaped(char))
      cell = cell + vim.fn.strdisplaywidth(char)
    end
  end
  table.insert(parts, "%#GlassCapRight#%#GlassClear#%=")
  return table.concat(parts)
end

function M.refresh()
  refresh_windows()
  layer.refresh()
  dock.refresh()
  pcall(vim.cmd, "redrawstatus")
end

function M.setup(opts)
  material = vim.tbl_extend("force", defaults, opts or {})
  glass_panes = layer.setup(material.python)
  gpu = vim.env.NIXVIM_COLOR_WASH == "1" and vim.env.KITTY_WINDOW_ID ~= nil and vim.env.TMUX == nil
  highlights()
  dock.setup(M.statusline)
  local group = api.nvim_create_augroup("Glass", { clear = true })
  local queued = false
  local function schedule_refresh()
    if queued then return end
    queued = true
    vim.schedule(function() queued = false; refresh_windows(); layer.refresh(); update_git(); dock.refresh() end)
  end
  api.nvim_create_autocmd({ "VimEnter", "UIEnter", "WinEnter", "BufWinEnter", "BufFilePost", "BufModifiedSet",
    "TermOpen", "FileType", "WinResized", "TabEnter", "DirChanged" }, { group = group, callback = schedule_refresh })
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = function() highlights(); schedule_refresh() end })
  api.nvim_create_autocmd({ "VimEnter", "UIEnter", "FocusGained", "VimResume" }, {
    group = group, callback = function() shader_event(motion) end,
  })
  api.nvim_create_autocmd({ "FocusLost", "VimSuspend", "VimLeavePre" }, {
    group = group, callback = function(event)
      shader_event(false)
      if event.event == "VimLeavePre" and event_pending then pcall(function() event_pending:wait(200) end) end
    end,
  })
  api.nvim_create_user_command("ColorWash", function(args)
    if args.args == "pause" then motion = false
    elseif args.args == "resume" then motion = true
    else
      vim.notify("Color Wash: " .. (gpu and "Kitty shader" or "static terminal gradient")
        .. (motion and " · motion enabled" or " · paused"))
      return
    end
    shader_event(motion)
  end, { nargs = "?", complete = function() return { "pause", "resume" } end, force = true })
  schedule_refresh()
  shader_event(motion)
end

return M
