local api = vim.api
require('bqf').setup({preview = {wrap = true, delay_syntax = 0}})

local function check(ps)
    local win = ps:floatWinid()
    local wo = vim.wo[win][0]
    T.eq(true, wo.number)
    T.eq(false, wo.relativenumber)
    T.eq(true, wo.cursorline)
    T.eq(true, wo.wrap)
    T.eq(false, wo.spell)
    T.eq(false, wo.list)
    T.eq(false, wo.foldenable)
    T.eq('0', wo.foldcolumn)
    T.eq('no', wo.signcolumn)
    T.eq('', wo.statuscolumn)
    T.assertMinimal(win)
    T.assertNoStatusline(win, 'GLOBAL STATUSLINE')
    T.eq(0, vim.fn.getwininfo(win)[1].winbar)
    vim.cmd('redraw')
    local lnum = api.nvim_win_get_cursor(win)[1]
    local pos = vim.fn.screenpos(win, lnum, 1)
    -- The last line-number digit is followed by one padding cell before text.
    T.eq(string.byte(tostring(lnum), -1), vim.fn.screenchar(pos.row, pos.col - 2))
    local scrollbar = require('bqf.preview.scrollbar')
    assert(scrollbar:validate(), 'missing scrollbar')
    T.eq(false, vim.wo[scrollbar.winid].number)
end

for _, kind in ipairs({'qf', 'loc'}) do
    T.test(kind .. ': preview window options survive buffer and layout updates', function()
        local lines, otherLines = {}, {}
        for i = 1, 180 do
            lines[i], otherLines[i] = 'first line ' .. i, 'second line ' .. i
        end
        local first, second = T.buffer(lines), T.buffer(otherLines)
        api.nvim_set_current_buf(first)
        local source = api.nvim_get_current_win()
        vim.wo.number, vim.wo.relativenumber, vim.wo.cursorline = false, true, false
        local qwin = T.list(kind, {
            {bufnr = first,  lnum = 80,  text = 'first'},
            {bufnr = first,  lnum = 90,  text = 'same buffer'},
            {bufnr = second, lnum = 120, text = 'other buffer'},
        })
        local handler = require('bqf.preview.handler')
        local ps = T.preview(qwin)
        check(ps)
        api.nvim_win_set_cursor(qwin, {2, 0})
        handler.open(qwin, 2)
        check(ps)
        api.nvim_win_set_cursor(qwin, {3, 0})
        handler.open(qwin, 3, true)
        check(ps)
        handler.toggleMode(qwin)
        check(ps)
        handler.redrawWin(qwin)
        check(T.preview(qwin))
        handler.hideWindow(qwin)
        handler.showWindow(qwin)
        check(T.preview(qwin))
        T.eq(false, vim.wo[source].number)
        T.eq(true, vim.wo[source].relativenumber)
        T.eq(false, vim.wo[source].cursorline)
    end)
end
