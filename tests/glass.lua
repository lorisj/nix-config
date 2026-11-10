-- nvim --headless -u NONE -i NONE -l tests/glass.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. "/modules/nixvim/glass")
vim.env.NIXVIM_COLOR_WASH = nil
vim.env.NIXVIM_GLASS = nil
local glass = require("loris.glass")
glass.setup()
local api = vim.api

local function render(width)
  vim.o.columns = width
  return api.nvim_eval_statusline(glass.statusline(), { maxwidth = width, highlights = true })
end

api.nvim_buf_set_name(0, "/tmp/100% café-文件.nix")
vim.bo.filetype = "nix"
api.nvim_buf_set_lines(0, 0, -1, false, { "one", "two", "three", "four" })
api.nvim_win_set_cursor(0, { 2, 1 })
local wide = render(160)
assert(wide.str:find("100%% café%-文件.nix"), "Filename percent and Unicode must survive statusline evaluation")
assert(wide.str:find("50%%"), "Progress must reflect the current buffer")
assert(wide.str:find("2:2", 1, true), "Cursor position must be current")
assert(wide.str:match("^ +") and wide.str:match(" +$"), "The wash must be centered with clear space outside")
for _, width in ipairs({ 8, 12, 20, 40, 80, 240 }) do
  local result = render(width)
  assert(result.width <= width, "Statusline overflow at width " .. width)
end

vim.o.columns = 160
local editor = api.nvim_get_current_win()
vim.cmd("vnew")
local sidebar = api.nvim_get_current_win()
vim.bo.filetype = "neo-tree"
glass.refresh()
assert(vim.wo[editor].winhighlight:find("Normal:GlassEditor", 1, true), "Editor material")
assert(vim.wo[sidebar].winhighlight:find("Normal:GlassSidebar", 1, true), "Sidebar material")
assert(api.nvim_win_get_config(editor).relative == "", "Editor must remain a normal split")
assert(api.nvim_win_get_config(sidebar).relative == "", "Sidebar must remain a normal split")
local layer = require("loris.glass_layer")
local layout = layer.layout()
assert(#layout.panes == 2 and #layout.holes == 0, "Track the actual split tree")
for _, pane in ipairs(layout.panes) do
  assert(pane.row + pane.height <= vim.o.lines - 1, "Pane material must not cover the global statusline")
end
vim.cmd("vertical resize 25")
assert(not vim.deep_equal(layer.layout(), layout), "Material geometry must follow a resized split")
vim.cmd("split")
assert(#layer.layout().panes == 3, "Horizontal splits must get their own rounded material")
vim.cmd("close")

local float_buf = api.nvim_create_buf(false, true)
local floating = api.nvim_open_win(float_buf, false, { relative = "editor", row = 1, col = 1, width = 20, height = 2 })
vim.wo[floating].winhighlight = "Normal:ErrorMsg"
glass.refresh()
assert(vim.wo[floating].winhighlight == "Normal:ErrorMsg", "Leave plugin popups alone")
assert(#layer.layout().holes == 1, "Keep pane material out of popup backgrounds")
api.nvim_win_close(floating, true)

api.nvim_set_current_win(editor)
local ns = api.nvim_create_namespace("glass-test-diagnostics")
vim.diagnostic.set(ns, 0, { { lnum = 0, col = 0, message = "example", severity = vim.diagnostic.severity.ERROR } })
assert(render(180).str:find("1 error", 1, true), "Show diagnostics rather than a fake ready state")
vim.diagnostic.reset(ns)

vim.env.NIXVIM_COLOR_WASH = "1"
vim.env.KITTY_WINDOW_ID = "123"
vim.env.KITTY_LISTEN_ON = nil
vim.env.TMUX = nil
glass.setup()
local shader = glass.statusline()
assert(shader:find("GlassBarText", 1, true), "Kitty uses the opaque shader mask")
assert(not shader:find("GlassWash", 1, true), "Do not preblend the shader's mask")
vim.cmd("ColorWash pause")
vim.cmd("ColorWash resume")
vim.env.TMUX = "/tmp/tmux-test"
glass.setup()
assert(glass.statusline():find("GlassWash", 1, true), "Multiplexers use the safe static fallback")

vim.wait(30)
print("Glass statusline: width, escaping, context, split behavior, diagnostics, and fallbacks passed")
vim.cmd("qa!")
