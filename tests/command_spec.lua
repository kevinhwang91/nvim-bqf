local api = vim.api
require('bqf').setup({preview = {delay_syntax = 0}})

for _, jump in ipairs({'split', 'vsplit', 'drop', 'tab drop', 'tabedit', 'vertical keepalt split'}) do
    T.test(jump .. ': filenames remain literal command arguments', function()
        local lines = {'first', 'second', 'third'}
        local target = T.buffer(lines)
        local file = T.file(lines, [[ 中文 space ' % # | target.lua]])
        api.nvim_buf_set_name(target, file)
        vim.bo[target].modified = false
        api.nvim_set_current_buf(T.buffer({'source'}))
        vim.bo.modified = false
        local qwin = T.list('qf', {{bufnr = target, lnum = 2, col = 3, text = 'literal path'}})
        T.preview(qwin)
        local tabs = #api.nvim_list_tabpages()
        require('bqf.qfwin.handler').open(false, jump)
        T.eq(target, api.nvim_get_current_buf())
        T.eq({2, 2}, api.nvim_win_get_cursor(0))
        if jump == 'tab drop' or jump == 'tabedit' then
            T.eq(tabs + 1, #api.nvim_list_tabpages())
        end
        T.eq('', vim.v.errmsg)
    end)
end

for _, jump in ipairs({'drop', 'tab drop'}) do
    T.test(jump .. ': reuses a window already displaying the target', function()
        local target = T.buffer({'first', 'second'})
        api.nvim_buf_set_name(target, T.file({'first', 'second'}, ' drop.lua'))
        vim.bo[target].modified = false
        api.nvim_set_current_buf(target)
        local targetWin = api.nvim_get_current_win()
        if jump == 'tab drop' then
            require('bqf.compat').openTab(T.buffer({'source'}))
        else
            api.nvim_open_win(T.buffer({'source'}), true, {split = 'right'})
        end
        vim.bo.modified = false
        local qwin = T.list('qf', {{bufnr = target, lnum = 2, text = 'existing window'}})
        T.preview(qwin)
        local tabs = #api.nvim_list_tabpages()
        require('bqf.qfwin.handler').open(false, jump)
        T.eq(targetWin, api.nvim_get_current_win())
        T.eq(tabs, #api.nvim_list_tabpages())
        T.eq({2, 0}, api.nvim_win_get_cursor(0))
    end)
end
