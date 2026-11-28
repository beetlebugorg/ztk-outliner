# Outliner: export of a page or of the graph as Markdown, text, HTML, OPML,
# and JSON.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The formats follow src/main/frontend/handler/export/ of Logseq
# (text.cljs, html.cljs, opml.cljs) and the JSON of "Export graph".

namespace eval ol::export {}

proc ol::export::esc {s} {
    return [string map {& &amp; < &lt; > &gt; \" &quot;} $s]
}

proc ol::export::jstr {s} {
    set s [string map [list \\ \\\\ \" \\\" \n \\n \r \\r \t \\t] $s]
    return "\"$s\""
}

# Gives the blocks of a page that an export has: {id depth} rows.
proc ol::export::Rows {key} {
    set rows {}
    if {![ol::graph::exists $key]} {return $rows}
    foreach id [ol::graph::blocks $key] {
        if {[ol::graph::content $id] eq "" && [llength [ol::graph::blocks $key]] == 1} continue
        lappend rows [list $id [expr {[ol::graph::level $id] - 1}]]
    }
    return $rows
}

# Gives the content of a block with the id and collapsed properties removed.
proc ol::export::Clean {id} {
    return [lindex [ol::block::split_hidden [ol::graph::content $id] [ol::graph::format_of $id]] 0]
}

# Exports a page. format is md, text, html, opml, or json.
proc ol::export::page {key format} {
    set key [ol::graph::resolve $key]
    switch -- $format {
        md {
            set out {}
            foreach row [Rows $key] {
                lassign $row id depth
                if {[ol::graph::kind $id] eq "block"} {
                    lappend out [ol::fmt::blocksrc md block [expr {$depth + 1}] [Clean $id] "\t"]
                } else {
                    lappend out [Clean $id] ""
                }
            }
            return [join $out \n]\n
        }
        text {
            set out {}
            foreach row [Rows $key] {
                lassign $row id depth
                set fmt [ol::graph::format_of $id]
                set first 1
                foreach l [split [Clean $id] \n] {
                    if {[regexp {^\s*[^\s:]+:: } $l]} continue
                    set l [ol::block::plain $l $fmt]
                    if {$first} {
                        lappend out "[string repeat "  " $depth]$l"
                    } else {
                        lappend out "[string repeat "  " $depth]  $l"
                    }
                    set first 0
                }
            }
            return [join $out \n]\n
        }
        html {
            return [HtmlDoc [ol::graph::pagename $key] [HtmlBody $key ""]]
        }
        opml {
            set out {}
            lappend out {<?xml version="1.0" encoding="UTF-8"?>} {<opml version="2.0">} \
                "<head><title>[esc [ol::graph::pagename $key]]</title></head>" <body>
            set depth -1
            set open 0
            foreach row [Rows $key] {
                lassign $row id d
                while {$open > $d} {lappend out "[string repeat "  " $open]</outline>"; incr open -1}
                set text [Clean $id]
                set nl [string first \n $text]
                set attrs "text=\"[esc [lindex [split $text \n] 0]]\""
                if {$nl >= 0} {append attrs " _note=\"[esc [string range $text [expr {$nl + 1}] end]]\""}
                lappend out "[string repeat "  " [expr {$d + 1}]]<outline $attrs>"
                set open [expr {$d + 1}]
            }
            while {$open > 0} {lappend out "[string repeat "  " $open]</outline>"; incr open -1}
            lappend out </body> </opml>
            return [join $out \n]\n
        }
        json {
            return "{\"version\": 1, \"blocks\": \[[PageJson $key]\]}\n"
        }
    }
    error "unknown export format \"$format\""
}

# Gives the HTML of the inline markup of one line.
proc ol::export::InlineHtml {line fmt ext} {
    set out ""
    foreach seg [ol::block::inline $line $fmt] {
        lassign $seg text styles action
        set h [esc $text]
        if {"code" in $styles} {set h "<code>$h</code>"}
        if {"bold" in $styles} {set h "<b>$h</b>"}
        if {"italic" in $styles} {set h "<i>$h</i>"}
        if {"strike" in $styles} {set h "<s>$h</s>"}
        if {"mark" in $styles} {set h "<mark>$h</mark>"}
        if {"under" in $styles} {set h "<u>$h</u>"}
        switch -- [lindex $action 0] {
            page {
                if {"dim" in $styles} {set h ""} else {
                    set name [lindex $action 1]
                    set h "<a class=\"page-ref\" href=\"[esc [FileName $name]]$ext\">$h</a>"
                }
            }
            url {set h "<a href=\"[esc [lindex $action 1]]\">$h</a>"}
            image {set h "<img alt=\"$h\" src=\"[esc [lindex $action 1]]\">"}
            bref {
                set b [ol::graph::byuuid [lindex $action 1]]
                if {$b ne ""} {
                    set h "<span class=\"block-ref\">[esc [ol::block::plain [dict get [ol::graph::meta $b] title] [ol::graph::format_of $b]]]</span>"
                }
            }
        }
        append out $h
    }
    return $out
}

# Gives the file name of a page in an HTML export.
proc ol::export::FileName {name} {
    return [string map {/ ___ " " %20 ? %3F # %23} [ol::graph::pagename [ol::graph::resolve $name]]]
}

proc ol::export::BlockHtml {id ext} {
    set fmt [ol::graph::format_of $id]
    set m [ol::graph::meta $id]
    set lines [split [Clean $id] \n]
    set out {}
    set code 0
    set i -1
    foreach l $lines {
        incr i
        if {[string match "```*" [string trim $l]]} {
            if {$code} {lappend out </code></pre>} else {lappend out <pre><code>}
            set code [expr {!$code}]
            continue
        }
        if {$code} {lappend out [esc $l]; continue}
        if {$i == 0 && [ol::graph::kind $id] eq "block"} {
            set title [dict get $m title]
            set h [InlineHtml $title $fmt $ext]
            set marker [dict get $m marker]
            if {$marker ne ""} {
                set box [expr {$marker in {DONE CANCELED CANCELLED} ? "checked" : ""}]
                set h "<input type=\"checkbox\" disabled $box> <span class=\"marker\">$marker</span> $h"
            }
            if {[dict get $m priority] ne ""} {set h "<span class=\"priority\">\[#[dict get $m priority]\]</span> $h"}
            set hl [dict get $m heading]
            if {$hl} {set h "<h$hl>$h</h$hl>"}
            lappend out $h
            continue
        }
        if {[regexp {^\s*([^\s:`\[\]#]+)::\s*(.*)$} $l -> k v]} {
            lappend out "<div class=\"prop\"><span class=\"key\">[esc $k]</span> [InlineHtml $v $fmt $ext]</div>"
            continue
        }
        if {[string index [string trim $l] 0] eq ">"} {
            lappend out "<blockquote>[InlineHtml [string trimleft [string range [string trim $l] 1 end]] $fmt $ext]</blockquote>"
            continue
        }
        lappend out "<div>[InlineHtml $l $fmt $ext]</div>"
    }
    if {$code} {lappend out </code></pre>}
    return [join $out \n]
}

proc ol::export::HtmlBody {key ext} {
    if {$ext eq ""} {set ext .html}
    set out {}
    set depth -1
    foreach row [Rows $key] {
        lassign $row id d
        if {$d > $depth} {
            while {$depth < $d} {lappend out <ul>; incr depth}
        } else {
            lappend out </li>
            while {$depth > $d} {lappend out </ul> </li>; incr depth -1}
        }
        lappend out "<li>[BlockHtml $id $ext]"
    }
    while {$depth >= 0} {lappend out </li> </ul>; incr depth -1}
    return [join $out \n]
}

proc ol::export::HtmlDoc {title body} {
    return "<!doctype html>
<html lang=\"en\">
<head>
<meta charset=\"utf-8\">
<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
<title>[esc $title]</title>
<style>
body { font: 16px/1.6 system-ui, sans-serif; max-width: 46rem; margin: 2rem auto; padding: 0 1rem; color: #1f2933; background: #fff; }
ul { list-style: disc; padding-left: 1.4rem; }
code, pre { font-family: ui-monospace, monospace; background: #f1f3f5; border-radius: 4px; }
code { padding: 0 0.25em; }
pre { padding: 0.6rem; overflow: auto; }
a { color: #1a6fb5; text-decoration: none; }
mark { background: #fdeb9c; }
blockquote { margin: 0; padding-left: 0.8rem; border-left: 3px solid #d0d6dc; color: #5f6b7a; }
.prop .key, .marker { color: #8a94a0; font-size: 0.85em; }
.priority { color: #b45309; font-weight: 600; }
.block-ref { border-bottom: 1px solid #1a6fb5; }
@media (prefers-color-scheme: dark) {
  body { color: #d7dce2; background: #1b1e24; }
  code, pre { background: #262b33; }
  a { color: #6fb1ee; }
  mark { background: #6b5a12; color: inherit; }
}
</style>
</head>
<body>
<h1>[esc $title]</h1>
$body
</body>
</html>
"
}

# Gives the JSON of one page, in the shape of the JSON export of Logseq.
proc ol::export::PageJson {key} {
    set rows [Rows $key]
    set out "{\"page-name\": [jstr [ol::graph::pagename $key]], \"children\": \["
    append out [ChildrenJson $rows 0 0 end]
    append out "\]}"
    return $out
}

proc ol::export::ChildrenJson {rows depth from end} {
    upvar 1 $end stop
    set parts {}
    set i $from
    set n [llength $rows]
    while {$i < $n} {
        lassign [lindex $rows $i] id d
        if {$d < $depth} break
        set m [ol::graph::meta $id]
        set props {}
        dict for {k v} [dict get $m props] {lappend props "[jstr $k]: [jstr $v]"}
        set s "{\"content\": [jstr [ol::graph::content $id]], \"format\": [jstr [expr {[ol::graph::format_of $id] eq "org" ? "org" : "markdown"}]]"
        if {[dict get $m uuid] ne ""} {append s ", \"id\": [jstr [dict get $m uuid]]"}
        append s ", \"properties\": {[join $props ", "]}, \"children\": \["
        incr i
        append s [ChildrenJson $rows [expr {$d + 1}] $i next]
        set i $next
        append s "\]}"
        lappend parts $s
    }
    set stop $i
    return [join $parts ", "]
}

# Exports each page of the graph into a folder. format is html, md, or json.
# Gives the count of the files.
proc ol::export::graph {dir format} {
    file mkdir $dir
    set keys {}
    foreach key [lsort -dictionary [ol::graph::pages]] {
        if {[ol::graph::exists $key] && [info exists ::ol::graph::FE([ol::graph::pagefile $key])] \
            && $::ol::graph::FE([ol::graph::pagefile $key])} {lappend keys $key}
    }
    if {$format eq "json"} {
        set parts {}
        foreach key $keys {lappend parts [PageJson $key]}
        ol::graph::writefile [file join $dir graph.json] "{\"version\": 1, \"blocks\": \[\n[join $parts ",\n"]\n\]}\n"
        return 1
    }
    set n 0
    set links {}
    foreach key $keys {
        set name [string map {/ ___ ? %3F # %23} [ol::graph::pagename $key]]
        if {$format eq "html"} {
            ol::graph::writefile [file join $dir $name.html] [page $key html]
            lappend links "<li><a href=\"[esc [FileName $key]].html\">[esc [ol::graph::pagename $key]]</a></li>"
        } else {
            ol::graph::writefile [file join $dir $name.md] [page $key md]
        }
        incr n
    }
    if {$format eq "html"} {
        ol::graph::writefile [file join $dir index.html] [HtmlDoc "All pages" "<ul>\n[join $links \n]\n</ul>"]
        incr n
    }
    return $n
}
