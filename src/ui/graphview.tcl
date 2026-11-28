# Outliner: the graph view. A canvas shows pages as nodes and references as
# lines, with a force layout.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The view follows the global graph and the page graph of Logseq
# (src/main/frontend/components/page.cljs, extensions/graph).

namespace eval ol::graphview {
    variable c .main.body.g
    variable nodes {}       ;# page keys
    variable edges {}       ;# {i j}
    variable X; variable Y; variable DEG
    variable ticks 0
    variable timer ""
    variable scale 1.0
    variable ox 0
    variable oy 0
    variable drag ""
    variable limit 150
    variable focus ""       ;# the page of a local graph, or "" for all pages
}

# Opens the graph view. key is a page for the graph around it.
proc ol::graphview::open {{key ""}} {
    variable c
    variable focus $key
    if {$::ol::app::mode eq "panel"} {catch {ol::panel::close}}
    set ::ol::app::mode graph
    foreach t [ol::view::all] {ol::edit::stop $t}
    if {![winfo exists $c]} {
        canvas $c -highlightthickness 0 -borderwidth 0
        bind $c <Button-1> {ol::graphview::press %x %y}
        bind $c <B1-Motion> {ol::graphview::motion %x %y}
        bind $c <ButtonRelease-1> {ol::graphview::release %x %y}
        bind $c <MouseWheel> {ol::graphview::zoom %x %y %D}
        bind $c <Configure> {ol::graphview::redraw}
    }
    pack forget $::ol::app::main .main.body.sb
    pack $c -fill both -expand 1
    wm title . "Graph - Outliner"
    build
}

proc ol::graphview::close {} {
    variable c
    variable timer
    after cancel $timer
    if {[winfo exists $c]} {pack forget $c}
    pack .main.body.sb -side right -fill y
    pack $::ol::app::main -side left -fill both -expand 1
}

# Picks the nodes and the lines, and starts the layout.
proc ol::graphview::build {} {
    variable nodes; variable edges; variable X; variable Y; variable DEG
    variable limit; variable focus; variable ticks; variable scale 1.0; variable ox 0; variable oy 0
    array unset X; array unset Y; array unset DEG
    set keys {}
    if {$focus ne ""} {
        # The page, the pages that it references, and the pages that reference it.
        set d [dict create $focus 1]
        foreach r [ol::graph::outrefs $focus] {dict set d $r 1}
        foreach f [lindex [ol::graph::reffiles $focus] 0] {dict set d $::ol::graph::FP($f) 1}
        set keys [dict keys $d]
    } else {
        # The pages with the most references.
        set rows {}
        foreach key [ol::graph::pages] {
            set n [expr {[ol::graph::refcount $key] + [llength [ol::graph::outrefs $key]]}]
            if {$n > 0} {lappend rows [list $n $key]}
        }
        foreach r [lrange [lsort -integer -decreasing -index 0 $rows] 0 [expr {$limit - 1}]] {
            lappend keys [lindex $r 1]
        }
    }
    set nodes $keys
    set idx [dict create]
    set i 0
    foreach k $keys {dict set idx $k $i; set DEG($i) 0; incr i}
    set edges {}
    set seen [dict create]
    set i 0
    foreach k $keys {
        foreach r [ol::graph::outrefs $k] {
            if {![dict exists $idx $r]} continue
            set j [dict get $idx $r]
            if {$j == $i} continue
            set e [expr {$i < $j ? "$i $j" : "$j $i"}]
            if {[dict exists $seen $e]} continue
            dict set seen $e 1
            lappend edges $e
            incr DEG($i)
            incr DEG($j)
        }
        incr i
    }
    # Start on a spiral, so that the layout is the same on each run.
    set n [llength $keys]
    for {set i 0} {$i < $n} {incr i} {
        set a [expr {$i * 2.399963}]
        set r [expr {18.0 * sqrt($i + 1)}]
        set X($i) [expr {$r * cos($a)}]
        set Y($i) [expr {$r * sin($a)}]
    }
    set ticks 0
    redraw
    tick
}

# Runs steps of the force layout.
proc ol::graphview::tick {} {
    variable nodes; variable edges; variable X; variable Y; variable ticks; variable timer
    variable c
    if {![winfo exists $c] || ![winfo ismapped $c]} return
    set n [llength $nodes]
    if {$n == 0 || $ticks >= 120} return
    set k 60.0
    set temp [expr {30.0 * (1.0 - $ticks / 120.0) + 1.0}]
    for {set i 0} {$i < $n} {incr i} {set fx($i) 0.0; set fy($i) 0.0}
    for {set i 0} {$i < $n} {incr i} {
        set xi $X($i); set yi $Y($i)
        for {set j [expr {$i + 1}]} {$j < $n} {incr j} {
            set dx [expr {$xi - $X($j)}]
            set dy [expr {$yi - $Y($j)}]
            set d2 [expr {$dx * $dx + $dy * $dy + 0.01}]
            if {$d2 > 90000.0} continue
            set f [expr {$k * $k / $d2}]
            set fx($i) [expr {$fx($i) + $dx * $f}]
            set fy($i) [expr {$fy($i) + $dy * $f}]
            set fx($j) [expr {$fx($j) - $dx * $f}]
            set fy($j) [expr {$fy($j) - $dy * $f}]
        }
    }
    foreach e $edges {
        lassign $e i j
        set dx [expr {$X($i) - $X($j)}]
        set dy [expr {$Y($i) - $Y($j)}]
        set d [expr {sqrt($dx * $dx + $dy * $dy) + 0.01}]
        set f [expr {$d / $k}]
        set fx($i) [expr {$fx($i) - $dx * $f}]
        set fy($i) [expr {$fy($i) - $dy * $f}]
        set fx($j) [expr {$fx($j) + $dx * $f}]
        set fy($j) [expr {$fy($j) + $dy * $f}]
    }
    for {set i 0} {$i < $n} {incr i} {
        set gx [expr {$fx($i) - $X($i) * 0.06}]
        set gy [expr {$fy($i) - $Y($i) * 0.06}]
        set m [expr {sqrt($gx * $gx + $gy * $gy) + 0.01}]
        set s [expr {$m > $temp ? $temp / $m : 1.0}]
        set X($i) [expr {$X($i) + $gx * $s}]
        set Y($i) [expr {$Y($i) + $gy * $s}]
    }
    incr ticks
    place_items
    set timer [after 16 ol::graphview::tick]
}

