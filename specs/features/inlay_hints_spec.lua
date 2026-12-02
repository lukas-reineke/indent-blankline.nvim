assert = require "luassert"
local inlay_hints = require "ibl.inlay_hints"

---@param fn function
---@return number
local count_rows = function(fn)
    local rows = {}
    local get_extmarks = vim.api.nvim_buf_get_extmarks
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.api.nvim_buf_get_extmarks = function(bufnr, ns, start, ...)
        rows[start[1]] = true
        return get_extmarks(bufnr, ns, start, ...)
    end

    local ok, err = pcall(fn)

    vim.api.nvim_buf_get_extmarks = get_extmarks
    assert(ok, err)

    return vim.tbl_count(rows)
end

describe("inlay_hints", function()
    local bufnr

    before_each(function()
        vim.api.nvim_create_namespace "nvim.lsp.inlay_hint:1"
        bufnr = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "    foo", "    bar", "    baz" })
    end)

    after_each(function()
        inlay_hints.clear_buffer(bufnr)
        vim.api.nvim_buf_delete(bufnr, { force = true })
    end)

    it("remembers every row only once", function()
        for _ = 1, 50 do
            inlay_hints.set(bufnr, 0, 0, "Error", "Error")
        end

        assert.are.equal(
            1,
            count_rows(function()
                inlay_hints.clear_buffer(bufnr)
            end)
        )
    end)

    it("remembers all rows that are set", function()
        inlay_hints.set(bufnr, 0, 0, "Error", "Error")
        inlay_hints.set(bufnr, 1, 0, "Error", "Error")
        inlay_hints.set(bufnr, 2, 0, "Error", "Error")

        assert.are.equal(
            3,
            count_rows(function()
                inlay_hints.clear_buffer(bufnr)
            end)
        )
    end)

    it("forgets a buffer without touching its extmarks", function()
        inlay_hints.set(bufnr, 0, 0, "Error", "Error")

        inlay_hints.clear_buffer_state(bufnr)

        assert.are.equal(
            0,
            count_rows(function()
                inlay_hints.clear_buffer(bufnr)
            end)
        )
    end)
end)

describe("inlay_hints namespaces", function()
    local bufnr

    ---@param name string
    ---@param col number
    ---@return number namespace
    local add_hint = function(name, col)
        local ns = vim.api.nvim_create_namespace(name)
        vim.api.nvim_buf_set_extmark(bufnr, ns, 0, col, {
            virt_text = { { "hint:", "LspInlayHint" }, { " " } },
            virt_text_pos = "inline",
        })
        return ns
    end

    ---@param ns number
    ---@return table
    local get_hl = function(ns)
        local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
        assert.are.equal(1, #marks)
        local virt_text = assert(marks[1][4].virt_text)
        return { virt_text[1][2], virt_text[2][2] }
    end

    before_each(function()
        bufnr = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "    foo(bar)" })
    end)

    after_each(function()
        inlay_hints.clear_buffer(bufnr)
        vim.api.nvim_buf_delete(bufnr, { force = true })
    end)

    it("highlights inlay hints in the shared namespace of Neovim 0.12", function()
        local ns = add_hint("nvim.lsp.inlayhint", 8)

        inlay_hints.set(bufnr, 0, 4, "Error", "Search")

        assert.are.same({ { "LspInlayHint", "Error" }, "Search" }, get_hl(ns))
    end)

    it("highlights inlay hints in the namespaces of every LSP client", function()
        local ns1 = add_hint("nvim.lsp.inlay_hint:1", 8)
        local ns2 = add_hint("nvim.lsp.inlay_hint:2", 9)

        inlay_hints.set(bufnr, 0, 4, "Error", "Search")

        assert.are.same({ { "LspInlayHint", "Error" }, "Search" }, get_hl(ns1))
        assert.are.same({ { "LspInlayHint", "Error" }, "Search" }, get_hl(ns2))
    end)

    it("does not touch virtual text of other namespaces", function()
        local ns = add_hint("ibl.test.not_an_inlay_hint", 8)

        inlay_hints.set(bufnr, 0, 4, "Error", "Search")

        assert.are.same({ "LspInlayHint" }, get_hl(ns))
    end)

    it("restores the inlay hint highlight when the buffer is cleared", function()
        local ns = add_hint("nvim.lsp.inlay_hint:3", 8)
        inlay_hints.set(bufnr, 0, 4, "Error", "Search")

        inlay_hints.clear_buffer(bufnr)

        assert.are.same({ "LspInlayHint", "" }, get_hl(ns))
    end)
end)
