# Outliner: a view. One text widget shows the blocks of a page, of the
# journals, or of a list of pages, as rows. The row of the focused block has
# its source text, and each other row has the rendered text.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The parts of a page (the title, the blocks, the linked references, the
# unlinked references) follow src/main/frontend/components/page.cljs and
# block.cljs of Logseq.

namespace eval ol::view {
    variable V          ;# the state of each view: V(path,key)
    variable RK         ;# the kind of a row
    variable RID        ;# the block of a row, or ""
    variable RD         ;# the depth of a row
    variable RA         ;# the actions of a row: {line col0 col1 action}
    variable RL         ;# the source line of each rendered line of a row
    variable RS         ;# the content that the row shows
    variable RX         ;# more data of the row
    variable views {}
    variable perpage 300
    array set V {}
}

proc ol::view::all {} {
    variable views
    set out {}
    foreach t $views {if {[winfo exists $t]} {lappend out $t}}
    set views $out
    return $out
}

# Makes a view in a new text widget.
proc ol::view::create {t args} {
    variable V
    variable views
    text $t -wrap word -borderwidth 0 -highlightthickness 0 -padx 18 -pady 6 \
        -undo 0 -insertwidth 2 -cursor xterm -takefocus 1 {*}$args
    lappend views $t
    set V($t,spec) {none}
    set V($t,erow) ""
    set V($t,eid) ""
    set V($t,sel) {}
    set V($t,anchor) ""
    set V($t,n) 0
    set V($t,specs) {}
    set V($t,journals) 5
    set V($t,unlinked) 0
    set V($t,limit) 300
    set V($t,pop) ""
    set V($t,timer) ""
    set V($t,onnav) ""
    set V($t,nest) 0
    set V($t,ehidden) {}
    set V($t,rawrow) ""
    set V($t,head) ""
    ol::theme::tags $t
    ol::edit::bind_view $t
    return $t
}

# Sets what a view shows. spec is one of:
#   {page KEY}   {journals}   {block ID}   {allpages}
#   {stack {SPEC ...}}        {search QUERY}
proc ol::view::show {t spec} {
    variable V
    ol::edit::stop $t
    set V($t,spec) $spec
    set V($t,sel) {}
    set V($t,journals) 5
    set V($t,unlinked) 0
    set V($t,limit) 300
    Render $t
    $t yview moveto 0
}

proc ol::view::spec {t} {
    variable V
    return $V($t,spec)
}

# ---- Rows ----------------------------------------------------------------

# Gives the rows of a view as a list of {kind id depth extra}.
proc ol::view::BuildRows {t} {
    variable V
    set rows {}
    set V($t,nest) 0
    SpecRows $t rows $V($t,spec) 1
    return $rows
}

