local cfg_mod     = require("jj-diff-stage.config")
local diff_mod    = require("jj-diff-stage.diff")
local patch_mod   = require("jj-diff-stage.patch")
local buf         = require("jj-diff-stage.buffer")
local sel         = require("jj-diff-stage.select")
local write_mod   = require("jj-diff-stage.write")
local refresh_mod = require("jj-diff-stage.refresh")
local help_mod    = require("jj-diff-stage.help")

local M = {}

-- Top-level state shared across all handlers.
local state = {
  left_dir  = nil,
  right_dir = nil,
  files     = {},
  cfg       = cfg_mod.build(nil),
  help_key  = "g?",
  -- sel_diffs: path -> { hunks = [...], orig_hunks = {[sel_idx] = [orig_hi,...]} }
  sel_diffs = {},
}

-- ── setup ─────────────────────────────────────────────────────────────────

function M.setup(user_cfg)
  state.cfg = cfg_mod.build(user_cfg)
  state.help_key = state.cfg.help_key
end

-- ── open ──────────────────────────────────────────────────────────────────

-- ── helpers ───────────────────────────────────────────────────────────────

-- For each file with active selections, compute a true unified diff of
-- left vs patch-applied content, so the Selected section shows real context.
local function compute_sel_diffs()
  if not state.left_dir then return {} end
  local result = {}
  for _, f in ipairs(state.files) do
    if f.binary or not sel.file_has_selection(f.path) then goto skip end

    local lpath = state.left_dir .. "/" .. f.path
    local left_content = vim.fn.filereadable(lpath) == 1
      and table.concat(vim.fn.readfile(lpath), "\n") or ""

    local sel_by_hunk = {}
    for hi = 1, #f.hunks do
      local hs = sel.get_hunk_sel(f.path, hi)
      if next(hs) then sel_by_hunk[hi] = hs end
    end

    local applied = patch_mod.apply(left_content, f, sel_by_hunk)

    local diff_str = vim.diff(left_content, applied, {
      result_type = "unified",
      ctxlen      = state.cfg.context_lines,
      algorithm   = state.cfg.diff_algorithm,
    })
    local hunks = diff_mod.parse_hunks(diff_str)

    -- Map each sel_diff hunk -> contributing original hunk indices
    -- by overlapping old-file line ranges.
    local orig_hunks = {}
    for si, sd in ipairs(hunks) do
      orig_hunks[si] = {}
      for hi, oh in ipairs(f.hunks) do
        if not sel_by_hunk[hi] then goto next_oh end
        local overlaps
        if oh.old_count == 0 and sd.old_count == 0 then
          overlaps = oh.old_start == sd.old_start
        elseif oh.old_count == 0 then
          overlaps = sd.old_start <= oh.old_start
                 and oh.old_start <= sd.old_start + sd.old_count
        elseif sd.old_count == 0 then
          overlaps = oh.old_start <= sd.old_start
                 and sd.old_start <= oh.old_start + oh.old_count
        else
          overlaps = oh.old_start <= sd.old_start + sd.old_count - 1
                 and sd.old_start <= oh.old_start + oh.old_count - 1
        end
        if overlaps then
          table.insert(orig_hunks[si], hi)
        end
        ::next_oh::
      end
    end

    result[f.path] = { hunks = hunks, orig_hunks = orig_hunks }
    ::skip::
  end
  return result
end

local function render_from_cache()
  local sel_hunks = {}
  for path, entry in pairs(state.sel_diffs) do
    sel_hunks[path] = entry.hunks
  end
  buf.render(state.files, state.cfg, sel_hunks, state.help_key)
end

local function rerender()
  state.sel_diffs = compute_sel_diffs()
  render_from_cache()
end

local function info_at_cursor()
  return buf.get_line_info(vim.fn.line("."))
end

-- ── open ──────────────────────────────────────────────────────────────────

