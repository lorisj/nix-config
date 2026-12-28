local M = {}
local api = vim.api
local options = { resizeColumns = 5, resizeRows = 2 }
local editors, tiled, tools, origins, placements = {}, {}, {}, {}, {}
local dismiss_float
local directions = {
  left = { axis = "row", step = -1, split = "left", key = "h" },
  right = { axis = "row", step = 1, split = "right", key = "l" },
  up = { axis = "col", step = -1, split = "above", key = "k" },
  down = { axis = "col", step = 1, split = "below", key = "j" },
}

local function valid(win)
  return win and api.nvim_win_is_valid(win)
end

local function normal(win)
  return valid(win) and api.nvim_win_get_config(win).relative == ""
end

local function tool_for(win)
  if not valid(win) then return end
  local buf = api.nvim_win_get_buf(win)
  for name, adapter in pairs(tools) do
    if adapter.matches(buf) then return name, adapter end
  end
end

local function editor(win)
  return normal(win) and vim.bo[api.nvim_win_get_buf(win)].buftype == "" and not tool_for(win)
end

local function workspace(win)
  return normal(win) and vim.bo[api.nvim_win_get_buf(win)].filetype == "editor-workspace"
end

local function workspace_buffer()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].filetype = "editor-workspace"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].modifiable = false
  return buf
end

local function focus(win)
  if not valid(win) then return end
  api.nvim_set_current_win(win)
  if vim.bo[api.nvim_win_get_buf(win)].buftype == "terminal" then vim.cmd.startinsert() end
  return win
end

local layout = require("window_management.layout")
local path_to, leaf = layout.path, layout.leaf

local function find_tool(name)
  local adapter = tools[name]
  if not adapter then return end
  for _, win in ipairs(api.nvim_list_wins()) do
    if adapter.matches(api.nvim_win_get_buf(win)) then return win end
  end
end

