# Runs the tests. Usage: ztk --headless --allow clock,random,interp,package tests/run.tcl [name ...]
# SPDX-License-Identifier: AGPL-3.0-or-later
set ::here [file dirname [file normalize [info script]]]
set ::src [file join [file dirname $::here] src]
foreach f {fmt block date edn graph outline query datalog export sha256 plugin task} {
    set p [file join $::src lib $f.tcl]
    if {[file exists $p]} {source $p}
}
set ::fails 0
set ::checks 0
proc check {name got want} {
    incr ::checks
    if {$got ne $want} {
        incr ::fails
        puts "FAIL $name\n  got:  [list $got]\n  want: [list $want]"
    }
}
proc ok {name cond} {
    incr ::checks
    if {!$cond} {incr ::fails; puts "FAIL $name"}
}
# Copies the sample graph into a new folder, so that a test can change it.
proc tmpgraph {name} {
    set dst [file join $::here .. .tmp $name]
    file delete -force $dst
    file mkdir [file dirname $dst]
    file copy [file join $::here graph] $dst
    return [file normalize $dst]
}
set names $argv
if {![llength $names]} {
    foreach f [lsort [glob -directory $::here t-*.tcl]] {lappend names [string range [file rootname [file tail $f]] 2 end]}
}
foreach ::tname $names {
    set ::t0 [clock milliseconds]
    if {[catch {source [file join $::here t-$::tname.tcl]} err opts]} {
        incr ::fails
        puts "ERROR in $::tname: [dict get $opts -errorinfo]"
    }
    puts "$::tname: [expr {[clock milliseconds] - $::t0}] ms"
}
puts "$::checks checks, $::fails failures"
exit [expr {$::fails > 0}]
