-- Drive real input between RPC calls, so Neovim can return to its normal loop.
local api = vim.api
local chan = vim.fn.jobstart({vim.v.progpath, '--embed', '--headless',
    '-u', 'tests/minimal_init.lua', '-i', 'NONE'}, {rpc = true})
assert(chan > 0)
local function rpc(method, ...) return vim.rpcrequest(chan, method, ...) end
---@return any
local function lua(code, ...) return rpc('nvim_exec_lua', code, {...}) end
local function eq(expected, actual)
    assert(vim.deep_equal(expected, actual),
        ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)))
end
local function wait(predicate)
    assert(vim.wait(2000, predicate, 10), 'timed out waiting for input')
end
local function key(keys)
    rpc('nvim_input', api.nvim_replace_termcodes(keys, true, false, true))
end
local function click(pos)
    rpc('nvim_input_mouse', 'left', 'press', '', 0, pos.row - 1, pos.col - 1)
    vim.wait(30, function() return false end)
    rpc('nvim_input_mouse', 'left', 'release', '', 0, pos.row - 1, pos.col - 1)
    vim.wait(30, function() return false end)
end

local ok, err = xpcall(function()
    rpc('nvim_ui_attach', 120, 50, {rgb = true})
    local state = lua([[
        vim.o.mouse = 'n'
        require('bqf').setup({preview = {delay_syntax = 0}})
        local lines = {}
        for i = 1, 200 do lines[i] = 'line ' .. i end
        local buf = vim.api.nvim_get_current_buf()
        vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
        vim.fn.setqflist({}, ' ', {items = {
            {bufnr = buf, lnum = 80, col = 3, text = 'first'},
            {bufnr = buf, lnum = 140, col = 3, text = 'second'}
        }})
        vim.cmd('copen')
        return {qwin = vim.api.nvim_get_current_win(), source = buf}
    ]])
    wait(function()
        return lua([[
        local ps = require('bqf.preview.session'):get()
        return ps and ps:validate() and ps.bufnr ~= nil
            and vim.fn.maparg('<LeftMouse>', 'n') ~= ''
    ]])
    end)
    key('2<Tab>')
    wait(function()
        return lua([[
        return vim.tbl_count(require('bqf.qfwin.session'):get():list():sign():list()) == 2
    ]])
    end)
    key('ggVj<Tab>')
    wait(function()
        return lua([[
        return vim.tbl_isempty(require('bqf.qfwin.session'):get():list():sign():list())
    ]])
    end)
    key('gg2<Tab>')
    wait(function()
        return lua([[
        return vim.tbl_count(require('bqf.qfwin.session'):get():list():sign():list()) == 2
    ]])
    end)
    local originalList = lua([[return vim.fn.getqflist({id = 0}).id]])
    key('zn')
    wait(function() return lua([[return vim.fn.getqflist({id = 0}).id]]) ~= originalList end)
    wait(function()
        return lua([[
        return #vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace('BqfSignGroup'),
            0, -1, {}) == 0
    ]])
    end)
    -- nvim_input() needs <LT> to input a literal '<' history mapping.
    rpc('nvim_input', '<LT>')
    wait(function() return lua([[return vim.fn.getqflist({id = 0}).id]]) == originalList end)
    wait(function()
        return lua([[
        local marks = vim.api.nvim_buf_get_extmarks(0, vim.api.nvim_create_namespace('BqfSignGroup'),
            0, -1, {})
        return #marks == 2 and marks[1][2] == 0 and marks[2][2] == 1
    ]])
    end)
    eq(true, lua([[
        vim.cmd('redraw')
        local pos = vim.fn.win_screenpos(0)
        for row = 0, 1 do
            local text = ''
            for col = 0, 3 do text = text .. vim.fn.nr2char(vim.fn.screenchar(pos[1] + row, pos[2] + col)) end
            if not text:find('^', 1, true) then
                return false
            end
        end
        return true
    ]]))
    key('gg<Tab>')
    wait(function()
        return lua([[
        local selected = require('bqf.qfwin.session'):get():list():sign():list()
        return selected[1] == nil and selected[2] ~= nil and vim.tbl_count(selected) == 1
    ]])
    end)
    key('z<Tab>')
    wait(function()
        return lua([[
        return vim.tbl_isempty(require('bqf.qfwin.session'):get():list():sign():list())
    ]])
    end)
    lua([[vim.api.nvim_win_set_cursor(0, {1, 0})]])
    wait(function()
        return lua([[
        return vim.api.nvim_win_get_cursor(require('bqf.preview.session'):get():floatWinid())[1] == 80
    ]])
    end)
    key('<C-f>')
    wait(function()
        return lua([[
        local ps = require('bqf.preview.session'):get()
        return vim.api.nvim_win_get_cursor(ps:floatWinid())[1] > 80
    ]])
    end)
    key('zo')
    wait(function()
        return lua([[
        local ps = require('bqf.preview.session'):get()
        return vim.api.nvim_win_get_cursor(ps:floatWinid())[1] == 80
    ]])
    end)
    local pos = lua([[
        local ps = require('bqf.preview.session'):get()
        vim.cmd('redraw')
        return vim.fn.screenpos(ps:floatWinid(), 80, 3)
    ]])
    click(pos)
    eq(state.qwin, rpc('nvim_get_current_win'))
    click(pos)
    wait(function() return rpc('nvim_get_current_win') ~= state.qwin end)
    eq(state.source, rpc('nvim_get_current_buf'))
    eq({80, 2}, rpc('nvim_win_get_cursor', 0))

    local sourceWin = rpc('nvim_get_current_win')
    for _, kind in ipairs({'qf', 'loc'}) do
        local history = lua([[
            local kind, sourceWin = ...
            vim.api.nvim_set_current_win(sourceWin)
            for i = 1, 3 do
                local opts = {title = 'counted history ' .. i,
                    items = {{bufnr = vim.api.nvim_get_current_buf(), lnum = i, text = tostring(i)}}}
                if kind == 'loc' then
                    vim.fn.setloclist(0, {}, ' ', opts)
                else
                    vim.fn.setqflist({}, ' ', opts)
                end
            end
            local function get(what)
                return kind == 'loc' and vim.fn.getloclist(0, what) or vim.fn.getqflist(what)
            end
            local nr = get({nr = '$'}).nr
            local ids = {first = get({nr = nr - 2, id = 0}).id,
                last = get({nr = nr, id = 0}).id, head = get({nr = 1, id = 0}).id, total = nr}
            vim.cmd[kind == 'loc' and 'lopen' or 'copen']()
            return ids
        ]], kind, sourceWin)
        local function id()
            return lua([[return (...) == 'loc' and vim.fn.getloclist(0, {id = 0}).id
                or vim.fn.getqflist({id = 0}).id]], kind)
        end
        rpc('nvim_input', '2<LT>')
        wait(function() return id() == history.first end)
        key('2>')
        wait(function() return id() == history.last end)
        key(tostring(history.total + 1) .. '>')
        wait(function() return id() == history.head end)
        rpc('nvim_input', '<LT>')
        wait(function() return id() == history.last end)
    end
end, debug.traceback)
vim.fn.jobstop(chan)
if ok then
    print('input: count/Visual selections, history signs/counts, preview scrolling, mouse click and double-click passed')
    vim.cmd('qa!')
else
    print(err)
    vim.cmd('cquit 1')
end
