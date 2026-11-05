local validate = require('bqf.compat').validate
local uv = vim.uv

---@class BqfThrottle
---@field timer uv.uv_timer_t?
---@field fn function
---@field pendingArgs? table
---@field limit number
---@field leading? boolean
---@field trailing? boolean
---@overload fun(fn: function, limit: number, noLeading?: boolean, noTrailing?: boolean): BqfThrottle
local Throttle = {}

---
---@param fn function
---@param limit number
---@param noLeading? boolean
---@param noTrailing? boolean
---@return BqfThrottle
function Throttle:new(fn, limit, noLeading, noTrailing)
    validate('fn', fn, 'function')
    validate('limit', limit, 'number')
    validate('noLeading', noLeading, 'boolean', true)
    validate('noTrailing', noTrailing, 'boolean', true)
    assert(not (noLeading and noTrailing),
        [[The values of noLeading and noTrailing can't be all true]])
    local o = setmetatable({}, self)
    o.timer = nil
    o.fn = vim.schedule_wrap(fn)
    o.pendingArgs = nil
    o.limit = limit
    o.leading = not noLeading
    o.trailing = not noTrailing
    return o
end

function Throttle:call(...)
    local timer = self.timer
    if not timer then
        ---@type uv.uv_timer_t
        timer = uv.new_timer()
        self.timer = timer
        local limit = self.limit
        timer:start(limit, 0, function()
            if self.pendingArgs then
                self.fn(unpack(self.pendingArgs))
            end
            self:cancel()
        end)
        if self.leading then
            self.fn(...)
        else
            self.pendingArgs = {...}
        end
    else
        if self.trailing then
            self.pendingArgs = {...}
        end
    end
end

function Throttle:cancel()
    local timer = self.timer
    if timer then
        -- Unreferenced timers still need to be closed.
        if not timer:is_closing() then
            timer:close()
        end
    end
    self.timer = nil
    self.pendingArgs = nil
end

Throttle.__index = Throttle
Throttle.__call = Throttle.call

return setmetatable(Throttle, {
    __call = Throttle.new
})
