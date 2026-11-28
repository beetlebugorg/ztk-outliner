# Outliner: the edits of the block tree.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# A file has its blocks in one list, and each block has a level. The
# children of a block are the blocks after it with a higher level. The
# behavior of each edit follows the outliner of Logseq
# (src/main/frontend/modules/outliner, handler/editor.cljs).

namespace eval ol::outline {}

# Gives the roots of a selection: the blocks with no ancestor in the list.
proc ol::outline::roots {ids} {
    set f [ol::graph::file_of [lindex $ids 0]]
    set order [ol::graph::order $f]
    set sel [dict create]
    foreach id $ids {dict set sel $id 1}
    set out {}
    set skip 0
    foreach id $order {
        set lv [ol::graph::level $id]
        if {$skip && $lv > $skip} continue
        set skip 0
        if {[dict exists $sel $id]} {
            lappend out $id
            set skip $lv
        }
    }
    return $out
}

# Makes each level valid: the first block has level 1, and a block is at
# most one level below the block before it.
proc ol::outline::normalize {f} {
    set prev 0
    foreach id [ol::graph::order $f] {
        if {[ol::graph::kind $id] eq "head"} continue
        set lv [ol::graph::level $id]
        if {$lv > $prev + 1} {
            set lv [expr {$prev + 1}]
            ol::graph::set_level $id $lv
        }
        set prev $lv
    }
}

# Inserts a block. where is before, after (a sibling after the subtree), or
# child (the first child). Gives the new id.
proc ol::outline::insert {id where content} {
    set f [ol::graph::file_of $id]
    set order [ol::graph::order $f]
    set i [lsearch -exact $order $id]
    set lv [ol::graph::level $id]
    switch -- $where {
        before {set at $i}
        child {set at [expr {$i + 1}]; incr lv}
        default {set at [expr {$i + [llength [ol::graph::subtree $id]]}]}
    }
    return [ol::graph::new_block $f $at $lv $content]
}

# Indents blocks one level. Gives 1 when the levels changed.
proc ol::outline::indent {ids} {
    set roots [roots $ids]
    set first [lindex $roots 0]
    set f [ol::graph::file_of $first]
    set order [ol::graph::order $f]
    set i [lsearch -exact $order $first]
    if {$i == 0} {return 0}
    set prev [lindex $order [expr {$i - 1}]]
    if {[ol::graph::kind $prev] eq "head"} {return 0}
    if {[ol::graph::level $prev] < [ol::graph::level $first]} {return 0}
    foreach r $roots {
        foreach id [ol::graph::subtree $r] {
            ol::graph::set_level $id [expr {[ol::graph::level $id] + 1}]
        }
    }
    # The new parent opens, so that the block stays in view.
    set p [ol::graph::parent $first]
    if {$p ne "" && [dict get [ol::graph::meta $p] collapsed]} {
        ol::graph::set_content $p [ol::block::setprop [ol::graph::content $p] [ol::graph::format_of $p] collapsed ""]
    }
    return 1
}

# Outdents blocks one level. The siblings after a block become its children,
# as in Logseq with :editor/logical-outdenting? false.
proc ol::outline::outdent {ids} {
    set roots [roots $ids]
    set changed 0
    foreach r $roots {
        if {[ol::graph::level $r] <= 1} continue
        foreach id [ol::graph::subtree $r] {
            ol::graph::set_level $id [expr {[ol::graph::level $id] - 1}]
        }
        set changed 1
    }
    return $changed
}

# Gives the sibling before a block, or "".
proc ol::outline::prev_sibling {id} {
    set order [ol::graph::order [ol::graph::file_of $id]]
    set i [lsearch -exact $order $id]
    set lv [ol::graph::level $id]
    for {incr i -1} {$i >= 0} {incr i -1} {
        set x [lindex $order $i]
        if {[ol::graph::kind $x] ne "block"} {return ""}
        set xl [ol::graph::level $x]
        if {$xl == $lv} {return $x}
        if {$xl < $lv} {return ""}
    }
    return ""
}

proc ol::outline::next_sibling {id} {
    set order [ol::graph::order [ol::graph::file_of $id]]
    set i [expr {[lsearch -exact $order $id] + [llength [ol::graph::subtree $id]]}]
    set x [lindex $order $i]
    if {$x ne "" && [ol::graph::level $x] == [ol::graph::level $id]} {return $x}
    return ""
}

