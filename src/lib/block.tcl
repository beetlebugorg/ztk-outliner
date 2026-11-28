# Outliner: block analysis and inline markup.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The property, marker, and reference rules follow Logseq
# (deps/graph-parser: block.cljs, property.cljs, text.cljs).

namespace eval ol::block {
    variable markers {TODO DOING DONE LATER NOW WAITING WAIT CANCELED CANCELLED IN-PROGRESS}
    variable hidden {id collapsed logseq.order-list-type heading background-color created-at updated-at last-modified-at query-table query-properties query-sort-by query-sort-desc ls-type hl-type hl-page hl-stamp hl-color logseq.macro-name logseq.macro-arguments logseq.tldraw.page logseq.tldraw.shape}
    variable listprops {tags alias}
}

# Gives the page name in the form that the index uses.
proc ol::block::lc {name} {
    return [string tolower [string trim [string trim $name] /]]
}

# Removes code spans and code fences, so that their text gives no reference.
proc ol::block::nocode {text} {
    if {[string first ` $text] < 0} {return $text}
    regsub -all {```.*?```} $text "" text
    regsub -all {`[^`\n]*`} $text "" text
    return $text
}

# Gives the references of a text: {pages tags blockrefs}. pages has each
# page name of [[name]], #tag, and #[[name]], in lower case.
proc ol::block::refs {text} {
    set text [nocode $text]
    set pages {}
    set tags {}
    set brefs {}
    if {[string first {[[} $text] >= 0} {
        foreach {m name} [regexp -all -inline {\[\[([^\[\]\n]+)\]\]} $text] {
            if {[string match "http*://*" $name] || [string match "file:*" $name]} continue
            lappend pages [lc $name]
        }
        # Org links have the form [[target][label]].
        foreach {m name} [regexp -all -inline {\[\[([^\[\]\n]+)\]\[[^\]\n]*\]\]} $text] {
            if {[string match "*:*" $name] && ![string match "page:*" $name]} continue
            lappend pages [lc $name]
        }
    }
    if {[string first # $text] >= 0} {
        foreach {m pre name} [regexp -all -inline {(^|[\s(,])#([^\s#,\[\]()]+)} $text] {
            set name [string trimright $name {.;:!?"'}]
            if {$name eq ""} continue
            lappend tags [lc $name]
            lappend pages [lc $name]
        }
        foreach {m name} [regexp -all -inline {#\[\[([^\[\]\n]+)\]\]} $text] {
            lappend tags [lc $name]
        }
    }
    if {[string first "((" $text] >= 0} {
        foreach {m id} [regexp -all -inline {\(\(([0-9a-fA-F]{8}-[0-9a-fA-F-]{27})\)\)} $text] {
            lappend brefs [string tolower $id]
        }
    }
    return [list $pages $tags $brefs]
}

# Splits a property value of a list property into its items.
proc ol::block::listvalue {value} {
    set out {}
    # A comma inside [[ ]] does not split.
    set depth 0
    set cur ""
    set n [string length $value]
    for {set i 0} {$i < $n} {incr i} {
        set c [string index $value $i]
        set two [string range $value $i [expr {$i + 1}]]
        if {$two eq {[[}} {incr depth}
        if {$two eq {]]}} {incr depth -1}
        if {$c eq "," && $depth <= 0} {
            lappend out $cur
            set cur ""
        } else {
            append cur $c
        }
    }
    lappend out $cur
    set res {}
    foreach item $out {
        set item [string trim $item]
        if {[regexp {^#?\[\[(.*)\]\]$} $item -> inner]} {set item $inner}
        set item [string trimleft $item #]
        if {$item ne ""} {lappend res $item}
    }
    return $res
}

# Analyzes the content of one block. The result is a dict:
#   title     the first line, with no marker and no priority
#   marker    TODO, DOING, and so on, or ""
#   priority  A, B, C, or ""
#   heading   the heading level 1 to 6, or 0
#   props     a dict of property name (lower case) to value text
#   refs      the page names that the block references (lower case, unique)
#   tags      the tag names (lower case)
#   brefs     the block ids that the block references
#   uuid      the value of the id property, or ""
#   collapsed 1 when the block is collapsed
#   scheduled, deadline   a day number such as 20261127, or 0
proc ol::block::analyze {content format {kind block}} {
    variable markers
    variable listprops
    set lines [split $content \n]
    set first [lindex $lines 0]
    set marker ""
    set priority ""
    set heading 0
    set props [dict create]
    set scheduled 0
    set deadline 0
    set title $first
    if {$kind eq "block"} {
        if {$format ne "org" && [regexp {^(#{1,6}) (.*)$} $title -> hashes rest]} {
            set heading [string length $hashes]
            set title $rest
        }
        if {[regexp {^([A-Z-]+)( (.*))?$} $title -> word sp rest] && $word in $markers} {
            set marker $word
            set title $rest
        }
        if {[regexp {^\[#([ABC])\]( (.*))?$} $title -> p sp rest]} {
            set priority $p
            set title $rest
        }
    }
    set reftext $content
    set infm 0
    set indrawer 0
    set fence 0
    set i -1
    foreach l $lines {
        incr i
        if {[string match "```*" $l]} {set fence [expr {!$fence}]; continue}
        if {$fence} continue
        if {$format eq "org"} {
            set t [string trim $l]
            if {$t eq ":PROPERTIES:"} {set indrawer 1; continue}
            if {$t eq ":END:"} {set indrawer 0; continue}
            if {$indrawer && [regexp {^:([^:\s]+):\s*(.*)$} $t -> k v]} {
                dict set props [string tolower $k] $v
                continue
            }
            if {$kind ne "block" && [regexp {^#\+([A-Za-z0-9_-]+):\s*(.*)$} $t -> k v]} {
                dict set props [string tolower $k] $v
                continue
            }
        } else {
            if {$kind ne "block" && $i == 0 && $l eq "---"} {set infm 1; continue}
            if {$infm} {
                if {$l eq "---"} {set infm 0; continue}
                if {[regexp {^([A-Za-z0-9_-]+):\s*(.*)$} $l -> k v]} {
                    dict set props [string tolower $k] $v
                }
                continue
            }
            if {[regexp {^\s*([^\s:`\[\]#]+)::(?:\s+(.*))?$} $l -> k v]} {
                # A block can have a property as its first line.
                dict set props [string tolower $k] [string trim $v]
                if {$i == 0} {set title ""}
                continue
            }
        }
        if {[string first "SCHEDULED:" $l] >= 0 && [regexp {SCHEDULED:\s*<(\d\d\d\d)-(\d\d)-(\d\d)} $l -> y m d]} {
            set scheduled "$y$m$d"
        }
        if {[string first "DEADLINE:" $l] >= 0 && [regexp {DEADLINE:\s*<(\d\d\d\d)-(\d\d)-(\d\d)} $l -> y m d]} {
            set deadline "$y$m$d"
        }
    }
    lassign [refs $reftext] pages tags brefs
    foreach k $listprops {
        if {[dict exists $props $k]} {
            foreach item [listvalue [dict get $props $k]] {
                lappend pages [lc $item]
                if {$k eq "tags"} {lappend tags [lc $item]}
            }
        }
    }
    set uuid ""
    if {[dict exists $props id]} {set uuid [string tolower [dict get $props id]]}
    set collapsed 0
    if {[dict exists $props collapsed] && [dict get $props collapsed] eq "true"} {set collapsed 1}
    return [dict create title $title marker $marker priority $priority heading $heading \
        props $props refs [lsort -unique $pages] tags [lsort -unique $tags] brefs $brefs \
        uuid $uuid collapsed $collapsed scheduled $scheduled deadline $deadline]
}

# Sets or removes one property in block content. An empty value removes it.
proc ol::block::setprop {content format key value} {
    set lines [split $content \n]
    if {$format eq "org"} {
        set out {}
        set done 0
        set indrawer 0
        set has 0
        foreach l $lines {
            set t [string trim $l]
            if {$t eq ":PROPERTIES:"} {set indrawer 1; set has 1; lappend out $l; continue}
            if {$indrawer && $t eq ":END:"} {
                if {!$done && $value ne ""} {lappend out ":$key: $value"}
                set done 1
                set indrawer 0
                lappend out $l
                continue
            }
            if {$indrawer && [regexp {^:([^:\s]+):} $t -> k] && [string equal -nocase $k $key]} {
                if {$value ne ""} {lappend out ":$key: $value"}
                set done 1
                continue
            }
            lappend out $l
        }
        if {!$has && $value ne ""} {
            set out [linsert $out 1 ":PROPERTIES:" ":$key: $value" ":END:"]
        }
        # Remove a drawer that is empty now.
        set s [join $out \n]
        regsub {\n:PROPERTIES:\n:END:} $s "" s
        return $s
    }
    set out {}
    set done 0
    set i -1
    foreach l $lines {
        incr i
        if {[regexp {^\s*([^\s:`\[\]#]+)::} $l -> k] && [string equal -nocase $k $key]} {
            if {$value ne "" && !$done} {lappend out "${key}:: $value"}
            set done 1
            continue
        }
        lappend out $l
    }
    if {!$done && $value ne ""} {lappend out "${key}:: $value"}
    return [join $out \n]
}

# Sets the task marker of block content. An empty marker removes it.
proc ol::block::setmarker {content format marker} {
    variable markers
    set nl [string first \n $content]
    if {$nl < 0} {set first $content; set rest ""} else {
        set first [string range $content 0 [expr {$nl - 1}]]
        set rest [string range $content $nl end]
    }
    set head ""
    if {$format ne "org" && [regexp {^(#{1,6} )(.*)$} $first -> head body]} {set first $body}
    if {[regexp {^([A-Z-]+)( (.*))?$} $first -> word sp body] && $word in $markers} {
        set first $body
    }
    if {$marker ne ""} {
        if {$first eq ""} {set first $marker} else {set first "$marker $first"}
    }
    return "$head$first$rest"
}

# Gives the next marker of a click on the checkbox or of Control-Enter.
proc ol::block::cyclemarker {marker workflow} {
    switch -- $marker {
        TODO {return DOING}
        DOING {return DONE}
        LATER {return NOW}
        NOW {return DONE}
        DONE {return ""}
    }
    return [expr {$workflow eq "todo" ? "TODO" : "LATER"}]
}

# ---- Inline markup -------------------------------------------------------

# Splits one line into segments. Each segment is {text styles action}.
# styles is a list of bold, italic, strike, mark, code, link, dim.
# action is "" or a list: {page NAME} {tag NAME} {url URL} {bref UUID}
# {macro NAME ARGS} {image URL}.
proc ol::block::inline {line format {styles {}}} {
    set out {}
    set n [string length $line]
    set i 0
    if {$format eq "org"} {
        set re {(~[^~\n]+~)|(=[^=\s][^=\n]*=)|(\[\[[^\[\]\n]+\]\[[^\]\n]*\]\])|(\[\[[^\[\]\n]+\]\])|(\(\([0-9a-fA-F-]{36}\)\))|(\{\{[^\n]*?\}\})|(\*[^*\s][^*\n]*\*)|(\+[^+\s][^+\n]*\+)|(_[^_\s][^_\n]*_)|(#\[\[[^\[\]\n]+\]\])|((?:^|[\s(,])#[^\s#,\[\]()]+)|(https?://[^\s)\]]+)|(/[^/\s][^/\n]*/)}
        set kinds {code code orglink page bref macro bold strike under tagref tag url italic}
    } else {
        set re {(`[^`\n]+`)|(!?\[[^\]\n]*\]\([^)\n]+\))|(\[\[[^\[\]\n]+\]\])|(\(\([0-9a-fA-F-]{36}\)\))|(\{\{[^\n]*?\}\})|(\*\*[^\n]+?\*\*)|(~~[^\n]+?~~)|(==[^\n]+?==)|(\^\^[^\n]+?\^\^)|(#\[\[[^\[\]\n]+\]\])|((?:^|[\s(,])#[^\s#,\[\]()]+)|(https?://[^\s)\]]+)|(\*[^*\s][^*\n]*\*)|(_[^_\s][^_\n]*_)|(<[A-Za-z/][^>\n]*>)}
        set kinds {code mdlink page bref macro bold strike mark mark tagref tag url italic italic html}
    }
    while {$i < $n} {
        if {![regexp -indices -start $i -- $re $line all]} break
        lassign $all a b
        set tok [string range $line $a $b]
        # Find the kind of the token from its first characters.
        set kind [TokenKind $tok $format]
        if {$kind eq "tag"} {
            # The match can have one character before the #.
            set h [string first # $tok]
            incr a $h
            set tok [string range $tok $h end]
            set name [string trimright [string range $tok 1 end] {.;:!?"'}]
            set tok "#$name"
            set b [expr {$a + [string length $tok] - 1}]
            if {$name eq ""} {
                lappend out [list [string range $line $i $a] $styles ""]
                set i [expr {$a + 1}]
                continue
            }
        }
        if {$kind eq "italic" || $kind eq "under"} {
            # An underscore or a slash inside a word is no markup.
            set before [string index $line [expr {$a - 1}]]
            set after [string index $line [expr {$b + 1}]]
            if {[string is alnum -strict $before] || [string is alnum -strict $after]} {
                lappend out [list [string range $line $i $a] $styles ""]
                set i [expr {$a + 1}]
                continue
            }
        }
        if {$a > $i} {
            lappend out [list [string range $line $i [expr {$a - 1}]] $styles ""]
        }
        switch -- $kind {
            code {
                lappend out [list [string range $tok 1 end-1] [concat $styles code] ""]
            }
            mdlink {
                regexp {^(!?)\[([^\]]*)\]\(([^)]+)\)$} $tok -> bang label url
                set url [lindex [split [string trim $url]] 0]
                if {$bang eq "!"} {
                    if {$label eq ""} {set label [file tail $url]}
                    lappend out [list $label [concat $styles link] [list image $url]]
                } else {
                    if {$label eq ""} {set label $url}
                    foreach seg [inline $label $format [concat $styles link]] {
                        lappend out [list [lindex $seg 0] [lindex $seg 1] [list url $url]]
                    }
                }
            }
            orglink {
                regexp {^\[\[([^\]]+)\]\[([^\]]*)\]\]$} $tok -> url label
                if {$label eq ""} {set label $url}
                if {[regexp {^[a-z]+:} $url]} {
                    lappend out [list $label [concat $styles link] [list url $url]]
                } else {
                    lappend out [list $label [concat $styles link] [list page $url]]
                }
            }
            page {
                set name [string range $tok 2 end-2]
                if {[regexp {^https?://} $name]} {
                    lappend out [list $name [concat $styles link] [list url $name]]
                } else {
                    lappend out [list {[[} [concat $styles dim] [list page $name]]
                    lappend out [list $name [concat $styles link] [list page $name]]
                    lappend out [list {]]} [concat $styles dim] [list page $name]]
                }
            }
            bref {
                lappend out [list $tok [concat $styles link] [list bref [string tolower [string range $tok 2 end-2]]]]
            }
            macro {
                set body [string trim [string range $tok 2 end-2]]
                set name [lindex [split $body " "] 0]
                set args [string trim [string range $body [string length $name] end]]
                lappend out [list $tok [concat $styles code] [list macro [string tolower $name] $args]]
            }
            bold {
                set m [expr {$format eq "org" ? 1 : 2}]
                set inner [string range $tok $m end-$m]
                foreach seg [inline $inner $format [concat $styles bold]] {lappend out $seg}
            }
            strike {
                set m [expr {$format eq "org" ? 1 : 2}]
                foreach seg [inline [string range $tok $m end-$m] $format [concat $styles strike]] {lappend out $seg}
            }
            mark {
                foreach seg [inline [string range $tok 2 end-2] $format [concat $styles mark]] {lappend out $seg}
            }
            italic {
                foreach seg [inline [string range $tok 1 end-1] $format [concat $styles italic]] {lappend out $seg}
            }
            under {
                foreach seg [inline [string range $tok 1 end-1] $format [concat $styles under]] {lappend out $seg}
            }
            tagref {
                set name [string range $tok 3 end-2]
                lappend out [list "#$name" [concat $styles link tag] [list page $name]]
            }
            tag {
                lappend out [list $tok [concat $styles link tag] [list page [string range $tok 1 end]]]
            }
            url {
                set tok [string trimright $tok {.,;:!?}]
                set b [expr {$a + [string length $tok] - 1}]
                lappend out [list $tok [concat $styles link] [list url $tok]]
            }
            html {
                # Tags such as <ins> and <br> are dropped from the rendered text.
            }
        }
        set i [expr {$b + 1}]
    }
    if {$i < $n} {
        lappend out [list [string range $line $i end] $styles ""]
    }
    return $out
}

proc ol::block::TokenKind {tok format} {
    set c [string index $tok 0]
    set c2 [string range $tok 0 1]
    if {$format eq "org"} {
        if {$c eq "~" || $c eq "="} {return code}
        if {$c2 eq {[[}} {
            if {[string first {][} $tok] > 0} {return orglink}
            return page
        }
        if {$c2 eq "(("} {return bref}
        if {$c2 eq "\{\{"} {return macro}
        if {$c eq "*"} {return bold}
        if {$c eq "+"} {return strike}
        if {$c eq "_"} {return under}
        if {$c2 eq {#[}} {return tagref}
        if {$c eq "h" && [string match "http*" $tok]} {return url}
        if {$c eq "/"} {return italic}
        return tag
    }
    if {$c eq "`"} {return code}
    if {$c2 eq {[[}} {return page}
    if {$c eq "!" || $c eq {[}} {return mdlink}
    if {$c2 eq "(("} {return bref}
    if {$c2 eq "\{\{"} {return macro}
    if {$c2 eq "**"} {return bold}
    if {$c2 eq "~~"} {return strike}
    if {$c2 eq "=="} {return mark}
    if {$c2 eq "^^"} {return mark}
    if {$c2 eq {#[}} {return tagref}
    if {$c eq "h" && [string match "http*" $tok]} {return url}
    if {$c eq "*" || $c eq "_"} {return italic}
    if {$c eq "<"} {return html}
    return tag
}

# Gives the plain text of a line with the markup removed.
proc ol::block::plain {line format} {
    set s ""
    foreach seg [inline $line $format] {append s [lindex $seg 0]}
    return $s
}

# Splits Markdown block content into the text that the editor shows and the
# property lines that it hides (id and collapsed). Gives {text lines}.
proc ol::block::split_hidden {content format} {
    if {$format eq "org" || [string first :: $content] < 0} {return [list $content {}]}
    set keep {}
    set hid {}
    set i -1
    foreach l [split $content \n] {
        incr i
        if {$i > 0 && [regexp {^\s*(id|collapsed):: } $l]} {
            lappend hid $l
        } else {
            lappend keep $l
        }
    }
    return [list [join $keep \n] $hid]
}

# Joins the text of the editor and the hidden property lines.
proc ol::block::join_hidden {text hidden} {
    if {![llength $hidden]} {return $text}
    return "$text\n[join $hidden \n]"
}

# Gives the task marker of block content with no full analysis.
proc ol::block::marker {content} {
    variable markers
    set c [string index $content 0]
    if {$c eq "#"} {
        if {![regexp {^#{1,6} ([A-Z-]+)(?: |\n|$)} $content -> w]} {return ""}
    } elseif {[string is upper -strict $c]} {
        if {![regexp {^([A-Z-]+)(?: |\n|$)} $content -> w]} {return ""}
    } else {
        return ""
    }
    if {$w in $markers} {return $w}
    return ""
}
