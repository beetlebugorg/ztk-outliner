# Outliner: advanced queries. A small Datalog engine runs the query
# language of Logseq (the Datalog of DataScript) on the blocks and the pages
# of the graph.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The attributes follow the schema of a Logseq file graph
# (deps/db/src/logseq/db/schema.cljs), the rules follow
# src/main/frontend/db/rules.cljc, and the inputs follow
# src/main/frontend/db/query_react.cljs.
#
# An entity is the text B<id> for a block and P<key> for a page. A row is a
# dict of variable name to value.

namespace eval ol::dl {
    variable page ""
    variable rules [dict create]
    variable hints [dict create]
    variable depth 0
    variable blockattrs {block/content block/marker block/priority block/page block/parent
        block/refs block/path-refs block/uuid block/scheduled block/deadline
        block/collapsed? block/format block/pre-block? block/properties block/left}
    variable pageattrs {block/name block/original-name block/journal? block/journal-day
        block/tags block/alias block/namespace block/file}
}

# Runs a query vector. Gives the items of the result (see ol::query::run).
proc ol::dl::query {q inputs rulesform page} {
    variable rules
    variable hints
    variable depth 0
    set ol::dl::page $page
    set rules [dict create]
    set hints [dict create]
    # Split the vector into its sections.
    set sec ""
    set parts [dict create find {} in {} where {}]
    foreach x [lindex $q 1] {
        if {[lindex $x 0] eq "kw"} {set sec [lindex $x 1]; continue}
        dict lappend parts $sec $x
    }
    foreach r $rulesform {AddRule $r}
    # Bind the inputs.
    set row [dict create]
    set i 0
    foreach v [dict get $parts in] {
        set name [lindex $v 1]
        if {$name eq "\$"} continue
        if {$name eq "%"} {
            foreach r [lindex [lindex $inputs $i] 1] {AddRule $r}
            incr i
            continue
        }
        dict set row $name [Input [lindex $inputs $i]]
        incr i
    }
    set where [dict get $parts where]
    Hints $where
    set rows [Solve $where [list $row]]
    return [Find [dict get $parts find] $rows]
}

proc ol::dl::AddRule {r} {
    variable rules
    # A rule is [(name ?a ?b) clause ...].
    set head [lindex [lindex $r 1] 0]
    set name [lindex [lindex [lindex $head 1] 0] 1]
    set params {}
    foreach p [lrange [lindex $head 1] 1 end] {lappend params [lindex $p 1]}
    dict lappend rules $name [list $params [lrange [lindex $r 1] 1 end]]
}

# Gives the value of an input, such as :today or :7d-before.
proc ol::dl::Input {form} {
    variable page
    lassign $form type v
    if {$type ne "kw"} {return [Const $form]}
    set today [ol::date::today]
    switch -- $v {
        today {return $today}
        yesterday {return [ol::date::add $today -1]}
        tomorrow {return [ol::date::add $today 1]}
        current-page - query-page {return $page}
        right-now-ms - start-of-today-ms - end-of-today-ms {
            if {[llength [info commands ::clock]]} {return [expr {[clock seconds] * 1000}]}
            return 0
        }
    }
    if {[regexp {^([+-]?)(\d+)([dwmy])(-before|-after)?$} $v -> sign n unit suffix]} {
        scan $n %d n
        set delta [expr {$n * [dict get {d 1 w 7 m 30 y 365} $unit]}]
        if {$sign eq "-" || $suffix eq "-before" || ($sign eq "" && $suffix eq "")} {set delta [expr {-$delta}]}
        return [ol::date::add $today $delta]
    }
    return $v
}

# Gives the plain value of a constant form.
proc ol::dl::Const {form} {
    lassign $form type v
    switch -- $type {
        bool {return [expr {$v ? "true" : "false"}]}
        nil {return ""}
        set - vec - list {
            set out {}
            foreach x $v {lappend out [Const $x]}
            return $out
        }
    }
    return $v
}

proc ol::dl::IsVar {form} {
    return [expr {[lindex $form 0] eq "sym" && [string index [lindex $form 1] 0] eq "?"}]
}

