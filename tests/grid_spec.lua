local grid = require("canvas.grid")

describe("canvas.grid", function()
  it("dibuja una caja redondeada con texto", function()
    local g = grid.new()
    g:box(0, 0, 7, 3)
    g:text(2, 1, "hola")
    local lines = g:render()
    assert.are.same({ "╭─────╮", "│ hola│", "╰─────╯" }, lines)
  end)

  it("fusiona líneas en cruces", function()
    local g = grid.new()
    g:line(0, 1, 4, 1) -- horizontal
    g:line(2, 0, 2, 2) -- vertical que la cruza
    g:line(4, 1, 4, 2) -- baja desde el extremo derecho
    assert.are.same({ "  │", "──┼─╮", "  │ │" }, (g:render()))
  end)

  it("una línea que llega al borde de una caja forma ┤ y ├", function()
    local g = grid.new()
    g:box(3, 0, 4, 3)
    g:line(0, 1, 3, 1)
    g:line(6, 1, 9, 1)
    assert.are.same({ "   ╭──╮", "───┤  ├───", "   ╰──╯" }, (g:render()))
  end)

  it("bus vertical con ramas: ╭ ├ ╰", function()
    local g = grid.new()
    g:line(0, 2, 2, 2)
    g:line(2, 0, 2, 4)
    g:line(2, 0, 4, 0)
    g:line(2, 4, 4, 4)
    assert.are.same({ "  ╭──", "  │", "──┤", "  │", "  ╰──" }, (g:render()))
  end)

  it("estilos punteado y doble", function()
    local g = grid.new()
    g:box(0, 0, 4, 3, "dashed")
    g:box(5, 0, 4, 3, "double")
    g:line(3, 1, 5, 1) -- del borde punteado al doble
    assert.are.same({ "╭┄┄╮ ╔══╗", "┆  ├─╢  ║", "╰┄┄╯ ╚══╝" }, (g:render()))
  end)

  it("los caracteres anchos ocupan dos celdas y el mapa de bytes lo refleja", function()
    local g = grid.new()
    local after = g:text(0, 0, "a✅b")
    assert.are.equal(4, after)
    g:text(5, 0, "z")
    local lines, bytes = g:render()
    assert.are.equal("a✅b z", lines[1])
    assert.are.equal(0, bytes[0][0])
    assert.are.equal(1, bytes[0][1]) -- inicio de ✅
    assert.are.equal(1 + #"✅", bytes[0][3]) -- b
    assert.are.equal(#"a✅b ", bytes[0][5]) -- z
  end)

  it("no deja espacios al final de las líneas", function()
    local g = grid.new()
    g:text(0, 0, "x")
    g:text(10, 1, "y")
    local lines = g:render()
    assert.are.equal("x", lines[1])
    assert.are.equal(string.rep(" ", 10) .. "y", lines[2])
  end)
end)
