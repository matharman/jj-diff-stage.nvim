local sel = require("jj-diff-stage.select")
local ts_highlight = require("jj-diff-stage.ts_highlight")
local M = {}

local ns = vim.api.nvim_create_namespace("jj-diff-stage")

-- Internal state
local bufnr = nil
local line_map = {} -- lnr (1-based) -> semantic info table
local expanded_ch = {} -- file_idx -> bool (Changes section)
local expanded_sel = {} -- file_idx -> bool (Selected section)
local sec_expanded = { changes = true, selected = true }

-- ── highlight group setup ─────────────────────────────────────────────────

local function setup_hl()
  vim.api.nvim_set_hl(0, "JJStageHeader", { link = "Title", default = true })
  vim.api.nvim_set_hl(0, "JJStageSection", { link = "Statement", default = true })
  vim.api.nvim_set_hl(0, "JJStageFile", { link = "Directory", default = true })
  vim.api.nvim_set_hl(0, "JJStageHunkHead", { link = "Comment", default = true })
  vim.api.nvim_set_hl(0, "JJStageSelMark", { link = "SpecialChar", default = true })

  -- Use the colorscheme's DiffAdd/DiffDelete backgrounds when available;
  -- fall back to theme-appropriate colours so diff lines are always visible.
  local dark = vim.o.background == "dark"
  local function diff_hl(name, src, dark_bg, light_bg)
    local resolved = vim.api.nvim_get_hl(0, { name = src, link = false })
    if resolved.bg then
      vim.api.nvim_set_hl(0, name, { link = src, default = true })
    else
      vim.api.nvim_set_hl(0, name, { bg = dark and dark_bg or light_bg, default = true })
    end
  end
  diff_hl("JJStageAdd", "DiffAdd", 0x1e3a1e, 0xc8f0c8)
  diff_hl("JJStageDel", "DiffDelete", 0x3a1e1e, 0xf0c8c8)
  vim.api.nvim_set_hl(0, "JJStageNoEol", { link = "Comment", default = true })
end

-- ── helpers ───────────────────────────────────────────────────────────────

local function set_lines(lines)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
end

local function hl_line(lnr, group)
  -- lnr is 1-based
  vim.api.nvim_buf_set_extmark(bufnr, ns, lnr - 1, 0, {
    line_hl_group = group,
    priority = 10,
  })
end

local function sel_sign(lnr)
  -- Overlay ">>" in the sign column for selected lines.
  vim.api.nvim_buf_set_extmark(bufnr, ns, lnr - 1, 0, {
    sign_text = ">>",
    sign_hl_group = "JJStageSelMark",
    priority = 20,
  })
end

-- ── rendering ─────────────────────────────────────────────────────────────

