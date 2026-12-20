if vim.g.loaded_canvas then
  return
end
vim.g.loaded_canvas = 1

if vim.fn.has("nvim-0.10") == 0 then
  vim.notify("canvas.nvim necesita Neovim 0.10 o superior", vim.log.levels.ERROR)
  return
end

require("canvas")._register()

vim.api.nvim_create_user_command("CanvasOpen", function(o)
  require("canvas").open(o.args)
end, { nargs = "?", complete = "file", desc = "Abrir un .canvas en la vista de árbol" })

vim.api.nvim_create_user_command("CanvasView", function(o)
  require("canvas").view(o.args)
end, {
  nargs = "?",
  complete = function()
    return { "map", "tree" }
  end,
  desc = "Cambiar entre mapa mental y árbol",
})

vim.api.nvim_create_user_command("CanvasRaw", function(o)
  require("canvas").raw(o.args)
end, { nargs = "?", complete = "file", desc = "Ver/editar el JSON de un .canvas" })
