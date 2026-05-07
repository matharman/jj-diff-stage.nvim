local diff_mod = require("jj-diff-stage.diff")
local sel = require("jj-diff-stage.select")
local M = {}

-- Re-compute diffs, reconcile stale selections, and re-render.
-- state: the top-level state table from init.lua { left_dir, right_dir, files, cfg, help_key }
function M.run(state)
  local old_files = state.files
  local new_files = diff_mod.compute(state.left_dir, state.right_dir, state.cfg)

  sel.reconcile(old_files, new_files)
  state.files = new_files

  state.rerender()
end

-- Register a BufWritePost autocmd that triggers a re-diff whenever a file
-- under right_dir is saved.
function M.watch(state)
  local group = vim.api.nvim_create_augroup("JJStageRefresh", { clear = true })
  -- Match files at any depth under right_dir.
  for _, pattern in ipairs({ state.right_dir .. "/*", state.right_dir .. "/**/*" }) do
    vim.api.nvim_create_autocmd("BufWritePost", {
      pattern = pattern,
      callback = function()
        M.run(state)
      end,
      group = group,
    })
  end
end

return M
