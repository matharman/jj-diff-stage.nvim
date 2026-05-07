-- Pure module: reconstruct a file's content from its base (left) plus
-- selectively applied hunks.
--
-- For a file with at least one selection, each hunk is processed as follows:
--   del line, selected     -> removed from output (the deletion is applied)
--   del line, not selected -> kept in output (the deletion is reverted)
--   add line, selected     -> inserted into output (the addition is applied)
--   add line, not selected -> skipped (the addition is reverted)
--   context line           -> always kept (advances position in base)
--
-- A hunk with zero selected lines is therefore fully reverted (base content
-- is preserved), which satisfies the "unselected hunks revert to base" rule.
local M = {}

-- Returns the new file content as a string.
function M.apply(left_content, file_entry, sel_by_hunk)
  sel_by_hunk = sel_by_hunk or {}

  local base = vim.split(left_content, "\n", { plain = true })
  -- vim.fn.readfile strips the trailing newline sentinel; vim.split on a
  -- file ending in "\n" produces a trailing empty string we don't want.
  if base[#base] == "" then
    table.remove(base)
  end

  local out = {}
  local pos = 1  -- 1-based index into base[]

  for hi, hunk in ipairs(file_entry.hunks) do
    local hunk_start = hunk.old_start
    local sel = sel_by_hunk[hi] or {}

    -- Copy base lines that precede this hunk.
    -- For pure-insertion hunks (old_count == 0), old_start is the line *after*
    -- which the insertion happens, so we include that line before inserting.
    local pre_end = hunk.old_count == 0 and hunk_start or (hunk_start - 1)
    while pos <= pre_end do
      table.insert(out, base[pos])
      pos = pos + 1
    end

    -- Apply hunk lines selectively.
    for li, line in ipairs(hunk.lines) do
      if line.kind == " " then
        table.insert(out, line.text)
        pos = pos + 1
      elseif line.kind == "-" then
        if sel[li] then
          pos = pos + 1  -- apply deletion: skip base line
        else
          table.insert(out, base[pos])  -- revert deletion: keep base line
          pos = pos + 1
        end
      elseif line.kind == "+" then
        if sel[li] then
          table.insert(out, line.text)  -- apply addition
        end
        -- not selected: skip (revert addition)
      end
    end
  end

  -- Copy any remaining base lines after the last hunk.
  while pos <= #base do
    table.insert(out, base[pos])
    pos = pos + 1
  end

  return table.concat(out, "\n") .. "\n"
end

return M
