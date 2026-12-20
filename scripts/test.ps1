# Ejecuta las pruebas con plenary.nvim (define $env:PLENARY_DIR para otra ruta).
Set-Location (Join-Path $PSScriptRoot "..")
nvim --headless --noplugin -u tests/minimal_init.lua `
  -c "PlenaryBustedDirectory tests/ {minimal_init = 'tests/minimal_init.lua', sequential = true, timeout = 60000}"
exit $LASTEXITCODE
