local view = require("canvas.view")
local json = require("canvas.json")
local h = require("tests.helpers")

local function goto_line(pattern)
  for i, l in ipairs(h.lines()) do
    if l:find(pattern, 1, true) then
      vim.api.nvim_win_set_cursor(0, { i, 0 })
      return i
    end
  end
  error("no se encontró la línea: " .. pattern)
end

describe("canvas.view", function()
  local path, buf

  before_each(function()
    vim.cmd("silent! %bwipeout!")
    require("canvas.config").options.default_view = "tree"
    path = h.tmp_copy("tree.canvas")
    vim.cmd.edit(vim.fn.fnameescape(path))
    buf = vim.api.nvim_get_current_buf()
  end)

  it("abre el .canvas como árbol", function()
    assert.are.equal("canvas", vim.bo[buf].filetype)
    assert.are.equal("acwrite", vim.bo[buf].buftype)
    assert.is_false(vim.bo[buf].modifiable)
    assert.is_false(vim.bo[buf].modified)
    assert.are.same({
      "▾ A raíz",
      "  ▾ C arriba",
      "    • D compartido",
      "  ▾ [sí] B abajo",
      "    ↪ D compartido",
      "• G suelto",
      "▾ ▣ Grupo",
      "  ▾ H en grupo",
      "    • I hijo de H",
      "▾ E ciclo",
      "  ▾ F ciclo",
      "    ↪ E ciclo",
    }, h.lines())
  end)

  it("conserva los atajos al cerrar (:bd) y reabrir el archivo", function()
    local function maps()
      local res = {}
      for _, mp in ipairs(vim.api.nvim_buf_get_keymap(0, "n")) do
        res[mp.lhs] = true
      end
      return res
    end
    assert.is_true(maps()["<CR>"])
    vim.cmd("bdelete")
    vim.cmd.edit(vim.fn.fnameescape(path))
    local m = maps()
    assert.is_true(m["<CR>"] and m["o"] and m["K"] and m["<Tab>"])
    assert.are.equal("▾ A raíz", h.lines()[1])
  end)

  it("muestra las conexiones sin dirección como texto virtual", function()
    local marks = vim.api.nvim_buf_get_extmarks(buf, -1, { 0, 0 }, { 0, -1 }, { details = true })
    local virt
    for _, mk in ipairs(marks) do
      if mk[4].virt_text then
        virt = mk[4].virt_text[1][1]
      end
    end
    assert.truthy(virt and virt:find("G suelto (ver)", 1, true))
  end)

  it("pliega y despliega manteniendo el cursor en el nodo", function()
    goto_line("C arriba")
    view.actions.toggle(buf)
    assert.are.equal("  ▸ C arriba", h.lines()[2])
    assert.are.equal("  ▾ [sí] B abajo", h.lines()[3])
    assert.are.equal(2, vim.api.nvim_win_get_cursor(0)[1])
    view.actions.toggle(buf)
    assert.are.equal("    • D compartido", h.lines()[3])

    goto_line("D compartido")
    view.actions.collapse_all(buf)
    -- El primer nivel queda abierto; todo lo demás, plegado.
    assert.are.same({
      "▾ A raíz",
      "  ▸ C arriba",
      "  ▸ [sí] B abajo",
      "• G suelto",
      "▾ ▣ Grupo",
      "  ▸ H en grupo",
      "▾ E ciclo",
      "  ▸ F ciclo",
    }, h.lines())
    assert.are.equal(2, vim.api.nvim_win_get_cursor(0)[1]) -- D estaba bajo C
    view.actions.expand_all(buf)
    assert.are.equal(12, #h.lines())
  end)

  it("<CR> en una referencia salta al nodo original", function()
    goto_line("↪ D compartido")
    view.actions.edit(buf)
    assert.are.equal(3, vim.api.nvim_win_get_cursor(0)[1])
  end)

  it("ir al padre", function()
    goto_line("I hijo de H")
    view.actions.parent(buf)
    assert.are.equal(8, vim.api.nvim_win_get_cursor(0)[1])
  end)

  it("borra, deshace, rehace y marca el buffer como modificado", function()
    goto_line("G suelto")
    view.actions.delete(buf)
    assert.is_nil(vim.tbl_contains(h.lines(), "• G suelto") and true or nil)
    assert.is_true(vim.bo[buf].modified)
    view.actions.undo(buf)
    assert.is_true(vim.tbl_contains(h.lines(), "• G suelto"))
    assert.is_false(vim.bo[buf].modified)
    view.actions.redo(buf)
    assert.is_false(vim.tbl_contains(h.lines(), "• G suelto"))
  end)

  it("borrar una referencia quita solo la conexión", function()
    goto_line("↪ D compartido")
    view.actions.delete(buf)
    assert.are.equal(11, #h.lines())
    assert.is_true(vim.tbl_contains(h.lines(), "    • D compartido"))
  end)

  it("pregunta antes de borrar un nodo con hijos", function()
    local orig = vim.ui.select
    vim.ui.select = function(_, _, cb)
      cb("Nodo y subárbol", 2)
    end
    goto_line("H en grupo")
    view.actions.delete(buf)
    vim.ui.select = orig
    assert.is_false(vim.tbl_contains(h.lines(), "    • I hijo de H"))
    assert.is_true(vim.tbl_contains(h.lines(), "• ▣ Grupo"))
  end)

  it("marca y mueve un nodo", function()
    goto_line("I hijo de H")
    view.actions.mark(buf)
    goto_line("G suelto")
    view.actions.move(buf)
    assert.are.equal("▾ G suelto", h.lines()[6])
    assert.are.equal("  • I hijo de H", h.lines()[7])
    assert.are.equal(7, vim.api.nvim_win_get_cursor(0)[1])
  end)

  it("zM con una sola raíz deja ver sus hijos y zR lo despliega todo", function()
    view.states[buf].model:apply(function(m)
      m:delete("G")
      m:delete("E")
      m:delete("F")
      m:delete("H", { subtree = true })
      m:delete("grp")
    end)
    view.render(buf)
    view.actions.collapse_all(buf)
    assert.are.same({ "▾ A raíz", "  ▸ C arriba", "  ▸ [sí] B abajo" }, h.lines())
    view.actions.expand_all(buf)
    assert.are.equal(5, #h.lines())
  end)

  --- Sustituye vim.ui.select/input por respuestas fijas, en orden.
  local function answer(selects, inputs)
    local s_orig, i_orig = vim.ui.select, vim.ui.input
    vim.ui.select = function(items, opts, cb)
      local want = table.remove(selects, 1)
      for i, it in ipairs(items) do
        local text = opts.format_item and opts.format_item(it) or it
        if text:find(want, 1, true) then
          return cb(it, i)
        end
      end
      error("opción no encontrada: " .. want)
    end
    vim.ui.input = function(_, cb)
      cb(table.remove(inputs, 1))
    end
    return function()
      vim.ui.select, vim.ui.input = s_orig, i_orig
    end
  end

  it("gc conecta con flecha: el destino aparece como hijo", function()
    local restore = answer({ "I hijo de H", "→" }, { "usa" })
    goto_line("G suelto")
    view.actions.connect(buf)
    restore()
    -- G está más arriba en el lienzo que H: I aparece completo bajo G y como
    -- referencia bajo H.
    assert.are.equal("▾ G suelto", h.lines()[6])
    assert.are.equal("  • [usa] I hijo de H", h.lines()[7])
    assert.are.equal("    ↪ I hijo de H", h.lines()[10])
    assert.are.equal(6, vim.api.nvim_win_get_cursor(0)[1])
  end)

  it("gc conecta con flecha inversa y sin flecha", function()
    local restore = answer({ "G suelto", "←", "F ciclo", "↔" }, { "", "ver también" })
    goto_line("I hijo de H")
    view.actions.connect(buf)
    goto_line("I hijo de H")
    view.actions.connect(buf)
    restore()
    local m = view.states[buf].model
    assert.are.same({ "I" }, vim.tbl_map(function(n)
      return n.id
    end, m:children("G")))
    local found
    for _, e in ipairs(m.doc.edges) do
      if e.fromNode == "I" and e.toNode == "F" then
        found = e
      end
    end
    assert.are.equal("none", found.toEnd)
    assert.are.equal("ver también", found.label)
    local line = h.lines()[goto_line("I hijo de H")]
    assert.truthy(line)
  end)

  it("gC quita una conexión y cambia etiquetas", function()
    local restore = answer({ "B abajo", "Cambiar la etiqueta", "C arriba", "Quitar" }, { "nueva" })
    goto_line("A raíz")
    view.actions.connections(buf)
    goto_line("A raíz")
    view.actions.connections(buf)
    restore()
    -- C ya no cuelga de A: es una raíz y, por estar más arriba, va primero.
    assert.are.same({ "▾ C arriba", "  • D compartido", "▾ A raíz", "  ▾ [nueva] B abajo" }, vim.list_slice(h.lines(), 1, 4))
  end)

  it("cambia el color", function()
    local orig = vim.ui.select
    vim.ui.select = function(_, _, cb)
      cb("4 · Verde", 5)
    end
    goto_line("G suelto")
    view.actions.color(buf)
    vim.ui.select = orig
    assert.are.equal("4", view.states[buf].model:node("G").color)
  end)

  it(":w guarda el archivo con el formato de Obsidian", function()
    goto_line("G suelto")
    view.actions.delete(buf)
    vim.cmd("silent write")
    assert.is_false(vim.bo[buf].modified)
    local src = h.read(path)
    assert.is_nil(src:find('"id":"G"', 1, true))
    assert.are.equal(src, json.encode(json.decode(src)))
  end)

  it(":w sin cambios deja el archivo idéntico", function()
    local before = h.read(path)
    vim.cmd("silent write")
    assert.are.equal(before, h.read(path))
  end)

  it("canvas:// abre cualquier archivo como árbol", function()
    local other = vim.fs.normalize(vim.fn.tempname() .. ".json")
    h.write(other, h.read(h.fixture("tree.canvas")))
    vim.cmd.edit(vim.fn.fnameescape("canvas://" .. other))
    assert.are.equal("canvas", vim.bo.filetype)
    assert.are.equal("▾ A raíz", h.lines()[1])
  end)

  it("un JSON inválido muestra el error sin romper nada", function()
    local bad = vim.fs.normalize(vim.fn.tempname() .. ".canvas")
    h.write(bad, "{ no es json")
    vim.cmd.edit(vim.fn.fnameescape(bad))
    assert.are.equal("No se pudo abrir el lienzo:", h.lines()[1])
    assert.are.equal("nofile", vim.bo.buftype)
  end)
end)