function M.open(left_dir, right_dir)
  state.left_dir = left_dir
  state.right_dir = right_dir
  state.help_key = state.cfg.help_key

  sel.reset()
  buf.reset_state()

  state.files = diff_mod.compute(left_dir, right_dir, state.cfg)

  local bufnr = buf.get_or_create(state.cfg)

  -- Wire BufWriteCmd (triggered by :w / ZZ / :wq) to our write algorithm.
  -- Use a named group so re-opening doesn't stack duplicate autocmds.
  vim.api.nvim_create_autocmd("BufWriteCmd", {
    buffer = bufnr,
    callback = function()
      write_mod.execute(state.files, state.left_dir, state.right_dir)
    end,
    group = vim.api.nvim_create_augroup("JJStageWrite", { clear = true }),
  })

  state.rerender = rerender

  rerender()

  -- Display the buffer in the current window.
  vim.api.nvim_set_current_buf(bufnr)

  -- Move cursor to first file entry.
  vim.fn.cursor(3, 1)

  refresh_mod.watch(state)
end

-- ── select / unselect ─────────────────────────────────────────────────────

-- linewise=true: act on the individual line (used by visual-range selection).
-- linewise=false (default): act on the whole hunk when inside a hunk body.
local function select_at(lnr, selected, linewise)
  local info = buf.get_line_info(lnr)
  if not info then return false end

  if info.kind == "hunk_line" then
    local f    = state.files[info.file_idx]
    local line = f.hunks[info.hunk_idx].lines[info.line_idx]
    if line.kind == " " then return false end
    if linewise then
      sel.set_line(f.path, info.hunk_idx, info.line_idx, selected)
    else
      sel.set_hunk(f.path, info.hunk_idx, f.hunks[info.hunk_idx], selected)
    end
    return true
  elseif info.kind == "hunk_header" then
    local f = state.files[info.file_idx]
    sel.set_hunk(f.path, info.hunk_idx, f.hunks[info.hunk_idx], selected)
    return true
  elseif info.kind == "file" then
    local f = state.files[info.file_idx]
    sel.set_file(f.path, f, selected)
    return true
  elseif info.kind == "sel_file" then
    local f = state.files[info.file_idx]
    sel.set_file(f.path, f, selected)
    return true
  elseif info.kind == "sel_hunk_header" or info.kind == "sel_line" then
    if info.kind == "sel_line" and info.line_kind == " " then return false end
    local f = state.files[info.file_idx]
    local entry = state.sel_diffs[f.path]
    if entry and info.sel_hunk_idx then
      for _, hi in ipairs(entry.orig_hunks[info.sel_hunk_idx] or {}) do
        sel.set_hunk(f.path, hi, f.hunks[hi], selected)
      end
    else
      sel.set_file(f.path, f, selected)
    end
    return true
  end

  return false
end

local function select_range(start_lnr, end_lnr, selected)
  local changed = false
  for lnr = start_lnr, end_lnr do
    if select_at(lnr, selected, true) then  -- visual: always linewise
      changed = true
    end
  end
  return changed
end

function M.select()
  if select_at(vim.fn.line("."), true) then
    rerender()
  end
end

function M.unselect()
  if select_at(vim.fn.line("."), false) then
    rerender()
  end
end