proc ol::view::SpecRows {t rowsVar spec top} {
    upvar 1 $rowsVar rows
    variable V
    switch -- [lindex $spec 0] {
        page {
            PageRows $t rows [ol::graph::resolve [lindex $spec 1]] $top 1
        }
        journals {
            set today [ol::graph::lc [ol::graph::journalname [ol::date::today]]]
            set keys [ol::graph::journals]
            if {$today ni $keys} {set keys [linsert $keys 0 $today]}
            set shown [lrange $keys 0 [expr {$V($t,journals) - 1}]]
            foreach key $shown {
                PageRows $t rows $key 0 [expr {$key eq $today}]
                lappend rows [list spacer "" 0 ""]
            }
            if {[llength $keys] > [llength $shown]} {
                lappend rows [list more "" 0 journals]
            }
        }
        block {
            set id [lindex $spec 1]
            if {![ol::graph::alive $id]} {
                lappend rows [list note "" 0 "The block does not exist now."]
                return
            }
            lappend rows [list crumb $id 0 page]
            AddBlocks $t rows [ol::graph::subtree $id] 0 $id {}
            if {$top} {
                set u [dict get [ol::graph::meta $id] uuid]
                if {$u ne ""} {
                    set refs [ol::graph::blockrefs $u]
                    if {[llength $refs]} {
                        lappend rows [list header "" 0 [list text "Block References" count [llength $refs]]]
                        RefRows $t rows $refs
                    }
                }
            }
        }
        stack {
            set i 0
            foreach item [lindex $spec 1] {
                lappend rows [list stackhead "" 0 [list $i $item]]
                SpecRows $t rows $item 0
                lappend rows [list spacer "" 0 ""]
                incr i
            }
            if {$i == 0} {
                lappend rows [list note "" 0 "Shift-click a link to open it here."]
            }
        }
        allpages {
            set keys [lsort -dictionary [ol::graph::pages]]
            lappend rows [list title "" 0 [list text "All pages" count [llength $keys]]]
            foreach key [lrange $keys 0 [expr {$V($t,limit) - 1}]] {
                lappend rows [list pagelink "" 0 $key]
            }
            if {[llength $keys] > $V($t,limit)} {lappend rows [list more "" 0 limit]}
        }
        search {
            set q [lindex $spec 1]
            set res [ol::graph::search $q $V($t,limit)]
            lappend rows [list title "" 0 [list text "Search: $q" count [llength $res]]]
            set ids {}
            foreach r $res {
                if {[lindex $r 0] eq "page"} {
                    lappend rows [list pagelink "" 0 [lindex $r 1]]
                } else {
                    lappend ids [lindex $r 1]
                }
            }
            RefRows $t rows $ids
        }
        query {
            QueryRows $t rows 0 [lindex $spec 1] [lindex $spec 2] ""
        }
        default {
            lappend rows [list note "" 0 ""]
        }
    }
}

# Adds the rows of a page: the title, the blocks, and the references.
proc ol::view::PageRows {t rowsVar key top today} {
    upvar 1 $rowsVar rows
    variable V
    lappend rows [list title "" 0 [list page $key top $top]]
    set ids [ol::graph::blocks $key]
    AddBlocks $t rows $ids 0 "" {}
    set day [ol::graph::journalday $key]
    if {$today && $day == [ol::date::today] && [ol::graph::scanleft] == 0} {
        foreach q [ol::graph::config defaultqueries] {
            QueryRows $t rows 0 adv $q $key
        }
    }
    if {!$top} return
    set bl [ol::graph::backlinks $key]
    if {[llength $bl]} {
        set n 0
        foreach row $bl {incr n [llength [lindex $row 1]]}
        lappend rows [list header "" 0 [list text "Linked References" count $n]]
        foreach row $bl {
            lassign $row page ids
            lappend rows [list sub "" 0 $page]
            foreach root [ol::outline::roots $ids] {
                if {[ol::graph::parent $root] ne ""} {
                    lappend rows [list crumb $root 1 parents]
                }
                AddBlocks $t rows [ol::graph::subtree $root] 1 "" {}
            }
        }
    }
    set name [ol::graph::pagename $key]
    lappend rows [list header "" 0 [list text "Unlinked References" action unlinked open $V($t,unlinked)]]
    if {$V($t,unlinked)} {
        set ids {}
        foreach r [ol::graph::search $name 200] {
            if {[lindex $r 0] ne "block"} continue
            set id [lindex $r 1]
            if {[ol::graph::page_of $id] eq $key} continue
            if {[lsearch -exact [dict get [ol::graph::meta $id] refs] $key] >= 0} continue
            lappend ids $id
        }
        if {[llength $ids]} {RefRows $t rows $ids} else {
            lappend rows [list note "" 1 "No unlinked reference."]
        }
    }
}

# Adds blocks of many pages, with the name of each page above its blocks.
proc ol::view::RefRows {t rowsVar ids} {
    upvar 1 $rowsVar rows
    set bypage [dict create]
    foreach id $ids {dict lappend bypage [ol::graph::page_of $id] $id}
    dict for {page pids} $bypage {
        lappend rows [list sub "" 0 $page]
        foreach id $pids {
            if {[ol::graph::parent $id] ne ""} {lappend rows [list crumb $id 1 parents]}
            AddBlocks $t rows [list $id] 1 "" {single 1}
        }
    }
}

