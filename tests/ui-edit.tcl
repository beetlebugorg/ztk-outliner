# The editor: typing, new blocks, indent, merge, undo, and the popups.
source [file join [file dirname [info script]] ui-lib.tcl]
set t $::ol::app::main
update
ol::app::open {page tcl}
update
click $t "Tcl is a language"
check "click starts the editor" [editor] {Tcl is a language. See [[Outliner]].}
key End
type " More"
check "typed text" [editor] {Tcl is a language. See [[Outliner]]. More}
key Return
check "enter makes a block" [editor] ""
type "New block"
key Tab
check "tab indents" [levels tcl] {1 2 1 1 1}
key Return
type "Sibling"
check "levels" [levels tcl] {1 2 2 1 1 1}
key Shift Tab
check "outdent" [levels tcl] {1 2 1 1 1 1}
key Home
key BackSpace
check "backspace merges" [editor] "New blockSibling"
check "levels after merge" [levels tcl] {1 2 1 1 1}
key Escape
check "escape leaves the editor" [editor] "<none>"
check "saved" [page_text tcl] "- Tcl is a language. See \[\[Outliner\]\]. More\n\t- New blockSibling\n-\n- \n-  two spaces\n"
# Undo to the first state.
for {set i 0} {$i < 12} {incr i} {key Control z}
check "undo all" [page_text tcl] [ol::graph::readfile [file join $::ol::dir .. tests graph pages Tcl.md]]
# Split a block in the middle.
click $t "Tcl is a language"
key Home
for {set i 0} {$i < 3} {incr i} {key Right}
key Return
check "split right part" [editor] { is a language. See [[Outliner]].}
key Up
check "up moves to the block above" [editor] "Tcl"
key Down
key Home
key BackSpace
check "merge again" [editor] {Tcl is a language. See [[Outliner]].}
# The slash menu.
key End
type " /tod"
check "slash popup" [ol::popup::open $t] 1
key Return
check "slash TODO" [editor] {TODO Tcl is a language. See [[Outliner]]. }
key Control Return
check "cycle marker" [editor] {DOING Tcl is a language. See [[Outliner]]. }
# Page completion.
type {[[}
check "brackets pair" [editor] {DOING Tcl is a language. See [[Outliner]]. [[]]}
type "read"
check "page popup" [ol::popup::open $t] 1
key Return
check "page chosen" [editor] {DOING Tcl is a language. See [[Outliner]]. [[Reading list]]}
# Block selection and delete.
key Escape
key Down
key Shift Down
check "two rows selected" [llength $::ol::view::V($t,sel)] 2
key Delete
check "blocks deleted" [llength [ol::graph::blocks tcl]] 2
key Control z
check "undo delete" [llength [ol::graph::blocks tcl]] 4
# A click on a link opens the page.
key Escape
click $t "Outliner" 1 4
check "link opens the page" [ol::view::spec $t] {page outliner}
key Alt Left
shot [file join $::ol::dir .. .tmp ui-edit.png]
finish
