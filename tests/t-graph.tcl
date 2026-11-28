# The graph: pages, references, edits, undo, and save.
set g [tmpgraph graph1]
ol::date::now_set 20261127
check "file count" [ol::graph::open $g $g/logseq/.outliner-index] 9
ol::graph::scanall
check "pages" [lsort [ol::graph::pages]] {{ada lovelace} {nov 26th, 2026} {nov 27th, 2026} outliner {plain notes} projects projects/outliner {reading list} tcl}
check "title of org" [ol::graph::pagename "ada lovelace"] "Ada Lovelace"
check "alias" [ol::graph::resolve "The Port"] outliner
check "journals" [ol::graph::journals] {{nov 27th, 2026} {nov 26th, 2026}}
set bl [ol::graph::backlinks Outliner]
set names {}
foreach row $bl {lappend names [lindex $row 0]}
check "backlink pages" $names {{nov 27th, 2026} projects projects/outliner tcl}
check "backlink block" [ol::graph::content [lindex [lindex [lindex $bl 0] 1] 0]] {Planned the [[Outliner]] port with #planning}
set b [ol::graph::byuuid 6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f]
check "block by id" [lindex [split [ol::graph::content $b] \n] 0] "A port of an outliner to ztcl and ztk."
check "block refs" [llength [ol::graph::blockrefs 6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f]] 2
set ids [ol::graph::blocks Tcl]
check "blocks of Tcl" [llength $ids] 4
# The outline edits.
set ids [ol::graph::blocks "Nov 27th, 2026"]
lassign $ids b1 b2 b3 b4 b5 b6
proc levels {page} {
    set out {}
    foreach id [ol::graph::blocks $page] {lappend out [ol::graph::level $id]}
    return $out
}
check "levels" [levels "Nov 27th, 2026"] {1 1 2 2 1 1}
ol::graph::begin
check "indent first" [ol::outline::indent [list $b1]] 0
check "indent" [ol::outline::indent [list $b2]] 1
ol::graph::commit
check "levels after indent" [levels "Nov 27th, 2026"] {1 2 3 3 1 1}
ol::graph::begin
ol::outline::outdent [list $b3]
ol::graph::commit
check "levels after outdent" [levels "Nov 27th, 2026"] {1 2 2 3 1 1}
ol::graph::undo
ol::graph::undo
check "levels after undo" [levels "Nov 27th, 2026"] {1 1 2 2 1 1}
set f [ol::graph::file_of $b1]
check "undo gives the bytes" [ol::graph::text $f] [ol::graph::readfile $f]
ol::graph::redo
check "levels after redo" [levels "Nov 27th, 2026"] {1 2 3 3 1 1}
ol::graph::undo
ol::graph::begin
check "move down" [ol::outline::move [list $b2] 1] 1
ol::graph::commit
check "order after move" [ol::graph::blocks "Nov 27th, 2026"] [list $b1 $b5 $b2 $b3 $b4 $b6]
ol::graph::begin
ol::outline::move [list $b2] -1
set n [ol::outline::insert $b2 after {New [[Tcl]] block}]
ol::graph::set_content $b1 "Changed"
ol::graph::commit
check "order after insert" [ol::graph::blocks "Nov 27th, 2026"] [list $b1 $b2 $b3 $b4 $n $b5 $b6]
check "dirty" [ol::graph::isdirty] 1
ol::graph::flush
set want [string map [list {- Planned the [[Outliner]] port with #planning} {- Changed} "- A block with" "- New \[\[Tcl\]\] block\n- A block with"] [ol::graph::readfile [file join $::here graph journals 2026_11_27.md]]]
check "saved text" [ol::graph::readfile $f] $want
set names {}
foreach row [ol::graph::backlinks Tcl] {lappend names [lindex $row 0]}
check "index follows the edit" $names {{nov 27th, 2026} outliner {plain notes} projects/outliner}
# A file with space indents keeps them after an edit.
set ids [ol::graph::blocks Projects/Outliner]
ol::graph::begin
ol::graph::set_content [lindex $ids 1] "Two spaces, edited"
ol::graph::commit
ol::graph::flush
check "indent unit" [ol::graph::readfile [ol::graph::file_of [lindex $ids 0]]] "- The work on \[\[Outliner\]\].\n    - Two spaces, edited\n        - Deeper \[\[Tcl\]\]\n    - Back\n- Last line has no newline\n"
# A new page has no file until it has text.
set ids [ol::graph::blocks "New Page/Child"]
set nf [ol::graph::file_of [lindex $ids 0]]
check "new path" [file tail $nf] "New Page___Child.md"
ol::graph::begin
ol::graph::set_content [lindex $ids 0] "First"
ol::graph::commit
ol::graph::flush
check "new file" [ol::graph::readfile $nf] "- First\n"
set ids [ol::graph::blocks "Dec 1st, 2026"]
check "journal path" [file tail [ol::graph::file_of [lindex $ids 0]]] 2026_12_01.md
# Delete, collapse, and move to another page.
set ids [ol::graph::blocks Outliner]
set goals [lindex $ids 2]
check "visible" [llength [ol::outline::visible $ids]] [expr {[llength $ids] - 4 - 0}]
ol::graph::begin
ol::outline::delete [list $goals]
ol::graph::commit
check "delete with children" [llength [ol::graph::blocks Outliner]] [expr {[llength $ids] - 5}]
ol::graph::undo
ol::graph::begin
ol::outline::move_to [list $goals] [lindex [ol::graph::blocks Tcl] 0] child
ol::graph::commit
check "moved" [levels Tcl] {1 2 3 3 4 4 1 1 1}
ol::graph::undo
check "moved back" [levels Tcl] {1 1 1 1}
# The cache gives the same index with no scan.
ol::graph::flush
ol::graph::writecache
ol::graph::open $g $g/logseq/.outliner-index
check "cache hit" [ol::graph::scanleft] 0
check "alias from cache" [ol::graph::resolve "The Port"] outliner
set names {}
foreach row [ol::graph::backlinks Outliner] {lappend names [lindex $row 0]}
check "backlinks from cache" $names {projects projects/outliner tcl}
ol::graph::scanall
check "search" [llength [ol::graph::search "mythical"]] 1
check "search page" [lindex [ol::graph::search "read"] 0] {page {reading list}}
