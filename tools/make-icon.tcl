# Renders the app icon with a canvas. Usage: ztk --headless tools/make-icon.tcl OUT.png ?SIZE?
# SPDX-License-Identifier: AGPL-3.0-or-later
lassign $argv out size
if {$size eq ""} {set size 256}
wm geometry . ${size}x${size}
ztk::style add "Canvas { background: #00000000; border: none; }"
canvas .c -width $size -height $size -highlightthickness 0 -borderwidth 0 -background #1f6feb
pack .c -fill both -expand 1
set s [expr {$size / 256.0}]
proc sc {args} {
    global s
    set out {}
    foreach v $args {lappend out [expr {$v * $s}]}
    return $out
}
.c create rectangle 0 0 $size $size -fill #1f6feb -outline ""
# Three rows of an outline: a bullet and a line, the second and third indented.
foreach {x y w} {58 78 140 92 128 106 92 178 76} {
    .c create oval {*}[sc [expr {$x - 13}] [expr {$y - 13}] [expr {$x + 13}] [expr {$y + 13}]] -fill #ffffff -outline ""
    .c create line {*}[sc [expr {$x + 30}] $y [expr {$x + 30 + $w - 60}] $y] -fill #dbe9ff -width [expr {14 * $s}] -capstyle round
}
.c create line {*}[sc 58 96 58 128 76 128] -fill #9cc3ff -width [expr {5 * $s}]
.c create line {*}[sc 58 128 58 178 76 178] -fill #9cc3ff -width [expr {5 * $s}]
update
set ch [open $out w]
fconfigure $ch -translation binary
puts -nonewline $ch [binary decode base64 [ztk::snapshot .]]
close $ch
exit
