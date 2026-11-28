# Outliner: finds the graph folder for a path that the user gave.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# A graph folder is a folder with `pages/` or `journals/` in it, as Logseq
# makes it. A user often gives another folder: one inside the graph, the
# folder above it, or a folder with no graph at all. `resolve` gives the
# graph for such a path, or the graphs to pick from: the ones below the
# path and the graphs that Logseq knows on this machine.

namespace eval ol::graphdir {
    # The most folders that `below` reads, and the most levels.
    variable max_dirs 3000
    variable max_depth 3
}

# True when DIR is a graph folder.
proc ol::graphdir::is_graph {dir} {
    foreach sub {pages journals} {
        if {[file isdirectory [file join $dir $sub]]} {return 1}
    }
    return 0
}

# Gives the graph folder that holds PATH (PATH itself, or a folder above
# it), or an empty string. PATH can be a file.
proc ol::graphdir::enclosing {path} {
    set dir [file normalize $path]
    if {![file isdirectory $dir]} {set dir [file dirname $dir]}
    while 1 {
        if {[is_graph $dir]} {return $dir}
        set up [file dirname $dir]
        if {$up eq $dir} {return ""}
        set dir $up
    }
}

# Gives the graph folders below DIR, by name. The walk leaves out hidden
# folders and the folders of a graph, and stops at `max_depth` levels and
# `max_dirs` folders.
proc ol::graphdir::below {dir} {
    variable max_dirs
    variable max_depth
    set out {}
    set seen 0
    set queue [list [list [file normalize $dir] 0]]
    while {[llength $queue] && $seen < $max_dirs} {
        set queue [lassign $queue item]
        lassign $item d depth
        incr seen
        if {$depth > 0 && [is_graph $d]} {
            lappend out $d
            continue
        }
        if {$depth >= $max_depth} continue
        if {[catch {set subs [glob -nocomplain -types d -directory $d *]}]} continue
        foreach s [lsort $subs] {
            set tail [file tail $s]
            if {[string index $tail 0] eq "." || $tail in {node_modules Library}} continue
            lappend queue [list $s [expr {$depth + 1}]]
        }
    }
    return [lsort $out]
}

# Gives the folder of a graph file name of Logseq, such as
# `logseq_local_++home++me++notes.transit`: `++` is a path separator and
# `+3A+` is a colon. An empty string for another name.
proc ol::graphdir::logseq_name {name} {
    if {![string match logseq_local_*.transit $name]} {return ""}
    set s [string range $name [string length logseq_local_] end-[string length .transit]]
    return [string map {+3A+ : ++ /} $s]
}

# Gives the graph folders that Logseq knows on this machine: the names
# of the files in `~/.logseq/graphs` that are graph folders now.
proc ol::graphdir::logseq_known {{home ""}} {
    if {$home eq ""} {
        if {![info exists ::env(HOME)]} {return {}}
        set home $::env(HOME)
    }
    set out {}
    foreach f [glob -nocomplain -directory [file join $home .logseq graphs] -tails *.transit] {
        set dir [logseq_name $f]
        if {$dir ne "" && [is_graph $dir]} {lappend out [file normalize $dir]}
    }
    return [lsort -unique $out]
}

# Finds the graph for PATH. Gives a dict:
#   kind   graph   PATH is a graph folder
#          inside  PATH is in a graph: `root` is that graph
#          one     PATH has one graph below it: `root` is that graph
#          many    PATH has more than one graph below it
#          none    PATH is a folder with no graph in it, above it, or below it
#          missing PATH is no folder and no file
#   root   the graph folder, for graph, inside, and one
#   found  the graphs below PATH
#   known  the graphs of Logseq on this machine (KNOWN, or `logseq_known`)
proc ol::graphdir::resolve {path {known -}} {
    if {$known eq "-"} {set known [logseq_known]}
    if {$path ne ""} {set path [file normalize $path]}
    set res [dict create kind none root "" found {} known $known path $path]
    if {$path eq "" || ![file exists $path]} {
        dict set res kind missing
        return $res
    }
    if {[file isdirectory $path] && [is_graph $path]} {
        dict set res kind graph
        dict set res root [file normalize $path]
        return $res
    }
    set up [enclosing $path]
    if {$up ne ""} {
        dict set res kind inside
        dict set res root $up
        return $res
    }
    set found [below $path]
    dict set res found $found
    if {[llength $found] == 1} {
        dict set res kind one
        dict set res root [lindex $found 0]
    } elseif {[llength $found] > 1} {
        dict set res kind many
    }
    return $res
}

# Gives the graphs to pick from for a result of `resolve`: the ones
# below the path, then the ones of Logseq, each one time.
proc ol::graphdir::choices {res} {
    set out {}
    foreach d [concat [dict get $res found] [dict get $res known]] {
        if {$d ni $out} {lappend out $d}
    }
    return $out
}

# Gives the text for the user about a result of `resolve`.
proc ol::graphdir::explain {res} {
    set path [dict get $res path]
    set what "A graph folder has the folders pages and journals in it."
    switch [dict get $res kind] {
        graph {return "Graph: [dict get $res root]"}
        inside {return "$path is inside a graph. Opening the graph: [dict get $res root]"}
        one {return "$path is not a graph folder, and it has one graph below it. Opening the graph: [dict get $res root]"}
        many {set lead "$path is not a graph folder. It has [llength [dict get $res found]] graphs below it."}
        none {set lead "$path is not a graph folder, and it has no graph below it. $what"}
        missing {
            if {$path eq ""} {
                set lead "No graph folder is given. $what"
            } else {
                set lead "$path does not exist. $what"
            }
        }
    }
    set lines [list $lead]
    set found [dict get $res found]
    if {[llength $found]} {
        lappend lines "Graphs below it:"
        foreach d $found {lappend lines "  $d"}
    }
    set known {}
    foreach d [dict get $res known] {if {$d ni $found} {lappend known $d}}
    if {[llength $known]} {
        lappend lines "Graphs of Logseq on this machine:"
        foreach d $known {lappend lines "  $d"}
    }
    if {![llength $found] && ![llength $known]} {
        lappend lines "No graph of Logseq was found on this machine (~/.logseq/graphs)."
    }
    return [join $lines \n]
}
