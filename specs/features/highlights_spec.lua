assert = require "luassert"
local ibl = require "ibl"

---@param name string
---@return vim.api.keyset.get_hl_info
local get_hl = function(name)
    return vim.api.nvim_get_hl(0, { name = name })
end

describe("highlights", function()
    before_each(function()
        vim.api.nvim_set_hl(0, "IblTestTarget", { fg = "#ff0000", italic = true })
        vim.api.nvim_set_hl(0, "IblTestLink", { link = "IblTestTarget" })
    end)

    after_each(function()
        ibl.setup {}
    end)

    it("copies the attributes of a linked indent highlight group", function()
        ibl.setup { indent = { highlight = "IblTestLink" }, whitespace = { highlight = "IblTestLink" } }

        for _, name in ipairs { "@ibl.indent.char.1", "@ibl.whitespace.char.1" } do
            local hl = get_hl(name)
            assert.is_nil(hl.link)
            assert.are.equal(tonumber("ff0000", 16), hl.fg)
            assert.is_true(hl.italic)
            assert.is_true(hl.nocombine)
        end
    end)

    it("copies the attributes of a linked scope highlight group", function()
        ibl.setup { scope = { highlight = "IblTestLink" } }

        local char_hl = get_hl "@ibl.scope.char.1"
        assert.is_nil(char_hl.link)
        assert.are.equal(tonumber("ff0000", 16), char_hl.fg)
        assert.is_true(char_hl.nocombine)

        local underline_hl = get_hl "@ibl.scope.underline.1"
        assert.are.equal(tonumber("ff0000", 16), underline_hl.sp)
        assert.is_true(underline_hl.underline)
    end)

    it("sets nocombine for terminals without true colors", function()
        vim.api.nvim_set_hl(0, "IblTestTarget", { fg = "#ff0000", ctermfg = 1, cterm = { bold = true } })

        ibl.setup { indent = { highlight = "IblTestLink" } }

        local hl = get_hl "@ibl.indent.char.1"
        assert.are.same({ bold = true, nocombine = true }, hl.cterm)
        assert.are.equal(1, hl.ctermfg)
    end)

    it("accepts a link to a highlight group without attributes", function()
        vim.api.nvim_set_hl(0, "IblTestTarget", {})

        ibl.setup { indent = { highlight = "IblTestLink" } }

        assert.is_true(get_hl("@ibl.indent.char.1").nocombine)
    end)

    it("errors for a highlight group that does not exist", function()
        assert.has_error(function()
            ibl.setup { indent = { highlight = "IblTestDoesNotExist" } }
        end, "No highlight group 'IblTestDoesNotExist' found")
    end)
end)
