# Outliner: dates of journals.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# A day is a number such as 20261127, as in :block/journal-day of Logseq.
# The format tokens are the tokens that Logseq accepts for
# :journal/page-title-format (cljs-time): yyyy, yy, MMMM, MMM, MM, M, dd, d,
# do, EEEE, EEE, E.

namespace eval ol::date {
    variable months {January February March April May June July August September October November December}
    variable days {Sunday Monday Tuesday Wednesday Thursday Friday Saturday}
    variable now ""
}

# Gives the Julian day number of a date.
proc ol::date::jdn {y m d} {
    set a [expr {(14 - $m) / 12}]
    set yy [expr {$y + 4800 - $a}]
    set mm [expr {$m + 12 * $a - 3}]
    return [expr {$d + (153 * $mm + 2) / 5 + 365 * $yy + $yy / 4 - $yy / 100 + $yy / 400 - 32045}]
}

proc ol::date::fromjdn {j} {
    set a [expr {$j + 32044}]
    set b [expr {(4 * $a + 3) / 146097}]
    set c [expr {$a - 146097 * $b / 4}]
    set d [expr {(4 * $c + 3) / 1461}]
    set e [expr {$c - 1461 * $d / 4}]
    set m [expr {(5 * $e + 2) / 153}]
    set day [expr {$e - (153 * $m + 2) / 5 + 1}]
    set month [expr {$m + 3 - 12 * ($m / 10)}]
    set year [expr {100 * $b + $d - 4800 + $m / 10}]
    return [list $year $month $day]
}

proc ol::date::split {day} {
    scan $day %4d%2d%2d y m d
    return [list $y $m $d]
}

proc ol::date::join {y m d} {
    return [format %04d%02d%02d $y $m $d]
}

# Adds a count of days to a day.
proc ol::date::add {day n} {
    lassign [split $day] y m d
    return [join {*}[fromjdn [expr {[jdn $y $m $d] + $n}]]]
}

# Gives the weekday of a day: 0 is Sunday.
proc ol::date::weekday {day} {
    lassign [split $day] y m d
    return [expr {([jdn $y $m $d] + 1) % 7}]
}

# Tells if a day number is a real date.
proc ol::date::valid {y m d} {
    if {$m < 1 || $m > 12 || $d < 1 || $d > 31} {return 0}
    return [expr {[fromjdn [jdn $y $m $d]] eq [list $y $m $d]}]
}

proc ol::date::today {} {
    variable now
    if {$now ne ""} {return $now}
    if {[llength [info commands ::clock]]} {
        return [clock format [clock seconds] -format %Y%m%d]
    }
    return 20260101
}

proc ol::date::ordinal {d} {
    if {$d % 100 >= 11 && $d % 100 <= 13} {return "${d}th"}
    switch -- [expr {$d % 10}] {
        1 {return "${d}st"}
        2 {return "${d}nd"}
        3 {return "${d}rd"}
    }
    return "${d}th"
}

# Splits a format into its tokens. Text in single quotes is literal.
proc ol::date::Tokens {fmt} {
    set out {}
    set n [string length $fmt]
    set i 0
    while {$i < $n} {
        set matched 0
        foreach t {yyyy yy MMMM MMM MM M do dd d EEEE EEE E} {
            set len [string length $t]
            if {[string range $fmt $i [expr {$i + $len - 1}]] eq $t} {
                lappend out $t
                incr i $len
                set matched 1
                break
            }
        }
        if {$matched} continue
        set c [string index $fmt $i]
        if {$c eq "'"} {
            set j [string first ' $fmt [expr {$i + 1}]]
            if {$j < 0} {set j $n}
            lappend out [list lit [string range $fmt [expr {$i + 1}] [expr {$j - 1}]]]
            set i [expr {$j + 1}]
        } else {
            lappend out [list lit $c]
            incr i
        }
    }
    return $out
}

# Formats a day with a format such as "MMM do, yyyy".
proc ol::date::format_day {day fmt} {
    variable months
    variable days
    lassign [split $day] y m d
    set s ""
    foreach t [Tokens $fmt] {
        switch -- $t {
            yyyy {append s [format %04d $y]}
            yy {append s [format %02d [expr {$y % 100}]]}
            MMMM {append s [lindex $months [expr {$m - 1}]]}
            MMM {append s [string range [lindex $months [expr {$m - 1}]] 0 2]}
            MM {append s [format %02d $m]}
            M {append s $m}
            do {append s [ordinal $d]}
            dd {append s [format %02d $d]}
            d {append s $d}
            EEEE {append s [lindex $days [weekday $day]]}
            EEE - E {append s [string range [lindex $days [weekday $day]] 0 2]}
            default {append s [lindex $t 1]}
        }
    }
    return $s
}

# Parses a text with a format. Gives the day, or "" when it does not match.
proc ol::date::parse_day {text fmt} {
    variable months
    variable days
    set re "^"
    set order {}
    foreach t [Tokens $fmt] {
        switch -- $t {
            yyyy {append re {(\d\d\d\d)}; lappend order y}
            yy {append re {(\d\d)}; lappend order yy}
            MMMM - MMM {append re {([A-Za-z]+)}; lappend order mon}
            MM {append re {(\d\d)}; lappend order m}
            M {append re {(\d\d?)}; lappend order m}
            do {append re {(\d\d?)(?:st|nd|rd|th)}; lappend order d}
            dd {append re {(\d\d)}; lappend order d}
            d {append re {(\d\d?)}; lappend order d}
            EEEE - EEE - E {append re {[A-Za-z]+}}
            default {
                set lit [lindex $t 1]
                append re [regsub -all {[][{}()*+?.\\^$|]} $lit {\\&}]
            }
        }
    }
    append re "$"
    set m [regexp -inline -nocase -- $re $text]
    if {![llength $m]} {return ""}
    set y 0; set mo 0; set d 0
    foreach name $order v [lrange $m 1 end] {
        switch -- $name {
            y {scan $v %d y}
            yy {scan $v %d y; incr y 2000}
            m {scan $v %d mo}
            d {scan $v %d d}
            mon {
                set k 0
                foreach full $months {
                    incr k
                    if {[string equal -nocase $v $full] || [string equal -nocase $v [string range $full 0 2]]} {set mo $k}
                }
            }
        }
    }
    if {![valid $y $mo $d]} {return ""}
    return [join $y $mo $d]
}

# Parses a journal title with the formats that Logseq tries.
proc ol::date::journal_day {title fmt} {
    foreach f [list $fmt "MMM do, yyyy" "yyyy-MM-dd" "yyyy_MM_dd"] {
        set d [parse_day $title $f]
        if {$d ne ""} {return $d}
    }
    return ""
}

# Gives the text of an Org timestamp, such as <2026-11-27 Fri>.
proc ol::date::stamp {day} {
    variable days
    lassign [split $day] y m d
    return [format "<%04d-%02d-%02d %s>" $y $m $d [string range [lindex $days [weekday $day]] 0 2]]
}

# Sets a fixed day for today. A test uses it. An empty day uses the clock.
proc ol::date::now_set {day} {
    variable now
    set now $day
}
