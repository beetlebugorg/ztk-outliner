# Outliner: the popup list of the editor: the slash commands, the page
# names after [[ and #, the block search after ((, and the templates.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The commands and their names follow src/main/frontend/commands.cljs of
# Logseq.

namespace eval ol::popup {
    variable P
    array set P {}
    variable commands {}    ;# {label script}: the script gets the view
    variable angle {Quote Src Query Note Tip Important Caution Warning Example Center Comment Verse}
}

# Adds a slash command. The script runs with the path of the view appended.
proc ol::popup::add_command {label script} {
    variable commands
    set out {}
    foreach {l s} $commands {
        if {$l ne $label} {lappend out $l $s}
    }
    lappend out $label $script
    set commands $out
}

proc ol::popup::remove_command {label} {
    variable commands
    set out {}
    foreach {l s} $commands {
        if {$l ne $label} {lappend out $l $s}
    }
    set commands $out
}

proc ol::popup::open {t} {
    variable P
    return [expr {[info exists P($t,type)] && $P($t,type) ne ""}]
}

# Shows the popup. trig is the count of trigger characters before the caret.
proc ol::popup::show {t type trig} {
    variable P
    set P($t,type) $type
    set P($t,trig) $trig
    $t mark set ps "insert - $trig chars"
    $t mark gravity ps left
    if {![winfo exists $t.pop]} {
        frame $t.pop
        ztk::class $t.pop add pop
        label $t.pop.h -anchor w
        ztk::class $t.pop.h add pophead
        listbox $t.pop.l -height 8 -width 40 -exportselection 0 -activestyle none \
            -highlightthickness 0 -borderwidth 0 -takefocus 0
        pack $t.pop.h -fill x
        pack $t.pop.l -fill both -expand 1 -padx 4 -pady 4
        bind $t.pop.l <ButtonRelease-1> [list ol::popup::Click $t %y]
    }
    update $t
}

proc ol::popup::Click {t y} {
    set i [$t.pop.l nearest $y]
    $t.pop.l selection clear 0 end
    $t.pop.l selection set $i
    choose $t
    focus $t
}

proc ol::popup::close {t} {
    variable P
    if {![info exists P($t,type)] || $P($t,type) eq ""} return
    set P($t,type) ""
    if {[winfo exists $t.pop]} {place forget $t.pop}
}

# Gives the items of the popup as a list of {label value}.
proc ol::popup::Items {t type f} {
    variable commands
    variable angle
    set fl [string tolower $f]
    set out {}
    switch -- $type {
        slash {
            set a {}
            set b {}
            foreach {label script} $commands {
                set l [string tolower $label]
                if {$fl eq "" || [string match "$fl*" $l]} {
                    lappend a [list $label $script]
                } elseif {[string first $fl $l] >= 0} {
                    lappend b [list $label $script]
                }
            }
            set out [concat $a $b]
        }
        angle {
            foreach name $angle {
                if {$fl eq "" || [string match "$fl*" [string tolower $name]]} {
                    lappend out [list $name $name]
                }
            }
        }
        page - tag {
            set rows {}
            set exact 0
            foreach key [ol::graph::pages] {
                if {$fl ne "" && [string first $fl $key] < 0} continue
                if {$key eq $fl} {set exact 1}
                lappend rows [list [expr {[string match "$fl*" $key] ? 0 : 1}] [string length $key] [ol::graph::pagename $key]]
            }
            foreach r [lrange [lsort -integer -index 0 [lsort -integer -index 1 $rows]] 0 11] {
                lappend out [list [lindex $r 2] [lindex $r 2]]
            }
            if {$f ne "" && !$exact} {lappend out [list "New page: $f" $f]}
        }
        block {
            if {$f ne ""} {
                foreach r [ol::graph::search $f 12] {
                    if {[lindex $r 0] ne "block"} continue
                    set id [lindex $r 1]
                    set title [lindex [split [ol::graph::content $id] \n] 0]
                    if {[string length $title] > 70} {set title "[string range $title 0 67]..."}
                    lappend out [list $title $id]
                }
            }
        }
        template {
            foreach row [ol::graph::templates] {
                lassign $row name id
                if {$fl eq "" || [string first $fl [string tolower $name]] >= 0} {
                    lappend out [list $name $id]
                }
            }
        }
    }
    return $out
}

