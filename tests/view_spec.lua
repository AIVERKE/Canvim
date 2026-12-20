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

    view.actions.collapse_all(buf)
    assert.are.same({ "▸ A raíz", "• G suelto", "▸ ▣ Grupo", "▸ E ciclo" }, h.lines())
    assert.are.equal(1, vim.api.nvim_win_get_cursor(0)[1])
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
