-- Run with the built Nixvim: nvim --headless -i NONE -c 'luafile tests/window_management_plugins.lua'
-- Use local echo processes so no assistant request or Git operation is issued.
local api = vim.api
local wm = require("window_management")
vim.o.columns, vim.o.lines = 180, 60
vim.g.floaterm_shell = "/bin/cat"
require("codex").setup({ cmd = { "/bin/cat" } })

local scratch = vim.fn.tempname()
vim.fn.mkdir(scratch, "p")
vim.fn.writefile({ "#!/bin/sh", "exec /bin/cat" }, scratch .. "/lazygit")
vim.uv.fs_chmod(scratch .. "/lazygit", 493)
vim.env.PATH = scratch .. ":" .. vim.env.PATH
local sample = scratch .. "/sample.txt"
vim.fn.writefile({ "sample file" }, sample)
sample = vim.uv.fs_realpath(sample)

local function current() return api.nvim_get_current_win() end
local function key(keys) api.nvim_input(api.nvim_replace_termcodes(keys, true, false, true)) end
local origin, term, terminal_buffer, job, width, codex_buffer, codex_job
local git_win, git_buffer, git_job
local function capture_git()
  assert(vim.bo.filetype == "lazygit" and api.nvim_get_mode().mode == "t", "Git opens in terminal input")
  assert(api.nvim_win_get_config(0).relative ~= "", "Git is floating")
  git_win, git_buffer, git_job = current(), api.nvim_get_current_buf(), vim.b.terminal_job_id
end
local function git_closed()
  assert(current() == origin, "Git close restores the originating pane")
  assert(not api.nvim_win_is_valid(git_win), "Git close must not leave an empty floating window")
  assert(not api.nvim_buf_is_valid(git_buffer), "Git close disposes of its terminal buffer")
  assert(vim.fn.jobwait({ git_job }, 0)[1] ~= -1, "Git close stops its temporary terminal job")
end
local steps = {
  function()
    for _, mode in ipairs({ "n", "i", "t", "x" }) do
      for _, lhs in ipairs({ "qh", "qj", "qk", "ql", "qH", "qJ", "qK", "qL", "q=", "q-", "qq", "qm", "qb", "qB", "qc", "qC", "qt", "qT", "qg", "qG" }) do
        assert(vim.fn.maparg(lhs, mode) ~= "", mode .. " mapping missing: " .. lhs)
      end
      assert(vim.fn.maparg("q+", mode) == "", "Shifted plus must not be mapped")
    end
    origin = current()
    assert(vim.bo.filetype == "editor-workspace", "Start with only a blank workspace")
    key("qg")
  end,
  function()
    capture_git()
    key("qG")
  end,
  function()
    git_closed()
    assert(vim.bo.filetype == "editor-workspace", "qG returns to the blank workspace")
    key("qg")
  end,
  function()
    capture_git()
    key("qg")
  end,
  function()
    git_closed()
    assert(vim.bo.filetype == "editor-workspace", "qg returns to the blank workspace")
    wm.new()
    origin = current()
    key("iqb") -- Open the file browser from insert mode.
  end,
  function()
    assert(vim.bo.filetype == "neo-tree", "qb from insert mode opens the browser")
    local browser = current()
    wm.move("right")
    assert(current() == browser, "Browser window identity survives movement")
    local state = require("neo-tree.sources.manager").get_state("filesystem")
    require("neo-tree.utils").open_file(state, sample, "edit")
    assert(current() == origin and api.nvim_buf_get_name(0) == sample,
      "Browser target: expected " .. origin .. " / " .. sample .. ", got " .. current() .. " / " .. api.nvim_buf_get_name(0))
    wm.hide("browser")
    key("vqb") -- Same command from a visual selection.
  end,
  function()
    assert(vim.bo.filetype == "neo-tree", "qb works from visual mode")
    key("qB")
  end,
  function()
    assert(current() == origin, "Browser close restores focus")
    key("qt")
  end,
  function()
    assert(vim.bo.filetype == "floaterm" and api.nvim_get_mode().mode == "t", "Floating terminal starts in terminal input")
    term, terminal_buffer = current(), api.nvim_get_current_buf()
    job, width = vim.b.terminal_job_id, api.nvim_win_get_width(0)
    key("q=")
  end,
  function()
    assert(current() == term and api.nvim_win_get_width(0) == width + 5, "Resize works inside the real terminal")
    assert(api.nvim_get_mode().mode == "t", "Resizing retains terminal input")
    key("qT")
  end,
  function()
    assert(current() == origin and vim.fn.jobwait({ job }, 0)[1] == -1, "qT hides the terminal without killing it")
    key("qt")
  end,
  function()
    assert(api.nvim_get_current_buf() == terminal_buffer and api.nvim_win_get_width(0) == width + 5, "Terminal buffer and resized geometry survive reopening")
    key("qc") -- Open Codex from the floating terminal.
  end,
  function()
    assert(vim.bo.filetype == "codex" and api.nvim_get_mode().mode == "t", "Codex opens from another terminal")
    codex_buffer, codex_job = api.nvim_get_current_buf(), vim.b.terminal_job_id
    key("qH")
  end,
  function()
    assert(api.nvim_get_current_buf() == codex_buffer and api.nvim_get_mode().mode == "t", "Move Codex without replacing its window or leaving terminal input")
    key("qq")
  end,
  function()
    assert(current() == origin and vim.fn.jobwait({ codex_job }, 0)[1] == -1, "Shared close (qq) hides Codex and preserves its session")
    key("qc")
  end,
  function()
    assert(api.nvim_get_current_buf() == codex_buffer and vim.b.terminal_job_id == codex_job, "Codex reuses the session")
    key("qm")
  end,
  function()
    assert(current() == origin, "qm from terminal mode returns to the editor")
    key("qg")
  end,
  function()
    capture_git()
    key("qG")
  end,
  function()
    git_closed()
    vim.diagnostic.set(api.nvim_create_namespace("window_management_test"), api.nvim_get_current_buf(), {
      { lnum = 0, col = 0, message = "Test diagnostic", severity = vim.diagnostic.severity.WARN },
    })
    key("qd")
  end,
  function()
    assert(vim.bo.filetype == "trouble", "Diagnostics opens asynchronously and takes focus")
    wm.move("right")
    api.nvim_win_set_width(0, 42)
    key("qD")
  end,
  function()
    assert(current() == origin, "Diagnostics close restores focus")
    key("qd")
  end,
  function()
    assert(vim.bo.filetype == "trouble" and api.nvim_win_get_width(0) == 42, "Async tool reopening restores placement and size")
    key("qD")
  end,
  function()
    wm.hide("codex")
    for _, buf in ipairs({ terminal_buffer, codex_buffer }) do
      if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    end
    io.stdout:write("Plugin integration: mappings, modes, browser targeting, terminal resize, Codex session, Git, and diagnostics passed\n")
  end,
}

local index = 0
local function advance()
  index = index + 1
  local step = steps[index]
  if not step then vim.cmd("qa!"); return end
  local ok, err = xpcall(step, debug.traceback)
  if not ok then
    io.stderr:write("Step " .. index .. ": " .. err .. "\n")
    vim.cmd("cquit 1")
    return
  end
  vim.defer_fn(advance, 200)
end
vim.defer_fn(advance, 100)
