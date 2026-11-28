# Outliner: a reader for EDN, the data format of config.edn and of queries.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# A value is a list of a type and its data:
#   {nil} {bool 1} {num 12} {str text} {kw name} {sym name}
#   {vec items} {list items} {set items} {map {key value ...}}
# A keyword has no colon in its name. The reader discards comments, commas,
# #_ forms, and the tag of a tagged literal.

namespace eval ol::edn {}

# Reads the first form of a text.
proc ol::edn::read {text} {
    set pos 0
    set v [Form $text pos]
    if {$v eq ""} {return {nil}}
    return $v
}

# Reads each form of a text.
proc ol::edn::readall {text} {
    set pos 0
    set out {}
    while {1} {
        set v [Form $text pos]
        if {$v eq ""} break
        lappend out $v
    }
    return $out
}

proc ol::edn::Skip {text posVar} {
    upvar 1 $posVar pos
    set n [string length $text]
    while {$pos < $n} {
        set c [string index $text $pos]
        if {$c eq ";"} {
            set e [string first \n $text $pos]
            if {$e < 0} {set pos $n} else {set pos [expr {$e + 1}]}
        } elseif {$c eq "," || [string is space $c]} {
            incr pos
        } else {
            break
        }
    }
}

# Reads one form. Gives "" at the end of the text or at a closing bracket.
proc ol::edn::Form {text posVar} {
    upvar 1 $posVar pos
    Skip $text pos
    set n [string length $text]
    if {$pos >= $n} {return ""}
    set c [string index $text $pos]
    switch -- $c {
        "(" {incr pos; return [list list [Seq $text pos ")"]]}
        "\[" {incr pos; return [list vec [Seq $text pos "\]"]]}
        "\{" {incr pos; return [list map [Seq $text pos "\}"]]}
        ")" - "\]" - "\}" {return ""}
        "\"" {
            incr pos
            set s ""
            while {$pos < $n} {
                set ch [string index $text $pos]
                if {$ch eq "\\"} {
                    incr pos
                    set e [string index $text $pos]
                    switch -- $e {
                        n {append s \n}
                        t {append s \t}
                        r {append s \r}
                        default {append s $e}
                    }
                } elseif {$ch eq "\""} {
                    break
                } else {
                    append s $ch
                }
                incr pos
            }
            incr pos
            return [list str $s]
        }
        "#" {
            set d [string index $text [expr {$pos + 1}]]
            if {$d eq "\{"} {
                incr pos 2
                return [list set [Seq $text pos "\}"]]
            }
            if {$d eq "_"} {
                incr pos 2
                Form $text pos
                return [Form $text pos]
            }
            # A tagged literal: skip the tag and give the form.
            incr pos
            Token $text pos
            return [Form $text pos]
        }
        "'" - "`" - "~" - "@" - "^" {
            incr pos
            return [Form $text pos]
        }
    }
    set tok [Token $text pos]
    if {$tok eq "nil"} {return {nil}}
    if {$tok eq "true"} {return {bool 1}}
    if {$tok eq "false"} {return {bool 0}}
    if {[string index $tok 0] eq ":"} {return [list kw [string range $tok 1 end]]}
    if {[regexp {^[-+]?\d+(\.\d+)?([eE][-+]?\d+)?[NM]?$} $tok]} {
        set tok [string trimright $tok NM]
        if {[regexp {^([-+]?)0+(\d)} $tok -> sign rest] && ![string match *.* $tok]} {
            # A number with leading zeros stays decimal.
            set tok $sign[string trimleft [string trimleft $tok +-] 0]
            if {$tok eq "" || $tok eq "-"} {set tok 0}
        }
        return [list num $tok]
    }
    if {[string index $tok 0] eq "\\"} {return [list str [string range $tok 1 end]]}
    return [list sym $tok]
}

proc ol::edn::Token {text posVar} {
    upvar 1 $posVar pos
    set start $pos
    set n [string length $text]
    while {$pos < $n} {
        set c [string index $text $pos]
        if {[string is space $c] || $c in {, ( ) [ ] \{ \} \" ;}} break
        incr pos
    }
    if {$pos == $start} {incr pos}
    return [string range $text $start [expr {$pos - 1}]]
}

proc ol::edn::Seq {text posVar close} {
    upvar 1 $posVar pos
    set out {}
    while {1} {
        set v [Form $text pos]
        if {$v eq ""} break
        lappend out $v
    }
    # Step over the closing bracket.
    if {[string index $text $pos] eq $close} {incr pos}
    return $out
}

# Gives the value of a key of a map form. The key is a keyword name.
proc ol::edn::get {map key {default ""}} {
    if {[lindex $map 0] ne "map"} {return $default}
    foreach {k v} [lindex $map 1] {
        if {[lindex $k 0] eq "kw" && [lindex $k 1] eq $key} {return $v}
    }
    return $default
}

# Gives the plain text of a scalar form, or the default.
proc ol::edn::scalar {form {default ""}} {
    switch -- [lindex $form 0] {
        str - num - kw - sym - bool {return [lindex $form 1]}
    }
    return $default
}

# Writes a form as EDN text.
proc ol::edn::write {form} {
    lassign $form type data
    switch -- $type {
        nil {return nil}
        bool {return [expr {$data ? "true" : "false"}]}
        num - sym {return $data}
        kw {return ":$data"}
        str {return "\"[string map [list \\ \\\\ \" \\\" \n \\n] $data]\""}
        vec {set o {}; foreach x $data {lappend o [write $x]}; return "\[[join $o " "]\]"}
        list {set o {}; foreach x $data {lappend o [write $x]}; return "([join $o " "])"}
        set {set o {}; foreach x $data {lappend o [write $x]}; return "#{[join $o " "]}"}
        map {set o {}; foreach x $data {lappend o [write $x]}; return "{[join $o " "]}"}
    }
    return nil
}
