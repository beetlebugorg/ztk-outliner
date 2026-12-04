# Outliner: the window: the left sidebar, the toolbar, the main view, the
# right sidebar, the search, and the navigation history.
# SPDX-License-Identifier: AGPL-3.0-or-later

namespace eval ol::app {
    variable history {}
    variable hpos -1
    variable recent {}
    variable stack {}        ;# the items of the right sidebar
    variable rightshown 0
    variable leftshown 1
    variable savetimer ""
    variable mode page       ;# page or graph
    variable status ""
    variable main .main.body.t
    variable right .right.t
    variable commands {}     ;# the commands of the palette: {label script}
    variable searchmode search
}

proc ol::app::build {} {
    variable main
    variable right
    wm title . "Outliner"
    wm geometry . 1180x760
    ol::edit::bindings
    ol::popup::builtin

    frame .side -width 210
    ztk::class .side add side
    pack propagate .side 0
    frame .sep1 -width 1
    ztk::class .sep1 add line
    frame .main
    frame .sep2 -width 1
    ztk::class .sep2 add line
    frame .right -width 380
    pack propagate .right 0
    pack .side -side left -fill y
    pack .sep1 -side left -fill y
    pack .main -side left -fill both -expand 1

    # The toolbar.
    frame .main.bar
    ztk::class .main.bar add bar
    foreach {name text cmd tip} {
        menu "≡" {ol::app::toggle_left} "Show or hide the left sidebar"
        back "‹" {ol::app::back} "Back"
        fwd "›" {ol::app::forward} "Forward"
        home "⌂" {ol::app::open {journals}} "Journals"
    } {
        Tool .main.bar.$name $text $cmd $tip
        pack .main.bar.$name -side left -padx 1
    }
    .main.bar.menu configure -text "☰"
    .main.bar.menu configure -text "="
    .main.bar.home configure -text "◆"
    entry .main.bar.search -width 34
    catch {.main.bar.search configure -placeholder "Search pages and blocks  (Ctrl+K)"}
    pack .main.bar.search -side left -padx 12 -pady 6
    bind .main.bar.search <FocusIn> {ol::app::search_open}
    foreach {name text cmd tip} {
        side "▢" {ol::app::toggle_right} "Show or hide the right sidebar"
        theme "☼" {ol::app::toggle_theme} "Light or dark theme"
        more "…" {ol::app::palette_open} "All commands  (Ctrl+Shift+P)"
    } {
        Tool .main.bar.$name $text $cmd $tip
        pack .main.bar.$name -side right -padx 1
    }
    label .main.bar.plug -textvariable ::ol::app::plugtext
    ztk::class .main.bar.plug add tool
    ztk::class .main.bar.plug add plug
    bind .main.bar.plug <Button-1> {ol::panel::open plugins}
    catch {ztk::tooltip .main.bar.plug "The plugins of this page, and what they did"}
    pack .main.bar.plug -side right -padx 6
    set ::ol::app::plugtext "Plugins"
    pack .main.bar -side top -fill x -padx 6
    frame .main.line -height 1
    ztk::class .main.line add line
    pack .main.line -side top -fill x

    label .main.status -anchor w -textvariable ::ol::app::status
    ztk::class .main.status add status
    pack .main.status -side bottom -fill x

    frame .main.body
    pack .main.body -side top -fill both -expand 1
    scrollbar .main.body.sb -command [list $main yview]
    ol::view::create $main -yscrollcommand {.main.body.sb set} -padx 40
    set ::ol::view::V($main,onnav) ol::app::nav
    pack .main.body.sb -side right -fill y
    pack $main -side left -fill both -expand 1

    # The right sidebar.
    label .right.head -text "Sidebar" -anchor w
    ztk::class .right.head add sidehead
    scrollbar .right.sb -command [list $right yview]
    ol::view::create $right -yscrollcommand {.right.sb set} -padx 10
    set ::ol::view::V($right,onnav) ol::app::nav
    pack .right.sb -side right -fill y
    pack $right -side left -fill both -expand 1

    ol::graph::listen ol::app::changed
    bind . <Control-k> {ol::app::search_open; break}
    bind . <Control-P> {ol::app::palette_open; break}
    bind . <Control-T> {ol::app::toggle_theme; break}
    bind . <Alt-j> {ol::app::open {journals}; break}
    bind . <Control-bracketleft> {ol::app::back; break}
    bind . <Control-bracketright> {ol::app::forward; break}
    wm protocol . WM_DELETE_WINDOW ol::app::quit
    side_fill
    if {[touch]} touch_setup
}