# Finds the sets of values that a later predicate allows for a variable,
# so that a pattern can scan fewer blocks.
proc ol::dl::Hints {where} {
    variable hints
    foreach c $where {
        if {[lindex $c 0] ne "vec"} continue
        set call [lindex [lindex $c 1] 0]
        if {[lindex $call 0] ne "list"} continue
        lassign [lindex $call 1] f a b
        set fn [lindex $f 1]
        if {$fn eq "contains?" && [lindex $a 0] eq "set" && [IsVar $b]} {
            dict set hints [lindex $b 1] [Const $a]
        } elseif {$fn in {= ==} && [IsVar $a] && [lindex $b 0] eq "str"} {
            dict set hints [lindex $a 1] [list [lindex $b 1]]
        }
    }
}

proc ol::dl::Solve {clauses rows} {
    foreach c $clauses {
        if {![llength $rows]} break
        set rows [Clause $c $rows]
    }
    return $rows
}

proc ol::dl::Clause {c rows} {
    lassign $c type data
    if {$type eq "vec"} {
        set first [lindex $data 0]
        if {[lindex $first 0] eq "list"} {
            return [Call $first [lrange $data 1 end] $rows]
        }
        if {[lindex $first 0] eq "sym" && [lindex $first 1] eq "\$"} {set data [lrange $data 1 end]}
        return [Pattern $data $rows]
    }
    if {$type ne "list"} {error "The query has a clause that is not valid."}
    set head [lindex [lindex $data 0] 1]
    set args [lrange $data 1 end]
    switch -- $head {
        and {return [Solve $args $rows]}
        not {
            set out {}
            foreach row $rows {
                if {![llength [Solve $args [list $row]]]} {lappend out $row}
            }
            return $out
        }
        not-join {
            set out {}
            foreach row $rows {
                if {![llength [Solve [lrange $args 1 end] [list $row]]]} {lappend out $row}
            }
            return $out
        }
        or - or-join {
            if {$head eq "or-join"} {set args [lrange $args 1 end]}
            set out {}
            set seen [dict create]
            foreach branch $args {
                foreach row [Clause $branch $rows] {
                    if {![dict exists $seen $row]} {
                        dict set seen $row 1
                        lappend out $row
                    }
                }
            }
            return $out
        }
    }
    return [Rule $head $args $rows]
}

# Gives {1 value} for a bound term and {0 name} for a free variable.
proc ol::dl::Term {form row} {
    lassign $form type v
    if {$type eq "sym"} {
        if {$v eq "_"} {return [list 0 _]}
        if {[string index $v 0] eq "?"} {
            if {[dict exists $row $v]} {return [list 1 [dict get $row $v]]}
            return [list 0 $v]
        }
    }
    return [list 1 [Const $form]]
}

# ---- Attributes ----------------------------------------------------------

