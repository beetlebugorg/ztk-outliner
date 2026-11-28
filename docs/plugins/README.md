# Plugins for Outliner

## Examples in this repository

| Plugin | Kind | Grants | What it does |
|---|---|---|---|
| [Word count](../../examples/plugins/word-count) | Tcl | `read`, `read-pages`, `commands`, `notify` | Counts the words and the blocks of a page |
| [Task counter](../../examples/plugins/task-counter) | WebAssembly (Zig) | `read`, `read-pages`, `commands`, `notify` | Counts the open and the done tasks of a page |

## Ports of Logseq plugins

No port exists yet. This table is the list of candidates, by use.

Source of the downloads: `stats.json` of the [Logseq marketplace](https://github.com/logseq/marketplace) (`https://raw.githubusercontent.com/logseq/marketplace/master/stats.json`), read on 2026-11-27: the sum of the download counts of the releases of each plugin. Source of the stars: the field `stargazers_count` of the same file. Source of the license: the license API of GitHub for the repository that the marketplace manifest of the plugin names.

| Plugin | Downloads | Stars | Repository | License | State |
|---|---|---|---|---|---|
| Journals calendar | 269,582 | 191 | `xyhp915/logseq-journals-calendar` | MIT | Not ported. Needs a panel for plugins |
| Bullet threading | 237,946 | 188 | `pengx17/logseq-plugin-bullet-threading` | MIT | Not ported. Needs style rules from a plugin |
| Tabs | 211,249 | 344 | `pengx17/logseq-plugin-tabs` | MIT | Not ported. Needs a panel for plugins |
| Todo list | 204,672 | 196 | `ahonn/logseq-plugin-todo` | MIT | Not ported. Works with the API of this version |
| Tags | 124,850 | 148 | `gidongkwon/logseq-plugin-tags` | MIT | Not ported. Needs a panel for plugins |
| Markdown table editor | 118,367 | 147 | `haydenull/logseq-plugin-markdown-table` | MIT | Not ported. Needs an editor for one block |
| Agenda | 82,818 | 1,001 | `haydenull/logseq-plugin-agenda` | MIT | Not ported. Needs a panel for plugins |
| Heatmap | 80,406 | 175 | `pengx17/logseq-plugin-heatmap` | MIT | Not ported. Needs a panel for plugins |
| Table of contents | 25,545 | 83 | `benjypng/logseq-toc-plugin` | MIT | Not ported. Works with the API of this version |
| Word count | 18,382 | 38 | `benjypng/logseq-wordcount-plugin` | MIT | Not ported. `examples/plugins/word-count` is new code, not a port |

Themes and plugins for outside services (language models, Anki, read-later services) are not in the table.

### The rules of a port

1. Read the license of the plugin first. Port only a plugin with a license that allows it. Skip a plugin with no license or a non-free license, and list it here with the reason.
2. Put each port in its own folder `plugins/NAME/` with the LICENSE file of the original, its copyright notice, and a NOTICE that names the original and says that the folder is a port. The port has the license of the original: an MIT plugin gives an MIT port.
3. Keep the code of a port out of `src/`.
4. Give each port the fewest grants.

### What the plugin API needs first

| Kind | What the API needs |
|---|---|
| Tabs, a journal calendar, a heatmap, an agenda | A panel that a plugin fills with data (text, links, cells), with no access to widgets |
| A bullet thread highlighter | Style rules from a plugin |
| A Markdown table editor | An editor for one block |
| A todo list, a table of contents | Nothing new: `read-pages`, `write`, `commands` |
