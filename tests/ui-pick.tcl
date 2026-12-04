# Tests of ui/pick.tcl: the screen that asks for a graph folder.
# Usage: ztk --headless --allow clock,random,interp,package,env,event tests/ui-pick.tcl
# SPDX-License-Identifier: AGPL-3.0-or-later
set here [file dirname [file normalize [info script]]]
source [file join $here .. src lib graphdir.tcl]
source [file join $here .. src ui pick.tcl]
source [file join $here ui-lib.tcl]
set base [file normalize [file join $here .. .tmp pick]]
file delete -force $base
file mkdir $base/work/a/pages $base/work/b/journals $base/empty

# Two graphs below the folder: the list has both, and Open gives the picked one.
set res [ol::graphdir::resolve $base/work {}]
after 50 {
    check "the text" [.pick.text cget -text] "$base/work is not a graph folder. It has 2 graphs below it."
    check "the list" [.pick.list get 0 end] [list $base/work/a $base/work/b]
    check "open is on" [.pick.b.open cget -state] normal
    check "a new graph can start in the folder" [.pick.b.new cget -text] "Start a new graph in work"
    .pick.list selection clear 0 end
    .pick.list selection set 1
    .pick.b.open invoke
}
check "open gives the picked graph" [ol::graphdir::ask $res] $base/work/b
check "the screen is gone" [winfo exists .pick] 0

# No graph: Open is off, and a new graph starts in the folder.
set res [ol::graphdir::resolve $base/empty {}]
after 50 {
    check "an empty list" [.pick.list size] 0
    check "open is off" [.pick.b.open cget -state] disabled
    .pick.b.new invoke
}
check "a new graph in the folder" [ol::graphdir::ask $res] $base/empty
check "the folder is a graph now" [ol::graphdir::is_graph $base/empty] 1

# A folder that does not exist: no new graph, and Quit gives no folder.
set res [ol::graphdir::resolve $base/nosuch [list $base/work/a]]
after 50 {
    check "the graphs of Logseq are in the list" [.pick.list get 0 end] [list $base/work/a]
    check "no new graph in a missing folder" [.pick.b.new cget -state] disabled
    .pick.b.quit invoke
}
check "quit gives no folder" [ol::graphdir::ask $res] ""
file delete -force $base
finish
