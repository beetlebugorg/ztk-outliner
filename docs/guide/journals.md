# Journals

The journals are one page for each day. The start view shows today and the days before it.

- The title of a day follows `:journal/page-title-format` of `config.edn`. The default is `MMM do, yyyy`, such as `Nov 27th, 2026`.
- The file of a day follows `:journal/file-name-format`. The default is `yyyy_MM_dd`.
- A link such as `[[Nov 27th, 2026]]` opens the day. `/Today`, `/Tomorrow`, and `/Yesterday` insert such a link.
- Alt+J opens the journals.

## Default queries

`:default-queries {:journals [...]}` in `config.edn` has queries that the page of today shows under its blocks. The config of a new Logseq graph has a query for the tasks with `NOW` and `DOING`.

## A template for each day

`:default-templates {:journals "NAME"}` names a template. Outliner reads the key. It does not insert the template into a new day yet: use `/Template`.
