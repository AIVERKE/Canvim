-- JSON para archivos .canvas.
--
-- `vim.json` pierde el orden de las claves y no distingue `[]` de `{}`, así que
-- aquí hay un decodificador propio que recuerda el orden original de cada
-- objeto (en su metatabla) y un codificador que reproduce el formato que
-- escribe Obsidian: un nodo/arista por línea, tabuladores y sin espacios.
local M = {}

local ARRAY_MT = { __canvas_json = "array" }

--- Orden de claves que usa Obsidian para objetos nuevos (sin orden original).
M.ORDER = {
  nodes = {
    "id", "type", "text", "file", "subpath", "url", "x", "y", "width", "height",
    "color", "label", "background", "backgroundStyle",
  },
  edges = { "id", "fromNode", "fromSide", "fromEnd", "toNode", "toSide", "toEnd", "color", "label" },
  top = { "nodes", "edges" },
}

---@param t? table
---@return table
function M.array(t)
  return setmetatable(t or {}, ARRAY_MT)
end

---@param t? table
---@param keys? string[] orden original de las claves
---@return table
function M.object(t, keys)
  return setmetatable(t or {}, { __canvas_json = "object", __keys = keys })
end

function M.is_array(t)
  if type(t) ~= "table" then
    return false
  end
  local mt = getmetatable(t)
  if mt then
    return mt.__canvas_json == "array"
  end
  return next(t) ~= nil and vim.islist(t)
end

------------------------------------------------------------------------------
-- Decodificador
------------------------------------------------------------------------------

local function utf8_char(cp)
  if cp < 0x80 then
    return string.char(cp)
  elseif cp < 0x800 then
    return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40)
  elseif cp < 0x10000 then
    return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
  end
  return string.char(
    0xF0 + math.floor(cp / 0x40000),
    0x80 + math.floor(cp / 0x1000) % 0x40,
    0x80 + math.floor(cp / 0x40) % 0x40,
    0x80 + cp % 0x40
  )
end

local ESCAPES = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

