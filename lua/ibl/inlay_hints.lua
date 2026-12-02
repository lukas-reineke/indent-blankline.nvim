local M = {}

--- Returns the namespaces Neovim draws inlay hints in
---
--- Neovim 0.12 uses one namespace for all LSP clients, newer versions use one namespace per client.
--- The per client namespaces are created when a client attaches, so this has to be checked every time.
---@return integer[]
M.get_namespaces = function()
    local namespaces = {}
    for name, id in pairs(vim.api.nvim_get_namespaces()) do
        if name == "nvim.lsp.inlayhint" or vim.startswith(name, "nvim.lsp.inlay_hint:") then
            table.insert(namespaces, id)
        end
    end
    return namespaces
end

---@type function?
local handler = nil

--- The rows of every buffer that has inlay hints highlighted by indent-blankline
---
---@type table<number, table<number, boolean>>
local buffer_state = {}

local uv = vim.uv or vim.loop
local inlay_hint_timer = uv.new_timer()

---@param bufnr number
---@param row number
---@param col number
---@param hl string|string[]
---@param hl_empty string
local set_extmark = function(bufnr, row, col, hl, hl_empty)
    if not vim.api.nvim_buf_is_loaded(bufnr) then
        return
    end
    for _, inlayhint_namespace in ipairs(M.get_namespaces()) do
        local inlayhint_extmarks = vim.api.nvim_buf_get_extmarks(
            bufnr,
            inlayhint_namespace,
            { row, col },
            { row, -1 },
            { details = true, hl_name = false, type = "virt_text" }
        )

        vim.api.nvim_buf_clear_namespace(bufnr, inlayhint_namespace, row, row + 1)
        for _, inlay in ipairs(inlayhint_extmarks or {}) do
            local _, inlay_row, inlay_col, inlay_opt = unpack(inlay)
            for _, virt_text in ipairs(inlay_opt.virt_text) do
                if vim.trim(virt_text[1]) == "" then
                    virt_text[2] = hl_empty
                else
                    virt_text[2] = hl
                end
            end
            inlay_opt.ns_id = nil
            pcall(vim.api.nvim_buf_set_extmark, bufnr, inlayhint_namespace, inlay_row, inlay_col, inlay_opt)
        end
    end
end

M.setup = function()
    if not handler then
        handler = vim.lsp.handlers["textDocument/inlayHint"]

        vim.lsp.handlers["textDocument/inlayHint"] = function(err, result, ctx)
            local response
            if handler then
                response = handler(err, result, ctx)
            end

            if inlay_hint_timer then
                inlay_hint_timer:start(
                    0, -- refresh after the next nvim__redraw
                    0,
                    vim.schedule_wrap(function()
                        require("ibl").debounced_refresh(ctx.bufnr)
                    end)
                )
            end
            return response
        end
    end
end

M.clear = function()
    if handler then
        vim.lsp.handlers["textDocument/inlayHint"] = handler
        handler = nil
    end
    for bufnr, _ in pairs(buffer_state) do
        M.clear_buffer(bufnr)
    end
end

---@param bufnr number
M.clear_buffer = function(bufnr)
    for row, _ in pairs(buffer_state[bufnr] or {}) do
        pcall(set_extmark, bufnr, row, 0, "LspInlayHint", "")
    end

    buffer_state[bufnr] = nil
end

--- Forgets a buffer without touching its extmarks
---
--- Used for buffers that are gone, where restoring the inlay hints is pointless
---@param bufnr number
M.clear_buffer_state = function(bufnr)
    buffer_state[bufnr] = nil
end

---@param bufnr number
---@param row number
---@param col number
---@param hl string
---@param hl_empty string
M.set = function(bufnr, row, col, hl, hl_empty)
    if not buffer_state[bufnr] then
        buffer_state[bufnr] = {}
    end
    buffer_state[bufnr][row] = true

    set_extmark(bufnr, row, col, { "LspInlayHint", hl }, hl_empty)
end

return M
