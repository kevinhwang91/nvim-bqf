local api = vim.api
local ts = require('bqf.preview.treesitter')
require('bqf').setup({preview = {delay_syntax = 0}})

local function unloaded(lines)
    local file = T.file(lines, '.lua')
    local source = T.buffer(lines)
    api.nvim_buf_set_name(source, file)
    vim.bo[source].modified = false
    api.nvim_buf_delete(source, {unload = true})
    return source, file
end

local function tree(target)
    return assert(vim.treesitter.highlighter.active[target]).tree:parse()[1]
end

local function reset(target, lines)
    ts.disableActive(target)
    vim.bo[target].modified = false
    vim.cmd.bunload({target, mods = {noautocmd = true}})
    api.nvim_buf_set_lines(target, 0, -1, false, lines)
    vim.bo[target].modified = false
end

T.test('the unloaded parser cache evicts the least recently used entry at 48 sources', function()
    local target = T.buffer({'local value = 1'})
    local sources = {}
    local parsers = setmetatable({}, {__mode = 'v'})
    for i = 1, 49 do
        reset(target, {'local value = 1'})
        sources[i] = unloaded({'local value = 1'})
        assert(ts.attach(sources[i], target, 'lua'))
        parsers[i] = vim.treesitter.highlighter.active[target].tree
        ts.stop(target)
        if i == 48 then
            assert(ts.tryAttach(sources[1], target, false))
            ts.stop(target)
        end
    end
    collectgarbage('collect')
    collectgarbage('collect')
    assert(parsers[1], 'recently accessed entry was evicted')
    T.eq(nil, parsers[2])
    for i = 3, 49 do assert(parsers[i], 'cache discarded a retained parser') end
    T.eq(false, ts.tryAttach(sources[2], target, false))
    assert(ts.tryAttach(sources[1], target, false))
    T.eq(parsers[1], vim.treesitter.highlighter.active[target].tree)
    T.eq(false, api.nvim_buf_is_loaded(sources[1]))
end)

