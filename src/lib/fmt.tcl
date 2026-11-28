# Outliner: the file format layer.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# A file is a list of chunks. Each chunk is one block or the text before
# the first block. A chunk keeps its source text, so a file with no edit
# serializes to the same bytes. The block rules follow the outline mode of
# Logseq (deps/graph-parser, mldoc): a Markdown block starts with "- ",
# an Org block starts with a headline.

namespace eval ol::fmt {}

# Gives the format name for a file path: md, org, or "" for other files.
proc ol::fmt::of {path} {
    switch -- [string tolower [file extension $path]] {
        .md - .markdown { return md }
        .org { return org }
    }
    return ""
}

# Gives the width of an indent string. A tab counts as 4 columns.
proc ol::fmt::width {ws} {
    set w 0
    foreach c [split $ws ""] {
        if {$c eq "\t"} {incr w 4} else {incr w}
    }
    return $w
}

# Parses file text. The result is a dict:
#   eol     1 when the text ends with a newline
#   crlf    1 when the lines end with CR LF
#   unit    the indent string of one level ("" when the file has one level)
#   regular 1 when each block indent is a whole multiple of the unit
#   chunks  a list of {kind level src content}
# kind is head (blank text before the first block), pre (text before the
# first block), or block.
proc ol::fmt::parse {text format} {
    set crlf [expr {[string first "\r\n" $text] >= 0}]
    set lines [split $text \n]
    set eol 0
    if {[llength $lines] > 0 && [lindex $lines end] eq ""} {
        set eol 1
        set lines [lrange $lines 0 end-1]
    }
    if {$text eq ""} {set lines {}}
    if {$format eq "org"} {
        set r [ParseOrg $lines]
    } else {
        set r [ParseMd $lines]
    }
    dict set r eol $eol
    dict set r crlf $crlf
    return $r
}

