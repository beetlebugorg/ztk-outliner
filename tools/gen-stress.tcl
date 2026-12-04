# Makes a graph for the stress test: one million blocks by default, of
# many sizes and kinds.
# Usage: ztk --headless tools/gen-stress.tcl FOLDER ?BLOCKS?
#
# The graph has these parts, and the same seed gives the same files:
# - Pages of 6 to 36 blocks, Markdown, and each 20th page as an Org file.
# - Five huge pages of 20,000 blocks each.
# - One deep page: an outline of 40 levels. One wide page: 5,000 blocks
#   at one level. One page of long blocks of 2,000 to 8,000 characters.
# - Four years of journals.
# - The kinds of content in the blocks: links, tags, block references
#   with `id::` properties, embeds, tasks with times, properties, code
#   blocks, tables, quotes, queries, URLs, and links to media files
#   (PNG, JPEG, GIF, SVG, PDF, MP3, MP4) in assets/.
# SPDX-License-Identifier: AGPL-3.0-or-later
lassign $argv dir want
if {$dir eq ""} {puts "usage: gen-stress.tcl FOLDER ?BLOCKS?"; exit 2}
if {$want eq ""} {set want 1000000}
set seed 20261128
proc rnd {n} {
    global seed
    set seed [expr {($seed * 1103515245 + 12345) & 0x7fffffff}]
    return [expr {($seed >> 8) % $n}]
}
set words {graph block page outline note query link journal task project idea draft review plan parser
    render widget index search theme plugin export format markdown org file folder reference embed
    property tag template sidebar keyboard command undo redo fast small simple clear plain text
    Zürich café naïve 日本語 한국어 données ελληνικά emoji 🙂 🚀}
set nwords [llength $words]
set media {png jpg gif svg pdf mp3 mp4}
set total 0
# The count of pages for the links: the blocks that the special pages
# and the journals leave, by the mean size of a page.
set npages [expr {max(1, ($want - 140000) / 21)}]
set ids {}

proc word {} {
    global words nwords
    return [lindex $words [rnd $nwords]]
}
proc pagename {} {
    global npages
    return "Page [rnd [expr {max(1, $npages)}]]"
}
# One line of text with links, tags, and styles.
proc sentence {{n 0}} {
    if {$n == 0} {set n [expr {5 + [rnd 9]}]}
    set out {}
    for {set i 0} {$i < $n} {incr i} {
        set w [word]
        switch [rnd 60] {
            0 {set w "\[\[[pagename]\]\]"}
            1 {set w "#[word]"}
            2 {set w "**$w**"}
            3 {set w "*$w*"}
            4 {set w "`$w`"}
            5 {set w "\[$w\](https://example.org/[rnd 9999])"}
            6 {set w "~~$w~~"}
        }
        lappend out $w
    }
    return [join $out " "]
}
# The text of one block, of one of the kinds. `pre` is the indent of its
# next lines.
proc blocktext {pre} {
    global ids media
    set kind [rnd 100]
    if {$kind < 70} {return [sentence]}
    if {$kind < 76} {
        return "[lindex {TODO DOING DONE LATER NOW WAITING CANCELED} [rnd 7]] [sentence]"
    }
    if {$kind < 79} {
        return "TODO [sentence]\n${pre}SCHEDULED: <2026-[format %02d [expr {1 + [rnd 12]}]]-[format %02d [expr {1 + [rnd 28]}]] Mon>"
    }
    if {$kind < 82} {
        return "[sentence]\n${pre}status:: [lindex {open closed draft} [rnd 3]]\n${pre}rank:: [rnd 100]"
    }
    if {$kind < 84} {
        set id [format "%08x-0000-4000-8000-%012x" [rnd 0x7fffffff] [llength $ids]]
        lappend ids $id
        return "[sentence]\n${pre}id:: $id"
    }
    if {$kind < 86 && [llength $ids] > 0} {
        return "[sentence 3] (([lindex $ids [rnd [llength $ids]]]))"
    }
    if {$kind < 88} {
        return "```tcl\n${pre}proc [word] {a b} {\n${pre}    return \[expr {\$a + \$b * [rnd 99]}\]\n${pre}}\n${pre}```"
    }
    if {$kind < 90} {
        return "| [word] | [word] | [word] |\n${pre}|---|---|---|\n${pre}| [rnd 99] | [rnd 99] | [word] |\n${pre}| [rnd 99] | [rnd 99] | [word] |"
    }
    if {$kind < 92} {return "> [sentence 12]"}
    if {$kind < 94} {
        set m [lindex $media [rnd [llength $media]]]
        return "!\[[word]\](../assets/media-[rnd 40].$m)"
    }
    if {$kind < 95} {
        # An embed or a query in one block of 20: a page of 20,000
        # blocks has about 10 of each.
        switch [rnd 40] {
            0 {return "{{embed \[\[[pagename]\]\]}}"}
            1 {return "{{query (and \[\[[pagename]\]\] (task TODO))}}"}
        }
        return [sentence]
    }
    if {$kind < 96} {return "[sentence 4] \[\[[pagename]\]\] #[word]"}
    if {$kind < 98} {return [sentence [expr {40 + [rnd 120]}]]}
    return "https://example.org/[word]/[rnd 99999]?q=[word]"
}
# A body of `blocks` blocks. `depth` is the most levels.
proc body {blocks depth} {
    global total
    set out {}
    set level 0
    for {set i 0} {$i < $blocks} {incr i} {
        set r [rnd 10]
        if {$i == 0} {set level 0} elseif {$r < 3} {incr level} elseif {$r < 5 && $level > 0} {incr level -1}
        if {$level > $depth} {set level $depth}
        set tabs [string repeat \t $level]
        lappend out "$tabs- [blocktext "$tabs  "]"
    }
    incr total $blocks
    return [join $out \n]\n
}
# The same outline as an Org file.
proc orgbody {blocks} {
    global total
    set out {}
    set level 1
    for {set i 0} {$i < $blocks} {incr i} {
        set r [rnd 10]
        if {$i == 0} {set level 1} elseif {$r < 3} {incr level} elseif {$r < 5 && $level > 1} {incr level -1}
        if {$level > 5} {set level 5}
        set marker [lindex {{} {} {} {} {TODO } {DONE }} [rnd 6]]
        lappend out "[string repeat * $level] $marker[sentence]"
    }
    incr total $blocks
    return [join $out \n]\n
}
proc put {path text} {
    set ch [open $path w]
    fconfigure $ch -encoding utf-8
    puts -nonewline $ch $text
    close $ch
}

