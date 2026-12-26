-- Buffer con la vista de árbol de un .canvas.
local config = require("canvas.config")
local model_mod = require("canvas.model")
local tree = require("canvas.tree")
local edit = require("canvas.edit")
local mindmap = require("canvas.mindmap")

local M = {}

local ns = vim.api.nvim_create_namespace("Canvim")

---@class canvas.State
---@field buf integer
---@field path string
---@field model canvas.Model
---@field collapsed table<string, boolean>
---@field map table<integer, canvas.Entry> línea (1-based) → entrada
---@field mark? { id: string, parent?: string }
---@field mode "map"|"tree"
---@field boxes? canvas.Box[] cajas del último render del mapa

---@class canvas.Entry
---@field item canvas.Item
---@field depth integer
---@field parent? canvas.Item
---@field parent_lnum? integer

---@type table<integer, canvas.State>
M.states = {}

------------------------------------------------------------------------------
-- Resaltado
------------------------------------------------------------------------------

local hex_groups = {}

function M.setup_highlights()
  local set = function(name, val)
    val.default = true
    vim.api.nvim_set_hl(0, name, val)
  end
  set("CanvasIcon", { link = "Special" })
  set("CanvasRef", { link = "Comment" })
  set("CanvasEdgeLabel", { link = "Comment" })
  set("CanvasLink", { link = "Comment" })
  set("CanvasGroup", { link = "Title" })
  set("CanvasEmpty", { link = "Comment" })
  set("CanvasMarked", { link = "Visual" })
  set("CanvasBorder", { link = "FloatBorder" })
  set("CanvasConnector", { link = "NonText" })
  set("CanvasRoot", { link = "Title" })
  set("CanvasCurrent", { link = "IncSearch" })
  for k, hex in pairs(config.options.colors) do
    set("CanvasColor" .. k, { fg = hex })
  end
  hex_groups = {}
end

local function color_hl(color)
  if type(color) ~= "string" or not color or color == "" then
    return nil
  end
  if color:match("^%d$") then
    return "CanvasColor" .. color
  end
  local hex = color:match("^#(%x%x%x%x%x%x)$")
  if not hex then
    return nil
  end
  local name = "CanvasHex" .. hex:lower()
  if not hex_groups[name] then
    vim.api.nvim_set_hl(0, name, { fg = "#" .. hex })
    hex_groups[name] = true
  end
  return name
end
M.color_hl = color_hl

------------------------------------------------------------------------------
-- Render
------------------------------------------------------------------------------

local function same_path(a, b)
  a, b = vim.fs.normalize(a), vim.fs.normalize(b)
  if vim.fn.has("win32") == 1 then
    return a:lower() == b:lower()
  end
  return a == b
end

---@param buf integer
---@param opts? { focus?: string, center?: boolean }
function M.render(buf, opts)
  local st = M.states[buf]
  if not st or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if st.mode == "map" then
    return mindmap.render(st, buf, opts)
  end
  return M.render_tree(buf, opts)
end

