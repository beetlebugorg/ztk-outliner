# Measures the speed of the app on a graph. It runs inside the app:
#   ztk --headless --allow clock,random,interp,package,env,event src/main.tcl --run tools/perf.tcl GRAPH
# SPDX-License-Identifier: AGPL-3.0-or-later
proc ms {script} {
    set t0 [clock microseconds]
    uplevel 1 $script
    return [format %.1f [expr {([clock microseconds] - $t0) / 1000.0}]]
}
proc row {name value} {puts [format "%-46s %10s ms" $name $value]}
set t $::ol::app::main
set root $::ol::graph::root
set cache [ol::cachepath $root]
update
puts "graph: [llength [ol::graph::pages]] pages"
after cancel ol::app::scan
row "open, no cache: list files and names" [ms {ol::graph::open $root ""}]
row "index all files (first open only)" [ms {while {[ol::graph::scanstep 500] > 0} {}}]
set ::ol::graph::cachefile $cache
row "write the index cache" [ms {ol::graph::writecache}]
row "open with the cache" [ms {ol::graph::open $root $cache}]
row "show the journals" [ms {ol::view::show $t {journals}; update}]
row "load the search text (background)" [ms {while {[ol::graph::scanstep 500] > 0} {}}]
row "show a page" [ms {ol::view::show $t {page {page 42}}; update}]
row "show a page again" [ms {ol::view::show $t {page {page 43}}; update}]
ol::view::show $t {page {page 42}}
update
set ids [ol::graph::blocks "page 42"]
row "start the editor on a block" [ms {ol::edit::start $t [ol::view::FindRow $t [lindex $ids 1] 1] end; update}]
set n 0
set total [ms {
    foreach c [split "The quick brown fox jumps over the lazy dog" ""] {
        ztk::inject . text $c
        incr n
    }
}]
row "type one character, the script (mean of $n)" [format %.2f [expr {$total / $n}]]
set total [ms {
    foreach c [split "The quick brown fox jumps over the lazy dog" ""] {
        ztk::inject . text $c
        update
    }
}]
row "type one character, with the frame (mean of $n)" [format %.2f [expr {$total / $n}]]
row "write the typed text to the graph" [ms {ol::edit::commit $t; update}]
row "new block (Enter)" [ms {ztk::inject . key Return; update}]
row "indent (Tab)" [ms {ztk::inject . key Tab; update}]
row "undo" [ms {ztk::inject . key z -state 4; update}]
row "save the file" [ms {ol::edit::stop $t; ol::graph::flush}]
row "search: one word" [ms {set r [ol::graph::search "parser" 50]}]
row "search: two words" [ms {set r [ol::graph::search "render widget" 50]}]
row "search: page name" [ms {set r [ol::graph::search "page 99" 50]}]
row "simple query (task TODO), first run" [ms {set r [ol::query::run {(task TODO)} ""]}]
puts "  [llength [dict get $r items]] results"
row "simple query (task TODO), second run" [ms {set r [ol::query::run {(task TODO)} ""]}]
row "simple query (and \[\[Page 7\]\] (task TODO))" [ms {set r [ol::query::run {(and [[Page 7]] (task TODO))} ""]}]
row "advanced query: marker and journal day" [ms {set r [ol::query::run_form [ol::edn::read {[:find (pull ?h [*]) :in $ ?start ?today :where [?h :block/marker ?m] [(contains? #{"NOW" "DOING" "LATER"} ?m)] [?h :block/page ?p] [?p :block/journal? true] [?p :block/journal-day ?d] [(>= ?d ?start)] [(<= ?d ?today)]]}] ""]}]
row "backlinks of a page" [ms {set r [ol::graph::backlinks "page 7"]}]
# Scroll a long view and count the frames.
ol::view::show $t {journals}
set ::ol::view::V($t,journals) 60
ol::view::Render $t
update
set frames 120
set total [ms {
    for {set i 0} {$i < $frames} {incr i} {
        $t yview scroll 3 units
        update
    }
}]
row "scroll one frame (mean of $frames)" [format %.2f [expr {$total / $frames}]]
exit
