#!/usr/bin/env sh
# Ejecuta las pruebas con plenary.nvim (PLENARY_DIR para otra ruta).
cd "$(dirname "$0")/.." || exit 1
exec nvim --headless --noplugin -u tests/minimal_init.lua \
  -c "PlenaryBustedDirectory tests/ {minimal_init = 'tests/minimal_init.lua', sequential = true, timeout = 60000}"
