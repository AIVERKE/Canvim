-- Ventanas flotantes: edición del texto de un nodo y vista previa.
local config = require("canvas.config")

local M = {}

local counter = 0

--- Tamaño y posición de la ventana flotante, centrada en el editor.
--- Por defecto ocupa una fracción fija de la pantalla (`float.width` ×
--- `float.height`); con `fit` se ajusta al texto (para la ayuda).
---@param nlines integer líneas del contenido
---@param fit? boolean
function M.geometry(nlines, fit)
  local opts = config.options.float
  local cols = vim.o.columns
  local rows = vim.o.lines - vim.o.cmdheight - 2 -- 2 = bordes
  local width = math.min(cols - 2, math.max(40, math.floor(cols * opts.width)))
  local height
  if fit then
    local max_h = math.max(3, math.floor(rows * (opts.max_height or opts.height)))
    height = math.min(max_h, math.max(1, nlines))
  else
    height = math.floor(vim.o.lines * opts.height)
  end
  height = math.max(3, math.min(height, rows))
  return {
    relative = "editor",
    width = width,
    height = height,
    row = math.max(0, math.floor((rows - height) / 2)),
    col = math.max(0, math.floor((cols - width - 2) / 2)),
    border = opts.border,
    style = "minimal",
  }
end

local function text_of(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    table.remove(lines)
  end
  return table.concat(lines, "\n")
end

local function close(win)
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_win_close(win, true)
  end
end

---@class canvas.EditOpts
---@field title string
---@field text string
---@field on_save fun(text: string)
---@field filetype? string
---@field insert? boolean empezar en modo inserción

--- Abre el editor flotante. `:w` o `<C-s>` llaman a `on_save` y cierran;
--- `q`/`<Esc>` cierran (preguntando si hay cambios).
---@param opts canvas.EditOpts
---@return integer buf, integer win
function M.open(opts)
  counter = counter + 1
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(buf, ("canvas-edit://%d"):format(counter))
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  local lines = vim.split(opts.text or "", "\n", { plain = true })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modified = false

  local cfg = M.geometry(#lines)
  cfg.title = " " .. opts.title .. " "
  cfg.title_pos = "center"
  cfg.footer = " :w / <C-s> guardar · q / <Esc> cerrar "
  cfg.footer_pos = "center"
  local win = vim.api.nvim_open_win(buf, true, cfg)
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  -- Números de línea para saltar rápido (5j, 12G…); "minimal" los quita.
  local fopts = config.options.float
  local rel = fopts.relativenumber
  if rel == nil then
    rel = vim.go.relativenumber
  end
  vim.wo[win].number = fopts.number ~= false
  vim.wo[win].relativenumber = rel and true or false
  vim.bo[buf].filetype = opts.filetype or "markdown"

  local done = false
  vim.api.nvim_create_autocmd("BufWriteCmd", {
    buffer = buf,
    callback = function()
      if done then
        return
      end
      done = true
      local text = text_of(buf)
      vim.bo[buf].modified = false
      vim.cmd.stopinsert()
      -- Cerrar fuera del autocmd: el buffer se borra al ocultarse.
      vim.schedule(function()
        close(win)
        opts.on_save(text)
      end)
    end,
  })

  local function cancel()
    if vim.bo[buf].modified then
      local choice = vim.fn.confirm("¿Guardar los cambios del nodo?", "&Guardar\n&Descartar\n&Cancelar", 3)
      if choice == 1 then
        vim.api.nvim_buf_call(buf, function()
          vim.cmd.write()
        end)
        return
      elseif choice ~= 2 then
        return
      end
    end
    done = true
    close(win)
  end

  local map = function(mode, lhs, fn)
    vim.keymap.set(mode, lhs, fn, { buffer = buf, nowait = true, silent = true })
  end
  map("n", "q", cancel)
  map("n", "<Esc>", cancel)
  map({ "n", "i" }, "<C-s>", function()
    vim.api.nvim_buf_call(buf, function()
      vim.cmd.write()
    end)
  end)

  if opts.insert then
    vim.cmd.startinsert()
  end
  return buf, win
end

--- Ventana de solo lectura (vista previa del nodo, ayuda).
---@param title string
---@param text string
---@param filetype? string
---@param fit? boolean ajustar el alto al texto (ayuda) en vez del tamaño fijo
---@return integer buf, integer win
function M.preview(title, text, filetype, fit)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local lines = vim.split(text or "", "\n", { plain = true })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local cfg = M.geometry(#lines, fit)
  cfg.title = " " .. title .. " "
  cfg.title_pos = "center"
  local win = vim.api.nvim_open_win(buf, true, cfg)
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.bo[buf].filetype = filetype or "markdown"
  for _, lhs in ipairs({ "q", "<Esc>", "K" }) do
    vim.keymap.set("n", lhs, function()
      close(win)
    end, { buffer = buf, nowait = true, silent = true })
  end
  vim.api.nvim_create_autocmd("WinLeave", {
    buffer = buf,
    once = true,
    callback = function()
      vim.schedule(function()
        close(win)
      end)
    end,
  })
  return buf, win
end

return M
