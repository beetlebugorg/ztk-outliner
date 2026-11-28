# Outliner

Outliner is an outliner for notes in plain Markdown and Org files, with links, journals, and queries. It is a ztcl/ztk port of [Logseq](https://github.com/logseq/logseq): it opens the folder of a Logseq file graph and writes the same files. It is one native program with no browser engine and no JavaScript.

> [!NOTE]
> "Outliner" is a working name. Outliner is not a product of Logseq Inc. This is a beta: keep a backup of your graph.

**[Try it in your browser](https://beetlebugorg.github.io/ztk-outliner/app/)** with a demo graph. Nothing to install: the notes stay in the file store of your browser. [Outliner in a browser](docs/guide/web.md) has the details.

[![Outliner in a browser with the demo graph](docs/screens/web.png)](https://beetlebugorg.github.io/ztk-outliner/app/)

![The journals in Outliner: tasks, links, tags, and the default query of the day](docs/screens/journals-light.png)

## Your notes stay yours

Notes are private data. Outliner treats them as the thing to protect.

- **Plain files on your disk.** No account, no server, no telemetry. The program has no network code of its own.
- **Plugins are off by default.** You turn a plugin on for one page or for the graph. A plugin gets only what its manifest asks for, and you see that list first.
- **Private pages, blocks, and properties.** A page or a block with `private:: true` reaches no plugin, with any grant.
- **A full activity report.** Each read, each change, and each blocked call of a plugin is in a log that you can search, with the page and the block that it touched. A hash chain shows a change of the log.
- **What has this plugin seen?** One click lists each block that a plugin received.
- **No JavaScript.** A plugin is a Tcl script in a safe interpreter or a WebAssembly module with only its own memory.

Plugins in an isolated virtual machine, and tasks for a language model that sees only the documents of the task, are the next steps. [Security](docs/guide/security.md) says what this version does and does not do.

| | |
|---|---|
| ![The plugin panel](docs/screens/plugins-light.png) | ![The activity report](docs/screens/activity-dark.png) |

## Features

- **The same files as Logseq.** Markdown and Org, `journals/` and `pages/`, properties, block ids, `config.edn`. A file with no edit keeps each byte.
- **The outliner.** Blocks, indent and outdent, move, collapse, zoom, block selection, undo and redo, live rendering.
- **Links.** `[[Page]]`, `#tag`, `((block reference))`, embeds, aliases, linked and unlinked references.
- **Journals** with templates and default queries.
- **Queries.** Simple queries such as `{{query (and [[project]] (task TODO))}}` and advanced queries in Datalog.
- **Search** of page names and block text.
- **The graph view**, the right sidebar, a light and a dark theme.
- **Export** as Markdown, text, HTML, OPML, and JSON.
- **On the web.** The same app runs in a browser, with your notes in its private file store or in a folder that you pick.
- **Fast.** A graph of 10,730 pages opens in 0.6 s. A typed character needs 0.5 ms of script. [Speed](docs/perf.md) has each number.

| | |
|---|---|
| ![A page with properties, code, a query, an embed, and linked references](docs/screens/page-dark.png) | ![The slash menu](docs/screens/slash-light.png) |
| ![The graph view](docs/screens/graph-dark.png) | ![The right sidebar](docs/screens/sidebar-light.png) |

## Install

The [releases](https://github.com/beetlebugorg/ztk-outliner/releases) have a program for Linux (x86_64, arm64), macOS (a universal app), and Windows (x86_64). No release exists yet. Until the first one, build from source:

```sh
git clone https://github.com/beetlebugorg/ztk-outliner
cd ztk-outliner
tools/build.sh                  # needs Zig 0.17.0; builds the pinned ztk, then dist/outliner
dist/outliner ~/Documents/my-graph
```

## Documentation

- The user guide: [Get started](docs/guide/getting-started.md), [The outliner](docs/guide/outliner.md), [Links](docs/guide/links.md), [Journals](docs/guide/journals.md), [Queries](docs/guide/queries.md), [Plugins](docs/guide/plugins.md), [Agent tasks](docs/guide/tasks.md), [In a browser](docs/guide/web.md), [Security](docs/guide/security.md), [Keyboard](docs/guide/keyboard.md), [Move a Logseq graph](docs/guide/from-logseq.md).
- For developers: [Architecture](docs/dev/architecture.md), [The plugin API](docs/dev/plugins.md), [Build and test](docs/dev/building.md), [The port plan](docs/port-plan.md), [Releases](docs/release.md).
- [Speed](docs/perf.md) and the [changelog](CHANGELOG.md).

## Status

Outliner is a beta. The file graph, the editor, links, queries, the graph view, export, and plugins work. The DB graph of Logseq, whiteboards, PDF annotation, flashcards, and sync are not in Outliner. [The port plan](docs/port-plan.md) has the state of each feature. The code and the docs were written largely with AI coding agents, under human direction. Review the code before you depend on it.

## Credits and license

Outliner is a port of [Logseq](https://github.com/logseq/logseq), Copyright (C) Logseq Inc. and the Logseq contributors, under the GNU Affero General Public License, version 3. The file format, the behavior of the outliner, the query language, the commands, and the shortcuts follow Logseq, and parts of the code are ports of Logseq code to Tcl. Outliner has the same license: [AGPL-3.0](LICENSE). [NOTICE](NOTICE) has the details.

Outliner runs on [ztcl](https://github.com/beetlebugorg/ztcl) and [ztk](https://github.com/beetlebugorg/ztk).

Contact: [opensource@beetlebug.org](mailto:opensource@beetlebug.org).