# Adds the rows of a query: a head row and the blocks of the result.
proc ol::view::QueryRows {t rowsVar depth type query page} {
    upvar 1 $rowsVar rows
    if {![llength [info commands ::ol::query::run]]} return
    if {$type eq "adv"} {
        set res [ol::query::run_form $query $page]
    } else {
        set res [ol::query::run $query $page]
    }
    set title [dict get $res title]
    if {$type ne "adv"} {set title "Results"}
    set err [dict get $res error]
    set items [dict get $res items]
    lappend rows [list qhead "" $depth [list title $title count [llength $items] error $err]]
    if {[dict get $res collapsed]} return
    set ids {}
    foreach item $items {
        lassign $item kind v
        switch -- $kind {
            block {lappend ids $v}
            page {lappend rows [list pagelink "" [expr {$depth + 1}] $v]}
            default {lappend rows [list note "" [expr {$depth + 1}] $v]}
        }
    }
    set bypage [dict create]
    foreach id $ids {dict lappend bypage [ol::graph::page_of $id] $id}
    dict for {p pids} $bypage {
        lappend rows [list sub "" [expr {$depth + 1}] $p]
        foreach id $pids {
            AddBlocks $t rows [list $id] [expr {$depth + 2}] "" {single 1}
        }
    }
}

# Adds block rows. ids is a list in file order. root is a block that shows
# its children when it is collapsed.
proc ol::view::AddBlocks {t rowsVar ids depth0 root flags} {
    upvar 1 $rowsVar rows
    variable V
    if {![llength $ids]} return
    set base [ol::graph::level [lindex $ids 0]]
    set single [dict exists $flags single]
    set embed [dict exists $flags embed]
    set vis [ol::outline::visible $ids $root]
    set n [llength $vis]
    # A block has children when the block after it in the file is deeper.
    set order [ol::graph::order [ol::graph::file_of [lindex $ids 0]]]
    set pos [dict create]
    set i 0
    foreach x $order {dict set pos $x $i; incr i}
    foreach id $vis {
        set lv [ol::graph::level $id]
        set depth [expr {$depth0 + $lv - $base}]
        if {$depth < 0} {set depth 0}
        if {$depth > 23} {set depth 23}
        set next [lindex $order [expr {[dict get $pos $id] + 1}]]
        set kids [expr {$next ne "" && [ol::graph::level $next] > $lv}]
        set c [ol::graph::content $id]
        set coll 0
        if {$kids && [string first collapsed $c] >= 0} {
            set coll [dict get [ol::graph::meta $id] collapsed]
        }
        if {$single && $kids} {set coll 1}
        lappend rows [list block $id $depth [list kids $kids coll $coll embed $embed]]
        if {[string first "\{\{" $c] >= 0 || [string first "#+BEGIN_QUERY" $c] >= 0} {
            MacroRows $t rows $id $depth $c
        }
    }
}

