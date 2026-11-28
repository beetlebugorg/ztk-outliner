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
    set chunks {}
    set stack {}
    set unit ""
    set regular 1
    set cur {}          ;# source lines of the open chunk
    set body {}         ;# content lines of the open chunk
    set kind pre
    set level 1
    set prefix ""
    set fence 0
    set indents {}
    foreach line $lines {
        set l [string trimright $line \r]
        if {!$fence && [regexp {^([ \t]*)-( (.*))?$} $l -> ws rest text]} {
            # A new block. Close the open chunk first.
            if {[llength $cur] || $kind eq "block"} {
                lappend chunks [Close $kind $level $cur $body]
            }
            set w [width $ws]
            while {[llength $stack] && [lindex $stack end] >= $w} {
                set stack [lrange $stack 0 end-1]
            }
            lappend stack $w
            set level [llength $stack]
            lappend indents $level $ws
            set kind block
            set prefix "$ws  "
            set cur [list $line]
            set body [list $text]
            set fence [IsFence $text]
            continue
        }
        lappend cur $line
        if {$kind eq "block"} {
            set n [string length $prefix]
            if {[string equal -length $n $prefix $l]} {
                set c [string range $l $n end]
            } elseif {$fence} {
                set c $l
            } else {
                set c [string trimleft $l]
            }
            lappend body $c
            if {[IsFence [string trimleft $c]]} {set fence [expr {!$fence}]}
        } else {
            lappend body $l
        }
    }
    if {[llength $cur] || $kind eq "block"} {
        lappend chunks [Close $kind $level $cur $body]
    }
    # Find the indent unit and check that the file is regular.
    foreach {lv ws} $indents {
        if {$lv == 2 && $unit eq ""} {set unit $ws}
    }
    foreach {lv ws} $indents {
        if {$ws ne [string repeat $unit [expr {$lv - 1}]]} {set regular 0; break}
    }
    if {$unit eq ""} {set unit "\t"}
    return [dict create chunks $chunks unit $unit regular $regular]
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
