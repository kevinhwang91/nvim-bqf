local api = vim.api
local ts = require('bqf.preview.treesitter')
require('bqf').setup({preview = {delay_syntax = 0}})

local function captures(buf, row, col)
    local parser = assert(vim.treesitter.highlighter.active[buf]).tree
    parser:parse()
    return T.captures(buf, row, col)
end

T.test('bundled Tree-sitter works without nvim-treesitter and preserves source parser', function()
    local source = T.buffer({'local value = 1', 'return value'}, 'lua')
    api.nvim_set_current_buf(source)
    vim.treesitter.start(source, 'lua')
    local parser = assert(vim.treesitter.get_parser(source))
    local sourceHighlighter = vim.treesitter.highlighter.active[source]
    local sourceTree = parser:parse()[1]
    local qwin, sourceWin = T.list('qf', {{bufnr = source, lnum = 1, col = 1, text = 'lua'}})
    local ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    assert(#captures(ps:floatBufnr(), 0, 0) > 0, 'preview has no Tree-sitter captures')
    T.eq(source, parser:source())
    T.eq(sourceTree, vim.treesitter.highlighter.active[ps:floatBufnr()].tree:parse()[1])
    T.eq(sourceHighlighter, vim.treesitter.highlighter.active[source])
    assert(parser == vim.treesitter.get_parser(source), 'source parser was replaced')
    local previewWin = ps:floatWinid()
    api.nvim_set_current_win(sourceWin)
    T.eq(false, api.nvim_win_is_valid(previewWin))
    T.eq(0, #T.captures(ps:floatBufnr(), 0, 0))
    assert(#captures(source, 0, 0) > 0, 'closing preview stopped source highlighting')
    api.nvim_set_current_win(qwin)
    ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    assert(#captures(ps:floatBufnr(), 0, 0) > 0, 'reopened preview lost highlights')
end)

T.test('switching preview languages recreates only the preview parser', function()
    local lua = T.buffer({'local value = 1'}, 'lua')
    local c = T.buffer({'int value = 1;'}, 'c')
    api.nvim_set_current_buf(lua)
    local qwin = T.list('qf', {{bufnr = lua, lnum = 1, text = 'lua'},
        {bufnr = c,   lnum = 1, text = 'c'}})
    local ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    T.eq('lua', vim.treesitter.highlighter.active[ps:floatBufnr()].tree:lang())
    api.nvim_win_set_cursor(qwin, {2, 0})
    require('bqf.preview.handler').open(qwin, 2, true)
    T.wait(function() return ps.syntax end)
    T.eq('c', vim.treesitter.highlighter.active[ps:floatBufnr()].tree:lang())
    assert(#captures(ps:floatBufnr(), 0, 0) > 0)
    T.eq({'local value = 1'}, api.nvim_buf_get_lines(lua, 0, -1, false))
end)

T.test('unloaded sources get native highlighting without becoming loaded', function()
    local file = T.file({'local value = 1', 'return value'}, ' with space.lua')
    local source = vim.fn.bufadd(file)
    local qwin = T.list('qf', {{bufnr = source, lnum = 1, text = 'unloaded lua'}})
    local ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    assert(#captures(ps:floatBufnr(), 0, 0) > 0)
    T.eq(false, api.nvim_buf_is_loaded(source))
end)

T.test('missing parsers fall back without creating a preview highlighter', function()
    local buf = T.buffer({'sample text'}, 'bqf_missing_parser')
    T.eq(false, ts.attach(buf, buf, 'bqf_missing_parser'))
    T.eq(0, #T.captures(buf, 0, 0))
    local qwin = T.list('qf', {{bufnr = buf, lnum = 1, text = 'plain'}})
    local ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    T.eq('bqf_missing_parser', vim.bo[ps:floatBufnr()].syntax)
end)

T.test('loaded files with empty filetype remain plain text despite a recognizable filename', function()
    local source = T.buffer({'local value = 1'})
    api.nvim_buf_set_name(source, T.file({'local value = 1'}, '.lua'))
    api.nvim_set_current_buf(source)
    vim.bo[source].filetype = ''
    local qwin = T.list('qf', {{bufnr = source, lnum = 1, text = 'plain lua'}})
    local ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    T.eq('', vim.bo[source].filetype)
    T.eq('', vim.bo[ps:floatBufnr()].syntax)
    T.eq(0, #T.captures(ps:floatBufnr(), 0, 0))
    for _, buf in ipairs({source, ps:floatBufnr()}) do
        local ok, parser = pcall(vim.treesitter.get_parser, buf)
        assert(not (ok and parser), 'plain-text buffer unexpectedly acquired a parser')
    end
end)

T.test('an existing parser remains reusable when its source filetype is empty', function()
    local source = T.buffer({'local value = 1'}, 'lua')
    vim.treesitter.start(source, 'lua')
    local tree = vim.treesitter.get_parser(source):parse()[1]
    vim.bo[source].filetype = ''
    local qwin = T.list('qf', {{bufnr = source, lnum = 1, text = 'existing parser'}})
    local ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    T.eq('', vim.bo[source].filetype)
    T.eq(tree, vim.treesitter.highlighter.active[ps:floatBufnr()].tree:parse()[1])
    assert(#captures(ps:floatBufnr(), 0, 0) > 0)
end)

T.test('repeated previews reuse the source tree without accumulating callbacks or highlighters', function()
    local source = T.buffer({'local value = 1'}, 'lua')
    vim.treesitter.start(source, 'lua')
    local parser = assert(vim.treesitter.get_parser(source))
    local tree = parser:parse()[1]
    local original = parser.register_cbs
    local registrations = 0
    rawset(parser, 'register_cbs', function(self, callbacks, recursive)
        if callbacks and next(callbacks) then
            registrations = registrations + 1
        end
        return original(self, callbacks, recursive)
    end)
    local weak = setmetatable({}, {__mode = 'v'})
    local ok, err = xpcall(function()
        local qwin = T.list('qf', {{bufnr = source, lnum = 1, text = 'reused'}})
        local ps = T.preview(qwin)
        T.wait(function() return ps.syntax end)
        local initial = registrations
        for i = 1, 12 do
            local highlighter = vim.treesitter.highlighter.active[ps:floatBufnr()]
            T.eq(parser, highlighter.tree)
            T.eq(tree, highlighter.tree:parse()[1])
            weak[i] = highlighter
            require('bqf').hidePreviewWindow()
            require('bqf').showPreviewWindow()
            ps = T.preview(qwin)
            T.wait(function() return ps.syntax end)
            assert(#captures(ps:floatBufnr(), 0, 0) > 0)
        end
        T.eq(initial, registrations)
        require('bqf').hidePreviewWindow()
    end, debug.traceback)
    rawset(parser, 'register_cbs', nil)
    assert(ok, err)
    collectgarbage('collect')
    collectgarbage('collect')
    T.eq(nil, next(weak))
end)

T.test('shared injected parsers update active previews and detach them independently', function()
    local lines = {'```lua', 'local value = 1', '```'}
    local source = T.buffer(lines, 'markdown')
    local first, second = T.buffer(lines), T.buffer(lines)
    vim.treesitter.start(source, 'markdown')
    local parser = assert(vim.treesitter.get_parser(source))
    parser:parse(true)
    assert(parser:children().lua, 'Lua injection was not parsed')
    local sourceHighlighter = vim.treesitter.highlighter.active[source]
    assert(ts.attach(source, first, 'markdown'))
    assert(ts.attach(source, second, 'markdown'))

    local updates = {}
    for _, buf in ipairs({source, first, second}) do
        updates[buf] = 0
        local highlighter = assert(vim.treesitter.highlighter.active[buf])
        -- Observe native event delivery in addition to querying captures.
        ---@diagnostic disable-next-line: invisible
        local changed = highlighter.on_changedtree
        rawset(highlighter, 'on_changedtree', function(self, ...)
            updates[buf] = updates[buf] + 1
            return changed(self, ...)
        end)
    end
    local function edit(text, lang)
        for _, buf in ipairs({first, second, source}) do
            if lang then
                api.nvim_buf_set_lines(buf, 0, 1, false, {'```' .. lang})
            end
            api.nvim_buf_set_lines(buf, 1, 2, false, {text})
        end
        parser:parse(true)
    end

    edit('-- changed')
    assert(updates[source] > 0, 'source parser did not notify its highlighter')
    T.eq(updates[source], updates[first])
    T.eq(updates[source], updates[second])
    for _, buf in ipairs({first, second}) do
        local found = false
        for _, capture in ipairs(T.captures(buf, 1, 0)) do
            found = found or capture.lang == 'lua' and capture.capture == 'comment'
        end
        assert(found, 'preview lost its injected Lua highlighting')
    end

    ts.stop(first)
    local stopped, active = updates[first], updates[second]
    edit('int value = 1;', 'c')
    assert(parser:children().c, 'replacement C injection was not parsed')
    T.eq(stopped, updates[first])
    assert(updates[second] > active, 'stopping one preview stopped the other')
    T.eq(updates[source], updates[second])
    T.eq(nil, vim.treesitter.highlighter.active[first])
    local found = false
    for _, capture in ipairs(T.captures(second, 1, 0)) do
        found = found or capture.lang == 'c'
    end
    assert(found, 'remaining preview lost its replacement injection highlighting')
    ts.stop(second)
    T.eq(sourceHighlighter, vim.treesitter.highlighter.active[source])
end)
