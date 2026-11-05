local debounce = require('bqf.lib.debounce')
local throttle = require('bqf.lib.throttle')

T.test('trailing debounce keeps the latest arguments and flushes once', function()
    local calls = {}
    local object = debounce(function(...) calls[#calls + 1] = {...} end, 10)
    object('first')
    object('last', false, 3)
    T.wait(function() return #calls == 1 and object.timer == nil end)
    T.eq({{'last', false, 3}}, calls)
    object('flush')
    object:flush()
    object:flush()
    T.wait(function() return #calls == 2 end)
    T.eq({{'last', false, 3}, {'flush'}}, calls)
end)

T.test('leading debounce suppresses repeated calls and resets after its delay', function()
    local calls = {}
    local object = debounce(function(value) calls[#calls + 1] = value end, 10, true)
    object('first')
    object('suppressed')
    T.wait(function() return #calls == 1 and object.timer == nil end)
    T.eq({'first'}, calls)
    object('again')
    object:cancel()
    object:cancel()
    T.wait(function() return #calls == 2 end)
    T.eq({'first', 'again'}, calls)
end)

for _, case in ipairs({
    {name = 'leading and trailing', expected = {'first', 'last'}},
    {name = 'trailing only',        noLeading = true,            expected = {'last'}},
    {name = 'leading only',         noTrailing = true,           expected = {'first'}},
}) do
    T.test('throttle preserves ' .. case.name .. ' calls and latest arguments', function()
        local calls = {}
        local object = throttle(function(value) calls[#calls + 1] = value end,
            10, case.noLeading, case.noTrailing)
        object('first')
        object('middle')
        object('last')
        T.wait(function() return #calls == #case.expected and object.timer == nil end)
        T.eq(case.expected, calls)
        object:cancel()
        object:cancel()
    end)
end

T.test('cancellation tolerates timers already closing', function()
    for _, factory in ipairs({debounce, throttle}) do
        local object = factory(function() end, 1000)
        object()
        object.timer:close()
        object:cancel()
        object:cancel()
        T.eq(nil, object.timer)
    end
end)

for _, name in ipairs({'debounce', 'throttle'}) do
    T.test(name .. ' cancellation releases unreferenced timers', function()
        local calls = 0
        local factory = require('bqf.lib.' .. name)
        local object = factory(function() calls = calls + 1 end, 1000, name == 'throttle')
        object()
        local timer = object.timer
        timer:unref()
        object:cancel()
        object:cancel()
        local active, closing = timer:is_active(), timer:is_closing()
        -- Release a leaked baseline handle before asserting, so failures stay isolated.
        if not closing then
            timer:close()
        end
        T.eq(false, active)
        T.eq(true, closing)
        T.eq(nil, object.timer)
        T.eq(0, calls)
    end)
end
