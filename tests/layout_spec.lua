local api = vim.api
local utils = require('bqf.utils')
require('bqf').setup({preview = {delay_syntax = 0}})

for _, command in ipairs({'copen', 'topleft copen', 'topleft vertical copen',
    'botright vertical copen'}) do
    T.test(command .. ': native title and hidden float statusline with cmdheight=0', function()
        vim.o.cmdheight = 0
        vim.go.statusline = 'GLOBAL STATUSLINE'
        vim.go.winbar = 'GLOBAL WINBAR'
        local lines = {}
        for i = 1, 180 do lines[i] = 'line ' .. i end
        local buf = T.buffer(lines)
        api.nvim_set_current_buf(buf)
        vim.wo.winbar = 'source winbar'
        local qwin = T.list('qf', {{bufnr = buf, lnum = 90, text = command}}, nil, command)
        local ps = T.preview(qwin)
        vim.cmd('redraw')
        local opts = api.nvim_win_get_config(ps:floatWinid())
        T.assertMinimal(ps:floatWinid())
        T.eq(qwin, opts.win)
        assert(opts.title and #opts.title > 0, 'missing native title')
        T.assertNoStatusline(ps:floatWinid(), 'GLOBAL STATUSLINE')
        T.eq(0, vim.fn.getwininfo(ps:floatWinid())[1].winbar)
        require('bqf.preview.handler').toggleMode(qwin)
        T.preview(qwin)
        T.eq(1, T.eventCount('BqfPreview', 'WinResized'))
        T.eq(0, T.eventCount('BqfPreview', 'VimResized'))
        require('bqf').hidePreviewWindow()
        T.eq(0, T.eventCount('BqfPreview', 'WinResized'))
    end)
end

for _, feature in ipairs({'plain', 'wrap', 'folds and virtual lines'}) do
    T.test('magic-window retains viewport with ' .. feature, function()
        local lines = {}
        for i = 1, 400 do lines[i] = ('line %d '):format(i):rep(feature == 'wrap' and 25 or 1) end
        local buf = T.buffer(lines)
        api.nvim_set_current_buf(buf)
        local win = api.nvim_get_current_win()
        vim.wo.wrap = feature == 'wrap'
        vim.wo.foldenable = false
        if feature == 'folds and virtual lines' then
            vim.wo.foldmethod, vim.wo.foldenable = 'manual', true
            vim.cmd('150,160fold')
            local ns = api.nvim_create_namespace('bqf-layout-lines')
            api.nvim_buf_set_extmark(buf, ns, 180, 0,
                {virt_lines = {{{'virtual', 'Comment'}}}, virt_lines_above = true})
        end
        api.nvim_win_set_cursor(win, {180, 0})
        vim.cmd('normal! zz')
        vim.cmd('redraw')
        local row, view = vim.fn.winline(), vim.fn.winsaveview()
        local qwin = T.list('qf', {{bufnr = buf, lnum = 180, text = 'viewport'}})
        T.preview(qwin)
        T.eq(row, utils.winCall(win, vim.fn.winline))
        T.eq(feature == 'wrap', vim.wo[win].wrap)
        vim.cmd('cclose')
        T.eq(view.topline, utils.winCall(win, vim.fn.winsaveview).topline)
        T.eq({180, 0}, api.nvim_win_get_cursor(win))
    end)
end

for _, mode in ipairs({'screen', 'topline'}) do
    T.test('preview respects native splitkeep=' .. mode, function()
        vim.o.splitkeep = mode
        local buf = T.buffer({'one', 'two', 'three'})
        api.nvim_set_current_buf(buf)
        local qwin = T.list('qf', {{bufnr = buf, lnum = 2, text = mode}})
        T.preview(qwin)
        vim.cmd('cclose')
        T.eq(mode, vim.o.splitkeep)
    end)
end
