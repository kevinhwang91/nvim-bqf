local M = {}
local api = vim.api
local has011 = vim.fn.has('nvim-0.11') == 1
local shortBufferKey = vim.fn.has('nvim-0.12.6') == 1

---@param name string
---@param value any
---@param validator string|function
---@param optional? boolean|string
function M.validate(name, value, validator, optional)
    if has011 then
        vim.validate(name, value, validator, optional)
    else
        vim.validate({[name] = {value, validator, optional}})
    end
end

-- Keep the new spelling at call sites; 0.10/0.11 and early 0.12 use "buffer".
---@generic T: table
---@param opts T
---@return T
function M.bufOpts(opts)
    if not shortBufferKey then
        local bufferOpts = opts --[[@as table]]
        bufferOpts.buffer, bufferOpts.buf = bufferOpts.buf, nil
    end
    return opts
end

---@param bufnr number
function M.openTab(bufnr)
    if api.nvim_open_tabpage then
        api.nvim_open_tabpage(bufnr, true, {})
    else
        -- sbuffer accepts a buffer number, including unnamed and modified buffers.
        -- Its switchbuf handling must not turn a new-tab action into window reuse.
        local switchbuf = vim.o.switchbuf
        vim.cmd.setglobal({'switchbuf=', mods = {noautocmd = true}})
        local ok, err = pcall(vim.cmd.sbuffer, {bufnr, mods = {tab = vim.fn.tabpagenr()}})
        vim.cmd.setglobal({'switchbuf=' .. switchbuf, mods = {noautocmd = true}})
        if not ok then
            error(err, 0)
        end
    end
end

---@param message string
function M.echoError(message)
    if has011 then
        api.nvim_echo({{message, 'ErrorMsg'}}, true, {err = true})
    else
        api.nvim_echo({{message, 'ErrorMsg'}}, true, {})
        vim.v.errmsg = message
    end
end

return M