local function remember(name, win)
  if not normal(win) then
    local cfg = api.nvim_win_get_config(win)
    placements[name] = { float = true, width = cfg.width, height = cfg.height }
    return
  end
  local tab = api.nvim_win_get_tabpage(win)
  local path = path_to(vim.fn.winlayout(api.nvim_tabpage_get_number(tab)), win)
  local parent = path and path[#path]
  if not parent then return end
  local children = parent.node[2]
  local next_child = children[parent.index + 1]
  local anchor = next_child or children[parent.index - 1]
  placements[name] = {
    tab = tab, anchor = leaf(anchor, not next_child),
    split = parent.node[1] == "row" and (next_child and "left" or "right")
      or (next_child and "above" or "below"),
    width = api.nvim_win_get_width(win), height = api.nvim_win_get_height(win),
  }
end

local function restore(name, win)
  local saved = placements[name]
  if saved and saved.float and not normal(win) then
    -- Floaterm owns both its terminal window and (on older UIs) its border.
    if tools[name].resize then
      tools[name].resize(win, saved.width, saved.height)
    else
      api.nvim_win_set_config(win, {
        width = math.min(saved.width, vim.o.columns - 4),
        height = math.min(saved.height, vim.o.lines - vim.o.cmdheight - 4),
      })
    end
    return
  end
  if not saved or win == saved.anchor or not normal(win) or not normal(saved.anchor)
    or api.nvim_win_get_tabpage(win) ~= saved.tab
    or api.nvim_win_get_tabpage(saved.anchor) ~= saved.tab then return end
  api.nvim_win_set_config(win, { win = saved.anchor, split = saved.split })
  if saved.split == "left" or saved.split == "right" then
    api.nvim_win_set_width(win, saved.width)
  else
    api.nvim_win_set_height(win, saved.height)
  end
end

function M.register(name, adapter)
  tools[name] = adapter
end

local function find_editor()
  local tab = api.nvim_get_current_tabpage()
  for _, win in ipairs(editors[tab] or {}) do
    if editor(win) and api.nvim_win_get_tabpage(win) == tab then return win end
  end
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    if editor(win) then return win end
  end
end

local function focus_base()
  local tab = api.nvim_get_current_tabpage()
  if normal(tiled[tab]) then return focus(tiled[tab]) end
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    if normal(win) then return focus(win) end
  end
end

function M.focus_editor(buf)
  if not normal(api.nvim_get_current_win()) then dismiss_float() end
  local win = find_editor()
  if win then return focus(win) end
  buf = buf or api.nvim_create_buf(true, false)
  for _, base in ipairs(api.nvim_tabpage_list_wins(0)) do
    if workspace(base) then
      api.nvim_win_set_buf(base, buf)
      return focus(base)
    end
  end
  local browser = find_tool("browser")
  if normal(browser) and api.nvim_win_get_tabpage(browser) == api.nvim_get_current_tabpage() then
    win = api.nvim_open_win(buf, true, { split = "right", win = browser })
    api.nvim_win_set_width(browser, 30)
    return focus(win)
  end
  return focus(api.nvim_open_win(buf, true, { split = "left", win = -1 }))
end

function M.hide(name)
  local win = find_tool(name)
  if not win then return end
  local current = api.nvim_get_current_win()
  remember(name, win)
  -- Neovim needs a tiled window, but it need not be an editable scratch file.
  local tab = api.nvim_win_get_tabpage(win)
  if normal(win) and #vim.tbl_filter(normal, api.nvim_tabpage_list_wins(tab)) == 1 then
    api.nvim_open_win(workspace_buffer(), false, { split = "left", win = win })
  end
  api.nvim_win_call(win, function() tools[name].close(win) end)
  if current == win then
    if not focus(origins[name]) then focus_base() end
  elseif valid(current) then
    focus(current)
  end
end

dismiss_float = function()
  local win = api.nvim_get_current_win()
  if normal(win) then return end
  local tab = api.nvim_get_current_tabpage()
  local base = tiled[tab]
  local name = tool_for(win)
  if name then M.hide(name) else api.nvim_win_close(win, false) end
  if normal(base) then focus(base) else focus_base() end
end

function M.toggle(name)
  local adapter = tools[name]
  if not adapter then return end
  local win = find_tool(name)
  local current = api.nvim_get_current_win()
  if win == current then return M.hide(name) end
  if win then
    origins[name] = current
    return focus(win)
  end
  dismiss_float()
  origins[name] = api.nvim_get_current_win()
  local editor_win = find_editor()
  if editor_win then focus(editor_win) end
  local base = api.nvim_get_current_win()
  local opened = false
  local function ready()
    if opened then return end
    local target = find_tool(name)
    if target then
      opened = true
      restore(name, target)
      if base ~= target and workspace(base) and normal(target) then api.nvim_win_close(base, true) end
      focus(target)
    end
  end
  adapter.open(ready)
  ready()
end

function M.focus(direction)
  dismiss_float()
  vim.cmd.wincmd(directions[direction].key)
  focus(api.nvim_get_current_win())
end

function M.move(direction)
  local win = api.nvim_get_current_win()
  if not normal(win) then return end
  local target = layout.moved(vim.fn.winlayout(), win, directions[direction])
  if vim.deep_equal(target, vim.fn.winlayout()) then return focus(win) end
  layout.apply(target, win)
  focus(win)
end

function M.resize(amount)
  local win = api.nvim_get_current_win()
  local cfg = api.nvim_win_get_config(win)
  if cfg.relative ~= "" then
    local width = math.max(1, math.min(vim.o.columns - 4, cfg.width + amount * options.resizeColumns))
    local height = math.max(1, math.min(vim.o.lines - vim.o.cmdheight - 4, cfg.height + amount * options.resizeRows))
    local _, adapter = tool_for(win)
    if adapter and adapter.resize then
      adapter.resize(win, width, height)
    else
      api.nvim_win_set_config(win, {
        relative = "editor", anchor = "NW", width = width, height = height,
        row = math.max(0, math.floor((vim.o.lines - vim.o.cmdheight - height - 2) / 2)),
        col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
      })
    end
  else
    local path = path_to(vim.fn.winlayout(), win)
    local parent = path and path[#path]
    if not parent then return end
    if parent.node[1] == "row" then
      api.nvim_win_set_width(win, math.max(1, api.nvim_win_get_width(win) + amount * options.resizeColumns))
    else
      api.nvim_win_set_height(win, math.max(1, api.nvim_win_get_height(win) + amount * options.resizeRows))
    end
  end
  focus(win)
end

function M.new()
  dismiss_float()
  local win = find_editor()
  if not win then return M.focus_editor() end
  focus(win)
  local vertical = api.nvim_win_get_width(win) >= 2 * api.nvim_win_get_height(win)
  local buf = api.nvim_create_buf(true, false)
  focus(api.nvim_open_win(buf, true, { win = win, split = vertical and "right" or "below" }))
end

function M.close()
  local win = api.nvim_get_current_win()
  local buf = api.nvim_win_get_buf(win)
  local name = tool_for(win)
  if name then return M.hide(name) end
  if not normal(win) then return dismiss_float() end
  if #vim.tbl_filter(normal, api.nvim_tabpage_list_wins(0)) == 1 then
    -- Keep unsaved files loaded without inventing another file buffer.
    api.nvim_win_set_buf(win, workspace_buffer())
  else
    vim.cmd.close()
    focus(api.nvim_get_current_win())
  end
  if api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" and not vim.bo[buf].modified
    and api.nvim_buf_get_name(buf) == "" and #vim.fn.win_findbuf(buf) == 0
    and api.nvim_buf_line_count(buf) == 1 and api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "" then
    api.nvim_buf_delete(buf, {})
  end
end

function M.close_buffer(buf)
  local current = api.nvim_get_current_win()
  if not buf then
    if not editor(current) then return M.close() end
    buf = api.nvim_get_current_buf()
  end
  if not api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then return end
  local discard = false
  if vim.bo[buf].modified then
    local name = api.nvim_buf_get_name(buf)
    local choice = vim.fn.confirm("Save changes to " .. (name == "" and "[No Name]" or name) .. "?",
      "&Yes\n&No\n&Cancel", 3)
    if choice == 0 or choice == 3 then return end
    if choice == 1 then
      local ok, err = pcall(api.nvim_buf_call, buf, vim.cmd.write)
      if not ok then vim.notify(err, vim.log.levels.ERROR); return end
    else
      discard = true
    end
  end
  local replacement
  for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
    if info.bufnr ~= buf and vim.bo[info.bufnr].buftype == "" then
      local is_tool = false
      for _, adapter in pairs(tools) do if adapter.matches(info.bufnr) then is_tool = true; break end end
      if not is_tool then replacement = info.bufnr; break end
    end
  end
  -- Move views off the file before deleting it: native buffer deletion and
  -- Barbar may otherwise select an unlisted terminal as the replacement.
  local views = {}
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    views[win] = api.nvim_win_call(win, vim.fn.winsaveview)
    api.nvim_win_set_buf(win, replacement or workspace_buffer())
  end
  local ok, err = pcall(api.nvim_buf_delete, buf, { force = discard })
  if api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
    -- A failed deletion must leave every file view intact.
    for win, view in pairs(views) do
      if valid(win) then
        api.nvim_win_set_buf(win, buf)
        api.nvim_win_call(win, function() vim.fn.winrestview(view) end)
      end
    end
    focus(current)
    if not ok then vim.notify(err, vim.log.levels.ERROR) end
    return
  end
  for win in pairs(views) do
    if workspace(win) then
      local tab = api.nvim_win_get_tabpage(win)
      if #vim.tbl_filter(normal, api.nvim_tabpage_list_wins(tab)) > 1 then api.nvim_win_close(win, true) end
    end
  end
  focus_base()
end

-- Let insert/terminal mode finish leaving before invoking plugin commands.
function M.dispatch(callback)
  local mode = api.nvim_get_mode().mode
  if mode:match("^[vV\22]") then
    vim.cmd("normal! " .. api.nvim_replace_termcodes("<Esc>", true, false, true))
  end
  if mode:match("^[itR]") then
    vim.cmd.stopinsert()
    vim.schedule(callback)
  else
    callback()
  end
end

function M.tool(name, hide)
  M.dispatch(function()
    if hide then M.hide(name) else M.toggle(name) end
  end)
end

function M.setup(opts)
  options = vim.tbl_extend("force", options, opts or {})
  require("window_management.tools").setup(M)
  local group = api.nvim_create_augroup("window_management", { clear = true })
  local workspace_options = {}
  api.nvim_create_autocmd("BufWinEnter", { group = group, callback = function()
    local win = api.nvim_get_current_win()
    if workspace(win) then
      if not workspace_options[win] then
        local saved = {}
        for name, value in pairs({ number = false, relativenumber = false, signcolumn = "no",
          foldcolumn = "0", cursorline = false, statuscolumn = "" }) do
          saved[name], vim.wo[win][name] = vim.wo[win][name], value
        end
        workspace_options[win] = saved
      end
    elseif workspace_options[win] then
      for name, value in pairs(workspace_options[win]) do vim.wo[win][name] = value end
      workspace_options[win] = nil
    end
  end })
  api.nvim_create_autocmd({ "BufEnter", "VimEnter" }, { group = group, callback = function(event)
    local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
    if not editor(win) or vim.bo[buf].modified then return end
    local name = api.nvim_buf_get_name(buf)
    local stat = name ~= "" and vim.uv.fs_stat(name)
    local directory = stat and stat.type == "directory"
    if not directory and not (event.event == "VimEnter" and vim.fn.argc() == 0 and name == "") then return end
    if directory then vim.cmd.tcd(vim.fn.fnameescape(name)) end
    vim.bo[buf].bufhidden, vim.bo[buf].buflisted = "wipe", false
    api.nvim_win_set_buf(win, workspace_buffer())
  end })
  local function track()
    local tab, win = api.nvim_get_current_tabpage(), api.nvim_get_current_win()
    if normal(win) then tiled[tab] = win end
    if editor(win) then
      local recent = vim.tbl_filter(function(id) return id ~= win and valid(id) end, editors[tab] or {})
      table.insert(recent, 1, win)
      editors[tab] = recent
    end
  end
  api.nvim_create_autocmd({ "WinEnter", "BufWinEnter" }, { group = group, callback = track })
  track()
end

return M
