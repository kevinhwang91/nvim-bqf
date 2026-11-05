local api = vim.api
local LSize = require('bqf.magicwin.lsize')

local function window(lines)
    local buf = T.buffer(lines)
    vim.cmd('vsplit')
    api.nvim_win_set_config(0, {width = 20})
    vim.cmd('split')
    api.nvim_win_set_config(0, {height = 5})
    api.nvim_set_current_buf(buf)
    vim.wo.wrap, vim.wo.linebreak = true, false
    vim.wo.number, vim.wo.relativenumber = false, false
    vim.wo.foldenable, vim.wo.foldcolumn = false, '0'
    vim.wo.signcolumn, vim.wo.winbar = 'no', ''
    vim.wo.list = false
    vim.bo.tabstop = 8
    vim.cmd('redraw')
    return api.nvim_get_current_win(), buf
end

T.test('screen-line height caps text while retaining uncapped measurements', function()
    local win = window({string.rep('x', 65), string.rep('x', 205), ''})
    local size = LSize:new(win)
    T.eq(4, size:size(1))
    T.eq(5, size:size(2))
    T.eq(11, size:nofillSize(2, false))
    T.eq(1, size:size(3))
    api.nvim_win_set_config(win, {height = 3})
    T.eq(3, size:size(1))
    T.eq(3, size:size(2))
    T.eq(11, size:nofillSize(2, false))
end)

T.test('virtual filler is counted separately and is not capped with text', function()
    local win, buf = window({'first', string.rep('x', 205)})
    local ns = api.nvim_create_namespace('bqf-test-lines')
    local lines = {}
    for i = 1, 7 do lines[i] = {{'virtual ' .. i, 'Comment'}} end
    api.nvim_buf_set_extmark(buf, ns, 1, 0, {virt_lines = lines, virt_lines_above = true})
    local size = LSize:new(win)
    T.eq(7, size:fillSize(2))
    T.eq(5, size:nofillSize(2))
    T.eq(12, size:size(2))
    T.eq(8, size:posSize(2, 1))
end)

T.test('closed folds have one screen row and use the requested window', function()
    local win = window({'one', 'two', 'three', 'four', 'five'})
    vim.wo.foldmethod, vim.wo.foldenable = 'manual', true
    vim.cmd('2,4fold')
    local size = LSize:new(win)
    vim.cmd('wincmd p')
    T.eq(1, size:size(2))
    T.eq(1, size:size(3))
    T.eq(2, size:foldclosed(3))
    T.eq(4, size:foldclosedEnd(3))
end)

T.test('byte columns with tabs and Unicode match the displayed cursor row', function()
    local line = string.rep('x', 18) .. '\t你好' .. string.rep('x', 25)
    local win = window({line})
    local size = LSize:new(win)
    for _, col in ipairs({1, 18, 19, 20, 23, 26, #line}) do
        api.nvim_win_set_cursor(win, {1, col - 1})
        vim.cmd('normal! zt')
        vim.cmd('redraw')
        T.eq(vim.fn.winline(), size:posSize(1, col))
    end
end)

T.test('nowrap always occupies one text row', function()
    local win = window({string.rep('x', 205)})
    vim.wo.wrap = false
    local size = LSize:new(win)
    T.eq(1, size:size(1))
    T.eq(1, size:posSize(1, 100))
end)

T.test('diff filler matches the visible added lines', function()
    local win = window({'one', 'two', 'three'})
    vim.cmd('diffthis')
    vim.cmd('vsplit')
    api.nvim_set_current_buf(T.buffer({'one', 'extra', 'more', 'two', 'three'}))
    vim.cmd('diffthis')
    vim.cmd('diffupdate')
    api.nvim_set_current_win(win)
    vim.cmd('redraw')
    T.eq(2, vim.fn.diff_filler(2))
    local size = LSize:new(win)
    T.eq(2, size:fillSize(2))
    T.eq(1, size:nofillSize(2))
    T.eq(3, size:size(2))
end)

T.test('view adjustment returns both row and filler from a different current window', function()
    local win = window({'one', 'two', 'three', 'four', 'five'})
    vim.cmd('wincmd p')
    local current = api.nvim_get_current_win()
    local top, fill = require('bqf.magicwin.core').tuneTop(win, 3, 1)
    T.eq(2, top)
    T.eq(0, fill)
    T.eq(current, api.nvim_get_current_win())
end)
