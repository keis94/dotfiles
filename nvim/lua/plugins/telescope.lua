---@module 'lazy'

--- Build `attach_mappings` for the git commit pickers.
--- - <CR>  : show the full commit (metadata + diff) via `:Gitsigns show_commit`
--- - <C-s>/<C-a> : cycle the 4 registered previewers; the preview window
---                 title shows which one is active. <M-n>/<M-p> do the same
---                 where the terminal delivers Alt. (<C-n>/<C-p> are left
---                 alone: they are telescope's own result navigation.)
--- - <C-o> : the original (destructive) checkout action, moved off <CR>
---@param checkout_action string name of `telescope.actions` entry to put on <C-o>
local function git_commit_mappings(checkout_action)
  return function(prompt_bufnr, map)
    local actions = require('telescope.actions')
    local action_state = require('telescope.actions.state')

    actions.select_default:replace(function()
      local entry = action_state.get_selected_entry()
      if not entry then
        return
      end
      actions.close(prompt_bufnr)
      vim.cmd('Gitsigns show_commit ' .. entry.value)
    end)

    map({ 'i', 'n' }, '<C-s>', actions.cycle_previewers_next)
    map({ 'i', 'n' }, '<C-a>', actions.cycle_previewers_prev)
    map({ 'i', 'n' }, '<M-n>', actions.cycle_previewers_next)
    map({ 'i', 'n' }, '<M-p>', actions.cycle_previewers_prev)
    map({ 'i', 'n' }, '<C-o>', actions[checkout_action])

    return true
  end
end

---@type LazyPluginSpec
return {
  'nvim-telescope/telescope.nvim',
  tag = '0.1.8',
  dependencies = { 'nvim-lua/plenary.nvim' },
  opts = {
    defaults = {
      -- The default `horizontal` strategy hides the preview entirely below
      -- 120 columns (`preview_cutoff`), which makes diffs invisible on a
      -- narrow terminal. `flex` falls back to a vertical layout instead, so
      -- the preview is always on screen.
      layout_strategy = 'flex',
      layout_config = {
        width = 0.9,
        height = 0.9,
        flip_columns = 120,
        horizontal = { preview_width = 0.55 },
        vertical = { preview_height = 0.6 },
      },
    },
  },
  keys = {
    { '<leader>ff',  function() require('telescope.builtin').find_files({ hidden = true }) end, desc = 'Telescope find files' },
    {
      '<leader>fg',
      function()
        require('telescope.builtin').live_grep({
          glob_pattern = "!**/.git/*",
          additional_args = { "--hidden" }
        })
      end,
      desc = 'Telescope live grep'
    },
    { '<leader>fb',  function() require('telescope.builtin').buffers() end,                     desc = 'Telescope buffers' },
    { '<leader>fd',  function() require('telescope.builtin').diagnostics() end,                 desc = 'Telescope diagnostics' },
    { '<leader>fh',  function() require('telescope.builtin').help_tags() end,                   desc = 'Telescope help tags' },
    { '<leader>fr',  function() require('telescope.builtin').lsp_references() end,              desc = 'Telescope LSP references' },
    { '<leader>fi',  function() require('telescope.builtin').lsp_implementations() end,         desc = 'Telescope LSP implementations' },
    { '<leader>fD',  function() require('telescope.builtin').lsp_definitions() end,             desc = 'Telescope LSP definitions' },
    { '<leader>ftd', function() require('telescope.builtin').lsp_type_definitions() end,        desc = 'Telescope LSP type definitions' },
    { '<leader>fkm', function() require('telescope.builtin').keymaps() end,                     desc = 'Telescope normal mode keymappings' },
    { '<leader>gs',  function() require('telescope.builtin').git_status() end,                  desc = 'Telescope git status' },
    {
      '<leader>gl',
      function()
        require('telescope.builtin').git_commits({
          attach_mappings = git_commit_mappings('git_checkout'),
        })
      end,
      desc = 'Telescope git log'
    },
    {
      '<leader>gL',
      function()
        require('telescope.builtin').git_bcommits({
          attach_mappings = git_commit_mappings('git_checkout_current_buffer'),
        })
      end,
      desc = 'Telescope git log (current file)'
    },
  },
}
