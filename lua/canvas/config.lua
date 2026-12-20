local M = {}

---@class canvas.Config
M.defaults = {
  -- Abrir los *.canvas directamente en la vista de árbol.
  auto_open = true,
  -- Longitud máxima (en caracteres) de la etiqueta de cada nodo en el árbol.
  max_label = 80,
  -- Espacios por nivel de profundidad.
  indent = 2,
  -- Máximo de pasos de deshacer que se guardan.
  undo_limit = 100,
  icons = {
    open = "▾",
    closed = "▸",
    leaf = "•",
    ref = "↪",
    group = "▣",
    file = "📄",
    link = "🔗",
    edge = "↔",
  },
  -- Colores de Obsidian ("1".."6"). Se usan para resaltar las etiquetas.
  colors = {
    ["1"] = "#fb464c", -- rojo
    ["2"] = "#e9973f", -- naranja
    ["3"] = "#e0de71", -- amarillo
    ["4"] = "#44cf6e", -- verde
    ["5"] = "#53dfdd", -- cian
    ["6"] = "#a882ff", -- morado
  },
  float = {
    width = 0.6, -- fracción de las columnas
    max_height = 0.7, -- fracción de las filas
    border = "rounded",
  },
  -- Tamaño y separación (en px del lienzo) de los nodos nuevos.
  new_node = { width = 250, height = 60, gap = 80, vgap = 40 },
  -- Atajos del buffer de árbol. Usa `false` para desactivar uno.
  keymaps = {
    edit = "<CR>",
    preview = "K",
    toggle = { "<Tab>", "za" },
    collapse_all = "zM",
    expand_all = "zR",
    add_child = "o",
    add_sibling = "O",
    delete = "dd",
    mark = "m",
    move = "p",
    connect = "gc",
    connections = "gC",
    color = "cc",
    parent = "-",
    undo = "u",
    redo = "<C-r>",
    reload = "R",
    help = "g?",
  },
}

---@type canvas.Config
M.options = vim.deepcopy(M.defaults)

---@param opts? table
function M.set(opts)
  opts = opts or {}
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts)
  -- Las listas de atajos se reemplazan, no se mezclan por índice.
  for action, lhs in pairs(opts.keymaps or {}) do
    M.options.keymaps[action] = lhs
  end
  return M.options
end

return M
