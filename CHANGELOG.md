# Changelog

## 0.1.0-beta.1 (not released)

The first version. Outliner is a port of Logseq (the file graph, tag 0.10.9) to ztcl and ztk.

### The start

- A path that is not a graph folder: a folder inside a graph and a folder with one graph below it open that graph. For each other folder, a screen lists the graphs below it and the graphs of Logseq on this machine, and can start a new graph in the folder.

### The file graph

- Reads and writes the Markdown and Org files of a Logseq graph. A file with no edit keeps each byte.
- Pages, journals, namespaces, aliases, the `title` property, and the keys of `config.edn` that the port plan lists.
- An index of references, block ids, aliases, and task markers, with a cache. A start reads only the files with a change.

### The editor

- Blocks in one text widget: new block, split, merge, indent, outdent, move, collapse, zoom.
- Block selection, cut, copy, and paste of blocks, undo and redo.
- The slash menu, the `<` menu, page completion after `[[` and `#`, block search after `((`, and templates.
- Live rendering: bold, italic, strike, highlight, code, links, tags, block references, headings, tasks, priorities, properties, code blocks, quotes.

### Links and queries

- Linked references, unlinked references, block references, block and page embeds.
- Search of page names and block text.
- Simple queries and advanced queries (Datalog), with the default queries of the journals.

### The window

- The left sidebar with favorites and recent pages, the right sidebar, the graph view, and a light and a dark theme.
- Export of a page or the graph as Markdown, text, HTML, OPML, and JSON.

### Plugins

- Tcl plugins in a safe interpreter and WebAssembly plugins, with no JavaScript.
- A plugin is off until the user turns it on for a page or for the graph.
- Grants in the manifest: `read`, `read-pages`, `write`, `commands`, `notify`, `network`, `files`.
- Private pages, private blocks, and private properties reach no plugin.
- An activity report with each read, change, and blocked call, a search, and a hash chain.
- A list of each block that a plugin received.

### Agent tasks

- A panel for a task and its scope (a tag, a query, or a list of pages), with a preview of each block that the task gets. The run of a task is not in this version.

### The web version

- The app runs in a browser with the web build of ztk. The notes are in the private file store of the browser, or in a folder of the computer in Chrome and Edge. Plugins and the run of agent tasks are off there.

### Not in this version

- Plugins in a virtual machine or a child process. The ztk program does not give these levels yet. A plugin runs in a safe interpreter or in the WebAssembly engine inside the app.
- The run of an agent task with a language model in a virtual machine.
- The DB graph.
- Whiteboards, PDF annotation, flashcards, and sync.
