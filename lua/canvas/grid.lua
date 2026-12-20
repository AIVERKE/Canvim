-- Lienzo de celdas para dibujar con caracteres.
--
-- Las líneas y los bordes de las cajas se guardan como máscaras de dirección
-- por celda (arriba, abajo, izquierda, derecha) y se convierten al carácter
-- de dibujo correspondiente al final, así los cruces salen solos: una línea
-- que llega al borde de una caja produce `┤`, dos ramas producen `┬`, etc.
-- El texto ocupa celdas según su ancho en pantalla (un emoji ocupa dos).
local M = {}

local U, D, L, R = 1, 2, 4, 8
M.U, M.D, M.L, M.R = U, D, L, R

local CHARS = {
  normal = {
    [L + R] = "─", [L] = "─", [R] = "─",
    [U + D] = "│", [U] = "│", [D] = "│",
    [R + D] = "╭", [L + D] = "╮", [U + R] = "╰", [U + L] = "╯",
    [U + D + R] = "├", [U + D + L] = "┤", [L + R + D] = "┬", [L + R + U] = "┴",
    [U + D + L + R] = "┼",
  },
  dashed = {
    [L + R] = "┄", [U + D] = "┆",
  },
  double = {
    [L + R] = "═", [U + D] = "║",
    [R + D] = "╔", [L + D] = "╗", [U + R] = "╚", [U + L] = "╝",
    -- borde doble con una línea simple que llega
    [U + D + R] = "╟", [U + D + L] = "╢", [L + R + D] = "╤", [L + R + U] = "╧",
  },
}

---@class canvas.Grid
---@field rows table<integer, table<integer, table>>
local Grid = {}
Grid.__index = Grid

function M.new()
  return setmetatable({ rows = {}, max_x = -1, max_y = -1 }, Grid)
end

function Grid:cell(x, y)
  local row = self.rows[y]
  if not row then
    row = {}
    self.rows[y] = row
  end
  local c = row[x]
  if not c then
    c = {}
    row[x] = c
  end
  if x > self.max_x then
    self.max_x = x
  end
  if y > self.max_y then
    self.max_y = y
  end
  return c
end

local function add_mask(c, mask, style)
  c.mask = bit.bor(c.mask or 0, mask)
  if style and style ~= "normal" then
    c.style = style
  end
end

--- Línea horizontal o vertical entre dos puntos (inclusive).
function Grid:line(x1, y1, x2, y2, style)
  if y1 == y2 then
    if x1 > x2 then
      x1, x2 = x2, x1
    end
    for x = x1, x2 do
      local m = 0
      if x > x1 then
        m = bit.bor(m, L)
      end
      if x < x2 then
        m = bit.bor(m, R)
      end
      if x1 == x2 then
        m = L + R
      end
      add_mask(self:cell(x, y1), m, style)
    end
  elseif x1 == x2 then
    if y1 > y2 then
      y1, y2 = y2, y1
    end
    for y = y1, y2 do
      local m = 0
      if y > y1 then
        m = bit.bor(m, U)
      end
      if y < y2 then
        m = bit.bor(m, D)
      end
      add_mask(self:cell(x1, y), m, style)
    end
  else
    error("solo líneas horizontales o verticales", 0)
  end
end

--- Borde de una caja de `w` × `h` celdas con esquina superior izquierda en (x, y).
function Grid:box(x, y, w, h, style)
  local x2, y2 = x + w - 1, y + h - 1
  self:line(x, y, x2, y, style)
  self:line(x, y2, x2, y2, style)
  self:line(x, y, x, y2, style)
  self:line(x2, y, x2, y2, style)
end

--- Ancho en pantalla de un texto.
function M.width(s)
  return vim.fn.strdisplaywidth(s)
end

--- Escribe texto desde (x, y). Devuelve la celda siguiente al último carácter.
function Grid:text(x, y, s)
  local prev
  for _, ch in ipairs(vim.fn.split(s, "\\zs")) do
    local w = M.width(ch)
    if w == 0 and prev then
      prev.ch = prev.ch .. ch -- marca combinante / selector de variante
    else
      local c = self:cell(x, y)
      c.ch, c.mask, c.cont = ch, nil, nil
      prev = c
      for i = 1, w - 1 do
        local cc = self:cell(x + i, y)
        cc.ch, cc.mask, cc.cont = nil, nil, true
      end
      x = x + math.max(w, 1)
    end
  end
  return x
end

local function glyph(c)
  if c.ch then
    return c.ch
  end
  if c.mask and c.mask > 0 then
    local set = CHARS[c.style or "normal"]
    return (set and set[c.mask]) or CHARS.normal[c.mask] or "+"
  end
  return " "
end

--- Convierte el lienzo en líneas de texto.
---@return string[] lines, table<integer, table<integer, integer>> byte  byte[y][x] = columna en bytes (0-based) de la celda
function Grid:render()
  local lines, byte = {}, {}
  for y = 0, self.max_y do
    local row = self.rows[y] or {}
    local parts, offs, pos = {}, {}, 0
    local last = -1
    for x = 0, self.max_x do
      local c = row[x]
      if c and (c.ch or c.cont or (c.mask and c.mask > 0)) then
        last = x
      end
    end
    for x = 0, last do
      local c = row[x]
      offs[x] = pos
      if not (c and c.cont) then
        local g = c and glyph(c) or " "
        parts[#parts + 1] = g
        pos = pos + #g
      end
    end
    offs[last + 1] = pos
    lines[y + 1] = table.concat(parts)
    byte[y] = offs
  end
  return lines, byte
end

return M