# Moves blocks up or down past one sibling. dir is -1 or 1.
proc ol::outline::move {ids dir} {
    set roots [roots $ids]
    set f [ol::graph::file_of [lindex $roots 0]]
    set order [ol::graph::order $f]
    set moving {}
    foreach r $roots {foreach id [ol::graph::subtree $r] {lappend moving $id}}
    set a [lsearch -exact $order [lindex $moving 0]]
    set b [lsearch -exact $order [lindex $moving end]]
    if {$b - $a + 1 != [llength $moving]} {return 0}
    if {$dir < 0} {
        set sib [prev_sibling [lindex $roots 0]]
        if {$sib eq ""} {return 0}
        set s [lsearch -exact $order $sib]
        set new [concat [lrange $order 0 [expr {$s - 1}]] $moving [lrange $order $s [expr {$a - 1}]] [lrange $order [expr {$b + 1}] end]]
    } else {
        set sib [next_sibling [lindex $roots end]]
        if {$sib eq ""} {return 0}
        set e [expr {$b + [llength [ol::graph::subtree $sib]]}]
        set new [concat [lrange $order 0 [expr {$a - 1}]] [lrange $order [expr {$b + 1}] $e] $moving [lrange $order [expr {$e + 1}] end]]
    }
    ol::graph::set_order $f $new
    foreach id $moving {ol::graph::Unsrc $id}
    return 1
}

# Deletes blocks with their descendants. A file keeps one block.
proc ol::outline::delete {ids} {
    set roots [roots $ids]
    set f [ol::graph::file_of [lindex $roots 0]]
    set gone {}
    foreach r $roots {foreach id [ol::graph::subtree $r] {lappend gone $id}}
    ol::graph::remove_blocks $gone
    set left 0
    foreach id [ol::graph::order $f] {
        if {[ol::graph::kind $id] ne "head"} {incr left}
    }
    if {!$left} {
        ol::graph::new_block $f [llength [ol::graph::order $f]] 1 ""
    }
    normalize $f
}

# Moves blocks to a place next to a target block. where is before, after,
# or child. The target can be in another file.
proc ol::outline::move_to {ids target where} {
    set roots [roots $ids]
    set moving {}
    foreach r $roots {foreach id [ol::graph::subtree $r] {lappend moving $id}}
    if {$target in $moving} {return 0}
    set src [ol::graph::file_of [lindex $roots 0]]
    set dst [ol::graph::file_of $target]
    set base [ol::graph::level [lindex $roots 0]]
    set tl [ol::graph::level $target]
    if {$where eq "child"} {incr tl}
    set levels {}
    foreach id $moving {lappend levels [expr {[ol::graph::level $id] - $base + $tl}]}
    # The end of the target subtree is found before the blocks leave.
    set rest {}
    foreach id [ol::graph::order $src] {
        if {$id ni $moving} {lappend rest $id}
    }
    if {$src ne $dst} {
        ol::graph::set_order $src $rest
        set order [ol::graph::order $dst]
    } else {
        set order $rest
    }
    set i [lsearch -exact $order $target]
    switch -- $where {
        before {set at $i}
        child {set at [expr {$i + 1}]}
        default {
            set at [expr {$i + 1}]
            set lv [ol::graph::level $target]
            while {$at < [llength $order] && [ol::graph::level [lindex $order $at]] > $lv} {incr at}
        }
    }
    ol::graph::set_order $dst [concat [lrange $order 0 [expr {$at - 1}]] $moving [lrange $order $at end]]
    foreach id $moving lv $levels {
        ol::graph::set_level $id $lv
        ol::graph::Unsrc $id
    }
    foreach f [lsort -unique [list $src $dst]] {
        set left 0
        foreach id [ol::graph::order $f] {if {[ol::graph::kind $id] ne "head"} {incr left}}
        if {!$left} {ol::graph::new_block $f [llength [ol::graph::order $f]] 1 ""}
        normalize $f
    }
    return 1
}

# Sets the collapsed state of a block.
proc ol::outline::collapse {id on} {
    set c [ol::graph::content $id]
    set fmt [ol::graph::format_of $id]
    ol::graph::set_content $id [ol::block::setprop $c $fmt collapsed [expr {$on ? "true" : ""}]]
}

# Gives the blocks of a list that a view shows: no block under a collapsed
# block. root is the block of a zoomed view: its children show always.
proc ol::outline::visible {ids {root ""}} {
    set out {}
    set hide 0
    foreach id $ids {
        set lv [ol::graph::level $id]
        if {$hide && $lv > $hide} continue
        set hide 0
        lappend out $id
        if {$id ne $root && [string first collapsed [ol::graph::content $id]] >= 0 \
            && [dict get [ol::graph::meta $id] collapsed]} {
            set hide $lv
        }
    }
    return $out
}
