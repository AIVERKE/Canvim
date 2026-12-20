local config = require("canvas.config")

local M = {}

local group = vim.api.nvim_create_augroup("canvas.nvim", { clear = true })

local function strip(path)
  return (path:gsub("^canvas://", ""))
end

--- (Re)crea los autocmds según la configuración actual.
function M._register()
  vim.api.nvim_clear_autocmds({ group = group })
  local patterns = { "canvas://*" }
  if config.options.auto_open then
    table.insert(patterns, "*.canvas")
  end
  vim.api.nvim_create_autocmd("BufReadCmd", {
    group = group,
    pattern = patterns,
    desc = "canvas.nvim: abrir como árbol",
    callback = function(ev)
      require("canvas.view").read(ev.buf, vim.fn.fnamemodify(strip(ev.match), ":p"))
    end,
  })
  vim.api.nvim_create_autocmd({ "BufWriteCmd", "FileWriteCmd" }, {
    group = group,
    pattern = patterns,
    desc = "canvas.nvim: guardar el lienzo",
    callback = function(ev)
      local view = require("canvas.view")
      if view.states[ev.buf] then
        view.write(ev.buf, ev.match)
      else
        vim.notify("canvas.nvim: el buffer no tiene un lienzo cargado", vim.log.levels.WARN)
      end
    end,
  })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      require("canvas.view").setup_highlights()
    end,
  })
end

---@param opts? table ver `canvas.config.defaults`
function M.setup(opts)
  config.set(opts)
  M._register()
end

--- Abre `path` (o el archivo actual) en la vista de árbol.
---@param path? string
function M.open(path)
  path = path and path ~= "" and path or vim.api.nvim_buf_get_name(0)
  if path == "" then
    vim.notify("canvas.nvim: indica un archivo .canvas", vim.log.levels.WARN)
    return
  end
  path = vim.fn.fnamemodify(strip(path), ":p")
  local _, buf = require("canvas.view").find(path)
  if buf then
    vim.api.nvim_set_current_buf(buf)
    return
  end
  if config.options.auto_open and path:match("%.canvas$") then
    vim.cmd.edit(vim.fn.fnameescape(path))
  else
    vim.cmd.edit(vim.fn.fnameescape("canvas://" .. path))
  end
end

--- Cambia la vista del lienzo actual: "map", "tree" o (sin valor) alterna.
---@param mode? string
function M.view(mode)
  local view = require("canvas.view")
  local buf = vim.api.nvim_get_current_buf()
  if not view.states[buf] then
    vim.notify("canvas.nvim: el buffer actual no es un lienzo", vim.log.levels.WARN)
    return
  end
  if mode and mode ~= "" and mode ~= "map" and mode ~= "tree" then
    vim.notify("canvas.nvim: usa :CanvasView map o :CanvasView tree", vim.log.levels.WARN)
    return
  end
  view.set_mode(buf, mode ~= "" and mode or nil)
end

--- Abre el JSON del lienzo en un split editable. Al guardarlo se valida y se
--- recarga la vista de árbol.
---@param path? string
function M.raw(path)
  local view = require("canvas.view")
  if not path or path == "" then
    local st = view.states[vim.api.nvim_get_current_buf()]
    path = st and st.path or vim.api.nvim_buf_get_name(0)
  end
  if path == "" then
    vim.notify("canvas.nvim: indica un archivo .canvas", vim.log.levels.WARN)
    return
  end
  path = vim.fn.fnamemodify(strip(path), ":p")
  local name = "canvas-raw://" .. path
  local existing = vim.fn.bufnr(name)
  if existing ~= -1 then
    vim.cmd.sbuffer(existing)
    return
  end

  local st = view.find(path)
  local text
  if st and st.model:is_dirty() then
    text = st.model:encode()
    vim.notify("canvas.nvim: se muestran los cambios sin guardar del árbol", vim.log.levels.INFO)
  else
    local f = io.open(path, "rb")
    text = f and f:read("*a") or ""
    if f then
      f:close()
    end
  end

  vim.cmd.split()
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, name)
  vim.api.nvim_win_set_buf(0, buf)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(text, "\n", { plain = true }))
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "json"
  vim.bo[buf].modified = false
  vim.api.nvim_create_autocmd("BufWriteCmd", {
    buffer = buf,
    callback = function()
      local data = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
      local ok, err = pcall(require("canvas.model").from_string, data, path)
      if not ok then
        vim.notify("canvas.nvim: JSON inválido, no se guardó: " .. tostring(err), vim.log.levels.ERROR)
        return
      end
      local f, ferr = io.open(path, "wb")
      if not f then
        vim.notify("canvas.nvim: " .. tostring(ferr), vim.log.levels.ERROR)
        return
      end
      f:write(data)
      f:close()
      vim.bo[buf].modified = false
      local tree_st, tree_buf = view.find(path)
      if tree_st then
        view.read(tree_buf, path)
      end
      vim.notify("canvas.nvim: JSON guardado", vim.log.levels.INFO)
    end,
  })
end

return M
