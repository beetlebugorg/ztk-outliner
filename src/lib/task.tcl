# Outliner: agent tasks. A task is a text in plain language and a scope.
# The app finds the blocks of the scope, shows them, and gives only them to
# a runner. The runner of this version is absent: see available.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The plan of the runner: a new virtual machine for each task, with only
# the text of package, the model endpoint that the user chose, and the
# tools of the task. The result comes back as text for the user to accept.

namespace eval ol::task {}

# Finds the blocks of a scope. A scope is one of:
#   {tag NAME}     blocks that reference the page or the tag, and their children
#   {query TEXT}   the blocks of a simple query
#   {pages NAMES}  each block of the pages
# The result is a dict: blocks (ids in page order), pages (keys), withheld
# (the count of private blocks that the scope left out), error.
proc ol::task::resolve {scope} {
    lassign $scope kind arg
    set ids {}
    set err ""
    switch -- $kind {
        tag {
            set key [ol::graph::resolve [string trimleft $arg #]]
            foreach row [ol::graph::backlinks $key] {
                foreach root [ol::outline::roots [lindex $row 1]] {
                    foreach b [ol::graph::subtree $root] {lappend ids $b}
                }
            }
            # A page with the tag in its tags property gives all its blocks.
            foreach p [ol::graph::pages] {
                if {![ol::graph::exists $p]} continue
                if {[lsearch -exact [ol::graph::outrefs $p] $key] < 0} continue
                set props [ol::query::PageProps $p]
                if {[dict exists $props tags] && [ol::query::PropMatch [dict get $props tags] $key]} {
                    foreach b [ol::graph::blocks $p] {lappend ids $b}
                }
            }
        }
        query {
            set res [ol::query::run $arg ""]
            set err [dict get $res error]
            foreach it [dict get $res items] {
                if {[lindex $it 0] eq "block"} {
                    lappend ids [lindex $it 1]
                } elseif {[lindex $it 0] eq "page"} {
                    foreach b [ol::graph::blocks [lindex $it 1]] {lappend ids $b}
                }
            }
        }
        pages {
            foreach name $arg {
                set key [ol::graph::resolve $name]
                if {![ol::graph::exists $key]} {set err "The page \"$name\" does not exist."; continue}
                foreach b [ol::graph::blocks $key] {lappend ids $b}
            }
        }
        default {set err "The scope \"$kind\" is not known."}
    }
    # Private pages and blocks never go to a task.
    set seen [dict create]
    set out {}
    set pages [dict create]
    set withheld 0
    foreach b $ids {
        if {[dict exists $seen $b]} continue
        dict set seen $b 1
        if {[ol::graph::kind $b] eq "head" || [ol::graph::content $b] eq ""} continue
        set p [ol::graph::page_of $b]
        if {[ol::plugin::page_private $p] || [ol::plugin::block_private $b]} {incr withheld; continue}
        lappend out $b
        dict lappend pages $p $b
    }
    return [dict create blocks $out pages $pages withheld $withheld error $err]
}

# Gives the text that a task gets: the blocks of the scope as Markdown, one
# section for each page. This is all that leaves the app for the task.
proc ol::task::package {resolved} {
    set out {}
    dict for {p ids} [dict get $resolved pages] {
        lappend out "# [ol::graph::pagename $p]" ""
        set base ""
        foreach b $ids {
            set lv [ol::graph::level $b]
            if {$base eq "" || $lv < $base} {set base $lv}
        }
        foreach b $ids {
            set c [ol::plugin::Public [lindex [ol::block::split_hidden [ol::graph::content $b] [ol::graph::format_of $b]] 0]]
            lappend out [ol::fmt::blocksrc md block [expr {[ol::graph::level $b] - $base + 1}] $c "  "]
        }
        lappend out ""
    }
    return [join $out \n]
}

# Gives the preview of a task: one line for each page, and the totals.
proc ol::task::preview {resolved} {
    set rows {}
    dict for {p ids} [dict get $resolved pages] {
        lappend rows [list [ol::graph::pagename $p] [llength $ids]]
    }
    set text [package $resolved]
    return [dict create rows $rows blocks [llength [dict get $resolved blocks]] \
        pages [dict size [dict get $resolved pages]] characters [string length $text] \
        withheld [dict get $resolved withheld]]
}

# Tells if this program can run a task. Gives {0 reason} or {1 ""}.
proc ol::task::available {} {
    if {[info exists ::ol::web] && $::ol::web} {
        return [list 0 "A browser has no virtual machine and no local model for a task."]
    }
    set missing {}
    foreach p {ztcl::llm ztcl::vm} {
        if {[catch {package require $p}]} {lappend missing $p}
    }
    if {[llength $missing]} {
        return [list 0 "This build has no [join $missing { and no }]. A task needs an isolated virtual machine and a model."]
    }
    return [list 0 "The task runner is not in this version."]
}

# Records what a task would send. The run itself is not in this version.
proc ol::task::run {text scope} {
    set r [resolve $scope]
    set pv [preview $r]
    set names {}
    foreach row [dict get $pv rows] {lappend names [lindex $row 0]}
    lassign [available] ok reason
    ol::plugin::Record agent-task "task: scope" [join $names ", "] "blocked: $reason" \
        "Task: [string range $text 0 200]. Scope: $scope. [dict get $pv blocks] blocks, [dict get $pv characters] characters. Nothing left the app."
    return -code error $reason
}
