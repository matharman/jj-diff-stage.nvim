# jj-diff-stage.nvim

## **AI DISCLOSURE**
**This plugin was vibe coded with Claude. I intend to review it closely and rewrite piecewise, but HAVE NOT done so. This is for my personal use, so use at your own risk!**

## Overview

Inspired by [vim-fugitive](https://github.com/tpope/vim-fugitive)'s `:Git` view.

An interactive diff editor for [Jujutsu](https://github.com/jj-vcs/jj) that maps an additive, selection-based UX onto jj's subtractive diffedit model.

Instead of deleting unwanted changes from the right-side directory, you select the changes you want to keep. Unselected hunks in files with at least one selection are reverted to the base; files with no selections are fully reverted to the left-dir state.

Expanded hunks also have treesitter highlights! This is matched best-effort by file extension (probably? again, see AI Disclosure).

## Non-Goals

Being anything besides a diff editor. Use the excellent [jj.nvim](https://github.com/NicolasGB/jj.nvim) for your other integration needs.

## Setup

Configure jj to use this plugin as its diff editor:

```toml
# ~/.config/jj/config.toml
[merge-tools.nvim-stage]
program = "nvim"
edit-args = ["-c", "JJDiffStage $left $right"]

[ui]
diff-editor = "nvim-stage"
```

### Installation

Add to your lazy.nvim specs:

```lua
{ "mharman/jj-diff-stage.nvim" }
```

## Usage

Best used with:
```
jj diffedit
jj commit -i
jj squash -i
jj split -i
```

And so on. The buffer shows two sections:

- **Changes**: files with unselected hunks
- **Selected**: files with at least one selection, showing the final diff after applying your selections

### Keybindings (defaults)

| Key      | Action                                  |
|----------|------------------------------------------|
| `=`      | Toggle expand/collapse file or section  |
| `zR`     | Expand all diffs in current section     |
| `zM`     | Collapse all diffs in current section   |
| `zA`     | Toggle all diffs in current section     |
| `s`      | Select hunk/file (normal); lines (visual) |
| `u`      | Unselect hunk/file (normal); lines (visual) |
| `]h`     | Jump to next hunk                       |
| `[h`     | Jump to previous hunk                   |
| `<CR>`   | Open file from right dir at cursor      |
| `R`      | Refresh diff (re-diff all files)        |
| `q`      | Close buffer without writing            |
| `g?`     | Show keybinding help                    |
| `ZZ` / `:w` | Apply selections and exit            |

### Selection

- **Files with zero selections**: right-dir file is reverted to the left-dir state.
- **Files with at least one selection**: only selected lines are kept; unselected hunks revert to the base.
- **Fully selected files**: move from Changes to Selected section.

Selection works at multiple granularities:

- On a hunk header or hunk body: select/unselect the entire hunk
- On a file entry: select/unselect all hunks in that file
- In visual mode: select/unselect individual lines

### File Opening

`<CR>` opens the file from the right directory. Configurable to open in a split, tab, or buffer.

### Auto-Refresh

Files are automatically re-diffed when you save them in the right-dir (via `BufWritePost` autocmd). Selections are preserved by hunk position in the left file; if a hunk merges or splits during editing, its selections are dropped.

## Configuration

```lua
require("jj-diff-stage").setup({
  -- Where <CR> opens files: "buffer" (default), "vsplit", "hsplit", "tab"
  open = "buffer",

  -- Context lines shown around hunks
  context_lines = 3,

  -- Diff algorithm: "patience" (default), "histogram", "myers", "minimal"
  diff_algorithm = "patience",

  -- Enable treesitter syntax highlighting (default: true)
  treesitter = true,

  -- Priority for treesitter highlights (default: 100)
  ts_priority = 100,

  -- Keybindings: { mode, lhs, description, fn, opts? }
  -- Customize or remove any binding here
  keys = { ... },
})
```

### Highlight Groups

All groups are defined with `default = true` and can be overridden in your colorscheme:

| Group              | Default | Purpose                |
|--------------------|---------|------------------------|
| `JJStageHeader`    | Title   | Buffer header line     |
| `JJStageSection`   | Statement | Section headers (Changes/Selected) |
| `JJStageFile`      | Directory | File entry lines       |
| `JJStageHunkHead`  | Comment | `@@` hunk headers      |
| `JJStageAdd`       | DiffAdd | Added lines            |
| `JJStageDel`       | DiffDelete | Removed lines       |
| `JJStageSelMark`   | SpecialChar | `>>` selection marker |

## How It Works

1. jj invokes the configured `edit-args` command with two directory paths: left (base state) and right (working copy).
2. The plugin computes a unified diff of all files between the directories.
3. You select hunks/files interactively in the buffer.
4. On `:w` or `ZZ`, selections are applied: for each file with selections, the plugin reconstructs it as base + selected hunks, then writes to the right directory.
5. nvim exits, jj proceeds with the modified working copy.

### Selection Reconciliation

When a file in the right directory is edited (and auto-refreshed), selections are matched by hunk position in the left file. This key (`old_start,old_count`) is stable across re-diffs since the left file never changes. If a hunk merges or splits, its selections are dropped.

## Edge Cases

- **Binary files**: shown as non-expandable, selectable as a unit only.
- **New files** (`A`): all lines are additions; `s` on the file selects all.
- **Deleted files** (`D`): all lines are deletions; selecting all deletions leaves the file absent in right-dir.
- **Empty selections**: right-dir file reverted to left-dir state.
