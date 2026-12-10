-- Hue variants of nordic. Nord's identity is its pale-blue "frost" (blue0/1/2 +
-- cyan) set against warm aurora accents on a gray-blue background. Each variant
-- here keeps that background and swaps the frost family for another hue:
--
--   :colorscheme nordic-red | nordic-orange | nordic-yellow
--                nordic-green | nordic-blue | nordic-purple
--
-- Every scheme follows 'background': `:set background=light` reloads it on
-- Nord's Snow Storm grays with darker accents.
--
-- Hot heroes (red, orange, yellow) give keywords and delimiters a cool color
-- opposite the hero (teal, frost blue, periwinkle): the inverse of Nord's cool
-- hero with warm orange keywords. Cold heroes keep Nord's orange keywords.
--
-- When the hero hue lands on an aurora color (red macros, yellow types, green
-- strings, purple constants), that role moves out of the way: to the orange
-- the keywords freed up in hot schemes, or to Nord's frost blue in cold ones.
-- Diagnostics and git colors keep their meaning and are never remapped.
--
-- Palette data is generated: see palettes.lua.

local M = {}

-- Keys in palettes.lua that are not nordic palette slots.
local EXTRA = { keyword = true, frost = true, collides = true, pop = true, darkblack = true, float_bg = true, ink = true }

-- Highlight groups that count as "syntax" for the collision remap.
local SYNTAX = {}
for _, g in ipairs({
    'Constant', 'Number', 'Boolean', 'Float', 'String', 'Character', 'Identifier', 'Function',
    'Keyword', 'Statement', 'Conditional', 'Repeat', 'Label', 'Operator', 'Macro', 'Exception',
    'PreProc', 'Include', 'Define', 'Type', 'StorageClass', 'Structure', 'Typedef', 'Special',
    'SpecialChar', 'Delimiter', 'Tag',
}) do
    SYNTAX[g] = true
end

local function is_syntax(name)
    return SYNTAX[name] or (name:sub(1, 1) == '@' and not name:match('^@diff') and not name:match('^@comment%.'))
end

