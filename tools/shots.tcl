# Makes the screenshots of docs/screens. It runs inside the app:
#   SHOTS=docs/screens tools/uitest.sh tools/shots.tcl ZTK
# SPDX-License-Identifier: AGPL-3.0-or-later
source [file join $::ol::dir .. tests ui-lib.tcl]
set t $::ol::app::main
set dir $::env(SHOTS)
set root [file join $::ol::dir ..]
ol::date::now_set 20261127
ol::plugin::load_all [list $root/examples/plugins $root/tests/plugins]
update
foreach theme {light dark} {
    ol::theme::apply $theme
    ol::app::open {journals}
    update
    shot $dir/journals-$theme.png
    ol::app::open {page outliner}
    update
    shot $dir/page-$theme.png
    # The editor with the slash menu.
    ol::app::open {page tcl}
    update
    click $t "Tcl is a language"
    key End
    key Return
    type "A new block with a "
    type {[[Read}
    update
    shot $dir/completion-$theme.png
    key Return
    type " and a command /"
    update
    shot $dir/slash-$theme.png
    key Escape
    key Escape
    for {set i 0} {$i < 6} {incr i} {key Control z}
    # The search.
    ol::app::search_open
    type "outliner"
    ol::app::OvFill
    update
    shot $dir/search-$theme.png
    ol::app::overlay_close
    # The right sidebar.
    ol::app::open {page {nov 27th, 2026}}
    ol::app::sidebar_add {page outliner}
    update
    shot $dir/sidebar-$theme.png
    ol::app::sidebar_close 0
    ol::app::toggle_right
    # The graph view.
    ol::graphview::open
    update
    ol::graphview::settle
    update
    shot $dir/graph-$theme.png
    # The plugins.
    ol::app::open {page {nov 27th, 2026}}
    foreach id {nosy task-counter word-count} {ol::plugin::set_page $id {nov 27th, 2026} 1}
    ol::plugin::run_label nosy Snoop
    ol::plugin::run_label task-counter "Count the tasks of this page"
    ol::plugin::run_label word-count "Count the words of this page"
    ol::panel::open plugins
    update
    shot $dir/plugins-$theme.png
    ol::panel::show_activity nosy
    ol::panel::verify
    update
    shot $dir/activity-$theme.png
    ol::panel::show_seen "" ""
    update
    shot $dir/seen-$theme.png
    foreach id {nosy task-counter word-count} {ol::plugin::set_scope $id off}
    ol::app::open {journals}
}
exit
