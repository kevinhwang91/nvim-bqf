local api = vim.api
local bqf = require('bqf')
bqf.setup({preview = {delay_syntax = 0}})

T.test('re-enabling a list replaces its event handlers', function()
    local buf = T.buffer({'one', 'two', 'three'})
    api.nvim_set_current_buf(buf)
    local qwin = T.list('qf', {{bufnr = buf, lnum = 2, text = 'events'}})
    local qbuf = api.nvim_win_get_buf(qwin)
    for _ = 1, 3 do
        bqf.enable()
        T.preview(qwin)
        T.eq(4, #T.bufferEvents('Bqf', qbuf))
        T.eq(5, #T.bufferEvents('BqfPreview', qbuf))
        T.eq(1, #T.bufferEvents('BqfMagicWin', qbuf))
    end
end)

T.test('disabling quickfix preserves another location list event handlers', function()
    local buf = T.buffer({'one', 'two', 'three'})
    api.nvim_set_current_buf(buf)
    local items = {{bufnr = buf, lnum = 2, text = 'events'}}
    local qwin, source = T.list('qf', items)
    T.preview(qwin)
    api.nvim_set_current_win(source)
    local lwin = T.list('loc', items)
    T.preview(lwin)
    local lbuf = api.nvim_win_get_buf(lwin)
    api.nvim_set_current_win(qwin)
    assert(bqf.disable())
    T.eq(4, #T.bufferEvents('Bqf', lbuf))
    T.eq(5, #T.bufferEvents('BqfPreview', lbuf))
    T.eq(1, #T.bufferEvents('BqfMagicWin', lbuf))
    api.nvim_set_current_win(lwin)
    T.preview(lwin)
    assert(vim.w.bqf_enabled)
end)

T.test('closing quickfix from another window closes its preview', function()
    local buf = T.buffer({'one', 'two', 'three'})
    api.nvim_set_current_buf(buf)
    local qwin, source = T.list('qf', {{bufnr = buf, lnum = 2, text = 'close'}})
    local ps = T.preview(qwin)
    api.nvim_set_current_win(source)
    require('bqf.preview.handler').open(qwin, 1, true)
    assert(ps:validate())
    api.nvim_win_close(qwin, true)
    T.eq(false, ps:validate())
    T.eq(source, api.nvim_get_current_win())
end)

T.test('disabling before delayed initialization prevents preview and mouse remapping', function()
    vim.o.mouse = 'n'
    local buf = T.buffer({'one', 'two', 'three'})
    api.nvim_set_current_buf(buf)
    local qwin = T.list('qf', {{bufnr = buf, lnum = 2, text = 'disable'}})
    assert(bqf.disable())
    vim.wait(100, function() return false end)
    T.eq(false, require('bqf.preview.session'):get(qwin):validate())
    T.eq('', vim.fn.maparg('<LeftMouse>', 'n'))
    T.eq(0, #T.bufferEvents('Bqf', api.nvim_win_get_buf(qwin)))
    vim.o.mouse = ''
end)

for _, action in ipairs({'disable', 'close', 'replace'}) do
    T.test('delayed count labels ignore a preview after ' .. action, function()
        local buf = T.buffer({'one', 'two'})
        api.nvim_set_current_buf(buf)
        local items = {}
        for i = 1, 1001 do
            items[i] = {bufnr = buf, lnum = 1}
        end
        local qwin = T.list('qf', items)
        local handler = require('bqf.preview.handler')
        local callbacks, defer = {}, vim.defer_fn
        rawset(vim, 'defer_fn', function(callback) callbacks[#callbacks + 1] = callback end)
        local opened, openError = pcall(handler.open, qwin, 1, true)
        rawset(vim, 'defer_fn', defer)
        assert(opened, openError)
        T.eq(1, #callbacks)
        local ps = require('bqf.preview.session'):get(qwin)
        if action == 'disable' then
            bqf.disable()
        elseif action == 'close' then
            handler.close(qwin)
        else
            vim.fn.setqflist({}, 'r', {items = {{bufnr = buf, lnum = 2}}})
        end
        local ok, err = pcall(callbacks[1])
        assert(ok, err)
        if ps:validate() then
            T.eq({}, api.nvim_buf_get_extmarks(ps:floatBufnr(), ps.ns, 0, -1, {}))
        end
    end)
end

T.test('leaving quickfix restores scrolloff and a cursor originally at the bottom', function()
    local lines = {}
    for i = 1, 400 do lines[i] = 'line ' .. i end
    local buf = T.buffer(lines)
    api.nvim_set_current_buf(buf)
    local source = api.nvim_get_current_win()
    vim.wo.scrolloff = 3
    api.nvim_win_set_cursor(source, {220, 0})
    vim.cmd('normal! zb')
    local qwin = T.list('qf', {{bufnr = buf, lnum = 220, text = 'restore'}})
    T.preview(qwin)
    api.nvim_set_current_win(source)
    T.wait(function()
        return vim.wo[source].scrolloff == 3 and api.nvim_win_get_cursor(source)[1] == 220
    end)
    T.eq(0, T.eventCount('BqfMagicWin', 'WinLeave'))
    vim.wo.scrolloff = 0
end)

T.test('jumping to a new quickfix buffer keeps scrolloff local to each buffer', function()
    local original = vim.go.scrolloff
    vim.go.scrolloff = 7
    local first = T.buffer({'first'})
    local second = T.buffer({'second'})
    api.nvim_set_current_buf(second)
    vim.wo[0][0].scrolloff = 5
    api.nvim_set_current_buf(first)
    vim.wo[0][0].scrolloff = -1

    local qwin, source = T.list('qf', {{bufnr = first, lnum = 1}, {bufnr = second, lnum = 1}})
    T.preview(qwin)
    require('bqf.qfwin.handler').open(false, nil, qwin, 2)
    T.eq(source, api.nvim_get_current_win())
    T.eq(second, api.nvim_get_current_buf())
    local done = false
    vim.schedule(function() done = true end)
    T.wait(function() return done end)
    local secondOffset = vim.wo[0][0].scrolloff
    api.nvim_set_current_buf(first)
    local firstOffset = vim.wo[0][0].scrolloff
    vim.go.scrolloff = original
    T.eq({-1, 5}, {firstOffset, secondOffset})
end)