proc ol::dl::NormAttr {attr} {
    if {[string match page/* $attr]} {return block/[string range $attr 5 end]}
    return $attr
}

# Gives the values of an attribute of an entity.
proc ol::dl::Attr {e a} {
    set kind [string index $e 0]
    set x [string range $e 1 end]
    if {$kind eq "B"} {
        if {![ol::graph::alive $x]} {return {}}
        switch -- $a {
            block/content {return [list [ol::graph::content $x]]}
            block/page {return [list P[ol::graph::page_of $x]]}
            block/parent {
                set p [ol::graph::parent $x]
                if {$p ne ""} {return [list B$p]}
                return [list P[ol::graph::page_of $x]]
            }
            block/format {return [list [expr {[ol::graph::format_of $x] eq "org" ? "org" : "markdown"}]]}
            block/pre-block? {return [list [expr {[ol::graph::kind $x] eq "pre" ? "true" : "false"}]]}
        }
        if {$a eq "block/marker"} {
            set v [ol::block::marker [ol::graph::content $x]]
            if {$v eq ""} {return {}}
            return [list $v]
        }
        set m [ol::graph::meta $x]
        switch -- $a {
            block/marker - block/priority - block/uuid {
                set v [dict get $m [string range $a 6 end]]
                if {$v eq ""} {return {}}
                return [list $v]
            }
            block/scheduled - block/deadline {
                set v [dict get $m [string range $a 6 end]]
                if {$v == 0} {return {}}
                return [list $v]
            }
            block/refs {
                set out {}
                foreach r [dict get $m refs] {lappend out P$r}
                return $out
            }
            block/path-refs {
                set d [dict create P[ol::graph::page_of $x] 1]
                set b $x
                while {$b ne ""} {
                    foreach r [dict get [ol::graph::meta $b] refs] {dict set d P$r 1}
                    set b [ol::graph::parent $b]
                }
                return [dict keys $d]
            }
            block/properties {return [list [dict get $m props]]}
            block/collapsed? {return [list [expr {[dict get $m collapsed] ? "true" : "false"}]]}
        }
        return {}
    }
    if {$kind ne "P"} {return {}}
    switch -- $a {
        block/name {return [list $x]}
        block/original-name {return [list [ol::graph::pagename $x]]}
        block/journal? {return [list [expr {[ol::graph::journalday $x] > 0 ? "true" : "false"}]]}
        block/journal-day {
            set d [ol::graph::journalday $x]
            if {$d > 0} {return [list $d]}
            return {}
        }
        block/properties {return [list [ol::query::PageProps $x]]}
        block/tags {
            set props [ol::query::PageProps $x]
            set out {}
            if {[dict exists $props tags]} {
                foreach t [ol::block::listvalue [dict get $props tags]] {lappend out P[ol::graph::lc $t]}
            }
            return $out
        }
        block/alias {
            set props [ol::query::PageProps $x]
            set out {}
            if {[dict exists $props alias]} {
                foreach t [ol::block::listvalue [dict get $props alias]] {lappend out P[ol::graph::lc $t]}
            }
            return $out
        }
        block/namespace {
            set i [string last / $x]
            if {$i > 0} {return [list P[string range $x 0 [expr {$i - 1}]]]}
            return {}
        }
    }
    return {}
}

# Gives the entities that can have an attribute, for a free entity variable.
proc ol::dl::Domain {a vbound v vname} {
    variable pageattrs
    variable hints
    upvar #0 ::ol::graph::TX TX
    if {$a in $pageattrs} {
        if {$a eq "block/name" && $vbound} {return [list P$v]}
        set out {}
        foreach key [ol::graph::pages] {lappend out P$key}
        return $out
    }
    if {$vbound} {
        switch -- $a {
            block/page {
                set key [string range $v 1 end]
                if {![ol::graph::exists $key]} {return {}}
                set out {}
                foreach id [ol::graph::blocks $key] {lappend out B$id}
                return $out
            }
            block/refs - block/path-refs {
                set out {}
                foreach f [lindex [ol::graph::reffiles [string range $v 1 end]] 0] {
                    foreach id [ol::graph::order $f] {
                        if {[ol::graph::kind $id] ne "head"} {lappend out B$id}
                    }
                }
                return $out
            }
            block/uuid {
                set id [ol::graph::byuuid $v]
                if {$id eq ""} {return {}}
                return [list B$id]
            }
        }
    }
    # A marker pattern scans only the files that have a task marker.
    if {$a eq "block/marker"} {
        set words {}
        if {$vbound} {set words [list $v]} elseif {[dict exists $hints $vname]} {set words [dict get $hints $vname]}
        set out {}
        foreach f [ol::graph::markerfiles $words] {
            foreach id [ol::graph::order $f] {
                if {[ol::graph::kind $id] ne "head"} {lappend out B$id}
            }
        }
        return $out
    }
    foreach id [ol::graph::allblocks] {lappend out B$id}
    return $out
}

# Solves a data pattern [e attr value].
proc ol::dl::Pattern {data rows} {
    lassign $data eform aform vform
    set a [NormAttr [lindex $aform 1]]
    set hasv [expr {[llength $data] > 2}]
    set out {}
    foreach row $rows {
        lassign [Term $eform $row] ebound e
        if {$hasv} {lassign [Term $vform $row] vbound v} else {set vbound 0; set v _}
        if {$vbound && [lindex $vform 0] eq "vec"} {
            # A lookup reference such as [:block/name "x"].
            set v P[ol::graph::lc [lindex $v 1]]
        }
        if {$ebound} {set ents [list $e]} else {set ents [Domain $a $vbound $v $v]}
        foreach ent $ents {
            set vals [Attr $ent $a]
            if {$vbound} {
                if {[lsearch -exact $vals $v] < 0} {
                    # A page value can be the name of the page.
                    if {[lsearch -exact $vals P[string tolower $v]] < 0} continue
                }
                if {$ebound || $e eq "_"} {lappend out $row} else {lappend out [dict replace $row $e $ent]}
            } else {
                foreach val $vals {
                    set r $row
                    if {!$ebound && $e ne "_"} {dict set r $e $ent}
                    if {$v ne "_"} {dict set r $v $val}
                    lappend out $r
                }
            }
        }
    }
    return $out
}

# ---- Predicates and functions -------------------------------------------

proc ol::dl::Cmp {op a b} {
    if {[string is double -strict $a] && [string is double -strict $b]} {
        return [expr "\$a $op \$b"]
    }
    return [expr "\[string compare \$a \$b\] $op 0"]
}

# Runs a function with bound arguments. Gives {ok value}.
proc ol::dl::Apply {fn argv} {
    lassign $argv a b c d
    switch -- $fn {
        = - == {return [list 1 [expr {$a eq $b || ([string index $a 0] eq "P" && [string range $a 1 end] eq [string tolower $b])}]]}
        not= - != {return [list 1 [expr {$a ne $b}]]}
        < - > - <= - >= {return [list 1 [Cmp $fn $a $b]]}
        contains? {
            if {[lsearch -exact $a $b] >= 0} {return {1 1}}
            if {[catch {dict exists $a $b} ok]} {return {1 0}}
            return [list 1 $ok]
        }
        clojure.string/includes? - str/includes? {return [list 1 [expr {[string first $b $a] >= 0}]]}
        clojure.string/starts-with? - str/starts-with? {return [list 1 [string match "[string map {* \\* ? \\? \[ \\\[ \\ \\\\} $b]*" $a]]}
        clojure.string/ends-with? - str/ends-with? {return [list 1 [expr {$b eq "" || [string range $a end-[expr {[string length $b] - 1}] end] eq $b}]]}
        clojure.string/lower-case {return [list 1 [string tolower $a]]}
        clojure.string/upper-case {return [list 1 [string toupper $a]]}
        clojure.string/blank? {return [list 1 [expr {[string trim $a] eq ""}]]}
        re-pattern {return [list 1 $a]}
        re-find - re-matches {return [list 1 [regexp -- $a $b]]}
        get {
            if {[catch {dict exists $a $b} ok] || !$ok} {
                if {[llength $argv] > 2} {return [list 1 $c]}
                return {0 ""}
            }
            return [list 1 [dict get $a $b]]
        }
        str {return [list 1 [join $argv ""]]}
        count {return [list 1 [expr {[catch {llength $a} n] ? [string length $a] : $n}]]}
        + {return [list 1 [expr {$a + $b}]]}
        - {return [list 1 [expr {$a - $b}]]}
        * {return [list 1 [expr {$a * $b}]]}
        / {return [list 1 [expr {$a / $b}]]}
        identity - ground {return [list 1 $a]}
        some? {return [list 1 [expr {$a ne ""}]]}
        nil? {return [list 1 [expr {$a eq ""}]]}
        not {return [list 1 [expr {$a eq "false" || $a eq "" || $a eq "0"}]]}
        true? {return [list 1 [expr {$a eq "true"}]]}
        string? {return {1 1}}
        subs {
            if {[llength $argv] > 2} {return [list 1 [string range $a $b [expr {$c - 1}]]]}
            return [list 1 [string range $a $b end]]
        }
    }
    error "The query has the unknown function \"$fn\"."
}

# Solves [(fn arg ...)] and [(fn arg ...) ?out].
proc ol::dl::Call {call outs rows} {
    set parts [lindex $call 1]
    set fn [lindex [lindex $parts 0] 1]
    set argforms [lrange $parts 1 end]
    set out {}
    foreach row $rows {
        # missing? and get-else read an attribute of an entity.
        if {$fn eq "missing?" || $fn eq "get-else"} {
            lassign [Term [lindex $argforms 1] $row] eb e
            if {!$eb} continue
            set vals [Attr $e [NormAttr [lindex [lindex $argforms 2] 1]]]
            if {$fn eq "missing?"} {
                if {![llength $vals]} {lappend out $row}
                continue
            }
            set val [expr {[llength $vals] ? [lindex $vals 0] : [Const [lindex $argforms 3]]}]
            set ok 1
        } else {
            set args {}
            set free 0
            foreach f $argforms {
                if {[lindex $f 0] eq "list"} {
                    # A nested call, such as (re-pattern "x").
                    set sub [Call $f [list {sym ?__v}] [list $row]]
                    if {![llength $sub]} {set free 1; break}
                    lappend args [dict get [lindex $sub 0] ?__v]
                    continue
                }
                lassign [Term $f $row] bound v
                if {!$bound} {set free 1; break}
                lappend args $v
            }
            if {$free} continue
            lassign [Apply $fn $args] ok val
            if {!$ok} continue
        }
        if {![llength $outs]} {
            if {$val ne "0" && $val ne "false" && $val ne ""} {lappend out $row}
            continue
        }
        lassign [Term [lindex $outs 0] $row] ob ov
        if {$ob} {
            if {$ov eq $val} {lappend out $row}
        } elseif {$ov eq "_"} {
            lappend out $row
        } else {
            lappend out [dict replace $row $ov $val]
        }
    }
    return $out
}

# ---- Rules ---------------------------------------------------------------

# Solves a rule call: a rule of Logseq, or a rule of the query.
proc ol::dl::Rule {name args rows} {
    variable rules
    variable depth
    if {[dict exists $rules $name]} {
        if {$depth > 8} {return {}}
        incr depth
        set out {}
        set seen [dict create]
        foreach def [dict get $rules $name] {
            lassign $def params body
            foreach row $rows {
                # Bind the parameters in a new row, solve, and copy back.
                set inner [dict create]
                set back {}
                foreach p $params a $args {
                    lassign [Term $a $row] bound v
                    if {$bound} {dict set inner $p $v} elseif {$v ne "_"} {lappend back $p $v}
                }
                foreach res [Solve $body [list $inner]] {
                    set r $row
                    set ok 1
                    foreach {p v} $back {
                        if {![dict exists $res $p]} {set ok 0; break}
                        dict set r $v [dict get $res $p]
                    }
                    if {$ok && ![dict exists $seen $r]} {
                        dict set seen $r 1
                        lappend out $r
                    }
                }
            }
        }
        incr depth -1
        return $out
    }
    set b [lindex $args 0]
    set x [lindex $args 1]
    switch -- $name {
        page-ref {
            return [Solve [list [list vec [list $b {kw block/path-refs} {sym ?__p}]] \
                [list vec [list {sym ?__p} {kw block/name} [Lower $x]]]] $rows]
        }
        task {
            return [Solve [list [list vec [list $b {kw block/marker} {sym ?__m}]] \
                [list vec [list [list list [list {sym contains?} $x {sym ?__m}]]]]] $rows]
        }
        priority {
            return [Solve [list [list vec [list $b {kw block/priority} {sym ?__m}]] \
                [list vec [list [list list [list {sym contains?} $x {sym ?__m}]]]]] $rows]
        }
        page {
            return [Solve [list [list vec [list $b {kw block/page} {sym ?__p}]] \
                [list vec [list {sym ?__p} {kw block/name} [Lower $x]]]] $rows]
        }
        has-property - has-page-property {
            set out {}
            foreach row [Solve [list [list vec [list $b {kw block/properties} {sym ?__props}]]] $rows] {
                if {[dict exists [dict get $row ?__props] [lindex $x 1]]} {lappend out [dict remove $row ?__props]}
            }
            return $out
        }
        property - page-property {
            set want [lindex $args 2]
            set out {}
            foreach row [Solve [list [list vec [list $b {kw block/properties} {sym ?__props}]]] $rows] {
                set props [dict get $row ?__props]
                set row [dict remove $row ?__props]
                if {![dict exists $props [lindex $x 1]]} continue
                lassign [Term $want $row] bound v
                set have [dict get $props [lindex $x 1]]
                if {$bound} {
                    if {[ol::query::PropMatch $have $v]} {lappend out $row}
                } elseif {$v eq "_"} {
                    lappend out $row
                } else {
                    lappend out [dict replace $row $v $have]
                }
            }
            return $out
        }
        page-tags {
            return [Solve [list [list vec [list $b {kw block/tags} {sym ?__t}]] \
                [list vec [list {sym ?__t} {kw block/name} {sym ?__tn}]] \
                [list vec [list [list list [list {sym contains?} $x {sym ?__tn}]]]]] $rows]
        }
        all-page-tags {
            return [Solve [list [list vec [list {sym ?__e} {kw block/tags} $b]]] $rows]
        }
        between {
            set out {}
            foreach row [Solve [list [list vec [list $b {kw block/page} {sym ?__p}]] \
                [list vec [list {sym ?__p} {kw block/journal-day} {sym ?__d}]]] $rows] {
                lassign [Term $x $row] ab lo
                lassign [Term [lindex $args 2] $row] bb hi
                set d [dict get $row ?__d]
                if {$ab && $bb && $d >= $lo && $d <= $hi} {lappend out $row}
            }
            return $out
        }
        block-content {
            set out {}
            foreach row [Solve [list [list vec [list $b {kw block/content} {sym ?__c}]]] $rows] {
                lassign [Term $x $row] bound v
                if {$bound && [string first [string tolower $v] [string tolower [dict get $row ?__c]]] >= 0} {lappend out $row}
            }
            return $out
        }
        namespace {
            return [Solve [list [list vec [list $b {kw block/namespace} {sym ?__n}]] \
                [list vec [list {sym ?__n} {kw block/name} [Lower $x]]]] $rows]
        }
    }
    error "The query has the unknown rule \"$name\"."
}

proc ol::dl::Lower {form} {
    if {[lindex $form 0] eq "str"} {return [list str [string tolower [lindex $form 1]]]}
    return $form
}

# ---- The result ----------------------------------------------------------

proc ol::dl::Find {find rows} {
    set scalar 0
    set specs {}
    foreach f $find {
        lassign $f type v
        if {$type eq "sym" && $v eq "."} {set scalar 1; continue}
        if {$type eq "sym" && $v eq "..."} continue
        if {$type eq "vec"} {set f [lindex $v 0]; lassign $f type v}
        if {$type eq "list"} {
            set head [lindex [lindex $v 0] 1]
            lappend specs [list $head [lindex [lindex $v 1] 1]]
        } else {
            lappend specs [list var $v]
        }
    }
    set agg 0
    foreach s $specs {
        if {[lindex $s 0] ni {var pull}} {set agg 1}
    }
    set items {}
    if {$agg} {
        set cells {}
        foreach s $specs {
            lassign $s kind var
            set vals {}
            foreach row $rows {
                if {[dict exists $row $var]} {lappend vals [dict get $row $var]}
            }
            switch -- $kind {
                count {lappend cells [llength $vals]}
                count-distinct {lappend cells [llength [lsort -unique $vals]]}
                sum {set t 0; foreach x $vals {set t [expr {$t + $x}]}; lappend cells $t}
                min {lappend cells [lindex [lsort -dictionary $vals] 0]}
                max {lappend cells [lindex [lsort -dictionary $vals] end]}
                avg {
                    set t 0
                    foreach x $vals {set t [expr {$t + $x}]}
                    lappend cells [expr {[llength $vals] ? double($t) / [llength $vals] : 0}]
                }
                distinct {lappend cells [join [lsort -unique $vals] ", "]}
                default {lappend cells [lindex $vals 0]}
            }
        }
        return [list [list text [join $cells "   "]]]
    }
    set seen [dict create]
    foreach row $rows {
        set cells {}
        foreach s $specs {
            set var [lindex $s 1]
            if {[dict exists $row $var]} {lappend cells [dict get $row $var]} else {lappend cells ""}
        }
        if {[dict exists $seen $cells]} continue
        dict set seen $cells 1
        if {[llength $cells] == 1} {
            set v [lindex $cells 0]
            set k [string index $v 0]
            if {$k eq "B" && [string is integer -strict [string range $v 1 end]]} {
                lappend items [list block [string range $v 1 end]]
                continue
            }
            if {$k eq "P" && [info exists ::ol::graph::PN([string range $v 1 end])]} {
                lappend items [list page [string range $v 1 end]]
                continue
            }
        }
        set shown {}
        foreach v $cells {
            if {[string index $v 0] eq "P" && [info exists ::ol::graph::PN([string range $v 1 end])]} {
                set v [ol::graph::pagename [string range $v 1 end]]
            }
            if {[string index $v 0] eq "B" && [string is integer -strict [string range $v 1 end]]} {
                set v [lindex [split [ol::graph::content [string range $v 1 end]] \n] 0]
            }
            lappend shown $v
        }
        lappend items [list text [join $shown "   "]]
    }
    return $items
}
