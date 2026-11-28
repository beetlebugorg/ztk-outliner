# Makes a large sample graph for speed tests.
# Usage: ztk --headless tools/gen-graph.tcl FOLDER ?PAGES? ?JOURNALS?
# SPDX-License-Identifier: AGPL-3.0-or-later
lassign $argv dir pages journals
if {$pages eq ""} {set pages 10000}
if {$journals eq ""} {set journals 730}
set seed 12345
proc rnd {n} {
    global seed
    set seed [expr {($seed * 1103515245 + 12345) & 0x7fffffff}]
    return [expr {($seed >> 8) % $n}]
}
set words {graph block page outline note query link journal task project idea draft review plan parser
    render widget index search theme plugin export format markdown org file folder reference embed
    property tag template sidebar keyboard command undo redo fast small simple clear plain text}
proc sentence {} {
    global words pages
    set n [expr {5 + [rnd 9]}]
    set out {}
    for {set i 0} {$i < $n} {incr i} {
        set w [lindex $words [rnd [llength $words]]]
        set r [rnd 40]
        if {$r == 0} {
            set w "\[\[Page [rnd $pages]\]\]"
        } elseif {$r == 1} {
            set w "#[lindex $words [rnd [llength $words]]]"
        } elseif {$r == 2} {
            set w "**$w**"
        }
        lappend out $w
    }
    return [join $out " "]
}
proc body {blocks} {
    set out {}
    set level 0
    for {set i 0} {$i < $blocks} {incr i} {
        set r [rnd 10]
        if {$i == 0} {set level 0} elseif {$r < 3} {incr level} elseif {$r < 5 && $level > 0} {incr level -1}
        if {$level > 4} {set level 4}
        set marker ""
        set m [rnd 30]
        if {$m == 0} {set marker "TODO "} elseif {$m == 1} {set marker "DONE "} elseif {$m == 2} {set marker "LATER "}
        lappend out "[string repeat \t $level]- $marker[sentence]"
        if {[rnd 25] == 0} {
            lappend out "[string repeat \t $level]  status:: [lindex {open closed draft} [rnd 3]]"
        }
    }
    return [join $out \n]\n
}
file mkdir $dir/pages $dir/journals $dir/logseq
set ch [open $dir/logseq/config.edn w]
puts $ch "{:meta/version 1\n :file/name-format :triple-lowbar\n :journal/page-title-format \"MMM do, yyyy\"}"
close $ch
for {set i 0} {$i < $pages} {incr i} {
    set ch [open "$dir/pages/Page $i.md" w]
    puts -nonewline $ch [body [expr {6 + [rnd 30]}]]
    close $ch
}
set y 2025; set m 1; set d 1
set mdays {31 28 31 30 31 30 31 31 30 31 30 31}
for {set i 0} {$i < $journals} {incr i} {
    set ch [open [format "$dir/journals/%04d_%02d_%02d.md" $y $m $d] w]
    puts -nonewline $ch [body [expr {4 + [rnd 16]}]]
    close $ch
    incr d
    if {$d > [lindex $mdays [expr {$m - 1}]]} {set d 1; incr m}
    if {$m > 12} {set m 1; incr y}
}
puts "wrote $pages pages and $journals journals to $dir"
exit
