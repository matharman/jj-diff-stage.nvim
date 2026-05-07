local M = {}

local ts_ns = vim.api.nvim_create_namespace("jj-diff-stage-ts")

-- parser_cache[lang] = { hash = string, parser = LanguageTree }
local parser_cache = {}

local function get_cached_parser(lang, src)
  local hash = vim.fn.sha256(src)
  local entry = parser_cache[lang]
  if entry and entry.hash == hash then
    return entry.parser
  end
  local ok, parser = pcall(vim.treesitter.get_string_parser, src, lang)
  if not ok then return nil end
  parser_cache[lang] = { hash = hash, parser = parser }
  return parser
end

-- Collect all code lines (hunk_line + sel_line) from lmap, grouped by file_idx.
-- Returns { [file_idx] = { {lnr, text}, ... } } sorted by lnr.
local function collect_file_lines(bufnr, lmap)
  local buf_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local result = {}
  for lnr, info in pairs(lmap) do
    if info.kind == "hunk_line" or info.kind == "sel_line" then
      local fi = info.file_idx
      result[fi] = result[fi] or {}
      table.insert(result[fi], { lnr = lnr, text = buf_lines[lnr] or "" })
    end
  end
  for _, lines in pairs(result) do
    table.sort(lines, function(a, b) return a.lnr < b.lnr end)
  end
  return result
end

-- Build virtual source string and row mapping from a sorted list of buffer lines.
-- Gap rows (nil in virt_row_to_lnr) are inserted between non-contiguous runs so
-- that multi-line treesitter captures have accurate relative positioning.
-- Returns: virt_src (string), virt_row_to_lnr (0-based virt row -> 1-based buf lnr)
local function build_virtual_source(lines)
  local virt_rows       = {}
  local virt_row_to_lnr = {}
  local virt_row        = 0

  for i, entry in ipairs(lines) do
    if i > 1 then
      local gap = entry.lnr - lines[i - 1].lnr - 1
      for _ = 1, gap do
        table.insert(virt_rows, "")
        -- virt_row_to_lnr[virt_row] is intentionally nil (gap row)
        virt_row = virt_row + 1
      end
    end

    -- Strip the single-char diff prefix (+/-/space).
    local text = entry.text
    if #text > 0 then text = text:sub(2) end
    table.insert(virt_rows, text)
    virt_row_to_lnr[virt_row] = entry.lnr
    virt_row = virt_row + 1
  end

  return table.concat(virt_rows, "\n"), virt_row_to_lnr
end

local function highlight_file(bufnr, lang, lines, ts_priority)
  local virt_src, virt_row_to_lnr = build_virtual_source(lines)
  if #virt_src == 0 then return end

  local parser = get_cached_parser(lang, virt_src)
  if not parser then return end

  local trees = parser:parse()
  if not trees or not trees[1] then return end

  local ok, query = pcall(vim.treesitter.query.get, lang, "highlights")
  if not ok or not query then return end

  for id, node in query:iter_captures(trees[1]:root(), virt_src, 0, -1) do
    local capture_name = query.captures[id]
    local sr, sc, er, ec = node:range()

    local buf_start = virt_row_to_lnr[sr]
    if not buf_start then goto continue end

    if sr == er then
      vim.api.nvim_buf_set_extmark(bufnr, ts_ns, buf_start - 1, sc + 1, {
        end_row  = buf_start - 1,
        end_col  = ec + 1,
        hl_group = "@" .. capture_name,
        priority = ts_priority,
      })
    else
      -- Multi-line: require every row in the span to be a real (non-gap) line.
      local buf_end = virt_row_to_lnr[er]
      if not buf_end then goto continue end
      local span_ok = true
      for r = sr + 1, er - 1 do
        if not virt_row_to_lnr[r] then span_ok = false; break end
      end
      if not span_ok then goto continue end
      vim.api.nvim_buf_set_extmark(bufnr, ts_ns, buf_start - 1, sc + 1, {
        end_row  = buf_end - 1,
        end_col  = ec + 1,
        hl_group = "@" .. capture_name,
        priority = ts_priority,
      })
    end

    ::continue::
  end
end

function M.apply(bufnr, lmap, files, cfg)
  if not cfg.treesitter then return end
  vim.api.nvim_buf_clear_namespace(bufnr, ts_ns, 0, -1)

  local ts_priority = cfg.ts_priority or 100
  local file_lines  = collect_file_lines(bufnr, lmap)

  for fi, lines in pairs(file_lines) do
    local f = files[fi]
    if f.binary then goto skip end
    local lang = vim.filetype.match({ filename = f.path })
    if lang then
      highlight_file(bufnr, lang, lines, ts_priority)
    end
    ::skip::
  end
end

function M.clear(bufnr)
  vim.api.nvim_buf_clear_namespace(bufnr, ts_ns, 0, -1)
end

return M
