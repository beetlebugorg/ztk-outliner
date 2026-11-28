# The stress test of the GUI: drives each part of the app on a large
# graph and measures how long the main thread is busy at each step.
#
# It runs inside the app, on a graph of tools/gen-stress.tcl:
#   ztk --headless --allow clock,random,interp,package,env,event tools/gen-stress.tcl GRAPH 1000000
#   ztk --headless --allow clock,random,interp,package,env,event src/main.tcl --run tests/stress.tcl GRAPH
#
# The rule: the app holds 60 frames a second, so no step keeps the main
# thread for more than 16.7 ms. A step is one action with its frame (the
# script, then `update`). A row of the report has the count of steps, the
# mean, the 99th percentile, and the longest step, and FAIL when the
# longest one is over the budget. STRESS_BUDGET sets another budget in
# ms. The exit code is 1 when a row fails or a step has an error.
# STRESS_ONLY is a list of patterns of row names to run.
# SPDX-License-Identifier: AGPL-3.0-or-later

namespace eval stress {}
set ::stress::budget 16.7
if {[info exists ::env(STRESS_BUDGET)]} {set ::stress::budget $::env(STRESS_BUDGET)}
set ::stress::only {}
if {[info exists ::env(STRESS_ONLY)]} {set ::stress::only $::env(STRESS_ONLY)}
set ::stress::rows {}
set ::stress::errors 0
set ::stress::t $::ol::app::main

proc stress::out {line} {puts $line; flush stdout}
proc stress::wanted {name} {
    if {![llength $::stress::only]} {return 1}
    foreach p $::stress::only {if {[string match $p $name]} {return 1}}
    return 0
}
# Adds a row of the report from a list of times in ms.
proc stress::report {name times} {
    set n [llength $times]
    if {$n == 0} return
    set sorted [lsort -real $times]
    set sum 0.0
    foreach x $times {set sum [expr {$sum + $x}]}
    set max [lindex $sorted end]
    set p99 [lindex $sorted [expr {int(($n - 1) * 0.99)}]]
    set verdict [expr {$max > $::stress::budget ? "FAIL" : "ok"}]
    lappend ::stress::rows [list $name $n [expr {$sum / $n}] $p99 $max $verdict]
    stress::out [format "%-4s %-52s n %5d  mean %8.2f  p99 %8.2f  max %9.2f ms" $verdict $name $n [expr {$sum / $n}] $p99 $max]
}
# The time of one run of SCRIPT with its frame, in ms.
proc stress::timed {script} {
    set t0 [clock microseconds]
    uplevel #0 $script
    update
    return [expr {([clock microseconds] - $t0) / 1000.0}]
}
# One action: SCRIPT, then its frame.
proc stress::step {name script} {
    if {![stress::wanted $name]} return
    if {[catch {set ms [stress::timed $script]} err]} {
        incr ::stress::errors
        stress::out "ERR  $name: [lindex [split $err \n] 0]"
        return
    }
    report $name [list $ms]
}
# N actions: SCRIPT with the counter `i`, each with its frame.
proc stress::steps {name n script} {
    if {![stress::wanted $name]} return
    set times {}
    for {set ::stress::i 0} {$::stress::i < $n} {incr ::stress::i} {
        if {[catch {lappend times [stress::timed $script]} err]} {
            incr ::stress::errors
            stress::out "ERR  $name, step $::stress::i: [lindex [split $err \n] 0]"
            break
        }
    }
    report $name $times
}
# Runs the event loop until the background scan of the index is done,
# and measures each turn. The search text loads later, at a search.
proc stress::drain {name} {
    set times {}
    while {[ol::graph::scanleft] > 0} {
        set t0 [clock microseconds]
        update
        after 1
        update
        lappend times [expr {([clock microseconds] - $t0) / 1000.0 - 1}]
        if {[llength $times] > 200000} break
    }
    if {[stress::wanted $name]} {stress::report $name $times}
}
proc stress::key {args} {
    set state 0
    foreach m [lrange $args 0 end-1] {incr state [dict get {Shift 1 Control 4 Alt 8} $m]}
    ztk::inject . key [lindex $args end] -state $state
}
proc stress::show {spec} {ol::app::open $spec}
# Starts the editor on block number N of the page in the view.
proc stress::edit_block {n} {
        set ids [ol::graph::blocks [lindex [ol::view::spec $::stress::t] 1]]
    ol::edit::start $::stress::t [ol::view::FindRow $::stress::t [lindex $ids $n] 1] end
}