-- Read the current visual selection extents and exit visual mode.
-- Must be called while Neovim is still in visual mode (i.e. from a "v" mapping).
local function consume_visual()
  local mode = vim.api.nvim_get_mode().mode
  local sl, el, cursor_line
  if mode:match("^[vV\22]") then
    local vpos = vim.fn.getpos("v")
    local cpos = vim.fn.getpos(".")
    sl          = math.min(vpos[2], cpos[2])
    el          = math.max(vpos[2], cpos[2])
    cursor_line = cpos[2]
    vim.api.nvim_feedkeys(
      vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
  else
    sl          = vim.fn.line("'<")
    el          = vim.fn.line("'>")
    cursor_line = vim.fn.line(".")
  end
  return sl, el, cursor_line
end

function M.select_v()
  local sl, el, cursor_line = consume_visual()
  if sl == 0 or el == 0 then return end
  if select_range(sl, el, true) then
    rerender()
    vim.fn.cursor(cursor_line, 1)
  end
end

function M.unselect_v()
  local sl, el, cursor_line = consume_visual()
  if sl == 0 or el == 0 then return end
  if select_range(sl, el, false) then
    rerender()
    vim.fn.cursor(cursor_line, 1)
  end
end

-- ── expand / collapse ─────────────────────────────────────────────────────

local function cursor_section()
  local info = info_at_cursor()
  if info and info.section then
    return info.section
  end
  return "changes"
end

function M.toggle_expand()
  local info = info_at_cursor()
  if not info then
    return
  end

  local jump_to_file = nil

  if info.kind == "section" then
    buf.toggle_expand_section(info.section)
  elseif info.kind == "file" then
    local f = state.files[info.file_idx]
    if f.binary then return end
    buf.toggle_expand_file(info.file_idx, "changes")
  elseif info.kind == "sel_file" then
    buf.toggle_expand_file(info.file_idx, "selected")
  elseif info.kind == "hunk_header" or info.kind == "hunk_line" then
    local section = info.section or "changes"
    buf.toggle_expand_file(info.file_idx, section)
    jump_to_file = { info.file_idx, section }
  elseif info.kind == "sel_hunk_header" or info.kind == "sel_line" then
    buf.toggle_expand_file(info.file_idx, "selected")
    jump_to_file = { info.file_idx, "selected" }
  end

  render_from_cache()

  if jump_to_file then
    local lnr = buf.find_file_lnr(jump_to_file[1], jump_to_file[2])
    if lnr then vim.fn.cursor(lnr, 1) end
  end
end

function M.expand_all()
  buf.expand_all_in_section(cursor_section(), state.files)
  render_from_cache()
end

function M.collapse_all()
  buf.collapse_all_in_section(cursor_section(), state.files)
  render_from_cache()
end

function M.toggle_all()
  buf.toggle_all_in_section(cursor_section(), state.files)
  render_from_cache()
end

-- ── hunk navigation ───────────────────────────────────────────────────────

function M.next_hunk()
  local lnr = buf.next_hunk_lnr(vim.fn.line("."))
  if lnr then
    vim.fn.cursor(lnr, 1)
  end
end

function M.prev_hunk()
  local lnr = buf.prev_hunk_lnr(vim.fn.line("."))
  if lnr then
    vim.fn.cursor(lnr, 1)
  end
end

-- ── open file ─────────────────────────────────────────────────────────────

function M.open_file()
  local info = info_at_cursor()
  if not info then
    return
  end

  local file_idx = info.file_idx
  if not file_idx then
    return
  end

  local f = state.files[file_idx]
  local path = state.right_dir .. "/" .. f.path

  if vim.fn.filereadable(path) ~= 1 then
    vim.notify("jj-diff-stage: file not found in right dir: " .. f.path, vim.log.levels.WARN)
    return
  end

  local cmd
  if state.cfg.open == "vsplit" then
    cmd = "vsplit " .. vim.fn.fnameescape(path)
  elseif state.cfg.open == "hsplit" then
    cmd = "split " .. vim.fn.fnameescape(path)
  elseif state.cfg.open == "tab" then
    cmd = "tabedit " .. vim.fn.fnameescape(path)
  else
    cmd = "edit " .. vim.fn.fnameescape(path)
  end

  vim.cmd(cmd)
end

-- ── refresh ───────────────────────────────────────────────────────────────

function M.refresh()
  refresh_mod.run(state)
end

-- ── help ──────────────────────────────────────────────────────────────────

function M.help()
  help_mod.open(state.cfg)
end

-- ── quit ──────────────────────────────────────────────────────────────────

function M.quit()
  local b = buf.bufnr()
  if b and vim.api.nvim_buf_is_valid(b) then
    vim.api.nvim_buf_delete(b, { force = true })
  end
end

return M
