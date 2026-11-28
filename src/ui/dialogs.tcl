# Outliner: the plugin panel and the activity report.
# SPDX-License-Identifier: AGPL-3.0-or-later

namespace eval ol::panel {
    variable w .main.body.p
    variable kind ""
    variable acts
    array set acts {}
    variable n 0
    variable filter ""
    variable plugin ""       ;# the plugin of the activity report, or "" for all
    variable seenpage ""     ;# the page of the seen list, or "" for all
    variable tasktext ""
    variable taskkind tag
    variable taskarg ""
    variable taskmsg ""
    variable verified ""
    variable timer ""
}

proc ol::panel::open {what} {
    variable w
    variable kind $what
    foreach t [ol::view::all] {ol::edit::stop $t}
    if {$::ol::app::mode eq "graph"} {catch {ol::graphview::close}}
    set ::ol::app::mode panel
    if {![winfo exists $w]} {
        text $w -wrap word -borderwidth 0 -highlightthickness 0 -padx 40 -pady 10 \
            -cursor arrow -insertwidth 0 -takefocus 0 -yscrollcommand {.main.body.sb set}
        bindtags $w [list $w OlPanel OlWheel]
        bind OlPanel <Button-1> {ol::panel::Click %W %x %y}
        bind OlPanel <Motion> {ol::panel::Motion %W %x %y}
        ol::plugin::listen ol::panel::Changed
    }
    pack forget $::ol::app::main
    pack $w -side left -fill both -expand 1
    .main.body.sb configure -command [list $w yview]
    wm title . "[dict get {plugins Plugins activity {Activity report} seen {What plugins have seen} tasks {Agent tasks}} $what] - Outliner"
    render
    $w yview moveto 0
}

proc ol::panel::close {} {
    variable w
    variable kind ""
    if {[winfo exists $w]} {pack forget $w}
    pack $::ol::app::main -side left -fill both -expand 1
    .main.body.sb configure -command [list $::ol::app::main yview]
}

proc ol::panel::Changed {} {
    variable kind
    variable timer
    if {$kind eq ""} return
    after cancel $timer
    set timer [after 150 ol::panel::render]
}

proc ol::panel::Tags {} {
    variable w
    set s $::ol::theme::size
    foreach k {fg dim link accent accentfg hover prio border codebg done bg} {set $k [ol::theme::color $k]}
    $w configure -background $bg -foreground $fg -font [list TkDefaultFont $s] \
        -selectbackground $bg -selectforeground $fg -insertbackground $bg
    $w tag configure h1 -font [list TkDefaultFont [expr {$s + 11}] bold] -spacing1 14 -spacing3 8
    $w tag configure h2 -font [list TkDefaultFont [expr {$s + 3}] bold] -spacing1 18 -spacing3 2
    $w tag configure b -font [list TkDefaultFont $s bold]
    $w tag configure dim -foreground $dim
    $w tag configure small -font [list TkDefaultFont [expr {$s - 2}]]
    $w tag configure link -foreground $link
    $w tag configure pill -background $hover
    $w tag configure on -background $accent -foreground $accentfg
    $w tag configure bad -foreground #d64545
    $w tag configure badrow -background [expr {$::ol::theme::name eq "dark" ? "#3a2224" : "#fdecec"}]
    $w tag configure good -foreground #2f9e5b
    $w tag configure mono -font [list TkFixedFont [expr {$s - 2}]]
    $w tag configure row -spacing1 6 -spacing3 0 -lmargin1 0 -lmargin2 400 -tabs {80 220 400}
    $w tag configure row2 -spacing1 0 -spacing3 5 -lmargin1 80 -lmargin2 80
    $w tag configure in -lmargin1 16 -lmargin2 16 -spacing1 2 -spacing3 2
    $w tag configure rule -foreground $border -font [list TkDefaultFont 3]
    $w tag configure hand
}

# Adds text. An action makes the text a button.
proc ol::panel::Add {text {tags {}} {action ""}} {
    variable w
    variable acts
    variable n
    if {$action ne ""} {
        incr n
        set acts(a$n) $action
        lappend tags a$n hand
    }
    $w insert end $text $tags
}

proc ol::panel::Click {w x y} {
    variable acts
    foreach tag [$w tag names @$x,$y] {
        if {[info exists acts($tag)]} {
            uplevel #0 $acts($tag)
            return
        }
    }
}

