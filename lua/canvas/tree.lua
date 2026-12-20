-- Convierte el grafo del lienzo en un árbol para mostrarlo.
--
-- * Las aristas con flecha definen padre → hijo.
-- * Las aristas sin flecha en ningún extremo no estructuran: se muestran como
--   anotaciones ("links") en ambos nodos.
-- * Un nodo que ya apareció (varios padres o ciclos) se muestra como
--   referencia (`kind = "ref"`) y no se expande otra vez.
-- * Los grupos contienen a las raíces cuyo centro cae dentro de ellos.
local config = require("canvas.config")
local model_mod = require("canvas.model")

local M = {}

---@class canvas.Item
---@field kind "node"|"group"|"ref"
---@field id string
---@field node table
---@field children canvas.Item[]
---@field edge_label string? etiqueta de la arista que lo une a su padre
---@field links { id: string, label: string? }[]? aristas sin dirección

local function by_position(a, b)
  if a.y ~= b.y then
    return a.y < b.y
  end
  if a.x ~= b.x then
    return a.x < b.x
  end
  return tostring(a.id) < tostring(b.id)
end

local function strip_markdown(s)
  s = s:gsub("^%s*#+%s*", "") -- encabezados
  s = s:gsub("^%s*>%s*", "") -- citas
  s = s:gsub("^%s*[-*+]%s+%[.%]%s+", "") -- tareas
  s = s:gsub("^%s*[-*+]%s+", "") -- viñetas
  s = s:gsub("%[%[([^%]|]-)|([^%]]-)%]%]", "%2") -- [[nota|alias]]
  s = s:gsub("%[%[([^%]]-)%]%]", "%1") -- [[nota]]
  s = s:gsub("!?%[([^%]]-)%]%b()", "%1") -- [texto](url)
  s = s:gsub("%*%*", ""):gsub("__", ""):gsub("`", ""):gsub("~~", ""):gsub("==", "")
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  return s
end

--- Primera línea con contenido del texto, sin marcas markdown.
---@return string label, boolean more si hay más contenido
function M.text_label(text)
  local lines = vim.split(text or "", "\n", { plain = true })
  local first, idx
  for i, line in ipairs(lines) do
    if not line:match("^%s*$") and not line:match("^%s*```") and not line:match("^%s*~~~") then
      local s = strip_markdown(line)
      if s ~= "" then
        first, idx = s, i
        break
      end
    end
  end
  if not first then
    return "", false
  end
  local more = false
  for i = idx + 1, #lines do
    if not lines[i]:match("^%s*$") and not lines[i]:match("^%s*```%s*$") then
      more = true
      break
    end
  end
  return first, more
end

local function truncate(s, max)
  if vim.fn.strchars(s) > max then
    return vim.fn.strcharpart(s, 0, max - 1) .. "…", true
  end
  return s, false
end

--- Etiqueta de un nodo para el árbol.
---@param node table
---@param max? integer
---@return string
function M.label(node, max)
  max = max or config.options.max_label
  local icons = config.options.icons
  if node.type == "file" then
    local name = vim.fn.fnamemodify(node.file or "", ":t")
    return icons.file .. " " .. truncate(name ~= "" and name or "(archivo)", max)
  elseif node.type == "link" then
    return icons.link .. " " .. truncate(node.url or "(enlace)", max)
  elseif node.type == "group" then
    return (truncate(node.label and node.label ~= "" and node.label or "(grupo)", max))
  end
  local text, more = M.text_label(node.text)
  if text == "" then
    return "(vacío)"
  end
  local s, cut = truncate(text, max)
  if more and not cut then
    s = s .. " …"
  end
  return s
end

--- ¿El rectángulo `inner` está completamente dentro de `outer`?
local function contains(outer, inner)
  return inner.x >= outer.x
    and inner.y >= outer.y
    and inner.x + inner.width <= outer.x + outer.width
    and inner.y + inner.height <= outer.y + outer.height
end

local function center_in(g, n)
  local cx, cy = n.x + n.width / 2, n.y + n.height / 2
  return cx >= g.x and cx <= g.x + g.width and cy >= g.y and cy <= g.y + g.height
end

local function smallest(groups, pred)
  local best
  for _, g in ipairs(groups) do
    if pred(g) and (not best or g.width * g.height < best.width * best.height) then
      best = g
    end
  end
  return best
end

--- Ids desde el primer nivel hasta la primera aparición (no referencia) de `id`.
---@return string[]? path
function M.path(items, id, acc)
  acc = acc or {}
  for _, item in ipairs(items) do
    table.insert(acc, item.id)
    if item.id == id and item.kind ~= "ref" then
      return acc
    end
    if M.path(item.children, id, acc) then
      return acc
    end
    table.remove(acc)
  end
  return nil
