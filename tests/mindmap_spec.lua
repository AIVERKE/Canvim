local view = require("canvas.view")
local mindmap = require("canvas.mindmap")
local h = require("tests.helpers")

local function current(buf)
  return mindmap.box_at_cursor(view.states[buf], buf)
end

local function focus(buf, id)
  view.render(buf, { focus = id })
  assert.are.equal(id, current(buf).id)
end

describe("canvas.mindmap", function()
  local path, buf

  before_each(function()
    vim.cmd("silent! %bwipeout!")
    require("canvas.config").options.default_view = "map"
    path = h.tmp_copy("tree.canvas")
    vim.cmd.edit(vim.fn.fnameescape(path))
    buf = vim.api.nvim_get_current_buf()
  end)

  it("abre el .canvas como mapa mental con el cursor en la raíz", function()
    local st = view.states[buf]
    assert.are.equal("map", st.mode)
    local text = table.concat(h.lines(), "\n")
    assert.truthy(text:find("╔", 1, true))
    assert.truthy(text:find("A raíz", 1, true))
    assert.truthy(text:find("↪ D compartido", 1, true))
    assert.are.equal("virtual", current(buf).item.kind)
    assert.is_false(vim.bo[buf].modified)
    assert.is_false(vim.bo[buf].modifiable)
  end)

  it("hjkl salta entre cajas", function()
    focus(buf, "A")
    local a = current(buf)
    local dir = a.side == "right" and "right" or "left"
    mindmap.move(view.states[buf], buf, dir)
    assert.are.equal("C", current(buf).id) -- primer hijo (más arriba)
    mindmap.move(view.states[buf], buf, "down")
    assert.are.equal("B", current(buf).id) -- hermano, no el nieto D
    mindmap.move(view.states[buf], buf, "up")
    assert.are.equal("C", current(buf).id)
    vim.api.nvim_feedkeys(dir == "right" and "h" or "l", "x", false)
    assert.are.equal("A", current(buf).id)
  end)

  it("desde la raíz, h/l van a una rama directa de ese lado", function()
    view.render(buf)
    local root = current(buf)
    assert.are.equal(0, root.depth)
    for _, dir in ipairs({ "right", "left" }) do
      focus(buf, root.id)
      mindmap.move(view.states[buf], buf, dir)
      local b = current(buf)
      assert.are.equal(1, b.depth)
      assert.are.equal(dir, b.side)
    end
  end)

  it("la caja actual y su columna se ven enteras al moverse", function()
    vim.wo.number = true
    local st = view.states[buf]
    local m = st.model
    m:apply(function(mm)
      for _, id in ipairs({ "A", "C", "B", "G", "H", "I" }) do
        mm:set_content(id, id .. " " .. ("texto largo "):rep(id == "B" and 3 or 2))
      end
    end)
    view.render(buf, { center = true })
    local function check()
      vim.cmd("redraw")
      local b = current(buf)
      local width = vim.api.nvim_win_get_width(0) - vim.fn.getwininfo(vim.api.nvim_get_current_win())[1].textoff
      local left = vim.fn.winsaveview().leftcol
      for _, o in ipairs(st.boxes) do
        if o.side == b.side and o.depth == b.depth then
          assert.is_true(o.x >= left and o.x + o.w <= left + width, "cortada: " .. o.label .. " desde " .. b.label)
        end
      end
      return left
    end
    local seen = {}
    seen[check()] = true
    for _, dir in ipairs({ "right", "right", "right", "down", "up", "left", "left", "left", "left", "left", "down" }) do
      mindmap.move(st, buf, dir)
      seen[check()] = true
    end
    assert.is_true(vim.tbl_count(seen) > 1) -- el mapa no cabe: hubo desplazamiento
  end)

  it("una caja más ancha que la ventana se muestra desde su inicio", function()
    local st = view.states[buf]
    st.model:apply(function(mm)
      mm:set_content("A", ("muy largo "):rep(30))
    end)
    focus(buf, "A")
    vim.cmd("redraw")
    assert.are.equal(current(buf).x, vim.fn.winsaveview().leftcol)
  end)

  it("gm alterna entre mapa y árbol conservando el nodo", function()
    focus(buf, "B")
    view.actions.toggle_view(buf)
    assert.are.equal("tree", view.states[buf].mode)
    assert.are.equal("▾ A raíz", h.lines()[1])
    assert.are.equal("  ▾ [sí] B abajo", vim.api.nvim_get_current_line())
    -- en el árbol, h y l vuelven a ser los de Vim
    assert.are.equal("", vim.fn.maparg("l", "n"))
    view.actions.toggle_view(buf)
    assert.are.equal("map", view.states[buf].mode)
    assert.are.equal("B", current(buf).id)
    assert.are_not.equal("", vim.fn.maparg("l", "n"))
  end)

  it("Tab pliega una rama y muestra cuántos nodos oculta", function()
    focus(buf, "A")
    view.actions.toggle(buf)
    local text = table.concat(h.lines(), "\n")
    assert.truthy(text:find("A raíz ↔ ▸+4", 1, true))
    assert.is_nil(text:find("C arriba", 1, true))
    assert.are.equal("A", current(buf).id)
    view.actions.toggle(buf)
    assert.truthy(table.concat(h.lines(), "\n"):find("C arriba", 1, true))
  end)

  it("<CR> edita el nodo desde el mapa", function()
    focus(buf, "G")
    view.actions.edit(buf)
    local ebuf = vim.api.nvim_get_current_buf()
    assert.are.same({ "G suelto" }, h.lines(ebuf))
    vim.api.nvim_buf_set_lines(ebuf, 0, -1, false, { "G desde el mapa" })
    vim.cmd("silent write")
    h.flush()
    assert.are.equal("G desde el mapa", view.states[buf].model:node("G").text)
    assert.truthy(table.concat(h.lines(buf), "\n"):find("G desde el mapa", 1, true))
    assert.are.equal("G", current(buf).id)
  end)

  it("o crea un hijo y el cursor queda en la caja nueva; u lo deshace", function()
    focus(buf, "G")
    view.actions.add_child(buf)
    local ebuf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(ebuf, 0, -1, false, { "nuevo en el mapa" })
    vim.cmd.stopinsert()
    vim.cmd("silent write")
    h.flush()
    local b = current(buf)
    assert.are.equal("nuevo en el mapa", b.label)
    assert.are.equal("G", b.parent.id)
    view.actions.undo(buf)
    assert.is_nil(table.concat(h.lines(buf), "\n"):find("nuevo en el mapa", 1, true))
  end)

  it("o sobre la raíz virtual crea un nodo raíz debajo de todo", function()
    view.render(buf, { focus = nil })
    assert.are.equal("virtual", current(buf).item.kind)
    view.actions.add_child(buf)
    local ebuf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(ebuf, 0, -1, false, { "otra raíz" })
    vim.cmd.stopinsert()
    vim.cmd("silent write")
    h.flush()
    local m = view.states[buf].model
    local n = m.doc.nodes[#m.doc.nodes]
    assert.are.equal("otra raíz", n.text)
    assert.are.equal(1900 + 40, n.y) -- debajo del grupo (1500 + 400)
    assert.are.equal("otra raíz", current(buf).label)
  end)

  it("- va al padre y dd borra desde el mapa", function()
    focus(buf, "I")
    view.actions.parent(buf)
    assert.are.equal("H", current(buf).id)
    focus(buf, "G")
    view.actions.delete(buf)
    assert.is_nil(table.concat(h.lines(), "\n"):find("G suelto", 1, true))
    assert.is_true(vim.bo[buf].modified)
  end)

  it(":CanvasView cambia de vista", function()
    vim.cmd("CanvasView tree")
    assert.are.equal("tree", view.states[buf].mode)
    vim.cmd("CanvasView")
    assert.are.equal("map", view.states[buf].mode)
  end)

  it("guardar desde el mapa conserva el formato de Obsidian", function()
    local before = h.read(path)
    vim.cmd("silent write")
    assert.are.equal(before, h.read(path))
  end)
end)
