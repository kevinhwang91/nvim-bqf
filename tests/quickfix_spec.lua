local api = vim.api
require('bqf').setup({preview = {delay_syntax = 0}})

for _, kind in ipairs({'qf', 'loc'}) do
    T.test(kind .. ': opening an empty list reports an error without using unsupported options', function()
        api.nvim_set_current_buf(T.buffer({'source'}))
        T.list(kind, {})
        require('bqf.qfwin.handler').open(false)
        T.eq('E42: No Errors', vim.v.errmsg)
        vim.v.errmsg = ''
    end)

    T.test(kind .. ': preview, mappings and enable/disable lifecycle', function()
        local lines = {}
        for i = 1, 160 do lines[i] = 'line ' .. i end
        local buf = T.buffer(lines)
        api.nvim_set_current_buf(buf)
        local qwin = T.list(kind, {{bufnr = buf, lnum = 80, col = 3, text = 'target'}})
        local ps = T.preview(qwin)
        T.eq(lines, api.nvim_buf_get_lines(ps:floatBufnr(), 0, -1, false))
        T.eq(80, api.nvim_win_get_cursor(ps:floatWinid())[1])
        assert(vim.fn.maparg('<Tab>', 'n') ~= '', 'missing sign mapping')
        require('bqf.preview.handler').scroll(1, qwin)
        require('bqf.preview.handler').scroll(0, qwin)
        T.eq({80, 2}, api.nvim_win_get_cursor(ps:floatWinid()))
        assert(require('bqf').hidePreviewWindow())
        assert(not ps:validate())
        assert(require('bqf').showPreviewWindow())
        T.preview(qwin)
        assert(require('bqf').disable())
        T.eq('', vim.fn.maparg('<Tab>', 'n'))
        assert(not vim.w.bqf_enabled)
        assert(require('bqf').enable())
        T.preview(qwin)
    end)

    T.test(kind .. ': signed filtering preserves context and list history', function()
        local buf = T.buffer({'one', 'two', 'three'})
        api.nvim_set_current_buf(buf)
        local items = {}
        for i = 1, 3 do items[i] = {bufnr = buf, lnum = i, text = tostring(i)} end
        local context = {bqf = {pattern_hl = 'one'}, regression = true}
        local qwin = T.list(kind, items, context)
        T.preview(qwin)
        local qs = require('bqf.qfwin.session'):get(qwin)
        local list = qs:list()
        local oldId = list.id
        list:sign():toggle({1, 3})
        require('bqf.filter.base').run()
        local info = kind == 'loc' and vim.fn.getloclist(0, {all = 0})
            or vim.fn.getqflist({all = 0})
        T.eq(2, info.size)
        T.eq({1, 3}, {info.items[1].lnum, info.items[2].lnum})
        T.eq(context, info.context)
        assert(info.id ~= oldId, 'filter overwrote list history')
    end)
end

T.test('preview reads an unloaded file without loading the source buffer', function()
    local file = T.file({'first', 'second', 'third'}, '.txt')
    local buf = vim.fn.bufadd(file)
    T.eq(false, api.nvim_buf_is_loaded(buf))
    local qwin = T.list('qf', {{bufnr = buf, lnum = 2, col = 1, text = 'unloaded'}})
    local ps = T.preview(qwin)
    T.eq({'first', 'second', 'third'}, api.nvim_buf_get_lines(ps:floatBufnr(), 0, -1, false))
    T.eq(false, api.nvim_buf_is_loaded(buf))
end)

T.test('preview copies source extmark highlights', function()
    local buf = T.buffer({'local value = 1', 'return value'})
    api.nvim_set_current_buf(buf)
    local ns = api.nvim_create_namespace('bqf-regression-source')
    api.nvim_buf_set_extmark(buf, ns, 0, 6, {end_col = 11, hl_group = 'Search'})
    local qwin = T.list('qf', {{bufnr = buf, lnum = 1, col = 7, text = 'highlight'}})
    local ps = T.preview(qwin)
    vim.cmd('redraw')
    ps:mapBufHighlight()
    local marks = api.nvim_buf_get_extmarks(ps:floatBufnr(), ps.ns, 0, -1, {details = true})
    local found = false
    for _, mark in ipairs(marks) do
        if mark[2] == 0 and mark[3] == 6 and mark[4].hl_group == 'Search' then
            found = true
        end
    end
    assert(found, 'source highlight was not copied: ' .. vim.inspect(marks))
end)

for _, stay in ipairs({false, true}) do
    T.test('native tab action preserves unnamed target buffers (stay=' .. tostring(stay) .. ')', function()
        local target = T.buffer({'one', 'two', 'three'})
        api.nvim_set_current_buf(T.buffer({'source'}))
        local original = api.nvim_get_current_tabpage()
        T.list('qf', {{bufnr = target, lnum = 2, col = 1, text = 'unnamed'}})
        require('bqf.qfwin.handler').tabedit(stay)
        local tabs = api.nvim_list_tabpages()
        T.eq(2, #tabs)
        T.eq(target, api.nvim_win_get_buf(api.nvim_tabpage_list_wins(tabs[2])[1]))
        T.eq(stay and original or tabs[2], api.nvim_get_current_tabpage())
    end)

    T.test('tab action creates a new tab despite switchbuf window reuse (stay=' .. tostring(stay) .. ')', function()
        local switchbuf = vim.o.switchbuf
        local ok, err = xpcall(function()
            vim.o.switchbuf = 'useopen,usetab'
            local target = T.buffer({'modified target'})
            api.nvim_set_current_buf(target)
            local targetWin = api.nvim_get_current_win()
            api.nvim_open_win(T.buffer({'source'}), true, {split = 'right'})
            local original = api.nvim_get_current_tabpage()
            local qwin = T.list('qf', {{bufnr = target, lnum = 1, text = 'visible target'}})
            require('bqf.qfwin.handler').tabedit(stay)
            local tabs = api.nvim_list_tabpages()
            T.eq(2, #tabs)
            T.eq(target, api.nvim_win_get_buf(api.nvim_tabpage_list_wins(tabs[2])[1]))
            T.eq(target, api.nvim_win_get_buf(targetWin))
            T.eq(stay and qwin or api.nvim_tabpage_list_wins(tabs[2])[1], api.nvim_get_current_win())
            T.eq(stay and original or tabs[2], api.nvim_get_current_tabpage())
            T.eq('useopen,usetab', vim.o.switchbuf)
            T.eq(false, pcall(require('bqf.compat').openTab, -123))
            T.eq('useopen,usetab', vim.o.switchbuf)
            vim.v.errmsg = ''
        end, debug.traceback)
        vim.o.switchbuf = switchbuf
        assert(ok, err)
    end)
end
