local layout = require("canvas.layout")
local tree = require("canvas.tree")
local model = require("canvas.model")
local grid = require("canvas.grid")
local h = require("tests.helpers")

local function by_id(lay)
  local res = {}
  for _, b in ipairs(lay.boxes) do
    if b.item.kind ~= "ref" then
      res[b.id] = b
    end
  end
  return res
end

local function assert_no_overlap(lay)
  for i, a in ipairs(lay.boxes) do
    for j = i + 1, #lay.boxes do
      local b = lay.boxes[j]
      local sep = a.x + a.w <= b.x or b.x + b.w <= a.x or a.y + a.h <= b.y or b.y + b.h <= a.y
      assert(sep, ("cajas superpuestas: %s y %s"):format(a.label, b.label))
    end
  end
end

--- Lienzo sintético: una raíz con `n1` hijos, cada uno con `n2`, cada uno con `n3`,
--- más una cadena de `chain` niveles.
local function synthetic(n1, n2, n3, chain)
  local m = model.from_string("")
  m:apply(function(mm)
    local root = mm:add_node({ text = "raíz" }).id
    for i = 1, n1 do
      local a = mm:add_child(root, ("rama %d con un título bastante largo para recortar"):format(i))
      for j = 1, n2 do
        local b = mm:add_child(a, ("hoja %d.%d"):format(i, j))
        for k = 1, n3 do
          mm:add_child(b, ("nieto %d.%d.%d ✅"):format(i, j, k))
        end
      end
    end
    local cur = root
    for d = 1, chain do
      cur = mm:add_child(cur, "nivel " .. d)
    end
  end)
  return m
end

describe("canvas.layout", function()
  it("una sola raíz: ramas a ambos lados, sin superposición", function()
    local m = synthetic(6, 5, 3, 12)
    local lay = layout.build(tree.build(m))
    assert_no_overlap(lay)
    local root = lay.root
    assert.are.equal(0, root.depth)
    assert.are.equal("double", root.style)
    local sides = {}
    for _, b in ipairs(lay.boxes) do
      sides[b.side] = (sides[b.side] or 0) + 1
      assert.is_true(b.w <= 30, "caja demasiado ancha: " .. b.label)
      assert.are.equal(grid.width(b.label) + grid.width(b.badge) + 4, b.w)
      if b.parent then
        local p = by_id(lay)[b.parent.id]
        if b.side == "right" then
          assert.is_true(b.x >= p.x + p.w, "hijo no está a la derecha")
        else
          assert.is_true(b.x + b.w <= p.x, "hijo no está a la izquierda")
        end
      end
    end
    assert.is_true(sides.right > 0 and sides.left > 0)
  end)

  it("el padre queda centrado entre su primer y último hijo", function()
    local m = synthetic(1, 4, 0, 0)
    local lay = layout.build(tree.build(m))
    local ids = by_id(lay)
    for _, b in ipairs(lay.boxes) do
      local kids = {}
      for _, c in ipairs(lay.boxes) do
        if c.parent and c.parent.id == b.id then
          kids[#kids + 1] = c
        end
      end
      if #kids > 1 and b.depth > 0 then
        table.sort(kids, function(x, y)
          return x.y < y.y
        end)
        local center = math.floor(((kids[1].y + 1) + (kids[#kids].y + 1)) / 2)
        assert.are.equal(center, b.y + 1)
      end
    end
    assert.is_truthy(ids)
  end)

  it("los hermanos conservan el orden de arriba abajo y las columnas se alinean", function()
    local m = synthetic(1, 5, 0, 0)
    local lay = layout.build(tree.build(m))
    local hojas = {}
    for _, b in ipairs(lay.boxes) do
      if b.label:find("^hoja") then
        hojas[#hojas + 1] = b
      end
    end
    assert.are.equal(5, #hojas)
    for i = 2, #hojas do
      assert.is_true(hojas[i].y > hojas[i - 1].y)
      assert.are.equal(hojas[1].x, hojas[i].x)
    end
  end)

  it("varias raíces cuelgan de una raíz virtual con el título", function()
    local m = model.load(h.fixture("tree.canvas"))
    local lay = layout.build(tree.build(m), { title = "tree" })
    assert.are.equal("virtual", lay.root.item.kind)
    assert.are.equal("tree", lay.root.label)
    assert_no_overlap(lay)
    local kinds = {}
    for _, b in ipairs(lay.boxes) do
      kinds[b.item.kind] = true
      if b.item.kind == "ref" then
        assert.are.equal("dashed", b.style)
        assert.truthy(b.label:find("↪", 1, true))
      end
    end
    assert.is_true(kinds.group and kinds.ref and kinds.node)
    -- A tiene una conexión sin flecha con G
    assert.truthy(by_id(lay).A.badge:find("↔", 1, true))
    -- etiqueta de arista delante
    assert.are.equal("[sí] B abajo", by_id(lay).B.label)
  end)

  it("una rama plegada oculta sus hijos y muestra cuántos hay", function()
    local m = model.load(h.fixture("tree.canvas"))
    local lay = layout.build(tree.build(m), { collapsed = { A = true } })
    local ids = by_id(lay)
    assert.is_nil(ids.B)
    assert.is_nil(ids.C)
    assert.truthy(ids.A.badge:find("▸+4", 1, true)) -- C, D, B, ↪D
  end)

  it("recorta las etiquetas largas por ancho de pantalla", function()
    assert.are.equal("abcd…", layout.fit("abcdefgh", 5))
    assert.are.equal("ab…", layout.fit("ab✅cd", 4))
    assert.are.equal("corto", layout.fit("corto", 10))
  end)

  it("un lienzo vacío no tiene cajas", function()
    local lay = layout.build({})
    assert.are.equal(0, #lay.boxes)
  end)
end)