---@param s string
---@return any
function M.decode(s)
  local pos = 1
  if s:sub(1, 3) == "\239\187\191" then -- BOM UTF-8
    pos = 4
  end

  local function fail(msg)
    local line = select(2, s:sub(1, pos):gsub("\n", "")) + 1
    error(("JSON inválido (línea %d): %s"):format(line, msg), 0)
  end

  local function skip()
    pos = s:find("[^ \t\r\n]", pos) or (#s + 1)
  end

  local value

  local function str()
    pos = pos + 1 -- comilla inicial
    local parts = {}
    while true do
      local i = s:find('["\\]', pos)
      if not i then
        fail("cadena sin cerrar")
      end
      parts[#parts + 1] = s:sub(pos, i - 1)
      if s:sub(i, i) == '"' then
        pos = i + 1
        return table.concat(parts)
      end
      local c = s:sub(i + 1, i + 1)
      if c == "u" then
        local cp = tonumber(s:sub(i + 2, i + 5), 16)
        if not cp then
          fail("escape \\u inválido")
        end
        pos = i + 6
        if cp >= 0xD800 and cp <= 0xDBFF and s:sub(pos, pos + 1) == "\\u" then
          local lo = tonumber(s:sub(pos + 2, pos + 5), 16)
          if lo and lo >= 0xDC00 and lo <= 0xDFFF then
            cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
            pos = pos + 6
          end
        end
        parts[#parts + 1] = utf8_char(cp)
      elseif ESCAPES[c] then
        parts[#parts + 1] = ESCAPES[c]
        pos = i + 2
      else
        fail("escape inválido \\" .. c)
      end
    end
  end

  local function obj()
    pos = pos + 1
    local t, keys = {}, {}
    skip()
    if s:sub(pos, pos) == "}" then
      pos = pos + 1
      return M.object(t, keys)
    end
    while true do
      skip()
      if s:sub(pos, pos) ~= '"' then
        fail("se esperaba una clave")
      end
      local k = str()
      skip()
      if s:sub(pos, pos) ~= ":" then
        fail("se esperaba ':'")
      end
      pos = pos + 1
      if t[k] == nil then
        keys[#keys + 1] = k
      end
      t[k] = value()
      skip()
      local c = s:sub(pos, pos)
      pos = pos + 1
      if c == "}" then
        return M.object(t, keys)
      elseif c ~= "," then
        fail("se esperaba ',' o '}'")
      end
    end
  end

  local function arr()
    pos = pos + 1
    local t = {}
    skip()
    if s:sub(pos, pos) == "]" then
      pos = pos + 1
      return M.array(t)
    end
    while true do
      t[#t + 1] = value()
      skip()
      local c = s:sub(pos, pos)
      pos = pos + 1
      if c == "]" then
        return M.array(t)
      elseif c ~= "," then
        fail("se esperaba ',' o ']'")
      end
    end
  end

  function value()
    skip()
    local c = s:sub(pos, pos)
    if c == "{" then
      return obj()
    elseif c == "[" then
      return arr()
    elseif c == '"' then
      return str()
    elseif s:sub(pos, pos + 3) == "true" then
      pos = pos + 4
      return true
    elseif s:sub(pos, pos + 4) == "false" then
      pos = pos + 5
      return false
    elseif s:sub(pos, pos + 3) == "null" then
      pos = pos + 4
      return vim.NIL
    end
    local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
    if num and num ~= "" and num ~= "-" then
      pos = pos + #num
      local n = tonumber(num)
      if n then
        return n
      end
    end
    fail(c == "" and "fin inesperado" or ("carácter inesperado '" .. c .. "'"))
  end

  local result = value()
  skip()
  if pos <= #s then
    fail("contenido extra al final")
  end
  return result
end

------------------------------------------------------------------------------
-- Codificador
------------------------------------------------------------------------------

local STR_ESC = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function enc_string(s)
  return '"'
    .. s:gsub('[%z\1-\31"\\]', function(c)
      return STR_ESC[c] or ("\\u%04x"):format(c:byte())
    end)
    .. '"'
end

local function enc_number(n)
  if n ~= n or n == math.huge or n == -math.huge then
    error("número no representable en JSON", 0)
  end
  if n == math.floor(n) and math.abs(n) < 2 ^ 53 then
    return ("%d"):format(n)
  end
  -- Igual que Number.prototype.toString de JavaScript (lo que usa Obsidian):
  -- dígitos mínimos que reproducen el número y notación exponencial solo
  -- fuera de 1e-7 .. 1e21.
  local mant, exp
  for p = 0, 16 do
    local s = ("%." .. p .. "e"):format(n)
    if tonumber(s) == n or p == 16 then
      mant, exp = s:match("^(-?[%d.]+)e([-+]%d+)$")
      break
    end
  end
  local sign = mant:sub(1, 1) == "-" and "-" or ""
  local digits = mant:gsub("[-.]", ""):gsub("0+$", "")
  if digits == "" then
    digits = "0"
  end
  local k, point = #digits, tonumber(exp) + 1
  local out
  if k <= point and point <= 21 then
    out = digits .. string.rep("0", point - k)
  elseif 0 < point and point <= 21 then
    out = digits:sub(1, point) .. "." .. digits:sub(point + 1)
  elseif -6 < point and point <= 0 then
    out = "0." .. string.rep("0", -point) .. digits
  else
    local e = point - 1
    out = digits:sub(1, 1) .. (k > 1 and ("." .. digits:sub(2)) or "") .. "e" .. (e >= 0 and "+" or "-") .. math.abs(e)
  end
  return sign .. out
end

--- Claves del objeto en orden: orden original, luego las conocidas, luego alfabético.
---@param t table
---@param known? string[]
---@return string[]
function M.ordered_keys(t, known)
  local out, seen = {}, {}
  local function add(k)
    if not seen[k] and t[k] ~= nil then
      seen[k] = true
      out[#out + 1] = k
    end
  end
  local mt = getmetatable(t)
  for _, k in ipairs(mt and mt.__keys or {}) do
    add(k)
  end
  for _, k in ipairs(known or {}) do
    add(k)
  end
  local rest = {}
  for k in pairs(t) do
    if not seen[k] then
      rest[#rest + 1] = k
    end
  end
  table.sort(rest, function(a, b)
    return tostring(a) < tostring(b)
  end)
  for _, k in ipairs(rest) do
    add(k)
  end
  return out
end

local encode

---@param v any
---@param known? string[] orden de claves si `v` es un objeto
---@return string
function encode(v, known)
  local tv = type(v)
  if v == vim.NIL or v == nil then
    return "null"
  elseif tv == "boolean" then
    return v and "true" or "false"
  elseif tv == "number" then
    return enc_number(v)
  elseif tv == "string" then
    return enc_string(v)
  elseif tv == "table" then
    if M.is_array(v) then
      local parts = {}
      for i = 1, #v do
        parts[i] = encode(v[i])
      end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local parts = {}
    for _, k in ipairs(M.ordered_keys(v, known)) do
      parts[#parts + 1] = enc_string(tostring(k)) .. ":" .. encode(v[k])
    end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  error("tipo no serializable: " .. tv, 0)
end

--- JSON compacto de cualquier valor.
M.encode_compact = encode

--- Documento .canvas con el formato de Obsidian.
---@param doc table
---@return string
function M.encode(doc)
  local lines = {}
  for _, k in ipairs(M.ordered_keys(doc, M.ORDER.top)) do
    local v = doc[k]
    local key = "\t" .. enc_string(k) .. ":"
    if M.is_array(v) and (k == "nodes" or k == "edges") then
      if #v == 0 then
        lines[#lines + 1] = key .. "[]"
      else
        local items = {}
        for i, item in ipairs(v) do
          items[i] = "\t\t" .. encode(item, M.ORDER[k])
        end
        lines[#lines + 1] = key .. "[\n" .. table.concat(items, ",\n") .. "\n\t]"
      end
    else
      lines[#lines + 1] = key .. encode(v)
    end
  end
  return "{\n" .. table.concat(lines, ",\n") .. "\n}"
end

return M
