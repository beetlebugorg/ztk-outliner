# Plugins: the scope, the grants, the activity log, and its hash chain.
set g [tmpgraph graph4]
ol::date::now_set 20261127
ol::graph::open $g
ol::graph::scanall
set root [file dirname $::here]
set ol::plugin::P [dict create]
set ol::plugin::scope [dict create]
set ol::plugin::log {}
set ol::plugin::hashed 0
set ol::plugin::logfile $g/activity.log
ol::plugin::load_all [list $root/examples/plugins $root/tests/plugins]
check "plugins" [ol::plugin::ids] {nosy task-counter word-count}
check "off at the start" [ol::plugin::mode word-count] off
check "not loaded" [info exists ol::plugin::RT(word-count,loaded)] 0
proc last {{n 1}} {
    set out {}
    foreach e [lrange [ol::plugin::entries] 0 [expr {$n - 1}]] {
        lappend out [list [dict get $e action] [dict get $e target] [dict get $e result]]
    }
    return $out
}
# A Tcl plugin, on for one page.
set ol::plugin::testpage tcl
ol::plugin::set_page word-count tcl 1
check "loaded" [info exists ol::plugin::RT(word-count,loaded)] 1
ol::plugin::run_label word-count "Count the words of this page"
check "notify" [lindex [last] 0] {notify {Tcl has 8 words in 4 blocks.} ok}
set ol::plugin::testpage outliner
ol::plugin::run_label word-count "Count the words of this page"
check "command outside the scope" [lindex [last] 0] {{command: run} Outliner {blocked: the plugin is not on for this page}}
# A plugin that tries calls outside its grants.
set ol::plugin::testpage tcl
ol::plugin::set_page nosy tcl 1
set before [ol::graph::content [lindex [ol::graph::blocks tcl] 0]]
ol::plugin::run_label nosy Snoop
set res {}
foreach e [lreverse [ol::plugin::entries "" nosy 9]] {lappend res [dict get $e result]}
check "blocked calls" [lrange $res 1 end] [list \
    {blocked: the plugin is not on for this page} \
    {blocked: the plugin has no grant for the host "example.org"} \
    {blocked: the plugin has no grant "files"} \
    ok ok \
    {blocked: the plugin has no grant "write"} \
    {blocked: the plugin has no grant "notify"} \
    ok]