# Adds the rows of the embeds and the queries of one block.
proc ol::view::MacroRows {t rowsVar id depth c} {
    upvar 1 $rowsVar rows
    variable V
    if {$V($t,nest) >= 3} return
    if {$V($t,erow) ne "" && $V($t,eid) eq $id} {
        # The block in the editor shows its results too.
    }
    incr V($t,nest)
    set c [ol::block::nocode $c]
    foreach {m body} [regexp -all -inline {\{\{([^\n]*?)\}\}} $c] {
        set body [string trim $body]
        if {[regexp -nocase {^embed\s+\(\(([0-9a-fA-F-]{36})\)\)} $body -> u]} {
            set b [ol::graph::byuuid $u]
            if {$b ne "" && $b ne $id} {
                AddBlocks $t rows [ol::graph::subtree $b] [expr {$depth + 1}] $b {embed 1}
            }
        } elseif {[regexp -nocase {^embed\s+\[\[(.+)\]\]} $body -> name]} {
            set key [ol::graph::resolve $name]
            if {$key ne [ol::graph::page_of $id]} {
                lappend rows [list sub "" [expr {$depth + 1}] $key]
                AddBlocks $t rows [ol::graph::blocks $key] [expr {$depth + 1}] "" {embed 1}
            }
        } elseif {[regexp -nocase {^query\s+(.*)$} $body -> q]} {
            QueryRows $t rows [expr {$depth + 1}] simple $q [ol::graph::page_of $id]
        }
    }
    if {[regexp -nocase {#\+BEGIN_QUERY\s*\n(.*?)\n\s*#\+END_QUERY} $c -> q]} {
        QueryRows $t rows [expr {$depth + 1}] adv [ol::edn::read $q] [ol::graph::page_of $id]
    }
    incr V($t,nest) -1
}

# ---- Render --------------------------------------------------------------

# Renders the view again from the graph.
proc ol::view::Render {t} {
    variable V
    variable RK; variable RID; variable RD; variable RA; variable RL; variable RS; variable RX
    set specs [BuildRows $t]
    set V($t,specs) $specs
    foreach a {RK RID RD RA RL RS RX} {array unset $a $t,*}
    set y [lindex [$t yview] 0]
    $t delete 1.0 end
    foreach m [$t mark names] {
        if {[string index $m 0] eq "m"} {$t mark unset $m}
    }
    set ins {}
    set line 1
    set r 0
    set starts {}
    foreach rs $specs {
        incr r
        lassign $rs kind id depth extra
        lassign [RowIns $t $rs 0] chunk nlines acts lmap src
        set RK($t,$r) $kind
        set RID($t,$r) $id
        set RD($t,$r) $depth
        set RA($t,$r) $acts
        set RL($t,$r) $lmap
        set RS($t,$r) $src
        set RX($t,$r) $extra
        lappend starts $line
        incr line $nlines
        foreach x $chunk {lappend ins $x}
    }
    if {[llength $ins]} {$t insert 1.0 {*}$ins}
    set r 0
    foreach l $starts {
        incr r
        $t mark set m$r $l.0
        $t mark gravity m$r left
    }
    $t mark set m[expr {$r + 1}] $line.0
    $t mark gravity m[expr {$r + 1}] left
    set V($t,n) $r
    set V($t,erow) ""
    set V($t,rawrow) ""
    $t yview moveto $y
    ShowSel $t
}

# Renders the view again after a change of the graph. It keeps the rows when
# the list of rows is the same, and renders only the rows with new content.
proc ol::view::refresh {t} {
    variable V
    variable RS; variable RID; variable RK
    if {![winfo exists $t]} return
    set specs [BuildRows $t]
    if {$specs ne $V($t,specs)} {
        # Keep the editor on its block across the render.
        set eid $V($t,eid)
        set erow $V($t,erow)
        set off ""
        set typed ""
        if {$erow ne ""} {
            set off [$t count -chars es insert]
            set typed [$t get es ee]
            set V($t,erow) ""
        }
        Render $t
        if {$erow ne "" && $eid ne ""} {
            set r [FindRow $t $eid $erow]
            if {$r ne ""} {
                ol::edit::start $t $r $off
                # The text that is not yet in the graph stays in the editor.
                if {[$t get es ee] ne $typed} {
                    $t delete es ee
                    $t insert es $typed
                    ol::edit::SetCaret $t $off
                    ol::edit::EditTags $t
                }
            } else {
                ol::edit::Detach $t
            }
        }
        return
    }
    set r 0
    foreach rs $specs {
        incr r
        if {$r == $V($t,erow)} continue
        if {$RK($t,$r) ne "block"} continue
        if {$RS($t,$r) ne [ol::graph::content $RID($t,$r)]} {
            RenderRow $t $r 0
        }
    }
}

# Gives the row of a block: the row near a wanted row number.
proc ol::view::FindRow {t id near} {
    variable V
    variable RID
    if {[info exists RID($t,$near)] && $RID($t,$near) eq $id} {return $near}
    set best ""
    for {set r 1} {$r <= $V($t,n)} {incr r} {
        if {$RID($t,$r) eq $id} {
            if {$best eq "" || abs($r - $near) < abs($best - $near)} {set best $r}
        }
    }
    return $best
}

# Renders one row again. raw is 1 for the source text of the editor.
proc ol::view::RenderRow {t r raw} {
    variable V
    variable RA; variable RL; variable RS
    set rs [lindex $V($t,specs) [expr {$r - 1}]]
    lassign [RowIns $t $rs $raw] chunk nlines acts lmap src
    set RA($t,$r) $acts
    set RL($t,$r) $lmap
    set RS($t,$r) $src
    set b m[expr {$r + 1}]
    $t delete m$r "$b - 1 chars"
    set tail [lindex $chunk end]
    set chunk [lrange $chunk 0 end-2]
    if {[llength $chunk]} {$t insert m$r {*}$chunk}
    foreach tg [$t tag names "$b - 1 chars"] {$t tag remove $tg "$b - 1 chars"}
    foreach tg $tail {$t tag add $tg "$b - 1 chars"}
}

# Gives the row at a text index, or "".
proc ol::view::RowAt {t index} {
    variable V
    set n $V($t,n)
    if {$n == 0} {return ""}
    set lo 1
    set hi $n
    while {$lo < $hi} {
        set mid [expr {($lo + $hi + 1) / 2}]
        if {[$t compare m$mid <= $index]} {set lo $mid} else {set hi [expr {$mid - 1}]}
    }
    return $lo
}

# Gives the action at a text index, or "".
proc ol::view::ActionAt {t index} {
    variable RA
    set r [RowAt $t $index]
    if {$r eq ""} {return ""}
    scan [$t index $index] %d.%d l c
    scan [$t index m$r] %d.%d l0 c0
    set rl [expr {$l - $l0}]
    foreach a $RA($t,$r) {
        lassign $a al c1 c2 action
        if {$al == $rl && $c >= $c1 && $c < $c2} {return [list $r $action]}
    }
    return [list $r ""]
}

# Shows the selected rows.
proc ol::view::ShowSel {t} {
    variable V
    $t tag remove selrow 1.0 end
    foreach r $V($t,sel) {
        if {$r <= $V($t,n)} {$t tag add selrow m$r m[expr {$r + 1}]}
    }
}

# ---- The text of a row ---------------------------------------------------

# Gives {chunk lines actions linemap source} of one row. chunk is a list of
# text and tags for the insert command, and it ends with a newline.
proc ol::view::RowIns {t rs raw} {
    lassign $rs kind id depth extra
    set chunk {}
    set line 0
    set col 0
    set acts {}
    switch -- $kind {
        block {
            return [BlockIns $t $id $depth $extra $raw]
        }
        title {
            if {[dict exists $extra page]} {
                set key [dict get $extra page]
                E [ol::graph::pagename $key] {title act} [list page $key]
            } else {
                E [dict get $extra text] title
                E "  [dict get $extra count]" {title dim}
            }
            NL title
        }
        stackhead {
            lassign $extra i item
            E "×" {header act} [list close $i]
            E "  " header
            switch -- [lindex $item 0] {
                page {E [ol::graph::pagename [ol::graph::resolve [lindex $item 1]]] {header act} $item}
                block {E "Block" {header act} $item}
                default {E [lindex $item 0] header}
            }
            NL header
        }
        header {
            if {[dict exists $extra action]} {
                E [expr {[dict get $extra open] ? "▼ " : "▶ "}] {header arrow act} [dict get $extra action]
                E [dict get $extra text] {header act} [dict get $extra action]
            } else {
                E [dict get $extra text] header
            }
            if {[dict exists $extra count]} {E "  [dict get $extra count]" {header dim}}
            NL header
        }
        sub {
            E [ol::graph::pagename $extra] [list row p$depth sub act] [list page $extra]
            NL [list row p$depth sub]
        }
        pagelink {
            E [ol::graph::pagename $extra] [list row p$depth link act] [list page $extra]
            set n [ol::graph::refcount $extra]
            if {$n} {E "   $n" [list row p$depth dim small]}
            NL [list row p$depth]
        }
        crumb {
            set tags [list row e$depth crumb]
            if {$extra eq "page"} {
                set key [ol::graph::page_of $id]
                set tags [list row p0 crumb]
                E [ol::graph::pagename $key] [concat $tags act link] [list page $key]
            }
            set chain {}
            set p [ol::graph::parent $id]
            while {$p ne ""} {
                set chain [linsert $chain 0 $p]
                set p [ol::graph::parent $p]
            }
            foreach p $chain {
                if {$col > 0} {E " › " $tags}
                set title [ol::block::plain [dict get [ol::graph::meta $p] title] [ol::graph::format_of $p]]
                if {[string length $title] > 60} {set title "[string range $title 0 57]..."}
                if {$title eq ""} {set title "•"}
                E $title [concat $tags act] [list block $p]
            }
            NL $tags
        }
        qhead {
            set tags [list row e$depth small dim]
            set title [dict get $extra title]
            if {$title eq ""} {set title "Query"}
            E $title [concat $tags f_b]
            if {[dict get $extra error] ne ""} {
                E "  [dict get $extra error]" [concat $tags prio]
            } else {
                E "  [dict get $extra count]" $tags
            }
            NL $tags
        }
        more {
            E "Load more" {row p0 link act} [list more $extra]
            NL {row p0}
        }
        note {
            E $extra [list row p$depth dim]
            NL [list row p$depth]
        }
        default {
            NL {}
        }
    }
    return [list $chunk $line $acts {} ""]
}

# Adds text to the chunk of the row in the caller.
proc ol::view::E {text tags {action ""}} {
    upvar 1 chunk chunk col col line line acts acts
    if {$text eq ""} return
    lappend chunk $text $tags
    set n [string length $text]
    if {$action ne ""} {lappend acts [list $line $col [expr {$col + $n}] $action]}
    incr col $n
}

proc ol::view::NL {tags} {
    upvar 1 chunk chunk col col line line
    lappend chunk \n $tags
    incr line
    set col 0
}

# Gives the tags of an inline segment.
proc ol::view::SegTags {styles hfont} {
    set tags {}
    if {"code" in $styles} {
        lappend tags f_c codebg
    } elseif {$hfont ne ""} {
        lappend tags $hfont
    } else {
        set b [expr {"bold" in $styles}]
        set i [expr {"italic" in $styles}]
        if {$b && $i} {lappend tags f_bi} elseif {$b} {lappend tags f_b} elseif {$i} {lappend tags f_i}
    }
    foreach s $styles {
        if {$s in {strike mark link dim tag under}} {lappend tags $s}
    }
    return $tags
}

# Adds one line of inline markup to the chunk of the caller.
proc ol::view::Inline {text fmt tags hfont} {
    upvar 1 chunk chunk col col line line acts acts
    foreach seg [ol::block::inline $text $fmt] {
        lassign $seg s styles action
        set st [concat $tags [SegTags $styles $hfont]]
        switch -- [lindex $action 0] {
            "" {E $s $st}
            page {E $s [concat $st act] [list page [lindex $action 1]]}
            url - image {E $s [concat $st act] [list url [lindex $action 1]]}
            bref {
                set b [ol::graph::byuuid [lindex $action 1]]
                if {$b eq ""} {
                    E $s [concat $tags dim]
                } else {
                    set title [ol::block::plain [dict get [ol::graph::meta $b] title] [ol::graph::format_of $b]]
                    if {$title eq ""} {set title "•"}
                    E $title [concat $tags bref act] [list block $b]
                }
            }
            macro {
                set name [lindex $action 1]
                set arg [lindex $action 2]
                switch -- $name {
                    embed {E "embed" [concat $tags small dim]}
                    query {E "query " [concat $tags small dim]; E $arg [concat $tags small f_c dim]}
                    default {
                        set macros [ol::graph::config macros]
                        if {[dict exists $macros $name]} {
                            set body [dict get $macros $name]
                            set i 0
                            foreach a [split $arg ,] {
                                incr i
                                set body [string map [list "\$$i" [string trim $a]] $body]
                            }
                            E [ol::block::plain $body $fmt] $tags
                        } else {
                            E $s [concat $tags f_c dim]
                        }
                    }
                }
            }
            default {E $s $st}
        }
    }
}

# Gives the row data of a block row (see RowIns).
proc ol::view::BlockIns {t id depth extra raw} {
    set chunk {}
    set line 0
    set col 0
    set acts {}
    set lmap {}
    set content [ol::graph::content $id]
    set fmt [ol::graph::format_of $id]
    set kind [ol::graph::kind $id]
    if {$kind eq "block"} {
        set base [list row d$depth]
        set cont [list row d$depth e$depth]
    } else {
        set base [list row e$depth]
        set cont $base
    }
    if {[dict exists $extra embed] && [dict get $extra embed]} {
        lappend base embed
        lappend cont embed
    }
    if {$kind eq "block"} {
        if {[dict get $extra kids]} {
            E [expr {[dict get $extra coll] ? "▶" : "▼"}] [concat $base arrow act] toggle
        }
        E \t $base
        E • [concat $base bullet act] zoom
        E \t $base
    }
    if {$raw} {
        # The editor has the source text. The caller sets the marks.
        set shown [lindex [ol::block::split_hidden $content $fmt] 0]
        E $shown $base
        NL $base
        return [list $chunk [expr {[llength [split $shown \n]]}] [lrange $acts 0 1] {} $content]
    }
    set m [ol::graph::meta $id]
    set lines [split $content \n]
    set first 1
    set mode ""          ;# fence, src, quote, drawer, hide, front
    set extra_tags {}
    set i -1
    set hfont ""
    set done 0
    foreach l $lines {
        incr i
        set tags [expr {$first ? $base : $cont}]
        set text $l
        if {$i == 0 && $kind eq "block"} {
            set h [dict get $m heading]
            if {$h} {set hfont f_h$h}
            set marker [dict get $m marker]
            set text [dict get $m title]
            if {$marker ne ""} {
                switch -- $marker {
                    DONE {E "✓ " [concat $base todo act] check; set done 1}
                    CANCELED - CANCELLED {E "$marker " [concat $base small dim]; set done 1}
                    TODO {E "□ " [concat $base todo act] check}
                    default {
                        E "□ " [concat $base todo act] check
                        E "$marker " [concat $base small todo]
                    }
                }
            }
            if {[dict get $m priority] ne ""} {
                E "\[#[dict get $m priority]\] " [concat $base prio f_b]
            }
            if {$done} {lappend extra_tags strike}
            # A block can have a property as its first line.
            if {$text eq "" && [string first :: $l] > 0} {set text $l}
        }
        set trimmed [string trim $text]
        set up [string toupper $trimmed]
        # Text inside a code block or a drawer.
        if {$mode eq "fence"} {
            if {[string match "```*" $trimmed]} {set mode ""; continue}
            Begin
            E $text [concat $tags f_c codebg]
            if {$text eq ""} {E " " [concat $tags f_c codebg]}
            continue
        }
        if {$mode eq "src"} {
            if {[string match "#+END_*" $up]} {set mode ""; continue}
            Begin
            E $text [concat $tags f_c codebg]
            if {$text eq ""} {E " " [concat $tags f_c codebg]}
            continue
        }
        if {$mode eq "hide"} {
            if {$up eq ":END:" || [string match "#+END_*" $up]} {set mode ""}
            continue
        }
        if {$mode eq "front"} {
            if {$trimmed eq "---"} {set mode ""; continue}
            if {[regexp {^([A-Za-z0-9_-]+):\s*(.*)$} $trimmed -> k v]} {
                Begin
                Prop $k $v
            }
            continue
        }
        if {$mode eq "drawer"} {
            if {$up eq ":END:"} {set mode ""; continue}
            if {[regexp {^:([^:\s]+):\s*(.*)$} $trimmed -> k v]} {
                if {[string tolower $k] in $::ol::block::hidden} continue
                Begin
                Prop $k $v
            }
            continue
        }
        if {$mode eq "quote" && [string match "#+END_*" $up]} {
            set mode ""
            set extra_tags [lsearch -all -inline -not -exact $extra_tags quote]
            continue
        }
        # The start of a code block, a drawer, or a quote.
        if {[string match "```*" $trimmed]} {
            if {[string first "```" $trimmed 3] < 0} {set mode fence; continue}
        }
        if {[string index $up 0] eq "#" && [string match "#+BEGIN_*" $up]} {
            set what [lindex [split [string range $up 8 end]] 0]
            switch -- $what {
                SRC - EXAMPLE - EXPORT {set mode src}
                QUERY - COMMENT {set mode hide}
                default {
                    set mode quote
                    lappend extra_tags quote
                    if {$what ni {QUOTE VERSE CENTER}} {
                        Begin
                        E $what [concat $tags small f_b quote]
                    }
                }
            }
            continue
        }
        if {$up eq ":PROPERTIES:"} {set mode drawer; continue}
        if {$up eq ":LOGBOOK:"} {set mode hide; continue}
        if {$kind ne "block" && $i == 0 && $trimmed eq "---"} {set mode front; continue}
        # A property line.
        if {$fmt ne "org" && [regexp {^\s*([^\s:`\[\]#]+)::(?:\s+(.*))?$} $text -> k v]} {
            if {[string tolower $k] in $::ol::block::hidden} continue
            Begin
            Prop $k $v
            continue
        }
        if {$fmt eq "org" && $kind ne "block" && [regexp {^#\+([A-Za-z0-9_-]+):\s*(.*)$} $trimmed -> k v]} {
            Begin
            Prop [string tolower $k] $v
            continue
        }
        if {[string match "SCHEDULED:*" $trimmed] || [string match "DEADLINE:*" $trimmed]} {
            Begin
            E $trimmed [concat $tags small dim]
            continue
        }
        if {$trimmed in {--- *** ___} && $i > 0} {
            Begin
            E [string repeat "—" 24] [concat $tags hr]
            continue
        }
        Begin
        set lt [concat $tags $extra_tags]
        set lh $hfont
        if {$i > 0} {set lh ""}
        if {[string index $trimmed 0] eq ">" && $fmt ne "org"} {
            set text [string trimleft [string range $trimmed 1 end]]
            lappend lt quote
        } elseif {[string index $trimmed 0] eq "|" && [string index $trimmed end] eq "|"} {
            if {[regexp {^\|[\s:|-]+\|$} $trimmed]} {
                E [string repeat "—" 24] [concat $tags hr]
            } else {
                E $trimmed [concat $tags f_c]
            }
            continue
        } elseif {$i > 0 && $fmt ne "org" && [regexp {^(#{1,6}) (.*)$} $text -> hs rest]} {
            set lh f_h[string length $hs]
            set text $rest
        }
        Inline $text $fmt $lt $lh
    }
    NL [expr {$first ? $base : $cont}]
    if {$first} {lappend lmap 0}
    return [list $chunk $line $acts $lmap $content]
}

# Starts a rendered line of the block in the caller.
proc ol::view::Begin {} {
    upvar 1 first first chunk chunk col col line line cont cont lmap lmap i i tags tags
    if {!$first} {
        lappend chunk \n $cont
        incr line
        set col 0
        set tags $cont
    }
    set first 0
    lappend lmap $i
}

# Adds a property line to the chunk of the caller of the caller's block.
proc ol::view::Prop {k v} {
    upvar 1 chunk chunk col col line line acts acts tags tags fmt fmt
    E "$k" [concat $tags key small]
    E "  " $tags
    if {[string tolower $k] in $::ol::block::listprops} {
        set n 0
        foreach item [ol::block::listvalue $v] {
            if {$n} {E ", " $tags}
            E $item [concat $tags link act] [list page $item]
            incr n
        }
    } else {
        Inline $v $fmt $tags ""
    }
}
