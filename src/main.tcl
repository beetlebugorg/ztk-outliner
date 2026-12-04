# Outliner: the main script.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Usage: outliner ?options? ?graph folder?
#   --theme light|dark   the theme at the start
#   --page NAME          the page at the start (default: the journals)
#   --run FILE           a script that runs after the window is up (tests)

namespace eval ol {
    variable dir ""
    catch {set dir [file dirname [file normalize [info script]]]}
    variable version 0.1.0
    variable web [info exists ::ol_web]    ;# 1 in the build for a browser
}

# The web build has each file in one script, so it loads no file here.
if {!$ol::web} {foreach f {lib/fmt lib/block lib/date lib/edn lib/graph lib/outline lib/query lib/datalog
    lib/export lib/sha256 lib/db lib/plugin lib/task lib/graphdir ui/theme ui/view ui/edit ui/popup ui/app ui/graphview
    ui/dialogs ui/pick} {
    set p [file join $ol::dir $f.tcl]
    if {[file exists $p]} {source $p}
}}

# Gives the folder of the user data of the app: the index caches, the
# settings, and the plugins.
proc ol::datadir {} {
    if {[info exists ::env(OUTLINER_HOME)]} {return $::env(OUTLINER_HOME)}
    if {[info exists ::env(XDG_CONFIG_HOME)] && $::env(XDG_CONFIG_HOME) ne ""} {
        return [file join $::env(XDG_CONFIG_HOME) outliner]
    }
    if {[info exists ::env(APPDATA)]} {return [file join $::env(APPDATA) Outliner]}
    if {[info exists ::env(HOME)]} {return [file join $::env(HOME) .config outliner]}
    return ""
}

# Gives the path of the index cache of a graph folder.
proc ol::cachepath {root} {
    set d [ol::datadir]
    if {$d eq ""} {return [file join $root logseq .outliner-index]}
    set h 0
    foreach c [split $root ""] {set h [expr {($h * 31 + [scan $c %c]) & 0x7fffffff}]}
    return [file join $d cache "[file tail $root]-[format %08x $h].index"]
}

proc ol::settings_load {} {
    variable settings [dict create]
    set d [datadir]
    if {$d eq ""} return
    set f [file join $d settings]
    if {[file exists $f]} {
        catch {set settings [dict create {*}[ol::graph::readfile $f]]}
    }
}

proc ol::settings_set {key value} {
    variable settings
    dict set settings $key $value
    set d [datadir]
    if {$d eq ""} return
    catch {ol::graph::writefile [file join $d settings] $settings}
}

proc ol::setting {key {default ""}} {
    variable settings
    if {[dict exists $settings $key]} {return [dict get $settings $key]}
    return $default
}

# Gives the graph folder for the path PATH of the user (see
# lib/graphdir.tcl). A graph folder opens as it is. A path inside a graph,
# and a folder with one graph below it, open that graph, with a line on
# the error output. For each other path the error output gets the reason
# and the graphs of this machine, and the screen of ui/pick.tcl asks.
# With BATCH (a run of a test script) the program ends with the exit
# code 2 where it would ask.
proc ol::pick_graph {path batch} {
    set res [ol::graphdir::resolve $path]
    set kind [dict get $res kind]
    if {$kind eq "graph"} {return [dict get $res root]}
    puts stderr [ol::graphdir::explain $res]
    if {$kind in {inside one}} {return [dict get $res root]}
    if {$batch} {exit 2}
    set graph [ol::graphdir::ask $res]
    if {$graph eq ""} {exit 0}
    return $graph
}

proc ol::main {argv} {
    set graph ""
    set theme ""
    set page ""
    set run ""
    for {set i 0} {$i < [llength $argv]} {incr i} {
        set a [lindex $argv $i]
        switch -- $a {
            --theme {set theme [lindex $argv [incr i]]}
            --page {set page [lindex $argv [incr i]]}
            --run {set run [lindex $argv [incr i]]}
            default {set graph $a}
        }
    }
    settings_load
    if {$graph eq ""} {set graph [setting graph]}
    set graph [pick_graph $graph [expr {$run ne ""}]]
    if {$theme eq ""} {set theme [setting theme light]}
    set ol::theme::name $theme
    ztk::style add [ol::theme::css]
    ol::graph::open $graph [cachepath [file normalize $graph]]
    settings_set graph [file normalize $graph]
    ol::app::build
    ol::app::builtin_commands
    if {[llength [info commands ::ol::plugin::load_all]]} {catch {ol::plugin::load_all}}
    if {$page ne ""} {
        ol::app::open [list page [ol::graph::lc $page]]
    } else {
        ol::app::open {journals}
    }
    after idle ol::app::scan
    if {$run ne ""} {
        after idle [list after 1 [list uplevel #0 [list source $run]]]
    }
}

# Starts the app in a browser. The page puts the files of the graph in
# memory first (ol::fs::put) and gives the day, because the web build has
# no clock command.
proc ol::web_start {theme day} {
    variable settings [dict create]
    set ::ol::fs::virtual 1
    ol::date::now_set $day
    set ol::theme::name $theme
    ztk::style add [ol::theme::css]
    ol::graph::open /graph ""
    ol::app::build
    ol::app::builtin_commands
    if {[ol::graph::exists "start here"]} {
        ol::app::open {page {start here}}
    } else {
        ol::app::open {journals}
    }
    after idle ol::app::scan
    puts "\x1eOLREADY [llength [ol::graph::pages]]"
}

if {!$ol::web} {ol::main $argv}
