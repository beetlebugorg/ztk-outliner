# Plugins for Outliner

## Examples in this repository

| Plugin | Kind | Grants | What it does |
|---|---|---|---|
| [Word count](../../examples/plugins/word-count) | Tcl | `read`, `read-pages`, `commands`, `notify` | Counts the words and the blocks of a page |
| [Task counter](../../examples/plugins/task-counter) | WebAssembly (Zig) | `read`, `read-pages`, `commands`, `notify` | Counts the open and the done tasks of a page |

## Ports of Logseq plugins

No port exists yet. The plan:

1. Take the most used plugins from the download counts of the Logseq marketplace, and record each count and its source here.
2. Read the license of each plugin. Port only a plugin with a license that allows it. Skip a plugin with no license or a non-free license, and list it here with the reason.
3. Put each port in its own folder `plugins/NAME/` with the LICENSE file of the original, its copyright notice, and a NOTICE that names the original and says that the folder is a port. The port has the license of the original.
4. Give each port the fewest grants.

Kinds of plugin that need a new part of the plugin API first:

| Kind | What the API needs |
|---|---|
| Tabs, a journal calendar, a heatmap | A panel that a plugin can fill, with data only (no widget access) |
| A bullet thread highlighter, themes | Style rules from a plugin |
| A Markdown table editor | A block editor hook |
| A table of contents, an agenda, a task summary | Works with the API of this version (`read-pages`, `write`) |