update
stress::out "graph: [llength [ol::graph::pages]] pages, budget $::stress::budget ms"

# ---- The index in the background ----------------------------------------
stress::drain "index: one turn of the background scan"

# ---- Views ---------------------------------------------------------------
stress::step "view: the journals" {stress::show {journals}}
stress::step "view: a page" {stress::show {page {page 42}}}
stress::step "view: a page again" {stress::show {page {page 43}}}
stress::step "view: an Org page" {stress::show {page {page 19}}}
stress::step "view: a huge page (20,000 blocks)" {stress::show {page {huge 0}}}
stress::step "view: a second huge page" {stress::show {page {huge 1}}}
stress::step "view: a deep page (40 levels)" {stress::show {page deep}}
stress::step "view: a wide page (5,000 blocks)" {stress::show {page wide}}
stress::step "view: a page of long blocks" {stress::show {page long}}
stress::steps "view: 40 pages, one after the other" 40 {stress::show [list page "page [expr {$::stress::i * 997 % 40000}]"]}
stress::steps "view: back" 20 {ol::app::back}
stress::steps "view: forward" 20 {ol::app::forward}
stress::step "view: the journals again" {stress::show {journals}}

# ---- Scrolling -----------------------------------------------------------
stress::show {journals}; update
stress::steps "scroll: the journals, 3 lines a frame" 300 {$::stress::t yview scroll 3 units}
stress::steps "scroll: the journals, a page a frame" 60 {$::stress::t yview scroll 1 pages}
stress::show {page {huge 0}}; update
stress::steps "scroll: a huge page, 3 lines a frame" 300 {$::stress::t yview scroll 3 units}
stress::steps "scroll: a huge page, a page a frame" 100 {$::stress::t yview scroll 1 pages}
stress::step "scroll: a huge page, to the end" {$::stress::t yview moveto 1}
stress::step "scroll: a huge page, to the start" {$::stress::t yview moveto 0}
stress::steps "scroll: a huge page, the wheel" 120 {ztk::inject . wheel 0 -120 400 300}
stress::show {page long}; update
stress::steps "scroll: long blocks, 3 lines a frame" 200 {$::stress::t yview scroll 3 units}
stress::show {page wide}; update
stress::steps "scroll: a wide page, 3 lines a frame" 200 {$::stress::t yview scroll 3 units}

# ---- Editing -------------------------------------------------------------
stress::show {page {page 42}}; update
stress::step "edit: start the editor" {stress::edit_block 1}
stress::steps "edit: type a character" 200 {ztk::inject . text [string index "The quick brown fox jumps over the lazy dog. " [expr {$::stress::i % 45}]]}
stress::steps "edit: backspace" 40 {stress::key BackSpace}
stress::steps "edit: a new block (Enter) and two characters" 30 {stress::key Return; ztk::inject . text ab}
stress::steps "edit: indent (Tab)" 10 {stress::key Tab}
stress::steps "edit: outdent (Shift-Tab)" 10 {stress::key Shift Tab}
stress::steps "edit: move the block up" 10 {stress::key Alt Shift Up}
stress::steps "edit: move the block down" 10 {stress::key Alt Shift Down}
stress::steps "edit: the caret up" 20 {stress::key Up}
stress::steps "edit: the caret down" 20 {stress::key Down}
stress::steps "edit: collapse" 5 {stress::key Control Up}
stress::steps "edit: expand" 5 {stress::key Control Down}
stress::steps "edit: undo" 30 {stress::key Control z}
stress::steps "edit: redo" 30 {stress::key Control y}
stress::step "edit: write the block to the graph" {ol::edit::commit $::stress::t}
stress::step "edit: stop the editor and save the file" {ol::edit::stop $t; ol::graph::flush}

