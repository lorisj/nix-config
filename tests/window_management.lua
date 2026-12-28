-- nvim --headless -u NONE -i NONE -l tests/window_management.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. "/modules/nixvim/window-management")
vim.o.hidden = true
vim.o.columns, vim.o.lines = 180, 60
local api = vim.api
local wm = require("window_management")
wm.setup()

local function current() return api.nvim_get_current_win() end
local function eq(actual, expected, message)
  assert(vim.deep_equal(actual, expected), message .. "\n" .. vim.inspect(actual))
end
local function reset()
  vim.cmd("tabonly!")
  vim.cmd("only!")
  vim.cmd.enew()
end

-- Three columns: a move takes one step and preserves window identity/options.
local a = current()
vim.cmd("rightbelow vnew")
local b = current()
vim.cmd("rightbelow vnew")
local c = current()
api.nvim_set_current_win(b)
vim.wo[b].number = true
local buf = api.nvim_win_get_buf(b)
wm.move("left")
eq(vim.fn.winlayout(), { "row", { { "leaf", b }, { "leaf", a }, { "leaf", c } } }, "Move one column left")
assert(current() == b and api.nvim_win_get_buf(b) == buf and vim.wo[b].number, "Move the window and its state")
wm.move("right")
eq(vim.fn.winlayout(), { "row", { { "leaf", a }, { "leaf", b }, { "leaf", c } } }, "Move one column right")
wm.focus("left")
assert(current() == a, "Directional focus")
wm.focus("left")
assert(current() == a, "Focus stops at the edge")
wm.move("up")
eq(vim.fn.winlayout(), { "col", { { "leaf", a }, { "row", { { "leaf", b }, { "leaf", c } } } } }, "Move up creates an outer row")
wm.focus("down")
assert(current() ~= a, "j direction is down")
wm.focus("up")
assert(current() == a, "k direction is up")
local height = api.nvim_win_get_height(a)
wm.resize(1)
assert(api.nvim_win_get_height(a) == height + 2, "Smart resize changes height in a column")
wm.resize(-1)
assert(api.nvim_win_get_height(a) == height, "Shrink reverses grow")