check "log of the plugin" [lindex [last] 0] {log {results: 1 1 1 1 1 1 1} ok}
check "no change" [ol::graph::content [lindex [ol::graph::blocks tcl] 0]] $before
ol::plugin::run_label nosy Spin
check "compute limit" [string match "error: *limit*" [lindex [lindex [last] 0] 2]] 1
# A WebAssembly plugin.
set ol::plugin::testpage "nov 27th, 2026"
ol::plugin::set_page task-counter "nov 27th, 2026" 1
ol::plugin::run_label task-counter "Count the tasks of this page"
check "wasm notify" [lindex [last] 0] {notify {3 open tasks and 0 done tasks on this page.} ok}
check "wasm read is in the log" [lindex [last 2] 1] {{read: page text} {Nov 27th, 2026} ok}
set ol::plugin::testpage tcl
ol::plugin::run_label task-counter "Count the tasks of this page"
check "wasm outside the scope" [lindex [lindex [last] 0] 2] {blocked: the plugin is not on for this page}
# The whole graph, and the revoke.
ol::plugin::set_scope word-count graph
set ol::plugin::testpage outliner
ol::plugin::run_label word-count "Count the words of this page"
check "graph scope" [lindex [lindex [last] 0] 2] ok
ol::plugin::set_scope word-count off
check "revoke unloads" [info exists ol::plugin::RT(word-count,loaded)] 0
set s [ol::plugin::summary word-count]
check "summary read" [lsort [dict keys [dict get $s read]]] {Outliner Tcl}
check "summary blocked" [dict get [ol::plugin::summary nosy] blocked] 5
check "filter" [llength [ol::plugin::entries "example.org"]] 1
# The hash chain.
ok "flush" [expr {[ol::plugin::flushlog] > 20}]
check "verify" [lindex [ol::plugin::verify] 0] ok
set text [ol::graph::readfile $g/activity.log]
ol::graph::writefile $g/activity.log [string map {example.org example.com} $text]
check "a changed line shows" [lindex [ol::plugin::verify] 0] bad
set lines [split [string trimright $text \n] \n]
ol::graph::writefile $g/activity.log "[join [lreplace $lines 5 5] \n]\n"
check "a removed line shows" [ol::plugin::verify] {bad 6}
ol::graph::writefile $g/activity.log $text
check "verify again" [lindex [ol::plugin::verify] 0] ok
# Private pages, blocks, and properties. No plugin sees them.
set ids [ol::graph::blocks tcl]
ol::graph::begin
ol::graph::set_content [lindex $ids 0] "Tcl is a language.\nsalary:: 100\nmood:: fine"
ol::graph::set_content [lindex $ids 1] "A secret\nprivate:: true"
ol::graph::new_block [ol::graph::file_of [lindex $ids 1]] 2 2 "A child of the secret"
ol::graph::set_content [lindex [ol::graph::blocks "reading list"] 0] "private:: true"
ol::graph::commit
set ol::plugin::privcfg [list {} {salary}]
set ol::plugin::privroot $::ol::graph::root
ol::plugin::set_scope word-count graph
set ol::plugin::testpage tcl
check "private blocks withheld" [llength [ol::plugin::page_blocks word-count tcl]] 3
check "private property removed" [dict get [ol::plugin::block_get word-count [lindex $ids 0]] content] "Tcl is a language.\nmood:: fine"
check "private property not in the dict" [dict exists [dict get [ol::plugin::block_get word-count [lindex $ids 0]] properties] salary] 0
check "private block" [catch {ol::plugin::block_get word-count [lindex $ids 1]} e] 1
check "private block reason" $e "blocked: the block is private"
check "private page" [catch {ol::plugin::page_read word-count "Reading list"} e] 1
check "private page reason" $e "blocked: the page is private"
ok "page text has no secret" [expr {[string first secret [ol::plugin::page_read word-count tcl]] < 0 && [string first salary [ol::plugin::page_read word-count tcl]] < 0}]
ok "page list has no private page" [expr {"Reading list" ni [ol::plugin::page_list word-count]}]
# The grant for whole pages.
dict set ol::plugin::P word-count grants {read commands notify}
check "no whole page with read alone" [catch {ol::plugin::page_read word-count tcl} e] 1
check "single block with read" [catch {ol::plugin::block_get word-count [lindex $ids 0]}] 0
# What a plugin has seen.
set seen [ol::plugin::seen word-count Tcl]
ok "seen has the block" [expr {[lsearch -index 2 $seen "Tcl is a language."] >= 0}]
ok "seen has no secret" [expr {[string first secret $seen] < 0}]
check "isolation level" [ol::plugin::isolation] sandbox
# Start time and call cost.
ol::plugin::set_scope word-count off
set pt0 [clock microseconds]
ol::plugin::set_scope word-count graph
puts "  Tcl plugin start: [expr {([clock microseconds] - $pt0) / 1000.0}] ms"
dict set ol::plugin::P word-count grants {read read-pages commands notify}
set pt0 [clock microseconds]
for {set i 0} {$i < 200} {incr i} {ol::plugin::Invoke word-count bench {outliner page current}}
puts "  Tcl plugin call (request, check, record, answer): [expr {([clock microseconds] - $pt0) / 200.0}] us"
ol::plugin::set_scope task-counter off
set pt0 [clock microseconds]
ol::plugin::set_scope task-counter graph
puts "  WebAssembly plugin start: [expr {([clock microseconds] - $pt0) / 1000.0}] ms"
set pt0 [clock microseconds]
for {set i 0} {$i < 50} {incr i} {ol::plugin::run_label task-counter "Count the tasks of this page"}
puts "  WebAssembly command (4 host calls): [expr {([clock microseconds] - $pt0) / 50.0}] us"