# ---- A touch screen ------------------------------------------------------

# Gives 1 on a phone or a tablet. A ztk with no `tk touchscreen` gives 0.
proc ol::app::touch {} {
    expr {![catch {tk touchscreen} t] && $t}
}

# On a phone or a tablet: the window stays inside the insets of the
# screen, and a narrow window starts with no left sidebar.
proc ol::app::touch_setup {} {
    variable leftshown
    bind . <<Insets>> ol::app::Insets
    update idletasks
    variable main
    catch {.main.bar.search configure -placeholder "Search"}
    # The soft keyboard has no Tab key and no Escape key, so a row of
    # buttons over it indents, outdents, and ends the edit.
    frame .main.keys
    ztk::class .main.keys add bar
    foreach {name text cmd} {
        out "Outdent" {ol::edit::key_tab $::ol::app::main -1}
        in "Indent" {ol::edit::key_tab $::ol::app::main 1}
        done "Done" {ol::edit::key_escape $::ol::app::main; focus .}
    } {
        ttk::button .main.keys.$name -text $text -takefocus 0 -command $cmd
        pack .main.keys.$name -side [expr {$name eq "done" ? "right" : "left"}] -padx 4 -pady 4
    }
    if {[winfo width .] < 700} {
        # A phone: a narrow margin, a short search field, and no left
        # sidebar at the start.
        if {$leftshown} {toggle_left}
        $main configure -padx 8
        .main.bar.search configure -width 6
        pack configure .main.bar.search -fill x -expand 1 -padx 8
    }
    Insets
}

# Puts the top and bottom insets on each part of the window, the left
# inset on the leftmost part, and the right inset on the rightmost part.
proc ol::app::Insets {} {
    if {![touch]} return
    set i [tk insets .]
    set top [dict get $i top]
    set bottom [expr {max([dict get $i bottom], [dict get $i keyboard])}]
    if {[dict get $i keyboard] > 0} {
        pack .main.keys -side bottom -fill x -before .main.status
    } else {
        pack forget .main.keys
    }
    set left ""
    set right .main
    foreach w [pack slaves .] {
        pack configure $w -pady [list $top $bottom] -padx 0
        set side [dict get [pack info $w] -side]
        if {$side eq "left" && $left eq ""} {set left $w}
        if {$side eq "right" && $right eq ".main"} {set right $w}
    }
    pack configure $left -padx [list [dict get $i left] 0]
    if {$right eq $left} {
        pack configure $left -padx [list [dict get $i left] [dict get $i right]]
    } else {
        pack configure $right -padx [list 0 [dict get $i right]]
    }
}

proc ol::app::Tool {w text cmd tip} {
    label $w -text $text
    ztk::class $w add tool
    bind $w <Button-1> $cmd
    catch {ztk::tooltip $w $tip}
}

# ---- The left sidebar ----------------------------------------------------

proc ol::app::side_fill {} {
    variable recent
    foreach w [winfo children .side] {destroy $w}
    set n 0
    label .side.graph -text [file tail $::ol::graph::root] -anchor w
    ztk::class .side.graph add sidehead
    pack .side.graph -fill x -pady {6 0}
    foreach {text cmd} {
        "Journals" {ol::app::open {journals}}
        "All pages" {ol::app::open {allpages}}
        "Graph view" {ol::app::graph_open}
    } {
        SideItem .side.i[incr n] $text $cmd
    }
    set favs [ol::graph::config favorites]
    if {[llength $favs]} {
        label .side.fh -text "FAVORITES" -anchor w
        ztk::class .side.fh add sidehead
        pack .side.fh -fill x
        foreach f $favs {
            SideItem .side.i[incr n] $f [list ol::app::open [list page [ol::graph::lc $f]]]
        }
    }
    if {[llength $recent]} {
        label .side.rh -text "RECENT" -anchor w
        ztk::class .side.rh add sidehead
        pack .side.rh -fill x
        foreach key [lrange $recent 0 11] {
            SideItem .side.i[incr n] [ol::graph::pagename $key] [list ol::app::open [list page $key]]
        }
    }
}

