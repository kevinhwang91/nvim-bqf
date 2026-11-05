local failures, notes, count = {}, {}, 0
local resources = {buffers = {}, files = {}}

---@diagnostic disable-next-line: duplicate-set-field
vim.deprecate = function(name)
    table.insert(failures, 'deprecated API used: ' .. name)
end

local function reset()
    vim.cmd('silent! diffoff!')
    vim.cmd('silent! cclose')
    vim.cmd('silent! lclose')
    vim.cmd('silent! tabonly!')
    vim.cmd('silent! only!')
    vim.wait(80, function() return false end)
    for _, buf in ipairs(resources.buffers) do
        if vim.api.nvim_buf_is_valid(buf) then
            vim.api.nvim_buf_delete(buf, {force = true})
        end
    end
    for _, file in ipairs(resources.files) do
        vim.fn.delete(file)
    end
    resources = {buffers = {}, files = {}}
    vim.o.cmdheight = 1
    vim.o.splitkeep = 'cursor'
    vim.go.winbar = ''
    vim.go.statusline = ''
    vim.v.errmsg = ''
end

_G.T = {}

function T.eq(expected, actual)
    assert(vim.deep_equal(expected, actual),
        ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual)))
end

function T.note(message)
    table.insert(notes, message)
end

function T.assertNoStatusline(win, marker)
    local info = vim.fn.getwininfo(win)[1]
    -- Older versions omit status_height; check the attached UI on every version.
    ---@cast info table
    if info.status_height ~= nil then
        T.eq(0, info.status_height)
    end
    local row, col = unpack(vim.api.nvim_win_get_position(win))
    for r = row + 1, math.min(row + info.height + 1, vim.o.lines) do
        local text = ''
        for c = col + 1, math.min(col + info.width, vim.o.columns) do
            text = text .. vim.fn.screenstring(r, c)
        end
        assert(not text:find(marker, 1, true), 'statusline visible in float: ' .. text)
    end
end

function T.assertMinimal(win)
    local style = vim.api.nvim_win_get_config(win).style
    -- 0.10 does not return style; the window options must still reflect it.
    if style ~= nil then
        T.eq('minimal', style)
    end
    local wo = vim.wo[win]
    T.eq(false, wo.spell)
    T.eq(false, wo.list)
    T.eq(false, wo.foldenable)
    T.eq('0', wo.foldcolumn)
    T.eq('', wo.colorcolumn)
end

function T.captures(buf, row, col)
    return vim.inspect_pos(buf, row, col,
        {treesitter = true, syntax = false, extmarks = false, semantic_tokens = false}).treesitter
end

function T.bufferEvents(group, buf)
    return vim.api.nvim_get_autocmds(require('bqf.compat').bufOpts({group = group, buf = buf}))
end

function T.eventCount(group, event)
    local eventCount = 0
    for _, entry in ipairs(vim.api.nvim_get_autocmds({group = group})) do
        if entry.event == event then
            eventCount = eventCount + 1
        end
    end
    return eventCount
end

function T.wait(predicate)
    assert(vim.wait(1500, predicate, 10), 'timed out waiting for condition')
end

function T.buffer(lines, ft)
    local buf = vim.api.nvim_create_buf(true, false)
    table.insert(resources.buffers, buf)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].filetype = ft or ''
    return buf
end

function T.file(lines, suffix)
    local file = vim.fn.tempname() .. (suffix or '')
    vim.fn.writefile(lines, file)
    table.insert(resources.files, file)
    return file
end

function T.list(kind, items, context, command)
    local sourceWin = vim.api.nvim_get_current_win()
    local opts = {items = items, title = 'bqf regression', context = context or {}}
    if kind == 'loc' then
        vim.fn.setloclist(0, {}, ' ', opts)
        vim.cmd(command or 'lopen')
    else
        vim.fn.setqflist({}, ' ', opts)
        vim.cmd(command or 'copen')
    end
    local qwin = vim.api.nvim_get_current_win()
    assert(vim.w.bqf_enabled, 'bqf did not enable in list window')
    return qwin, sourceWin
end

function T.preview(qwin)
    T.wait(function()
        local ps = require('bqf.preview.session'):get(qwin)
        return ps and ps:validate() and ps.bufnr ~= nil
    end)
    return require('bqf.preview.session'):get(qwin)
end

function T.test(name, fn)
    count = count + 1
    reset()
    local ok, err = xpcall(fn, debug.traceback)
    if not ok then
        table.insert(failures, name .. '\n' .. err)
    end
end

local spec = ...
local ok, err = xpcall(function() dofile(spec) end, debug.traceback)
if not ok then
    table.insert(failures, err)
end
reset()
return {count = count, failures = failures, notes = notes}
