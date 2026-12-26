# Canvim

[English](README.md) · **Español**

Ver y editar archivos **`.canvas` de Obsidian** ([JSON Canvas](https://jsoncanvas.org)) desde Neovim.

El lienzo se muestra como un **mapa mental** dibujado con caracteres: la raíz al centro y las ramas a la derecha y a la izquierda. También hay una **vista de árbol** plegable, y se cambia entre las dos con `gm`. Cada nodo se edita en una **ventana flotante** con markdown. Al guardar, el archivo conserva el formato de Obsidian: si no cambiaste nada, queda idéntico byte a byte.

```
                  ╭────────────────────╮                                                         ╭──────────╮
                  │ Conceptos base ▸+2 ├──╮                                                   ╭──┤ ¿Qué es? │
                  ╰────────────────────╯  │   ╔════════╗      ╭───────────────────────────╮   │  ╰──────────╯
                                          ├───╢ NestJS ╟──────┤ Inyección de dependencias ├───┤
╭──────────╮         ╭─────────────────╮  │   ╚════════╝      ╰───────────────────────────╯   │  ╭─────────────╮
│ Objetivo ├─────────┤ Hoja de ruta 📍 ├──╯                                                   ╰──┤ Decoradores │
╰──────────╯         ╰─────────────────╯                                                         ╰─────────────╯
```

Raíz con borde doble, ramas a ambos lados, `▸+2` = rama plegada con 2 nodos ocultos. Cada caja lleva el color del nodo en Obsidian.

Vista de árbol (`gm`):

```
▾ Configuración de servidores para Node
  ▾ ¿Cómo funciona Apache?
    ▾ Su principal función es recibir peticiones HTTP…
      ▸ ¿Cómo lo instalamos en Linux?
      ↪ Apache utiliza VirtualHost…          ← nodo que ya apareció antes
  ▾ ▣ 2 · Ciclo de vida                      ← grupo
    ▾ [Enviar a revisión] EN REVISIÓN …      ← [etiqueta de la flecha]
• ¿Qué es TLS?   ↔ ¿Qué es SSL? (son lo mismo)  ← conexión sin flecha
```

## Requisitos

- Neovim ≥ 0.10
- Opcional: [render-markdown.nvim](https://github.com/MeanderingProgrammer/render-markdown.nvim) para ver el markdown con formato en el editor flotante.

## Instalación (lazy.nvim)

```lua
{
  "AIVERKE/Canvim",
  lazy = false, -- debe estar cargado antes de abrir un .canvas
  opts = {},
}
```

El plugin solo registra dos comandos y unos autocomandos al iniciar. El resto se carga cuando abres un lienzo.

## Uso

Abre cualquier `*.canvas` (`:e diagrama.canvas`) y verás el mapa mental. `:w` guarda.

### Moverse por el mapa mental

| Tecla | Acción |
|---|---|
| `l` / `h` | Alejándose del centro: al hijo más cercano. Hacia el centro: al padre |
| `j` / `k` | A la caja de abajo / arriba en la misma columna (si no hay, la más cercana) |
| flechas | Igual que `hjkl` |
| `gm` | Cambiar entre mapa mental y árbol, sin perder el nodo actual |

La caja actual se resalta. Las cajas con borde punteado (`┄`) y `↪` son nodos que ya aparecen en otra rama; `↔` indica conexiones sin flecha (se ven con `gC`). En diagramas grandes el mapa es más ancho que la pantalla: la vista se desplaza sola al moverte para mostrar entera la caja actual y cortar las menos posibles en los bordes, y `zh`/`zl` lo desplazan a mano.

### Atajos (en las dos vistas)

| Tecla | Acción |
|---|---|
| `<CR>` | Editar nodo en ventana flotante (en `↪` salta al original) |
| `K` | Ver el texto completo |
| `<Tab>` / `za` | Plegar / desplegar |
| `zM` / `zR` | Plegar todo (el primer nivel queda visible) / desplegar todo |
| `o` | Nuevo hijo (en un grupo: nodo dentro del grupo) |
| `O` | Nuevo hermano |
| `dd` | Borrar nodo (pregunta si tiene hijos) · en `↪` borra solo la conexión |
| `m` y luego `p` | Marcar un nodo y moverlo como hijo del nodo bajo el cursor |
| `gc` | Conectar con **cualquier** otro nodo: flecha → (hijo), flecha ← (padre) o línea sin flecha ↔, con etiqueta opcional |
| `gC` | Ver las conexiones del nodo: quitar una, cambiar su etiqueta o ir al otro nodo |
| `cc` | Cambiar color |
| `-` | Ir al padre |
| `u` / `<C-r>` | Deshacer / rehacer |
| `R` | Recargar desde disco |
| `g?` | Ayuda |

`gc` usa Telescope (búsqueda difusa por el texto de los nodos) si está instalado; si no, `vim.ui.select`.

En el editor flotante (con números de línea, relativos si así usas Neovim, para saltar con `5j` o `12G`): `:w` o `<C-s>` guarda y cierra; `q` o `<Esc>` cierra (pregunta si hay cambios). Si dejas vacío un nodo nuevo, no se crea.

### Comandos

- `:CanvasView [map|tree]`: cambia de vista (sin argumento alterna, igual que `gm`).
- `:CanvasOpen [archivo]`: abre un archivo en la vista de árbol. Con `auto_open = false` usa la ruta `canvas://…`, y así puedes abrir cualquier JSON Canvas aunque no termine en `.canvas`.
- `:CanvasRaw [archivo]`: abre el JSON en un split editable. Al guardarlo se valida y el árbol se recarga.
- `:checkhealth canvas`

## Cómo se arma el árbol

- Las **flechas** definen padre → hijo (si la flecha está en `fromEnd`, la relación se invierte).
- Las **líneas sin flecha** no forman parte del árbol. Se muestran a la derecha como `↔ otro nodo (etiqueta)`.
- Los hermanos se ordenan **de arriba abajo y de izquierda a derecha**, según su posición en el lienzo.
- Si un nodo tiene varios padres o forma parte de un ciclo, aparece completo la primera vez. Las demás veces se muestra como `↪` y no se expande.
- Los **grupos** (`▣`) agrupan a los nodos raíz cuyo centro cae dentro de ellos.
- La etiqueta es la primera línea con contenido, sin marcas de markdown. El `…` indica que el nodo tiene más texto.

## Dónde se colocan los nodos nuevos

- Un **hijo** va a la derecha del padre. Si el padre ya tiene hijos, va debajo del hijo más bajo.
- El alto del nodo se calcula según el texto.
- La flecha se conecta por los lados más cercanos.
- Mover un nodo (`m` / `p`) cambia sus conexiones, no su posición.

## Seguridad de los datos

- Se conservan los campos que el plugin no conoce y el orden original de las claves.
- El guardado escribe primero en un archivo temporal y luego reemplaza el original. En Windows, si otro programa tiene el archivo abierto, escribe directamente.
- Si el archivo cambió en disco desde que lo abriste (por ejemplo, porque lo editaste en Obsidian), `:w` pregunta antes de sobrescribirlo.

## Configuración

```lua
require("canvas").setup({
  auto_open = true,     -- abrir *.canvas en el plugin
  default_view = "map", -- "map" (mapa mental) o "tree" (árbol)
  map = { max_width = 0, hgap = 6, vgap = 1 }, -- 0 = primera línea completa; separaciones
  map_keys = { left = { "h", "<Left>" }, down = { "j", "<Down>" }, up = { "k", "<Up>" }, right = { "l", "<Right>" } },
  max_label = 80,       -- caracteres por etiqueta
  indent = 2,
  undo_limit = 100,
  icons = { open = "▾", closed = "▸", leaf = "•", ref = "↪", group = "▣", file = "📄", link = "🔗", edge = "↔" },
  colors = { ["1"] = "#fb464c", ["2"] = "#e9973f", ["3"] = "#e0de71", ["4"] = "#44cf6e", ["5"] = "#53dfdd", ["6"] = "#a882ff" },
  float = { width = 0.85, height = 0.75, max_height = 0.7, border = "rounded", number = true, relativenumber = nil }, -- nil = como tu Neovim
  new_node = { width = 250, height = 60, gap = 80, vgap = 40 },
  keymaps = { edit = "<CR>", add_child = "o", connect = "gc", connections = "gC" --[[ … ]] }, -- false desactiva un atajo
})
```

Grupos de resaltado (se pueden redefinir): `CanvasColor1`…`CanvasColor6`, `CanvasIcon`, `CanvasRef`, `CanvasEdgeLabel`, `CanvasLink`, `CanvasGroup`, `CanvasMarked` y, en el mapa, `CanvasBorder`, `CanvasConnector`, `CanvasRoot`, `CanvasCurrent`.

## Mapa mental: cómo se acomoda

- Las ramas de la raíz se reparten entre la derecha y la izquierda para equilibrar la altura, conservando su orden: las primeras van a la derecha.
- Cada nivel ocupa una columna. El padre queda centrado verticalmente entre sus hijos.
- Cada caja muestra la **primera línea completa** del nodo, y solo esa. Un ` …` al final indica que el nodo tiene más líneas: `K` o `<CR>` muestran el texto completo. Si prefieres cajas más angostas, `map.max_width` (por ejemplo 30) recorta la primera línea.
- La disposición es automática: no usa las posiciones del lienzo de Obsidian ni las modifica.

## Desarrollo

```sh
./scripts/test.sh        # o: pwsh scripts/test.ps1
```

Las pruebas usan [plenary.nvim](https://github.com/nvim-lua/plenary.nvim). Por defecto se busca en `stdpath("data")/lazy/plenary.nvim`; para usar otra ruta, define `PLENARY_DIR`.

## Hoja de ruta

- Dibujar en el mapa las conexiones sin flecha (↔) y una vista con las posiciones de Obsidian.
- Vista previa en el navegador que se actualiza al guardar.
- Extras: buscar nodos con Telescope y crear lienzos nuevos.
