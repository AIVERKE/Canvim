local edit = require("canvas.edit")
local view = require("canvas.view")
local h = require("tests.helpers")

describe("canvas.edit", function()
  before_each(function()
    vim.cmd("silent! %bwipeout!")
    require("canvas.config").options.default_view = "tree"
  end)

  it(":w llama a on_save con el texto y cierra la ventana", function()
    local saved
    local buf, win = edit.open({
      title = "prueba",
      text = "línea 1\nlínea 2",
      on_save = function(t)
        saved = t
      end,
    })
    assert.are.equal("markdown", vim.bo[buf].filetype)
    assert.are.equal("editor", vim.api.nvim_win_get_config(win).relative)
    assert.is_true(vim.wo[win].number)
    assert.are.equal(vim.go.relativenumber, vim.wo[win].relativenumber)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "nuevo", "texto", "", "" })
    vim.cmd("silent write")
    h.flush()
    assert.are.equal("nuevo\ntexto", saved)
    assert.is_false(vim.api.nvim_win_is_valid(win))
  end)

  it("los números de línea se pueden configurar", function()
    local fopts = require("canvas.config").options.float
    fopts.number, fopts.relativenumber = false, true
    local _, win = edit.open({ title = "t", text = "a\nb", on_save = function() end })
    assert.is_false(vim.wo[win].number)
    assert.is_true(vim.wo[win].relativenumber)
    fopts.number, fopts.relativenumber = true, nil
    vim.api.nvim_win_close(win, true)
  end)

  it("el editor ocupa un tamaño fijo grande, aunque el nodo tenga una línea", function()
    local _, win = edit.open({ title = "t", text = "una sola línea", on_save = function() end })
    local cfg = vim.api.nvim_win_get_config(win)
    assert.are.equal(math.min(vim.o.columns - 2, math.floor(vim.o.columns * 0.85)), cfg.width)
    assert.are.equal(math.min(math.floor(vim.o.lines * 0.75), vim.o.lines - vim.o.cmdheight - 2), cfg.height)
    vim.api.nvim_win_close(win, true)
    -- la ayuda sí se ajusta al texto
    local _, hwin = edit.preview("ayuda", "1\n2\n3\n4\n5", "text", true)
    assert.are.equal(5, vim.api.nvim_win_get_config(hwin).height)
    vim.api.nvim_win_close(hwin, true)
  end)

  it("q sin cambios cierra sin guardar", function()
    local called = false
    local _, win = edit.open({
      title = "prueba",
      text = "x",
      on_save = function()
        called = true
      end,
    })
    vim.api.nvim_feedkeys("q", "x", false)
    h.flush()
    assert.is_false(called)
    assert.is_false(vim.api.nvim_win_is_valid(win))
  end)

  it("q con cambios y 'Descartar' no guarda", function()
    local orig = vim.fn.confirm
    vim.fn.confirm = function()
      return 2
    end
    local called = false
    local buf, win = edit.open({
      title = "prueba",
      text = "x",
      on_save = function()
        called = true
      end,
    })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "cambiado" })
    vim.api.nvim_feedkeys("q", "x", false)
    h.flush()
    vim.fn.confirm = orig
    assert.is_false(called)
    assert.is_false(vim.api.nvim_win_is_valid(win))
  end)

  it("editar un nodo desde el árbol actualiza el modelo", function()
    local path = h.tmp_copy("tree.canvas")
    vim.cmd.edit(vim.fn.fnameescape(path))
    local tbuf = vim.api.nvim_get_current_buf()
    vim.api.nvim_win_set_cursor(0, { 6, 0 }) -- G suelto
    view.actions.edit(tbuf)
    local ebuf = vim.api.nvim_get_current_buf()
    assert.are_not.equal(tbuf, ebuf)
    assert.are.same({ "G suelto" }, h.lines(ebuf))
    vim.api.nvim_buf_set_lines(ebuf, 0, -1, false, { "# G editado", "", "detalle" })
    vim.cmd("silent write")
    h.flush()
    assert.are.equal(tbuf, vim.api.nvim_get_current_buf())
    assert.are.equal("# G editado\n\ndetalle", view.states[tbuf].model:node("G").text)
    assert.are.equal("• G editado …", h.lines(tbuf)[6])
    assert.is_true(vim.bo[tbuf].modified)
  end)

  it("crear un hijo con o y dejarlo vacío no crea nada", function()
    local path = h.tmp_copy("tree.canvas")
    vim.cmd.edit(vim.fn.fnameescape(path))
    local tbuf = vim.api.nvim_get_current_buf()
    vim.api.nvim_win_set_cursor(0, { 6, 0 }) -- G suelto
    view.actions.add_child(tbuf)
    vim.cmd.stopinsert()
    vim.cmd("silent write")
    h.flush()
    assert.are.equal(10, #view.states[tbuf].model.doc.nodes)

    view.actions.add_child(tbuf)
    local ebuf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(ebuf, 0, -1, false, { "hijo nuevo de G" })
    vim.cmd("silent write")
    h.flush()
    assert.are.equal(11, #view.states[tbuf].model.doc.nodes)
    assert.are.equal("▾ G suelto", h.lines(tbuf)[6])
    assert.are.equal("  • hijo nuevo de G", h.lines(tbuf)[7])
    assert.are.equal(7, vim.api.nvim_win_get_cursor(0)[1])
  end)
end)
