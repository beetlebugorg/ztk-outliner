# The file format: each sample file has the same bytes after parse and save.
set dir [file join $::here graph]
ol::graph::open $dir
ol::graph::scanall
set n 0
foreach f [lsort [array names ol::graph::FE]] {
    set raw [ol::graph::readfile $f]
    ol::graph::Load $f
    check "round trip [file tail $f]" [ol::graph::text $f] $raw
    incr n
}
ok "sample files" [expr {$n >= 9}]
# Edge cases of the text.
foreach {name text} [list empty "" newline "\n" nobullet "abc" two "- a\n- b" blank "\n\n- a\n\n\n" \
    dash "-\n- \n-  x\n" hr "- a\n  ---\n  b\n" fence "- ```\n  - x\n  ```\n- y\n" \
    spaces "- a\n  - b\n    - c\n  - d\n" odd "- a\n   - b\n      - c\n - d\n" tabs "- a\n\t- b\n\t\tcont\n"] {
    foreach fmt {md org} {
        set r [ol::fmt::parse $text $fmt]
        set srcs {}
        foreach c [dict get $r chunks] {lappend srcs [lindex $c 2]}
        set out [join $srcs \n]
        if {[dict get $r eol]} {append out \n}
        check "edge $name $fmt" $out $text
    }
}
set r [ol::fmt::parse "- a\n  id:: 1\n\t- b\n\t  more\n\t\t- c\n- d\n" md]
set shape {}
foreach c [dict get $r chunks] {lappend shape [list [lindex $c 1] [lindex $c 3]]}
check "levels" $shape [list [list 1 "a\nid:: 1"] [list 2 "b\nmore"] {3 c} {1 d}]
set r [ol::fmt::parse "- ```\n  - x\n  ```\n- y\n" md]
check "fence keeps a bullet line" [llength [dict get $r chunks]] 2
set r [ol::fmt::parse "#+TITLE: t\n* a\n** b\nbody\n* c\n" org]
set shape {}
foreach c [dict get $r chunks] {lappend shape [list [lindex $c 0] [lindex $c 1] [lindex $c 3]]}
check "org levels" $shape [list {pre 1 {#+TITLE: t}} {block 1 a} [list block 2 "b\nbody"] {block 1 c}]
check "blocksrc md" [ol::fmt::blocksrc md block 3 "a\nb\n\nc" "\t"] "\t\t- a\n\t\t  b\n\n\t\t  c"
check "blocksrc org" [ol::fmt::blocksrc org block 2 "a\nb" *] "** a\nb"
