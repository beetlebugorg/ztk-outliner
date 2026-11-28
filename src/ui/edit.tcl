# Outliner: the block editor of a view. It has the keys, the pointer, the
# block selection, and the clipboard.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The keys and their effects follow Logseq
# (src/main/frontend/handler/editor.cljs, modules/shortcut/config.cljs).

namespace eval ol::edit {
    variable drag ""
}

proc ol::edit::bind_view {t} {
    bindtags $t [list $t OlMouse OlNav OlWheel]
    $t configure -insertwidth 0 -insertbackground [ol::theme::color bg]
}

# ---- Start and stop ------------------------------------------------------

# Gives the count of characters before the text of a block row.
proc ol::edit::Prefix {t r} {
    upvar #0 ::ol::view::RID RID ::ol::view::RX RX
    set id $RID($t,$r)
    if {[ol::graph::kind $id] ne "block"} {return 0}
    return [expr {[dict get $RX($t,$r) kids] ? 4 : 3}]
}

# Starts the editor on a row. pos is an offset in the source text, "end",
# or {xy X Y} for a pointer position.
proc ol::edit::start {t r {pos end}} {
    upvar #0 ::ol::view::V V ::ol::view::RID RID ::ol::view::RK RK ::ol::view::RL RL
    if {$r eq "" || ![info exists RK($t,$r)] || $RK($t,$r) ne "block"} return
    set id $RID($t,$r)
    if {$V($t,erow) ne ""} {
        if {$V($t,erow) == $r} {
            SetCaret $t $pos
            return
        }
        stop $t
        set r [ol::view::FindRow $t $id $r]
        if {$r eq ""} return
    }
    if {[lindex $pos 0] eq "xy"} {
        set pos [MapPoint $t $r [lindex $pos 1] [lindex $pos 2]]
    }
    set V($t,sel) {}
    ol::view::ShowSel $t
    ol::view::RenderRow $t $r 1
    $t mark set es "m$r + [Prefix $t $r] chars"
    $t mark gravity es left
    $t mark set ee "m[expr {$r + 1}] - 1 chars"
    $t mark gravity ee right
    set V($t,erow) $r
    set V($t,rawrow) $r
    set V($t,eid) $id
    set V($t,anchor) $r
    set V($t,ehidden) [lindex [ol::block::split_hidden [ol::graph::content $id] [ol::graph::format_of $id]] 1]
    EditTags $t
    bindtags $t [list $t OlMouse OlEdit Text OlPost]
    $t configure -insertwidth 2 -insertbackground [ol::theme::color caret]
    SetCaret $t $pos
    focus $t
}

proc ol::edit::SetCaret {t pos} {
    $t tag remove sel 1.0 end
    if {$pos eq "end"} {
        $t mark set insert ee
    } else {
        $t mark set insert "es + $pos chars"
        if {[$t compare insert > ee]} {$t mark set insert ee}
    }
    $t see insert
}

# Maps a pointer position on a rendered row to an offset in its source.
proc ol::edit::MapPoint {t r x y} {
    upvar #0 ::ol::view::RL RL ::ol::view::RID RID
    set idx [$t index @$x,$y]
    scan $idx %d.%d l c
    scan [$t index m$r] %d.%d l0 c0
    set rl [expr {$l - $l0}]
    set lmap $RL($t,$r)
    if {$rl < 0 || $rl >= [llength $lmap]} {return end}
    set rawline [lindex $lmap $rl]
    set shown [$t get $l.0 $l.$c]
    if {$rl == 0} {
        set tab [string last \t $shown]
        if {$tab >= 0} {set shown [string range $shown [expr {$tab + 1}] end]} else {
            # The pointer is on the bullet.
            if {[Prefix $t $r] > 0 && $c < [Prefix $t $r]} {set shown ""}
        }
    }
    set lines [split [ol::graph::content $RID($t,$r)] \n]
    set raw [lindex $lines $rawline]
    set j 0
    foreach ch [split $shown ""] {
        set k [string first $ch $raw $j]
        if {$k < 0} continue
        set j [expr {$k + 1}]
    }
    # A click at the end of a rendered line gives the end of the source line.
    if {[$t compare $idx == "$idx lineend"]} {set j [string length $raw]}
    set off $j
    for {set i 0} {$i < $rawline} {incr i} {
        incr off [expr {[string length [lindex $lines $i]] + 1}]
    }
    return $off
}

# Gives the content of the block in the editor: the text of the editor
# and the property lines that the editor hides.
proc ol::edit::Text {t} {
    upvar #0 ::ol::view::V V
    return [ol::block::join_hidden [$t get es ee] $V($t,ehidden)]
}

# Sets the tags of the source text of the editor.
proc ol::edit::EditTags {t} {
    upvar #0 ::ol::view::V V ::ol::view::RD RD ::ol::view::RID RID
    set r $V($t,erow)
    if {$r eq ""} return
    set d $RD($t,$r)
    if {[ol::graph::kind $RID($t,$r)] eq "block"} {
        $t tag add row es "ee + 1 chars"
        $t tag add d$d es "ee + 1 chars"
        $t tag remove e$d es "es lineend + 1 chars"
        if {[$t compare "es lineend" < ee]} {
            $t tag add e$d "es lineend + 1 chars" "ee + 1 chars"
        }
    } else {
        $t tag add row es "ee + 1 chars"
        $t tag add e$d es "ee + 1 chars"
    }
}

