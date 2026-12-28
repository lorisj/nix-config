-- Run with built Nixvim and a directory argument:
-- nvim --headless -i NONE . -c 'luafile tests/window_management_workspace.lua'
local api = vim.api
local wm = require('window_management')
require('codex').setup({ cmd = { '/bin/cat' } })
local sample = vim.fn.tempname() .. '.txt'
vim.fn.writefile({ 'workspace regression' }, sample)
sample = vim.uv.fs_realpath(sample)
local codex_buf, codex_win, codex_job
local function panes()
  return vim.tbl_filter(function(win) return api.nvim_win_get_config(win).relative == '' end,
    api.nvim_tabpage_list_wins(0))
end
local function check_codex(count)
  assert(#panes() == count, 'Unexpected pane count: ' .. #panes())
  local copies = vim.tbl_filter(function(win) return api.nvim_win_get_buf(win) == codex_buf end, api.nvim_list_wins())
  assert(#copies == 1 and copies[1] == codex_win, 'Codex must keep exactly one window')
  assert(require('codex.state').job == codex_job and vim.fn.jobwait({ codex_job }, 0)[1] == -1,
    'The original Codex session must survive')
end
local function blank()
  assert(#panes() == 1 and vim.bo.filetype == 'editor-workspace', 'Expected a blank workspace')
  assert(not vim.bo.buflisted and not vim.bo.modifiable, 'Workspace is not an editable file')
  assert(not vim.wo.number and not vim.wo.relativenumber and vim.wo.statuscolumn == '', 'Workspace has no gutter')
end
local function open_file()
  local state = require('neo-tree.sources.manager').get_state('filesystem')
  require('neo-tree.utils').open_file(state, sample, 'edit')
  assert(api.nvim_buf_get_name(0) == sample, 'Browser opens the selected file')
end
local steps = {
  function()
    blank()
    for _, buf in ipairs(api.nvim_list_bufs()) do assert(not vim.bo[buf].buflisted, 'No startup file tabs') end
    wm.toggle('browser')
  end,
  function()
    assert(#panes() == 1 and vim.bo.filetype == 'neo-tree', 'Browser opens alone')
    wm.toggle('codex')
  end,
  function()
    codex_buf, codex_win, codex_job = api.nvim_get_current_buf(), api.nvim_get_current_win(), vim.b.terminal_job_id
    check_codex(2)
    wm.new()
    check_codex(3)
    assert(vim.bo.buftype == '', 'Explicit new pane is editable')
    wm.close()
    check_codex(2)
    open_file()
    check_codex(3)
    api.nvim_input('X')
  end,
  function()
    check_codex(2)
    open_file()
    check_codex(3)
    local closed = api.nvim_get_current_buf()
    api.nvim_set_current_win(codex_win)
    require('barbar.events').close_click_handler(closed)
    check_codex(2)
    open_file()
    check_codex(3)
    local file = api.nvim_get_current_buf()
    api.nvim_buf_set_lines(file, 0, -1, false, { 'unsaved edit' })
    wm.close()
    check_codex(2)
    assert(api.nvim_buf_is_loaded(file) and vim.bo[file].modified, 'Closing a pane preserves unsaved edits')
    open_file()
    check_codex(3)
    assert(api.nvim_get_current_line() == 'unsaved edit', 'Reopening restores the file, not Codex')
    wm.close()
    wm.hide('browser')
    check_codex(1)
  end,
  function()
    wm.new()
    check_codex(2)
    wm.close()
    check_codex(1)
    wm.hide('codex')
    blank()
    wm.toggle('codex')
  end,
  function()
    codex_win = api.nvim_get_current_win()
    check_codex(1)
    wm.hide('codex')
    blank()
    api.nvim_buf_delete(codex_buf, { force = true })
    io.stdout:write('Workspace: blank startup, optional editor, browser, file closing, and single Codex session passed\n')
  end,
}
local index = 0
local function advance()
  index = index + 1
  if not steps[index] then vim.cmd('qa!'); return end
  local ok, err = xpcall(steps[index], debug.traceback)
  if not ok then io.stderr:write('Step ' .. index .. ': ' .. err .. '\n'); vim.cmd('cquit 1'); return end
  vim.defer_fn(advance, 200)
end
vim.defer_fn(advance, 200)