end

--- Abre (en `collapsed`) los ancestros de `id` para que sea visible.
function M.reveal(collapsed, items, id)
  local path = M.path(items, id)
  if not path then
    return false
  end
  for i = 1, #path - 1 do
    collapsed[path[i]] = nil
  end
  return true
end

--- Cantidad de descendientes de un item (las referencias cuentan, pero no
--- se recorren).
function M.count(item)
  local n = 0
  for _, c in ipairs(item.children) do
    n = n + 1 + (c.kind ~= "ref" and M.count(c) or 0)
  end
  return n
end

---@param m canvas.Model
---@return canvas.Item[] items de primer nivel
function M.build(m)
  local nodes = m.doc.nodes
  local is_group = {}
  local groups, plain = {}, {}
  for _, n in ipairs(nodes) do
    if n.id then
      if n.type == "group" then
        is_group[n.id] = true
        groups[#groups + 1] = n
      else
        plain[#plain + 1] = n
      end
    end
  end

  -- Hijos estructurales y anotaciones.
  local children, has_parent, links = {}, {}, {}
  for _, e in ipairs(m.doc.edges) do
    local a, b = e.fromNode, e.toNode
    if m.by_id[a] and m.by_id[b] and a ~= b then
      local dir = model_mod.edge_dir(e)
      if is_group[a] or is_group[b] or dir == "none" then
        links[a] = links[a] or {}
        links[b] = links[b] or {}
        table.insert(links[a], { id = b, label = e.label })
        table.insert(links[b], { id = a, label = e.label })
      else
        local parent, child = a, b
        if dir == "backward" then
          parent, child = b, a
        end
        children[parent] = children[parent] or {}
        table.insert(children[parent], { id = child, label = e.label })
        has_parent[child] = true
      end
    end
  end
  for _, list in pairs(children) do
    table.sort(list, function(x, y)
      return by_position(m.by_id[x.id], m.by_id[y.id])
    end)
  end

  local visited = {}
  local function visit(id, edge_label)
    if visited[id] then
      return { kind = "ref", id = id, node = m.by_id[id], children = {}, edge_label = edge_label }
    end
    visited[id] = true
    local item = { kind = "node", id = id, node = m.by_id[id], children = {}, edge_label = edge_label, links = links[id] }
    for _, c in ipairs(children[id] or {}) do
      table.insert(item.children, visit(c.id, c.label))
    end
    return item
  end

  -- Contenedores: grupo padre de cada grupo y grupo de cada nodo.
  local container = {}
  for _, g in ipairs(groups) do
    local parent = smallest(groups, function(o)
      return o ~= g and contains(o, g) and not (contains(g, o) and o.id > g.id)
    end)
    container[g.id] = parent and parent.id or nil
  end
  local members = {} -- gid → { nodos o grupos }
  local top = {}
  local function place(n)
    local gid = container[n.id]
    if gid then
      members[gid] = members[gid] or {}
      table.insert(members[gid], n)
    else
      table.insert(top, n)
    end
  end
  for _, g in ipairs(groups) do
    place(g)
  end
  for _, n in ipairs(plain) do
    if not has_parent[n.id] then
      local g = smallest(groups, function(o)
        return center_in(o, n)
      end)
      container[n.id] = g and g.id or nil
      place(n)
    end
  end

  local group_items = {}
  local function build_level(list)
    table.sort(list, by_position)
    local res = {}
    for _, n in ipairs(list) do
      if n.type == "group" then
        local item = { kind = "group", id = n.id, node = n, children = {}, links = links[n.id] }
        group_items[n.id] = item
        item.children = build_level(members[n.id] or {})
        res[#res + 1] = item
      else
        res[#res + 1] = visit(n.id)
      end
    end
    return res
  end
  local roots = build_level(top)

  -- Nodos que solo forman ciclos: se añaden como raíces extra.
  local rest = {}
  for _, n in ipairs(plain) do
    if not visited[n.id] then
      rest[#rest + 1] = n
    end
  end
  table.sort(rest, by_position)
  for _, n in ipairs(rest) do
    if not visited[n.id] then
      local g = smallest(groups, function(o)
        return center_in(o, n)
      end)
      local item = visit(n.id)
      if g and group_items[g.id] then
        table.insert(group_items[g.id].children, item)
      else
        table.insert(roots, item)
      end
    end
  end

  return roots
end

return M
