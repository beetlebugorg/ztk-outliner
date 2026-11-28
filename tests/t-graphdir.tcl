# Tests of lib/graphdir.tcl: the graph folder for a path of the user.
# SPDX-License-Identifier: AGPL-3.0-or-later
source [file join $::src lib graphdir.tcl]
set base [file normalize [file join $::here .. .tmp graphdir]]
file delete -force $base
# notes/ is a graph. work/a and work/b are graphs. empty/ has no graph.
file mkdir $base/notes/pages $base/notes/journals $base/notes/logseq $base/notes/assets
file mkdir $base/work/a/pages $base/work/b/journals $base/work/.hidden/pages
file mkdir $base/empty/sub/deeper $base/one/x/y/pages
close [open $base/notes/pages/Foo.md w]
close [open $base/empty/readme.txt w]

ok "a graph folder" [ol::graphdir::is_graph $base/notes]
ok "a folder with journals only is a graph" [ol::graphdir::is_graph $base/work/b]
ok "a plain folder is no graph" [expr {![ol::graphdir::is_graph $base/empty]}]

check "enclosing: the graph itself" [ol::graphdir::enclosing $base/notes] $base/notes
check "enclosing: pages" [ol::graphdir::enclosing $base/notes/pages] $base/notes
check "enclosing: a file of a page" [ol::graphdir::enclosing $base/notes/pages/Foo.md] $base/notes
check "enclosing: none" [ol::graphdir::enclosing $base/empty/sub] ""

check "below: two graphs, no hidden folder" [ol::graphdir::below $base/work] [list $base/work/a $base/work/b]
check "below: three levels" [ol::graphdir::below $base/one] [list $base/one/x/y]
check "below: none" [ol::graphdir::below $base/empty] {}
check "below: the top has each graph" [ol::graphdir::below $base] [list $base/notes $base/one/x/y $base/work/a $base/work/b]

check "logseq name" [ol::graphdir::logseq_name logseq_local_++home++me++my-notes.transit] /home/me/my-notes
check "logseq name of Windows" [ol::graphdir::logseq_name logseq_local_C+3A+++Users++me++notes.transit] C:/Users/me/notes
check "another file name" [ol::graphdir::logseq_name notes.transit] ""
# A home folder with two graph files of Logseq: one graph is there, one is gone.
set home $base/home
file mkdir $home/.logseq/graphs
close [open $home/.logseq/graphs/logseq_local_[string map {/ ++} $base/notes].transit w]
close [open $home/.logseq/graphs/logseq_local_[string map {/ ++} $base/gone].transit w]
check "the graphs of Logseq that exist" [ol::graphdir::logseq_known $home] [list $base/notes]
check "no Logseq folder" [ol::graphdir::logseq_known $base/empty] {}

proc kind {path {known {}}} {
    set r [ol::graphdir::resolve $path $known]
    return [list [dict get $r kind] [dict get $r root]]
}
check "resolve: a graph" [kind $base/notes] [list graph $base/notes]
check "resolve: inside, a folder" [kind $base/notes/journals] [list inside $base/notes]
check "resolve: inside, a file" [kind $base/notes/pages/Foo.md] [list inside $base/notes]
check "resolve: one graph below" [kind $base/one] [list one $base/one/x/y]
check "resolve: many" [kind $base/work] {many {}}
check "resolve: none" [kind $base/empty] {none {}}
check "resolve: missing" [kind $base/nosuch] {missing {}}
check "resolve: no path" [kind ""] {missing {}}

set r [ol::graphdir::resolve $base/work [list $base/notes $base/work/a]]
check "choices: below, then Logseq, each one time" [ol::graphdir::choices $r] [list $base/work/a $base/work/b $base/notes]
check "explain: many" [ol::graphdir::explain $r] "$base/work is not a graph folder. It has 2 graphs below it.\nGraphs below it:\n  $base/work/a\n  $base/work/b\nGraphs of Logseq on this machine:\n  $base/notes"
check "explain: none" [ol::graphdir::explain [ol::graphdir::resolve $base/empty {}]] "$base/empty is not a graph folder, and it has no graph below it. A graph folder has the folders pages and journals in it.\nNo graph of Logseq was found on this machine (~/.logseq/graphs)."
check "explain: inside" [ol::graphdir::explain [ol::graphdir::resolve $base/notes/pages {}]] "$base/notes/pages is inside a graph. Opening the graph: $base/notes"
check "explain: one" [ol::graphdir::explain [ol::graphdir::resolve $base/one {}]] "$base/one is not a graph folder, and it has one graph below it. Opening the graph: $base/one/x/y"
file delete -force $base