proc ol::app::SideItem {w text cmd} {
    label $w -text $text -anchor w
    ztk::class $w add side
    bind $w <Button-1> $cmd
    pack $w -fill x -padx 6 -pady 1
}

proc ol::app::toggle_left {} {
    variable leftshown
    if {$leftshown} {
        pack forget .side .sep1
    } else {
        pack .side -side left -fill y -before .main
        pack .sep1 -side left -fill y -before .main
    }
    set leftshown [expr {!$leftshown}]
    Insets
}

# ---- Navigation ----------------------------------------------------------

# Shows a spec in the main view and adds it to the history.
proc ol::app::open {spec} {
    variable history
    variable hpos
    variable main
    if {[lindex $history $hpos] ne $spec} {
        set history [lrange $history 0 $hpos]
        lappend history $spec
        set hpos [expr {[llength $history] - 1}]
    }
    Show $spec
}

proc ol::app::Show {spec} {
    variable main
    variable recent
    variable mode
    if {$mode eq "graph"} {catch {ol::graphview::close}}
    if {$mode eq "panel"} {catch {ol::panel::close}}
    set mode page
    ol::view::show $main $spec
    if {[lindex $spec 0] eq "page"} {
        set key [lindex $spec 1]
        set i [lsearch -exact $recent $key]
        if {$i >= 0} {set recent [lreplace $recent $i $i]}
        set recent [linsert $recent 0 $key]
        side_fill
        wm title . "[ol::graph::pagename $key] - Outliner"
        catch {ol::plugin::emit open $key}
    } else {
        wm title . "Outliner"
    }
    plugin_label
    # On a touch screen the focus on the view opens the soft keyboard, so
    # the view gets the focus from a tap.
    if {![touch]} {focus $main}
}

# Sets the text of the plugin button: the count of plugins on for the page.
proc ol::app::plugin_label {} {
    variable plugtext
    set key [current_page]
    set n 0
    foreach id [ol::plugin::ids] {
        if {[ol::plugin::mode $id] eq "graph" || ($key ne "" && [ol::plugin::in_scope $id $key])} {incr n}
    }
    set plugtext [expr {$n ? "Plugins  $n on" : "Plugins"}]
}

# A link in a view calls this. shift opens the target in the right sidebar.
proc ol::app::nav {spec shift} {
    if {$shift} {sidebar_add $spec} else {open $spec}
}

proc ol::app::back {} {
    variable history
    variable hpos
    if {$hpos > 0} {
        incr hpos -1
        Show [lindex $history $hpos]
    }
}

proc ol::app::forward {} {
    variable history
    variable hpos
    if {$hpos < [llength $history] - 1} {
        incr hpos
        Show [lindex $history $hpos]
    }
}

# Shows the parent of the zoomed block, or its page.
proc ol::app::zoom_out {t} {
    set spec [ol::view::spec $t]
    if {[lindex $spec 0] ne "block"} return
    set id [lindex $spec 1]
    ol::edit::stop $t
    if {![ol::graph::alive $id]} return
    set p [ol::graph::parent $id]
    if {$p ne ""} {nav [list block $p] 0} else {nav [list page [ol::graph::page_of $id]] 0}
}

proc ol::app::current_page {} {
    variable main
    set spec [ol::view::spec $main]
    switch -- [lindex $spec 0] {
        page {return [lindex $spec 1]}
        block {
            if {[ol::graph::alive [lindex $spec 1]]} {return [ol::graph::page_of [lindex $spec 1]]}
        }
    }
    return ""
}

# ---- The right sidebar ---------------------------------------------------

proc ol::app::toggle_right {} {
    variable rightshown
    if {$rightshown} {
        pack forget .sep2 .right
    } else {
        pack .right -side right -fill y -before .main
        pack .sep2 -side right -fill y -before .main
    }
    set rightshown [expr {!$rightshown}]
    Insets
}

