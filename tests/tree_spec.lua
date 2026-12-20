local model = require("canvas.model")
local tree = require("canvas.tree")
local h = require("tests.helpers")

--- Representación compacta: "A", "  C", "    D", "  B", "    ↪D", ...
local function outline(items, depth, out)
  out = out or {}
  depth = depth or 0
  for _, it in ipairs(items) do
    local prefix = string.rep("  ", depth) .. (it.kind == "ref" and "↪" or it.kind == "group" and "▣" or "")
    out[#out + 1] = prefix .. it.id
    outline(it.children, depth + 1, out)
  end
  return out
end

describe("canvas.tree", function()
  it("arma el árbol ordenado por posición, con referencias, ciclos y grupos", function()
    local m = model.load(h.fixture("tree.canvas"))
    local items = tree.build(m)
    assert.are.same({
      "A",
      "  C", -- y = -200: arriba de B
      "    D",
      "  B",
      "    ↪D", -- D ya apareció bajo C
      "G", -- unido a A sin flecha: es raíz propia
      "▣grp",
      "  H",
      "    I",
      "E", -- ciclo E ↔ F: raíz extra
      "  F",
      "    ↪E",
    }, outline(items))
  end)

  it("guarda etiquetas de aristas y conexiones sin dirección", function()
    local m = model.load(h.fixture("tree.canvas"))
    local a = tree.build(m)[1]
    assert.are.equal("sí", a.children[2].edge_label)
    assert.are.same({ { id = "G", label = "ver" } }, a.links)
  end)

  it("grupos anidados y nodos fuera de grupos", function()
    local m = model.load(h.fixture("obsidian.canvas"))
    local out = outline(tree.build(m))
    assert.are.same({ "▣grp", "  root", "    img", "    web", "  emoji" }, out)
  end)

  describe("label", function()
    it("usa la primera línea sin markdown", function()
      assert.are.equal("Título …", tree.label({ type = "text", text = "## **Título**\n\nmás" }))
      assert.are.equal("sudo apt update …", tree.label({ type = "text", text = "```bash\nsudo apt update\n```\notro" }))
      assert.are.equal("nota", tree.label({ type = "text", text = "- [[nota]]" }))
      assert.are.equal("alias", tree.label({ type = "text", text = "[[nota|alias]]" }))
      assert.are.equal("enlace", tree.label({ type = "text", text = "[enlace](http://x)" }))
      assert.are.equal("(vacío)", tree.label({ type = "text", text = "\n\n" }))
    end)

    it("trunca por caracteres, no por bytes", function()
      local s = tree.label({ type = "text", text = string.rep("ñ", 100) }, 10)
      assert.are.equal(10, vim.fn.strchars(s))
      assert.are.equal("…", vim.fn.strcharpart(s, 9, 1))
    end)

    it("archivos, enlaces y grupos", function()
      assert.are.equal("📄 foto.png", tree.label({ type = "file", file = "Attachment/foto.png" }))
      assert.are.equal("🔗 https://x.org", tree.label({ type = "link", url = "https://x.org" }))
      assert.are.equal("(grupo)", tree.label({ type = "group" }))
    end)
  end)
end)