-- Enter and leave an adjacent nested group (AeroSpace's common move case).
reset()
a = current()
vim.cmd("rightbelow vnew")
b = current()
vim.cmd("rightbelow vnew")
c = current()
vim.cmd("belowright new")
local d = current()
api.nvim_set_current_win(b)
wm.move("right")
eq(vim.fn.winlayout(), { "row", { { "leaf", a }, { "col", { { "leaf", c }, { "leaf", b }, { "leaf", d } } } } }, "Enter the adjacent group")
wm.move("left")
eq(vim.fn.winlayout(), { "row", { { "leaf", a }, { "leaf", b }, { "col", { { "leaf", c }, { "leaf", d } } } } }, "Leave the group before crossing its neighbor")
local width = api.nvim_win_get_width(b)
wm.resize(1)
assert(api.nvim_win_get_width(b) == width + 5, "Smart resize changes width in a row")

-- Two nested groups: leave the right group as an entire middle column,
-- rather than splitting an arbitrary window inside the left group.
local layout = require("window_management.layout")
local grid = { "row", { { "col", { { "leaf", a }, { "leaf", b } } }, { "col", { { "leaf", c }, { "leaf", d } } } } }
layout.apply(grid)
eq(vim.fn.winlayout(), grid, "Build a grid with existing windows")
api.nvim_set_current_win(c)
wm.move("left")
eq(vim.fn.winlayout(), { "row", { { "col", { { "leaf", a }, { "leaf", b } } }, { "leaf", c }, { "leaf", d } } }, "Leave a group beside another group")
wm.move("left")
eq(vim.fn.winlayout(), { "row", { { "col", { { "leaf", a }, { "leaf", c }, { "leaf", b } } }, { "leaf", d } } }, "Next move enters the neighboring group")

-- Remember the actual last editor, even after visiting a tool pane.
api.nvim_set_current_win(a)
api.nvim_set_current_win(b)
api.nvim_set_current_win(c)
vim.bo[api.nvim_win_get_buf(c)].filetype = "neo-tree"
wm.focus_editor()
assert(current() == b, "Return to the last editor instead of the first file window")

-- A real terminal job survives hiding; singleton lookup also crosses tabs.
reset()
local origin = current()
local term_buf, term_job, opens = nil, nil, 0
wm.register("codex", {
  matches = function(buffer) return buffer == term_buf end,
  open = function()
    opens = opens + 1
    if not term_buf or not api.nvim_buf_is_valid(term_buf) then
      term_buf = api.nvim_create_buf(false, false)
    end
    api.nvim_open_win(term_buf, true, { win = 0, split = "right" })
    vim.bo[term_buf].bufhidden = "hide"
    if not term_job then term_job = vim.fn.jobstart({ "/bin/cat" }, { term = true }) end
  end,
  close = function(win) api.nvim_win_close(win, true) end,
})
wm.toggle("codex")
local term_win = current()
assert(opens == 1 and vim.bo[term_buf].buftype == "terminal", "Open terminal tool")
wm.move("left")
api.nvim_win_set_width(term_win, 37)
wm.toggle("codex")
assert(current() == origin and not api.nvim_win_is_valid(term_win), "Toggle returns to origin")
assert(vim.fn.jobwait({ term_job }, 0)[1] == -1, "Hiding preserves the running session")
wm.toggle("codex")
term_win = current()
assert(api.nvim_win_get_buf(term_win) == term_buf, "Reopen the same terminal buffer")
assert(api.nvim_win_get_width(term_win) == 37 and api.nvim_win_get_position(term_win)[2] == 0, "Restore tool size and placement")
local tab = api.nvim_get_current_tabpage()
vim.cmd.tabnew()
local other = current()
wm.toggle("codex")
assert(current() == term_win and api.nvim_get_current_tabpage() == tab and opens == 2, "Focus singleton across tabs without opening a duplicate")
wm.hide("codex")
assert(current() == other, "Return to the originating tab")
api.nvim_buf_delete(term_buf, { force = true })

-- Float focus/navigation, resize limits, and close dispatch.
reset()
a = current()
vim.cmd("rightbelow vnew")
b = current()
local float_buf
wm.register("terminal", {
  matches = function(buffer) return buffer == float_buf end,
  open = function()
    float_buf = float_buf or api.nvim_create_buf(false, true)
    api.nvim_open_win(float_buf, true, { relative = "editor", row = 2, col = 2, width = 40, height = 12 })
  end,
  close = function(win) api.nvim_win_close(win, true) end,
})
wm.toggle("terminal")
local floating = current()
wm.resize(1)
assert(api.nvim_win_get_width(floating) == 45 and api.nvim_win_get_height(floating) == 14, "Resize the overlay itself")
wm.focus("left")
assert(current() == a and not api.nvim_win_is_valid(floating), "Dismiss overlay and navigate from its underlying pane")
wm.toggle("terminal")
floating = current()
api.nvim_set_current_win(b)
wm.hide("terminal")
assert(current() == b and not api.nvim_win_is_valid(floating), "Explicit close from elsewhere retains focus")

-- Closing views must preserve modified files, including the last pane.
reset()
buf = api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved work" })
wm.new()
assert(vim.bo.buftype == "" and api.nvim_get_current_buf() ~= buf, "Create a fresh editor pane")
wm.close()
assert(api.nvim_get_current_buf() == buf, "Close only the new pane")
wm.close()
assert(api.nvim_buf_is_loaded(buf) and vim.bo[buf].modified, "Keep the last modified buffer loaded")
eq(api.nvim_buf_get_lines(buf, 0, -1, false), { "unsaved work" }, "Do not discard unsaved text")
assert(vim.bo.filetype == "editor-workspace" and not vim.bo.buflisted, "Last pane becomes an unlisted workspace")
assert(not vim.wo.number and not vim.wo.relativenumber, "Workspace has no editor gutter")
wm.new()
assert(#api.nvim_tabpage_list_wins(0) == 1 and vim.bo.buftype == "", "One editor replaces the blank workspace")

-- An editor is optional: opening tools and returning from them must not invent one.
reset()
local main = current()
for _, name in ipairs({ "browser", "codex" }) do
  local tool_buf = api.nvim_create_buf(false, true)
  wm.register(name, {
    matches = function(buffer) return buffer == tool_buf end,
    open = function() api.nvim_open_win(tool_buf, true, { split = "right", win = 0 }) end,
    close = function(win) api.nvim_win_close(win, true) end,
  })
end
wm.toggle("codex")
local codex = current()
api.nvim_set_current_win(main)
wm.close()
assert(#api.nvim_tabpage_list_wins(0) == 1 and current() == codex, "Codex can be the only pane")
wm.new()
assert(#api.nvim_tabpage_list_wins(0) == 2 and vim.bo.buftype == "", "Recreating an editor creates exactly one pane")
wm.close()
wm.toggle("browser")
assert(#api.nvim_tabpage_list_wins(0) == 2, "Opening a second tool does not create an editor")
wm.hide("browser")
assert(#api.nvim_tabpage_list_wins(0) == 1 and current() == codex, "Closing a tool returns to the surviving tool")
wm.hide("codex")
assert(#api.nvim_tabpage_list_wins(0) == 1 and vim.bo.filetype == "editor-workspace", "Closing the last tool leaves a blank workspace")

-- Cancel/save/discard decisions happen before moving modified file views.
wm.new()
local modified, confirm = api.nvim_get_current_buf(), vim.fn.confirm
for _, info in ipairs(vim.fn.getbufinfo({ buflisted = 1 })) do
  if info.bufnr ~= modified then vim.bo[info.bufnr].buflisted = false end
end
local filename = vim.fn.tempname()
api.nvim_buf_set_name(modified, filename)
api.nvim_buf_set_lines(modified, 0, -1, false, { "keep this text" })
vim.fn.confirm = function() return 3 end
wm.close_buffer()
assert(api.nvim_get_current_buf() == modified and vim.bo.modified, "Cancel preserves the modified file and its view")
vim.fn.confirm = function() return 1 end
wm.close_buffer()
eq(vim.fn.readfile(filename), { "keep this text" }, "Save writes the file before closing it")
assert(vim.bo.filetype == "editor-workspace", "Closing the last file returns to the workspace")
wm.new()
api.nvim_buf_set_lines(0, 0, -1, false, { "discard this text" })
vim.fn.confirm = function() return 2 end
wm.close_buffer()
assert(vim.bo.filetype == "editor-workspace", "Explicit discard closes an unnamed modified file")
vim.fn.confirm = confirm

print("Window management: movement, focus, resizing, singletons, terminal lifetime, floats, and unsaved buffers passed")
vim.cmd("qa!")