T.test('closing preview shrinks the cache to 12 recent unloaded sources', function()
    local items, sources = {}, {}
    for i = 1, 20 do
        sources[i] = unloaded({'local value = ' .. i})
        items[i] = {bufnr = sources[i], lnum = 1, text = tostring(i)}
    end
    local parsers = setmetatable({}, {__mode = 'v'})
    local qwin = T.list('qf', items)
    local ps = T.preview(qwin)
    for i = 1, 20 do
        api.nvim_win_set_cursor(qwin, {i, 0})
        require('bqf.preview.handler').open(qwin, i, true)
        T.wait(function() return ps.syntax end)
        parsers[i] = vim.treesitter.highlighter.active[ps:floatBufnr()].tree
    end
    require('bqf').hidePreviewWindow()
    collectgarbage('collect')
    collectgarbage('collect')
    for i = 1, 8 do T.eq(nil, parsers[i]) end
    for i = 9, 20 do assert(parsers[i], 'recent cached parser was collected') end
    require('bqf').showPreviewWindow()
    ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    T.eq(parsers[20], vim.treesitter.highlighter.active[ps:floatBufnr()].tree)
    tree(ps:floatBufnr())
    assert(#T.captures(ps:floatBufnr(), 0, 0) > 0)
end)

T.test('returning to an unloaded file reuses its buffer parser across preview resets', function()
    local first = unloaded({'local value = 1'})
    local second = unloaded({'return 2'})
    local qwin = T.list('qf', {{bufnr = first, lnum = 1, text = 'first'},
        {bufnr = second, lnum = 1, text = 'second'}})
    local ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    local original = vim.treesitter.highlighter.active[ps:floatBufnr()].tree
    for _, row in ipairs({2, 1}) do
        api.nvim_win_set_cursor(qwin, {row, 0})
        require('bqf.preview.handler').open(qwin, row, true)
        T.wait(function() return ps.syntax end)
    end
    T.eq(original, vim.treesitter.highlighter.active[ps:floatBufnr()].tree)
    tree(ps:floatBufnr())
    T.eq(false, api.nvim_buf_is_loaded(first))
    T.eq(false, api.nvim_buf_is_loaded(second))
end)

T.test('unloaded cache hits reuse buffer parsers without rereading preview text', function()
    local lines = {'local value = 1'}
    local source = unloaded(lines)
    local target = T.buffer(lines)
    assert(ts.attach(source, target, 'lua'))
    local parser = vim.treesitter.highlighter.active[target].tree
    T.eq(target, parser:source())
    reset(target, lines)
    local getLines, getStringParser = api.nvim_buf_get_lines, vim.treesitter.get_string_parser
    rawset(api, 'nvim_buf_get_lines', function() error('cache hit reread preview text') end)
    rawset(vim.treesitter, 'get_string_parser', function() error('created a text parser') end)
    local ok, result = pcall(ts.tryAttach, source, target, false)
    rawset(api, 'nvim_buf_get_lines', getLines)
    rawset(vim.treesitter, 'get_string_parser', getStringParser)
    assert(ok, result)
    T.eq(true, result)
    T.eq(parser, vim.treesitter.highlighter.active[target].tree)
    tree(target)
    T.eq(false, api.nvim_buf_is_loaded(source))
end)

T.test('same-size disk edits invalidate cached trees before highlighting new contents', function()
    local source, file = unloaded({'local value = 1'})
    local qwin = T.list('qf', {{bufnr = source, lnum = 1, text = 'changed file'}})
    local ps = T.preview(qwin)
    T.wait(function() return ps.syntax end)
    local original = tree(ps:floatBufnr())
    for _, replacement in ipairs({'-- changed text', 'return 12345678', '-- changed back'}) do
        T.eq(#'local value = 1', #replacement)
        vim.fn.writefile({replacement}, file)
        require('bqf.preview.handler').open(qwin, 1, true)
        T.wait(function() return ps.syntax end)
        local changed = tree(ps:floatBufnr())
        assert(changed ~= original, 'disk edit reused a stale tree')
        T.eq(replacement:sub(1, 2) == '--' and 'comment' or 'return_statement',
            changed:root():named_child(0):type())
        T.eq({replacement}, api.nvim_buf_get_lines(ps:floatBufnr(), 0, -1, false))
        original = changed
    end
    T.eq(false, api.nvim_buf_is_loaded(source))
end)

T.test('loading or renaming a source discards its old unloaded-file cache entry', function()
    local target = T.buffer({'local value = 1'})
    local source = unloaded({'local value = 1'})
    assert(ts.attach(source, target, 'lua'))
    ts.stop(target)
    vim.fn.bufload(source)
    vim.bo[source].filetype = 'lua'
    assert(ts.tryAttach(source, target, true))
    T.eq(vim.treesitter.get_parser(source):parse()[1], tree(target))
    ts.stop(target)
    api.nvim_buf_delete(source, {unload = true})
    T.eq(false, ts.tryAttach(source, target, false))
    assert(ts.attach(source, target, 'lua'))
    ts.stop(target)
    api.nvim_buf_set_name(source, T.file({'local value = 1'}, ' renamed.lua'))
    T.eq(false, ts.tryAttach(source, target, false))
end)

T.test('legacy nvim-treesitter highlight policy still controls preview highlighting', function()
    local old = package.loaded['nvim-treesitter.configs']
    local source = T.buffer({'local value = 1'}, 'lua')
    vim.treesitter.start(source, 'lua')
    local original = vim.treesitter.highlighter.active[source]
    local calls = 0
    package.loaded['nvim-treesitter.configs'] = {
        is_enabled = function(module, lang, buf)
            T.eq('highlight', module)
            T.eq('lua', lang)
            T.eq(source, buf)
            calls = calls + 1
            return false
        end
    }
    local ok, err = xpcall(function()
        local qwin = T.list('qf', {{bufnr = source, lnum = 1, text = 'disabled language'}})
        local ps = T.preview(qwin)
        T.wait(function() return ps.syntax end)
        assert(calls > 0)
        T.eq(nil, vim.treesitter.highlighter.active[ps:floatBufnr()])
        T.eq('lua', vim.bo[ps:floatBufnr()].syntax)
        T.eq(original, vim.treesitter.highlighter.active[source])
    end, debug.traceback)
    package.loaded['nvim-treesitter.configs'] = old
    assert(ok, err)
end)

T.test('failed highlighter construction detaches callbacks and leaves the source parser intact', function()
    local source = T.buffer({'local value = 1'}, 'lua')
    local target = T.buffer({'local value = 1'})
    vim.treesitter.start(source, 'lua')
    local parser = assert(vim.treesitter.get_parser(source))
    parser:parse()
    local register = parser.register_cbs
    local original = vim.treesitter.highlighter.active[source]
    local constructor = vim.treesitter.highlighter.new
    local notifications = 0
    rawset(vim.treesitter.highlighter, 'new', function(view)
        view:register_cbs({on_changedtree = function() notifications = notifications + 1 end})
        error('injected construction failure')
    end)
    local ok, result = pcall(ts.tryAttach, source, target, true)
    rawset(vim.treesitter.highlighter, 'new', constructor)
    assert(ok, result)
    T.eq(false, result)
    T.eq(source, parser:source())
    T.eq(register, parser.register_cbs)
    T.eq(original, vim.treesitter.highlighter.active[source])
    T.eq(nil, vim.treesitter.highlighter.active[target])
    api.nvim_buf_set_lines(source, 0, -1, false, {'return 2'})
    parser:parse()
    T.eq(0, notifications)
end)

T.test('legacy filetype-to-language mappings remain usable with native parsers', function()
    local old = package.loaded['nvim-treesitter.parsers']
    package.loaded['nvim-treesitter.parsers'] = {
        ft_to_lang = function(filetype)
            return filetype == 'bqf_lua_alias' and 'lua' or filetype
        end
    }
    local ok, err = xpcall(function()
        local source = T.buffer({'local value = 1'}, 'bqf_lua_alias')
        local qwin = T.list('qf', {{bufnr = source, lnum = 1, text = 'legacy alias'}})
        local ps = T.preview(qwin)
        T.wait(function() return ps.syntax end)
        T.eq('lua', vim.treesitter.highlighter.active[ps:floatBufnr()].tree:lang())
        tree(ps:floatBufnr())
        assert(#T.captures(ps:floatBufnr(), 0, 0) > 0)
        T.eq(source, vim.treesitter.get_parser(source, 'lua'):source())
    end, debug.traceback)
    package.loaded['nvim-treesitter.parsers'] = old
    assert(ok, err)
end)

T.test('injected languages remain highlighted when cached buffer parsers are reused', function()
    local lines = {'```lua', 'local value = 1', '```'}
    local file = T.file(lines, '.md')
    local source = T.buffer(lines)
    api.nvim_buf_set_name(source, file)
    vim.bo[source].modified = false
    api.nvim_buf_delete(source, {unload = true})
    local target = T.buffer(lines)
    assert(ts.attach(source, target, 'markdown'))
    local original = tree(target)
    vim.treesitter.highlighter.active[target].tree:parse(true)
    assert(vim.inspect(T.captures(target, 1, 0)):find('lua', 1, true), 'missing Lua injection')
    ts.stop(target)
    assert(ts.tryAttach(source, target, false))
    T.eq(original, tree(target))
    vim.treesitter.highlighter.active[target].tree:parse(true)
    assert(vim.inspect(T.captures(target, 1, 0)):find('lua', 1, true), 'cached injection disappeared')
end)
