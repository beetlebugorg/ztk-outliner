# The plugin panel and the activity report in the window.
source [file join [file dirname [info script]] ui-lib.tcl]
set t $::ol::app::main
set root [file join $::ol::dir ..]
ol::plugin::load_all [list $root/examples/plugins $root/tests/plugins]
update
ol::app::open {page {nov 27th, 2026}}
update
ol::panel::open plugins
update
set w $::ol::panel::w
check "plugins listed" [regexp -all {It asks to:} [$w get 1.0 end]] 3
click $w "This page: Nov 27th, 2026"
check "on for the page" [ol::plugin::in_scope nosy {nov 27th, 2026}] 1
check "button text" $::ol::app::plugtext "Plugins  1 on"
ol::plugin::set_page task-counter {nov 27th, 2026} 1
ol::plugin::set_page word-count {nov 27th, 2026} 1
ol::app::palette_open
type "snoop"
key Return
ol::app::palette_open
type "count the tasks"
key Return
check "wasm command from the palette" $::ol::app::status "Task counter: 3 open tasks and 0 done tasks on this page."
ol::app::palette_open
type "count the words"
key Return
update
ol::panel::open plugins
update
if {[info exists ::env(SHOTS)]} {shot $::env(SHOTS)/plugins-$::ol::theme::name.png}
click $w "Show its activity"
update
check "activity panel" $::ol::panel::kind activity
ol::panel::show_activity ""
ol::panel::verify
update
check "blocked rows" [expr {[regexp -all {Blocked:} [$w get 1.0 end]] >= 5}] 1
check "log check" [string match "The log is complete*" $::ol::panel::verified] 1
if {[info exists ::env(SHOTS)]} {shot $::env(SHOTS)/activity-$::ol::theme::name.png}
set ::ol::panel::filter "example.org"
ol::panel::render
check "search" [regexp -all {Blocked:} [$w get 1.0 end]] 1
# The revoke takes effect at once.
ol::panel::all_off
check "all off" [ol::plugin::in_scope nosy {nov 27th, 2026}] 0
ol::app::open {page tcl}
check "panel closes" $::ol::panel::kind ""
finish
