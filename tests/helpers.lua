local M = {}

M.root = _G.CANVAS_TEST_ROOT or vim.fn.getcwd()

function M.fixture(name)
  return M.root .. "/tests/fixtures/" .. name
end

function M.read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

function M.write(path, data)
  local f = assert(io.open(path, "wb"))
  f:write(data)
  f:close()
end

--- Copia un fixture a un archivo temporal y devuelve su ruta.
function M.tmp_copy(name)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local path = vim.fs.normalize(dir .. "/" .. name)
  M.write(path, M.read(M.fixture(name)))
  return path
end

function M.lines(buf)
  return vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false)
end

--- Espera a que se ejecuten los callbacks programados con vim.schedule.
function M.flush()
  vim.wait(50, function()
    return false
  end)
end

return M