file mkdir $dir/pages $dir/journals $dir/logseq $dir/assets
put $dir/logseq/config.edn "{:meta/version 1\n :file/name-format :triple-lowbar\n :journal/page-title-format \"MMM do, yyyy\"}\n"
# The media files: small files of each type. The app shows the link.
foreach m $media {
    for {set i 0} {$i < 40} {incr i} {
        if {$i % 7 != [lsearch $media $m]} continue
        put $dir/assets/media-$i.$m "stress test media file $i of type $m\n"
    }
}

# The special pages first, so each run of a size has them.
for {set i 0} {$i < 5} {incr i} {
    put "$dir/pages/Huge $i.md" [body 20000 6]
}
set out {}
for {set i 0} {$i < 40} {incr i} {
    set tabs [string repeat \t $i]
    lappend out "$tabs- level $i [sentence]"
    lappend out "$tabs- level $i [sentence]"
}
incr total 80
put "$dir/pages/Deep.md" [join $out \n]\n
put "$dir/pages/Wide.md" [body 5000 0]
set out {}
for {set i 0} {$i < 200} {incr i} {
    lappend out "- [sentence [expr {300 + [rnd 900]}]]"
}
incr total 200
put "$dir/pages/Long.md" [join $out \n]\n

# Four years of journals.
set y 2023; set m 1; set d 1
set mdays {31 28 31 30 31 30 31 31 30 31 30 31}
for {set i 0} {$i < 1460} {incr i} {
    put [format "$dir/journals/%04d_%02d_%02d.md" $y $m $d] [body [expr {4 + [rnd 30]}] 4]
    incr d
    if {$d > [lindex $mdays [expr {$m - 1}]]} {set d 1; incr m}
    if {$m > 12} {set m 1; incr y}
}

# The pages, until the graph has the wanted count of blocks.
set i 0
while {$total < $want} {
    set n [expr {6 + [rnd 31]}]
    if {$total + $n > $want} {set n [expr {$want - $total}]}
    if {$i % 20 == 19} {
        put "$dir/pages/Page $i.org" [orgbody $n]
    } else {
        put "$dir/pages/Page $i.md" [body $n 4]
    }
    incr i
}
puts "wrote $total blocks: $i pages, 8 special pages, and 1460 journals to $dir"
exit
