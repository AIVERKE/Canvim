-- Modelo de un archivo .canvas: carga, guardado, índices y operaciones de
-- edición con deshacer/rehacer.
local json = require("canvas.json")
local config = require("canvas.config")

local M = {}

---@class canvas.Model
---@field path string?
---@field doc table documento JSON (nodes, edges, y lo que traiga)
---@field by_id table<string, table>
---@field out table<string, table[]> aristas que salen de cada nodo
---@field inc table<string, table[]> aristas que llegan a cada nodo
---@field mtime table? { sec, nsec } del archivo al cargarlo/guardarlo
---@field saved string documento tal como está en disco
---@field undo_stack string[]
---@field redo_stack string[]
local Model = {}
Model.__index = Model

------------------------------------------------------------------------------
-- Utilidades
------------------------------------------------------------------------------

--- Dirección estructural de una arista según sus extremos (JSON Canvas:
--- `fromEnd` por defecto "none", `toEnd` por defecto "arrow").
---@return "forward"|"backward"|"none"
function M.edge_dir(e)
  local from_end = e.fromEnd or "none"
  local to_end = e.toEnd or "arrow"
  if to_end == "arrow" then
    return "forward"
  elseif from_end == "arrow" then
    return "backward"
  end
  return "none"
end

--- Lados de conexión entre dos nodos según su posición relativa.
---@return string from_side, string to_side
function M.sides(a, b)
  local ax, ay = a.x + a.width / 2, a.y + a.height / 2
  local bx, by = b.x + b.width / 2, b.y + b.height / 2
  local dx, dy = bx - ax, by - ay
  if math.abs(dx) / (a.width + b.width) > math.abs(dy) / (a.height + b.height) then
    if dx > 0 then
      return "right", "left"
    end
    return "left", "right"
  end
  if dy > 0 then
    return "bottom", "top"
  end
  return "top", "bottom"
end

local function stat_mtime(path)
  local st = vim.uv.fs_stat(path)
  return st and st.mtime or nil
end

local function same_mtime(a, b)
  return a and b and a.sec == b.sec and a.nsec == b.nsec
end

local function read_file(path)
  local f, err = io.open(path, "rb")
  if not f then
    return nil, err
  end
  local data = f:read("*a")
  f:close()
  return data
end

local function write_file(path, data)
  local tmp = path .. ".canvas-tmp"
  local f, err = io.open(tmp, "wb")
  if not f then
    return nil, err
  end
  f:write(data)
  f:close()
  local ok = vim.uv.fs_rename(tmp, path)
  if ok then
    return true
  end
  os.remove(tmp)
  -- En Windows el reemplazo falla si otro programa tiene el archivo abierto
  -- (EPERM/EBUSY): se escribe directamente sobre él.
  local g, gerr = io.open(path, "wb")
  if not g then
    return nil, gerr
  end
  g:write(data)
  g:close()
  return true
end

local function hex_id()
  local ok, bytes = pcall(vim.uv.random, 8)
  if ok and bytes then
    return (bytes:gsub(".", function(c)
      return ("%02x"):format(c:byte())
    end))
  end
  local t = {}
  for i = 1, 16 do
    t[i] = ("%x"):format(math.random(0, 15))
  end
  return table.concat(t)
end

local function normalize(doc)
  if type(doc) ~= "table" or json.is_array(doc) then
    error("el archivo no contiene un objeto JSON Canvas", 0)
  end
  for _, k in ipairs({ "nodes", "edges" }) do
    if doc[k] == nil then
      doc[k] = json.array()
    elseif not json.is_array(doc[k]) and next(doc[k]) == nil then
      doc[k] = json.array()
    elseif not json.is_array(doc[k]) then
      error(("'%s' debe ser una lista"):format(k), 0)
    end
  end
  return doc
end

------------------------------------------------------------------------------
-- Construcción
------------------------------------------------------------------------------

---@param str string contenido JSON (vacío = lienzo vacío)
---@param path? string
---@return canvas.Model
function M.from_string(str, path)
  local doc
  if str:match("^%s*$") then
    doc = json.object({ nodes = json.array(), edges = json.array() }, { "nodes", "edges" })
  else
    doc = json.decode(str)
  end
  normalize(doc)
  local m = setmetatable({ path = path, doc = doc, undo_stack = {}, redo_stack = {} }, Model)
  m:reindex()
  m.saved = m:encode()
  return m
end

--- Carga un .canvas. Un archivo inexistente da un lienzo vacío.
---@param path string
---@return canvas.Model
function M.load(path)
  local data = ""
  if vim.uv.fs_stat(path) then
    local d, err = read_file(path)
    if not d then
      error("no se pudo leer " .. path .. ": " .. tostring(err), 0)
    end
    data = d
  end
  local m = M.from_string(data, path)
  m.mtime = stat_mtime(path)
  -- Si el archivo no venía en el formato de Obsidian, guardarlo lo reformatea:
  -- eso no cuenta como un cambio del usuario.
  return m
