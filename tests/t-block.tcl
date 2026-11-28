# Block analysis, inline markup, dates, and EDN.
set N \n
set a [ol::block::analyze "TODO \[#A\] Call \[\[Ada Lovelace\]\] #people, then #\[\[The Port\]\].${N}id:: 6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f${N}tags:: x, \[\[Y Z\]\]${N}SCHEDULED: <2026-11-28 Sat>" md]
check marker [dict get $a marker] TODO
check priority [dict get $a priority] A
check title [dict get $a title] {Call [[Ada Lovelace]] #people, then #[[The Port]].}
check refs [dict get $a refs] {{ada lovelace} people {the port} x {y z}}
check tags [dict get $a tags] {people {the port} x {y z}}
check uuid [dict get $a uuid] 6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f
check scheduled [dict get $a scheduled] 20261128
check "code has no ref" [dict get [ol::block::analyze {a `[[x]]` b} md] refs] {}
check "heading" [dict get [ol::block::analyze {## DONE x} md] heading] 2
check "heading marker" [dict get [ol::block::analyze {## DONE x} md] marker] DONE
set o [ol::block::analyze "a${N}:PROPERTIES:${N}:id: 7a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d${N}:born: 1815${N}:END:" org]
check "org props" [dict get $o props] {id 7a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d born 1815}
check setprop [ol::block::setprop "a${N}b:: 1" md collapsed true] "a${N}b:: 1${N}collapsed:: true"
check "setprop remove" [ol::block::setprop "a${N}b:: 1${N}collapsed:: true" md collapsed ""] "a${N}b:: 1"
check "setprop org" [ol::block::setprop "a${N}body" org id 5] "a${N}:PROPERTIES:${N}:id: 5${N}:END:${N}body"
check setmarker [ol::block::setmarker "## TODO x${N}y" md DONE] "## DONE x${N}y"
check "setmarker none" [ol::block::setmarker "TODO x" md ""] x
check cycle [ol::block::cyclemarker "" now] LATER
set segs [ol::block::inline {a **b** [[P q]] #t `c` ((6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f)) [l](http://x)} md]
set plain ""
foreach s $segs {append plain [lindex $s 0]}
check "inline plain" $plain {a b [[P q]] #t c ((6563a1b2-0f5e-4c3a-9d1e-2b7c8a9d0e1f)) l}
check "inline bold" [lindex $segs 1] {b bold {}}
check "inline page" [lindex $segs 4] {{P q} link {page {P q}}}
check "snake case" [ol::block::plain {a_b_c and x*y*z} md] {a_b_c and x*y*z}
check "org inline" [ol::block::plain {a *b* /i/ ~c~ [[http://x][l]]} org] {a b i c l}
# Dates.
check "format" [ol::date::format_day 20261127 "MMM do, yyyy"] "Nov 27th, 2026"
check "format2" [ol::date::format_day 20260301 "EEEE, dd/MM/yyyy"] "Sunday, 01/03/2026"
check "parse" [ol::date::parse_day "Nov 27th, 2026" "MMM do, yyyy"] 20261127
check "parse file" [ol::date::parse_day 2026_11_27 yyyy_MM_dd] 20261127
check "parse bad" [ol::date::parse_day "Nov 31st, 2026" "MMM do, yyyy"] ""
check "add" [ol::date::add 20261231 1] 20270101
check "add back" [ol::date::add 20260301 -1] 20260228
check "weekday" [ol::date::weekday 20261127] 5
check "stamp" [ol::date::stamp 20261127] "<2026-11-27 Fri>"
# EDN.
check "edn" [ol::edn::read {{:a 1 :b [x "s" #{:k}] ; c
 :d (f ?x) :e true}}] {map {{kw a} {num 1} {kw b} {vec {{sym x} {str s} {set {{kw k}}}}} {kw d} {list {{sym f} {sym ?x}}} {kw e} {bool 1}}}
check "edn write" [ol::edn::write [ol::edn::read {[:find (pull ?b [*]) :where [?b :block/marker "TODO"]]}]] {[:find (pull ?b [*]) :where [?b :block/marker "TODO"]]}
