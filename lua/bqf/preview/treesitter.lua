---@class BqfPreviewTreesitter
local M = {}
local api = vim.api
local ts = vim.treesitter
local uv = vim.uv
local cache = require('bqf.struct.lru'):new(48)
local bindings = {}
local dispatchers = setmetatable({}, {__mode = 'k'})
local moduleRuntime = {}

local function optional(name)
    local module = package.loaded[name]
    if module then
        return module
    end
    if moduleRuntime[name] ~= vim.o.runtimepath then
        moduleRuntime[name] = vim.o.runtimepath
        local ok, value = pcall(require, name)
        if ok then
            return value
        end
    end
end

local function language(filetype)
    local parsers = optional('nvim-treesitter.parsers')
    if parsers and parsers.ft_to_lang then
        return parsers.ft_to_lang(filetype)
    end
    return ts.language.get_lang(filetype) or filetype:match('^[^.]+')
end

local function enabled(lang, source)
    local configs = optional('nvim-treesitter.configs')
    if configs and configs.is_enabled then
        return not not configs.is_enabled('highlight', lang, source)
    end
    local ok, query = pcall(ts.query.get, lang, 'highlights')
    return ok and query ~= nil
end

-- One dispatcher per parser/event, rather than one permanent native callback per
-- preview. Weak listeners also allow an abandoned preview view to be collected.
local function register(parser, callbacks, recursive, nativeRegister)
    local state = dispatchers[parser]
    if not state then
        state = {}
        dispatchers[parser] = state
    end
    local key = recursive and 'recursive' or 'direct'
    local group = state[key]
    if not group then
        group = {listeners = setmetatable({}, {__mode = 'k'}), installed = {}}
        state[key] = group
    end
    group.listeners[callbacks] = true
    local pending = {}
    for name in pairs(callbacks) do
        if not group.installed[name] then
            group.installed[name] = true
            pending[name] = function(...)
                for listener in pairs(group.listeners) do
                    if listener[name] then
                        listener[name](...)
                    end
                end
            end
        end
    end
    if next(pending) then
        nativeRegister(parser, pending, recursive)
    end
    return group
end

local function detach(bufnr)
    local binding = bindings[bufnr]
    if not binding then
        return
    end
    bindings[bufnr] = nil
    for _, unregister in ipairs(binding.unregisterCallbacks) do
        unregister()
    end
    return binding
end

---@param bufnr? number
function M.stop(bufnr)
    if not bufnr then
        return
    end
    local binding = detach(bufnr)
    if not binding then
        return
    end
    if api.nvim_buf_is_valid(bufnr) and ts.highlighter.active[bufnr] == binding.highlighter then
        ts.stop(bufnr)
    end
end

---@param bufnr number
function M.disableActive(bufnr)
    detach(bufnr)
    if ts.highlighter.active[bufnr] then
        ts.highlighter.active[bufnr] = nil
    end
end

local function highlight(parser, source, target)
    M.stop(target)
    local binding = {source = source, unregisterCallbacks = {}}
    bindings[target] = binding
    -- Keep the original parser binding, including preview-buffer parser caches.
    -- Scope both temporary overrides to construction and restore them on errors.
    local originalSource = parser:source()
    local originalRegister = rawget(parser, 'register_cbs')
    local nativeRegister = parser.register_cbs
    parser._source = target
    parser.register_cbs = function(_, callbacks, recursive)
        local routed = {}
        for name, callback in pairs(callbacks) do
            if name == 'on_bytes' then
                routed[name] = function(_, ...) return callback(target, ...) end
            else
                routed[name] = callback
            end
        end
        local group = register(parser, routed, recursive, nativeRegister)
        local function unregister()
            group.listeners[routed] = nil
        end
        binding.unregisterCallbacks[#binding.unregisterCallbacks + 1] = unregister
        return unregister
    end
    local ok, highlighter = pcall(ts.highlighter.new, parser)
    parser._source = originalSource
    parser.register_cbs = originalRegister
    if ok then
        binding.highlighter = highlighter
    else
        binding.highlighter = ts.highlighter.active[target]
        M.stop(target)
    end
    return ok
end

local function sameFile(first, second)
    if not first or not second then
        return first == second
    end
    return first.dev == second.dev and first.ino == second.ino and first.size == second.size
        and first.mtime.sec == second.mtime.sec and first.mtime.nsec == second.mtime.nsec
        and first.ctime.sec == second.ctime.sec and first.ctime.nsec == second.ctime.nsec
end

local function cached(source, target, lang)
    local entry = cache:get(source)
    if not entry then
        return
    end
    if not api.nvim_buf_is_valid(source) or not api.nvim_buf_is_valid(target)
        or entry.parser:source() ~= target or entry.name ~= api.nvim_buf_get_name(source)
        or lang and entry.parser:lang() ~= lang then
        cache:set(source, nil)
        return
    end
    local stat = uv.fs_stat(entry.name)
    if not sameFile(entry.stat, stat) then
        entry.parser:invalidate(true)
        entry.stat = stat
    end
    return entry.parser
end

---@param source number
---@param target number
---@param loaded? boolean
---@return boolean
function M.tryAttach(source, target, loaded)
    if loaded == nil then
        loaded = api.nvim_buf_is_loaded(source)
    end
    local parser
    if loaded then
        cache:set(source, nil)
        local ok, value = pcall(ts.get_parser, source, language(vim.bo[source].filetype))
        if ok then
            parser = value
        end
    else
        local filetype = api.nvim_buf_is_valid(source) and vim.bo[source].filetype or ''
        parser = cached(source, target, filetype ~= '' and language(filetype) or nil)
    end
    return parser ~= nil and enabled(parser:lang(), source) and highlight(parser, source, target)
end

---@param source number
---@param target number
---@param filetype string
---@return boolean
function M.attach(source, target, filetype)
    local lang = language(filetype)
    if not lang or lang == '' or not enabled(lang, source) then
        return false
    end
    local ok, parser
    if api.nvim_buf_is_loaded(source) then
        cache:set(source, nil)
        ok, parser = pcall(ts.get_parser, source, lang)
    else
        parser = cached(source, target, lang)
        if parser then
            ok = true
        else
            ok, parser = pcall(ts.get_parser, target, lang)
            if ok and parser then
                local name = api.nvim_buf_get_name(source)
                cache:set(source, {
                    parser = parser,
                    name = name,
                    stat = uv.fs_stat(name)
                })
            end
        end
    end
    return ok == true and parser ~= nil and highlight(parser, source, target)
end

function M.shrinkCache()
    local remaining = 12
    for source in cache:pairs() do
        if remaining == 0 or not api.nvim_buf_is_valid(source) or api.nvim_buf_is_loaded(source) then
            cache:set(source, nil)
        else
            remaining = remaining - 1
        end
    end
end

api.nvim_create_autocmd('BufWipeout', {
    group = api.nvim_create_augroup('BqfTreesitter', {clear = true}),
    callback = function(event)
        cache:set(event.buf, nil)
        M.stop(event.buf)
        for target, binding in pairs(bindings) do
            if binding.source == event.buf then
                M.stop(target)
            end
        end
    end,
})

return M
