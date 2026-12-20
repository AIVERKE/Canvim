local M = {}

function M.check()
  local h = vim.health
  h.start("canvas.nvim")
  if vim.fn.has("nvim-0.10") == 1 then
    h.ok("Neovim " .. tostring(vim.version()))
  else
    h.error("Se necesita Neovim 0.10 o superior")
  end
  if vim.uv and vim.uv.fs_rename then
    h.ok("vim.uv disponible")
  else
    h.error("vim.uv no está disponible")
  end

  local config = require("canvas.config").options
  if config.auto_open then
    h.ok("Los archivos *.canvas se abren en la vista de árbol")
  else
    h.info("auto_open = false: usa :CanvasOpen para abrir la vista de árbol")
  end
  local acmds = vim.api.nvim_get_autocmds({ group = "canvas.nvim", event = "BufReadCmd" })
  if #acmds > 0 then
    h.ok("Autocomandos registrados")
  else
    h.warn("No hay autocomandos BufReadCmd registrados (¿se cargó plugin/canvas.lua?)")
  end

  if pcall(require, "render-markdown") then
    h.ok("render-markdown.nvim encontrado: el editor flotante se verá con formato")
  else
    h.info("render-markdown.nvim no encontrado (opcional)")
  end
end

return M
