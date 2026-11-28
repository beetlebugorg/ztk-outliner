# Helpers of the editor tests. A test runs inside the app: main.tcl --run FILE.
# SPDX-License-Identifier: AGPL-3.0-or-later
set ::fails 0
set ::checks 0
proc check {name got want} {
    incr ::checks
    if {$got ne $want} {
        incr ::fails
        puts "FAIL $name\n  got:  [list $got]\n  want: [list $want]"
    }
}
proc finish {} {
    puts "$::checks checks, $::fails failures"
    exit [expr {$::fails > 0}]
}
proc key {args} {
    # key ?modifier ...? keysym
    set state 0
    foreach m [lrange $args 0 end-1] {
        incr state [dict get {Shift 1 Control 4 Alt 8} $m]
    }
    ztk::inject . key [lindex $args end] -state $state
    update
}
proc type {text} {
    foreach c [split $text ""] {
        ztk::inject . text $c
    }
    update
}
# Clicks on the first place of a text in a view.
proc click {t text {button 1} {dx 2}} {
    set idx [$t search -- $text 1.0]
    if {$idx eq ""} {error "no text: $text"}
    $t see $idx
    update
    lassign [$t bbox $idx] x y w h
    set x [expr {$x + $dx + [winfo rootx $t] - [winfo rootx .]}]
    set y [expr {$y + $h / 2 + [winfo rooty $t] - [winfo rooty .]}]
    ztk::inject . motion $x $y
    ztk::inject . press $button $x $y
    ztk::inject . release $button $x $y
    update
}
proc shot {file} {
    update
    set ch [open $file w]
    fconfigure $ch -translation binary
    puts -nonewline $ch [binary decode base64 [ztk::snapshot .]]
    close $ch
}
proc editor {} {
    set t $::ol::app::main
    if {$::ol::view::V($t,erow) eq ""} {return "<none>"}
    return [$t get es ee]
}
proc page_text {page} {
    foreach t [ol::view::all] {ol::edit::stop $t}
    ol::graph::flush
    return [ol::graph::readfile [ol::graph::pagefile $page]]
}
proc levels {page} {
    set out {}
    foreach id [ol::graph::blocks $page] {lappend out [ol::graph::level $id]}
    return $out
}
