local M = {}
local api = vim.api

function M.path(node, win, path)
  path = path or {}
  if node[1] == "leaf" then return node[2] == win and path or nil end
  for index, child in ipairs(node[2]) do
    path[#path + 1] = { node = node, index = index }
    local found = M.path(child, win, path)
    if found then return found end
    path[#path] = nil
  end
end

function M.leaf(node, last)
  if node[1] == "leaf" then return node[2] end
  return M.leaf(node[2][last and #node[2] or 1], last)
end

local function normalize(node)
  if node[1] == "leaf" then return node end
  local children = {}
  for _, child in ipairs(node[2]) do
    child = normalize(child)
    if child then
      if child[1] == node[1] then vim.list_extend(children, child[2])
      else children[#children + 1] = child end
    end
  end
  if #children == 0 then return end
  if #children == 1 then return children[1] end
  return { node[1], children }
end

-- AeroSpace-style tree movement: reorder siblings, enter an adjacent group,
-- leave a group one level at a time, or create an outer row/column.
function M.moved(tree, win, direction)
  tree = vim.deepcopy(tree)
  local path = M.path(tree, win)
  if not path or #path == 0 then return tree end
  local parent = path[#path]
  if parent.node[1] == direction.axis then
    local neighbor_index = parent.index + direction.step
    local neighbor = parent.node[2][neighbor_index]
    if neighbor then
      local moving = table.remove(parent.node[2], parent.index)
      if neighbor[1] == "leaf" then
        table.insert(parent.node[2], neighbor_index, moving)
      else
        table.insert(neighbor[2], direction.step > 0 and 2 or #neighbor[2], moving)
      end
      return normalize(tree)
    end
    if #path == 1 then return tree end
  end
  local moving = table.remove(parent.node[2], parent.index)
  for depth = #path - 1, 1, -1 do
    local ancestor = path[depth]
    if ancestor.node[1] == direction.axis then
      table.insert(ancestor.node[2], ancestor.index + (direction.step > 0 and 1 or 0), moving)
      return normalize(tree)
    end
  end
  local children = direction.step > 0 and { tree, moving } or { moving, tree }
  return normalize({ direction.axis, children })
end

local function leaves(tree, result)
  result = result or {}
  if tree[1] == "leaf" then result[#result + 1] = tree[2]
  else for _, child in ipairs(tree[2]) do leaves(child, result) end end
  return result
end

-- Reparent real windows, never swap buffers or recreate plugin windows. The
-- first pass orders leaves at the root; the second builds each nested group
-- around its first leaf. Build the siblings before descending into children.
function M.apply(tree, moving)
  if tree[1] == "leaf" then return end
  local sizes = {}
  for _, win in ipairs(leaves(tree)) do
    sizes[win] = { width = api.nvim_win_get_width(win), height = api.nvim_win_get_height(win) }
  end
  -- Most moves need only one native relocation. Rebuild the surrounding
  -- groups only when the destination is between two nested containers.
  if moving then
    local path = M.path(tree, moving)
    local parent = path[#path]
    local next_child = parent.node[2][parent.index + 1]
    local previous = parent.node[2][parent.index - 1]
    local target, before
    if next_child and next_child[1] == "leaf" then target, before = next_child[2], true
    elseif previous and previous[1] == "leaf" then target, before = previous[2], false
    elseif #path == 1 and (parent.index == 1 or parent.index == #parent.node[2]) then
      target, before = -1, parent.index == 1
    end
    if target then
      api.nvim_win_set_config(moving, {
        win = target, split = parent.node[1] == "row" and (before and "left" or "right")
          or (before and "above" or "below"),
      })
      if vim.deep_equal(vim.fn.winlayout(), tree) then return end
    end
  end
  for _, win in ipairs(leaves(tree)) do
    api.nvim_win_set_config(win, { win = -1, split = tree[1] == "row" and "right" or "below" })
  end
  local function group(node, root)
    if node[1] == "leaf" then return end
    if not root then
      for index = 2, #node[2] do
        api.nvim_win_set_config(M.leaf(node[2][index]), {
          win = M.leaf(node[2][index - 1]), split = node[1] == "row" and "right" or "below",
        })
      end
    end
    for _, child in ipairs(node[2]) do group(child, false) end
  end
  group(tree, true)
  -- Retain user-adjusted sizes where the new split geometry permits it.
  for _, win in ipairs(leaves(tree)) do
    local path = M.path(tree, win)
    if path[#path].node[1] == "row" then api.nvim_win_set_width(win, sizes[win].width)
    else api.nvim_win_set_height(win, sizes[win].height) end
  end
end

return M