-- Append lines to the output table and record semantic info.
-- Returns the next 1-based line number.
local function emit(out, lmap, info, text)
  table.insert(out, text)
  lmap[#out] = info
  return #out + 1
end

local function render_hunk_lines(out, lmap, file_idx, hunk_idx, hunk, section)
  for li, line in ipairs(hunk.lines) do
    local text = line.kind .. line.text
    emit(out, lmap, {
      kind = "hunk_line",
      section = section,
      file_idx = file_idx,
      hunk_idx = hunk_idx,
      line_idx = li,
    }, text)
    if line.no_newline then
      emit(out, lmap, { kind = "no_eol" }, "\\ No newline at end of file")
    end
  end
end

local function render_changes(out, lmap, files)
  local count = 0
  for _, f in ipairs(files) do
    if not sel.file_fully_selected(f.path, f) then
      count = count + 1
    end
  end
  emit(out, lmap, { kind = "section", section = "changes" }, "Changes (" .. count .. ")")

  if not sec_expanded.changes then
    return
  end

  for fi, f in ipairs(files) do
    if sel.file_fully_selected(f.path, f) then
      goto next_ch
    end

    local label = f.binary and ("  " .. f.status .. " [binary] " .. f.path) or ("  " .. f.status .. " " .. f.path)
    emit(out, lmap, { kind = "file", section = "changes", file_idx = fi }, label)

    if not expanded_ch[fi] then
      goto next_ch
    end
    if f.binary then
      goto next_ch
    end

    for hi, hunk in ipairs(f.hunks) do
      local hdr = "  @@ -"
        .. hunk.old_start
        .. ","
        .. hunk.old_count
        .. " +"
        .. hunk.new_start
        .. ","
        .. hunk.new_count
        .. " @@"
      emit(out, lmap, {
        kind = "hunk_header",
        section = "changes",
        file_idx = fi,
        hunk_idx = hi,
      }, hdr)
      render_hunk_lines(out, lmap, fi, hi, hunk, "changes")
    end

    ::next_ch::
  end
end

-- sel_diffs: path -> array of hunks from diff(left, patch-applied).
-- Each hunk is the same shape as those in diff.lua: { lines = [{kind, text}] }.
local function render_selected(out, lmap, files, sel_diffs)
  local sel_paths = sel.selected_paths()
  local sel_set = {}
  for _, p in ipairs(sel_paths) do
    sel_set[p] = true
  end

  local count = #sel_paths
  emit(out, lmap, { kind = "section", section = "selected" }, "Selected (" .. count .. ")")

  if not sec_expanded.selected then
    return
  end

  for fi, f in ipairs(files) do
    if not sel_set[f.path] then
      goto next_sel
    end

    local label = "  " .. f.status .. " " .. f.path
    emit(out, lmap, { kind = "sel_file", section = "selected", file_idx = fi }, label)

    if not expanded_sel[fi] then
      goto next_sel
    end

    local hunks = sel_diffs[f.path] or {}
    for shi, hunk in ipairs(hunks) do
      local hdr = "  @@ -"
        .. hunk.old_start
        .. ","
        .. hunk.old_count
        .. " +"
        .. hunk.new_start
        .. ","
        .. hunk.new_count
        .. " @@"
      emit(out, lmap, {
        kind = "sel_hunk_header",
        section = "selected",
        file_idx = fi,
        sel_hunk_idx = shi,
      }, hdr)
      for _, line in ipairs(hunk.lines) do
        emit(out, lmap, {
          kind = "sel_line",
          section = "selected",
          file_idx = fi,
          line_kind = line.kind,
          sel_hunk_idx = shi,
        }, line.kind .. line.text)
        if line.no_newline then
          emit(out, lmap, { kind = "no_eol" }, "\\ No newline at end of file")
        end
      end
    end

    ::next_sel::
  end
end

-- ── public API ────────────────────────────────────────────────────────────

-- Create (or reuse) the jj://diffedit buffer and return its number.
function M.get_or_create(cfg)
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    return bufnr
  end

  setup_hl()

  bufnr = vim.api.nvim_create_buf(true, true)
  vim.api.nvim_buf_set_name(bufnr, "jj://diffedit")

  local bo = vim.bo[bufnr]
  bo.buftype = "acwrite"
  bo.bufhidden = "hide"
  bo.swapfile = false
  bo.modifiable = false
  bo.filetype = "jj-diff-stage"

  vim.api.nvim_create_autocmd("BufWinEnter", {
    buffer = bufnr,
    callback = function()
      local wid = vim.fn.bufwinid(bufnr)
      if wid == -1 then
        return
      end
      vim.wo[wid].signcolumn = "yes"
      vim.wo[wid].wrap = false
      vim.wo[wid].number = false
      vim.wo[wid].relativenumber = false
      vim.wo[wid].foldcolumn = "0"
      vim.wo[wid].spell = false
      vim.wo[wid].list = false
    end,
  })

  for _, binding in ipairs(cfg.keys) do
    local mode, lhs, desc, fn, opts = binding[1], binding[2], binding[3], binding[4], binding[5] or {}
    opts = vim.tbl_extend("force", { buffer = bufnr, nowait = true, silent = true, desc = desc }, opts)
    vim.keymap.set(mode, lhs, fn, opts)
  end

  return bufnr
end

-- Render (or re-render) the full buffer content from current state.
-- sel_diffs: path -> [{old_start,old_count,new_start,new_count,lines}]
-- help_key: the lhs string bound to the help action, shown in the header.
function M.render(files, cfg, sel_diffs, help_key)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end

  sel_diffs = sel_diffs or {}
  help_key = help_key or "g?"
  local out = {}
  local lmap = {}

  -- Header
  local help_label = "Help: " .. help_key
  local pad = math.max(0, 78 - #"jj-diff-stage" - #help_label)
  emit(out, lmap, { kind = "header" }, "jj-diff-stage" .. string.rep(" ", pad) .. help_label)
  emit(out, lmap, { kind = "blank" }, "")

  render_changes(out, lmap, files)
  emit(out, lmap, { kind = "blank" }, "")
  render_selected(out, lmap, files, sel_diffs)

  vim.bo[bufnr].modifiable = true
  set_lines(out)
  vim.bo[bufnr].modifiable = false

  local kind_hl = {
    header          = "JJStageHeader",
    section         = "JJStageSection",
    file            = "JJStageFile",
    sel_file        = "JJStageFile",
    hunk_header     = "JJStageHunkHead",
    sel_hunk_header = "JJStageHunkHead",
    no_eol          = "JJStageNoEol",
  }
  local line_kind_hl = {
    ["+"] = "JJStageAdd",
    ["-"] = "JJStageDel",
  }

  -- Reapply highlights and selection markers.
  vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
  for lnr, info in pairs(lmap) do
    local hl = kind_hl[info.kind]
    if hl then
      hl_line(lnr, hl)
    elseif info.kind == "hunk_line" then
      local f = files[info.file_idx]
      local line = f.hunks[info.hunk_idx].lines[info.line_idx]
      local lhl = line_kind_hl[line.kind]
      if lhl then
        hl_line(lnr, lhl)
        if sel.is_selected(f.path, info.hunk_idx, info.line_idx) then
          sel_sign(lnr)
        end
      end
    elseif info.kind == "sel_line" then
      local lhl = line_kind_hl[info.line_kind]
      if lhl then
        hl_line(lnr, lhl)
        sel_sign(lnr)
      end
    end
  end

  line_map = lmap

  ts_highlight.apply(bufnr, lmap, files, cfg)

  vim.schedule(function()
    if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
      vim.bo[bufnr].modified = false
    end
  end)
end

-- ── line_map accessors ────────────────────────────────────────────────────

function M.get_line_info(lnr)
  return line_map[lnr]
end

function M.bufnr()
  return bufnr
end

-- Returns the buffer line number of the file entry for file_idx in section,
-- or nil if not found (e.g. section is collapsed).
function M.find_file_lnr(file_idx, section)
  local target_kind = section == "selected" and "sel_file" or "file"
  for lnr, info in pairs(line_map) do
    if info.kind == target_kind and info.file_idx == file_idx then
      return lnr
    end
  end
  return nil
end

-- ── expand / collapse ─────────────────────────────────────────────────────

function M.toggle_expand_file(fi, section)
  if section == "changes" then
    expanded_ch[fi] = not expanded_ch[fi]
  else
    expanded_sel[fi] = not expanded_sel[fi]
  end
end

function M.toggle_expand_section(section)
  sec_expanded[section] = not sec_expanded[section]
end

function M.expand_all_in_section(section, files)
  if section == "changes" then
    for fi = 1, #files do
      expanded_ch[fi] = true
    end
  else
    for fi = 1, #files do
      expanded_sel[fi] = true
    end
  end
end

function M.collapse_all_in_section(section, files)
  if section == "changes" then
    for fi = 1, #files do
      expanded_ch[fi] = false
    end
  else
    for fi = 1, #files do
      expanded_sel[fi] = false
    end
  end
end

function M.toggle_all_in_section(section, files)
  -- If any visible file is collapsed, expand all; otherwise collapse all.
  if section == "changes" then
    local any_collapsed = false
    for fi, f in ipairs(files) do
      if not sel.file_fully_selected(f.path, f) and not expanded_ch[fi] then
        any_collapsed = true
        break
      end
    end
    for fi, f in ipairs(files) do
      if not sel.file_fully_selected(f.path, f) then
        expanded_ch[fi] = any_collapsed
      end
    end
  else
    local any_collapsed = false
    for fi, f in ipairs(files) do
      if sel.file_has_selection(f.path) and not expanded_sel[fi] then
        any_collapsed = true
        break
      end
    end
    for fi, f in ipairs(files) do
      if sel.file_has_selection(f.path) then
        expanded_sel[fi] = any_collapsed
      end
    end
  end
end

-- ── hunk navigation ───────────────────────────────────────────────────────

-- Returns the buffer line number of the next/previous hunk_header after/before lnr.
function M.next_hunk_lnr(lnr)
  local max = vim.api.nvim_buf_line_count(bufnr)
  for l = lnr + 1, max do
    local info = line_map[l]
    if info and info.kind == "hunk_header" then
      return l
    end
  end
  return nil
end

function M.prev_hunk_lnr(lnr)
  for l = lnr - 1, 1, -1 do
    local info = line_map[l]
    if info and info.kind == "hunk_header" then
      return l
    end
  end
  return nil
end

-- Reset all expand/collapse state (used on open).
function M.reset_state()
  expanded_ch = {}
  expanded_sel = {}
  sec_expanded = { changes = true, selected = true }
  line_map = {}
end

return M
