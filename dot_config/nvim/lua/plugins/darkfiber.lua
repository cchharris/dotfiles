-- Darkfiber: https://github.com/Itszuvalex/darkfiber (preview: https://itszuvalex.github.io/darkfiber/)
-- Plain `darkfiber` is the old nordic setup from lua/plugins/nordic.lua, built in.
-- Variants: :colorscheme darkfiber-{red,orange,yellow,green,blue,purple}
-- Light mode for any of them: :set background=light
-- Pinned to a reviewed commit: plugin Lua runs at startup, so `main` moving
-- (or being compromised) must not change what this config loads. Bump on purpose.
return {
    'Itszuvalex/darkfiber',
    commit = 'e5cb428c9992894af264135bbef1dbe69c4df054',
    lazy = false,
    priority = 1000,
    dependencies = { 'nvim-lualine/lualine.nvim' },
    config = function()
        require('darkfiber').setup({
            -- Completion sources this config uses that Darkfiber doesn't style itself.
            on_highlight = function(hl, c)
                local ink = c.meta.ink
                hl.BlinkCmpKindTabNine = { fg = c.red.base }
                hl.BlinkCmpKindConventional_Commits = { fg = c.yellow.base }
                hl.BlinkCmpSourceAvante = { fg = ink, bg = c.magenta.dim }
                hl.BlinkCmpSourceNerdfont = { fg = ink, bg = c.orange.bright }
                hl.BlinkCmpSourceConventional_Commits = { fg = ink, bg = c.yellow.base }
            end,
        })
        vim.cmd.colorscheme('darkfiber')
        require('lualine').setup({ options = { theme = 'darkfiber' } })
    end,
}
