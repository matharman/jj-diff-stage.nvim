-- Selection state: path -> hunk_idx -> line_idx -> true
-- Only non-context lines (add/del) are selectable.
local M = {}

local state = {}

function M.reset()
  state = {}
end

function M.is_selected(path, hunk_idx, line_idx)
  return state[path] ~= nil
    and state[path][hunk_idx] ~= nil
    and state[path][hunk_idx][line_idx] == true
end

function M.file_has_selection(path)
  return state[path] ~= nil and next(state[path]) ~= nil
end

function M.file_fully_selected(path, file_entry)
  if not M.file_has_selection(path) then return false end
  for hi, hunk in ipairs(file_entry.hunks) do
    for li, line in ipairs(hunk.lines) do
      if line.kind ~= " " and not M.is_selected(path, hi, li) then
        return false
      end
    end
  end
  return true
end

function M.hunk_has_selection(path, hunk_idx)
  return state[path] ~= nil and state[path][hunk_idx] ~= nil
    and next(state[path][hunk_idx]) ~= nil
end

function M.get_hunk_sel(path, hunk_idx)
  return (state[path] and state[path][hunk_idx]) or {}
end

function M.selected_paths()
  local paths = {}
  for path in pairs(state) do
    table.insert(paths, path)
  end
  table.sort(paths)
  return paths
end

local function set_line(path, hi, li, selected)
  if selected then
    state[path]     = state[path]     or {}
    state[path][hi] = state[path][hi] or {}
    state[path][hi][li] = true
  else
    if state[path] and state[path][hi] then
      state[path][hi][li] = nil
      if not next(state[path][hi]) then state[path][hi] = nil end
      if not next(state[path])     then state[path]     = nil end
    end
  end
end

function M.set_line(path, hi, li, selected)
  set_line(path, hi, li, selected)
end

function M.set_hunk(path, hi, hunk, selected)
  for li, line in ipairs(hunk.lines) do
    if line.kind ~= " " then
      set_line(path, hi, li, selected)
    end
  end
end

function M.set_file(path, file_entry, selected)
  for hi, hunk in ipairs(file_entry.hunks) do
    M.set_hunk(path, hi, hunk, selected)
  end
end

-- After a re-diff, attempt to preserve selections by matching on hunk position.
-- Hunks are keyed by (old_start, old_count), which anchors them to the left
-- file -- the left file never changes during a session, so this key is stable.
-- If a hunk merges or splits across re-diffs, its selections are dropped.
function M.reconcile(old_files, new_files)
  -- { path -> { "old_start,old_count" -> { line_idx -> true } } }
  local was_selected = {}
  for _, f in ipairs(old_files) do
    if not M.file_has_selection(f.path) then goto skip_old end
    was_selected[f.path] = {}
    for hi, hunk in ipairs(f.hunks) do
      local hunk_sel = {}
      for li, line in ipairs(hunk.lines) do
        if line.kind ~= " " and M.is_selected(f.path, hi, li) then
          hunk_sel[li] = true
        end
      end
      if next(hunk_sel) then
        local key = hunk.old_start .. "," .. hunk.old_count
        was_selected[f.path][key] = hunk_sel
      end
    end
    ::skip_old::
  end

  state = {}

  for _, f in ipairs(new_files) do
    if not was_selected[f.path] then goto skip_new end
    local path_sel = was_selected[f.path]
    for hi, hunk in ipairs(f.hunks) do
      local key = hunk.old_start .. "," .. hunk.old_count
      local hunk_sel = path_sel[key]
      if not hunk_sel then goto next_hunk end
      for li, line in ipairs(hunk.lines) do
        if line.kind ~= " " and hunk_sel[li] then
          set_line(f.path, hi, li, true)
        end
      end
      ::next_hunk::
    end
    ::skip_new::
  end
end

return M
