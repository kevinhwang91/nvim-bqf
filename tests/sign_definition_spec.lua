local api, fn = vim.api, vim.fn
local custom = {
    text = '●',
    texthl = 'DiagnosticWarn',
    linehl = 'Search',
    numhl = 'ErrorMsg',
    culhl = 'IncSearch'
}
fn.sign_define('BqfSign', custom)
local Sign = require('bqf.qfwin.sign')
local namespace = api.nvim_create_namespace('BqfSignGroup')

local function definition()
    return assert(fn.sign_getdefined('BqfSign')[1])
end

local function marks(buf)
    return api.nvim_buf_get_extmarks(buf, namespace, 0, -1, {details = true})
end

local function style(buf)
    return marks(buf)[1][4]
end

local function define(value)
    fn.sign_undefine('BqfSign')
    fn.sign_define('BqfSign', value)
end

T.test('predefined sign text and all highlight fields survive plugin initialization', function()
    for key, value in pairs(custom) do
        T.eq(value, key == 'text' and vim.trim(definition()[key]) or definition()[key])
    end
    local buf = T.buffer({'one', 'two'})
    local sign = Sign:new()
    sign:place(1, buf)
    local details = style(buf)
    T.eq(definition().text, details.sign_text)
    T.eq('DiagnosticWarn', details.sign_hl_group)
    T.eq('Search', details.line_hl_group)
    T.eq('ErrorMsg', details.number_hl_group)
    T.eq('IncSearch', details.cursorline_hl_group)
    T.eq('BqfSign', details.sign_name)
    T.eq(20, details.priority)
    local placed = fn.sign_getplaced(buf, {group = 'BqfSignGroup'})[1].signs
    T.eq(1, #placed)
    T.eq(sign:list()[1], placed[1].id)
end)

T.test('redefining a sign updates existing selections in every buffer without replacing ids', function()
    local first, second = T.buffer({'one', 'two'}), T.buffer({'other'})
    local sign, other = Sign:new(), Sign:new()
    sign:place({1, 2}, first)
    other:place(1, second)
    local before = vim.deepcopy(sign:list())
    fn.sign_define('BqfSign', {
        text = '=>',
        texthl = 'WarningMsg',
        linehl = 'Visual',
        numhl = 'LineNr',
        culhl = 'CursorLineNr'
    })
    for _, buf in ipairs({first, second}) do
        for _, mark in ipairs(marks(buf)) do
            T.eq('=>', mark[4].sign_text)
            T.eq('WarningMsg', mark[4].sign_hl_group)
            T.eq('Visual', mark[4].line_hl_group)
            T.eq('LineNr', mark[4].number_hl_group)
            T.eq('CursorLineNr', mark[4].cursorline_hl_group)
        end
    end
    T.eq(before, sign:list())
    sign:unplace(1, first)
    T.eq(1, #marks(first))
    T.eq(1, #marks(second))
end)

T.test('sign definitions without text keep line highlights without adding a default glyph', function()
    define({linehl = 'Search'})
    local buf = T.buffer({'one'})
    local sign = Sign:new()
    sign:place(1, buf)
    T.eq(1, #marks(buf))
    T.eq(nil, style(buf).sign_text)
    T.eq(nil, style(buf).sign_hl_group)
    T.eq('Search', style(buf).line_hl_group)
    sign:clear(buf)
    T.eq(0, #marks(buf))
end)

T.test('removing optional highlight fields clears them from already placed signs', function()
    define(custom)
    local buf = T.buffer({'one'})
    local sign = Sign:new()
    sign:place(1, buf)
    fn.sign_define('BqfSign', {text = '!', texthl = '', linehl = '', numhl = '', culhl = ''})
    T.eq(definition().text, style(buf).sign_text)
    T.eq(nil, style(buf).sign_hl_group)
    T.eq(nil, style(buf).line_hl_group)
    T.eq(nil, style(buf).number_hl_group)
    T.eq(nil, style(buf).cursorline_hl_group)
end)

for _, text in ipairs({'!', '界', '=>', ' ^'}) do
    T.test('custom sign width and padding follow the native definition: ' .. text, function()
        define({text = text, texthl = 'DiagnosticInfo'})
        local buf = T.buffer({'one'})
        local sign = Sign:new()
        sign:place(1, buf)
        sign:place(1, buf)
        T.eq(1, #marks(buf))
        T.eq(definition().text, style(buf).sign_text)
        T.eq('DiagnosticInfo', style(buf).sign_hl_group)
        sign:reset(buf)
        T.eq(definition().text, style(buf).sign_text)
        sign:clear(buf)
        T.eq(0, #marks(buf))
    end)
end

T.test('custom sign glyphs and runtime redefinitions are visible in the quickfix window', function()
    define(custom)
    local source = T.buffer({'one', 'two'})
    api.nvim_set_current_buf(source)
    local qwin = T.list('qf', {{bufnr = source, lnum = 1, text = 'selected'}})
    T.preview(qwin)
    require('bqf.qfwin.session'):get(qwin):list():sign():place(1)
    local function gutter()
        vim.cmd.redraw()
        local row, col = unpack(fn.win_screenpos(fn.win_id2win(qwin)))
        local prefix = ''
        for offset = 0, fn.getwininfo(qwin)[1].textoff - 1 do
            prefix = prefix .. fn.screenstring(row, col + offset)
        end
        return prefix
    end
    assert(gutter():find('●', 1, true), 'custom glyph is not visible in the quickfix gutter')
    fn.sign_define('BqfSign', {text = '!', texthl = 'ErrorMsg'})
    local updated = gutter()
    assert(updated:find('!', 1, true), 'redefined glyph did not redraw')
    assert(not updated:find('●', 1, true), 'old glyph remained after redefinition')
end)
