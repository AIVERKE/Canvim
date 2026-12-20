local json = require("canvas.json")
local h = require("tests.helpers")

describe("canvas.json", function()
  it("reescribe byte a byte un archivo con formato de Obsidian", function()
    local src = h.read(h.fixture("obsidian.canvas"))
    assert.are.equal(src, json.encode(json.decode(src)))
  end)

  it("reescribe byte a byte el fixture de árbol", function()
    local src = h.read(h.fixture("tree.canvas"))
    assert.are.equal(src, json.encode(json.decode(src)))
  end)

  it("conserva campos desconocidos, null y valores anidados", function()
    local doc = json.decode(h.read(h.fixture("obsidian.canvas")))
    local web = doc.nodes[4]
    assert.are.same({ 1, 2.5, -3e-7, true }, { web.futureField[1], web.futureField[2], web.futureField[3], web.futureField[4] })
    assert.are.equal(vim.NIL, web.futureField[5])
    assert.is_true(json.is_array(web.futureField))
    assert.is_false(json.is_array(web.styleAttributes))
    assert.are.equal("1.0-1.0", doc.metadata.version)
  end)

  it("decodifica escapes y unicode", function()
    local v = json.decode([["a\"b\\c\/d\n\t\u00f1\ud83d\ude80"]])
    assert.are.equal('a"b\\c/d\n\tñ🚀', v)
  end)

  it("no escapa unicode al codificar y sí los caracteres de control", function()
    assert.are.equal('"ñ🚀\\n\\u0001\\"\\\\"', json.encode_compact('ñ🚀\n\1"\\'))
  end)

  it("formatea números como JavaScript", function()
    local cases = {
      [0] = "0",
      [-800] = "-800",
      [2.5] = "2.5",
      [0.1] = "0.1",
      [1 / 3] = "0.3333333333333333",
      [0.00001] = "0.00001",
      [-3e-7] = "-3e-7",
      [1e21] = "1e+21",
      [123.456] = "123.456",
    }
    for n, s in pairs(cases) do
      assert.are.equal(s, json.encode_compact(n))
    end
  end)

  it("ordena las claves de objetos nuevos como Obsidian", function()
    local doc = json.object({
      nodes = json.array({ json.object({ height = 60, width = 250, y = 2, x = 1, text = "t", type = "text", id = "n", color = "3" }) }),
      edges = json.array(),
    })
    assert.are.equal(
      '{\n\t"nodes":[\n\t\t{"id":"n","type":"text","text":"t","x":1,"y":2,"width":250,"height":60,"color":"3"}\n\t],\n\t"edges":[]\n}',
      json.encode(doc)
    )
  end)

  it("añade claves nuevas tras las originales", function()
    local doc = json.decode('{"nodes":[{"id":"a","type":"text","text":"x","x":0,"y":0,"width":1,"height":1}],"edges":[]}')
    doc.nodes[1].color = "2"
    assert.truthy(json.encode(doc):find('"height":1,"color":"2"}', 1, true))
  end)

  it("informa la línea de un error de sintaxis", function()
    local ok, err = pcall(json.decode, '{\n\t"nodes":[\n\t\t{"id": }\n\t]\n}')
    assert.is_false(ok)
    assert.truthy(tostring(err):find("línea 3", 1, true))
  end)
end)