proc ol::app::sidebar_add {spec} {
    variable stack
    variable right
    variable rightshown
    if {$spec ni $stack} {set stack [linsert $stack 0 $spec]}
    if {!$rightshown} toggle_right
    ol::view::show $right [list stack $stack]
}

proc ol::app::sidebar_close {i} {
    variable stack
    variable right
    set stack [lreplace $stack $i $i]
    ol::view::show $right [list stack $stack]
}

# ---- Changes and saving --------------------------------------------------

proc ol::app::changed {files} {
    variable savetimer
    variable inplugin
    foreach t [ol::view::all] {ol::view::refresh $t}
    # A plugin hears of the change of a page. A change by a plugin event
    # gives no second event.
    if {![info exists inplugin] || !$inplugin} {
        set inplugin 1
        foreach f $files {
            if {[info exists ::ol::graph::FP($f)]} {catch {ol::plugin::emit change $::ol::graph::FP($f)}}
        }
        set inplugin 0
    }
    after cancel $savetimer
    set savetimer [after 700 ol::app::save]
}

proc ol::app::save {} {
    variable status
    if {[catch {ol::graph::flush} n]} {
        set status "Save failed: $n"
        return
    }
    if {$n} {set status "Saved"}
    catch {ol::plugin::flushlog}
}

proc ol::app::quit {} {
    foreach t [ol::view::all] {catch {ol::edit::stop $t}}
    catch {ol::graph::flush}
    catch {ol::graph::writecache}
    catch {ol::plugin::flushlog}
    exit 0
}

# Scans the files of the graph in steps, so that the window stays live.
proc ol::app::scan {} {
    variable status
    variable scanned
    if {![info exists scanned]} {set scanned 0}
    set before [ol::graph::scanleft]
    set left [ol::graph::scanstep 150]
    if {$before > 0} {
        set scanned 1
        set status "Indexing: [ol::graph::scanleft] files left"
        if {[ol::graph::scanleft] == 0} {ol::graph::writecache}
    }
    if {$left > 0} {
        after 1 ol::app::scan
        return
    }
    ScanDone
}

proc ol::app::ScanDone {} {
    variable status
    variable scanned
    set status "[llength [ol::graph::pages]] pages"
    # The references and the queries can differ now.
    foreach t [ol::view::all] {ol::view::refresh $t}
    set scanned 0
}

proc ol::app::toggle_theme {} {
    ol::theme::toggle
    catch {ol::graphview::redraw}
}

proc ol::app::open_url {url} {
    variable status
    if {[llength [info commands ::ztcl::open]]} {
        if {![catch {::ztcl::open $url}]} return
    }
    clipboard clear
    clipboard append $url
    set status "Copied the link: $url"
}

proc ol::app::graph_open {} {
    if {[llength [info commands ::ol::graphview::open]]} {ol::graphview::open}
}

# ---- Search --------------------------------------------------------------

proc ol::app::Overlay {} {
    if {[winfo exists .ov]} return
    frame .ov
    ztk::class .ov add pop
    label .ov.h -anchor w
    ztk::class .ov.h add pophead
    entry .ov.e -width 60
    listbox .ov.l -height 14 -width 70 -exportselection 0 -activestyle none \
        -highlightthickness 0 -borderwidth 0 -takefocus 0
    pack .ov.h -fill x
    pack .ov.e -fill x -padx 8 -pady 4
    pack .ov.l -fill both -expand 1 -padx 8 -pady {0 8}
    bind .ov.e <KeyRelease> {ol::app::OvKey %K}
    bind .ov.e <Down> {ol::app::OvMove 1; break}
    bind .ov.e <Up> {ol::app::OvMove -1; break}
    bind .ov.e <Return> {ol::app::OvChoose 0; break}
    bind .ov.e <Shift-Return> {ol::app::OvChoose 1; break}
    bind .ov.e <Escape> {ol::app::overlay_close; break}
    bind .ov.l <ButtonRelease-1> {ol::app::OvClick %y}
}

proc ol::app::search_open {} {
    variable searchmode
    set searchmode search
    Overlay
    .ov.h configure -text "Search"
    OvShow
}

