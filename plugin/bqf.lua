if vim.g.loaded_bqf ~= nil then
    return
end

vim.g.loaded_bqf = 1

vim.api.nvim_create_user_command('BqfAutoToggle', function()
    require('bqf').toggleAuto()
end, {})

-- A FileType loader may add us after ftplugins ran. Let its setup() finish first.
if vim.bo.buftype == 'quickfix' and vim.bo.filetype == 'qf' then
    local winid, bufnr = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
    vim.schedule(function()
        if vim.api.nvim_win_is_valid(winid)
            and vim.api.nvim_win_get_buf(winid) == bufnr
            and vim.bo[bufnr].buftype == 'quickfix'
            and vim.bo[bufnr].filetype == 'qf'
            and vim.w[winid].bqf_enabled == nil then
            vim.api.nvim_win_call(winid, function()
                require('bqf').bootstrap()
            end)
        end
    end)
end
