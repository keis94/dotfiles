---@module "lazy"
---@type LazyPluginSpec
return {
  "lewis6991/gitsigns.nvim",
  event = { "BufReadPre", "BufNewFile" },
  opts = {
    on_attach = function(bufnr)
      local gs = require("gitsigns")
      local function map(mode, lhs, rhs, desc)
        vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, desc = desc })
      end

      -- Navigation
      map("n", "]c", function() gs.nav_hunk("next") end, "Next hunk")
      map("n", "[c", function() gs.nav_hunk("prev") end, "Prev hunk")

      -- Diff / preview
      map("n", "<leader>gp", gs.preview_hunk, "Preview hunk")
      map("n", "<leader>gd", gs.diffthis, "Diff this (index)")
      map("n", "<leader>gD", function() gs.diffthis("HEAD") end, "Diff this (HEAD)")
      map("n", "<leader>gb", gs.blame_line, "Blame line")
      map("n", "<leader>gq", function() gs.setqflist("all") end, "Hunks to quickfix")
    end,
  },
}
