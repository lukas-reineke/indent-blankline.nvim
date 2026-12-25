assert = require "luassert"
local ibl = require "ibl"
local conf = require "ibl.config"
local hooks = require "ibl.hooks"
local scope = require "ibl.scope"

describe("scope", function()
    local bufnr

    ---@param lines string[]
    local set_lines = function(lines)
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
    end

    ---@return string?
    local get_scope_type = function()
        local node = scope.get(bufnr, conf.get_config(bufnr))
        return node and node:type()
    end

    before_each(function()
        hooks.clear_all()
        ibl.setup {}
        bufnr = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_set_current_buf(bufnr)
        vim.bo[bufnr].filetype = "lua"
    end)

    after_each(function()
        vim.api.nvim_buf_delete(bufnr, { force = true })
    end)

    it("finds the scope in a buffer that was never parsed", function()
        set_lines { "if x then", "    print(1)", "end" }
        vim.api.nvim_win_set_cursor(0, { 2, 4 })
        assert.is_false(vim.treesitter.get_parser(bufnr):is_valid())

        assert.are.equal("if_statement", get_scope_type())
    end)

    it("finds the scope after the buffer changed", function()
        set_lines { "local x = 1", "", "" }
        vim.treesitter.get_parser(bufnr):parse()

        set_lines { "if x then", "    print(1)", "end" }
        vim.api.nvim_win_set_cursor(0, { 2, 4 })

        assert.are.equal("if_statement", get_scope_type())
    end)

    it("refreshes when parsing finishes in the background", function()
        local lines = {}
        for i = 1, 20000 do
            lines[#lines + 1] = string.format("if x%d then print(%d) end", i, i)
        end
        lines[#lines + 1] = "if x then"
        lines[#lines + 1] = "    print(1)"
        lines[#lines + 1] = "end"
        set_lines(lines)
        vim.api.nvim_win_set_cursor(0, { #lines - 1, 4 })

        local refreshed = {}
        local debounced_refresh = ibl.debounced_refresh
        ---@diagnostic disable-next-line: duplicate-set-field
        ibl.debounced_refresh = function(b)
            refreshed[#refreshed + 1] = b
        end

        local ok, err = pcall(function()
            -- parsing 20000 lines takes longer than the synchronous time budget
            assert.is_nil(get_scope_type())
            assert.is_true(vim.wait(5000, function()
                return #refreshed > 0
            end))
            assert.are.same({ bufnr }, refreshed)
            assert.are.equal("if_statement", get_scope_type())
        end)

        ibl.debounced_refresh = debounced_refresh
        assert(ok, err)
    end)

    it("uses the next bigger scope when a hook skips one", function()
        set_lines { "while x do", "    if y then", "        print(1)", "    end", "end" }
        vim.api.nvim_win_set_cursor(0, { 3, 8 })
        assert.are.equal("if_statement", get_scope_type())

        local seen = {}
        hooks.register(hooks.type.SKIP_SCOPE, function(b, node)
            assert.are.equal(bufnr, b)
            seen[#seen + 1] = node:type()
            return node:type() == "if_statement"
        end)

        assert.are.equal("while_statement", get_scope_type())
        assert.are.same({ "if_statement", "while_statement" }, seen)
    end)

    it("has no scope when a hook skips all of them", function()
        set_lines { "if x then", "    print(1)", "end" }
        vim.api.nvim_win_set_cursor(0, { 2, 4 })
        hooks.register(hooks.type.SKIP_SCOPE, function()
            return true
        end, { bufnr = bufnr })

        assert.is_nil(get_scope_type())
    end)

    describe("skip_first_level_scope", function()
        before_each(function()
            hooks.register(hooks.type.SKIP_SCOPE, hooks.builtin.skip_first_level_scope)
        end)

        it("skips a scope without indentation", function()
            set_lines { "while x do", "    if y then", "        print(1)", "    end", "    print(2)", "end" }
            vim.api.nvim_win_set_cursor(0, { 5, 4 })

            assert.is_nil(get_scope_type())
        end)

        it("keeps an indented scope", function()
            set_lines { "while x do", "    if y then", "        print(1)", "    end", "    print(2)", "end" }
            vim.api.nvim_win_set_cursor(0, { 3, 8 })

            assert.are.equal("if_statement", get_scope_type())
        end)

        it("skips an indented scope that ends without indentation", function()
            set_lines { "call(", "    function()", "        print(1)", "end)" }
            vim.api.nvim_win_set_cursor(0, { 3, 8 })

            assert.is_nil(get_scope_type())
        end)
    end)
end)
