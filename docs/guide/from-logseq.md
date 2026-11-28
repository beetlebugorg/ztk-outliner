# Move a Logseq graph

Outliner opens the folder of a Logseq file graph as it is. No import step exists.

1. Close Logseq, or stop its sync, so that two programs do not write one file at the same time.
2. Make a copy of the folder as a backup.
3. Start `outliner /path/to/graph`.

Logseq can open the folder again later. Outliner writes the same format.

## What stays the same

- The files, their names, and their folders. A file that you do not edit keeps each byte.
- Blocks, properties, block ids, collapsed blocks, tasks, priorities, scheduled and deadline dates.
- Page links, tags, aliases, namespaces, block references, embeds.
- Journals, with the title format and the file name format of `config.edn`.
- Templates, favorites, simple queries, most advanced queries, macros of `config.edn`.

## What Outliner changes in a file

A block that you edit is written again as `- text` with the indent of the file. Outliner changes no other block. A file with an irregular indent is written again as a whole on its first edit, with one indent unit.

Outliner adds no file to the graph. Its index cache and settings are in `~/.config/outliner`.

## What is different

| Logseq | Outliner |
|---|---|
| JavaScript plugins and themes | Tcl and WebAssembly plugins. [Plugins](plugins.md) |
| `:result-transform` and `:view` in queries | A `sort-by` of one attribute. Other code is ignored |
| Query tables | A list of blocks |
| Whiteboards, PDF annotation, flashcards, Zotero | Not in Outliner. The files stay as they are |
| Images in blocks | A link with the name of the image |
| Italic text | The source is the same. The Linux build renders italic text upright, because its font has no italic face yet |
| A DB graph | Not in Outliner yet |
| Sync | Not in Outliner. Use a tool for files, such as Syncthing or git |
| The date picker, the block drag with the pointer | Not yet. Use the slash commands and Alt+Shift+Up and Down |

## Legacy file names

A graph with no `:file/name-format :triple-lowbar` in `config.edn` uses the legacy names of Logseq: `a.b.md` and `a%2Fb.md` are the page `a/b`. Outliner reads both formats. It writes a new page with the format of the graph.
