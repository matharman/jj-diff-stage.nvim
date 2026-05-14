local sel   = require("jj-diff-stage.select")
local patch = require("jj-diff-stage.patch")
local M = {}

local function read_text(path)
  local lines = vim.fn.readfile(path)
  return table.concat(lines, "\n")
end

local function write_text(path, content)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local lines = vim.split(content, "\n", { plain = true })
  -- strip trailing empty entry produced by the "\n" patch.apply always appends
  if lines[#lines] == "" then table.remove(lines) end
  vim.fn.writefile(lines, path)
end

-- Prompt the user about an unsaved buffer. Returns "yes", "no", or "cancel".
local function prompt_save(path)
  local rel = vim.fn.fnamemodify(path, ":.")
  local ans = vim.fn.confirm(
    'Save changes to "' .. rel .. '" before applying?',
    "&Yes\n&No\n&Cancel",
    1
  )
  if     ans == 1 then return "yes"
  elseif ans == 2 then return "no"
  else                 return "cancel"
  end
end

-- Collect all Neovim buffers whose path lives under right_dir.
local function dirty_buffers_in(right_dir)
  local result = {}
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if not vim.api.nvim_buf_is_loaded(b) then goto skip end
    if not vim.bo[b].modified then goto skip end
    local bname = vim.api.nvim_buf_get_name(b)
    if bname:sub(1, #right_dir + 1) == right_dir .. "/" then
      table.insert(result, { bufnr = b, path = bname })
    end
    ::skip::
  end
  return result
end

-- Entry point called by BufWriteCmd on the jj://diffedit buffer.
function M.execute(files, left_dir, right_dir)
  -- Step 1: handle dirty buffers under right_dir.
  local dirty = dirty_buffers_in(right_dir)
  for _, db in ipairs(dirty) do
    if vim.o.autowrite or vim.o.autowriteall then
      vim.api.nvim_buf_call(db.bufnr, function() vim.cmd("silent write") end)
    else
      local decision = prompt_save(db.path)
      if decision == "cancel" then
        vim.notify("jj-diff-stage: write cancelled", vim.log.levels.WARN)
        return
      elseif decision == "yes" then
        vim.api.nvim_buf_call(db.bufnr, function() vim.cmd("silent write") end)
      end
      -- "no" -> use on-disk state, do nothing here
    end
  end

  -- Step 2: apply selections.
  for _, f in ipairs(files) do
    local rpath = right_dir .. "/" .. f.path
    local lpath = left_dir  .. "/" .. f.path

    if not sel.file_has_selection(f.path) then
      -- No selections: revert the right-dir file to the left-dir state.
      if f.status == "A" then
        -- File is new in right-dir; delete it to revert.
        vim.fn.delete(rpath)
      else
        -- "M" or "D": restore the left-dir content into right-dir.
        if vim.fn.filereadable(lpath) == 1 then
          write_text(rpath, read_text(lpath))
        end
      end
      goto skip_file
    end

    local left_content = ""
    if vim.fn.filereadable(lpath) == 1 then
      left_content = read_text(lpath)
    end

    local sel_by_hunk = {}
    for hi = 1, #f.hunks do
      local hs = sel.get_hunk_sel(f.path, hi)
      if next(hs) then
        sel_by_hunk[hi] = hs
      end
    end

    local new_content = patch.apply(left_content, f, sel_by_hunk)
    -- For deleted files, an empty result means all deletions were selected;
    -- leave the file absent in right_dir rather than creating an empty one.
    if f.status == "D" and new_content == "\n" then goto skip_file end
    write_text(rpath, new_content)

    ::skip_file::
  end

  -- Step 3: exit Neovim so jj can proceed.
  vim.cmd("qa!")
end

return M
