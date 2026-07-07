local M = {}

local function is_binary(path)
  local f = io.open(path, "rb")
  if not f then
    return true
  end
  local chunk = f:read(8192)
  f:close()
  if not chunk then
    return false
  end
  return chunk:find("\0") ~= nil
end

local function has_trailing_newline(path)
  local f = io.open(path, "rb")
  if not f then return false end
  local size = f:seek("end")
  if size == 0 then f:close(); return false end
  f:seek("set", size - 1)
  local last = f:read(1)
  f:close()
  return last == "\n"
end

local function read_text(path)
  local lines = vim.fn.readfile(path)
  local content = table.concat(lines, "\n")
  if has_trailing_newline(path) then
    content = content .. "\n"
  end
  return content
end

-- Returns an array of relative file paths under dir.
local function list_files(dir)
  local results = {}
  local paths = vim.fn.glob(dir .. "/**", false, true)
  for _, abs in ipairs(paths) do
    if vim.fn.isdirectory(abs) == 0 then
      -- +2: skip trailing slash + separator
      table.insert(results, abs:sub(#dir + 2))
    end
  end
  return results
end

-- Parses a unified diff string (as returned by vim.diff) into a list of hunks.
-- Each hunk: { old_start, old_count, new_start, new_count, lines[] }
-- Each line:  { kind = "context"|"add"|"del", text = string }
local function parse_hunks(diff_str)
  if not diff_str or diff_str == "" then
    return {}
  end

  local hunks = {}
  local cur = nil

  for raw_line in (diff_str .. "\n"):gmatch("([^\n]*)\n") do
    local os, oc, ns, nc = raw_line:match("^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@")
    if os then
      cur = {
        old_start = tonumber(os),
        old_count = tonumber(oc ~= "" and oc or "1"),
        new_start = tonumber(ns),
        new_count = tonumber(nc ~= "" and nc or "1"),
        lines = {},
      }
      table.insert(hunks, cur)
    elseif cur then
      local prefix = raw_line:sub(1, 1)
      local text = raw_line:sub(2)
      if vim.tbl_contains({ " ", "-", "+" }, prefix) then
        table.insert(cur.lines, { kind = prefix, text = text })
      elseif prefix == "\\" and #cur.lines > 0 then
        cur.lines[#cur.lines].no_newline = true
      end
    end
  end

  return hunks
end

-- Compute diffs between left_dir (base) and right_dir (working copy).
-- Returns a sorted array of file entries:
--   { path, status, binary, hunks }
--   status: "A" | "D" | "M"
function M.compute(left_dir, right_dir, cfg)
  local all_paths = {}

  for _, rel in ipairs(list_files(right_dir)) do
    all_paths[rel] = true
  end
  for _, rel in ipairs(list_files(left_dir)) do
    all_paths[rel] = true
  end

  local files = {}

  for rel in pairs(all_paths) do
    local lpath = left_dir .. "/" .. rel
    local rpath = right_dir .. "/" .. rel

    local l_exists = vim.fn.filereadable(lpath) == 1
    local r_exists = vim.fn.filereadable(rpath) == 1

    local status
    if l_exists and r_exists then
      status = "M"
    elseif r_exists then
      status = "A"
    else
      status = "D"
    end

    local binary = false
    if l_exists and is_binary(lpath) then
      binary = true
    end
    if r_exists and is_binary(rpath) then
      binary = true
    end

    local hunks = {}
    if not binary then
      local l_content = l_exists and read_text(lpath) or ""
      local r_content = r_exists and read_text(rpath) or ""

      if l_content == r_content then
        goto continue
      end

      local diff_str = vim.diff(l_content, r_content, {
        result_type = "unified",
        ctxlen = cfg.context_lines,
        algorithm = cfg.diff_algorithm,
      })
      hunks = parse_hunks(diff_str)

      if #hunks == 0 then
        goto continue
      end
    end

    table.insert(files, {
      path = rel,
      status = status,
      binary = binary,
      hunks = hunks,
    })

    ::continue::
  end

  table.sort(files, function(a, b)
    return a.path < b.path
  end)
  return files
end

M.parse_hunks = parse_hunks

return M
