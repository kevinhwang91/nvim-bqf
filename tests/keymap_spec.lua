local api = vim.api
require('bqf').setup({preview = {delay_syntax = 0}})

local function list()
    local buf = T.buffer({'one', 'two', 'three'})
    api.nvim_set_current_buf(buf)
    local qwin, source = T.list('qf', {{bufnr = buf, lnum = 2, text = 'mapping'}})
    return api.nvim_win_get_buf(qwin), source
end

T.test('normal and visual actions use Lua callbacks and dispose all owned mappings', function()
    list()
    T.eq('function', type(vim.fn.maparg('<Tab>', 'n', false, true).callback))
    T.eq('function', type(vim.fn.maparg('<Tab>', 'x', false, true).callback))
    assert(require('bqf').disable())
    T.eq('', vim.fn.maparg('<Tab>', 'n'))
    T.eq('', vim.fn.maparg('<Tab>', 'x'))
    T.eq('', vim.fn.maparg('<2-LeftMouse>', 'n'))
end)

T.test('disabling preserves user replacements and unrelated bqf mappings', function()
    local qbuf = list()
    local rhs = [[<Cmd>lua require('bqf.preview.handler').toggleWindow()<CR>]]
    local callback = function() end
    vim.keymap.set('n', '<Tab>', rhs, require('bqf.compat').bufOpts({buf = qbuf}))
    vim.keymap.set('n', 'gT', rhs, require('bqf.compat').bufOpts({buf = qbuf}))
    vim.keymap.set('n', '<2-LeftMouse>', callback, require('bqf.compat').bufOpts({buf = qbuf}))
    assert(require('bqf').disable())
    T.eq(rhs, vim.fn.maparg('<Tab>', 'n'))
    T.eq(rhs, vim.fn.maparg('gT', 'n'))
    T.eq(callback, vim.fn.maparg('<2-LeftMouse>', 'n', false, true).callback)
    vim.keymap.del('n', 'gT', require('bqf.compat').bufOpts({buf = qbuf}))
end)

T.test('disposing another buffer leaves current-buffer mappings intact', function()
    local qbuf, source = list()
    api.nvim_set_current_win(source)
    local callback = function() end
    vim.keymap.set('n', '<Tab>', callback, require('bqf.compat').bufOpts({buf = 0}))
    require('bqf.keymap').dispose(qbuf)
    for _, map in ipairs(api.nvim_buf_get_keymap(qbuf, 'n')) do
        assert(map.lhs ~= '<Tab>', 'list mapping was left behind')
    end
    T.eq(callback, vim.fn.maparg('<Tab>', 'n', false, true).callback)
    vim.keymap.del('n', '<Tab>', require('bqf.compat').bufOpts({buf = 0}))
end)
