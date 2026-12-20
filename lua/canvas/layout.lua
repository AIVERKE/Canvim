-- Disposición de mapa mental en celdas de terminal.
--
-- La raíz va al centro; sus ramas se reparten a la derecha y a la izquierda
-- equilibrando la altura de cada lado. Cada rama es un árbol horizontal: los
-- hijos en la columna siguiente, el padre centrado verticalmente sobre ellos
-- y las columnas alineadas por profundidad.
local config = require("canvas.config")
local tree = require("canvas.tree")
local grid = require("canvas.grid")

local M = {}

M.BOX_H = 3
M.ROOT_ID = "__canvas_root__"

---@class canvas.Box
---@field id string
---@field item canvas.Item
---@field parent? canvas.Item
---@field depth integer 0 = raíz
---@field side "root"|"right"|"left"
---@field x integer
---@field y integer
---@field w integer
---@field h integer
---@field label string texto principal (con [etiqueta] y ↪)
---@field badge string insignias (▸ +N, ↔)
---@field style "normal"|"dashed"|"double"

--- Recorta un texto a `max` celdas de ancho.
function M.fit(s, max)
  if grid.width(s) <= max then
    return s
  end
  local out, w = {}, 0
  for _, ch in ipairs(vim.fn.split(s, "\\zs")) do
    local cw = grid.width(ch)
    if w + cw > max - 1 then
      break
    end
    out[#out + 1] = ch
    w = w + cw
  end
  return table.concat(out) .. "…"
end

local function texts(item, collapsed, opts)
  local icons = config.options.icons
  local limited = opts.max_width and opts.max_width > 0
  local full = math.huge -- la primera línea completa
  local label
  if item.kind == "virtual" then
    label = opts.title or "Lienzo"
  elseif item.kind == "group" then
    label = icons.group .. " " .. tree.label(item.node, full)
  elseif item.kind == "ref" then
    label = icons.ref .. " " .. tree.label(item.node, full)
  else
    label = tree.label(item.node, full)
  end
  if item.edge_label and item.edge_label ~= "" then
    label = "[" .. item.edge_label .. "] " .. label
  end
  local badge = ""
  if item.links and #item.links > 0 then
    badge = badge .. " " .. icons.edge
  end
  if collapsed[item.id] and item.kind ~= "ref" and #item.children > 0 then
    badge = badge .. " " .. icons.closed .. "+" .. tree.count(item)
  end
  if limited then
    local inner = opts.max_width - 4
    label = M.fit(label, math.max(4, inner - grid.width(badge)))
  end
  return label, badge
end

---@param items canvas.Item[] resultado de tree.build
---@param opts? { collapsed?: table, title?: string, max_width?: integer, hgap?: integer, vgap?: integer }
--- `max_width` = 0 (por defecto): la primera línea de cada nodo se ve completa.
---@return { boxes: canvas.Box[], segments: integer[][], width: integer, height: integer, root: canvas.Box? }
function M.build(items, opts)
  opts = vim.tbl_extend("keep", opts or {}, config.options.map or {}, { max_width = 0, hgap = 6, vgap = 1 })
  local collapsed = opts.collapsed or {}
  local hgap, vgap = opts.hgap, opts.vgap
  if #items == 0 then
    return { boxes = {}, segments = {}, width = 0, height = 0 }
  end

  local root
  if #items == 1 then
    root = items[1]
  else
    root = { kind = "virtual", id = M.ROOT_ID, children = items }
  end

  local function visible(item)
    if item.kind == "ref" or collapsed[item.id] then
      return {}
    end
    return item.children
  end

  -- Medidas y altura de cada subárbol.
  local boxes, by_item = {}, {}
  local function make(item, parent, depth, side)
    local label, badge = texts(item, collapsed, opts)
    local style = item.kind == "ref" and "dashed" or (depth == 0 and "double" or "normal")
    local b = {
      id = item.id,
      item = item,
      parent = parent,
      depth = depth,
      side = side,
      w = grid.width(label) + grid.width(badge) + 4,
      h = M.BOX_H,
      label = label,
      badge = badge,
      style = style,
    }
    boxes[#boxes + 1] = b
    by_item[item] = b
    return b
  end

  local heights = {}
  local function height(item)
    if heights[item] then
      return heights[item]
    end
    local ch = visible(item)
    local hgt = M.BOX_H
    if #ch > 0 then
      local sum = 0
      for _, c in ipairs(ch) do
        sum = sum + height(c)
      end
      hgt = math.max(hgt, sum + vgap * (#ch - 1))
    end
    heights[item] = hgt
    return hgt
  end

  -- Reparto de las ramas de la raíz.
  local kids = visible(root)
  local right, left = {}, {}
  local total = 0
  for _, c in ipairs(kids) do
    total = total + height(c)
  end
  -- Las primeras ramas (en orden) van a la derecha hasta cubrir la mitad de
  -- la altura total; el resto, a la izquierda.
  local acc, to_left = 0, false
  for i, c in ipairs(kids) do
    if not to_left and (i == 1 or acc + height(c) / 2 <= total / 2) then
      table.insert(right, c)
      acc = acc + height(c)
    else
      to_left = true
      table.insert(left, c)
    end
  end
  -- Lo que no entró a la derecha va a la izquierda en orden.
  if #kids >= 2 and #left == 0 then
    table.insert(left, table.remove(right))
  end

  local root_box = make(root, nil, 0, "root")

  -- Crear cajas de cada lado y medir el ancho de cada columna.
  local col_w = { right = {}, left = {} }
  local function create(item, parent, depth, side)
    local b = make(item, parent, depth, side)
    col_w[side][depth] = math.max(col_w[side][depth] or 0, b.w)
    for _, c in ipairs(visible(item)) do
      create(c, item, depth + 1, side)
    end
  end
  for _, c in ipairs(right) do
    create(c, root, 1, "right")
  end
  for _, c in ipairs(left) do
    create(c, root, 1, "left")
  end

  -- Posición horizontal: columnas por profundidad.
  root_box.x = 0
  local col_x = { right = {}, left = {} } -- right: x izquierda; left: x derecha (exclusiva)
  local x = root_box.w + hgap
  for d = 1, #col_w.right do
    col_x.right[d] = x
    x = x + col_w.right[d] + hgap
  end
  x = -hgap
  for d = 1, #col_w.left do
    col_x.left[d] = x -- borde derecho exclusivo
    x = x - col_w.left[d] - hgap
  end
  for _, b in ipairs(boxes) do
    if b.side == "right" then
      b.x = col_x.right[b.depth]
    elseif b.side == "left" then
      b.x = col_x.left[b.depth] - b.w
    end
  end

  -- Posición vertical.
  local function place(item, top)
    local b = by_item[item]
    local ch = visible(item)
    if #ch == 0 then
      b.y = top
      return
    end
    local y = top
    for _, c in ipairs(ch) do
      place(c, y)
      y = y + height(c) + vgap
    end
    local first, last = by_item[ch[1]], by_item[ch[#ch]]
    local center = math.floor(((first.y + 1) + (last.y + 1)) / 2)
    b.y = center - 1
  end
  local function stack(list)
    local h = 0
    for i, c in ipairs(list) do
      h = h + height(c) + (i > 1 and vgap or 0)
    end
    return h
  end
  local hr, hl = stack(right), stack(left)
  local H = math.max(hr, hl, M.BOX_H)
  local function place_side(list, h)
    local y = math.floor((H - h) / 2)
    for _, c in ipairs(list) do
      place(c, y)
      y = y + height(c) + vgap
    end
  end
  place_side(right, hr)
  place_side(left, hl)
  root_box.y = math.floor(H / 2) - 1

  -- Conectores: del padre a un "bus" vertical a mitad del hueco y de ahí a
  -- cada hijo.
  local segments = {}
  local half = math.ceil(hgap / 2)
  local function seg(x1, y1, x2, y2)
    segments[#segments + 1] = { x1, y1, x2, y2 }
  end
  local function connect(item, list, side)
    local p = by_item[item]
    if #list == 0 then
      return
    end
    local py = p.y + 1
    local ys = { py }
    if side == "right" then
      local bus = by_item[list[1]].x - half
      seg(p.x + p.w - 1, py, bus, py)
      for _, c in ipairs(list) do
        local cb = by_item[c]
        seg(bus, cb.y + 1, cb.x, cb.y + 1)
        ys[#ys + 1] = cb.y + 1
      end
      seg(bus, math.min(unpack(ys)), bus, math.max(unpack(ys)))
    else
      local edge = by_item[list[1]].x + by_item[list[1]].w - 1
      local bus = edge + half
      seg(bus, py, p.x, py)
      for _, c in ipairs(list) do
        local cb = by_item[c]
        seg(cb.x + cb.w - 1, cb.y + 1, bus, cb.y + 1)
        ys[#ys + 1] = cb.y + 1
      end
      seg(bus, math.min(unpack(ys)), bus, math.max(unpack(ys)))
    end
  end
  connect(root, right, "right")
  connect(root, left, "left")
  for _, b in ipairs(boxes) do
    if b.depth > 0 then
      connect(b.item, visible(b.item), b.side)
    end
  end

  -- Normalizar a coordenadas ≥ 0.
  local min_x, max_x, max_y = math.huge, -math.huge, 0
  for _, b in ipairs(boxes) do
    min_x = math.min(min_x, b.x)
    max_x = math.max(max_x, b.x + b.w)
    max_y = math.max(max_y, b.y + b.h)
  end
  for _, b in ipairs(boxes) do
    b.x = b.x - min_x
  end
  for _, s in ipairs(segments) do
    s[1], s[3] = s[1] - min_x, s[3] - min_x
  end

  return { boxes = boxes, segments = segments, width = max_x - min_x, height = max_y, root = root_box }
end

return M