proc ol::app::palette_open {} {
    variable searchmode
    set searchmode palette
    Overlay
    .ov.h configure -text "Commands"
    OvShow
}

proc ol::app::OvShow {} {
    .ov.e delete 0 end
    place .ov -relx 0.5 -y 70 -anchor n
    raise .ov
    focus .ov.e
    OvFill
}

proc ol::app::overlay_close {} {
    variable main
    if {[winfo exists .ov]} {place forget .ov}
    focus $main
}

proc ol::app::OvKey {key} {
    if {$key in {Down Up Return Escape Shift_L Shift_R Control_L Control_R}} return
    OvFill
}

proc ol::app::OvFill {} {
    variable searchmode
    variable ovitems
    variable commands
    set q [.ov.e get]
    set ovitems {}
    .ov.l delete 0 end
    if {$searchmode eq "palette"} {
        set ql [string tolower $q]
        foreach {label script} $commands {
            if {$ql eq "" || [string first $ql [string tolower $label]] >= 0} {
                lappend ovitems [list cmd $script]
                .ov.l insert end $label
            }
        }
    } else {
        set exact 0
        foreach r [ol::graph::search $q 40] {
            lassign $r kind v
            if {$kind eq "page"} {
                if {$v eq [ol::graph::lc $q]} {set exact 1}
                lappend ovitems [list page $v]
                .ov.l insert end "[ol::graph::pagename $v]"
            } else {
                set title [ol::block::plain [lindex [split [ol::graph::content $v] \n] 0] [ol::graph::format_of $v]]
                if {[string length $title] > 80} {set title "[string range $title 0 77]..."}
                lappend ovitems [list block $v]
                .ov.l insert end "• $title   — [ol::graph::pagename [ol::graph::page_of $v]]"
            }
        }
        if {[string trim $q] ne "" && !$exact} {
            lappend ovitems [list page [ol::graph::lc $q] [string trim $q]]
            .ov.l insert end "New page: [string trim $q]"
        }
    }
    if {[llength $ovitems]} {.ov.l selection set 0}
}

proc ol::app::OvMove {dir} {
    set n [.ov.l size]
    if {!$n} return
    set i [lindex [.ov.l curselection] 0]
    if {$i eq ""} {set i -1}
    set i [expr {($i + $dir + $n) % $n}]
    .ov.l selection clear 0 end
    .ov.l selection set $i
    .ov.l see $i
}

proc ol::app::OvClick {y} {
    .ov.l selection clear 0 end
    .ov.l selection set [.ov.l nearest $y]
    OvChoose 0
}