# Writes the text of the editor to the graph. The editor stays open.
proc ol::edit::commit {t} {
    upvar #0 ::ol::view::V V
    if {![winfo exists $t] || $V($t,erow) eq ""} return
    after cancel $V($t,timer)
    set id $V($t,eid)
    if {![ol::graph::alive $id]} return
    set text [Text $t]
    if {$text eq [ol::graph::content $id]} return
    ol::graph::begin
    ol::graph::set_content $id $text
    ol::graph::commit [list view $t id $id off [$t count -chars es insert]]
}

proc ol::edit::Later {t} {
    upvar #0 ::ol::view::V V
    after cancel $V($t,timer)
    set V($t,timer) [after 400 [list ol::edit::commit $t]]
}

# Takes the editor off its row. The row keeps the source text until the
# next render.
proc ol::edit::Detach {t} {
    upvar #0 ::ol::view::V V
    after cancel $V($t,timer)
    ol::popup::close $t
    set V($t,erow) ""
    bindtags $t [list $t OlMouse OlNav OlWheel]
    $t configure -insertwidth 0 -insertbackground [ol::theme::color bg]
    $t tag remove sel 1.0 end
}

# Renders the row of the editor as rendered text, when it has source text.
proc ol::edit::Unraw {t} {
    upvar #0 ::ol::view::V V ::ol::view::RK RK
    if {![info exists V($t,rawrow)] || $V($t,rawrow) eq ""} return
    set r $V($t,rawrow)
    set V($t,rawrow) ""
    if {[info exists RK($t,$r)] && $RK($t,$r) eq "block" && $V($t,erow) eq ""} {
        ol::view::RenderRow $t $r 0
    }
}

# Stops the editor and writes its text to the graph.
proc ol::edit::stop {t} {
    upvar #0 ::ol::view::V V
    if {$V($t,erow) eq ""} return
    set id $V($t,eid)
    set text [Text $t]
    set off [$t count -chars es insert]
    Detach $t
    if {[ol::graph::alive $id] && $text ne [ol::graph::content $id]} {
        ol::graph::begin
        ol::graph::set_content $id $text
        ol::graph::commit [list view $t id $id off $off]
    }
    Unraw $t
}

# Runs a script that changes the block tree, with the text of the editor
# as a part of the same undo step. The editor is off after the call.
proc ol::edit::tx {t body} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    set editing [expr {$V($t,erow) ne ""}]
    set off 0
    if {$editing} {
        set off [$t count -chars es insert]
        set text [Text $t]
        Detach $t
    }
    ol::graph::begin
    if {$editing && [ol::graph::alive $id]} {ol::graph::set_content $id $text}
    set code [catch {uplevel 1 $body} res opts]
    ol::graph::commit [list view $t id $id off $off]
    Unraw $t
    if {$code == 1} {return -options $opts $res}
    return $res
}

# Starts the editor on a block, when a row of the view shows it.
proc ol::edit::focus_block {t id {pos end} {near 1}} {
    set r [ol::view::FindRow $t $id $near]
    if {$r ne ""} {start $t $r $pos}
}

# ---- Rows ----------------------------------------------------------------

# Gives the next block row after a row in a direction, or "".
proc ol::edit::NextRow {t r dir} {
    upvar #0 ::ol::view::V V ::ol::view::RK RK
    for {incr r $dir} {$r >= 1 && $r <= $V($t,n)} {incr r $dir} {
        if {$RK($t,$r) eq "block"} {return $r}
    }
    return ""
}

# Gives the blocks of the selected rows.
proc ol::edit::SelIds {t} {
    upvar #0 ::ol::view::V V ::ol::view::RID RID
    set ids {}
    foreach r $V($t,sel) {
        if {$RID($t,$r) ne "" && $RID($t,$r) ni $ids} {lappend ids $RID($t,$r)}
    }
    return $ids
}

# Selects the block rows from the anchor row to a row.
proc ol::edit::select_range {t a b} {
    upvar #0 ::ol::view::V V ::ol::view::RK RK
    if {$a > $b} {lassign [list $b $a] a b}
    set sel {}
    for {set r $a} {$r <= $b} {incr r} {
        if {$RK($t,$r) eq "block"} {lappend sel $r}
    }
    set V($t,sel) $sel
    ol::view::ShowSel $t
}

# Selects the rows of blocks after a render.
proc ol::edit::select_ids {t ids near} {
    upvar #0 ::ol::view::V V
    set sel {}
    foreach id $ids {
        set r [ol::view::FindRow $t $id $near]
        if {$r ne ""} {lappend sel $r}
    }
    set V($t,sel) [lsort -integer -unique $sel]
    if {[llength $V($t,sel)]} {
        set V($t,anchor) [lindex $V($t,sel) 0]
        set V($t,head) [lindex $V($t,sel) end]
        $t see m[lindex $V($t,sel) 0]
    }
    ol::view::ShowSel $t
}

# ---- Keys of the editor --------------------------------------------------

# Each key proc gives 1 when it handled the key.