stress::show {page {huge 0}}; update
stress::step "edit huge: start the editor in the middle" {$::stress::t yview moveto 0.5; update; stress::edit_block 10000}
stress::steps "edit huge: type a character" 100 {ztk::inject . text x}
stress::steps "edit huge: a new block (Enter)" 10 {stress::key Return}
stress::steps "edit huge: undo" 10 {stress::key Control z}
stress::step "edit huge: stop the editor and save the file" {ol::edit::stop $t; ol::graph::flush}

stress::show {page long}; update
stress::step "edit long: start the editor" {stress::edit_block 3}
stress::steps "edit long: type a character" 100 {ztk::inject . text y}
stress::step "edit long: stop the editor" {ol::edit::stop $::stress::t}

# ---- Search and the command palette -------------------------------------
stress::step "search: open" {ol::app::search_open}
stress::steps "search: type a character" 13 {ztk::inject . text [string index "parser widget" $::stress::i]}
stress::steps "search: move in the results" 10 {stress::key Down}
stress::step "search: close" {ol::app::overlay_close}
stress::step "palette: open" {ol::app::palette_open}
stress::steps "palette: type a character" 5 {ztk::inject . text [string index "theme" $::stress::i]}
stress::step "palette: close" {ol::app::overlay_close}
stress::step "search: one word, the call" {ol::graph::search "parser" 50}
stress::step "search: two words, the call" {ol::graph::search "render widget" 50}
stress::step "search: a page name, the call" {ol::graph::search "page 99" 50}

# ---- Queries and references ---------------------------------------------
stress::step "query: (task TODO), first run" {ol::query::run {(task TODO)} ""}
stress::step "query: (task TODO), second run" {ol::query::run {(task TODO)} ""}
stress::step "query: (and [[Page 7]] (task TODO))" {ol::query::run {(and [[Page 7]] (task TODO))} ""}
stress::step "query: (property status open)" {ol::query::run {(property status open)} ""}
stress::step "references: the backlinks of a page" {ol::graph::backlinks "page 7"}

# ---- The other parts of the window --------------------------------------
stress::steps "window: the left sidebar, off and on" 6 {ol::app::toggle_left}
stress::steps "window: the right sidebar, off and on" 6 {ol::app::toggle_right}
stress::step "window: a page in the right sidebar" {ol::app::sidebar_add {page {page 7}}}
stress::steps "window: the theme, dark and light" 4 {ol::app::toggle_theme}
stress::step "window: the graph view" {ol::app::graph_open}
stress::step "window: back to a page" {stress::show {page {page 42}}}
stress::steps "window: resize, larger" 60 {wm geometry . [expr {900 + $::stress::i * 12}]x[expr {600 + $::stress::i * 7}]}
stress::steps "window: resize, smaller" 60 {wm geometry . [expr {1620 - $::stress::i * 12}]x[expr {1020 - $::stress::i * 7}]}
stress::show {page {huge 0}}; update
stress::steps "window: resize with a huge page" 40 {wm geometry . [expr {900 + $::stress::i * 15}]x[expr {600 + $::stress::i * 9}]}

# ---- The report ----------------------------------------------------------
set fails 0
foreach r $::stress::rows {if {[lindex $r 5] eq "FAIL"} {incr fails}}
stress::out ""
stress::out "[llength $::stress::rows] rows, $fails over the budget of $::stress::budget ms, $::stress::errors errors"
if {$fails} {
    stress::out "The slowest rows:"
    foreach r [lrange [lsort -real -decreasing -index 4 $::stress::rows] 0 14] {
        stress::out [format "  %9.2f ms  %s" [lindex $r 4] [lindex $r 0]]
    }
}
exit [expr {$fails > 0 || $::stress::errors > 0}]
