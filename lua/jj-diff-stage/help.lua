local M = {}

local win = nil

function M.open(cfg)
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_win_close(win, true)
    win = nil
    return
  end

  local lines = { "jj-diff-stage keybindings", string.rep("-", 40), "" }
  for _, binding in ipairs(cfg.keys) do
    local mode, lhs, desc = binding[1], binding[2], binding[3]
    local pad = math.max(1, 12 - #lhs)
    table.insert(lines, string.format("  %s  %s%s%s", mode, lhs, string.rep(" ", pad), desc))
  end

  local width = 50
  local height = #lines
  local ui = vim.api.nvim_list_uis()[1]
  local row = math.floor((ui.height - height) / 2)
  local col = math.floor((ui.width - width) / 2)

  local hbuf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(hbuf, 0, -1, false, lines)
  vim.bo[hbuf].modifiable = false
  vim.bo[hbuf].bufhidden = "wipe"

  win = vim.api.nvim_open_win(hbuf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " Help ",
    title_pos = "center",
  })

  -- Close on any keypress.
  vim.keymap.set("n", "q", function()
    vim.api.nvim_win_close(win, true)
    win = nil
  end, { buffer = hbuf, nowait = true })
  vim.keymap.set("n", "<Esc>", function()
    vim.api.nvim_win_close(win, true)
    win = nil
  end, { buffer = hbuf, nowait = true })
  vim.keymap.set("n", cfg.help_key, function()
    vim.api.nvim_win_close(win, true)
    win = nil
  end, { buffer = hbuf, nowait = true })
end

return M
