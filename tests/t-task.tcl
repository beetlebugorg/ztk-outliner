# Agent tasks: the scope, the preview, and the text that a task gets.
set g [tmpgraph graph5]
ol::graph::open $g
ol::graph::scanall
set ol::plugin::privcfg [list {} {}]
set ol::plugin::privroot $::ol::graph::root
set r [ol::task::resolve {tag Tcl}]
check "tag scope pages" [lsort [dict keys [dict get $r pages]]] {outliner {plain notes} projects/outliner}
set pv [ol::task::preview $r]
check "preview blocks" [dict get $pv blocks] 15
set text [ol::task::package $r]
ok "package has the tagged block" [expr {[string first {Deeper [[Tcl]]} $text] > 0}]
ok "package has no other page" [expr {[string first "Mythical" $text] < 0 && [string first "Buy tea" $text] < 0}]
ok "package has no block id" [expr {[string first "id::" $text] < 0}]
check "query scope" [dict get [ol::task::preview [ol::task::resolve {query {(task TODO)}}]] blocks] 2
check "pages scope" [dict get [ol::task::preview [ol::task::resolve {pages {Tcl Projects}}]] pages] 2
check "missing page" [dict get [ol::task::resolve {pages {Nope}}] error] {The page "Nope" does not exist.}
# A private block stays out of each scope.
set ids [ol::graph::blocks projects/outliner]
ol::graph::begin
ol::graph::set_content [lindex $ids 2] "Deeper \[\[Tcl\]\]\nprivate:: true"
ol::graph::commit
set r [ol::task::resolve {tag Tcl}]
check "private withheld" [dict get $r withheld] 1
ok "private not in the package" [expr {[string first "Deeper" [ol::task::package $r]] < 0}]
check "no runner" [catch {ol::task::run "Summarize" {tag Tcl}} e] 1
check "the try is in the log" [dict get [lindex [ol::plugin::entries "" agent-task 1] 0] action] "task: scope"
