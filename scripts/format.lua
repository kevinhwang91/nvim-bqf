local api = vim.api
local clientId
local changed = 0
local check = arg[1] == 'format-check'

local ok, err = xpcall(function()
    assert(check or arg[1] == 'format', 'expected format or format-check')
    local root = vim.fn.getcwd()
    local initialized, exited = false, false
    clientId = assert(vim.lsp.start({
        name = 'bqf-format',
        cmd = {arg[2], '--logpath=' .. arg[3] .. '/logs', '--metapath=' .. arg[3] .. '/meta'},
        root_dir = root,
        on_init = function(client)
            -- This batch client only formats; avoid background highlight requests.
            client.server_capabilities.semanticTokensProvider = nil
            initialized = true
        end,
        on_exit = function() exited = true end,
    }), 'could not start Lua Language Server')
    assert(vim.wait(15000, function() return initialized or exited end, 10) and initialized,
        'Lua Language Server failed to initialize')
    local client = assert(vim.lsp.get_client_by_id(clientId))
    assert(client.server_capabilities.documentFormattingProvider, 'LuaLS formatter is unavailable')

    local files = vim.system({'git', 'ls-files', '-z', '--cached', '--others',
        '--exclude-standard', '--', '*.lua'}):wait()
    assert(files.code == 0, files.stderr)
    local paths = vim.split(files.stdout or '', '\0', {plain = true, trimempty = true})
    for _, path in ipairs(paths) do
        local buf = vim.fn.bufadd(root .. '/' .. path)
        vim.fn.bufload(buf)
        vim.bo[buf].filetype = 'lua'
        assert(vim.lsp.buf_attach_client(buf, clientId), 'could not attach formatter: ' .. path)
        local responses, requestError = vim.lsp.buf_request_sync(buf, 'textDocument/formatting', {
            textDocument = vim.lsp.util.make_text_document_params(buf),
            -- LuaLS uses .editorconfig when client indentation overrides are absent.
            options = vim.empty_dict(),
        }, 15000)
        assert(responses, requestError)
        local response = assert(responses[clientId], 'no formatter response: ' .. path)
        local responseError = rawget(response, 'err') or rawget(response, 'error')
        assert(not responseError, vim.inspect(responseError))
        if response.result then
            vim.lsp.util.apply_text_edits(response.result, buf, client.offset_encoding)
        end
        if vim.bo[buf].modified then
            changed = changed + 1
            print(path)
            if not check then
                api.nvim_buf_call(buf, function()
                    vim.cmd.write({mods = {noautocmd = true, silent = true}})
                end)
            end
        end
        api.nvim_buf_delete(buf, {force = true})
    end
    print(('%d Lua files checked; %d %s'):format(#paths, changed,
        check and 'need formatting' or 'formatted'))
end, debug.traceback)

if clientId then
    local client = vim.lsp.get_client_by_id(clientId)
    if client then
        client:stop(true)
    end
end
if not ok then
    io.stderr:write(err .. '\n')
end
if not ok or check and changed > 0 then
    vim.cmd.cquit()
else
    vim.cmd.quitall({bang = true})
end
