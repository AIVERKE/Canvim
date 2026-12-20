local M = {}

---@class canvas.Config
M.defaults = {
  -- Abrir los *.canvas directamente en el plugin.
  auto_open = true,
  -- Vista al abrir: "map" (mapa mental) o "tree" (árbol). `gm` alterna.
  default_view = "map",
  -- Mapa mental: ancho máximo de cada caja (0 = sin límite: la primera línea
  -- del nodo se ve completa) y separación entre cajas (columnas entre
  -- niveles, filas entre ramas).
  map = { max_width = 0, hgap = 6, vgap = 1 },
  -- Movimiento entre cajas en el mapa mental.
  map_keys = {
    left = { "h", "<Left>" },
    down = { "j", "<Down>" },
    up = { "k", "<Up>" },
    right = { "l", "<Right>" },
  },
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
    -- Editor y vista previa de nodos: fracción de la pantalla (algo menos que
    -- la terminal flotante de NvChad, 0.9 × 0.8).
    width = 0.85,
    height = 0.75,
    max_height = 0.7, -- alto máximo de la ayuda (g?), que se ajusta al texto
    border = "rounded",
    -- Números de línea en el editor de nodos. `relativenumber = nil` sigue
    -- la opción global de Neovim.
    number = true,
    relativenumber = nil,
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
    toggle_view = "gm",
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
  for dir, lhs in pairs(opts.map_keys or {}) do
    M.options.map_keys[dir] = lhs
  end
  return M.options
end

return M