proc ol::app::OvChoose {shift} {
    variable ovitems
    set i [lindex [.ov.l curselection] 0]
    if {$i eq ""} {overlay_close; return}
    set item [lindex $ovitems $i]
    overlay_close
    switch -- [lindex $item 0] {
        cmd {uplevel #0 [lindex $item 1]}
        page {
            if {[llength $item] > 2} {
                # A new page keeps the letter case that the user typed.
                ol::graph::pagefile [lindex $item 2]
            }
            nav [list page [lindex $item 1]] $shift
        }
        block {nav [list block [lindex $item 1]] $shift}
    }
}

# Adds a command to the palette.
proc ol::app::add_command {label script} {
    variable commands
    set out {}
    foreach {l s} $commands {
        if {$l ne $label} {lappend out $l $s}
    }
    lappend out $label $script
    set commands $out
}

proc ol::app::remove_command {label} {
    variable commands
    set out {}
    foreach {l s} $commands {
        if {$l ne $label} {lappend out $l $s}
    }
    set commands $out
}

proc ol::app::builtin_commands {} {
    foreach {label script} {
        "Go to journals" {ol::app::open {journals}}
        "Go to all pages" {ol::app::open {allpages}}
        "Open the graph view" {ol::app::graph_open}
        "Toggle the theme: light or dark" {ol::app::toggle_theme}
        "Toggle the right sidebar" {ol::app::toggle_right}
        "Toggle the left sidebar" {ol::app::toggle_left}
        "Open this page in the right sidebar" {ol::app::sidebar_add [ol::view::spec $::ol::app::main]}
        "Go back" {ol::app::back}
        "Go forward" {ol::app::forward}
        "Read the files again" {ol::graph::refresh}
        "Search" {ol::app::search_open}
        "Open the graph of this page" {ol::graphview::open [ol::app::current_page]}
        "Export this page: Markdown" {ol::app::export_page md .md}
        "Export this page: plain text" {ol::app::export_page text .txt}
        "Export this page: HTML" {ol::app::export_page html .html}
        "Export this page: OPML" {ol::app::export_page opml .opml}
        "Export this page: JSON" {ol::app::export_page json .json}
        "Export the graph: HTML pages" {ol::app::export_graph html}
        "Export the graph: Markdown pages" {ol::app::export_graph md}
        "Export the graph: JSON" {ol::app::export_graph json}
        "Plugins" {ol::panel::open plugins}
        "Agent tasks" {ol::panel::open tasks}
        "Plugin activity report" {ol::panel::show_activity ""}
        "What plugins have seen of this page" {ol::panel::show_seen "" [ol::graph::pagename [ol::app::current_page]]}
        "Undo" {ol::edit::undo $::ol::app::main}
        "Redo" {ol::edit::redo $::ol::app::main}
        "Quit" {ol::app::quit}
    } {
        add_command $label $script
    }
}

# ---- The context menu of a block -----------------------------------------

proc ol::app::context_menu {t x y X Y} {
    upvar #0 ::ol::view::RK RK ::ol::view::RID RID
    set r [ol::view::RowAt $t [$t index @$x,$y]]
    if {$r eq "" || $RK($t,$r) ne "block"} return
    set id $RID($t,$r)
    if {![winfo exists .ctx]} {menu .ctx -tearoff 0}
    .ctx delete 0 end
    .ctx add command -label "Copy block reference" -command [list ol::app::copy_ref $t $id ref]
    .ctx add command -label "Copy block embed" -command [list ol::app::copy_ref $t $id embed]
    .ctx add command -label "Open in the sidebar" -command [list ol::app::sidebar_add [list block $id]]
    .ctx add command -label "Zoom in" -command [list ol::app::open [list block $id]]
    .ctx add separator
    .ctx add command -label "Expand all" -command [list ol::app::collapse_all $t $id 0]
    .ctx add command -label "Collapse all" -command [list ol::app::collapse_all $t $id 1]
    .ctx add separator
    .ctx add command -label "Delete" -command [list ol::app::delete_block $t $id]
    tk_popup .ctx $X $Y
}

proc ol::app::copy_ref {t id kind} {
    variable status
    ol::edit::stop $t
    set u [ol::graph::ensure_uuid $id]
    clipboard clear
    if {$kind eq "embed"} {
        clipboard append "{{embed (($u))}}"
    } else {
        clipboard append "(($u))"
    }
    set status "Copied the block reference"
}

proc ol::app::collapse_all {t id on} {
    ol::edit::stop $t
    ol::graph::begin
    foreach b [ol::graph::subtree $id] {
        if {[llength [ol::graph::children $b]]} {ol::outline::collapse $b $on}
    }
    ol::graph::commit
}

proc ol::app::delete_block {t id} {
    ol::edit::stop $t
    ol::graph::begin
    ol::outline::delete [list $id]
    ol::graph::commit
}

# ---- Export --------------------------------------------------------------

proc ol::app::export_page {format ext} {
    variable status
    set key [current_page]
    if {$key eq ""} {
        set status "Open a page first."
        return
    }
    foreach t [ol::view::all] {ol::edit::stop $t}
    set name [string map {/ _} [ol::graph::pagename $key]]
    set f [tk_getSaveFile -title "Export the page" -initialfile $name$ext]
    if {$f eq ""} return
    ol::graph::writefile $f [ol::export::page $key $format]
    set status "Exported to $f"
}

proc ol::app::export_graph {format} {
    variable status
    foreach t [ol::view::all] {ol::edit::stop $t}
    set dir [tk_chooseDirectory -title "Export the graph to a folder"]
    if {$dir eq ""} return
    set n [ol::export::graph $dir $format]
    set status "Exported $n files to $dir"
}
