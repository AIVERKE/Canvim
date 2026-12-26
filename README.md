# Canvim

**English** · [Español](README.es.md)

View and edit **Obsidian `.canvas` files** ([JSON Canvas](https://jsoncanvas.org)) from Neovim.

The canvas is shown as a **mind map** drawn with box characters: the root in the center, branches to the right and to the left. There is also a foldable **tree view**, and `gm` switches between the two. Each node is edited in a **floating window** with markdown. Saving keeps Obsidian's format: if you changed nothing, the file stays byte-for-byte identical.

```
                  ╭───────────────────╮                                                   ╭─────────────╮
                  │ Core concepts ▸+2 ├──╮                                             ╭──┤ What is it? │
                  ╰───────────────────╯  │   ╔════════╗      ╭──────────────────────╮  │  ╰─────────────╯
                                         ├───╢ NestJS ╟──────┤ Dependency injection ├──┤
╭──────╮         ╭─────────╮             │   ╚════════╝      ╰──────────────────────╯  │  ╭────────────╮
│ Goal ├─────────┤ Roadmap ├─────────────╯                                             ╰──┤ Decorators │
╰──────╯         ╰─────────╯                                                              ╰────────────╯
```

The root has a double border, branches go to both sides, and `▸+2` is a folded branch with 2 hidden nodes. Each box has the node's color from Obsidian.

Tree view (`gm`):

```
▾ Server setup for Node
  ▾ How does Apache work?
    ▾ Its main job is to receive HTTP requests…
      ▸ How do we install it on Linux?
      ↪ Apache uses VirtualHost…              ← node that already appeared earlier
  ▾ ▣ 2 · Lifecycle                           ← group
    ▾ [Submit for review] IN REVIEW …         ← [arrow label]
• What is TLS?   ↔ What is SSL? (same thing)   ← connection without an arrow
```

## Requirements

- Neovim ≥ 0.10
- Optional: [render-markdown.nvim](https://github.com/MeanderingProgrammer/render-markdown.nvim) to see rendered markdown in the floating editor.

## Installation (lazy.nvim)

```lua
{
  "AIVERKE/Canvim",
  lazy = false, -- must be loaded before you open a .canvas file
  opts = {},
}
```

At startup the plugin only registers two commands and a few autocommands. Everything else loads when you open a canvas.

## Usage

Open any `*.canvas` (`:e diagram.canvas`) and you will see the mind map. `:w` saves.

### Moving around the mind map

| Key | Action |
|---|---|
| `l` / `h` | Away from the center: to the nearest child. Toward the center: to the parent |
| `j` / `k` | To the box below / above in the same column (or the nearest one if there is none) |
| arrows | Same as `hjkl` |
| `gm` | Switch between mind map and tree, keeping the current node |

The current box is highlighted. Boxes with a dotted border (`┄`) and `↪` are nodes that already appear in another branch; `↔` marks connections without an arrow (see them with `gC`). In large diagrams the map is wider than the screen: the view scrolls as you move so the current box is shown whole and as few boxes as possible are cut off at the edges, and `zh`/`zl` scroll it by hand.

### Keymaps (both views)

| Key | Action |
|---|---|
| `<CR>` | Edit the node in a floating window (on `↪` jumps to the original) |
| `K` | Show the full text |
| `<Tab>` / `za` | Fold / unfold |
| `zM` / `zR` | Fold all (the first level stays visible) / unfold all |
| `o` | New child (on a group: a node inside the group) |
| `O` | New sibling |
| `dd` | Delete node (asks if it has children) · on `↪` deletes only the connection |
| `m` then `p` | Mark a node and move it as a child of the node under the cursor |
| `gc` | Connect to **any** other node: arrow → (child), arrow ← (parent) or a plain line ↔, with an optional label |
| `gC` | Show the node's connections: remove one, change its label or jump to the other node |
| `cc` | Change color |
| `-` | Go to the parent |
| `u` / `<C-r>` | Undo / redo |
| `R` | Reload from disk |
| `g?` | Help |

`gc` uses Telescope (fuzzy search over node text) if it is installed; otherwise `vim.ui.select`.

In the floating editor (with line numbers, relative if that is how you use Neovim, so you can jump with `5j` or `12G`): `:w` or `<C-s>` saves and closes; `q` or `<Esc>` closes (asks if there are changes). If you leave a new node empty, it is not created.

### Commands

- `:CanvasView [map|tree]`: switch view (with no argument it toggles, like `gm`).
- `:CanvasOpen [file]`: open a file in the tree view. With `auto_open = false` it uses a `canvas://…` path, so you can open any JSON Canvas even if it does not end in `.canvas`.
- `:CanvasRaw [file]`: open the JSON in an editable split. Saving it validates the JSON and reloads the tree.
- `:checkhealth canvas`

## How the tree is built

- **Arrows** define parent → child (if the arrow is on `fromEnd`, the relationship is reversed).
- **Lines without an arrow** are not part of the tree. They are shown on the right as `↔ other node (label)`.
- Siblings are sorted **top to bottom and left to right**, by their position on the canvas.
- If a node has several parents or is part of a cycle, it appears in full the first time. Every other time it is shown as `↪` and is not expanded.
- **Groups** (`▣`) contain the root nodes whose center falls inside them.
- The label is the first line with content, without markdown markup. `…` means the node has more text.

## Where new nodes are placed

- A **child** goes to the right of its parent. If the parent already has children, it goes below the lowest one.
- The node's height is computed from its text.
- The arrow connects the nearest sides.
- Moving a node (`m` / `p`) changes its connections, not its position.

## Data safety

- Fields the plugin does not know about are kept, and so is the original key order.
- Saving writes to a temporary file first and then replaces the original. On Windows, if another program has the file open, it writes directly.
- If the file changed on disk since you opened it (for example, because you edited it in Obsidian), `:w` asks before overwriting it.

## Configuration

```lua
require("canvas").setup({
  auto_open = true,     -- open *.canvas files in the plugin
  default_view = "map", -- "map" (mind map) or "tree"
  map = { max_width = 0, hgap = 6, vgap = 1 }, -- 0 = full first line; spacing
  map_keys = { left = { "h", "<Left>" }, down = { "j", "<Down>" }, up = { "k", "<Up>" }, right = { "l", "<Right>" } },
  max_label = 80,       -- characters per label
  indent = 2,
  undo_limit = 100,
  icons = { open = "▾", closed = "▸", leaf = "•", ref = "↪", group = "▣", file = "📄", link = "🔗", edge = "↔" },
  colors = { ["1"] = "#fb464c", ["2"] = "#e9973f", ["3"] = "#e0de71", ["4"] = "#44cf6e", ["5"] = "#53dfdd", ["6"] = "#a882ff" },
  float = { width = 0.85, height = 0.75, max_height = 0.7, border = "rounded", number = true, relativenumber = nil }, -- nil = follow your Neovim setting
  new_node = { width = 250, height = 60, gap = 80, vgap = 40 },
  keymaps = { edit = "<CR>", add_child = "o", connect = "gc", connections = "gC" --[[ … ]] }, -- false disables a keymap
})
```

Highlight groups (can be overridden): `CanvasColor1`…`CanvasColor6`, `CanvasIcon`, `CanvasRef`, `CanvasEdgeLabel`, `CanvasLink`, `CanvasGroup`, `CanvasMarked` and, in the map, `CanvasBorder`, `CanvasConnector`, `CanvasRoot`, `CanvasCurrent`.

## Mind map layout

- The root's branches are split between right and left to balance the height, keeping their order: the first ones go to the right.
- Each level takes one column. The parent is vertically centered among its children.
- Each box shows the node's **full first line**, and only that. A trailing ` …` means the node has more lines: `K` or `<CR>` show the full text. If you prefer narrower boxes, `map.max_width` (for example 30) trims the first line.
- The layout is automatic: it does not use the positions from the Obsidian canvas, nor does it change them.

## Development

```sh
./scripts/test.sh        # or: pwsh scripts/test.ps1
```

Tests use [plenary.nvim](https://github.com/nvim-lua/plenary.nvim). By default it is looked up in `stdpath("data")/lazy/plenary.nvim`; to use another path, set `PLENARY_DIR`.

## Roadmap

- Draw connections without an arrow (↔) on the map, and a view that uses Obsidian's positions.
- Browser preview that updates on save.
- Extras: search nodes with Telescope and create new canvases.

## License

[MIT](LICENSE)
