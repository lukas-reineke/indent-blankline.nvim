local utils = require "ibl.utils"
local hooks = require "ibl.hooks"
local scope_lang = require "ibl.scope_languages"
local M = {}

---@param win number
---@return table<number, number>
M.get_cursor_range = function(win)
    local pos = vim.api.nvim_win_get_cursor(win)
    local row, col = pos[1] - 1, pos[2]
    return { row, 0, row, col }
end

--- Takes a language tree and a range, and returns the child language tree for that range
---
---@param language_tree vim.treesitter.LanguageTree
---@param range table<number, number>
---@param config ibl.config.full
M.language_for_range = function(language_tree, range, config)
    if config.scope.injected_languages then
        for _, child in pairs(language_tree:children()) do
            if child:contains(range) then
                local lang_tree = M.language_for_range(child, range, config)
                if lang_tree then
                    return lang_tree
                end
            end
        end
    end

    if not utils.tbl_contains(config.scope.exclude.language, language_tree:lang()) then
        return language_tree
    end
end

---@param bufnr number
---@param config ibl.config.full
---@return TSNode?
M.get = function(bufnr, config)
    local lang_tree_ok, lang_tree = pcall(vim.treesitter.get_parser, bufnr)
    if not lang_tree_ok or not lang_tree then
        return nil
    end

    local win
    if bufnr ~= vim.api.nvim_get_current_buf() then
        win = utils.get_win(bufnr)
        if not win then
            return nil
        end
    else
        win = 0
    end

    local range = M.get_cursor_range(win)

    -- Parsing that takes longer than a few milliseconds continues in the background. In that case
    -- the current (possibly outdated) tree is used, and indent-blankline refreshes when parsing is done.
    local parsing = true
    lang_tree:parse(range, function(err)
        if not parsing and not err then
            vim.schedule(function()
                if vim.api.nvim_buf_is_valid(bufnr) then
                    require("ibl").debounced_refresh(bufnr)
                end
            end)
        end
    end)
    parsing = false

    lang_tree = M.language_for_range(lang_tree, range, config)
    if not lang_tree then
        return nil
    end

    local lang = lang_tree:lang()
    if not scope_lang[lang] and not config.scope.include.node_type[lang] then
        return nil
    end

    local node = lang_tree:named_node_for_range(range, { bufnr = bufnr })
    if not node then
        return nil
    end

    local excluded_node_types =
        utils.tbl_join(config.scope.exclude.node_type["*"] or {}, config.scope.exclude.node_type[lang] or {})
    local include_node_types =
        utils.tbl_join(config.scope.include.node_type["*"] or {}, config.scope.include.node_type[lang] or {})

    local skip_scope_hooks = hooks.get(bufnr, hooks.type.SKIP_SCOPE) --[=[@as ibl.hooks.cb.skip_scope[]]=]
    ---@param scope TSNode
    ---@return boolean
    local is_skipped = function(scope)
        for _, fn in pairs(skip_scope_hooks) do
            if fn(bufnr, scope) then
                return true
            end
        end
        return false
    end

    while node and node:byte_length() > 0 do
        local type = node:type()

        if
            (
                ((scope_lang[lang] and scope_lang[lang][type]) and not utils.tbl_contains(excluded_node_types, type))
                or utils.tbl_contains(include_node_types, type)
                or utils.tbl_contains(include_node_types, "*")
            ) and not is_skipped(node)
        then
            return node
        else
            node = node:parent()
        end
    end
end

return M
