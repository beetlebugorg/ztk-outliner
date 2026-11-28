# Outliner: commands that the web build of ztk does not have. The web
# bundle loads this file first. A desktop build does not load it.
# SPDX-License-Identifier: AGPL-3.0-or-later

if {![llength [info commands ::file]]} {
    # The path commands of "file", as text operations. The files of the
    # graph are in memory (ol::fs).
    proc ::file {sub args} {
        set p [lindex $args 0]
        switch -- $sub {
            join {
                set out ""
                foreach a $args {
                    if {[string index $a 0] eq "/" || $out eq ""} {
                        set out $a
                    } else {
                        set out "[string trimright $out /]/$a"
                    }
                }
                return $out
            }
            tail {return [lindex [split [string trimright $p /] /] end]}
            dirname {
                set i [string last / [string trimright $p /]]
                if {$i < 0} {return .}
                if {$i == 0} {return /}
                return [string range $p 0 [expr {$i - 1}]]
            }
            extension {
                set t [lindex [split $p /] end]
                set i [string last . $t]
                if {$i <= 0} {return ""}
                return [string range $t $i end]
            }
            rootname {
                set t [lindex [split $p /] end]
                set i [string last . $t]
                if {$i <= 0} {return $p}
                return [string range $p 0 end-[expr {[string length $t] - $i}]]
            }
            split {
                set out {}
                if {[string index $p 0] eq "/"} {lappend out /}
                foreach part [split $p /] {if {$part ne ""} {lappend out $part}}
                return $out
            }
            normalize - nativename {return $p}
            exists {return [info exists ::ol::fs::VF($p)]}
            isdirectory - isfile {return 0}
            mkdir - delete {return}
        }
        error "the web build has no \"file $sub\""
    }
}

if {![llength [info commands ::encoding]]} {
    # UTF-8 only: convertfrom gives the text of bytes, convertto the bytes.
    proc ::encoding {sub args} {
        set data [lindex $args end]
        switch -- $sub {
            convertfrom {
                binary scan $data cu* bytes
                set out ""
                set n [llength $bytes]
                for {set i 0} {$i < $n} {incr i} {
                    set b [lindex $bytes $i]
                    if {$b < 0x80} {
                        set c $b
                    } elseif {$b < 0xe0} {
                        set c [expr {(($b & 0x1f) << 6) | ([lindex $bytes [incr i]] & 0x3f)}]
                    } elseif {$b < 0xf0} {
                        set c [expr {(($b & 0x0f) << 12) | (([lindex $bytes [incr i]] & 0x3f) << 6) | ([lindex $bytes [incr i]] & 0x3f)}]
                    } else {
                        set c [expr {(($b & 0x07) << 18) | (([lindex $bytes [incr i]] & 0x3f) << 12) | (([lindex $bytes [incr i]] & 0x3f) << 6) | ([lindex $bytes [incr i]] & 0x3f)}]
                    }
                    append out [format %c $c]
                }
                return $out
            }
            convertto {
                set out {}
                foreach ch [split $data ""] {
                    set c [scan $ch %c]
                    if {$c < 0x80} {
                        lappend out $c
                    } elseif {$c < 0x800} {
                        lappend out [expr {0xc0 | ($c >> 6)}] [expr {0x80 | ($c & 0x3f)}]
                    } elseif {$c < 0x10000} {
                        lappend out [expr {0xe0 | ($c >> 12)}] [expr {0x80 | (($c >> 6) & 0x3f)}] [expr {0x80 | ($c & 0x3f)}]
                    } else {
                        lappend out [expr {0xf0 | ($c >> 18)}] [expr {0x80 | (($c >> 12) & 0x3f)}] [expr {0x80 | (($c >> 6) & 0x3f)}] [expr {0x80 | ($c & 0x3f)}]
                    }
                }
                return [binary format c* $out]
            }
        }
        error "the web build has no \"encoding $sub\""
    }
}
