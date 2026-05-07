---@alias LineKind " "|"+"|"-"

---@alias InfoKind
---| "header"
---| "blank"
---| "section"
---| "file"
---| "sel_file"
---| "hunk_header"
---| "hunk_line"
---| "sel_hunk_header"
---| "sel_line"

---@alias Section "changes"|"selected"

---@alias FileStatus "A"|"M"|"D"

---@class HunkLine
---@field kind LineKind
---@field text string

---@class Hunk
---@field old_start integer
---@field old_count integer
---@field new_start integer
---@field new_count integer
---@field lines HunkLine[]

---@class FileEntry
---@field path string
---@field status FileStatus
---@field binary boolean
---@field hunks Hunk[]

---@class LineInfo
---@field kind InfoKind
---@field section Section?
---@field file_idx integer?
---@field hunk_idx integer?
---@field line_idx integer?
---@field sel_hunk_idx integer?
---@field line_kind LineKind?

---@class KeyBinding
---@field [1] string mode
---@field [2] string map
---@field [3] string? description
---@field [4] function callback

---@class Config
---@field open string
---@field help_key string
---@field diff_algorithm string
---@field context_lines integer
---@field treesitter boolean
---@field ts_priority integer
---@field keys KeyBinding[]