proc ol::panel::Motion {w x y} {
    set c [expr {"hand" in [$w tag names @$x,$y] ? "hand2" : "arrow"}]
    if {[$w cget -cursor] ne $c} {$w configure -cursor $c}
}

proc ol::panel::render {} {
    variable w
    variable kind
    variable acts
    variable n 0
    if {$kind eq "" || ![winfo exists $w]} return
    set y [lindex [$w yview] 0]
    array unset acts
    foreach child [winfo children $w] {destroy $child}
    $w delete 1.0 end
    Tags
    switch -- $kind {
        plugins {Plugins}
        seen {Seen}
        tasks {Tasks}
        default {Activity}
    }
    $w yview moveto $y
}

proc ol::panel::Pill {text on action} {
    Add " $text " [expr {$on ? "on" : "pill"}] $action
    Add "  "
}

proc ol::panel::Plugins {} {
    set key [ol::app::current_page]
    Add "Plugins\n" h1
    Add "Your notes stay yours. " b
    Add "A plugin is off until you turn it on for a page or for the graph. " dim
    Add "A plugin has only what its list below says. Each call of a plugin is in the " dim
    Add "activity report" link {ol::panel::show_activity ""}
    Add ". No plugin sees a page or a block with the property " dim
    Add "private:: true" mono
    Add ".\n" dim
    set ids [ol::plugin::ids]
    if {$::ol::web} {
        Add "\nIn a browser, Outliner loads no plugin from a folder, and no virtual machine exists for a plugin. Use the desktop program for plugins.\n" dim
        return
    }
    if {![llength $ids]} {
        Add "\nNo plugin is installed. Put a plugin folder in " dim
        Add [file join [ol::datadir] plugins] mono
        Add " or in the folder logseq/outliner-plugins of the graph.\n" dim
        return
    }
    foreach id $ids {
        set m [ol::plugin::manifest $id]
        set s [ol::plugin::scope_of $id]
        set mode [dict get $s mode]
        Add "[dict get $m name]" h2
        Add "   [expr {[dict get $m kind] eq "wasm" ? "WebAssembly" : "Tcl"}]  [dict get $m version]" {h2 dim small}
        if {$mode ne "off"} {Add "   on" {h2 good small}}
        Add "\n" h2
        if {[dict get $m description] ne ""} {Add "[dict get $m description]\n" in}
        Add "Isolation:  " {in dim}
        Add "[ol::plugin::isolation_text $id]\n" {in small}
        Add "It asks to:\n" {in dim}
        set grants [ol::plugin::grant_text $id]
        if {![llength $grants]} {Add "•  Nothing\n" in}
        foreach g $grants {Add "•  $g\n" in}
        Add "It is on for:  " {in dim}
        Pill "Off" [expr {$mode eq "off"}] [list ol::panel::set_scope $id off]
        if {$key ne ""} {
            set here [expr {$mode eq "pages" && $key in [dict get $s pages]}]
            Pill "This page: [ol::graph::pagename $key]" $here [list ol::panel::set_page $id $key [expr {!$here}]]
        }
        Pill "The whole graph" [expr {$mode eq "graph"}] [list ol::panel::set_scope $id graph]
        Add "\n" in
        if {$mode eq "pages"} {
            Add "Pages:  " {in dim}
            foreach p [dict get $s pages] {
                Add [ol::graph::pagename $p] {in link} [list ol::app::open [list page $p]]
                Add " ×" {in dim} [list ol::panel::set_page $id $p 0]
                Add "    " in
            }
            Add "\n" in
        }
        set sum [ol::plugin::summary $id]
        Add "Activity:  " {in dim}
        Add "[dict get $sum calls] calls" in
        if {[dict get $sum blocked]} {
            Add ",  " in
            Add "[dict get $sum blocked] blocked" {in bad}
        }
        set nr [dict size [dict get $sum read]]
        set nw [dict size [dict get $sum written]]
        Add ".  It read $nr [expr {$nr == 1 ? "page" : "pages"}] and changed $nw.   " in
        Add "Show its activity" {in link} [list ol::panel::show_activity $id]
        Add "     " in
        Add "What it has seen" {in link} [list ol::panel::show_seen $id ""]
        Add "\n" in
        if {$nr || $nw} {
            Add "Read:  " {in dim}
            dict for {p c} [dict get $sum read] {Add "$p ($c)   " {in small}}
            if {$nw} {
                Add "  Changed:  " {in dim}
                dict for {p c} [dict get $sum written] {Add "$p ($c)   " {in small}}
            }
            Add "\n" in
        }
    }
    Add "\n"
    Add "Turn each plugin off" link {ol::panel::all_off}
    Add "\n"
}