# Fills the popup from the text between its start and the caret.
proc ol::popup::update {t} {
    variable P
    if {![open $t]} return
    set type $P($t,type)
    if {[$t compare insert < "ps + $P($t,trig) chars"]} {close $t; return}
    set f [$t get "ps + $P($t,trig) chars" insert]
    if {[string first \n $f] >= 0 || [string first "\]\]" $f] >= 0 || [string first "))" $f] >= 0} {
        close $t
        return
    }
    set items [Items $t $type $f]
    if {![llength $items] && $type in {slash angle tag}} {close $t; return}
    if {$type eq "tag" && [string first " " $f] >= 0} {close $t; return}
    set P($t,items) $items
    set lb $t.pop.l
    $lb delete 0 end
    foreach it $items {$lb insert end [lindex $it 0]}
    set n [llength $items]
    $lb configure -height [expr {$n < 1 ? 1 : ($n > 10 ? 10 : $n)}]
    if {$n} {$lb selection set 0}
    $t.pop.h configure -text [dict get {slash Commands angle Blocks page Pages tag Tags block "Search for a block" template Templates} $type]
    set bb [$t bbox insert]
    if {![llength $bb]} return
    lassign $bb x y w h
    set ph [expr {30 + 22 * [$lb cget -height]}]
    set py [expr {$y + $h + 4}]
    if {$py + $ph > [winfo height $t] && $y - $ph - 4 > 0} {set py [expr {$y - $ph - 4}]}
    if {$x + 330 > [winfo width $t]} {set x [expr {[winfo width $t] - 330}]}
    if {$x < 0} {set x 0}
    place $t.pop -x $x -y $py
    raise $t.pop
}

proc ol::popup::move {t dir} {
    set lb $t.pop.l
    set n [$lb size]
    if {!$n} return
    set i [lindex [$lb curselection] 0]
    if {$i eq ""} {set i -1}
    set i [expr {($i + $dir + $n) % $n}]
    $lb selection clear 0 end
    $lb selection set $i
    $lb see $i
}

# Runs the selected item of the popup.
proc ol::popup::choose {t} {
    variable P
    set type $P($t,type)
    set i [lindex [$t.pop.l curselection] 0]
    set items $P($t,items)
    if {$i eq "" || $i >= [llength $items]} {close $t; return}
    lassign [lindex $items $i] label value
    set trig $P($t,trig)
    close $t
    switch -- $type {
        slash {
            $t delete ps insert
            uplevel #0 [linsert $value end $t]
        }
        angle {
            $t delete ps insert
            set u [string toupper $value]
            ol::edit::ins $t "#+BEGIN_$u\n\n#+END_$u" [expr {[string length $u] + 7}]
        }
        page {
            $t delete ps insert
            $t insert insert $value
            if {[$t get insert "insert + 2 chars"] eq "\]\]"} {
                $t mark set insert "insert + 2 chars"
            } else {
                $t insert insert "\]\]"
            }
        }
        tag {
            $t delete "ps + 1 chars" insert
            if {[regexp {\s} $value]} {set value "\[\[$value\]\]"}
            $t insert insert "$value "
        }
        block {
            set u [ol::graph::ensure_uuid $value]
            $t delete ps insert
            $t insert insert $u
            if {[$t get insert "insert + 2 chars"] eq "))"} {
                $t mark set insert "insert + 2 chars"
            } else {
                $t insert insert "))"
            }
        }
        template {
            $t delete ps insert
            ol::popup::insert_template $t $value
            return
        }
    }
    ol::edit::EditTags $t
    ol::edit::Later $t
}

