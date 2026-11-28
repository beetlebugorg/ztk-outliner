# Outliner: simple queries, such as {{query (and [[page]] (task TODO))}}.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The operators and their meaning follow src/main/frontend/db/query_dsl.cljs
# of Logseq: and, or, not, between, page, property, page-property, task,
# priority, page-tags, all-page-tags, namespace, sort-by, sample, a page
# reference, a tag, and a text in quotes.

namespace eval ol::query {
    variable pageops {page-property page-tags all-page-tags namespace}
}

# Runs the text of a simple query. page is the page of the query block.
# The result is a dict: title, error, collapsed, items. An item is
# {block ID}, {page KEY}, or {text TEXT}.
proc ol::query::run {text page} {
    set res [dict create title $text error "" collapsed 0 items {}]
    # A tag gets the form of a page reference, so that the reader takes it.
    regsub -all {(^|[\s(])#([^\s(){}\[\]"]+)} $text {\1[[\2]]} src
    # A page reference becomes (ref "name"), so that a comma stays in a name.
    regsub -all {\[\[([^\]"]+)\]\]} $src {(ref "\1")} src
    if {[catch {set forms [ol::edn::readall $src]} err]} {
        dict set res error "The query has a syntax error."
        return $res
    }
    if {![llength $forms]} {return $res}
    if {[llength $forms] > 1} {
        set form [list list [linsert $forms 0 {sym and}]]
    } else {
        set form [lindex $forms 0]
    }
    if {[catch {set items [Eval $form $page]} err]} {
        dict set res error $err
        return $res
    }
    dict set res items $items
    return $res
}

# Gives the name of the operator of a form, or a pseudo name.
proc ol::query::Op {form} {
    lassign $form type data
    switch -- $type {
        str {return text}
        list {
            set head [lindex $data 0]
            if {[lindex $head 0] eq "sym"} {return [string tolower [lindex $head 1]]}
        }
        sym {return word}
    }
    return ""
}

# Gives the page name of a (ref "name") form.
proc ol::query::RefName {form} {
    return [lindex [lindex [lindex $form 1] 1] 1]
}

proc ol::query::Arg {form} {
    lassign $form type data
    switch -- $type {
        vec {
            set words {}
            foreach x $data {lappend words [Arg $x]}
            return [join $words " "]
        }
        list {
            if {[Op $form] eq "ref"} {return [RefName $form]}
            set words {}
            foreach x $data {lappend words [Arg $x]}
            return [join $words " "]
        }
    }
    return $data
}

# Tells if a form gives pages.
proc ol::query::IsPageForm {form} {
    variable pageops
    set op [Op $form]
    if {$op in $pageops} {return 1}
    if {$op in {and or not}} {
        set args [lrange [lindex $form 1] 1 end]
        set any 0
        foreach a $args {
            if {[Op $a] in {sort-by sample}} continue
            if {![IsPageForm $a]} {return 0}
            set any 1
        }
        return $any
    }
    return 0
}

proc ol::query::Eval {form page} {
    # Take the sort and the sample out of the form.
    set sort ""
    set sample 0
    if {[Op $form] in {and or}} {
        set keep [list [lindex [lindex $form 1] 0]]
        foreach a [lrange [lindex $form 1] 1 end] {
            switch -- [Op $a] {
                sort-by {set sort [lrange [lindex $a 1] 1 end]}
                sample {set sample [Arg [lindex [lindex $a 1] 1]]}
                default {lappend keep $a}
            }
        }
        set form [list list $keep]
    }
    set ctx [dict create page $page]
    set items {}
    if {[IsPageForm $form]} {
        foreach key [ol::graph::pages] {
            if {[MatchPage $form $key $ctx]} {lappend items [list page $key]}
        }
        set items [lsort -dictionary -index 1 $items]
    } else {
        set files [Cand $form $ctx]
        if {$files eq "all"} {
            set ids [ol::graph::allblocks]
        } else {
            set ids {}
            foreach f $files {
                foreach id [ol::graph::order $f] {
                    if {[ol::graph::kind $id] ne "head"} {lappend ids $id}
                }
            }
        }
        foreach id $ids {
            set c [ol::graph::content $id]
            if {$c eq "" || [string first "\{\{query" $c] >= 0} continue
            if {[Match $form $id $ctx]} {lappend items [list block $id]}
        }
        if {[llength $sort]} {set items [Sort $items $sort]}
    }
    if {$sample > 0} {set items [lrange $items 0 [expr {$sample - 1}]]}
    return $items
}

proc ol::query::Sort {items sort} {
    set key [string tolower [Arg [lindex $sort 0]]]
    set dir desc
    if {[llength $sort] > 1} {set dir [string tolower [Arg [lindex $sort 1]]]}
    set rows {}
    foreach it $items {
        set id [lindex $it 1]
        set m [ol::graph::meta $id]
        set props [dict get $m props]
        if {[dict exists $props $key]} {
            set v [dict get $props $key]
        } elseif {$key in {priority marker scheduled deadline}} {
            set v [dict get $m $key]
        } elseif {$key eq "page"} {
            set v [ol::graph::page_of $id]
        } elseif {$key eq "journal-day"} {
            set v [ol::graph::journalday [ol::graph::page_of $id]]
        } else {
            set v [ol::graph::content $id]
        }
        lappend rows [list $v $it]
    }
    set rows [lsort -dictionary -index 0 $rows]
    if {$dir eq "desc"} {set rows [lreverse $rows]}
    set out {}
    foreach r $rows {lappend out [lindex $r 1]}
    return $out
}

# Gives the files that can have a match, or "all".
proc ol::query::Cand {form ctx} {
    upvar #0 ::ol::graph::TX TX ::ol::graph::PF PF ::ol::graph::PJ PJ
    set args [lrange [lindex $form 1] 1 end]
    switch -- [Op $form] {
        ref {
            return [lindex [ol::graph::reffiles [ol::graph::resolve [RefName $form]]] 0]
        }
        text {
            set q [string tolower [lindex $form 1]]
            set out {}
            foreach {f t} [array get TX] {
                if {[string first $q $t] >= 0} {lappend out $f}
            }
            return $out
        }
        task - todo {
            set words {}
            foreach a $args {lappend words [string toupper [Arg $a]]}
            return [ol::graph::markerfiles $words]
        }
        priority {
            set out {}
            foreach {f t} [array get TX] {
                if {[string first "\[#" $t] >= 0} {lappend out $f}
            }
            return $out
        }
        property {
            set k [string tolower [Arg [lindex $args 0]]]
            set out {}
            foreach {f t} [array get TX] {
                if {[string first "$k:" $t] >= 0} {lappend out $f}
            }
            return $out
        }
        page {
            set key [ol::graph::resolve [Arg [lindex $args 0]]]
            if {[info exists PF($key)]} {return [list $PF($key)]}
            return {}
        }
        between {
            lassign [Range $args] a b
            set out {}
            foreach {key day} [array get PJ] {
                if {$day >= $a && $day <= $b && [info exists PF($key)]} {lappend out $PF($key)}
            }
            return $out
        }
        and {
            set best all
            foreach a $args {
                set c [Cand $a $ctx]
                if {$c eq "all"} continue
                if {$best eq "all" || [llength $c] < [llength $best]} {set best $c}
            }
            return $best
        }
        or {
            set d [dict create]
            foreach a $args {
                set c [Cand $a $ctx]
                if {$c eq "all"} {return all}
                foreach f $c {dict set d $f 1}
            }
            return [dict keys $d]
        }
    }
    return all
}

# Gives a day from a word of a between form.
proc ol::query::Day {word} {
    set w [string tolower [string trim $word]]
    set today [ol::date::today]
    switch -- $w {
        today {return $today}
        yesterday {return [ol::date::add $today -1]}
        tomorrow {return [ol::date::add $today 1]}
        now {return $today}
    }
    if {[regexp {^([+-]?)(\d+)([dwmy])$} $w -> sign n unit]} {
        scan $n %d n
        set mult [dict get {d 1 w 7 m 30 y 365} $unit]
        set delta [expr {$n * $mult}]
        if {$sign eq "-"} {set delta [expr {-$delta}]}
        return [ol::date::add $today $delta]
    }
    set d [ol::date::journal_day $word [ol::graph::config journalfmt]]
    if {$d ne ""} {return $d}
    if {[regexp {^\d{8}$} $w]} {return $w}
    error "The date \"$word\" is not valid."
}

proc ol::query::Range {forms} {
    set a [Day [Arg [lindex $forms 0]]]
    set b [Day [Arg [lindex $forms 1]]]
    if {$a > $b} {lassign [list $b $a] a b}
    return [list $a $b]
}

# Tells if a property value matches a wanted value.
proc ol::query::PropMatch {have want} {
    set want [string tolower [string trim $want]]
    set have [string tolower [string trim $have]]
    if {$have eq $want} {return 1}
    foreach item [ol::block::listvalue $have] {
        if {[string tolower $item] eq $want} {return 1}
    }
    return 0
}

# Tells if a block matches a form.
proc ol::query::Match {form id ctx} {
    set args [lrange [lindex $form 1] 1 end]
    switch -- [Op $form] {
        and {
            foreach a $args {
                if {![Match $a $id $ctx]} {return 0}
            }
            return 1
        }
        or {
            foreach a $args {
                if {[Match $a $id $ctx]} {return 1}
            }
            return 0
        }
        not {
            foreach a $args {
                if {[Match $a $id $ctx]} {return 0}
            }
            return 1
        }
        ref {
            set key [ol::graph::resolve [RefName $form]]
            return [HasRef $id $key]
        }
        text {
            return [expr {[string first [string tolower [lindex $form 1]] [string tolower [ol::graph::content $id]]] >= 0}]
        }
        word {
            return [expr {[string first [string tolower [lindex $form 1]] [string tolower [ol::graph::content $id]]] >= 0}]
        }
        task - todo {
            set m [ol::block::marker [ol::graph::content $id]]
            if {$m eq ""} {return 0}
            foreach a $args {
                if {[string equal -nocase [Arg $a] $m]} {return 1}
            }
            return 0
        }
        priority {
            set p [dict get [ol::graph::meta $id] priority]
            if {$p eq ""} {return 0}
            foreach a $args {
                if {[string equal -nocase [Arg $a] $p]} {return 1}
            }
            return 0
        }
        property {
            set k [string tolower [Arg [lindex $args 0]]]
            set props [dict get [ol::graph::meta $id] props]
            if {![dict exists $props $k]} {return 0}
            if {[llength $args] < 2} {return 1}
            return [PropMatch [dict get $props $k] [Arg [lindex $args 1]]]
        }
        page {
            return [expr {[ol::graph::page_of $id] eq [ol::graph::resolve [Arg [lindex $args 0]]]}]
        }
        between {
            lassign [Range $args] a b
            set day [ol::graph::journalday [ol::graph::page_of $id]]
            return [expr {$day >= $a && $day <= $b}]
        }
        page-property - page-tags - namespace - all-page-tags {
            return [MatchPage $form [ol::graph::page_of $id] $ctx]
        }
    }
    error "The query has the unknown operator \"[Op $form]\"."
}

# Tells if a block or one of its ancestors references a page.
proc ol::query::HasRef {id key} {
    while {$id ne ""} {
        if {[lsearch -exact -sorted [dict get [ol::graph::meta $id] refs] $key] >= 0} {return 1}
        set id [ol::graph::parent $id]
    }
    return 0
}

# Gives the properties of a page: the properties of its first block.
proc ol::query::PageProps {key} {
    if {![ol::graph::exists $key]} {return {}}
    set ids [ol::graph::blocks $key]
    return [dict get [ol::graph::meta [lindex $ids 0]] props]
}

proc ol::query::MatchPage {form key ctx} {
    set args [lrange [lindex $form 1] 1 end]
    switch -- [Op $form] {
        and {
            foreach a $args {if {![MatchPage $a $key $ctx]} {return 0}}
            return 1
        }
        or {
            foreach a $args {if {[MatchPage $a $key $ctx]} {return 1}}
            return 0
        }
        not {
            foreach a $args {if {[MatchPage $a $key $ctx]} {return 0}}
            return 1
        }
        page-property {
            set k [string tolower [Arg [lindex $args 0]]]
            set props [PageProps $key]
            if {![dict exists $props $k]} {return 0}
            if {[llength $args] < 2} {return 1}
            return [PropMatch [dict get $props $k] [Arg [lindex $args 1]]]
        }
        page-tags {
            set props [PageProps $key]
            if {![dict exists $props tags]} {return 0}
            foreach a $args {
                if {[PropMatch [dict get $props tags] [Arg $a]]} {return 1}
            }
            return 0
        }
        all-page-tags {
            return [expr {[ol::graph::refcount $key] > 0 && [dict exists [PageProps $key] tags]}]
        }
        namespace {
            set ns [ol::graph::lc [Arg [lindex $args 0]]]
            return [string match "$ns/*" $key]
        }
    }
    return 0
}

# Runs an advanced query: an EDN map with :query, or a query vector.
proc ol::query::run_form {form page} {
    set res [dict create title "" error "" collapsed 0 items {}]
    set q $form
    set inputs {}
    set transform ""
    set rules {}
    if {[lindex $form 0] eq "map"} {
        dict set res title [ol::edn::scalar [ol::edn::get $form title]]
        set q [ol::edn::get $form query]
        set inputs [lindex [ol::edn::get $form inputs {vec {}}] 1]
        set transform [ol::edn::get $form result-transform]
        set rules [lindex [ol::edn::get $form rules {vec {}}] 1]
        if {[ol::edn::scalar [ol::edn::get $form collapsed?]] eq "1"} {dict set res collapsed 1}
    }
    if {[lindex $q 0] eq "list" || [lindex $q 0] eq "str" || [lindex $q 0] eq "sym"} {
        # A simple query in the :query key.
        set r [run [ol::edn::write $q] $page]
        dict set res items [dict get $r items]
        dict set res error [dict get $r error]
        return $res
    }
    if {[lindex $q 0] ne "vec"} {
        dict set res error "The query has no :query vector."
        return $res
    }
    if {[catch {set items [ol::dl::query $q $inputs $rules $page]} err]} {
        dict set res error $err
        return $res
    }
    if {$transform ne ""} {set items [Transform $items $transform]}
    dict set res items $items
    return $res
}

# Applies the sort of a :result-transform. Only a sort by one attribute or
# one property is known. Another transform leaves the order as it is.
proc ol::query::Transform {items form} {
    set text [ol::edn::write $form]
    if {[string first sort-by $text] < 0} {return $items}
    set key ""
    if {[regexp {:block/properties\s+:([^\s\]\)]+)} $text -> k]} {
        set key $k
    } elseif {[regexp {:block/([a-z-]+)} $text -> k]} {
        set key $k
    } elseif {[regexp {\(get \S+ :([^\s\)]+)} $text -> k]} {
        set key $k
    }
    if {$key eq ""} {return $items}
    set blocks {}
    set rest {}
    foreach it $items {
        if {[lindex $it 0] eq "block"} {lappend blocks $it} else {lappend rest $it}
    }
    set dir asc
    if {[regexp {reverse|\(sort-by [^\n]* >\s} $text]} {set dir desc}
    return [concat [Sort $blocks [list [list str $key] [list str $dir]]] $rest]
}
