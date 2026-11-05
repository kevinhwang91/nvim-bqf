---@meta

-- LuaLS 3.14 checks at most 100 union members. Neovim's event enum is larger,
-- so valid window/User events at its end are rejected. These additional signatures
-- cover that subset while retaining Neovim's bundled signatures and option types.

---@alias BqfAutocmdEvent 'BufHidden'|'BufWipeout'|'CursorMoved'|'FileReadPre'|'FileReadPost'|'User'|'WinClosed'|'WinEnter'|'WinLeave'|'WinResized'|'VimResized'

---@param event BqfAutocmdEvent|BqfAutocmdEvent[]
---@param opts vim.api.keyset.create_autocmd
---@return integer
function vim.api.nvim_create_autocmd(event, opts) end

---@param event BqfAutocmdEvent|BqfAutocmdEvent[]
---@param opts vim.api.keyset.exec_autocmds
function vim.api.nvim_exec_autocmds(event, opts) end

-- Return-shape declarations also support older Neovim metadata.
---@class BqfQfItemFields
---@field bufnr number
---@field module string
---@field lnum number
---@field end_lnum number
---@field col number
---@field end_col number
---@field vcol number
---@field nr number
---@field pattern string
---@field text string
---@field type string
---@field valid number

---@class vim.fn.getqflist.ret.item : BqfQfItemFields

---@class BqfQfDictFields
---@field changedtick? number
---@field context? any
---@field id? number
---@field idx? number
---@field items? BqfQfItem[]
---@field nr? number
---@field size? number
---@field title? string
---@field winid? number
---@field filewinid? number
---@field quickfixtextfunc? string|function

---@class vim.fn.getqflist.ret : BqfQfDictFields
