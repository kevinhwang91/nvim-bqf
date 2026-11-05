local api = vim.api
local utils = require('bqf.utils')

T.test('validation checks required, optional and predicate arguments on supported versions', function()
    local validate = require('bqf.compat').validate
    validate('optional', nil, 'string', true)
    validate('mode', 'v', function(value) return value == 'v' end, 'visual mode')
    local ok, err = pcall(validate, 'required', nil, 'string')
    T.eq(false, ok)
    assert(tostring(err):find('required:', 1, true))
    ok, err = pcall(validate, 'mode', 'n', function(value) return value == 'v' end, 'visual mode')
    T.eq(false, ok)
    assert(tostring(err):find('visual mode', 1, true))
end)

T.test('unsupported versions stop before registering quickfix commands', function()
    api.nvim_set_current_buf(T.buffer({'unsupported version'}))
    local has, notify = vim.fn.has, vim.notify
    local message
    rawset(vim.fn, 'has', function(feature)
        if feature == 'nvim-0.10.4' then
            return 0
        end
        return has(feature)
    end)
    rawset(vim, 'notify', function(text) message = text end)
    local ok, err = pcall(require('bqf').bootstrap)
    rawset(vim.fn, 'has', has)
    rawset(vim, 'notify', notify)
    assert(ok, err)
    T.eq('nvim-bqf requires Neovim 0.10.4 or later.', message)
    T.eq(0, vim.fn.exists(':BqfEnable'))
end)

T.test('ANSI colors resolve linked groups and keep foreground and background', function()
    vim.o.termguicolors = true
    api.nvim_set_hl(0, 'BqfTestColor', {fg = '#123456', bg = '#abcdef', bold = true})
    api.nvim_set_hl(0, 'BqfTestLink', {link = 'BqfTestColor'})
    T.eq('\027[1;38;2;18;52;86;48;2;171;205;239mtext\027[m',
        utils.renderStr('text', 'BqfTestLink'))
end)

T.test('ANSI colors preserve reverse video', function()
    vim.o.termguicolors = true
    api.nvim_set_hl(0, 'BqfTestColor', {fg = '#123456', bg = '#abcdef', reverse = true})
    T.eq('\027[38;2;171;205;239;48;2;18;52;86mtext\027[m',
        utils.renderStr('text', 'BqfTestColor'))
end)

T.test('ANSI indexed colors use cterm colors and attributes', function()
    vim.o.termguicolors = false
    api.nvim_set_hl(0, 'BqfTestColor', {
        fg = '#123456',
        bg = '#abcdef',
        ctermfg = 12,
        ctermbg = 3,
        cterm = {underline = true}
    })
    T.eq('\027[4;38;5;12;48;5;3mtext\027[m', utils.renderStr('text', 'BqfTestColor'))
    vim.o.termguicolors = true
end)

T.test('ANSI defaults use separate foreground and background codes', function()
    api.nvim_set_hl(0, 'BqfTestColor', {bold = true})
    T.eq('\027[1;31;44mtext\027[m', utils.renderStr('text', 'BqfTestColor', 'red', 'blue'))
end)

T.test('missing highlight groups are not created', function()
    T.eq('text', utils.renderStr('text', 'BqfMissingHighlight'))
    T.eq(0, vim.fn.hlexists('BqfMissingHighlight'))
end)

T.test('syntax queries and keyword predicates use captured command output', function()
    local buf = T.buffer({'local value = 1'})
    api.nvim_buf_call(buf, function() vim.cmd('syntax keyword BqfTestKeyword local') end)
    assert(vim.list_contains(utils.syntaxList(buf), 'BqfTestKeyword'))
    local keyword = utils.genIsKeyword(buf)
    T.eq(true, keyword(string.byte('a')))
    T.eq(false, keyword(string.byte(' ')))
end)

T.test('syntax group export includes digits and underscores', function()
    local buf = T.buffer({'marker'})
    api.nvim_buf_call(buf, function() vim.cmd('syntax keyword Bqf_Test123 marker') end)
    assert(vim.list_contains(utils.syntaxList(buf), 'Bqf_Test123'))
end)

T.test('preview keeps overlapping and anonymous highlights without copying other decorations', function()
    local lines = {'one', 'two', 'three', 'four', 'five', 'six'}
    local source, preview = T.buffer(lines), T.buffer(lines)
    local ns = api.nvim_create_namespace('bqf-test-overlapping-highlight')
    api.nvim_buf_set_extmark(source, ns, 0, 0,
        {end_row = 5, end_col = 2, hl_group = 'Search', hl_eol = true})
    api.nvim_buf_set_extmark(source, api.nvim_create_namespace(''), 3, 0,
        {end_col = 2, hl_group = 'ErrorMsg'})
    api.nvim_buf_set_extmark(source, ns, 2, 0, {virt_text = {{'label'}}})
    api.nvim_buf_set_extmark(source, ns, 2, 0, {sign_text = '!'})
    local target = api.nvim_create_namespace('bqf-test-copied-highlight')
    require('bqf.preview.extmark').mapBufHighlight(source, preview, target, 3, 4)
    local marks = api.nvim_buf_get_extmarks(preview, target, 0, -1, {details = true})
    T.eq(2, #marks)
    T.eq(0, marks[1][2])
    T.eq(5, marks[1][4].end_row)
    T.eq(true, marks[1][4].hl_eol)
    T.eq('ErrorMsg', marks[2][4].hl_group)
end)

T.test('scrolloff reads inherited and local values in another window', function()
    local original = vim.go.scrolloff
    local buf = T.buffer({'one'})
    local win = api.nvim_open_win(buf, false, {split = 'right'})
    vim.go.scrolloff = 7
    vim.wo[win].scrolloff = -1
    T.eq(7, utils.scrolloff(win))
    vim.wo[win].scrolloff = 2
    T.eq(2, utils.scrolloff(win))
    vim.go.scrolloff = original
    api.nvim_win_close(win, true)
end)