proc ol::panel::set_scope {id mode} {
    ol::plugin::set_scope $id $mode
    ol::app::plugin_label
    render
}

proc ol::panel::set_page {id key on} {
    ol::plugin::set_page $id $key $on
    ol::app::plugin_label
    render
}

proc ol::panel::all_off {} {
    foreach id [ol::plugin::ids] {ol::plugin::set_scope $id off}
    ol::app::plugin_label
    render
}

proc ol::panel::show_activity {id} {
    variable plugin $id
    open activity
}

proc ol::panel::show_seen {id page} {
    variable plugin $id
    variable seenpage $page
    open seen
}

# The list of each block and page that a plugin received.
proc ol::panel::Seen {} {
    variable plugin
    variable seenpage
    Add "What plugins have seen\n" h1
    Add "Each block and each page that a plugin received, from the activity log. A blocked call gave the plugin no data, so it is not here. " dim
    Add "Plugins" link {ol::panel::open plugins}
    Add "\n" dim
    Add "Plugin:  " dim
    Pill "All" [expr {$plugin eq ""}] [list ol::panel::show_seen "" $seenpage]
    foreach id [ol::plugin::ids] {
        Pill [dict get [ol::plugin::manifest $id] name] [expr {$plugin eq $id}] [list ol::panel::show_seen $id $seenpage]
    }
    Add "\n"
    Add "Page:  " dim
    Pill "All pages" [expr {$seenpage eq ""}] [list ol::panel::show_seen $plugin ""]
    set key [ol::app::current_page]
    if {$key ne ""} {
        set name [ol::graph::pagename $key]
        Pill $name [expr {$seenpage eq $name}] [list ol::panel::show_seen $plugin $name]
    }
    Add "\n"
    set rows [ol::plugin::seen $plugin $seenpage]
    if {![llength $rows]} {
        Add "\nNo plugin received data here.\n" good
        return
    }
    set lastplug ""
    set lastpage ""
    foreach r $rows {
        lassign $r plug page what count time
        if {$plug ne $lastplug} {
            set name $plug
            if {$plug in [ol::plugin::ids]} {set name [dict get [ol::plugin::manifest $plug] name]}
            Add "$name\n" h2
            set lastplug $plug
            set lastpage ""
        }
        if {$page ne $lastpage} {
            Add "$page\n" {in b}
            set lastpage $page
        }
        Add "\u2022  $what" in
        Add "    [expr {$count == 1 ? "1 time" : "$count times"}], last at [Time $time]\n" {in dim small}
    }
}

# The panel of agent tasks: the task, the scope, and the preview of the
# blocks that the task gets.
proc ol::panel::Tasks {} {
    variable w
    variable tasktext
    variable taskkind
    variable taskarg
    variable taskmsg
    Add "Agent tasks\n" h1
    Add "A task is work for a language model on a part of your notes. The app finds the blocks of the scope and shows them here. The task gets only these blocks. Private pages and blocks never go to a task.\n" dim
    lassign [ol::task::available] ok reason
    if {!$ok} {
        Add "\nNot in this version. " {b bad}
        Add "$reason You can set a scope and see its preview.\n" dim
    }
    Add "\nTask\n" h2
    entry $w.t -width 80 -textvariable ::ol::panel::tasktext
    $w window create end -window $w.t
    Add "\n"
    Add "Scope\n" h2
    Pill "A tag or a page link" [expr {$taskkind eq "tag"}] {set ::ol::panel::taskkind tag; ol::panel::render}
    Pill "A query" [expr {$taskkind eq "query"}] {set ::ol::panel::taskkind query; ol::panel::render}
    Pill "A list of pages" [expr {$taskkind eq "pages"}] {set ::ol::panel::taskkind pages; ol::panel::render}
    Add "\n"
    entry $w.s -width 60 -textvariable ::ol::panel::taskarg
    bind $w.s <Return> {ol::panel::render}
    $w window create end -window $w.s
    Add "   "
    Add "Show the preview" link {ol::panel::render}
    Add "\n"
    Add [dict get {tag "Example: project-x" query "Example: (and [[project-x]] (task TODO))" pages "Example: Page one, Page two"} $taskkind] {dim small}
    Add "\n"
    if {[string trim $taskarg] eq ""} return
    set arg [string trim $taskarg]
    if {$taskkind eq "pages"} {
        set arg {}
        foreach name [split $taskarg ,] {lappend arg [string trim $name]}
    }
    set r [ol::task::resolve [list $taskkind $arg]]
    set pv [ol::task::preview $r]
    Add "What the task gets\n" h2
    if {[dict get $r error] ne ""} {Add "[dict get $r error]\n" bad}
    Add "[dict get $pv blocks] blocks of [dict get $pv pages] pages, [dict get $pv characters] characters." b
    if {[dict get $pv withheld]} {Add "   [dict get $pv withheld] private blocks stay out." good}
    Add "\n"
    foreach row [dict get $pv rows] {
        lassign $row name n
        Add "\u2022  " in
        Add $name {in link} [list ol::app::open [list page [ol::graph::lc $name]]]
        Add "    $n [expr {$n == 1 ? "block" : "blocks"}]\n" {in dim small}
    }
    Add "\n"
    Add " Run the task " pill [list ol::panel::task_run [list $taskkind $arg]]
    if {$taskmsg ne ""} {Add "   $taskmsg" bad}
    Add "\n\nThe text below is all that leaves the app for the task.\n" {dim small}
    Add "[ol::task::package $r]\n" mono
}