proc ol::fmt::ParseMd {lines} {
    # One regular expression finds each line that can start a block. The
    # text between two starts is one block, so the work in Tcl is per
    # block and not per line.
    set body [join $lines \n]
    set chunks {}
    set stack {}
    set unit ""
    set regular 1
    set indents {}
    set starts {}
    foreach m [regexp -all -inline -indices -line {^[ \t]*-(?: |\r?$)} $body] {
        lappend starts [lindex $m 0]
    }
    set n [llength $starts]
    set end [string length $body]
    set first [expr {$n ? [lindex $starts 0] : $end + 1}]
    if {$first > 0} {
        # The text before the first block.
        set src [string range $body 0 [expr {$first - 2}]]
        set pl {}
        foreach l [split $src \n] {lappend pl [string trimright $l \r]}
        lappend chunks [Close pre 1 [list $src] $pl]
        lset chunks end 2 $src
    }
    set i 0
    while {$i < $n} {
        set a [lindex $starts $i]
        incr i
        set b [expr {$i < $n ? [lindex $starts $i] - 2 : $end - 1}]
        set src [string range $body $a $b]
        if {[string first ``` $src] >= 0 || [string first ~~~ $src] >= 0} {
            # A code fence can hide the start of the next block.
            while {$i < $n && [OpenFence $src]} {
                incr i
                set b [expr {$i < $n ? [lindex $starts $i] - 2 : $end - 1}]
                set src [string range $body $a $b]
            }
        }
        set dash [string first - $src]
        set ws [string range $src 0 [expr {$dash - 1}]]
        if {$ws eq ""} {
            set w 0
        } else {
            set w [string length [string map [list \t "    "] $ws]]
        }
        while {[llength $stack] && [lindex $stack end] >= $w} {
            set stack [lrange $stack 0 end-1]
        }
        lappend stack $w
        set level [llength $stack]
        if {$level > 1 || $ws ne ""} {lappend indents $level $ws}
        if {[string first \n $src] < 0} {
            set content [string trimright [string range $src [expr {$dash + 2}] end] \r]
        } else {
            set content [Content $src $dash $ws]
        }
        lappend chunks [list block $level $src $content]
    }
    foreach {lv ws} $indents {
        if {$lv == 2 && $unit eq ""} {set unit $ws}
    }
    foreach {lv ws} $indents {
        if {$ws ne [string repeat $unit [expr {$lv - 1}]]} {set regular 0; break}
    }
    if {$unit eq ""} {set unit "\t"}
    return [dict create chunks $chunks unit $unit regular $regular]
}

# Gives the content of a block of many lines from its source text.
proc ol::fmt::Content {src dash ws} {
    set prefix "$ws  "
    set plen [string length $prefix]
    set body {}
    set fence 0
    set k 0
    foreach line [split $src \n] {
        set l [string trimright $line \r]
        if {$k == 0} {
            set c [string range $l [expr {$dash + 2}] end]
            set fence [IsFence $c]
        } else {
            if {[string equal -length $plen $prefix $l]} {
                set c [string range $l $plen end]
            } elseif {$fence} {
                set c $l
            } else {
                set c [string trimleft $l]
            }
            if {[IsFence [string trimleft $c]]} {set fence [expr {!$fence}]}
        }
        lappend body $c
        incr k
    }
    while {[llength $body] > 1 && [string trim [lindex $body end]] eq ""} {
        set body [lrange $body 0 end-1]
    }
    return [join $body \n]
}

# Tells if the source text of a block ends inside a code fence.
proc ol::fmt::OpenFence {src} {
    set fence 0
    set k 0
    foreach line [split $src \n] {
        set l [string trimright $line \r]
        if {$k == 0} {
            set d [string first - $l]
            set fence [IsFence [string range $l [expr {$d + 2}] end]]
        } elseif {[IsFence [string trimleft $l]]} {
            set fence [expr {!$fence}]
        }
        incr k
    }
    return $fence
}

# Tells if a content line opens or closes a code fence.
proc ol::fmt::IsFence {text} {
    if {[string match "```*" $text] || [string match "~~~*" $text]} {
        # A line with an opening and a closing fence is no fence line.
        set f [string range $text 0 2]
        return [expr {[string first $f $text 3] < 0}]
    }
    return 0
}

proc ol::fmt::Close {kind level cur body} {
    set src [join $cur \n]
    # Drop the blank lines at the end of the content.
    while {[llength $body] > 1 && [string trim [lindex $body end]] eq ""} {
        set body [lrange $body 0 end-1]
    }
    set content [join $body \n]
    if {$kind eq "pre"} {
        if {[string trim $content] eq ""} {
            return [list head 1 $src ""]
        }
        return [list pre 1 $src [string trimright $content]]
    }
    return [list block $level $src $content]
}

proc ol::fmt::ParseOrg {lines} {
    set chunks {}
    set stack {}
    set regular 1
    set cur {}
    set body {}
    set kind pre
    set level 1
    set example 0
    foreach line $lines {
        set l [string trimright $line \r]
        if {!$example && [regexp {^(\*+)( (.*))?$} $l -> stars rest text]} {
            if {[llength $cur] || $kind eq "block"} {
                lappend chunks [Close $kind $level $cur $body]
            }
            set w [string length $stars]
            while {[llength $stack] && [lindex $stack end] >= $w} {
                set stack [lrange $stack 0 end-1]
            }
            lappend stack $w
            set level [llength $stack]
            if {$level != $w} {set regular 0}
            set kind block
            set cur [list $line]
            set body [list $text]
            continue
        }
        set u [string toupper [string trimleft $l]]
        if {[string match "#+BEGIN_*" $u]} {set example 1}
        if {[string match "#+END_*" $u]} {set example 0}
        lappend cur $line
        lappend body $l
    }
    if {[llength $cur] || $kind eq "block"} {
        lappend chunks [Close $kind $level $cur $body]
    }
    return [dict create chunks $chunks unit * regular $regular]
}

# Gives the source text of one block from its level and its content.
proc ol::fmt::blocksrc {format kind level content unit} {
    if {$kind ne "block"} {return $content}
    set lines [split $content \n]
    set first [lindex $lines 0]
    if {$format eq "org"} {
        set out [list [string trimright "[string repeat * $level] $first"]]
        foreach l [lrange $lines 1 end] {lappend out $l}
        return [join $out \n]
    }
    set ind [string repeat $unit [expr {$level - 1}]]
    if {$first eq ""} {
        set out [list "$ind-"]
    } else {
        set out [list "$ind- $first"]
    }
    foreach l [lrange $lines 1 end] {
        if {$l eq ""} {lappend out ""} else {lappend out "$ind  $l"}
    }
    return [join $out \n]
}

# Joins chunk sources into file text. srcs is the list of source texts.
proc ol::fmt::join_file {srcs eol crlf} {
    set text [join $srcs \n]
    if {$eol || ([llength $srcs] && $text ne "")} {
        if {$eol} {append text \n}
    }
    return $text
}
