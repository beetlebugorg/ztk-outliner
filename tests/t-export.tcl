# Export of a page and of the graph.
set g [tmpgraph graph3]
ol::graph::open $g
ol::graph::scanall
set N \n
check "md" [ol::export::page tcl md] "- Tcl is a language. See \[\[Outliner\]\].${N}-${N}-${N}-  two spaces${N}"
ok "text" [expr {"A block with bold, italic, strike, mark, and code." in [split [ol::export::page "nov 27th, 2026" text] \n]}]
set html [ol::export::page "nov 27th, 2026" html]
ok "html link" [expr {[string first {<a class="page-ref" href="Outliner.html">Outliner</a>} $html] > 0}]
ok "html bold" [expr {[string first {<b>bold</b>} $html] > 0}]
ok "html nest" [expr {[regexp -all {<ul>} $html] == 2 && [regexp -all {</ul>} $html] == 2}]
ok "html li" [expr {[regexp -all {<li>} $html] == [regexp -all {</li>} $html]}]
set opml [ol::export::page outliner opml]
ok "opml balance" [expr {[regexp -all {<outline } $opml] == [regexp -all {</outline>} $opml]}]
set json [ol::export::page projects/outliner json]
ok "json parse" [expr {![catch {package require json; set d [json::json2dict $json]}]}]
catch {check "json tree" [dict get [lindex [dict get [lindex [dict get [lindex [dict get $d blocks] 0] children] 0] children] 0] content] "Two spaces twice"}
check "graph html" [ol::export::graph $g/out html] 10
ok "graph index" [file exists $g/out/index.html]
check "graph json" [ol::export::graph $g/out json] 1
