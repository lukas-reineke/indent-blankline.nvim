assert = require "luassert"
local ibl = require "ibl"
local conf = require "ibl.config"

local uv = vim.uv or vim.loop

---@return number
local count_timers = function()
    local count = 0
    uv.walk(function(handle)
        if handle:get_type() == "timer" and not handle:is_closing() then
            count = count + 1
        end
    end)
    return count
end

describe("clear_buffer_state", function()
    local bufnr

    before_each(function()
        ibl.setup { debounce = 10 }
        bufnr = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "    foo" })
    end)

    after_each(function()
        if vim.api.nvim_buf_is_valid(bufnr) then
            vim.api.nvim_buf_delete(bufnr, { force = true })
        end
    end)

    it("releases the buffer config", function()
        conf.set_buffer_config(bufnr, { enabled = false })

        ibl.clear_buffer_state(bufnr)

        assert.are.equal(conf.get_config(bufnr).enabled, conf.default_config.enabled)
    end)

    it("closes a pending debounce timer", function()
        local timers = count_timers()
        ibl.debounced_refresh(bufnr)
        assert.are.equal(timers + 1, count_timers())

        ibl.clear_buffer_state(bufnr)

        assert.are.equal(timers, count_timers())
    end)

    it("is called when a buffer is wiped out", function()
        conf.set_buffer_config(bufnr, { enabled = false })
        local timers = count_timers()
        ibl.debounced_refresh(bufnr)
        assert.are.equal(timers + 1, count_timers())

        vim.api.nvim_buf_delete(bufnr, { force = true })

        assert.are.equal(timers, count_timers())
        assert.are.equal(conf.get_config(bufnr).enabled, conf.default_config.enabled)
    end)
end)

describe("debounced_refresh", function()
    local bufnr

    before_each(function()
        ibl.setup { debounce = 10 }
        bufnr = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "    foo" })
    end)

    after_each(function()
        if vim.api.nvim_buf_is_valid(bufnr) then
            vim.api.nvim_buf_delete(bufnr, { force = true })
        end
    end)

    it("closes the debounce timer once it fired", function()
        local timers = count_timers()

        ibl.debounced_refresh(bufnr)
        assert.are.equal(timers + 1, count_timers())

        vim.wait(1000, function()
            return count_timers() == timers
        end)

        assert.are.equal(timers, count_timers())
    end)

    it("debounces refreshes of the same buffer", function()
        local timers = count_timers()

        for _ = 1, 10 do
            ibl.debounced_refresh(bufnr)
        end

        assert.are.equal(timers + 1, count_timers())
    end)
end)

describe("refresh", function()
    local utils = require "ibl.utils"
    local namespace = vim.api.nvim_create_namespace "indent_blankline"
    local bufnr, win, get_foldclosed

    before_each(function()
        ibl.setup {}
        bufnr = vim.api.nvim_create_buf(false, false)
        vim.bo[bufnr].filetype = "text"
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "foo", "    bar", "        baz", "    qux" })
        win = vim.api.nvim_open_win(bufnr, false, { split = "right" })
        get_foldclosed = utils.get_foldclosed
    end)

    after_each(function()
        utils.get_foldclosed = get_foldclosed
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_close(win, true)
        end
        if vim.api.nvim_buf_is_valid(bufnr) then
            vim.api.nvim_buf_delete(bufnr, { force = true })
        end
    end)

    it("does not look up folds for a buffer that is not current", function()
        local calls = 0
        ---@diagnostic disable-next-line: duplicate-set-field
        utils.get_foldclosed = function(...)
            calls = calls + 1
            return get_foldclosed(...)
        end

        ibl.refresh(bufnr)

        assert.are_not.equal(bufnr, vim.api.nvim_get_current_buf())
        assert.are.equal(0, calls)
        assert.are_not.equal(0, #vim.api.nvim_buf_get_extmarks(bufnr, namespace, 0, -1, {}))
    end)
end)

describe("refresh with horizontal scroll", function()
    local hooks = require "ibl.hooks"
    local namespace = vim.api.nvim_create_namespace "indent_blankline"
    local bufnr, win

    ---@param row number
    ---@return ibl.virtual_text
    local get_virt_text = function(row)
        local marks = vim.api.nvim_buf_get_extmarks(bufnr, namespace, { row, 0 }, { row, -1 }, { details = true })
        for _, mark in ipairs(marks) do
            if mark[4].virt_text then
                return mark[4].virt_text
            end
        end
        return {}
    end

    ---@param virt_text ibl.virtual_text
    ---@return string
    local get_text = function(virt_text)
        local text = ""
        for _, chunk in ipairs(virt_text) do
            text = text .. chunk[1]
        end
        return text
    end

    ---@param leftcol number
    local scroll = function(leftcol)
        vim.api.nvim_win_call(win, function()
            vim.fn.winrestview { leftcol = leftcol }
        end)
    end

    before_each(function()
        vim.api.nvim_set_hl(0, "IblTestA", { fg = "#ff0000" })
        vim.api.nvim_set_hl(0, "IblTestB", { fg = "#00ff00" })
        vim.api.nvim_set_hl(0, "IblTestC", { fg = "#0000ff" })
        ibl.setup {
            indent = { char = "|", highlight = { "IblTestA", "IblTestB", "IblTestC" } },
            scope = { enabled = false },
        }
        bufnr = vim.api.nvim_create_buf(false, false)
        vim.bo[bufnr].filetype = "text"
        vim.bo[bufnr].shiftwidth = 4
        vim.bo[bufnr].expandtab = true
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
            "foo",
            "    bar",
            "        baz",
            "            qux" .. string.rep(" x", 100),
        })
        win = vim.api.nvim_open_win(bufnr, true, { split = "right" })
        vim.wo[win].wrap = false
        vim.wo[win].list = false
    end)

    after_each(function()
        hooks.clear_all()
        if vim.api.nvim_win_is_valid(win) then
            vim.api.nvim_win_close(win, true)
        end
        if vim.api.nvim_buf_is_valid(bufnr) then
            vim.api.nvim_buf_delete(bufnr, { force = true })
        end
    end)

    it("cuts off the scrolled part of the indentation", function()
        ibl.refresh(bufnr)
        assert.are.equal("|   |   |   ", get_text(get_virt_text(3)))

        scroll(4)
        ibl.refresh(bufnr)

        assert.are.equal("|   |   ", get_text(get_virt_text(3)))
    end)

    it("keeps the indent highlight of each guide when scrolled", function()
        ibl.refresh(bufnr)
        local unscrolled = get_virt_text(3)

        scroll(4)
        ibl.refresh(bufnr)
        local scrolled = get_virt_text(3)

        assert.are.same({ unpack(unscrolled, 5) }, scrolled)
    end)

    it("passes the unscrolled whitespace to hooks", function()
        hooks.register(hooks.type.WHITESPACE, hooks.builtin.hide_first_space_indent_level)

        scroll(4)
        ibl.refresh(bufnr)

        -- the first indent level is scrolled out of view, the second one is still shown
        assert.are.equal("|   |   ", get_text(get_virt_text(3)))
    end)
end)