--- Vista de árbol (lista plegable).
function M.render_tree(buf, opts)
  opts = opts or {}
  local st = M.states[buf]
  vim.api.nvim_buf_clear_namespace(buf, vim.api.nvim_create_namespace("Canvim.map"), 0, -1)
  vim.api.nvim_buf_clear_namespace(buf, vim.api.nvim_create_namespace("Canvim.map.current"), 0, -1)
  st.boxes = nil
  local o = config.options
  local icons = o.icons
  local m = st.model
  local items = tree.build(m)

  -- Nodo bajo el cursor antes de redibujar, para volver a él.
  local win = vim.fn.bufwinid(buf)
  local cur_lnum = win ~= -1 and vim.api.nvim_win_get_cursor(win)[1] or 1
  local focus = opts.focus
  local focus_kind
  if not focus and st.map[cur_lnum] then
    focus = st.map[cur_lnum].item.id
    focus_kind = st.map[cur_lnum].item.kind
  end
  if opts.focus then
    tree.reveal(st.collapsed, items, opts.focus)
  end

  local lines, hls, virts, map = {}, {}, {}, {}
  local function emit(item, depth, parent, parent_lnum)
    local indent = string.rep(" ", depth * o.indent)
    local icon
    if item.kind == "ref" then
      icon = icons.ref
    elseif #item.children > 0 then
      icon = st.collapsed[item.id] and icons.closed or icons.open
    else
      icon = icons.leaf
    end
    local prefix = indent .. icon .. " "
    if item.kind == "group" then
      prefix = prefix .. icons.group .. " "
    end
    local edge = item.edge_label and item.edge_label ~= "" and ("[" .. item.edge_label .. "] ") or ""
    local label = item.node and tree.label(item.node) or ("(" .. item.id .. ")")
    local line = prefix .. edge .. label
    lines[#lines + 1] = line
    local lnum = #lines
    map[lnum] = { item = item, depth = depth, parent = parent, parent_lnum = parent_lnum }

    local l0 = lnum - 1
    hls[#hls + 1] = { l0, #indent, #indent + #icon, "CanvasIcon" }
    if edge ~= "" then
      hls[#hls + 1] = { l0, #prefix, #prefix + #edge, "CanvasEdgeLabel" }
    end
    local label_hl
    if item.kind == "ref" then
      label_hl = "CanvasRef"
    elseif item.kind == "group" then
      label_hl = color_hl(item.node and item.node.color) or "CanvasGroup"
    else
      label_hl = color_hl(item.node and item.node.color)
    end
    if label_hl then
      hls[#hls + 1] = { l0, #prefix + #edge, #line, label_hl }
    end
    if st.mark and st.mark.id == item.id and item.kind ~= "ref" then
      hls[#hls + 1] = { l0, #indent, #line, "CanvasMarked" }
    end
    if item.links and #item.links > 0 then
      local parts = {}
      for _, l in ipairs(item.links) do
        local other = m.by_id[l.id]
        local s = icons.edge .. " " .. (other and tree.label(other, 30) or l.id)
        if l.label and l.label ~= "" then
          s = s .. " (" .. l.label .. ")"
        end
        parts[#parts + 1] = s
      end
      virts[#virts + 1] = { l0, "  " .. table.concat(parts, "  ") }
    end

    if item.kind ~= "ref" and not st.collapsed[item.id] then
      for _, c in ipairs(item.children) do
        emit(c, depth + 1, item, lnum)
      end
    end
  end
  for _, item in ipairs(items) do
    emit(item, 0, nil, nil)
  end

  if #lines == 0 then
    lines = { "(lienzo vacío — pulsa " .. tostring(o.keymaps.add_child) .. " para crear un nodo)" }
    hls = { { 0, 0, #lines[1], "CanvasEmpty" } }
  end

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = m:is_dirty()
  st.map = map

  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, h in ipairs(hls) do
    vim.api.nvim_buf_set_extmark(buf, ns, h[1], h[2], { end_col = h[3], hl_group = h[4] })
  end
  for _, v in ipairs(virts) do
    vim.api.nvim_buf_set_extmark(buf, ns, v[1], 0, { virt_text = { { v[2], "CanvasLink" } } })
  end

  -- Restaurar el cursor.
  if win ~= -1 then
    local target
    if focus then
      for lnum, e in pairs(map) do
        if e.item.id == focus and (not focus_kind or e.item.kind == focus_kind) then
          if not target or lnum < target then
            target = lnum
          end
        end
      end
      if not target then
        for lnum, e in pairs(map) do
          if e.item.id == focus and (not target or lnum < target) then
            target = lnum
          end
        end
      end
    end
    target = math.min(target or cur_lnum, #lines)
    local col = 0
    if map[target] then
      col = map[target].depth * o.indent
    end
    vim.api.nvim_win_set_cursor(win, { target, col })
  end
end

------------------------------------------------------------------------------
-- Acciones
------------------------------------------------------------------------------

local function state(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  return M.states[buf], buf
end

local function entry_at_cursor(buf)
  local st = M.states[buf]
  local win = vim.fn.bufwinid(buf)
  if not st or win == -1 then
    return nil
  end
  if st.mode == "map" then
    return mindmap.entry_at_cursor(st, buf)
  end
  return st.map[vim.api.nvim_win_get_cursor(win)[1]]
end
M.entry_at_cursor = entry_at_cursor

--- La raíz virtual del mapa (varias raíces) no es un nodo del lienzo.
local function is_virtual(e)
  return e and e.item.kind == "virtual"
end

local function not_a_node()
  vim.notify("Es la raíz del mapa, no un nodo del lienzo", vim.log.levels.INFO, { title = "Canvim" })
end

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = "Canvim" })
end

--- Ejecuta una modificación del modelo y redibuja.
local function change(buf, fn, focus_fn)
  local st = M.states[buf]
  local ok, res = pcall(st.model.apply, st.model, fn)
  if not ok then
    notify(tostring(res), vim.log.levels.ERROR)
    return
  end
  M.render(buf, { focus = focus_fn and focus_fn(res) or nil })
  return res
end

M.actions = {}

function M.actions.edit(buf)
  local e = entry_at_cursor(buf)
  if not e then
    return
  end
  if is_virtual(e) then
    return not_a_node()
  end
  local item = e.item
  if item.kind == "ref" then
    M.render(buf, { focus = item.id })
    return
  end
  local node = item.node
  local field = model_mod.content_field(node)
  edit.open({
    title = tree.label(node, 50),
    text = node[field] or "",
    filetype = field == "text" and "markdown" or "text",
    on_save = function(text)
      local cur = M.states[buf] and M.states[buf].model:node(item.id)
      if not cur or text == (cur[field] or "") then
        return
      end
      change(buf, function(m)
        m:set_content(item.id, text)
      end)
    end,
  })
end

function M.actions.preview(buf)
  local e = entry_at_cursor(buf)
  if not e or not e.item.node then
    return
  end
  local node = e.item.node
  local field = model_mod.content_field(node)
  edit.preview(tree.label(node, 50), node[field] or "", field == "text" and "markdown" or "text")
end

function M.actions.toggle(buf)
  local st = M.states[buf]
  local e = entry_at_cursor(buf)
  if not e or e.item.kind == "ref" or is_virtual(e) or #e.item.children == 0 then
    return
  end
  st.collapsed[e.item.id] = not st.collapsed[e.item.id] or nil
  M.render(buf, { focus = e.item.id })
end

--- Pliega todo menos el primer nivel: así un lienzo con una sola raíz sigue
--- mostrando sus secciones en vez de quedar en una única línea.
function M.actions.collapse_all(buf)
  local st = M.states[buf]
  local items = tree.build(st.model)
  local function walk(list, depth)
    for _, it in ipairs(list) do
      if it.kind ~= "ref" and #it.children > 0 then
        st.collapsed[it.id] = depth > 0 or nil
        walk(it.children, depth + 1)
      end
    end
  end
  walk(items, 0)
  -- Volver al ancestro que queda visible (nivel 0 o 1) del nodo actual.
  local e = entry_at_cursor(buf)
  local focus
  if e and not is_virtual(e) then
    local path = tree.path(items, e.item.id)
    if path then
      focus = path[math.min(#path, 2)]
    end
  end
  M.render(buf, { focus = focus })
end

function M.actions.expand_all(buf)
  M.states[buf].collapsed = {}
  M.render(buf)
end

local function prompt_new(buf, title, create)
  edit.open({
    title = title,
    text = "",
    insert = true,
    on_save = function(text)
      if not M.states[buf] or text:match("^%s*$") then
        return
      end
      change(buf, function(m)
        return create(m, text)
      end, function(id)
        return id
      end)
    end,
  })
end

function M.actions.add_child(buf)
  local st = M.states[buf]
  local e = entry_at_cursor(buf)
  if not e then
    prompt_new(buf, "Nuevo nodo", function(m, text)
      return m:add_root(nil, text)
    end)
    return
  end
  local item = e.item
  st.collapsed[item.id] = nil
  if item.kind == "virtual" then
    prompt_new(buf, "Nuevo nodo raíz", function(m, text)
      return m:add_root(nil, text)
    end)
  elseif item.kind == "group" then
    prompt_new(buf, "Nuevo nodo en " .. tree.label(item.node, 40), function(m, text)
      return m:add_in_group(item.id, text)
    end)
  else
    prompt_new(buf, "Nuevo hijo de " .. tree.label(item.node, 40), function(m, text)
      return m:add_child(item.id, text)
    end)
  end
end

function M.actions.add_sibling(buf)
  local e = entry_at_cursor(buf)
  if not e then
    return M.actions.add_child(buf)
  end
  if is_virtual(e) then
    return M.actions.add_child(buf)
  end
  local parent = e.parent
  if parent and parent.kind == "virtual" then
    parent = nil
  end
  if parent and parent.kind == "group" then
    prompt_new(buf, "Nuevo nodo en " .. tree.label(parent.node, 40), function(m, text)
      return m:add_in_group(parent.id, text)
    end)
  elseif parent then
    prompt_new(buf, "Nuevo hijo de " .. tree.label(parent.node, 40), function(m, text)
      return m:add_child(parent.id, text)
    end)
  else
    prompt_new(buf, "Nuevo nodo raíz", function(m, text)
      return m:add_root(e.item.id, text)
    end)
  end
end

function M.actions.delete(buf)
  local st = M.states[buf]
  local e = entry_at_cursor(buf)
  if not e then
    return
  end
  if is_virtual(e) then
    return not_a_node()
  end
  local item = e.item
  if item.kind == "ref" then
    if e.parent and e.parent.kind == "node" then
      change(buf, function(m)
        m:unlink(e.parent.id, item.id)
      end)
      notify("Conexión eliminada (u para deshacer)")
    end
    return
  end
  if item.kind == "group" then
    change(buf, function(m)
      m:delete(item.id)
    end)
    notify("Grupo eliminado; su contenido se conserva (u para deshacer)")
    return
  end
  if #st.model:children(item.id) == 0 then
    change(buf, function(m)
      m:delete(item.id)
    end)
    return
  end
  vim.ui.select({ "Solo el nodo", "Nodo y subárbol" }, { prompt = "¿Qué borrar?" }, function(_, idx)
    if not idx or not M.states[buf] then
      return
    end
    local n = change(buf, function(m)
      return m:delete(item.id, { subtree = idx == 2 })
    end)
    if n then
      notify(("%d nodo(s) eliminado(s) (u para deshacer)"):format(n))
    end
  end)
end

function M.actions.mark(buf)
  local st = M.states[buf]
  local e = entry_at_cursor(buf)
  if not e or e.item.kind ~= "node" then
    return
  end
  if st.mark and st.mark.id == e.item.id then
    st.mark = nil
  else
    st.mark = { id = e.item.id, parent = e.parent and e.parent.kind == "node" and e.parent.id or nil }
    notify("Nodo marcado: ve al nuevo padre y pulsa " .. tostring(config.options.keymaps.move))
  end
  M.render(buf)
end

function M.actions.move(buf)
  local st = M.states[buf]
  local e = entry_at_cursor(buf)
  if not st.mark then
    notify("Primero marca un nodo con " .. tostring(config.options.keymaps.mark), vim.log.levels.WARN)
    return
  end
  if not e or e.item.kind == "group" or is_virtual(e) then
    notify("El destino debe ser un nodo", vim.log.levels.WARN)
    return
  end
  local mark = st.mark
  st.mark = nil
  change(buf, function(m)
    m:move(mark.id, e.item.id, mark.parent)
  end, function()
    return mark.id
  end)
end

--- Lista de nodos (en el orden del árbol, sin grupos ni repetidos) para elegir
--- uno. Usa Telescope si está instalado; si no, vim.ui.select.
---@param buf integer
---@param exclude string id que no se ofrece
---@param prompt string
---@param on_choice fun(id: string)
function M.pick_node(buf, exclude, prompt, on_choice)
  local st = M.states[buf]
  local entries = {}
  local function walk(items, depth)
    for _, it in ipairs(items) do
      if it.kind == "node" and it.id ~= exclude then
        local n = it.node
        local full = (n[model_mod.content_field(n)] or ""):gsub("%s+", " ")
        entries[#entries + 1] = {
          id = it.id,
          display = string.rep("  ", depth) .. tree.label(n, 70),
          ordinal = full,
        }
      end
      if it.kind ~= "ref" then
        walk(it.children, depth + (it.kind == "node" and 1 or 0))
      end
    end
  end
  walk(tree.build(st.model), 0)
  if #entries == 0 then
    notify("No hay otros nodos", vim.log.levels.WARN)
    return
  end

  local ok_t = pcall(require, "telescope")
  if ok_t then
    local pickers = require("telescope.pickers")
    local finders = require("telescope.finders")
    local conf = require("telescope.config").values
    local actions = require("telescope.actions")
    local action_state = require("telescope.actions.state")
    pickers
      .new({}, {
        prompt_title = prompt,
        finder = finders.new_table({
          results = entries,
          entry_maker = function(e)
            return { value = e.id, display = e.display, ordinal = e.ordinal }
          end,
        }),
        sorter = conf.generic_sorter({}),
        attach_mappings = function(prompt_buf)
          actions.select_default:replace(function()
            local sel = action_state.get_selected_entry()
            actions.close(prompt_buf)
            if sel then
              vim.schedule(function()
                on_choice(sel.value)
              end)
            end
          end)
          return true
        end,
      })
      :find()
    return
  end

  vim.ui.select(entries, {
    prompt = prompt,
    format_item = function(e)
      return e.display
    end,
  }, function(e)
    if e then
      on_choice(e.id)
    end
  end)
end

local CONNECT_KINDS = {
  { key = "out", text = "→  Flecha hacia ese nodo (queda como hijo de este)" },
  { key = "in", text = "←  Flecha desde ese nodo (este queda como su hijo)" },
  { key = "none", text = "↔  Línea sin flecha (solo relación)" },
}

--- Conecta el nodo actual con cualquier otro del lienzo.
function M.actions.connect(buf)
  local e = entry_at_cursor(buf)
  if not e or e.item.kind == "group" or is_virtual(e) then
    notify("Pon el cursor sobre un nodo", vim.log.levels.WARN)
    return
  end
  local id = e.item.id
  M.pick_node(buf, id, "Conectar «" .. tree.label(e.item.node, 40) .. "» con…", function(target)
    vim.ui.select(CONNECT_KINDS, {
      prompt = "Tipo de conexión",
      format_item = function(k)
        return k.text
      end,
    }, function(kind)
      if not kind then
        return
      end
      vim.ui.input({ prompt = "Etiqueta de la conexión (opcional): " }, function(label)
        if label == nil or not M.states[buf] then
          return
        end
        local from, to = id, target
        if kind.key == "in" then
          from, to = target, id
        end
        local ok = change(buf, function(m)
          m:connect(from, to, { undirected = kind.key == "none", label = vim.trim(label) })
          return true
        end, function()
          return id
        end)
        if ok then
          notify("Conectado con «" .. tree.label(M.states[buf].model:node(target), 40) .. "» (u para deshacer)")
        end
      end)
    end)
  end)
end

--- Lista las conexiones del nodo actual para quitarlas, etiquetarlas o
--- saltar al otro extremo.
function M.actions.connections(buf)
  local st = M.states[buf]
  local e = entry_at_cursor(buf)
  if not e or e.item.kind == "group" or is_virtual(e) then
    notify("Pon el cursor sobre un nodo", vim.log.levels.WARN)
    return
  end
  local id = e.item.id
  local list = {}
  for _, edge in ipairs(st.model:edges_of(id)) do
    local other = edge.fromNode == id and edge.toNode or edge.fromNode
    local dir = model_mod.edge_dir(edge)
    local arrow
    if dir == "none" then
      arrow = "↔"
    elseif (dir == "forward") == (edge.fromNode == id) then
      arrow = "→" -- el otro es hijo de este
    else
      arrow = "←" -- el otro es padre de este
    end
    local n = st.model:node(other)
    local text = arrow .. "  " .. (n and tree.label(n, 60) or other)
    if edge.label and edge.label ~= "" then
      text = text .. "  [" .. edge.label .. "]"
    end
    list[#list + 1] = { edge = edge, other = other, text = text }
  end
  if #list == 0 then
    notify("Este nodo no tiene conexiones")
    return
  end
  vim.ui.select(list, {
    prompt = "Conexiones (→ hijo · ← padre · ↔ relación)",
    format_item = function(c)
      return c.text
    end,
  }, function(c)
    if not c then
      return
    end
    vim.ui.select({ "Quitar la conexión", "Cambiar la etiqueta", "Ir al otro nodo" }, { prompt = c.text }, function(_, idx)
      if not idx or not M.states[buf] then
        return
      end
      if idx == 1 then
        change(buf, function(m)
          m:remove_edge(c.edge.id)
        end, function()
          return id
        end)
        notify("Conexión quitada (u para deshacer)")
      elseif idx == 2 then
        vim.ui.input({ prompt = "Etiqueta (vacío = sin etiqueta): ", default = c.edge.label or "" }, function(label)
          if label == nil or not M.states[buf] then
            return
          end
          change(buf, function(m)
            m:set_edge_label(c.edge.id, vim.trim(label))
          end, function()
            return id
          end)
        end)
      else
        M.render(buf, { focus = c.other })
      end
    end)
  end)
end

local COLOR_NAMES = { "Rojo", "Naranja", "Amarillo", "Verde", "Cian", "Morado" }

function M.actions.color(buf)
  local e = entry_at_cursor(buf)
  if not e or e.item.kind == "ref" or is_virtual(e) then
    return
  end
  local choices = { "Sin color" }
  for i, name in ipairs(COLOR_NAMES) do
    choices[#choices + 1] = i .. " · " .. name
  end
  choices[#choices + 1] = "Personalizado (#rrggbb)"
  local id = e.item.id
  vim.ui.select(choices, { prompt = "Color del nodo" }, function(_, idx)
    if not idx or not M.states[buf] then
      return
    end
    local function apply(c)
      change(buf, function(m)
        m:set_color(id, c)
      end)
    end
    if idx == 1 then
      apply(nil)
    elseif idx <= 7 then
      apply(tostring(idx - 1))
    else
      vim.ui.input({ prompt = "Color (#rrggbb): " }, function(input)
        if input and input:match("^#%x%x%x%x%x%x$") then
          apply(input:lower())
        elseif input then
          notify("Color inválido: " .. input, vim.log.levels.WARN)
        end
      end)
    end
  end)
end

function M.actions.parent(buf)
  local e = entry_at_cursor(buf)
  if e and e.parent then
    M.render(buf, { focus = e.parent.id })
  end
end

function M.actions.undo(buf)
  if M.states[buf].model:undo() then
    M.render(buf)
  else
    notify("Nada que deshacer")
  end
end

function M.actions.redo(buf)
  if M.states[buf].model:redo() then
    M.render(buf)
  else
    notify("Nada que rehacer")
  end
end

function M.actions.reload(buf)
  if vim.bo[buf].modified then
    local c = vim.fn.confirm("Hay cambios sin guardar. ¿Recargar desde disco?", "&Recargar\n&Cancelar", 2)
    if c ~= 1 then
      return
    end
  end
  vim.api.nvim_buf_call(buf, function()
    vim.cmd.edit({ bang = true })
  end)
end

--- Opciones de ventana según el modo.
local function window_opts(buf)
  local st = M.states[buf]
  local win = vim.fn.bufwinid(buf)
  if win == -1 then
    return
  end
  local wo = vim.wo[win]
  wo.wrap = false
  wo.foldenable = false
  wo.spell = false
  wo.list = false
  if st.mode == "map" then
    wo.cursorline = false
    wo.sidescrolloff = 0 -- el encuadre horizontal lo calcula mindmap.lua
    wo.scrolloff = 4
  else
    wo.cursorline = true
  end
end

local MAP_KEYS = { left = "left", right = "right", up = "up", down = "down" }

local function map_keys(buf, enable)
  for dir, lhs in pairs(config.options.map_keys or {}) do
    for _, key in ipairs(type(lhs) == "table" and lhs or { lhs }) do
      if enable then
        vim.keymap.set("n", key, function()
          mindmap.move(M.states[buf], buf, MAP_KEYS[dir])
        end, { buffer = buf, nowait = true, silent = true, desc = "canvas: mapa " .. dir })
      else
        pcall(vim.keymap.del, "n", key, { buffer = buf })
      end
    end
  end
end

---@param mode? "map"|"tree" sin valor alterna
function M.set_mode(buf, mode)
  local st = M.states[buf]
  if not st then
    return
  end
  local e = entry_at_cursor(buf)
  local focus = e and not is_virtual(e) and e.item.id or nil
  st.mode = mode or (st.mode == "map" and "tree" or "map")
  map_keys(buf, st.mode == "map")
  window_opts(buf)
  M.render(buf, { focus = focus, center = st.mode == "map" and focus == nil })
end

function M.actions.toggle_view(buf)
  M.set_mode(buf)
end

local HELP = {
  { "edit", "Editar nodo (en ↪ salta al original)" },
  { "preview", "Ver texto completo" },
  { "toggle", "Plegar / desplegar" },
  { "collapse_all", "Plegar todo" },
  { "expand_all", "Desplegar todo" },
  { "add_child", "Nuevo hijo" },
  { "add_sibling", "Nuevo hermano" },
  { "delete", "Borrar nodo (en ↪ borra la conexión)" },
  { "mark", "Marcar nodo para mover" },
  { "move", "Mover el marcado como hijo de este" },
  { "connect", "Conectar con cualquier otro nodo" },
  { "connections", "Ver / quitar / etiquetar conexiones" },
  { "color", "Cambiar color" },
  { "parent", "Ir al padre" },
  { "undo", "Deshacer" },
  { "redo", "Rehacer" },
  { "reload", "Recargar desde disco" },
  { "toggle_view", "Cambiar entre mapa mental y árbol" },
  { "help", "Esta ayuda" },
}

function M.actions.help(buf)
  local st = M.states[buf]
  local lines = {}
  if st and st.mode == "map" then
    lines[#lines + 1] = "Vista: mapa mental"
    lines[#lines + 1] = ("%-14s %s"):format("h j k l", "Ir a la caja de la izquierda / abajo / arriba / derecha")
  else
    lines[#lines + 1] = "Vista: árbol"
  end
  lines[#lines + 1] = ""
  for _, h in ipairs(HELP) do
    local lhs = config.options.keymaps[h[1]]
    if lhs then
      lhs = type(lhs) == "table" and table.concat(lhs, " ") or lhs
      lines[#lines + 1] = ("%-14s %s"):format(lhs, h[2])
    end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = (":w guarda el .canvas · :CanvasRaw muestra el JSON")
  edit.preview("Canvim — atajos", table.concat(lines, "\n"), "text", true)
end

------------------------------------------------------------------------------
-- Ciclo de vida del buffer
------------------------------------------------------------------------------

local function set_keymaps(buf)
  for action, lhs in pairs(config.options.keymaps) do
    if lhs and M.actions[action] then
      for _, key in ipairs(type(lhs) == "table" and lhs or { lhs }) do
        vim.keymap.set("n", key, function()
          M.actions[action](buf)
        end, { buffer = buf, nowait = true, silent = true, desc = "canvas: " .. action })
      end
    end
  end
end

--- Carga `path` en `buf` como vista de árbol (BufReadCmd).
---@param buf integer
---@param path string
function M.read(buf, path)
  local st = M.states[buf]
  local ok, m = pcall(model_mod.load, path)
  if not ok then
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
      "No se pudo abrir el lienzo:",
      "  " .. tostring(m),
      "",
      "Usa :CanvasRaw para ver y corregir el JSON.",
    })
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    vim.bo[buf].buftype = "nofile"
    -- Fuera del autocmd: un error dentro de BufReadCmd aborta el :edit.
    vim.schedule(function()
      notify(tostring(m), vim.log.levels.ERROR)
    end)
    return
  end
  -- Siempre: `:bdelete` borra los atajos locales pero conserva el número de
  -- buffer (y nuestro estado), así que al reabrirlo hay que ponerlos de nuevo.
  set_keymaps(buf)
  local first = not st
  if not st then
    st = { buf = buf, collapsed = {}, map = {}, mode = config.options.default_view == "tree" and "tree" or "map" }
    M.states[buf] = st
    vim.api.nvim_create_autocmd("BufWipeout", {
      buffer = buf,
      once = true,
      callback = function()
        M.states[buf] = nil
      end,
    })
    vim.api.nvim_create_autocmd("CursorMoved", {
      buffer = buf,
      callback = function()
        local s = M.states[buf]
        if s and s.mode == "map" then
          mindmap.highlight_current(s, buf)
        end
      end,
    })
  end
  map_keys(buf, st.mode == "map")
  st.path, st.model, st.mark = path, m, nil
  M.setup_highlights()
  local bo = vim.bo[buf]
  bo.buftype = "acwrite"
  bo.swapfile = false
  bo.undolevels = -1
  bo.filetype = "canvas"
  window_opts(buf)
  M.render(buf, { center = first and st.mode == "map" })
end

--- Guarda el lienzo (BufWriteCmd). Con otra ruta guarda una copia.
---@param buf integer
---@param afile string
function M.write(buf, afile)
  local st = M.states[buf]
  if not st then
    return
  end
  local target = vim.fn.fnamemodify(afile:gsub("^canvas://", ""), ":p")
  local as_copy = not same_path(target, st.path)
  local ok, err = st.model:save(as_copy and { path = target } or nil)
  if not ok and err == "changed" then
    local c = vim.fn.confirm(
      "El archivo cambió en disco desde que se abrió (¿Obsidian?).\n¿Sobrescribirlo?",
      "&Sobrescribir\n&Cancelar",
      2
    )
    if c ~= 1 then
      return
    end
    ok, err = st.model:save({ force = true })
  end
  if not ok then
    notify("No se pudo guardar: " .. tostring(err), vim.log.levels.ERROR)
    return
  end
  vim.bo[buf].modified = st.model:is_dirty()
  notify(("%s «%s»"):format(as_copy and "Copia guardada en" or "Guardado", vim.fn.fnamemodify(target, ":~:.")))
end

--- Estado del buffer que muestra `path`, si hay uno.
function M.find(path)
  for buf, st in pairs(M.states) do
    if st.path and same_path(st.path, path) then
      return st, buf
    end
  end
end

M.state = state
return M
