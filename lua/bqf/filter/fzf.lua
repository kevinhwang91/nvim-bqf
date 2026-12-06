local validate = require('bqf.compat').validate
local bufOpts = require('bqf.compat').bufOpts
--- Singleton
---@class BqfFzfFilter
local M = {}
local api = vim.api
local fn = vim.fn
local cmd = vim.cmd
local uv = vim.uv

local phandler, qhandler, base, config, qfs
local utils = require('bqf.utils')
local log = require('bqf.lib.log')

local actionFor, extraOpts, isWindows
local defaultOpts
local ctxActionFor
local headless
local group

local function filterActions(actions)
    for key, action in pairs(actions) do
        if type(action) ~= 'string' or action:match('^%s*$') then
            actions[key] = nil
        end
    end
end

local function exportForHeadless(bufnr, signs, fname)
    local fnameData = fname .. '_data'
    local fnameSign = fname .. '_sign'
    local fdData = assert(io.open(fnameData, 'w'))
    local fdSign = assert(io.open(fnameSign, 'w'))
    for i, line in ipairs(api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
        fdData:write(line, '\n')
        fdSign:write(signs[i] and '\0' or ' ')
    end
    fdData:close()
    fdSign:close()
    return fnameData, fnameSign
end

local function sourceList(qwinid, signs, delim)
    local ret = {}
    ---
    ---@param name string
    ---@param str? string
    ---@return string
    local function hlAnsi(name, str)
        if not name then
            return ''
        end
        return headless and headless.hlAnsi[name:upper()] or utils.renderStr(str or '%s', name)
    end

    local hlIdToAnsi = setmetatable({}, {
        __index = function(tbl, id)
            local name = fn.synIDattr(id, 'name')
            local ansiCode = hlAnsi(name)
            rawset(tbl, id, ansiCode)
            return ansiCode
        end
    })

    local bufnr = qwinid and api.nvim_win_get_buf(qwinid) or 0
    local padding = (' '):rep(headless and headless.paddingNr or utils.textoff(qwinid) - 4)
    local signAnsi = hlAnsi('BqfSign', '^')
    local lineFmt = headless and '%d' .. delim .. '%s%s %s\n' or '%d' .. delim .. '%s%s %s'
    if not signs then
        local headlessSignBufnr = fn.bufnr('#')
        local signBytes = api.nvim_buf_get_lines(headlessSignBufnr, 0, 1, false)[1]
        signs = setmetatable({}, {
            __index = function(_, i)
                return signBytes:byte(i) == 0
            end
        })
    end

    local isKeyword = utils.genIsKeyword(bufnr)

    local ts = vim.bo[bufnr].ts
    qwinid = qwinid and qwinid or 0
    local concealEnabled = vim.wo[qwinid].conceallevel > 0
    local concealHlId
    if concealEnabled then
        concealHlId = fn.hlID('conceal')
    end

    for i, line in ipairs(api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
        local signed = signs[i] and signAnsi or ' '
        line = utils.expandTab(line, ts)
        -- NUL bytes cannot pass through fzf's Vimscript interface.
        if line:find('\0', 1, true) then
            line = line:gsub('%z', ' ')
        end

        local lineSect = {}
        local lastHlId = 0
        local lastIsKw = false
        local lastCid = 0
        local lastCchar = ''
        local lastCol = 1
        local j = 1
        while j <= #line do
            local byte = line:byte(j)
            local isKw = isKeyword(byte)
            -- TODO the filter is not good enough
            if lastIsKw and isKw and (byte >= 97 and byte <= 122 or byte >= 65 and byte <= 90) then
                local _ = nil
            elseif byte <= 32 then
                lastIsKw = false
            else
                local concealed = false
                if concealEnabled then
                    local concealed0, cchar, cid = unpack(fn.synconcealed(i, j))
                    concealed = concealed0 == 1
                    if lastCid > 0 and cid ~= lastCid then
                        if #lastCchar > 0 then
                            table.insert(lineSect, hlIdToAnsi[concealHlId]:format(lastCchar))
                        end
                        lastCol = j
                        lastCid = 0
                    end
                    if concealed then
                        lastCchar, lastCid = cchar, cid
                    end
                end
                if not concealed then
                    local hlId = fn.synID(i, j, 1)
                    if j > lastCol and hlId ~= lastHlId then
                        table.insert(lineSect, hlIdToAnsi[lastHlId]:format(line:sub(lastCol, j - 1)))
                        lastCol = j
                    end
                    lastHlId, lastIsKw = hlId, isKw
                end
            end
            j = j + 1
        end
        local hlFmt = lastHlId > 0 and hlIdToAnsi[lastHlId] or '%s'
        table.insert(lineSect, hlFmt:format(line:sub(lastCol, #line)))
        local processedLine = lineFmt:format(i, padding, signed, table.concat(lineSect, ''))
        if headless then
            io.write(processedLine)
        else
            table.insert(ret, processedLine)
        end
    end
    return ret
end

local function sourceCmd(qwinid, signs, delim)
    local scriptFile = fn.tempname() .. '.lua'
    local bufnr = api.nvim_win_get_buf(qwinid)
    local dataFile, signFile = exportForHeadless(bufnr, signs, fn.tempname())
    local module = api.nvim_get_runtime_file('lua/bqf.lua', false)[1]
    assert(module, [[Can't find nvim-bqf's runtime path]])
    local bqfRtp = vim.fs.dirname(vim.fs.dirname(module))
    -- Native lookup preserves runtime order and both scripts in each directory.
    local qfFiles = api.nvim_get_runtime_file('syntax/qf.vim syntax/qf.lua', true)
    local rtps = api.nvim_list_runtime_paths()
    if not vim.list_contains(rtps, bqfRtp) then
        table.insert(rtps, bqfRtp)
    end

    local ansi = {BQFSIGN = utils.renderStr('^', 'BqfSign')}
    local conceallevel = vim.wo[qwinid].conceallevel
    if conceallevel > 0 then
        ansi.CONCEAL = utils.renderStr('%s', 'Conceal')
    end
    for _, name in ipairs(utils.syntaxList(bufnr)) do
        ansi[name:upper()] = utils.renderStr('%s', name)
    end
    local options = {
        scriptFile = scriptFile,
        dataFile = dataFile,
        signFile = signFile,
        runtime = rtps,
        packpath = vim.o.packpath,
        syntax = qfFiles,
        ansi = ansi,
        tabstop = vim.bo[bufnr].tabstop,
        conceallevel = conceallevel,
        title = vim.w[qwinid].quickfix_title or '',
        padding = utils.textoff(qwinid) - 4,
        delimiter = delim,
        debug = log.isEnabled('debug'),
    }
    local fd = assert(io.open(scriptFile, 'w'))
    fd:write('local options = ', vim.inspect(options), '\n', [[
vim.o.hidden = true
-- nvim_buf_get_lines() exports UTF-8, independent of the buffer's write encoding.
vim.o.fileencodings = 'utf-8'
vim.cmd.edit({options.signFile, magic = {file = false, bar = false}})
vim.cmd.edit({options.dataFile, magic = {file = false, bar = false}})
vim.w.quickfix_title = options.title
-- Syntax scripts can require modules from runtime entries without syntax files.
vim.opt.runtimepath = options.runtime
vim.o.packpath = options.packpath
local log
if options.debug then
    log = require('bqf.lib.log')
    log.setLevel('debug')
end
for _, path in ipairs(options.syntax) do
    -- User syntax may depend on UI or state unavailable in this isolated process.
    -- Highlighting is optional; its failure must not abort the result stream.
    local ok, err = pcall(vim.cmd.source, {path, magic = {file = false, bar = false}})
    if not ok and log then
        log.debug('Skipping headless quickfix syntax:', path, err)
    end
end
vim.bo.tabstop = options.tabstop
vim.wo.conceallevel = options.conceallevel
if not options.debug then
    for _, path in ipairs({options.dataFile, options.signFile, options.scriptFile}) do
        vim.fn.delete(path)
    end
end
require('bqf.filter.fzf').headlessRun(options.ansi, options.padding, options.delimiter)
]])
    fd:close()

    local args = {vim.v.progpath, '-u', 'NONE', '-i', 'NONE', '-n', '--headless', '-l', scriptFile}
    local command = table.concat(vim.tbl_map(fn.shellescape, args), ' ')
    log.debug('cmdOut:', command)
    return command
end

local function setQfCursor(winid, lnum)
    local col = api.nvim_win_get_cursor(winid)[2]
    api.nvim_win_set_cursor(winid, {lnum, col})
end

local function handler(qwinid, lines)
    local key = table.remove(lines, 1)
    local selectedIndex = vim.tbl_map(function(e)
        return tonumber(e:match('%d+'))
    end, lines)
    table.sort(selectedIndex)

    local action = (ctxActionFor or actionFor)[key]
    -- default action is nil, don't skip
    if action == '' then
        return
    end

    local qs = qfs:get(qwinid)
    if action == 'signtoggle' then
        local sign = qs:list():sign()
        for _, i in ipairs(selectedIndex) do
            sign:toggle(i, api.nvim_win_get_buf(qwinid))
        end
        setQfCursor(qwinid, selectedIndex[1])
    elseif action == 'closeall' then
        -- Look fzf have switched back the previous window (qf)
        cmd.call({('nvim_set_current_win(%d)'):format(qwinid), mods = {noautocmd = true}})
        local ok, stl = pcall(api.nvim_get_option_value, 'statusline', {win = qwinid, scope = 'local'})
        vim.wo[qwinid][0].statusline = '%#Normal#'
        cmd.redrawstatus()
        if ok then
            api.nvim_set_option_value('statusline', stl, {win = qwinid, scope = 'local'})
        else
            cmd.setlocal({'statusline<'})
        end
        api.nvim_win_close(qwinid, true)
    elseif #selectedIndex > 1 then
        local items = qs:list():items()
        local newItems = {}
        for _, i in ipairs(selectedIndex) do
            table.insert(newItems, items[i])
        end
        base.filterList(qwinid, newItems)
    elseif #selectedIndex == 1 then
        local idx = selectedIndex[1]
        qhandler.open(true, action, qwinid, idx)
        if phandler.clicked() then
            cmd.normal({
                ('%dgg%d|'):format(vim.v.mouse_lnum, vim.v.mouse_col),
                bang = true,
                mods = {keepjumps = true}
            })
            utils.zz()
        end
    end
end

local function watchFile(qwinid, tmpfile)
    local qs = qfs:get(qwinid)
    local changedtick = qs:list():changedtick()
    local fd
    if isWindows then
        -- two processes can't write same file meanwhile in Windows :(
        io.open(tmpfile, 'w'):close()
        fd = assert(uv.fs_open(tmpfile, 'r', 438))
    else
        fd = assert(uv.fs_open(tmpfile, 'w+', 438))
    end
    local watchEvent = assert(uv.new_fs_event())
    local released = false
    local function release()
        if released then
            return
        end
        released = true
        -- watchEvent:stop and :close have the same effect
        watchEvent:close()
        uv.fs_close(fd, function(err)
            assert(not err, err)
        end)
        os.remove(tmpfile)
    end

    watchEvent:start(tmpfile, {}, function(err, filename, events)
        if released then
            return
        end
        assert(not err, err)
        local _ = filename
        if events.change then
            uv.fs_read(fd, 4 * 1024, -1, function(err2, data)
                if released or not phandler.autoEnabled() then
                    return
                end
                assert(not err2, err2)
                local idx = isWindows and tonumber(data:match('%d+')) or tonumber(data)
                if idx and idx > 0 then
                    vim.schedule(function()
                        if released or not phandler.autoEnabled() or not utils.isWinValid(qwinid)
                            or not vim.w[qwinid].bqf_enabled or qfs:get(qwinid) ~= qs
                            or qs:list():changedtick() ~= changedtick then
                            return
                        end
                        setQfCursor(qwinid, idx)
                        phandler.open(qwinid, idx)
                    end)
                end
            end)
        else
            release()
        end
    end)
    return release
end

local function keyToLHS(key)
    local lhs
    if key == 'pgup' then
        lhs = 'pageup'
    elseif key == 'pgdn' then
        lhs = 'pagedown'
    elseif key == 'del' then
        lhs = 'delete'
    else
        lhs = key:gsub('ctrl', 'c'):gsub('alt', 'm'):gsub('shift', 's'):gsub('enter', 'cr'):gsub(
            'bspace', 'bs'):gsub('btab', 's-tab')
    end
    return lhs:match('^.$') and lhs or '<' .. lhs .. '>'
end

local function parseBind(options)
    local binds = {}
    local defaultOptions = vim.env.FZF_DEFAULT_OPTS
    if type(defaultOptions) == 'string' then
        for _, sect in ipairs(vim.split(vim.trim(defaultOptions), '%s*%-%-')) do
            local res = sect:match('bind=?%s*(.+)%s*$')
            if res then
                local first, r, last = res:match('^(.)(.*)(.)$')
                if first == last and (first == [[']] or first == [["]]) then
                    res = r
                end
                table.insert(binds, res)
            end
        end
    end
    for i, o in ipairs(options) do
        if type(o) == 'string' and o:match('%-%-bind') and i < #options then
            table.insert(binds, options[i + 1])
        end
    end
    return table.concat(binds, ','):lower()
end

local function parseDelimiter(options)
    local delim
    for i = #options, 1, -1 do
        local o = options[i]
        if o == '-d' or o == '--delimiter' then
            delim = options[i + 1]
            if delim then
                delim = vim.trim(delim)
                if delim == [[\|]] then
                    delim = '|'
                    -- delim = '[\t| │]'
                elseif delim:match('^%[[^%[%]]+%]$') then
                    -- get second char of [chars], Lua can't handle unicode, use Vimscript instead
                    delim = fn.strcharpart(delim, 1, 1)
                end
                break
            end
        end
    end
    return delim or '|'
end

function M.headlessRun(hlAnsi, paddingNr, delim)
    log.debug('hlAnsi:', hlAnsi)
    log.debug('paddingNr:', paddingNr)
    log.debug('delim:', delim)
    if headless then
        headless.hlAnsi, headless.paddingNr = hlAnsi, paddingNr
        sourceList(nil, nil, delim)
        cmd.quit({bang = true})
    end
end

function M.preHandle(qwinid, size, bind)
    local lineCount = api.nvim_buf_line_count(0)
    local height = api.nvim_win_get_height(qwinid) + 1 - (utils.hasWinBar(qwinid) and 1 or 0)
    api.nvim_win_set_config(0, {
        relative = 'win',
        win = qwinid,
        width = api.nvim_win_get_width(qwinid),
        height = math.min(height, lineCount + 1),
        row = 0,
        col = 0
    })
    vim.wo[0][0].statusline = ''

    -- keep fzf term away from dithering
    if vim.o.termguicolors then
        local winid = api.nvim_get_current_win()
        local winbl = vim.wo[winid].winbl
        -- https://github.com/neovim/neovim/issues/14670
        vim.wo[winid].winblend = 100
        local stl
        local ok, msg = pcall(api.nvim_get_option_value, 'statusline', {win = qwinid, scope = 'local'})
        if ok then
            stl = msg
        end
        vim.wo[qwinid].stl = '%#Normal#'
        vim.defer_fn(function()
            if stl ~= nil then
                pcall(api.nvim_set_option_value, 'statusline', stl, {win = qwinid, scope = 'local'})
            end
            pcall(api.nvim_set_option_value, 'winblend', winbl, {win = winid, scope = 'local'})
        end, size > 1000 and 100 or 50)
    end

    local actions = {
        ['preview-half-page-up'] = function() phandler.scroll(-1, qwinid) end,
        ['preview-half-page-down'] = function() phandler.scroll(1, qwinid) end,
        ['toggle-preview'] = function() phandler.toggle(qwinid) end,
    }

    local bufnr = api.nvim_get_current_buf()
    for _, sect in ipairs(vim.split(bind, ',')) do
        local key, action = sect:match('([^:]+):([^:]+)')
        local callback = actions[action]
        if callback then
            local lhs = keyToLHS(key)
            vim.keymap.set('t', lhs, callback, bufOpts({buf = bufnr, nowait = true}))
        end
    end

    if vim.o.mouse:match('[na]') ~= nil then
        vim.keymap.set('n', '<LeftMouse>', function() phandler.mouseClick('t') end,
            bufOpts({buf = bufnr, nowait = true}))
        vim.keymap.set('n', '<2-LeftMouse>', function() phandler.mouseDoubleClick('t') end,
            bufOpts({buf = bufnr, nowait = true}))
    end

    local postHandle = M.postHandle
    if postHandle then
        api.nvim_create_autocmd('BufWipeout', bufOpts({
            group = group,
            buf = bufnr,
            once = true,
            callback = function()
                postHandle()
                -- fzf restores winrestcmd() after wiping its buffer. Defer
                -- repairing preview floats resized by those numbered commands.
                vim.schedule(function()
                    local ps = require('bqf.preview.session'):get(qwinid)
                    if ps then
                        ps:restoreWinSize()
                    end
                end)
            end
        }))
    end
end

function M.run()
    local qwinid = api.nvim_get_current_win()
    local qlist = qfs:get(qwinid):list()
    local prompt = qlist.type == 'loc' and ' Location> ' or ' Quickfix> '
    local size = qlist:getQfList({size = 0}).size
    if size < 2 then
        return
    end
    -- greater than 1000 items is worth using headless as stream to improve user experience
    local source = size > 1000 and sourceCmd or sourceList

    local baseOpt = vim.list_extend({}, defaultOpts)
    vim.list_extend(baseOpt, {'--color', 'gutter:-1', '--no-separator', '--scroll-off',
        utils.scrolloff(qwinid), '--no-wrap', '--gap', 0, '--margin', 0, '--padding', 0,
        size <= 1000 and '--sync' or '--no-sync'})

    -- TODO
    -- ctx.fzf_extra_opts and ctx.fzf_action_for are used by myself, I'm not sure who wants them.
    local ctx = qlist:context().bqf or {}
    ctxActionFor = nil
    if type(ctx.fzf_action_for) == 'table' then
        ctxActionFor = vim.tbl_extend('keep', ctx.fzf_action_for, actionFor)
        filterActions(ctxActionFor)
    end
    local expectKeys = table.concat(vim.tbl_keys(ctxActionFor or actionFor), ',')
    vim.list_extend(baseOpt, {
        '--multi', '--ansi', '--with-nth', '2..', '--nth', '3..,1,2',
        '--header-lines', 0, '--tiebreak', 'index', '--info', 'inline', '--prompt', prompt,
        '--no-border', '--layout', 'reverse-list', '--expect', expectKeys
    })
    local options = vim.list_extend(baseOpt, ctx.fzf_extra_opts or extraOpts)
    local delimiter = parseDelimiter(options)
    local bind = parseBind(options)
    local opts = {
        options = options,
        source = source(qwinid, qlist:sign():list(), delimiter),
        ['sink*'] = function(lines)
            return handler(qwinid, lines)
        end,
        window = {
            width = api.nvim_win_get_width(qwinid),
            height = api.nvim_win_get_height(qwinid) + 1,
            xoffset = 0,
            yoffset = 0,
            border = 'none'
        }
    }

    local tmpfile = fn.tempname()
    vim.list_extend(opts.options, {'--preview-window', 0, '--preview', 'echo {1} >> ' .. fn.shellescape(tmpfile)})
    local releaseCallback = watchFile(qwinid, tmpfile)
    M.postHandle = function()
        releaseCallback()
        M.postHandle = nil
    end
    phandler.keepPreview()

    api.nvim_create_autocmd('FileType', {
        group = group,
        pattern = 'fzf',
        once = true,
        callback = function() M.preHandle(qwinid, size, bind) end
    })

    fn['fzf#run'](fn['fzf#wrap'](opts))
end

local function init()
    if #api.nvim_list_uis() == 0 then
        headless = {}
        return
    end
    assert(vim.g.loaded_fzf or fn.exists('*fzf#run') == 1,
        'fzf#run function not found. You also need Vim plugin from the main fzf repository')
    local exec = fn['fzf#exec']
    exec('0.56.3')
    -- fzf#exec reuses its cached version check; the second argument disables
    -- installation prompts for optional capabilities.
    if pcall(exec, '0.58.0', 1) then
        defaultOpts = {'--style', 'default', '--delimiter', '|'}
    else
        defaultOpts = {'--delimiter', [[\|]]}
    end

    if pcall(exec, '0.66.0', 1) then
        vim.list_extend(defaultOpts, {'--gutter', ' '})
    end

    config = require('bqf.config')

    local fzfConf = config.filter.fzf
    ---@cast fzfConf BqfConfigFilterFzf
    actionFor, extraOpts = fzfConf.action_for, fzfConf.extra_opts
    validate('action_for', actionFor, 'table')
    validate('extra_opts', extraOpts, 'table')

    filterActions(actionFor)

    phandler = require('bqf.preview.handler')
    qhandler = require('bqf.qfwin.handler')
    base = require('bqf.filter.base')
    qfs = require('bqf.qfwin.session')
    isWindows = utils.isWindows()
    group = api.nvim_create_augroup('BqfFilterFzf', {clear = true})
end

init()

return M