---@param hue 'red'|'orange'|'yellow'|'green'|'blue'|'purple'
function M.load(hue)
    local ok, nordic = pcall(require, 'nordic')
    if not ok then
        vim.notify('nordic-' .. hue .. ': nordic.nvim not installed', vim.log.levels.ERROR)
        return
    end
    local U = require('nordic.utils')
    local mode = vim.o.background == 'light' and 'light' or 'dark'
    local P = require('nordic_hues.palettes')[hue][mode]

    -- Remap table: aurora color hex -> frost replacement, for the colliding slot.
    local remap = {}

    nordic.load({
        on_palette = function(palette)
            for k, v in pairs(P) do
                if not EXTRA[k] then
                    palette[k] = type(v) == 'table' and vim.deepcopy(v) or v
                end
            end
            palette.gray0 = palette.black1 -- bg, as in the main nordic config
            -- white0 is resolved from white0_reduce_blue *before* on_palette runs.
            palette.white0 = palette.white0_reduce_blue
        end,

        after_palette = function(palette)
            palette.border_fg       = palette.gray5
            palette.fg_float_border = palette.border_fg
            palette.fg_popup_border = palette.border_fg
            palette.comment         = palette.blue1
            palette.fg_sidebar      = palette.gray5
            palette.bg_visual       = U.blend(palette.yellow.dim, palette.bg, mode == 'light' and .35 or .25)
            local function move(from, to)
                remap[from.base:upper()]   = to.base
                remap[from.bright:upper()] = to.bright
                remap[from.dim:upper()]    = to.dim
            end
            -- Optional: keywords (and delimiters, which use orange.dim) take
            -- their own color. That frees Nord's orange, so the colliding role
            -- (red macros, yellow types) takes orange instead of frost blue.
            if P.keyword then
                if P.collides and P.collides ~= 'orange' then
                    move(palette[P.collides], vim.deepcopy(palette.orange))
                end
                move(palette.orange, P.keyword)
            elseif P.collides then
                move(palette[P.collides], P.frost)
            end
        end,

        on_highlight = function(hl, palette)
            local ink, paper = P.ink, '#ECEFF4'

            hl.CursorLine.bg   = P.darkblack
            hl.CursorLineNr.fg = palette.blue2
            hl.Delimiter.fg    = palette.orange.dim
            hl['@parameter'].fg = palette.white0_reduce_blue

            U.merge_inplace(hl, {
                FoldColumn      = { bg = palette.gray0 },
                FoldLine        = { bg = palette.gray0 },
                FoldLineCurrent = { fg = palette.yellow.base, bg = palette.gray0 },
                NormalFloat     = { bg = P.float_bg },
                Search          = { fg = ink, bg = P.pop },
                IncSearch       = { fg = ink, bg = palette.yellow.base, bold = true },
                CurSearch       = { link = 'IncSearch' },
            })

            ---@diagnostic disable-next-line: undefined-field
            if hl.WhichKeyBorder then hl.WhichKeyBorder.fg = palette.border_fg end

            -- blink.cmp
            U.merge_inplace(hl, {
                BlinkCmpMenu         = { bg = P.float_bg },
                BlinkCmpDoc          = { bg = P.float_bg },
                BlinkCmpDocSeparator = { bg = P.float_bg },
                BlinkCmpSignatureHelp = { bg = P.float_bg },
                BlinkCmpLabelMatch   = { fg = P.pop, bold = true },
                BlinkCmpKindField    = { link = '@field' },
                BlinkCmpKindProperty = { link = '@property' },
                BlinkCmpKindEvent    = { link = 'Type' },
                BlinkCmpKindText     = { fg = palette.gray4 },
                BlinkCmpKindEnum     = { link = 'Type' },
                BlinkCmpKindKeyword  = { link = 'Keyword' },
                BlinkCmpKindConstant = { link = 'Constant' },
                BlinkCmpKindConstructor = { link = 'Function' },
                BlinkCmpKindReference = { fg = palette.cyan.base },
                BlinkCmpKindFunction = { link = 'Function' },
                BlinkCmpKindStruct   = { link = 'Type' },
                BlinkCmpKindClass    = { link = 'Type' },
                BlinkCmpKindModule   = { fg = palette.yellow.dim },
                BlinkCmpKindOperator = { link = 'Operator' },
                BlinkCmpKindVariable = { fg = palette.cyan.base },
                BlinkCmpKindFile     = { fg = palette.blue1 },
                BlinkCmpKindUnit     = { link = 'Constant' },
                BlinkCmpKindSnippet  = { fg = palette.blue1 },
                BlinkCmpKindFolder   = { fg = palette.yellow.dim },
                BlinkCmpKindMethod   = { link = 'Function' },
                BlinkCmpKindValue    = { link = 'Constant' },
                BlinkCmpKindEnumMember = { link = 'Type' },
                BlinkCmpKindInterface = { link = 'Type' },
                BlinkCmpKindColor    = { link = 'Constant' },
                BlinkCmpKindTypeParameter = { link = 'Type' },
                BlinkCmpKindTabNine  = { fg = palette.red.base },
                BlinkCmpKindCopilot  = { fg = palette.blue2 },
                BlinkCmpKindConventional_Commits = { fg = palette.yellow.base },
                BlinkCmpSourceAvante   = { fg = ink, bg = palette.magenta.dim },
                BlinkCmpSourceGit      = { fg = ink, bg = palette.green.base },
                BlinkCmpSourceLSP      = { fg = ink, bg = palette.green.dim },
                BlinkCmpSourcePath     = { fg = ink, bg = palette.blue2 },
                BlinkCmpSourceSnippets = { fg = ink, bg = palette.yellow.dim },
                BlinkCmpSourceBuffer   = { fg = ink, bg = palette.orange.dim },
                BlinkCmpSourceNerdfont = { fg = ink, bg = palette.orange.bright },
                BlinkCmpSourceRipgrep  = { fg = paper, bg = palette.red.dim },
                BlinkCmpSourceCopilot  = { fg = paper, bg = palette.blue0 },
                BlinkCmpSourceConventional_Commits = { fg = ink, bg = palette.yellow.base },
            })

            -- nvim-notify: same severity colors as the main config.
            local sev = {
                ERROR = { paper, '#F70067' }, WARN = { ink, '#F79000' }, INFO = { ink, '#A9FF68' },
                DEBUG = { ink, '#8B8B8B' }, Trace = { ink, '#D484FF' },
            }
            for lvl, c in pairs(sev) do
                hl['Notify' .. lvl .. 'Border'] = { fg = palette.black0, bg = palette.black0 }
                hl['Notify' .. lvl .. 'Icon']   = { fg = c[1], bg = c[2] }
                hl['Notify' .. lvl .. 'Title']  = { fg = c[1], bg = c[2] }
                hl['Notify' .. lvl .. 'Body']   = { bg = palette.gray1 }
            end

            -- Telescope
            for _, g in ipairs({ 'TelescopeBorder', 'TelescopePromptBorder', 'TelescopeResultsBorder', 'TelescopePreviewBorder' }) do
                if hl[g] then hl[g].fg = palette.border_fg end
            end
            if hl.TelescopeMatching then hl.TelescopeMatching.fg = P.pop end

            -- Hand the colliding aurora color's syntax roles to the frost blue.
            if next(remap) then
                for name, spec in pairs(hl) do
                    if is_syntax(name) and type(spec.fg) == 'string' then
                        local r = remap[spec.fg:upper()]
                        if r then spec.fg = r end
                    end
                end
            end
        end,
    })

    vim.o.background = mode
    -- nordic.load() names itself 'nordic'; report the real scheme instead.
    vim.g.colors_name = 'nordic-' .. hue
end

return M
