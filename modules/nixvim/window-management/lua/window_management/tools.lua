local M = {}

function M.setup(manager)
  local function filetype(ft)
    return function(buf) return vim.bo[buf].filetype == ft end
  end
  manager.register("browser", {
    matches = filetype("neo-tree"),
    open = function() vim.cmd("Neotree action=focus") end,
    close = function() vim.cmd("Neotree close") end,
  })
  manager.register("codex", {
    matches = function(buf)
      local state = package.loaded["codex.state"]
      return vim.bo[buf].filetype == "codex" or (state and state.buf == buf)
    end,
    open = function() require("codex").open() end,
    close = function() require("codex").close() end,
  })
  manager.register("symbols", {
    matches = filetype("aerial"),
    open = function() vim.cmd("AerialOpen") end,
    close = function() vim.cmd("AerialClose") end,
  })
  manager.register("diagnostics", {
    matches = filetype("trouble"),
    open = function(ready)
      local view = require("trouble").open("diagnostics")
      if view then view:wait(ready) end
    end,
    close = function() require("trouble").close() end,
  })
  manager.register("terminal", {
    matches = filetype("floaterm"),
    open = function() vim.cmd("FloatermToggle") end,
    close = function() vim.cmd("FloatermHide") end,
    resize = function(win, width, height)
      local buf = vim.api.nvim_win_get_buf(win)
      vim.fn["floaterm#config#set"](buf, "width", math.min(width + 2, vim.o.columns - 2))
      vim.fn["floaterm#config#set"](buf, "height", math.min(height + 2, vim.o.lines - vim.o.cmdheight - 2))
      vim.fn["floaterm#window#on_vimresized"]()
    end,
  })
  manager.register("git", {
    matches = filetype("lazygit"),
    open = function() require("lazygit").lazygit() end,
    close = function(win)
      local buf = vim.api.nvim_win_get_buf(win)
      -- Deleting the last file-like buffer can leave its float displaying an
      -- empty replacement. Close the window explicitly, then stop the job.
      vim.api.nvim_win_close(win, true)
      if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_delete(buf, { force = true }) end
    end,
  })
end

return M
