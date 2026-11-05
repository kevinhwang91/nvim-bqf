local validate = require('bqf.compat').validate
local bufOpts = require('bqf.compat').bufOpts
---@class BqfKeyMap
local M = {}
local api = vim.api

local config = require('bqf.config')

local funcMap
local mappings = {}

local actionFuncref = {
    ptogglemode = {
        mode = 'n',
        module = 'preview.handler',
        method = 'toggleMode',
        args = {},
        desc = 'Toggle preview window between normal and max size',
    },
    ptoggleitem = {
        mode = 'n',
        module = 'preview.handler',
        method = 'toggleWindow',
        args = {},
        desc = 'Toggle preview for a quickfix list item',
    },
    ptoggleauto = {
        mode = 'n',
        module = 'preview.handler',
        method = 'toggle',
        args = {},
        desc = 'Toggle auto-preview when cursor moves',
    },
    pscrollup = {
        mode = 'n',
        module = 'preview.handler',
        method = 'scroll',
        args = {-1},
        desc = 'Scroll up half-page in preview window',
    },
    pscrolldown = {
        mode = 'n',
        module = 'preview.handler',
        method = 'scroll',
        args = {1},
        desc = 'Scroll down half-page in preview window',
    },
    pscrollorig = {
        mode = 'n',
        module = 'preview.handler',
        method = 'scroll',
        args = {0},
        desc = 'Scroll back to original position in preview window',
    },
    open = {mode = 'n', module = 'qfwin.handler', method = 'open', args = {false}, desc = 'Open the item under the cursor'},
    openc = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'open',
        args = {true},
        desc = 'Open the item, and close quickfix window',
    },
    drop = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'open',
        args = {true, 'drop'},
        desc = 'Use `drop` to open the item, and close quickfix window',
    },
    split = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'open',
        args = {true, 'split'},
        desc = 'Open the item in horizontal split',
    },
    vsplit = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'open',
        args = {true, 'vsplit'},
        desc = 'Open the item in vertical split',
    },
    tab = {mode = 'n', module = 'qfwin.handler', method = 'tabedit', args = {false}, desc = 'Open the item in a new tab'},
    tabb = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'tabedit',
        args = {true},
        desc = 'Open the item in a new tab, but stay in quickfix window',
    },
    tabc = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'open',
        args = {true, 'tabedit'},
        desc = 'Open the item in a new tab, and close quickfix window',
    },
    tabdrop = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'open',
        args = {true, 'tab drop'},
        desc = 'Use `tab drop` to open the item, and close quickfix window',
    },
    prevfile = {
        mode = '',
        module = 'qfwin.handler',
        method = 'navFile',
        args = {false},
        desc = 'Go to previous file under the cursor in quickfix window',
    },
    nextfile = {
        mode = '',
        module = 'qfwin.handler',
        method = 'navFile',
        args = {true},
        desc = 'Go to next file under the cursor in quickfix window',
    },
    prevhist = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'navHistory',
        args = {false},
        desc = 'Cycle to next quickfix list in quickfix window',
    },
    nexthist = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'navHistory',
        args = {true},
        desc = 'Cycle to previous quickfix list in quickfix window',
    },
    lastleave = {
        mode = '',
        module = 'qfwin.handler',
        method = 'restoreWinView',
        args = {},
        desc = 'Go to last selected item in quickfix window',
    },
    stoggleup = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'signToggle',
        args = {-1},
        desc = 'Toggle sign and move cursor up',
    },
    stoggledown = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'signToggle',
        args = {1},
        desc = 'Toggle sign and move cursor down',
    },
    stogglevm = {
        mode = 'x',
        module = 'qfwin.handler',
        method = 'signVMToggle',
        args = {},
        desc = 'Toggle multiple signs in visual mode',
    },
    stogglebuf = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'signToggleBuf',
        args = {},
        desc = 'Toggle signs for same buffers under the cursor',
    },
    sclear = {
        mode = 'n',
        module = 'qfwin.handler',
        method = 'signClear',
        args = {},
        desc = 'Clear the signs in current quickfix list',
    },
    filter = {mode = 'n', module = 'filter.base', method = 'run', args = {}, desc = 'Create new list for signed items'},
    filterr = {mode = 'n', module = 'filter.base', method = 'run', args = {true}, desc = 'Create new list for non-signed items',},
    fzffilter = {mode = 'n', module = 'filter.fzf', method = 'run', args = {}, desc = 'Enter fzf mode'},
}

---@param mode string
---@param lhs string
---@param rhs string|function
---@param opts? vim.keymap.set.Opts
function M.set(mode, lhs, rhs, opts)
    opts = vim.tbl_extend('force', {buf = api.nvim_get_current_buf(), nowait = true}, opts or {})
    local bufnr = opts.buf == 0 and api.nvim_get_current_buf() or opts.buf
    vim.keymap.set(mode, lhs, rhs, bufOpts(opts))
    mappings[bufnr] = mappings[bufnr] or {}
    -- An empty mode installs mappings in Normal, Visual, Select and Operator modes.
    local modes = mode == '' and {'n', 'x', 's', 'o'} or {mode}
    local raw = api.nvim_replace_termcodes(lhs, true, true, true)
    for _, m in ipairs(modes) do
        mappings[bufnr][m] = mappings[bufnr][m] or {}
        mappings[bufnr][m][raw] = rhs
    end
end

function M.initialize()
    for action, keymap in pairs(funcMap) do
        local tblFunc = actionFuncref[action]
        if tblFunc and not vim.tbl_isempty(tblFunc) and keymap ~= '' then
            M.set(
                tblFunc.mode,
                keymap,
                function()
                    require('bqf.' .. tblFunc.module)[tblFunc.method](unpack(tblFunc.args))
                end,
                {desc = tblFunc.desc}
            )
        end
    end
    M.set(
        'n',
        '<2-LeftMouse>',
        '<CR>',
        {desc = 'Open the item under the cursor', remap = true}
    )
end

---
---@param bufnr? number
function M.dispose(bufnr)
    bufnr = bufnr and bufnr ~= 0 and bufnr or api.nvim_get_current_buf()
    for mode, owned in pairs(mappings[bufnr] or {}) do
        for _, map in ipairs(api.nvim_buf_get_keymap(bufnr, mode)) do
            local rhs = owned[map.lhsraw] or owned[map.lhsrawalt]
            if rhs and (map.callback == rhs or map.rhs == rhs) then
                vim.keymap.del(mode, map.lhs, bufOpts({buf = bufnr}))
            end
        end
    end
    mappings[bufnr] = nil
end

api.nvim_create_autocmd('BufWipeout', {
    group = api.nvim_create_augroup('BqfKeymap', {clear = true}),
    callback = function(event) mappings[event.buf] = nil end
})

local function init()
    funcMap = config.func_map
    validate('funcMap', funcMap, 'table')
end

init()

return M