# Gives the text of a template with its variables replaced.
proc ol::popup::template_text {id page} {
    set props [dict get [ol::graph::meta $id] props]
    set parent 1
    if {[dict exists $props template-including-parent] && [dict get $props template-including-parent] eq "false"} {set parent 0}
    set fmt [ol::graph::format_of $id]
    set ids [ol::graph::subtree $id]
    set base [ol::graph::level $id]
    if {!$parent} {
        set ids [lrange $ids 1 end]
        incr base
    }
    set out {}
    foreach b $ids {
        set c [ol::graph::content $b]
        if {$b eq $id} {
            set c [ol::block::setprop $c $fmt template ""]
            set c [ol::block::setprop $c $fmt template-including-parent ""]
        }
        set c [ol::block::setprop $c $fmt id ""]
        set today [ol::date::today]
        set map [list "<% today %>" "\[\[[ol::graph::journalname $today]\]\]" \
            "<% yesterday %>" "\[\[[ol::graph::journalname [ol::date::add $today -1]]\]\]" \
            "<% tomorrow %>" "\[\[[ol::graph::journalname [ol::date::add $today 1]]\]\]" \
            "<% current page %>" "\[\[[ol::graph::pagename $page]\]\]" \
            "<% time %>" [ol::popup::now]]
        set c [string map $map $c]
        lappend out [ol::fmt::blocksrc md block [expr {[ol::graph::level $b] - $base + 1}] $c "\t"]
    }
    return [join $out \n]
}

proc ol::popup::now {} {
    if {[llength [info commands ::clock]]} {return [clock format [clock seconds] -format %H:%M]}
    return ""
}

proc ol::popup::insert_template {t id} {
    upvar #0 ::ol::view::V V
    set cur $V($t,eid)
    set r $V($t,erow)
    set text [template_text $id [ol::graph::page_of $cur]]
    if {$text eq ""} return
    set empty [expr {[$t get es ee] eq ""}]
    ol::edit::tx $t {
        set new [ol::edit::paste_blocks $cur $text]
        if {$empty && [llength $new]} {
            ol::graph::remove_blocks [list $cur]
            ol::outline::normalize [ol::graph::file_of [lindex $new 0]]
        }
    }
    if {[llength $new]} {ol::edit::focus_block $t [lindex $new 0] end $r}
}

# ---- The slash commands --------------------------------------------------

proc ol::popup::Date {t delta} {
    ol::edit::ins $t "\[\[[ol::graph::journalname [ol::date::add [ol::date::today] $delta]]\]\] "
}

proc ol::popup::Stamp {t word} {
    set text [$t get es ee]
    $t mark set insert ee
    ol::edit::ins $t "\n$word: [ol::date::stamp [ol::date::today]]"
}

proc ol::popup::Order {t} {
    upvar #0 ::ol::view::V V
    set id $V($t,eid)
    ol::edit::replace_text $t [ol::block::setprop [$t get es ee] [ol::graph::format_of $id] logseq.order-list-type number]
}

