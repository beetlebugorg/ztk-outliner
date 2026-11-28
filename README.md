# Outliner

Private notes in plain Markdown and Org files, with links, journals, and queries. A native ztcl/ztk port of [Logseq](https://github.com/logseq/logseq), for Linux, macOS, Windows, and the web.

[![CI](https://github.com/beetlebugorg/ztk-outliner/actions/workflows/ci.yml/badge.svg)](https://github.com/beetlebugorg/ztk-outliner/actions/workflows/ci.yml)
[![License: AGPL-3.0](https://img.shields.io/badge/license-AGPL--3.0-blue.svg)](LICENSE)

**Site:** https://beetlebug.org/ztk-outliner/ · **[Try it in your browser](https://beetlebug.org/ztk-outliner/app/)** · **[Docs](https://beetlebug.org/ztk-outliner/docs/)**

[![Outliner in a browser with the demo graph](docs/screens/web.png)](https://beetlebug.org/ztk-outliner/app/)

Outliner opens the folder of a Logseq file graph and writes the same files. It is one native program with no browser engine and no JavaScript. Plugins are off until you turn them on for a page, and each call of a plugin is in a report.

> [!NOTE]
> "Outliner" is a working name. Outliner is not a product of Logseq Inc. This is a beta: keep a backup of your graph.

## Try it and install

- **In a browser:** [https://beetlebug.org/ztk-outliner/app/](https://beetlebug.org/ztk-outliner/app/) has a demo graph. The notes stay in the file store of your browser. [Outliner in a browser](https://beetlebug.org/ztk-outliner/docs/guide/web.html) has the details.
- **Releases:** [the releases page](https://github.com/beetlebugorg/ztk-outliner/releases) has a program for Linux (x86_64, arm64), macOS (a universal app), and Windows (x86_64). No release exists yet.
- **From source:**

```sh
git clone https://github.com/beetlebugorg/ztk-outliner
cd ztk-outliner
tools/build.sh                  # needs Zig 0.17.0 and glslc; builds the pinned ztk, then dist/outliner
dist/outliner ~/Documents/my-graph
```

![The journals in Outliner: tasks, links, tags, and the default query of the day](docs/screens/journals-light.png)

## Your notes stay yours

Notes are private data. Outliner treats them as the thing to protect.

- **Plain files on your disk.** No account, no server, no telemetry. The program has no network code of its own.
- **Plugins are off by default.** You turn a plugin on for one page or for the graph. A plugin gets only what its manifest asks for, and you see that list first.
- **Private pages, blocks, and properties.** A page or a block with `private:: true` reaches no plugin, with any grant.
- **A full activity report.** Each read, each change, and each blocked call of a plugin is in a log that you can search, with the page and the block that it touched. A hash chain shows a change of the log.
- **What has this plugin seen?** One click lists each block that a plugin received.
- **No JavaScript.** A plugin is a Tcl script in a safe interpreter or a WebAssembly module with only its own memory.

Plugins in an isolated virtual machine, and tasks for a language model that sees only the documents of the task, are the next steps. [Security](https://beetlebug.org/ztk-outliner/docs/guide/security.html) says what this version does and does not do.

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
- **Fast.** A graph of 10,730 pages opens in 0.6 s. A typed character needs 0.5 ms of script. [Speed](https://beetlebug.org/ztk-outliner/docs/perf.html) has each number.

| | |
|---|---|
| ![A page with properties, code, a query, an embed, and linked references](docs/screens/page-dark.png) | ![The slash menu](docs/screens/slash-light.png) |
| ![The graph view](docs/screens/graph-dark.png) | ![The right sidebar](docs/screens/sidebar-light.png) |

## Documentation

The docs are on the site: [https://beetlebug.org/ztk-outliner/docs/](https://beetlebug.org/ztk-outliner/docs/).

- The user guide: [Get started](https://beetlebug.org/ztk-outliner/docs/guide/getting-started.html), [The outliner](https://beetlebug.org/ztk-outliner/docs/guide/outliner.html), [Links](https://beetlebug.org/ztk-outliner/docs/guide/links.html), [Journals](https://beetlebug.org/ztk-outliner/docs/guide/journals.html), [Queries](https://beetlebug.org/ztk-outliner/docs/guide/queries.html), [Plugins](https://beetlebug.org/ztk-outliner/docs/guide/plugins.html), [Agent tasks](https://beetlebug.org/ztk-outliner/docs/guide/tasks.html), [In a browser](https://beetlebug.org/ztk-outliner/docs/guide/web.html), [Security](https://beetlebug.org/ztk-outliner/docs/guide/security.html), [Keyboard](https://beetlebug.org/ztk-outliner/docs/guide/keyboard.html), [Move a Logseq graph](https://beetlebug.org/ztk-outliner/docs/guide/from-logseq.html).
- For developers: [Architecture](https://beetlebug.org/ztk-outliner/docs/dev/architecture.html), [The plugin API](https://beetlebug.org/ztk-outliner/docs/dev/plugins.html), [Build and test](https://beetlebug.org/ztk-outliner/docs/dev/building.html), [The port plan](https://beetlebug.org/ztk-outliner/docs/port-plan.html), [Releases](https://beetlebug.org/ztk-outliner/docs/release.html).
- [Speed](https://beetlebug.org/ztk-outliner/docs/perf.html) and the [changelog](https://beetlebug.org/ztk-outliner/docs/changelog.html).

The same pages are in [docs/](docs/) as Markdown.

## Status

Outliner is a beta. The file graph, the editor, links, queries, the graph view, export, and plugins work. The DB graph of Logseq, whiteboards, PDF annotation, flashcards, and sync are not in Outliner. [The port plan](https://beetlebug.org/ztk-outliner/docs/port-plan.html) has the state of each feature. The code and the docs were written largely with AI coding agents, under human direction. Review the code before you depend on it.

## Credits and license

Outliner is a port of [Logseq](https://github.com/logseq/logseq), Copyright (C) Logseq Inc. and the Logseq contributors, under the GNU Affero General Public License, version 3. The file format, the behavior of the outliner, the query language, the commands, and the shortcuts follow Logseq, and parts of the code are ports of Logseq code to Tcl. Outliner has the same license: [AGPL-3.0](https://github.com/beetlebugorg/ztk-outliner/blob/main/LICENSE). [NOTICE](https://github.com/beetlebugorg/ztk-outliner/blob/main/NOTICE) has the details.

Outliner runs on [ztcl](https://github.com/beetlebugorg/ztcl) and [ztk](https://github.com/beetlebugorg/ztk).

Contact: [opensource@beetlebug.org](mailto:opensource@beetlebug.org).