# Runs the layout to its end with no animation. A test uses it.
proc ol::graphview::settle {} {
    variable ticks; variable timer
    while {$ticks < 120} {
        after cancel $timer
        tick
    }
    after cancel $timer
}

proc ol::graphview::Sx {x} {
    variable scale; variable ox; variable c
    return [expr {[winfo width $c] / 2.0 + $ox + $x * $scale}]
}

proc ol::graphview::Sy {y} {
    variable scale; variable oy; variable c
    return [expr {[winfo height $c] / 2.0 + $oy + $y * $scale}]
}

# Makes the canvas items again.
proc ol::graphview::redraw {} {
    variable c; variable nodes; variable edges; variable DEG; variable focus
    if {![winfo exists $c]} return
    $c delete all
    $c configure -background [ol::theme::color bg]
    set i 0
    foreach e $edges {
        $c create line 0 0 0 0 -fill [ol::theme::color edge] -width 1 -tags [list edge e$i]
        incr i
    }
    set i 0
    foreach key $nodes {
        set fill [ol::theme::color node]
        if {$key eq $focus} {set fill [ol::theme::color prio]}
        $c create oval 0 0 0 0 -fill $fill -outline "" -tags [list node n$i]
        if {$DEG($i) >= 2 || [llength $nodes] <= 60} {
            set name [ol::graph::pagename $key]
            if {[string length $name] > 24} {set name "[string range $name 0 21]..."}
            $c create text 0 0 -text $name -fill [ol::theme::color fg] -anchor n \
                -font {TkDefaultFont 8} -tags [list label l$i]
        }
        incr i
    }
    $c create text 12 10 -anchor nw -fill [ol::theme::color dim] -font {TkDefaultFont 9} -tags help \
        -text "[llength $nodes] pages, [llength $edges] links. Click a page to open it. Drag to move. The wheel zooms."
    place_items
}

# Moves the canvas items to the positions of the layout.
proc ol::graphview::place_items {} {
    variable c; variable nodes; variable edges; variable X; variable Y; variable DEG; variable scale
    set i 0
    foreach key $nodes {
        set x [Sx $X($i)]
        set y [Sy $Y($i)]
        set r [expr {(3.0 + sqrt($DEG($i)) * 1.6) * ($scale < 1 ? 1 : sqrt($scale))}]
        $c coords n$i [expr {$x - $r}] [expr {$y - $r}] [expr {$x + $r}] [expr {$y + $r}]
        $c coords l$i $x [expr {$y + $r + 1}]
        incr i
    }
    set i 0
    foreach e $edges {
        lassign $e a b
        $c coords e$i [Sx $X($a)] [Sy $Y($a)] [Sx $X($b)] [Sy $Y($b)]
        incr i
    }
}

# Gives the node at a canvas point, or "".
proc ol::graphview::NodeAt {x y} {
    variable nodes; variable X; variable Y; variable DEG
    set best ""
    set bd 144.0
    set i 0
    foreach key $nodes {
        set dx [expr {[Sx $X($i)] - $x}]
        set dy [expr {[Sy $Y($i)] - $y}]
        set d [expr {$dx * $dx + $dy * $dy}]
        if {$d < $bd} {set bd $d; set best $i}
        incr i
    }
    return $best
}

proc ol::graphview::press {x y} {
    variable drag
    set drag [list [NodeAt $x $y] $x $y 0]
}

proc ol::graphview::motion {x y} {
    variable drag; variable X; variable Y; variable scale; variable ox; variable oy
    if {$drag eq ""} return
    lassign $drag node px py moved
    set dx [expr {$x - $px}]
    set dy [expr {$y - $py}]
    if {$node ne ""} {
        set X($node) [expr {$X($node) + $dx / $scale}]
        set Y($node) [expr {$Y($node) + $dy / $scale}]
    } else {
        set ox [expr {$ox + $dx}]
        set oy [expr {$oy + $dy}]
    }
    set drag [list $node $x $y 1]
    place_items
}

proc ol::graphview::release {x y} {
    variable drag; variable nodes
    if {$drag eq ""} return
    lassign $drag node px py moved
    set drag ""
    if {$node ne "" && !$moved} {
        ol::app::open [list page [lindex $nodes $node]]
    }
}

proc ol::graphview::zoom {x y delta} {
    variable scale
    set f [expr {$delta > 0 ? 1.15 : 1 / 1.15}]
    set scale [expr {$scale * $f}]
    if {$scale < 0.1} {set scale 0.1}
    if {$scale > 8} {set scale 8.0}
    place_items
}
