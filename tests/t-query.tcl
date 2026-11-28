# Simple queries and advanced queries on the sample graph.
set g [tmpgraph graph2]
ol::date::now_set 20261127
ol::graph::open $g
ol::graph::scanall
proc titles {res} {
    set out {}
    if {[dict get $res error] ne ""} {return "ERROR [dict get $res error]"}
    foreach it [dict get $res items] {
        lassign $it kind v
        switch -- $kind {
            block {lappend out [lindex [split [ol::graph::content $v] \n] 0]}
            page {lappend out "page:$v"}
            default {lappend out "text:$v"}
        }
    }
    return [lsort $out]
}
proc q {text} {return [titles [ol::query::run $text outliner]]}
proc adv {text} {return [titles [ol::query::run_form [ol::edn::read $text] outliner]]}
check "task" [q {(task TODO)}] {{TODO Read her notes} {TODO Write the parser tests}}
check "task two" [llength [q {(task TODO DOING)}]] 3
check "ref" [q {[[Reading list]]}] {{LATER [#A] Read [[Reading list]]}}
check "tag" [q {#books}] {{*The Mythical Man-Month* #books} ---}
check "and" [q {(and [[Outliner]] (task TODO DOING))}] {}
check "and path refs" [q {(and [[Projects/Outliner]] (task DOING))}] {{DOING Check [[Projects/Outliner]] and ((6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f))}}
check "or" [llength [q {(or (task DONE) (priority A))}]] 2
check "not" [q {(and (task TODO DOING LATER) (not (task TODO)))}] {{DOING Check [[Projects/Outliner]] and ((6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f))} {LATER [#A] Read [[Reading list]]}}
check "text" [q {"mythical"}] {{*The Mythical Man-Month* #books}}
check "property" [q {(property born 1815)}] {{Wrote the first program for the [[engine]]}}
check "page" [llength [q {(page Tcl)}]] 2
check "between" [llength [q {(and (task DONE TODO) (between -1d today))}]] 2
check "between journal name" [q {(and (task DONE) (between [[Nov 26th, 2026]] [[Nov 26th, 2026]]))}] {{DONE Buy tea}}
check "page-property" [q {(page-property type project)}] {page:outliner}
check "page-tags" [q {(page-tags software)}] {page:outliner}
check "namespace" [q {(namespace Projects)}] {page:projects/outliner}
check "error" [string match "ERROR*" [q {(frobnicate x)}]] 1
# Advanced queries.
check "datalog marker" [adv {[:find (pull ?b [*]) :where [?b :block/marker "TODO"]]}] {{TODO Read her notes} {TODO Write the parser tests}}
check "datalog map" [adv {{:title "Now" :query [:find (pull ?h [*]) :in $ ?start ?today :where [?h :block/marker ?marker] [(contains? #{"NOW" "DOING"} ?marker)] [?h :block/page ?p] [?p :block/journal? true] [?p :block/journal-day ?d] [(>= ?d ?start)] [(<= ?d ?today)]] :inputs [:14d :today]}}] {{DOING Check [[Projects/Outliner]] and ((6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f))}}
check "datalog refs" [adv {[:find (pull ?b [*]) :where [?b :block/refs ?p] [?p :block/name "reading list"]]}] {{LATER [#A] Read [[Reading list]]}}
check "datalog rule task" [llength [adv {[:find (pull ?b [*]) :where (task ?b #{"TODO" "DOING"})]}]] 3
check "datalog page-ref" [llength [adv {[:find (pull ?b [*]) :where (page-ref ?b "tcl")]}]] 7
check "datalog not" [adv {[:find (pull ?b [*]) :where (task ?b #{"TODO"}) (not [?b :block/scheduled _])]}] {}
check "datalog or" [llength [adv {[:find (pull ?b [*]) :where (or [?b :block/marker "DONE"] [?b :block/priority "A"])]}]] 2
check "datalog pages" [adv {[:find (pull ?p [*]) :where [?p :block/journal? true]]}] {{page:nov 26th, 2026} {page:nov 27th, 2026}}
check "datalog property" [adv {[:find (pull ?b [*]) :where [?b :block/properties ?props] [(get ?props "born") ?v] [(= ?v "1815")]]}] {{Wrote the first program for the [[engine]]}}
check "datalog property rule" [adv {[:find (pull ?b [*]) :where (property ?b :born "1815")]}] {{Wrote the first program for the [[engine]]}}
check "datalog count" [adv {[:find (count ?b) :where [?b :block/marker _]]}] {text:5}
check "datalog string fn" [adv {[:find (pull ?b [*]) :where [?b :block/content ?c] [(clojure.string/includes? ?c "Mythical")]]}] {{*The Mythical Man-Month* #books}}
check "datalog current page" [llength [adv {{:query [:find (pull ?b [*]) :in $ ?page :where [?b :block/page ?p] [?p :block/name ?page] [?b :block/marker _]] :inputs [:current-page]}}]] 0
check "datalog user rule" [adv {{:query [:find (pull ?b [*]) :in $ % :where (open ?b)] :inputs [[[(open ?b) [?b :block/marker "LATER"]]]]}}] {{LATER [#A] Read [[Reading list]]}}
check "datalog scheduled" [adv {[:find (pull ?b [*]) :where [?b :block/scheduled ?d] [(> ?d 20261129)]]}] {{TODO Read her notes}}
check "datalog error" [string match "ERROR*" [adv {[:find ?b :where (nope ?b)]}]] 1