end

function Model:reindex()
  self.by_id, self.out, self.inc = {}, {}, {}
  for _, n in ipairs(self.doc.nodes) do
    if n.id then
      self.by_id[n.id] = n
    end
  end
  for _, e in ipairs(self.doc.edges) do
    if e.fromNode then
      self.out[e.fromNode] = self.out[e.fromNode] or {}
      table.insert(self.out[e.fromNode], e)
    end
    if e.toNode then
      self.inc[e.toNode] = self.inc[e.toNode] or {}
      table.insert(self.inc[e.toNode], e)
    end
  end
end

---@return string
function Model:encode()
  return json.encode(self.doc)
end

function Model:node(id)
  return self.by_id[id]
end

function Model:is_dirty()
  return self:encode() ~= self.saved
end

------------------------------------------------------------------------------
-- Relaciones estructurales (las que forman el árbol)
------------------------------------------------------------------------------

--- Aristas en las que `id` es el padre: lista de { edge, child }.
function Model:child_links(id)
  local res = {}
  for _, e in ipairs(self.out[id] or {}) do
    if M.edge_dir(e) == "forward" then
      res[#res + 1] = { edge = e, child = e.toNode }
    end
  end
  for _, e in ipairs(self.inc[id] or {}) do
    if M.edge_dir(e) == "backward" then
      res[#res + 1] = { edge = e, child = e.fromNode }
    end
  end
  return res
end

--- Aristas en las que `id` es el hijo: lista de { edge, parent }.
function Model:parent_links(id)
  local res = {}
  for _, e in ipairs(self.inc[id] or {}) do
    if M.edge_dir(e) == "forward" then
      res[#res + 1] = { edge = e, parent = e.fromNode }
    end
  end
  for _, e in ipairs(self.out[id] or {}) do
    if M.edge_dir(e) == "backward" then
      res[#res + 1] = { edge = e, parent = e.toNode }
    end
  end
  return res
end

function Model:children(id)
  local res = {}
  for _, l in ipairs(self:child_links(id)) do
    if self.by_id[l.child] and l.child ~= id then
      res[#res + 1] = self.by_id[l.child]
    end
  end
  return res
end

--- ¿`target` se alcanza desde `id` siguiendo aristas estructurales?
function Model:reaches(id, target)
  local seen, stack = { [id] = true }, { id }
  while #stack > 0 do
    local cur = table.remove(stack)
    if cur == target then
      return true
    end
    for _, l in ipairs(self:child_links(cur)) do
      if not seen[l.child] then
        seen[l.child] = true
        stack[#stack + 1] = l.child
      end
    end
  end
  return false
end

------------------------------------------------------------------------------
-- Historial
------------------------------------------------------------------------------

--- Ejecuta una modificación guardando el estado previo para deshacer.
--- Si `fn` falla, el documento queda como estaba y el error se propaga.
function Model:apply(fn)
  local before = self:encode()
  local ok, res = pcall(fn, self)
  if not ok then
    self.doc = normalize(json.decode(before))
    self:reindex()
    error(res, 0)
  end
  self:reindex()
  if self:encode() ~= before then
    table.insert(self.undo_stack, before)
    local limit = config.options.undo_limit or 100
    while #self.undo_stack > limit do
      table.remove(self.undo_stack, 1)
    end
    self.redo_stack = {}
  end
  return res
end

local function swap(self, from, to)
  if #from == 0 then
    return false
  end
  table.insert(to, self:encode())
  self.doc = normalize(json.decode(table.remove(from)))
  self:reindex()
  return true
end

function Model:undo()
  return swap(self, self.undo_stack, self.redo_stack)
end

function Model:redo()
  return swap(self, self.redo_stack, self.undo_stack)
end

------------------------------------------------------------------------------
-- Guardado
------------------------------------------------------------------------------

---@param opts? { force?: boolean, path?: string }
---@return boolean ok, string? err  err == "changed" si el archivo cambió en disco
function Model:save(opts)
  opts = opts or {}
  local data = self:encode()
  local target = opts.path or self.path
  if not target then
    return false, "el lienzo no tiene ruta"
  end
  local as_copy = opts.path ~= nil and opts.path ~= self.path
  if not as_copy and not opts.force and self.mtime then
    local now = stat_mtime(target)
    if now and not same_mtime(now, self.mtime) then
      return false, "changed"
    end
  end
  local ok, err = write_file(target, data)
  if not ok then
    return false, tostring(err)
  end
  if not as_copy then
    self.saved = data
    self.mtime = stat_mtime(target)
  end
  return true
end

------------------------------------------------------------------------------
-- Operaciones (llamar dentro de Model:apply)
------------------------------------------------------------------------------

function Model:new_id()
  local id
  repeat
    id = hex_id()
  until not self.by_id[id]
  return id
end

--- Alto aproximado (px) que necesita un texto en un nodo de `width` px.
local function estimate_height(text, width, min)
  local chars_per_line = math.max(10, math.floor((width - 24) / 9))
  local lines = 0
  for line in (text .. "\n"):gmatch("(.-)\n") do
    lines = lines + math.max(1, math.ceil(vim.fn.strchars(line) / chars_per_line))
  end
  return math.max(min, lines * 24 + 36)
end

--- Crea un nodo de texto y lo devuelve (sin aristas).
function Model:add_node(fields)
  local nn = config.options.new_node
  local node = json.object({
    id = fields.id or self:new_id(),
    type = fields.type or "text",
    text = fields.text,
    x = math.floor(fields.x or 0),
    y = math.floor(fields.y or 0),
    width = fields.width or nn.width,
    height = fields.height or estimate_height(fields.text or "", fields.width or nn.width, nn.height),
    color = fields.color,
  })
  table.insert(self.doc.nodes, node)
  self:reindex()
  return node
end

--- Crea una arista estructural padre → hijo.
function Model:add_edge(from_id, to_id, label)
  local a, b = self.by_id[from_id], self.by_id[to_id]
  if not a or not b then
    error("nodo inexistente", 0)
  end
  local fs, ts = M.sides(a, b)
  local edge = json.object({ id = self:new_id(), fromNode = from_id, fromSide = fs, toNode = to_id, toSide = ts, label = label })
  table.insert(self.doc.edges, edge)
  self:reindex()
  return edge
end

--- Conecta dos nodos cualesquiera.
---@param from_id string
---@param to_id string
---@param opts? { undirected?: boolean, label?: string }
---@return table edge
function Model:connect(from_id, to_id, opts)
  opts = opts or {}
  if from_id == to_id then
    error("un nodo no se puede conectar consigo mismo", 0)
  end
  local label = opts.label
  if label == "" then
    label = nil
  end
  for _, e in ipairs(self.doc.edges) do
    local same = (e.fromNode == from_id and e.toNode == to_id)
      or (opts.undirected and e.fromNode == to_id and e.toNode == from_id)
    if same and (M.edge_dir(e) == "none") == (opts.undirected == true) then
      error("esos nodos ya están conectados así", 0)
    end
  end
  local edge = self:add_edge(from_id, to_id, label)
  if opts.undirected then
    edge.toEnd = "none"
  end
  return edge
end

--- Todas las aristas que tocan a `id`.
function Model:edges_of(id)
  local res = {}
  for _, e in ipairs(self.doc.edges) do
    if e.fromNode == id or e.toNode == id then
      res[#res + 1] = e
    end
  end
  return res
end

function Model:remove_edge(edge_id)
  local edges = json.array()
  local found = false
  for _, e in ipairs(self.doc.edges) do
    if e.id == edge_id then
      found = true
    else
      edges[#edges + 1] = e
    end
  end
  if not found then
    error("conexión inexistente", 0)
  end
  self.doc.edges = edges
  self:reindex()
end

function Model:set_edge_label(edge_id, label)
  for _, e in ipairs(self.doc.edges) do
    if e.id == edge_id then
      e.label = (label ~= "" and label) or nil
      return
    end
  end
  error("conexión inexistente", 0)
end

--- Nodo nuevo como hijo de `parent_id`: a la derecha del padre, o debajo
--- del hijo más bajo si ya tiene hijos.
---@return string id del nodo nuevo
function Model:add_child(parent_id, text)
  local p = self.by_id[parent_id]
  if not p then
    error("nodo inexistente: " .. tostring(parent_id), 0)
  end
  local nn = config.options.new_node
  local x, y = p.x + p.width + nn.gap, p.y
  local lowest
  for _, c in ipairs(self:children(parent_id)) do
    if not lowest or c.y + c.height > lowest.y + lowest.height then
      lowest = c
    end
  end
  if lowest then
    x, y = lowest.x, lowest.y + lowest.height + nn.vgap
  end
  local node = self:add_node({ text = text, x = x, y = y })
  self:add_edge(parent_id, node.id)
  return node.id
end

--- Nodo nuevo sin padre: debajo de `near_id` o, sin él, debajo de todo el
--- lienzo.
function Model:add_root(near_id, text)
  local n = near_id and self.by_id[near_id]
  local vgap = config.options.new_node.vgap
  local x, y = 0, 0
  if n then
    x, y = n.x, n.y + n.height + vgap
  elseif #self.doc.nodes > 0 then
    x, y = math.huge, -math.huge
    for _, o in ipairs(self.doc.nodes) do
      x = math.min(x, o.x)
      y = math.max(y, o.y + o.height + vgap)
    end
  end
  return self:add_node({ text = text, x = x, y = y }).id
end

--- Nodos (no grupos) cuyo centro está dentro del grupo.
function Model:group_members(gid)
  local g = self.by_id[gid]
  local res = {}
  if not g then
    return res
  end
  for _, n in ipairs(self.doc.nodes) do
    if n.id ~= gid and n.type ~= "group" then
      local cx, cy = n.x + n.width / 2, n.y + n.height / 2
      if cx >= g.x and cx <= g.x + g.width and cy >= g.y and cy <= g.y + g.height then
        res[#res + 1] = n
      end
    end
  end
  return res
end

--- Nodo nuevo dentro de un grupo, debajo de su contenido. Agranda el grupo
--- si hace falta.
function Model:add_in_group(gid, text)
  local g = self.by_id[gid]
  if not g then
    error("grupo inexistente", 0)
  end
  local nn = config.options.new_node
  local x, y = g.x + nn.vgap, g.y + nn.vgap
  for _, n in ipairs(self:group_members(gid)) do
    if n.y + n.height + nn.vgap > y then
      x, y = n.x, n.y + n.height + nn.vgap
    end
  end
  local node = self:add_node({ text = text, x = x, y = y })
  if node.y + node.height + nn.vgap > g.y + g.height then
    g.height = node.y + node.height + nn.vgap - g.y
  end
  if node.x + node.width + nn.vgap > g.x + g.width then
    g.width = node.x + node.width + nn.vgap - g.x
  end
  return node.id
end

--- Cambia el contenido principal de un nodo (texto, archivo, url o etiqueta).
function Model:set_content(id, value)
  local n = self.by_id[id]
  if not n then
    error("nodo inexistente", 0)
  end
  local field = M.content_field(n)
  n[field] = value
end

---@return "text"|"file"|"url"|"label"
function M.content_field(n)
  if n.type == "file" then
    return "file"
  elseif n.type == "link" then
    return "url"
  elseif n.type == "group" then
    return "label"
  end
  return "text"
end

function Model:set_color(id, color)
  local n = self.by_id[id]
  if not n then
    error("nodo inexistente", 0)
  end
  n.color = color
end

--- Borra un nodo y sus aristas. Con `subtree`, también los descendientes que
--- no cuelgan de ningún nodo fuera del subárbol.
---@return integer cantidad de nodos borrados
function Model:delete(id, opts)
  opts = opts or {}
  local set = { [id] = true }
  if opts.subtree then
    local changed = true
    while changed do
      changed = false
      for cur in pairs(vim.deepcopy(set)) do
        for _, l in ipairs(self:child_links(cur)) do
          local c = l.child
          if not set[c] then
            local all_inside = true
            for _, pl in ipairs(self:parent_links(c)) do
              if not set[pl.parent] then
                all_inside = false
                break
              end
            end
            if all_inside then
              set[c] = true
              changed = true
            end
          end
        end
      end
    end
  end
  local count = 0
  local nodes = json.array()
  for _, n in ipairs(self.doc.nodes) do
    if set[n.id] then
      count = count + 1
    else
      nodes[#nodes + 1] = n
    end
  end
  local edges = json.array()
  for _, e in ipairs(self.doc.edges) do
    if not set[e.fromNode] and not set[e.toNode] then
      edges[#edges + 1] = e
    end
  end
  self.doc.nodes, self.doc.edges = nodes, edges
  self:reindex()
  return count
end

--- Borra las aristas estructurales parent → child.
function Model:unlink(parent_id, child_id)
  local drop = {}
  for _, l in ipairs(self:child_links(parent_id)) do
    if l.child == child_id then
      drop[l.edge] = true
    end
  end
  local edges = json.array()
  for _, e in ipairs(self.doc.edges) do
    if not drop[e] then
      edges[#edges + 1] = e
    end
  end
  self.doc.edges = edges
  self:reindex()
end

--- Cuelga `id` de `new_parent`, quitándolo de `old_parent` (si se indica).
function Model:move(id, new_parent, old_parent)
  if id == new_parent then
    error("un nodo no puede ser su propio padre", 0)
  end
  if not self.by_id[id] or not self.by_id[new_parent] then
    error("nodo inexistente", 0)
  end
  if self:reaches(id, new_parent) then
    error("no se puede mover un nodo dentro de su propio subárbol", 0)
  end
  if old_parent then
    self:unlink(old_parent, id)
  end
  for _, l in ipairs(self:child_links(new_parent)) do
    if l.child == id then
      return
    end
  end
  self:add_edge(new_parent, id)
end

return M