proc ol::popup::builtin {} {
    foreach {label script} {
        "Page reference" {ol::popup::Cmd {ol::edit::ins %t {[[]]} 2; ol::popup::show %t page 0}}
        "Block reference" {ol::popup::Cmd {ol::edit::ins %t {(())} 2; ol::popup::show %t block 0}}
        "Page embed" {ol::popup::Cmd {ol::edit::ins %t {{{embed [[]]}}} 4; ol::popup::show %t page 0}}
        "Block embed" {ol::popup::Cmd {ol::edit::ins %t {{{embed (())}}} 4; ol::popup::show %t block 0}}
        "Link" {ol::popup::Cmd {ol::edit::ins %t {[]()} 3}}
        "Image link" {ol::popup::Cmd {ol::edit::ins %t {![]()} 1}}
        "Template" {ol::popup::Cmd {ol::popup::show %t template 0}}
        "TODO" {ol::popup::Cmd {ol::edit::set_marker %t TODO}}
        "DOING" {ol::popup::Cmd {ol::edit::set_marker %t DOING}}
        "LATER" {ol::popup::Cmd {ol::edit::set_marker %t LATER}}
        "NOW" {ol::popup::Cmd {ol::edit::set_marker %t NOW}}
        "DONE" {ol::popup::Cmd {ol::edit::set_marker %t DONE}}
        "WAITING" {ol::popup::Cmd {ol::edit::set_marker %t WAITING}}
        "CANCELED" {ol::popup::Cmd {ol::edit::set_marker %t CANCELED}}
        "Priority A" {ol::popup::Cmd {ol::edit::set_priority %t A}}
        "Priority B" {ol::popup::Cmd {ol::edit::set_priority %t B}}
        "Priority C" {ol::popup::Cmd {ol::edit::set_priority %t C}}
        "Deadline" {ol::popup::Cmd {ol::popup::Stamp %t DEADLINE}}
        "Scheduled" {ol::popup::Cmd {ol::popup::Stamp %t SCHEDULED}}
        "Today" {ol::popup::Cmd {ol::popup::Date %t 0}}
        "Tomorrow" {ol::popup::Cmd {ol::popup::Date %t 1}}
        "Yesterday" {ol::popup::Cmd {ol::popup::Date %t -1}}
        "Current time" {ol::popup::Cmd {ol::edit::ins %t [ol::popup::now]}}
        "Query" {ol::popup::Cmd {ol::edit::ins %t {{{query }}} 2}}
        "Advanced query" {ol::popup::Cmd {ol::edit::ins %t "#+BEGIN_QUERY\n{:title \"\"\n :query \[:find (pull ?b \[*\])\n         :where\n         \[?b :block/marker \"TODO\"\]\]}\n#+END_QUERY" 0}}
        "Code block" {ol::popup::Cmd {ol::edit::ins %t "```\n\n```" 4}}
        "Quote" {ol::popup::Cmd {ol::edit::ins %t "#+BEGIN_QUOTE\n\n#+END_QUOTE" 12}}
        "Note" {ol::popup::Cmd {ol::edit::ins %t "#+BEGIN_NOTE\n\n#+END_NOTE" 11}}
        "Tip" {ol::popup::Cmd {ol::edit::ins %t "#+BEGIN_TIP\n\n#+END_TIP" 10}}
        "Warning" {ol::popup::Cmd {ol::edit::ins %t "#+BEGIN_WARNING\n\n#+END_WARNING" 14}}
        "Heading 1" {ol::popup::Cmd {ol::edit::set_heading %t 1}}
        "Heading 2" {ol::popup::Cmd {ol::edit::set_heading %t 2}}
        "Heading 3" {ol::popup::Cmd {ol::edit::set_heading %t 3}}
        "Heading 4" {ol::popup::Cmd {ol::edit::set_heading %t 4}}
        "No heading" {ol::popup::Cmd {ol::edit::set_heading %t 0}}
        "Number list" {ol::popup::Cmd {ol::popup::Order %t}}
        "Bold" {ol::popup::Cmd {ol::edit::wrap %t **}}
        "Italic" {ol::popup::Cmd {ol::edit::wrap %t *}}
        "Strikethrough" {ol::popup::Cmd {ol::edit::wrap %t ~~}}
        "Highlight" {ol::popup::Cmd {ol::edit::wrap %t ==}}
        "Code" {ol::popup::Cmd {ol::edit::wrap %t `}}
        "Horizontal rule" {ol::popup::Cmd {ol::edit::ins %t "\n---\n"}}
    } {
        add_command $label $script
    }
}

# Runs the script of a built-in command for a view.
proc ol::popup::Cmd {script t} {
    uplevel #0 [string map [list %t [list $t]] $script]
}