proc ol::panel::task_run {scope} {
    variable tasktext
    variable taskmsg
    if {[catch {ol::task::run $tasktext $scope} err]} {set taskmsg $err} else {set taskmsg ""}
    render
}

proc ol::panel::Time {ms} {
    if {![llength [info commands ::clock]] || $ms == 0} {return ""}
    return [clock format [expr {$ms / 1000}] -format %H:%M:%S]
}

proc ol::panel::Activity {} {
    variable w
    variable filter
    variable plugin
    variable verified
    Add "Activity report\n" h1
    Add "Each read, each change, and each blocked call of a plugin, newest first. " dim
    Add "Plugins" link {ol::panel::open plugins}
    Add "\n" dim
    Add "Plugin:  " dim
    Pill "All" [expr {$plugin eq ""}] {ol::panel::show_activity ""}
    foreach id [ol::plugin::ids] {
        Pill [dict get [ol::plugin::manifest $id] name] [expr {$plugin eq $id}] [list ol::panel::show_activity $id]
    }
    Add "\n"
    Add "Search:  " dim
    entry $w.f -width 30 -textvariable ::ol::panel::filter
    bind $w.f <KeyRelease> {ol::panel::Changed}
    $w window create end -window $w.f
    Add "     "
    Add "Check the log" link {ol::panel::verify}
    if {$verified ne ""} {
        Add "   $verified" [expr {[string match "The log is complete*" $verified] ? "good" : "bad"}]
    }
    Add "\n"
    set rows [ol::plugin::entries $filter $plugin 400]
    Add "\n[llength $rows] entries\n" {dim small}
    Add "Time\tPlugin\tAction\tResult\n" {row dim small}
    foreach e $rows {
        set id [dict get $e plugin]
        set name $id
        if {$id ne "" && $id in [ol::plugin::ids]} {set name [dict get [ol::plugin::manifest $id] name]}
        set res [dict get $e result]
        set tags row
        set tags2 row2
        set rt good
        if {[string match "blocked*" $res]} {
            lappend tags badrow
            lappend tags2 badrow
            set rt {bad b}
            set res "Blocked: [string range $res 9 end]"
        } elseif {$res ne "ok"} {
            set rt bad
        }
        Add "[Time [dict get $e time]]\t" [concat $tags dim small]
        Add "$name\t" [concat $tags b]
        Add "[dict get $e action]\t" $tags
        Add $res [concat $tags $rt]
        Add "\n" $tags
        set target [dict get $e target]
        set detail [dict get $e detail]
        if {$target ne "" || $detail ne ""} {
            Add $target $tags2
            if {$target ne "" && $detail ne ""} {Add "   " $tags2}
            Add $detail [concat $tags2 dim small]
            Add "\n" $tags2
        }
    }
}

proc ol::panel::verify {} {
    variable verified
    lassign [ol::plugin::verify] state n
    if {$state eq "ok"} {
        set verified "The log is complete: $n lines, each hash is right."
    } else {
        set verified "The log has a change at line $n."
    }
    render
}
