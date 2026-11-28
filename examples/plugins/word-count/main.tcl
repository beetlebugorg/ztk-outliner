# Word count: an example of a Tcl plugin.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The script runs in a safe interpreter. The command "outliner" is its only
# way to the graph. Each call is in the activity report.

proc count_page {} {
    set page [outliner page current]
    if {$page eq ""} {
        outliner notify "Open a page first."
        return
    }
    set words 0
    set blocks 0
    foreach id [outliner page blocks $page] {
        set b [outliner block get $id]
        incr blocks
        incr words [llength [regexp -all -inline {\S+} [dict get $b content]]]
    }
    outliner notify "$page has $words words in $blocks blocks."
}

outliner command "Count the words of this page" {count_page}
outliner slash "Word count of this block" {
    set b [outliner block get $block]
    outliner notify "[llength [regexp -all -inline {\S+} [dict get $b content]]] words in this block."
}
