-- Entorno mínimo para las pruebas: este repo + plenary.nvim.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local plenary = vim.env.PLENARY_DIR or (vim.fn.stdpath("data") .. "/lazy/plenary.nvim")

if vim.fn.isdirectory(plenary) == 0 then
  error("No se encontró plenary.nvim en " .. plenary .. " (define PLENARY_DIR)")
end

vim.opt.runtimepath = { root, plenary, vim.env.VIMRUNTIME }
vim.opt.packpath = {}
package.path = root .. "/?.lua;" .. package.path
vim.o.swapfile = false
vim.o.shadafile = "NONE"
vim.o.more = false

vim.cmd("runtime plugin/plenary.vim")
vim.cmd("runtime plugin/canvas.lua")

_G.CANVAS_TEST_ROOT = root
