# Outliner: the screen that asks for a graph folder at the start.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# `ol::graphdir::ask` shows the text of `ol::graphdir::explain`, the list
# of the graphs to pick from, and buttons: open the picked graph, choose
# another folder, start a new graph in the given folder, or quit. It
# waits for the choice and gives the graph folder.

namespace eval ol::graphdir {
    variable choice ""
    variable picked 0
}

# Fills the screen for a result of `resolve`.
proc ol::graphdir::AskFill {res} {
    variable askres $res
    .pick.text configure -text [lindex [split [explain $res] \n] 0]
    .pick.list delete 0 end
    foreach d [choices $res] {.pick.list insert end $d}
    set n [.pick.list size]
    if {$n} {
        .pick.list selection set 0
        .pick.hint configure -text "Graphs on this machine. Pick one and press Open:"
    } else {
        .pick.hint configure -text "No graph was found below this folder or in the list of Logseq."
    }
    .pick.b.open configure -state [expr {$n ? "normal" : "disabled"}]
    set path [dict get $res path]
    if {$path ne "" && [file isdirectory $path]} {
        .pick.b.new configure -state normal -text "Start a new graph in [file tail [file normalize $path]]"
    } else {
        .pick.b.new configure -state disabled -text "Start a new graph"
    }
}

# Opens the graph of the selected line.
proc ol::graphdir::AskOpen {} {
    variable choice
    variable picked
    set sel [.pick.list curselection]
    if {![llength $sel]} return
    set choice [.pick.list get [lindex $sel 0]]
    set picked 1
}

# Asks for another folder. A folder with one clear graph opens, and
# another folder fills the screen again.
proc ol::graphdir::AskOther {} {
    variable choice
    variable picked
    set dir [tk_chooseDirectory -title "Open a graph folder"]
    if {$dir eq ""} return
    set res [resolve $dir]
    if {[dict get $res kind] in {graph inside one}} {
        set choice [dict get $res root]
        set picked 1
        return
    }
    AskFill $res
}

# Makes the given folder a graph: the folders pages and journals.
proc ol::graphdir::AskNew {} {
    variable choice
    variable picked
    variable askres
    set dir [file normalize [dict get $askres path]]
    file mkdir [file join $dir pages] [file join $dir journals]
    set choice $dir
    set picked 1
}

proc ol::graphdir::AskQuit {} {
    variable choice ""
    variable picked 1
}

# Shows the screen and gives the graph folder that the user picked, or
# an empty string when the user quits.
proc ol::graphdir::ask {res} {
    variable choice ""
    variable picked 0
    wm title . "Outliner: open a graph"
    frame .pick -padx 20 -pady 20
    label .pick.text -justify left -anchor w -wraplength 600
    label .pick.what -justify left -anchor w -wraplength 600 \
        -text "A graph folder has the folders pages and journals in it. Outliner opens the folder of a Logseq graph."
    label .pick.hint -justify left -anchor w
    listbox .pick.list -height 8 -width 72
    frame .pick.b
    button .pick.b.open -text "Open" -command ol::graphdir::AskOpen
    button .pick.b.other -text "Choose another folder" -command ol::graphdir::AskOther
    button .pick.b.new -command ol::graphdir::AskNew
    button .pick.b.quit -text "Quit" -command ol::graphdir::AskQuit
    pack .pick.b.open .pick.b.other .pick.b.new .pick.b.quit -side left -padx 4
    pack .pick.text .pick.what -fill x -pady 4
    pack .pick.hint -fill x -pady {12 4}
    pack .pick.list -fill both -expand 1
    pack .pick.b -anchor w -pady {12 0}
    pack .pick -fill both -expand 1
    bind .pick.list <Double-1> ol::graphdir::AskOpen
    bind .pick.list <Return> ol::graphdir::AskOpen
    wm protocol . WM_DELETE_WINDOW ol::graphdir::AskQuit
    AskFill $res
    vwait ::ol::graphdir::picked
    destroy .pick
    wm protocol . WM_DELETE_WINDOW {}
    return $choice
}
