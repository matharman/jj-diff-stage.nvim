local M = {}

---@type Config
local defaults = {
  open = "buffer",
  help_key = "g?",
  diff_algorithm = "patience",
  context_lines = 10,
  treesitter = true,
  ts_priority = 100,
  keys = {
    {
      "n",
      "=",
      "Toggle file diff under cursor",
      function()
        require("jj-diff-stage").toggle_expand()
      end,
    },
    {
      "n",
      "zR",
      "Expand all file diffs",
      function()
        require("jj-diff-stage").expand_all()
      end,
    },
    {
      "n",
      "zM",
      "Collapse all file diffs",
      function()
        require("jj-diff-stage").collapse_all()
      end,
    },
    {
      "n",
      "zA",
      "Toggle all file diffs",
      function()
        require("jj-diff-stage").toggle_all()
      end,
    },
    {
      "n",
      "s",
      "Accept hunk under cursor",
      function()
        require("jj-diff-stage").select()
      end,
    },
    {
      "v",
      "s",
      "Accept changes in visual line selection",
      function()
        require("jj-diff-stage").select_v()
      end,
    },
    {
      "n",
      "u",
      "Un-accept hunk under cursor",
      function()
        require("jj-diff-stage").unselect()
      end,
    },
    {
      "v",
      "u",
      "Un-accept changes in visual line selection",
      function()
        require("jj-diff-stage").unselect_v()
      end,
    },
    {
      "n",
      "]h",
      "Go to next hunk",
      function()
        require("jj-diff-stage").next_hunk()
      end,
    },
    {
      "n",
      "[h",
      "Go to previous hunk",
      function()
        require("jj-diff-stage").prev_hunk()
      end,
    },
    {
      "n",
      "<CR>",
      "Open file under cursor in diff's RHS directory",
      function()
        require("jj-diff-stage").open_file()
      end,
    },
    {
      "n",
      "R",
      "Refresh diff view",
      function()
        require("jj-diff-stage").refresh()
      end,
    },
    {
      "n",
      "q",
      "Close diff view without saving",
      function()
        require("jj-diff-stage").quit()
      end,
    },
    {
      "n",
      "g?",
      "Open keybinding help",
      function()
        require("jj-diff-stage").help()
      end,
    },
  },
}

function M.build(user_cfg)
  local cfg = vim.deepcopy(defaults)
  if not user_cfg then
    return cfg
  end
  cfg.open           = user_cfg.open           or cfg.open
  cfg.help_key       = user_cfg.help_key       or cfg.help_key
  cfg.diff_algorithm = user_cfg.diff_algorithm or cfg.diff_algorithm
  cfg.context_lines  = user_cfg.context_lines  or cfg.context_lines
  if user_cfg.treesitter ~= nil then cfg.treesitter = user_cfg.treesitter end
  cfg.ts_priority    = user_cfg.ts_priority    or cfg.ts_priority
  if user_cfg.keys then cfg.keys = vim.deepcopy(user_cfg.keys) end
  return cfg
end

return M
