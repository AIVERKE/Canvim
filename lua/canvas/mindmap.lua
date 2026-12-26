-- Vista de mapa mental: dibuja el resultado de layout.build en el buffer,
-- resalta las cajas y resuelve qué caja está bajo el cursor.
local config = require("canvas.config")
local tree = require("canvas.tree")
local layout = require("canvas.layout")
local grid = require("canvas.grid")

local M = {}

local ns = vim.api.nvim_create_namespace("Canvim.map")
local ns_cur = vim.api.nvim_create_namespace("Canvim.map.current")

local function color_hl(color)
  return require("canvas.view").color_hl(color)
end

--- Columna en bytes de la celda (x, y) del último render.
local function bcol(st, y, x)
  local row = st.map_bytes and st.map_bytes[y]
  local line = st.map_lines and st.map_lines[y + 1] or ""
  if not row then
    return 0
  end
  return math.min(row[x] or #line, #line)
end

local function cell_at_cursor(st, buf)
  local win = vim.fn.bufwinid(buf)
  if win == -1 or not st.map_bytes then
    return nil
  end
  local pos = vim.api.nvim_win_get_cursor(win)
  local y, col = pos[1] - 1, pos[2]
  local row = st.map_bytes[y] or {}
  local x = 0
  for cx, b in pairs(row) do
    if b <= col and cx > x then
      x = cx
    end
  end
  -- Más allá del fin de línea: usar la columna virtual.
  if col >= #(st.map_lines[y + 1] or "") then
    x = vim.api.nvim_win_call(win, function()
      return vim.fn.virtcol(".") - 1
    end)
  end
  return x, y
end

local function contains(b, x, y)
  return x >= b.x and x < b.x + b.w and y >= b.y and y < b.y + b.h
end

local function distance(b, x, y)
  local dx = math.max(b.x - x, 0, x - (b.x + b.w - 1))
  local dy = math.max(b.y - y, 0, y - (b.y + b.h - 1))
  return dx + dy * 3
end

--- Caja bajo el cursor (o la más cercana).
---@return canvas.Box?
function M.box_at_cursor(st, buf)
  if not st.boxes or #st.boxes == 0 then
    return nil
  end
  local x, y = cell_at_cursor(st, buf)
  if not x then
    return nil
  end
  local best, best_d
  for _, b in ipairs(st.boxes) do
    if contains(b, x, y) then
      return b
    end
    local d = distance(b, x, y)
    if not best_d or d < best_d then
      best, best_d = b, d
    end
  end
  return best
end

--- Entrada con la misma forma que las del árbol: { item, parent, depth }.
function M.entry_at_cursor(st, buf)
  local b = M.box_at_cursor(st, buf)
  if not b then
    return nil
  end
  return { item = b.item, parent = b.parent, depth = b.depth, box = b }
end

local function put_cursor(st, buf, b)
  local win = vim.fn.bufwinid(buf)
  if win == -1 or not b then
    return
  end
  local row = b.y + 1
  vim.api.nvim_win_set_cursor(win, { row + 1, bcol(st, row, b.label_x or (b.x + 2)) })
end

-- Penalizaciones del encuadre: es peor ver una caja cortada que no verla.
local CUT, HIDDEN = 3, 1

--- Desplaza la ventana en horizontal para que la caja `b` se vea entera y
--- queden las menos cajas posibles cortadas por los bordes. Neovim solo
--- garantiza que se vea el cursor, no la caja.
---@param st canvas.State
---@param buf integer
---@param b canvas.Box
---@param prefer integer primera columna visible preferida
local function frame(st, buf, b, prefer)
  local win = vim.fn.bufwinid(buf)
  if win == -1 then
    return
  end
  vim.api.nvim_win_call(win, function()
    local width = vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
    local top = vim.fn.line("w0") - 1
    local bottom = top + vim.api.nvim_win_get_height(win) - 1

    local map_w = 0
    local rows = {} -- cajas en las filas visibles
    for _, o in ipairs(st.boxes) do
      map_w = math.max(map_w, o.x + o.w)
      if o ~= b and o.y <= bottom and o.y + o.h - 1 >= top then
        rows[#rows + 1] = o
      end
    end

    -- Rango de desplazamientos que muestran `b` entera; si no cabe en la
    -- ventana, se muestra desde su inicio.
    local hi = math.min(b.x, math.max(0, map_w - width))
    local lo = math.max(0, b.x + b.w - width)
    if b.w > width then
      lo, hi = b.x, b.x
    end

    local best, best_cost, best_d
    for left = lo, hi do
      local cost = 0
      for _, o in ipairs(rows) do
        local x1, x2 = o.x, o.x + o.w
        if x2 <= left or x1 >= left + width then
          cost = cost + HIDDEN
        elseif x1 < left or x2 > left + width then
          -- La columna actual tiene prioridad sobre todas las demás.
          local same_column = o.side == b.side and o.depth == b.depth
          cost = cost + CUT * (same_column and #rows + 1 or 1)
        end
      end
      local d = math.abs(left - prefer)
      if not best or cost < best_cost or (cost == best_cost and d < best_d) then
        best, best_cost, best_d = left, cost, d
      end
    end

    local view = vim.fn.winsaveview()
    if view.leftcol ~= best then
      view.leftcol = best
      vim.fn.winrestview(view)
    end
  end)
end

local function leftcol(buf)
  local win = vim.fn.bufwinid(buf)
  return win ~= -1 and vim.api.nvim_win_call(win, vim.fn.winsaveview).leftcol or 0
end

--- Lleva el cursor a la caja, la encuadra y la resalta.
local function go_to(st, buf, b)
  local left = leftcol(buf)
  put_cursor(st, buf, b)
  frame(st, buf, b, left)
  M.highlight_current(st, buf)
end

function M.highlight_current(st, buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, ns_cur, 0, -1)
  local b = M.box_at_cursor(st, buf)
  if not b then
    return
  end
  local opts = { hl_group = "CanvasCurrent", priority = 300 }
  for _, row in ipairs({ b.y, b.y + b.h - 1 }) do
    vim.api.nvim_buf_set_extmark(buf, ns_cur, row, bcol(st, row, b.x), vim.tbl_extend("force", opts, { end_col = bcol(st, row, b.x + b.w) }))
  end
  for row = b.y + 1, b.y + b.h - 2 do
    for _, x in ipairs({ b.x, b.x + b.w - 1 }) do
      vim.api.nvim_buf_set_extmark(buf, ns_cur, row, bcol(st, row, x), vim.tbl_extend("force", opts, { end_col = bcol(st, row, x + 1) }))
    end
  end
end

---@param st canvas.State
---@param buf integer
---@param opts? { focus?: string, center?: boolean }
function M.render(st, buf, opts)
  opts = opts or {}
  local items = tree.build(st.model)
  local win = vim.fn.bufwinid(buf)

  -- Caja enfocada antes de redibujar.
  local focus, focus_kind = opts.focus, nil
  local prev_cell
  if not focus and win ~= -1 then
    local b = M.box_at_cursor(st, buf)
    if b then
      focus, focus_kind = b.item.id, b.item.kind
    end
    local x, y = cell_at_cursor(st, buf)
    prev_cell = x and { x, y }
  end
  if opts.focus then
    tree.reveal(st.collapsed, items, opts.focus)
  end

  local title = vim.fn.fnamemodify(st.path or "Lienzo", ":t:r")
  local lay = layout.build(items, { collapsed = st.collapsed, title = title })
  local g = grid.new()
  for _, s in ipairs(lay.segments) do
    g:line(s[1], s[2], s[3], s[4])
  end
  for _, b in ipairs(lay.boxes) do
    g:box(b.x, b.y, b.w, b.h, b.style)
  end
  for _, b in ipairs(lay.boxes) do
    b.label_x = b.x + 2
    b.badge_x = g:text(b.label_x, b.y + 1, b.label)
    if b.badge ~= "" then
      g:text(b.badge_x, b.y + 1, b.badge)
    end
  end
  local lines, bytes = g:render()
  if #lay.boxes == 0 then
    lines = { "(lienzo vacío — pulsa " .. tostring(config.options.keymaps.add_child) .. " para crear un nodo)" }
    bytes = {}
  end

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = st.model:is_dirty()
  st.boxes, st.map_lines, st.map_bytes, st.map = lay.boxes, lines, bytes, {}

  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local function hl(row, x1, x2, group, prio)
    local s, e = bcol(st, row, x1), bcol(st, row, x2)
    if e > s then
      vim.api.nvim_buf_set_extmark(buf, ns, row, s, { end_col = e, hl_group = group, priority = prio })
    end
  end
  for _, s in ipairs(lay.segments) do
    if s[2] == s[4] then
      hl(s[2], math.min(s[1], s[3]), math.max(s[1], s[3]) + 1, "CanvasConnector", 100)
    else
      for row = math.min(s[2], s[4]), math.max(s[2], s[4]) do
        hl(row, s[1], s[1] + 1, "CanvasConnector", 100)
      end
    end
  end
  for _, b in ipairs(lay.boxes) do
    local item = b.item
    local node_hl = item.node and color_hl(item.node.color)
    local border, text
    if item.kind == "ref" then
      border, text = "CanvasRef", "CanvasRef"
    elseif b.depth == 0 then
      border, text = node_hl or "CanvasRoot", node_hl or "CanvasRoot"
    elseif item.kind == "group" then
      border, text = node_hl or "CanvasGroup", node_hl or "CanvasGroup"
    else
      border, text = node_hl or "CanvasBorder", node_hl
    end
    for row = b.y, b.y + b.h - 1 do
      hl(row, b.x, b.x + b.w, border, 200)
    end
    local mid = b.y + 1
    if text then
      hl(mid, b.label_x, b.badge_x, text, 210)
    else
      hl(mid, b.label_x, b.badge_x, "Normal", 210)
    end
    if b.badge ~= "" then
      hl(mid, b.badge_x, b.x + b.w - 1, "CanvasIcon", 220)
    end
    if st.mark and st.mark.id == item.id and item.kind ~= "ref" then
      hl(mid, b.label_x, b.badge_x, "CanvasMarked", 230)
    end
  end

  -- Restaurar el cursor.
  if win == -1 or #lay.boxes == 0 then
    return
  end
  local target
  if focus then
    for _, b in ipairs(lay.boxes) do
      if b.id == focus and (not focus_kind or b.item.kind == focus_kind) then
        target = target or b
      end
    end
    for _, b in ipairs(lay.boxes) do
      if not target and b.id == focus and b.item.kind ~= "ref" then
        target = b
      end
    end
  end
  if not target and prev_cell then
    local best_d
    for _, b in ipairs(lay.boxes) do
      local d = distance(b, prev_cell[1], prev_cell[2])
      if not best_d or d < best_d then
        target, best_d = b, d
      end
    end
  end
  target = target or lay.root
  local left = leftcol(buf)
  put_cursor(st, buf, target)
  if opts.center then
    vim.api.nvim_win_call(win, function()
      vim.cmd("normal! zz")
    end)
    left = target.x + math.floor(target.w / 2) - math.floor(vim.api.nvim_win_get_width(win) / 2)
  end
  frame(st, buf, target, left)
  M.highlight_current(st, buf)
end

--- Movimiento horizontal siguiendo la estructura: alejándose del centro va
--- al hijo más cercano en vertical; hacia el centro, al padre.
local function structural(st, cur, dir)
  local outward = (cur.side == "right" and dir == "right")
    or (cur.side == "left" and dir == "left")
    or cur.side == "root"
  if outward then
    local best, best_d
    for _, b in ipairs(st.boxes) do
      local is_child = b.parent and b.parent == cur.item and b.depth == cur.depth + 1
      local good_side = cur.side ~= "root" or b.side == dir
      if is_child and good_side then
        local d = math.abs(b.y - cur.y)
        if not best_d or d < best_d then
          best, best_d = b, d
        end
      end
    end
    return best
  end
  for _, b in ipairs(st.boxes) do
    if cur.parent and b.item == cur.parent then
      return b
    end
  end
end

--- Salta a otra caja en la dirección indicada.
---@param dir "left"|"right"|"up"|"down"
function M.move(st, buf, dir)
  local cur = M.box_at_cursor(st, buf)
  if not cur then
    return
  end
  if dir == "left" or dir == "right" then
    local b = structural(st, cur, dir)
    if b then
      go_to(st, buf, b)
      return
    end
  end
  if dir == "up" or dir == "down" then
    -- Primero la misma columna del mapa (mismo lado y nivel).
    local best, best_d
    for _, b in ipairs(st.boxes) do
      if b ~= cur and b.side == cur.side and b.depth == cur.depth then
        local d = b.y - cur.y
        if (dir == "down" and d > 0) or (dir == "up" and d < 0) then
          if not best_d or math.abs(d) < best_d then
            best, best_d = b, math.abs(d)
          end
        end
      end
    end
    if best then
      go_to(st, buf, best)
      return
    end
  end
  local cx, cy = cur.x + cur.w / 2, cur.y + 1
  local best, best_s
  for _, b in ipairs(st.boxes) do
    if b ~= cur then
      local bx, by = b.x + b.w / 2, b.y + 1
      local dx, dy = bx - cx, by - cy
      local ok, score
      if dir == "right" then
        ok, score = b.x >= cur.x + cur.w, dx + 4 * math.abs(dy)
      elseif dir == "left" then
        ok, score = b.x + b.w <= cur.x, -dx + 4 * math.abs(dy)
      elseif dir == "down" then
        ok, score = b.y > cur.y, 2 * dy + math.abs(dx)
      else
        ok, score = b.y < cur.y, -2 * dy + math.abs(dx)
      end
      if ok and (not best_s or score < best_s) then
        best, best_s = b, score
      end
    end
  end
  if best then
    go_to(st, buf, best)
  end
end

return M
