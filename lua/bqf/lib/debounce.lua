local validate = require('bqf.compat').validate
local uv = vim.uv

---@class BqfDebounce
---@field timer uv.uv_timer_t?
---@field fn function
---@field args table
---@field wait number
---@field leading? boolean
---@overload fun(fn: function, wait: number, leading?: boolean): BqfDebounce
local Debounce = {}

---
---@param fn function
---@param wait number
---@param leading? boolean
---@return BqfDebounce
function Debounce:new(fn, wait, leading)
    validate('fn', fn, 'function')
    validate('wait', wait, 'number')
    validate('leading', leading, 'boolean', true)
    local o = setmetatable({}, self)
    o.timer = nil
    o.fn = vim.schedule_wrap(fn)
    o.args = nil
    o.wait = wait
    o.leading = leading
    return o
end

function Debounce:call(...)
    local timer = self.timer
    self.args = {...}
    if not timer then
        ---@type uv.uv_timer_t
        timer = uv.new_timer()
        self.timer = timer
        local wait = self.wait
        timer:start(wait, wait, self.leading and function()
            self:cancel()
        end or function()
            self:flush()
        end)
        if self.leading then
            self.fn(...)
        end
    else
        timer:again()
    end
end

function Debounce:cancel()
    local timer = self.timer
    if timer then
        -- Unreferenced timers still need to be closed.
        if not timer:is_closing() then
            timer:stop()
            timer:close()
        end
        self.timer = nil
    end
end

function Debounce:flush()
    if self.timer then
        self:cancel()
        self.fn(unpack(self.args))
    end
end

Debounce.__index = Debounce
Debounce.__call = Debounce.call

return setmetatable(Debounce, {
    __call = Debounce.new
})
