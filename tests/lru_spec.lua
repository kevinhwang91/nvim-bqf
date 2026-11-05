local LRU = require('bqf.struct.lru')

local function keys(cache)
    local result = {}
    for id in cache:pairs() do
        result[#result + 1] = id
        assert(#result <= cache.size, 'cache iteration contains a cycle')
    end
    T.eq(cache.size, #result)
    return result
end

T.test('reverse iteration terminates and supports removing the current entry', function()
    for _, count in ipairs({0, 1, 3}) do
        local cache = LRU:new(3)
        for id = 1, count do
            cache:set(id, 'value' .. id)
        end
        local iterator = cache:pairs(true)
        for id = 1, count do
            T.eq({id, 'value' .. id}, {iterator()})
        end
        T.eq({}, {iterator()})
        T.eq({}, {iterator()})
        iterator = cache:pairs(true)
        for id = 1, count do
            T.eq({id, 'value' .. id}, {iterator()})
            cache:set(id, nil)
        end
        T.eq({}, {iterator()})
        T.eq(0, cache.size)
    end
end)

T.test('default capacity retains the 15 most recent entries', function()
    local cache = LRU:new()
    T.eq({}, {cache:first()})
    T.eq({}, {cache:last()})
    for id = 1, 16 do T.eq(nil, cache:set(id, id)) end
    T.eq(15, cache.size)
    T.eq(nil, cache:get(1))
    local expected = {}
    for id = 16, 2, -1 do expected[#expected + 1] = id end
    T.eq(expected, keys(cache))
end)

T.test('a single-entry cache supports eviction, deletion and reinsertion', function()
    local cache = LRU:new(1)
    cache:set('first', 'one')
    cache:set('second', 'two')
    T.eq(nil, cache:get('first'))
    T.eq({'second', 'two'}, {cache:last()})
    T.eq('two', cache:set('second', nil))
    T.eq({}, keys(cache))
    cache:set('third', 'three')
    T.eq({'third'}, keys(cache))
end)

T.test('get and last promote entries while first and missing reads preserve order', function()
    local cache = LRU:new(3)
    for id = 1, 3 do cache:set(id, 'value' .. id) end
    T.eq({3, 'value3'}, {cache:first()})
    T.eq(nil, cache:get('missing'))
    T.eq({3, 2, 1}, keys(cache))
    T.eq('value2', cache:get(2))
    T.eq({2, 3, 1}, keys(cache))
    T.eq({1, 'value1'}, {cache:last()})
    T.eq({1, 2, 3}, keys(cache))
end)

T.test('replacement returns the previous value and nil or false deletes it', function()
    local cache = LRU:new(3)
    cache:set('a', 0)
    cache:set('b', '')
    T.eq(0, cache:set('a', 'replacement'))
    T.eq({'a', 'b'}, keys(cache))
    T.eq('', cache:set('b', false))
    T.eq('replacement', cache:set('a', nil))
    T.eq(nil, cache:set('missing', false))
    T.eq({}, keys(cache))
end)

T.test('iteration allows deleting its current entry while shrinking the cache', function()
    local cache = LRU:new(6)
    for id = 1, 6 do cache:set(id, id) end
    local visited = {}
    for id in cache:pairs() do
        visited[#visited + 1] = id
        if id <= 3 then
            cache:set(id, nil)
        end
    end
    T.eq({6, 5, 4, 3, 2, 1}, visited)
    T.eq({6, 5, 4}, keys(cache))
    for id in cache:pairs() do cache:set(id, nil) end
    T.eq({}, keys(cache))
    cache:set('again', 'value')
    T.eq({'again'}, keys(cache))
end)

T.test('mixed operations agree with an independent bounded recency list', function()
    local seed = 17
    local function random(limit)
        seed = seed * 16807 % 2147483647
        return seed % limit + 1
    end
    for _, limit in ipairs({1, 2, 5, 15}) do
        local cache, order, values = LRU:new(limit), {}, {}
        local function remove(id)
            for i, entry in ipairs(order) do
                if entry == id then
                    table.remove(order, i)
                    break
                end
            end
        end
        for step = 1, 600 do
            local id, action = random(20), random(5)
            if id > 10 then
                id = 'key' .. id
            end
            if action <= 2 then
                local value = action == 1 and step or nil
                T.eq(values[id], cache:set(id, value))
                remove(id)
                values[id] = value
                if value then
                    table.insert(order, 1, id)
                end
                if #order > limit then
                    values[table.remove(order)] = nil
                end
            elseif action == 3 then
                T.eq(values[id], cache:get(id))
                if values[id] then
                    remove(id)
                    table.insert(order, 1, id)
                end
            elseif action == 4 then
                local first = order[1]
                T.eq(first and {first, values[first]} or {}, {cache:first()})
            else
                local last = order[#order]
                T.eq(last and {last, values[last]} or {}, {cache:last()})
                if last then
                    remove(last)
                    table.insert(order, 1, last)
                end
            end
            T.eq(order, keys(cache))
        end
    end
end)