proc ol::edit::key_return {t} {
    upvar #0 ::ol::view::V V ::ol::view::RX RX
    if {[ol::popup::open $t]} {ol::popup::choose $t; return 1}
    set id $V($t,eid)
    set r $V($t,erow)
    set before [$t get es insert]
    set after [$t get insert ee]
    # Enter in a code block gives a new line.
    set fences [regexp -all {```} $before]
    if {$fences % 2 == 1 || [regexp -nocase {#\+BEGIN_[A-Z]+(?!.*#\+END_)} $before]} {
        $t insert insert \n
        EditTags $t
        Later $t
        return 1
    }
    if {[ol::graph::kind $id] ne "block"} {
        $t insert insert \n
        EditTags $t
        Later $t
        return 1
    }
    if {$before eq "" && $after eq "" && [ol::graph::level $id] > 1 \
        && [ol::outline::next_sibling $id] eq "" && ![dict get $RX($t,$r) kids]} {
        tx $t {ol::outline::outdent [list $id]}
        focus_block $t $id 0 $r
        return 1
    }
    set kids [dict get $RX($t,$r) kids]
    set coll [dict get $RX($t,$r) coll]
    set zoomroot [expr {[lindex $V($t,spec) 0] eq "block" && [lindex $V($t,spec) 1] eq $id}]
    if {$before eq "" && $after ne "" && !$zoomroot} {
        tx $t {set new [ol::outline::insert $id before ""]}
        focus_block $t $id 0 [expr {$r + 1}]
        return 1
    }
    # The properties stay with the first block.
    set tail ""
    if {[regexp {^(.*?)((?:\n[^\s:\n]+:: [^\n]*)+)$} $after -> a props] && [ol::graph::format_of $id] ne "org"} {
        set after $a
        set tail $props
    }
    set where [expr {(($kids && !$coll) || $zoomroot) ? "child" : "after"}]
    set hidden $V($t,ehidden)
    tx $t {
        ol::graph::set_content $id [ol::block::join_hidden $before$tail $hidden]
        set new [ol::outline::insert $id $where $after]
    }
    focus_block $t $new 0 [expr {$r + 1}]
    return 1
}

proc ol::edit::key_newline {t} {
    $t insert insert \n
    EditTags $t
    Later $t
    $t see insert
    return 1
}

proc ol::edit::key_tab {t dir} {
    upvar #0 ::ol::view::V V
    if {[ol::popup::open $t]} {ol::popup::choose $t; return 1}
    set id $V($t,eid)
    set r $V($t,erow)
    set off [$t count -chars es insert]
    if {[ol::graph::kind $id] ne "block"} {return 1}
    tx $t {
        if {$dir > 0} {ol::outline::indent [list $id]} else {ol::outline::outdent [list $id]}
    }
    focus_block $t $id $off $r
    return 1
}

proc ol::edit::key_move {t dir} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    set r $V($t,erow)
    set off [$t count -chars es insert]
    tx $t {ol::outline::move [list $id] $dir}
    focus_block $t $id $off $r
    return 1
}

proc ol::edit::HasSel {t} {
    return [expr {[llength [$t tag ranges sel]] > 0}]
}

proc ol::edit::key_backspace {t} {
    upvar #0 ::ol::view::V V ::ol::view::RID RID
    if {[HasSel $t] || [$t compare insert > es]} {return 0}
    set id $V($t,eid)
    set r $V($t,erow)
    if {[ol::graph::kind $id] ne "block"} {return 1}
    set pr [NextRow $t $r -1]
    if {$pr eq ""} {return 1}
    set pid $RID($t,$pr)
    if {[ol::graph::file_of $pid] ne [ol::graph::file_of $id] || $pid eq $id} {return 1}
    set text [$t get es ee]
    set pc [ol::graph::content $pid]
    # The text goes before the properties of the block above.
    set props ""
    if {[ol::graph::format_of $pid] ne "org" && [regexp {^(.*?)((?:\n[^\s:\n]+:: [^\n]*)+)$} $pc -> a p]} {
        set pc $a
        set props $p
    }
    tx $t {
        ol::graph::set_content $id ""
        ol::graph::set_content $pid $pc$text$props
        ol::graph::remove_blocks [list $id]
        ol::outline::normalize [ol::graph::file_of $pid]
    }
    focus_block $t $pid [string length $pc] $pr
    return 1
}

proc ol::edit::key_delete {t} {
    upvar #0 ::ol::view::V V ::ol::view::RID RID
    if {[HasSel $t] || [$t compare insert < ee]} {return 0}
    set id $V($t,eid)
    set r $V($t,erow)
    set nr [NextRow $t $r 1]
    if {$nr eq ""} {return 1}
    set nid $RID($t,$nr)
    if {[ol::graph::file_of $nid] ne [ol::graph::file_of $id] || $nid eq $id} {return 1}
    if {[ol::graph::kind $nid] ne "block"} {return 1}
    set text [$t get es ee]
    set nc [ol::graph::content $nid]
    set hidden $V($t,ehidden)
    set nc [lindex [ol::block::split_hidden $nc [ol::graph::format_of $nid]] 0]
    tx $t {
        ol::graph::set_content $id [ol::block::join_hidden $text$nc $hidden]
        ol::graph::remove_blocks [list $nid]
        ol::outline::normalize [ol::graph::file_of $id]
    }
    focus_block $t $id [string length $text] $r
    return 1
}

# Moves the caret to the row above or below, at the edge of the block.
proc ol::edit::key_updown {t dir shift} {
    upvar #0 ::ol::view::V V
    if {[ol::popup::open $t]} {ol::popup::move $t $dir; return 1}
    set r $V($t,erow)
    if {$dir < 0} {
        set edge [$t compare "insert display linestart" <= "es display linestart"]
    } else {
        set edge [$t compare "insert display lineend" >= "ee display lineend"]
    }
    if {!$edge} {return 0}
    if {$shift} {
        stop $t
        set V($t,anchor) $r
        set V($t,head) $r
        select_range $t $r $r
        return [nav_updown $t $dir 1]
    }
    set nr [NextRow $t $r $dir]
    if {$nr eq ""} {return 1}
    set bb [$t bbox insert]
    set x [lindex $bb 0]
    start $t $nr [expr {$dir < 0 ? "end" : 0}]
    if {$x ne ""} {
        # Keep the column of the caret.
        if {$dir < 0} {set line [$t dlineinfo ee]} else {set line [$t dlineinfo es]}
        if {[llength $line]} {
            set y [expr {[lindex $line 1] + [lindex $line 3] / 2}]
            set idx [$t index @$x,$y]
            if {[$t compare $idx >= es] && [$t compare $idx <= ee]} {$t mark set insert $idx}
        }
    }
    return 1
}

proc ol::edit::key_leftright {t dir} {
    upvar #0 ::ol::view::V V
    if {[HasSel $t]} {return 0}
    set r $V($t,erow)
    if {$dir < 0 && [$t compare insert <= es]} {
        set nr [NextRow $t $r -1]
        if {$nr ne ""} {start $t $nr end}
        return 1
    }
    if {$dir > 0 && [$t compare insert >= ee]} {
        set nr [NextRow $t $r 1]
        if {$nr ne ""} {start $t $nr 0}
        return 1
    }
    return 0
}

proc ol::edit::key_escape {t} {
    upvar #0 ::ol::view::V V
    if {[ol::popup::open $t]} {ol::popup::close $t; return 1}
    set id $V($t,eid)
    set r $V($t,erow)
    stop $t
    select_ids $t [list $id] $r
    return 1
}

# Wraps the selection, or the caret, in a pair of markers.
proc ol::edit::wrap {t left {right ""}} {
    if {$right eq ""} {set right $left}
    if {[HasSel $t]} {
        lassign [$t tag ranges sel] a b
        $t insert $b $right
        $t insert $a $left
        $t tag remove sel 1.0 end
    } else {
        $t insert insert $left$right
        $t mark set insert "insert - [string length $right] chars"
    }
    EditTags $t
    Later $t
}

# Inserts text at the caret. back moves the caret back by a count.
proc ol::edit::ins {t text {back 0}} {
    upvar #0 ::ol::view::V V
    if {$V($t,erow) eq ""} return
    if {[HasSel $t]} {
        lassign [$t tag ranges sel] a b
        $t delete $a $b
    }
    $t insert insert $text
    if {$back} {$t mark set insert "insert - $back chars"}
    EditTags $t
    Later $t
    $t see insert
}

# Replaces the text of the editor. The caret keeps its distance to the end.
proc ol::edit::replace_text {t text} {
    set tail [$t count -chars insert ee]
    $t delete es ee
    $t insert es $text
    set len [string length $text]
    set off [expr {$len - $tail}]
    if {$off < 0} {set off 0}
    $t mark set insert "es + $off chars"
    EditTags $t
    Later $t
}

proc ol::edit::set_marker {t marker} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    replace_text $t [ol::block::setmarker [$t get es ee] [ol::graph::format_of $id] $marker]
}

proc ol::edit::cycle_marker {t} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    set fmt [ol::graph::format_of $id]
    set text [$t get es ee]
    set m [dict get [ol::block::analyze $text $fmt] marker]
    replace_text $t [ol::block::setmarker $text $fmt [ol::block::cyclemarker $m [ol::graph::config workflow]]]
    return 1
}

proc ol::edit::set_priority {t p} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    set text [$t get es ee]
    set fmt [ol::graph::format_of $id]
    set a [ol::block::analyze $text $fmt]
    set marker [dict get $a marker]
    set bare [ol::block::setmarker $text $fmt ""]
    regsub {^((?:#{1,6} )?)\[#[ABC]\] ?} $bare {\1} bare
    if {[regexp {^(#{1,6} )(.*)$} $bare -> h rest] && $fmt ne "org"} {
        set bare "$h\[#$p\] $rest"
    } else {
        set bare "\[#$p\] $bare"
    }
    replace_text $t [ol::block::setmarker $bare $fmt $marker]
}

proc ol::edit::set_heading {t n} {
    upvar #0 ::ol::view::V V
    set text [$t get es ee]
    regsub {^#{1,6} } $text "" text
    if {$n > 0} {set text "[string repeat # $n] $text"}
    replace_text $t $text
}

proc ol::edit::select_all {t} {
    upvar #0 ::ol::view::V V
    if {[HasSel $t] && [$t compare sel.first == es] && [$t compare sel.last == ee]} {
        # The second press selects each block of the view.
        stop $t
        select_range $t 1 $V($t,n)
        return 1
    }
    $t tag remove sel 1.0 end
    $t tag add sel es ee
    $t mark set insert ee
    return 1
}

proc ol::edit::delete_word {t} {
    set a [$t index "insert - 1 chars wordstart"]
    if {[$t compare $a < es]} {set a es}
    if {[$t compare insert > es]} {$t delete $a insert}
    Later $t
    return 1
}

# Runs after the text widget handled a key or the pointer.
proc ol::edit::post {t key char} {
    upvar #0 ::ol::view::V V
    if {$V($t,erow) eq ""} return
    Clamp $t
    if {$char ne "" && [string is print -strict $char]} {
        Typed $t $char
    }
    EditTags $t
    ol::popup::update $t
    Later $t
}

# Keeps the caret and the selection inside the block of the editor.
proc ol::edit::Clamp {t} {
    upvar #0 ::ol::view::V V
    if {$V($t,erow) eq ""} return
    if {[$t compare insert < es]} {$t mark set insert es}
    if {[$t compare insert > ee]} {$t mark set insert ee}
    if {[HasSel $t]} {
        if {[$t compare sel.first < es]} {$t tag remove sel sel.first es}
        if {[HasSel $t] && [$t compare sel.last > ee]} {$t tag remove sel ee sel.last}
    }
}

# Handles a typed character: pairs of brackets, and the popups.
proc ol::edit::Typed {t char} {
    set before [$t get "insert - 2 chars" insert]
    set next [$t get insert "insert + 1 chars"]
    switch -- $char {
        "\[" {
            $t insert insert "\]"
            $t mark set insert "insert - 1 chars"
            if {$before eq "\[\["} {ol::popup::show $t page 0}
        }
        "(" {
            $t insert insert ")"
            $t mark set insert "insert - 1 chars"
            if {$before eq "(("} {ol::popup::show $t block 0}
        }
        "\{" {
            $t insert insert "\}"
            $t mark set insert "insert - 1 chars"
        }
        "\]" - ")" - "\}" {
            # A closing bracket over its own pair types over it.
            if {$next eq $char} {$t delete insert}
        }
        "/" {
            ol::popup::show $t slash 1
        }
        "<" {
            ol::popup::show $t angle 1
        }
        "#" {
            set prev [$t get "insert - 2 chars" "insert - 1 chars"]
            if {[$t compare "insert - 1 chars" == es] || [string is space $prev]} {
                ol::popup::show $t tag 1
            }
        }
    }
}

proc ol::edit::undo {t} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    set was $V($t,erow)
    stop $t
    set res [ol::graph::undo]
    AfterUndo $t $res $id $was
    return 1
}

proc ol::edit::redo {t} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    set was $V($t,erow)
    stop $t
    set res [ol::graph::redo]
    AfterUndo $t $res $id $was
    return 1
}

proc ol::edit::AfterUndo {t res id was} {
    if {$res eq ""} {
        if {$was ne "" && [ol::graph::alive $id]} {focus_block $t $id end $was}
        return
    }
    set meta [lindex $res 1]
    if {[dict exists $meta id] && [ol::graph::alive [dict get $meta id]]} {
        set v $t
        if {[dict exists $meta view] && [winfo exists [dict get $meta view]]} {set v [dict get $meta view]}
        set near [expr {$was eq "" ? 1 : $was}]
        focus_block $v [dict get $meta id] [dict get $meta off] $near
    } elseif {$was ne "" && [ol::graph::alive $id]} {
        focus_block $t $id end $was
    }
}

# ---- Clipboard -----------------------------------------------------------

# Gives the Markdown text of blocks with their descendants.
proc ol::edit::blocks_text {ids} {
    set out {}
    foreach root [ol::outline::roots $ids] {
        set base [ol::graph::level $root]
        foreach id [ol::graph::subtree $root] {
            lappend out [ol::fmt::blocksrc md block [expr {[ol::graph::level $id] - $base + 1}] [ol::graph::content $id] "\t"]
        }
    }
    return [join $out \n]
}

proc ol::edit::copy_blocks {t} {
    set ids [SelIds $t]
    if {![llength $ids]} return
    clipboard clear
    clipboard append [blocks_text $ids]
}

# Pastes text as blocks after a block. Gives the new ids.
proc ol::edit::paste_blocks {target text} {
    set r [ol::fmt::parse $text md]
    set new {}
    set last $target
    set base ""
    set tl [ol::graph::level $target]
    set f [ol::graph::file_of $target]
    foreach chunk [dict get $r chunks] {
        lassign $chunk kind level src content
        if {$kind eq "head"} continue
        if {$kind eq "pre"} {
            # Text with no bullet gives one block for each paragraph.
            foreach para [split [string map [list "\n\n" \x01] $content] \x01] {
                set para [string trim $para]
                if {$para eq ""} continue
                set order [ol::graph::order $f]
                set at [expr {[lsearch -exact $order $last] + [llength [ol::graph::subtree $last]]}]
                if {$last ne $target} {set at [expr {[lsearch -exact $order $last] + 1}]}
                set last [ol::graph::new_block $f $at $tl $para]
                lappend new $last
            }
            continue
        }
        if {$base eq ""} {set base $level}
        set lv [expr {$tl + $level - $base}]
        if {$lv < 1} {set lv 1}
        set order [ol::graph::order $f]
        if {$last eq $target} {
            set at [expr {[lsearch -exact $order $last] + [llength [ol::graph::subtree $last]]}]
        } else {
            set at [expr {[lsearch -exact $order $last] + 1}]
        }
        set last [ol::graph::new_block $f $at $lv $content]
        lappend new $last
    }
    ol::outline::normalize $f
    return $new
}

proc ol::edit::paste {t} {
    upvar #0 ::ol::view::V V
    if {[catch {clipboard get} text] || $text eq ""} {return 1}
    set text [string map [list \r\n \n \r \n] $text]
    if {$V($t,erow) ne ""} {
        set id $V($t,eid)
        set r $V($t,erow)
        set multi [regexp -line {^\s*- } $text]
        if {!$multi || [ol::graph::kind $id] ne "block"} {
            ins $t [string trimright $text \n]
            return 1
        }
        set cur [$t get es ee]
        tx $t {
            set new [paste_blocks $id $text]
            if {$cur eq "" && [llength $new]} {
                # The paste replaces an empty block.
                ol::graph::remove_blocks [list $id]
                ol::outline::normalize [ol::graph::file_of [lindex $new 0]]
            }
        }
        if {[llength $new]} {focus_block $t [lindex $new end] end $r}
        return 1
    }
    set ids [SelIds $t]
    if {![llength $ids]} {return 1}
    set target [lindex [ol::outline::roots $ids] end]
    ol::graph::begin
    set new [paste_blocks $target $text]
    ol::graph::commit
    select_ids $t $new [lindex $V($t,sel) end]
    return 1
}

# ---- Keys of the block selection -----------------------------------------

proc ol::edit::nav_updown {t dir shift} {
    upvar #0 ::ol::view::V V
    if {![llength $V($t,sel)]} {
        set r [NextRow $t [expr {$dir > 0 ? 0 : $V($t,n) + 1}] $dir]
        if {$r eq ""} {return 1}
        set V($t,anchor) $r
        set V($t,head) $r
        select_range $t $r $r
        $t see m$r
        return 1
    }
    if {![info exists V($t,head)] || $V($t,head) eq ""} {set V($t,head) [lindex $V($t,sel) end]}
    set r [NextRow $t $V($t,head) $dir]
    if {$r eq ""} {return 1}
    set V($t,head) $r
    if {!$shift} {set V($t,anchor) $r}
    select_range $t $V($t,anchor) $r
    $t see m$r
    return 1
}

proc ol::edit::nav_return {t} {
    upvar #0 ::ol::view::V V
    if {![llength $V($t,sel)]} {return 1}
    start $t [lindex $V($t,sel) 0] end
    return 1
}

proc ol::edit::nav_delete {t} {
    upvar #0 ::ol::view::V V
    set ids [SelIds $t]
    if {![llength $ids]} {return 1}
    set r [lindex $V($t,sel) 0]
    set pr [NextRow $t $r -1]
    ol::graph::begin
    foreach {f group} [GroupByFile $ids] {ol::outline::delete $group}
    ol::graph::commit [list view $t]
    set V($t,sel) {}
    if {$pr ne ""} {select_range $t $pr $pr; set V($t,anchor) $pr; set V($t,head) $pr}
    ol::view::ShowSel $t
    return 1
}

proc ol::edit::GroupByFile {ids} {
    set d [dict create]
    foreach id $ids {dict lappend d [ol::graph::file_of $id] $id}
    return $d
}

proc ol::edit::nav_op {t op} {
    upvar #0 ::ol::view::V V
    set ids [SelIds $t]
    if {![llength $ids]} {return 1}
    set near [lindex $V($t,sel) 0]
    ol::graph::begin
    foreach {f group} [GroupByFile $ids] {
        switch -- $op {
            indent {ol::outline::indent $group}
            outdent {ol::outline::outdent $group}
            up {ol::outline::move $group -1}
            down {ol::outline::move $group 1}
        }
    }
    ol::graph::commit [list view $t]
    select_ids $t $ids $near
    return 1
}

proc ol::edit::nav_cut {t} {
    copy_blocks $t
    return [nav_delete $t]
}

proc ol::edit::nav_escape {t} {
    upvar #0 ::ol::view::V V
    set V($t,sel) {}
    ol::view::ShowSel $t
    return 1
}

proc ol::edit::nav_undo {t redo} {
    set res [expr {$redo ? [ol::graph::redo] : [ol::graph::undo]}]
    AfterUndo $t $res "" ""
    return 1
}

# ---- Pointer -------------------------------------------------------------

proc ol::edit::click {t x y shift} {
    upvar #0 ::ol::view::V V ::ol::view::RK RK
    variable drag
    focus $t
    set idx [$t index @$x,$y]
    if {[ol::popup::open $t]} {ol::popup::close $t}
    lassign [ol::view::ActionAt $t $idx] r action
    set drag ""
    if {$r eq ""} {return 1}
    if {$V($t,erow) ne "" && $r == $V($t,erow) && $action eq "" \
        && [$t compare $idx >= es] && [$t compare $idx <= ee]} {
        set drag [list $t $r]
        return 0
    }
    if {$action ne ""} {
        do_action $t $r $action $shift
        return 1
    }
    if {$shift && $V($t,anchor) ne "" && $RK($t,$r) eq "block"} {
        set a $V($t,anchor)
        stop $t
        set V($t,anchor) $a
        set V($t,head) $r
        select_range $t $a $r
        return 1
    }
    if {$RK($t,$r) eq "block"} {
        start $t $r [list xy $x $y]
        if {$V($t,erow) ne ""} {set drag [list $t $V($t,erow)]}
        return 1
    }
    stop $t
    nav_escape $t
    return 1
}

proc ol::edit::drag {t x y} {
    upvar #0 ::ol::view::V V ::ol::view::RK RK
    variable drag
    if {$drag eq "" || [lindex $drag 0] ne $t} {return 1}
    set r [ol::view::RowAt $t [$t index @$x,$y]]
    if {$r eq ""} {return 1}
    set a [lindex $drag 1]
    if {$V($t,erow) ne ""} {
        if {$r == $V($t,erow)} {return 0}
        stop $t
        set V($t,anchor) $a
    }
    set V($t,head) $r
    select_range $t $a $r
    return 1
}

proc ol::edit::motion {t x y} {
    set tags [$t tag names @$x,$y]
    if {"act" in $tags} {
        if {[$t cget -cursor] ne "hand2"} {$t configure -cursor hand2}
    } else {
        if {[$t cget -cursor] ne "xterm"} {$t configure -cursor xterm}
    }
}

# Runs the action of a click.
proc ol::edit::do_action {t r action shift} {
    upvar #0 ::ol::view::V V ::ol::view::RID RID ::ol::view::RX RX
    set id $RID($t,$r)
    switch -- [lindex $action 0] {
        page {
            stop $t
            Nav $t [list page [ol::graph::resolve [lindex $action 1]]] $shift
        }
        block {
            stop $t
            Nav $t [list block [lindex $action 1]] $shift
        }
        zoom {
            stop $t
            Nav $t [list block $id] $shift
        }
        url {
            ol::app::open_url [lindex $action 1]
        }
        toggle {
            stop $t
            set coll [dict get $RX($t,$r) coll]
            ol::graph::begin
            ol::outline::collapse $id [expr {!$coll}]
            ol::graph::commit [list view $t]
        }
        check {
            stop $t
            set m [dict get [ol::graph::meta $id] marker]
            set todo [expr {[ol::graph::config workflow] eq "todo" ? "TODO" : "LATER"}]
            set next [expr {$m eq "DONE" ? $todo : "DONE"}]
            ol::graph::begin
            ol::graph::set_content $id [ol::block::setmarker [ol::graph::content $id] [ol::graph::format_of $id] $next]
            ol::graph::commit [list view $t]
        }
        unlinked {
            stop $t
            set V($t,unlinked) [expr {!$V($t,unlinked)}]
            ol::view::Render $t
        }
        more {
            stop $t
            if {[lindex $action 1] eq "journals"} {incr V($t,journals) 7} else {incr V($t,limit) 300}
            ol::view::Render $t
        }
        close {
            ol::app::sidebar_close [lindex $action 1]
        }
    }
}

proc ol::edit::Nav {t spec shift} {
    upvar #0 ::ol::view::V V
    if {$V($t,onnav) ne ""} {
        uplevel #0 [linsert $V($t,onnav) end $spec $shift]
    } else {
        ol::view::show $t $spec
    }
}

# ---- Bindings ------------------------------------------------------------

proc ol::edit::bindings {} {
    bind OlMouse <Button-1> {if {[ol::edit::click %W %x %y 0]} break}
    bind OlMouse <Shift-Button-1> {if {[ol::edit::click %W %x %y 1]} break}
    bind OlMouse <Control-Button-1> {if {[ol::edit::click %W %x %y 1]} break}
    bind OlMouse <B1-Motion> {if {[ol::edit::drag %W %x %y]} break}
    bind OlMouse <Motion> {ol::edit::motion %W %x %y}
    bind OlMouse <Double-Button-1> {if {[ol::edit::click %W %x %y 0]} break}
    bind OlMouse <Triple-Button-1> {if {[ol::edit::click %W %x %y 0]} break}
    bind OlMouse <Button-3> {ol::app::context_menu %W %x %y %X %Y; break}
    bind OlMouse <Button-2> {break}
    bind OlWheel <MouseWheel> [bind Text <MouseWheel>]
    bind OlWheel <Shift-MouseWheel> [bind Text <Shift-MouseWheel>]

    bind OlEdit <Return> {if {[ol::edit::key_return %W]} break}
    bind OlEdit <KP_Enter> {if {[ol::edit::key_return %W]} break}
    bind OlEdit <Shift-Return> {if {[ol::edit::key_newline %W]} break}
    bind OlEdit <Control-Return> {if {[ol::edit::cycle_marker %W]} break}
    bind OlEdit <Tab> {if {[ol::edit::key_tab %W 1]} break}
    bind OlEdit <Shift-Tab> {if {[ol::edit::key_tab %W -1]} break}
    bind OlEdit <ISO_Left_Tab> {if {[ol::edit::key_tab %W -1]} break}
    bind OlEdit <BackSpace> {if {[ol::edit::key_backspace %W]} break}
    bind OlEdit <Delete> {if {[ol::edit::key_delete %W]} break}
    bind OlEdit <Up> {if {[ol::edit::key_updown %W -1 0]} break}
    bind OlEdit <Down> {if {[ol::edit::key_updown %W 1 0]} break}
    bind OlEdit <Shift-Up> {if {[ol::edit::key_updown %W -1 1]} break}
    bind OlEdit <Shift-Down> {if {[ol::edit::key_updown %W 1 1]} break}
    bind OlEdit <Left> {if {[ol::edit::key_leftright %W -1]} break}
    bind OlEdit <Right> {if {[ol::edit::key_leftright %W 1]} break}
    bind OlEdit <Escape> {if {[ol::edit::key_escape %W]} break}
    bind OlEdit <Alt-Shift-Up> {ol::edit::key_move %W -1; break}
    bind OlEdit <Alt-Shift-Down> {ol::edit::key_move %W 1; break}
    bind OlEdit <Alt-Right> {ol::edit::do_action %W $::ol::view::V(%W,erow) zoom 0; break}
    bind OlEdit <Alt-Left> {ol::app::zoom_out %W; break}
    bind OlEdit <Control-Up> {ol::edit::collapse_key %W 1; break}
    bind OlEdit <Control-Down> {ol::edit::collapse_key %W 0; break}
    bind OlEdit <<Paste>> {ol::edit::paste %W; break}
    bind OlEdit <Control-v> {ol::edit::paste %W; break}
    bind OlEdit <Control-z> {ol::edit::undo %W; break}
    bind OlEdit <Control-y> {ol::edit::redo %W; break}
    bind OlEdit <Control-Z> {ol::edit::redo %W; break}
    bind OlEdit <Control-a> {ol::edit::select_all %W; break}
    bind OlEdit <Control-b> {ol::edit::wrap %W **; break}
    bind OlEdit <Control-i> {ol::edit::wrap %W *; break}
    bind OlEdit <Control-H> {ol::edit::wrap %W ==; break}
    bind OlEdit <Control-S> {ol::edit::wrap %W ~~; break}
    bind OlEdit <Control-l> {ol::edit::wrap %W {[} {]()}; break}
    bind OlEdit <Control-BackSpace> {ol::edit::delete_word %W; break}
    bind OlEdit <Control-d> {break}
    bind OlEdit <Control-h> {break}
    bind OlEdit <Control-o> {break}
    bind OlEdit <Control-t> {break}
    bind OlEdit <Control-slash> {break}
    bind OlEdit <Alt-BackSpace> {ol::edit::delete_word %W; break}
    bind OlEdit <Alt-d> {break}
    # Control-k searches. The text widget has it as "delete to the line end".
    bind OlEdit <Control-k> {ol::app::search_open; break}
    bind OlPost <Key> {ol::edit::post %W %K %A}
    bind OlPost <ButtonRelease-1> {ol::edit::Clamp %W}
    bind OlPost <B1-Motion> {ol::edit::Clamp %W}
    bind OlPost <<Cut>> {ol::edit::post %W x {}}

    bind OlNav <Up> {ol::edit::nav_updown %W -1 0; break}
    bind OlNav <Down> {ol::edit::nav_updown %W 1 0; break}
    bind OlNav <Shift-Up> {ol::edit::nav_updown %W -1 1; break}
    bind OlNav <Shift-Down> {ol::edit::nav_updown %W 1 1; break}
    bind OlNav <Return> {ol::edit::nav_return %W; break}
    bind OlNav <BackSpace> {ol::edit::nav_delete %W; break}
    bind OlNav <Delete> {ol::edit::nav_delete %W; break}
    bind OlNav <Tab> {ol::edit::nav_op %W indent; break}
    bind OlNav <Shift-Tab> {ol::edit::nav_op %W outdent; break}
    bind OlNav <ISO_Left_Tab> {ol::edit::nav_op %W outdent; break}
    bind OlNav <Alt-Shift-Up> {ol::edit::nav_op %W up; break}
    bind OlNav <Alt-Shift-Down> {ol::edit::nav_op %W down; break}
    bind OlNav <Control-c> {ol::edit::copy_blocks %W; break}
    bind OlNav <Control-x> {ol::edit::nav_cut %W; break}
    bind OlNav <Control-v> {ol::edit::paste %W; break}
    bind OlNav <Control-a> {ol::edit::select_range %W 1 $::ol::view::V(%W,n); break}
    bind OlNav <Control-z> {ol::edit::nav_undo %W 0; break}
    bind OlNav <Control-y> {ol::edit::nav_undo %W 1; break}
    bind OlNav <Control-Z> {ol::edit::nav_undo %W 1; break}
    bind OlNav <Escape> {ol::edit::nav_escape %W; break}
    bind OlNav <Control-k> {ol::app::search_open; break}
    bind OlNav <Prior> {%W yview scroll -1 pages; break}
    bind OlNav <Next> {%W yview scroll 1 pages; break}
    bind OlNav <Home> {%W yview moveto 0; break}
    bind OlNav <End> {%W yview moveto 1; break}
}

proc ol::edit::collapse_key {t on} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    set r $V($t,erow)
    set off [$t count -chars es insert]
    tx $t {ol::outline::collapse $id $on}
    focus_block $t $id $off $r
}
