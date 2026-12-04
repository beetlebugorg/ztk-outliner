# Outliner: the file graph. It has the files, the pages, the blocks, the
# index of references, and the undo history.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The folder layout, the page names, and the config keys are those of a
# Logseq file graph (deps/graph-parser: util.cljs, config.cljs, extract.cljc).

namespace eval ol::graph {
    variable root ""
    variable cfg [dict create]
    variable nextid 0
    variable pending {}       ;# files that the index must scan
    variable textpending {}   ;# files with a cached index and no search text
    variable undo {}
    variable redo {}
    variable tx ""            ;# the open transaction: a dict of file to snapshot
    variable txdepth 0
    variable dirty [dict create]
    variable listeners {}
    variable cachefile ""
    variable allloaded 0
    # Blocks: content, level, kind, source text, file, analysis.
    variable BC; variable BL; variable BK; variable BS; variable BF; variable BX
    # Files: block list, format data, page, stat, exists on disk.
    variable FL; variable FM; variable FP; variable FS; variable FE
    # Pages: display name, file, journal day.
    variable PN; variable PF; variable PJ
    # Index: refs of a file, files that reference a page, file of a block id,
    # search text, alias to page, block id to block.
    variable IR; variable RB; variable UF; variable TX; variable AL; variable UB
    variable IU; variable IA; variable IT; variable IM
    variable ppos 0
    variable tpos 0
}

proc ol::graph::Reset {} {
    variable ppos 0
    variable tpos 0
    foreach a {BC BL BK BS BF BX FL FM FP FS FE PN PF PJ IR RB UF TX AL UB IU IA IT IM FI FU} {
        variable $a
        array unset $a
        array set $a {}
    }
    # The places of FI and FU follow the list of each file and the level
    # of each block.
    trace add variable FL {write unset} ol::graph::ListChanged
    trace add variable BL write ol::graph::LevelChanged
    variable nextid 0
    variable pending {}
    variable textpending {}
    variable undo {}
    variable redo {}
    variable tx ""
    variable txdepth 0
    variable dirty [dict create]
    variable allloaded 0
}

# ---- Files ---------------------------------------------------------------
#
# Each file access of the graph goes through ol::fs. On a desktop it uses
# the files of the system. In a browser the page has no file command, so
# the files are in memory, and each write goes to the page as a line of
# output that the page stores (see web/index.html).

namespace eval ol::fs {
    variable virtual 0
    variable VF          ;# path to text, for the files in memory
    variable VT          ;# path to a change count, in place of a time
    variable tick 0
    array set VF {}
    array set VT {}
}

# Puts a file in memory. The page calls it before the graph opens.
proc ol::fs::put {path text} {
    variable VF; variable VT; variable tick
    set VF($path) $text
    set VT($path) [incr tick]
}

proc ol::fs::read {path} {
    variable virtual; variable VF
    if {$virtual} {
        if {![info exists VF($path)]} {error "no such file: $path"}
        return $VF($path)
    }
    set ch [::open $path r]
    fconfigure $ch -translation binary
    set data [::read $ch]
    close $ch
    return [encoding convertfrom utf-8 $data]
}

proc ol::fs::write {path text} {
    variable virtual
    if {$virtual} {
        put $path $text
        # The page reads this line and stores the file.
        set map [list \\ \\\\ \n \\n \r \\r \t \\t]
        puts "\x1eOLFS [string map $map $path]\t[string map $map $text]"
        return
    }
    file mkdir [file dirname $path]
    set tmp $path.outliner-tmp
    set ch [::open $tmp w]
    fconfigure $ch -translation binary
    puts -nonewline $ch [encoding convertto utf-8 $text]
    close $ch
    file rename -force $tmp $path
}

proc ol::fs::exists {path} {
    variable virtual; variable VF
    if {$virtual} {return [info exists VF($path)]}
    return [file exists $path]
}

# Gives {time size} of a file.
proc ol::fs::stat {path} {
    variable virtual; variable VF; variable VT
    if {$virtual} {return [list $VT($path) [string length $VF($path)]]}
    return [list [file mtime $path] [file size $path]]
}

# Lists the Markdown and Org files of a graph folder.
proc ol::fs::list_graph {root} {
    variable virtual; variable VF
    if {!$virtual} {return [ol::graph::ListFiles $root 0]}
    set out {}
    set n [string length $root]
    foreach path [array names VF] {
        if {![string equal -length $n $root $path]} continue
        set rel [string range $path [expr {$n + 1}] end]
        set top [lindex [split $rel /] 0]
        if {$top in {logseq assets draws whiteboards}} continue
        if {[string tolower [file extension $path]] in {.md .org .markdown}} {lappend out $path}
    }
    return [lsort $out]
}

proc ol::graph::readfile {path} {return [ol::fs::read $path]}
proc ol::graph::writefile {path text} {ol::fs::write $path $text}

# ---- Config --------------------------------------------------------------

proc ol::graph::LoadConfig {} {
    variable root
    variable cfg
    set cfg [dict create journalfmt "MMM do, yyyy" journalfile "yyyy_MM_dd" format md \
        workflow now pagesdir pages journalsdir journals nameformat legacy \
        favorites {} defaultqueries {} macros {} hidden {} journaltemplate "" raw {map {}}]
    set f [file join $root logseq config.edn]
    if {![ol::fs::exists $f]} {
        # A folder with no config is a new graph in the current name format.
        dict set cfg nameformat triple-lowbar
        return
    }
    if {[catch {set form [ol::edn::read [readfile $f]]}]} return
    dict set cfg raw $form
    foreach {key name} {journal/page-title-format journalfmt journal/file-name-format journalfile
        preferred-format format preferred-workflow workflow pages-directory pagesdir
        journals-directory journalsdir file/name-format nameformat} {
        set v [ol::edn::scalar [ol::edn::get $form $key]]
        if {$v ne ""} {dict set cfg $name $v}
    }
    set fmt [string tolower [dict get $cfg format]]
    if {$fmt eq "markdown"} {set fmt md}
    if {$fmt ni {md org}} {set fmt md}
    dict set cfg format $fmt
    set favs {}
    foreach item [lindex [ol::edn::get $form favorites {vec {}}] 1] {
        lappend favs [ol::edn::scalar $item]
    }
    dict set cfg favorites $favs
    set macros {}
    foreach {k v} [lindex [ol::edn::get $form macros {map {}}] 1] {
        lappend macros [ol::edn::scalar $k] [ol::edn::scalar $v]
    }
    dict set cfg macros $macros
    set dq [ol::edn::get $form default-queries]
    dict set cfg defaultqueries [lindex [ol::edn::get $dq journals {vec {}}] 1]
    set dt [ol::edn::get $form default-templates]
    dict set cfg journaltemplate [ol::edn::scalar [ol::edn::get $dt journals]]
}

proc ol::graph::config {key} {
    variable cfg
    return [dict get $cfg $key]
}

# ---- Page names ----------------------------------------------------------

proc ol::graph::UrlDecode {s} {
    if {[string first % $s] < 0} {return $s}
    set out ""
    set bytes ""
    set n [string length $s]
    for {set i 0} {$i < $n} {incr i} {
        set c [string index $s $i]
        if {$c eq "%" && [regexp {^[0-9A-Fa-f]{2}$} [string range $s [expr {$i + 1}] [expr {$i + 2}]]]} {
            append bytes [binary format H2 [string range $s [expr {$i + 1}] [expr {$i + 2}]]]
            incr i 2
        } else {
            if {$bytes ne ""} {append out [encoding convertfrom utf-8 $bytes]; set bytes ""}
            append out $c
        }
    }
    if {$bytes ne ""} {append out [encoding convertfrom utf-8 $bytes]}
    return $out
}

# Gives the page name of a file body (the file name with no extension).
proc ol::graph::BodyToName {body} {
    variable cfg
    if {[dict get $cfg nameformat] eq "triple-lowbar"} {
        set s [UrlDecode [string map {___ /} $body]]
    } else {
        set s [UrlDecode $body]
        if {[string first . $s] >= 0 && ![string match "*. *" $s]} {
            set s [string map {. /} $s]
        }
    }
    set parts {}
    foreach p [split $s /] {if {$p ne ""} {lappend parts $p}}
    if {![llength $parts]} {return $body}
    return [join $parts /]
}

# Gives the file body of a page name.
proc ol::graph::NameToBody {name} {
    set out ""
    foreach c [split $name ""] {
        if {$c eq "/"} {
            append out ___
        } elseif {[string first $c {<>:"\|?*#%}] >= 0} {
            append out [format %%%02X [scan $c %c]]
        } else {
            append out $c
        }
    }
    return [string map {. %2E} [string range $out 0 0]][string range $out 1 end]
}

# Gives the path of the file of a new page.
proc ol::graph::NewPath {name} {
    variable root
    variable cfg
    set ext [dict get $cfg format]
    set day [ol::date::journal_day $name [dict get $cfg journalfmt]]
    if {$day ne ""} {
        set body [ol::date::format_day $day [dict get $cfg journalfile]]
        return [list [file join $root [dict get $cfg journalsdir] $body.$ext] $day]
    }
    return [list [file join $root [dict get $cfg pagesdir] [NameToBody $name].$ext] 0]
}

proc ol::graph::lc {name} {
    return [string tolower [string trim [string trim $name] /]]
}

# ---- Open ----------------------------------------------------------------

# Lists the Markdown and Org files of a folder tree.
proc ol::graph::ListFiles {dir depth} {
    set out {}
    foreach f [glob -nocomplain -directory $dir -types f -- *.md *.org *.markdown] {
        lappend out $f
    }
    if {$depth < 8} {
        foreach d [glob -nocomplain -directory $dir -types d -- *] {
            set t [file tail $d]
            if {$depth == 0 && $t in {logseq assets draws whiteboards node_modules bak version-files}} continue
            if {[string index $t 0] eq "."} continue
            foreach f [ListFiles $d [expr {$depth + 1}]] {lappend out $f}
        }
    }
    return $out
}

# Opens a graph folder. It lists the files and reads the cached index. The
# files with a change since the cache go in the scan queue.
proc ol::graph::open {dir {cache ""}} {
    variable root
    variable cachefile
    variable pending
    variable textpending
    variable FS; variable FE
    Reset
    set root [expr {$::ol::fs::virtual ? $dir : [file normalize $dir]}]
    set cachefile $cache
    LoadConfig
    set files [ol::fs::list_graph $root]
    set cached [dict create]
    if {$cache ne "" && [ol::fs::exists $cache]} {
        catch {
            set lines [split [readfile $cache] \n]
            if {[lindex $lines 0] eq "outliner-index 3 $root"} {
                foreach line [lrange $lines 1 end] {
                    if {$line eq ""} continue
                    dict set cached [lindex $line 0] $line
                }
            }
        }
    }
    foreach f $files {
        set FE($f) 1
        set FS($f) [ol::fs::stat $f]
        Register $f
        if {[dict exists $cached $f]} {
            lassign [dict get $cached $f] path mtime size title refs uuids aliases markers
            if {[list $mtime $size] eq $FS($f)} {
                ApplyIndex $f $title $refs $uuids $aliases $markers
                lappend textpending $f
                continue
            }
        }
        lappend pending $f
    }
    return [llength $files]
}

# Gives a page to a file from its name alone.
proc ol::graph::Register {f} {
    variable root
    variable cfg
    variable FP; variable PN; variable PF; variable PJ
    set body [file rootname [file tail $f]]
    set rel [string range $f [expr {[string length $root] + 1}] end]
    set top [lindex [file split $rel] 0]
    set day ""
    if {$top eq [dict get $cfg journalsdir]} {
        set day [ol::date::parse_day $body [dict get $cfg journalfile]]
    }
    if {$day ne ""} {
        set name [ol::date::format_day $day [dict get $cfg journalfmt]]
    } else {
        set name [BodyToName $body]
        set day 0
    }
    set key [lc $name]
    if {[info exists PF($key)] && $PF($key) ne $f} {
        # A second file of the same page keeps its own page under its path.
        set name $rel
        set key [lc $rel]
    }
    set FP($f) $key
    set PN($key) $name
    set PF($key) $f
    set PJ($key) $day
}

# Stores the index data of one file.
proc ol::graph::ApplyIndex {f title refs uuids aliases markers} {
    variable FP; variable PN; variable PF; variable PJ; variable IM
    set IM($f) $markers
    variable IR; variable RB; variable UF; variable AL; variable IU; variable IA; variable IT
    # Remove the old data of the file.
    if {[info exists IR($f)]} {
        foreach r $IR($f) {
            if {[info exists RB($r)]} {
                set i [lsearch -exact $RB($r) $f]
                if {$i >= 0} {set RB($r) [lreplace $RB($r) $i $i]}
            }
        }
        foreach u $IU($f) {unset -nocomplain UF($u)}
        foreach a $IA($f) {unset -nocomplain AL($a)}
    }
    set IR($f) $refs
    set IU($f) $uuids
    set IA($f) $aliases
    set IT($f) $title
    foreach r $refs {lappend RB($r) $f}
    foreach u $uuids {set UF($u) $f}
    set key $FP($f)
    if {$title ne "" && [lc $title] ne $key && $PJ($key) == 0} {
        # A title property renames the page of the file.
        set nk [lc $title]
        if {![info exists PF($nk)] || $PF($nk) eq $f} {
            if {[info exists PF($key)] && $PF($key) eq $f} {
                unset -nocomplain PF($key) PN($key) PJ($key)
            }
            set FP($f) $nk
            set PN($nk) $title
            set PF($nk) $f
            set PJ($nk) 0
            set key $nk
        }
    } elseif {$title ne "" && [lc $title] eq $key} {
        set PN($key) $title
    }
    foreach a $aliases {
        if {![info exists PF($a)]} {set AL($a) $key}
    }
}

# Makes the index data of a file from its text.
proc ol::graph::IndexText {f text} {
    variable TX
    lassign [ol::block::refs $text] pages tags brefs
    set aliases {}
    set title ""
    if {[string first :: $text] >= 0 || [string first "#+" $text] >= 0} {
        foreach {m k v} [regexp -all -inline -line -nocase {^\s*(?:#\+)?(tags|alias)::? +(.*)$} $text] {
            foreach item [ol::block::listvalue [string trim $v]] {
                lappend pages [lc $item]
                if {[string tolower $k] eq "alias"} {lappend aliases [lc $item]}
            }
        }
        set head [string range $text 0 600]
        if {[regexp -line -nocase {^(?:title:: +|#\+title: *)(.+)$} $head -> t]} {
            set title [string trim $t]
        }
    }
    set uuids {}
    if {[string first "id:" [string tolower $text]] >= 0} {
        foreach {m u} [regexp -all -inline -line -nocase {^\s*:?id::? +([0-9a-f]{8}-[0-9a-f-]{27})\s*$} $text] {
            lappend uuids [string tolower $u]
        }
    }
    set markers {}
    foreach {m w} [regexp -all -inline -line {^[ \t]*(?:-|\*+) (?:#{1,6} )?(TODO|DOING|DONE|LATER|NOW|WAITING|WAIT|CANCELED|CANCELLED|IN-PROGRESS)(?: |\r?$)} $text] {
        if {$w ni $markers} {lappend markers $w}
    }
    set TX($f) [string tolower $text]
    ApplyIndex $f $title [lsort -unique $pages] $uuids $aliases $markers
}

# Scans up to n files of the queue. Gives the count of files that remain.
proc ol::graph::scanstep {n} {
    variable pending
    variable textpending
    variable ppos
    variable tpos
    variable TX
    set k 0
    set np [llength $pending]
    while {$k < $n && $ppos < $np} {
        set f [lindex $pending $ppos]
        incr ppos
        if {[catch {IndexText $f [readfile $f]}]} continue
        incr k
    }
    set nt [llength $textpending]
    while {$k < $n && $tpos < $nt} {
        set f [lindex $textpending $tpos]
        incr tpos
        if {![info exists TX($f)]} {
            catch {set TX($f) [string tolower [readfile $f]]}
        }
        incr k
    }
    return [expr {$np - $ppos + $nt - $tpos}]
}

proc ol::graph::scanall {} {
    set had [scanleft]
    while {[scanstep 500] > 0} {}
    if {$had} writecache
}

# Gives the count of files that wait for the index (not for search text).
proc ol::graph::scanleft {} {
    variable pending
    variable ppos
    return [expr {[llength $pending] - $ppos}]
}

# Gives the files that have a block with one of the task markers. An empty
# list of markers gives the files with any marker.
proc ol::graph::markerfiles {markers} {
    variable IM
    set out {}
    foreach {f have} [array get IM] {
        if {![llength $have]} continue
        if {![llength $markers]} {lappend out $f; continue}
        foreach m $markers {
            if {$m in $have} {lappend out $f; break}
        }
    }
    return $out
}

proc ol::graph::writecache {} {
    variable cachefile
    variable root
    variable FS; variable IR; variable IU; variable IA; variable IT; variable FE; variable IM
    if {$cachefile eq ""} return
    set lines [list "outliner-index 3 $root"]
    foreach f [array names IR] {
        if {![info exists FS($f)]} continue
        lappend lines [list $f [lindex $FS($f) 0] [lindex $FS($f) 1] $IT($f) $IR($f) $IU($f) $IA($f) $IM($f)]
    }
    catch {writefile $cachefile [join $lines \n]}
}

# ---- Pages ---------------------------------------------------------------

proc ol::graph::pages {} {
    variable PN
    return [array names PN]
}

proc ol::graph::exists {name} {
    variable PF
    return [info exists PF([resolve $name])]
}

# Gives the page key of a name. An alias gives the page that has it.
proc ol::graph::resolve {name} {
    variable AL; variable PF
    set key [lc $name]
    if {![info exists PF($key)] && [info exists AL($key)]} {return $AL($key)}
    return $key
}

proc ol::graph::pagename {key} {
    variable PN
    if {[info exists PN($key)]} {return $PN($key)}
    return $key
}

proc ol::graph::journalday {key} {
    variable PJ
    variable cfg
    if {[info exists PJ($key)]} {return $PJ($key)}
    set d [ol::date::journal_day $key [dict get $cfg journalfmt]]
    if {$d eq ""} {return 0}
    return $d
}

# Gives the journal pages that have a file, newest first.
proc ol::graph::journals {} {
    variable PJ
    set rows {}
    foreach {key day} [array get PJ] {
        if {$day > 0} {lappend rows [list $day $key]}
    }
    set out {}
    foreach r [lsort -decreasing -index 0 $rows] {lappend out [lindex $r 1]}
    return $out
}

proc ol::graph::journalname {day} {
    variable cfg
    return [ol::date::format_day $day [dict get $cfg journalfmt]]
}

# Gives the file of a page. It makes the page in memory when it has none.
proc ol::graph::pagefile {name} {
    variable PF; variable PN; variable PJ; variable FP; variable FE
    variable FL; variable FM; variable cfg
    set key [resolve $name]
    if {[info exists PF($key)]} {return $PF($key)}
    set display [string trim [string trim $name] /]
    lassign [NewPath $display] f day
    if {$day > 0} {set display [journalname $day]}
    set PN($key) $display
    set PF($key) $f
    set PJ($key) $day
    set FP($f) $key
    set FE($f) [ol::fs::exists $f]
    if {$FE($f)} {
        Load $f
    } else {
        set FM($f) [dict create eol 0 crlf 0 unit "\t" regular 1 format [ol::fmt::of $f] bom 0]
        set FL($f) [list [NewId $f block 1 "" 0]]
    }
    return $f
}

# ---- Blocks --------------------------------------------------------------

proc ol::graph::NewId {f kind level content hassrc {src ""}} {
    variable nextid
    variable BC; variable BL; variable BK; variable BS; variable BF
    set id [incr nextid]
    set BC($id) $content
    set BL($id) $level
    set BK($id) $kind
    set BF($id) $f
    if {$hassrc} {set BS($id) $src}
    return $id
}

proc ol::graph::Load {f} {
    variable FL; variable FM; variable UB; variable FE
    if {[info exists FL($f)]} return
    set text ""
    if {[info exists FE($f)] && $FE($f)} {set text [readfile $f]}
    set bom 0
    if {[string index $text 0] eq "﻿"} {
        set bom 1
        set text [string range $text 1 end]
    }
    set format [ol::fmt::of $f]
    set r [ol::fmt::parse $text $format]
    set ids {}
    foreach chunk [dict get $r chunks] {
        lassign $chunk kind level src content
        set id [NewId $f $kind $level $content 1 $src]
        lappend ids $id
        if {[string first id: [string tolower $content]] >= 0} {
            set u [dict get [meta $id] uuid]
            if {$u ne ""} {set UB($u) $id}
        }
    }
    set FL($f) $ids
    dict unset r chunks
    dict set r format $format
    dict set r bom $bom
    set FM($f) $r
}

# Gives the blocks of a page: the ids of the chunks that a view shows.
proc ol::graph::blocks {name} {
    variable FL; variable BK
    set f [pagefile $name]
    Load $f
    set out {}
    foreach id $FL($f) {
        if {$BK($id) ne "head"} {lappend out $id}
    }
    if {![llength $out]} {
        # A file with no block gets one empty block for the editor.
        set id [NewId $f block 1 "" 0]
        lappend FL($f) $id
        lappend out $id
    }
    return $out
}

proc ol::graph::content {id} {variable BC; return $BC($id)}
proc ol::graph::level {id} {variable BL; return $BL($id)}
proc ol::graph::kind {id} {variable BK; return $BK($id)}
proc ol::graph::file_of {id} {variable BF; return $BF($id)}
proc ol::graph::page_of {id} {variable BF; variable FP; return $FP($BF($id))}
proc ol::graph::format_of {id} {variable BF; variable FM; return [dict get $FM($BF($id)) format]}
proc ol::graph::alive {id} {
    variable BF; variable FL
    return [expr {[info exists BF($id)] && [Pos $BF($id) $id] >= 0}]
}

# Gives the place of block ID in the list of file F, or -1. The places and
# the parents of the blocks of a file are in FI and FU, made in one pass
# at the first question and dropped at each change of the list of the
# file (a trace on FL). With a search of the list in each call, `parent`
# of each block of a page of 20,000 blocks took minutes.
proc ol::graph::Pos {f id} {
    variable FI
    if {![info exists FI($f)]} {IndexFile $f}
    if {[dict exists $FI($f) $id]} {return [dict get $FI($f) $id]}
    return -1
}

proc ol::graph::IndexFile {f} {
    variable FL; variable BL; variable FI; variable FU
    set pos [dict create]
    set up [dict create]
    # The stack has the last block of each level above the current one.
    set stack {}
    set i 0
    foreach id $FL($f) {
        dict set pos $id $i
        set lv $BL($id)
        while {[llength $stack] && $BL([lindex $stack end]) >= $lv} {
            set stack [lrange $stack 0 end-1]
        }
        dict set up $id [lindex $stack end]
        lappend stack $id
        incr i
    }
    set FI($f) $pos
    set FU($f) $up
}

# Drops the places of the file of a block when its level changes.
proc ol::graph::LevelChanged {name id op} {
    variable BF; variable FI; variable FU
    if {[info exists BF($id)]} {unset -nocomplain FI($BF($id)) FU($BF($id))}
}

# Drops the places of a file when its list changes.
proc ol::graph::ListChanged {name f op} {
    variable FI; variable FU
    if {$f eq ""} {
        array unset FI
        array unset FU
    } else {
        unset -nocomplain FI($f) FU($f)
    }
}

# Gives the analysis of a block (see ol::block::analyze).
proc ol::graph::meta {id} {
    variable BX; variable BC; variable BK; variable BF
    if {![info exists BX($id)]} {
        set BX($id) [ol::block::analyze $BC($id) [ol::fmt::of $BF($id)] $BK($id)]
    }
    return $BX($id)
}

# Gives the ids of a block and its descendants, in file order.
proc ol::graph::subtree {id} {
    variable BF; variable FL; variable BL
    set ids $FL($BF($id))
    set i [Pos $BF($id) $id]
    set out [list $id]
    set lv $BL($id)
    foreach x [lrange $ids [expr {$i + 1}] end] {
        if {$BL($x) <= $lv} break
        lappend out $x
    }
    return $out
}

# Gives the parent of a block, or "".
proc ol::graph::parent {id} {
    variable BF; variable FI; variable FU
    set f $BF($id)
    if {![info exists FI($f)]} {IndexFile $f}
    if {[dict exists $FU($f) $id]} {return [dict get $FU($f) $id]}
    return ""
}

proc ol::graph::children {id} {
    variable BL
    set out {}
    set lv [expr {$BL($id) + 1}]
    foreach x [lrange [subtree $id] 1 end] {
        if {$BL($x) == $lv} {lappend out $x}
    }
    return $out
}

# Gives the block with a block id (the id property), or "".
proc ol::graph::byuuid {uuid} {
    variable UB; variable UF
    set uuid [string tolower $uuid]
    if {[info exists UB($uuid)] && [alive $UB($uuid)]} {return $UB($uuid)}
    if {![info exists UF($uuid)]} {return ""}
    Load $UF($uuid)
    if {[info exists UB($uuid)]} {return $UB($uuid)}
    return ""
}

proc ol::graph::newuuid {} {
    set h ""
    for {set i 0} {$i < 8} {incr i} {
        append h [format %04x [expr {int(rand() * 65536)}]]
    }
    return "[string range $h 0 7]-[string range $h 8 11]-4[string range $h 13 15]-a[string range $h 17 19]-[string range $h 20 31]"
}

# Gives the block id of a block. It adds the id property when none exists.
proc ol::graph::ensure_uuid {id} {
    variable UB; variable BC
    set u [dict get [meta $id] uuid]
    if {$u ne ""} {return $u}
    set u [newuuid]
    begin
    set_content $id [ol::block::setprop $BC($id) [format_of $id] id $u]
    commit
    return $u
}

# ---- Edits and undo ------------------------------------------------------

proc ol::graph::Snapshot {f} {
    variable FL; variable BC; variable BL; variable BK; variable BS
    set rows {}
    foreach id $FL($f) {
        if {[info exists BS($id)]} {
            lappend rows [list $id $BK($id) $BL($id) $BC($id) 1 $BS($id)]
        } else {
            lappend rows [list $id $BK($id) $BL($id) $BC($id) 0 ""]
        }
    }
    return $rows
}

proc ol::graph::Restore {f rows} {
    variable FL; variable BC; variable BL; variable BK; variable BS; variable BF; variable BX
    set ids {}
    foreach row $rows {
        lassign $row id kind level content hassrc src
        set BC($id) $content
        set BL($id) $level
        set BK($id) $kind
        set BF($id) $f
        unset -nocomplain BX($id) BS($id)
        if {$hassrc} {set BS($id) $src}
        lappend ids $id
    }
    set FL($f) $ids
}

# Opens a transaction. The edits until commit are one step of undo.
proc ol::graph::begin {} {
    variable tx
    variable txdepth
    if {$txdepth == 0} {set tx [dict create]}
    incr txdepth
}

proc ol::graph::Touch {f} {
    variable tx
    variable txdepth
    if {$txdepth == 0} {error "edit outside a transaction"}
    if {![dict exists $tx $f]} {dict set tx $f [Snapshot $f]}
}

# Closes a transaction. meta is data of the caller, such as the caret.
proc ol::graph::commit {{meta ""}} {
    variable tx
    variable txdepth
    variable undo
    variable redo
    variable dirty
    incr txdepth -1
    if {$txdepth > 0} return
    if {[dict size $tx] == 0} return
    lappend undo [list $tx $meta]
    if {[llength $undo] > 500} {set undo [lrange $undo end-499 end]}
    set redo {}
    foreach f [dict keys $tx] {
        dict set dirty $f 1
        Reindex $f
    }
    set files [dict keys $tx]
    set tx ""
    Notify $files
}

proc ol::graph::Swap {fromVar toVar} {
    upvar 1 $fromVar from $toVar to
    variable dirty
    if {![llength $from]} {return ""}
    lassign [lindex $from end] snaps meta
    set from [lrange $from 0 end-1]
    set now [dict create]
    dict for {f rows} $snaps {
        dict set now $f [Snapshot $f]
        Restore $f $rows
        dict set dirty $f 1
        Reindex $f
    }
    lappend to [list $now $meta]
    Notify [dict keys $snaps]
    return [list [dict keys $snaps] $meta]
}

# Undoes one step. Gives {files meta}, or "" with no step to undo.
proc ol::graph::undo {} {
    variable undo
    variable redo
    return [Swap undo redo]
}

proc ol::graph::redo {} {
    variable undo
    variable redo
    return [Swap redo undo]
}

proc ol::graph::set_content {id text} {
    variable BC; variable BS; variable BX; variable BF; variable UB
    if {$BC($id) eq $text} return
    Touch $BF($id)
    set BC($id) $text
    unset -nocomplain BS($id) BX($id)
    if {[string first id: [string tolower $text]] >= 0} {
        set u [dict get [meta $id] uuid]
        if {$u ne ""} {set UB($u) $id}
    }
}

proc ol::graph::set_level {id level} {
    variable BL; variable BS; variable BF
    if {$BL($id) == $level} return
    Touch $BF($id)
    set BL($id) $level
    unset -nocomplain BS($id)
}

# Makes a block in a file at a list index. Gives the id.
proc ol::graph::new_block {f index level content} {
    variable FL
    Load $f
    Touch $f
    set id [NewId $f block $level $content 0]
    set FL($f) [linsert $FL($f) $index $id]
    return $id
}

# Removes blocks from their files.
proc ol::graph::remove_blocks {ids} {
    variable FL; variable BF
    foreach id $ids {
        set f $BF($id)
        Touch $f
        set i [Pos $f $id]
        if {$i >= 0} {set FL($f) [lreplace $FL($f) $i $i]}
    }
}

# Sets the order of the blocks of a file.
proc ol::graph::set_order {f ids} {
    variable FL; variable BF; variable BS
    Touch $f
    set FL($f) $ids
    foreach id $ids {
        if {$BF($id) ne $f} {
            set BF($id) $f
            unset -nocomplain BS($id)
        }
    }
}

# Marks a block as changed, so that a save writes its source again.
proc ol::graph::Unsrc {id} {
    variable BS
    unset -nocomplain BS($id)
}

proc ol::graph::order {f} {
    variable FL
    Load $f
    return $FL($f)
}

# Gives the text of a file as a save writes it.
proc ol::graph::text {f} {
    variable FL; variable FM; variable BC; variable BL; variable BK; variable BS
    set m $FM($f)
    set format [dict get $m format]
    set unit [dict get $m unit]
    set anydirty 0
    foreach id $FL($f) {
        if {![info exists BS($id)]} {set anydirty 1; break}
    }
    set all [expr {$anydirty && ![dict get $m regular]}]
    if {$all} {
        dict set FM($f) regular 1
    }
    set srcs {}
    set crlf [dict get $m crlf]
    foreach id $FL($f) {
        if {[info exists BS($id)] && !($all && $BK($id) eq "block")} {
            lappend srcs $BS($id)
        } else {
            if {$BK($id) eq "block" && $BC($id) eq "" && [llength $FL($f)] == 1} continue
            set s [ol::fmt::blocksrc $format $BK($id) $BL($id) $BC($id) $unit]
            if {$crlf} {set s [string map [list \n \r\n] $s]\r}
            set BS($id) $s
            lappend srcs $s
        }
    }
    set text [join $srcs \n]
    set eol [dict get $m eol]
    if {$anydirty && $text ne ""} {set eol 1}
    if {$eol} {append text \n}
    if {[dict get $m bom]} {set text "﻿$text"}
    return $text
}

# Makes the index of a file again after an edit.
proc ol::graph::Reindex {f} {
    variable FP; variable FL; variable BC
    set parts {}
    foreach id $FL($f) {lappend parts $BC($id)}
    IndexText $f [join $parts \n]
}

# Writes each file with an edit to the disk.
proc ol::graph::flush {} {
    variable dirty; variable FE; variable FS
    set n 0
    dict for {f v} $dirty {
        set t [text $f]
        if {!$FE($f) && [string trim $t] eq ""} continue
        writefile $f $t
        set FE($f) 1
        set FS($f) [ol::fs::stat $f]
        incr n
    }
    set dirty [dict create]
    return $n
}

proc ol::graph::isdirty {} {
    variable dirty
    return [expr {[dict size $dirty] > 0}]
}

# Reads again the files that another program changed. Gives the changed
# files. A file with an edit that is not saved stays as it is.
proc ol::graph::refresh {} {
    variable root; variable FS; variable FE; variable FL; variable dirty
    variable pending
    set changed {}
    foreach f [ol::fs::list_graph $root] {
        set st [ol::fs::stat $f]
        if {[info exists FS($f)] && $FS($f) eq $st} continue
        if {[dict exists $dirty $f]} continue
        if {![info exists FS($f)]} {
            set FE($f) 1
            Register $f
        }
        set FS($f) $st
        set FE($f) 1
        Drop $f
        catch {IndexText $f [readfile $f]}
        lappend changed $f
    }
    if {[llength $changed]} {Notify $changed}
    return $changed
}

# Forgets the parsed blocks of a file, so that the next use reads the file.
proc ol::graph::Drop {f} {
    variable FL; variable FM; variable BC; variable BL; variable BK; variable BS; variable BF; variable BX
    if {![info exists FL($f)]} return
    foreach id $FL($f) {
        unset -nocomplain BC($id) BL($id) BK($id) BS($id) BF($id) BX($id)
    }
    unset FL($f)
    unset -nocomplain FM($f)
}

# ---- Listeners -----------------------------------------------------------

proc ol::graph::listen {cmd} {
    variable listeners
    lappend listeners $cmd
}

proc ol::graph::Notify {files} {
    variable listeners
    foreach cmd $listeners {
        uplevel #0 [linsert $cmd end $files]
    }
}

# ---- References ----------------------------------------------------------

# Gives the files that reference a page.
proc ol::graph::reffiles {key} {
    variable RB; variable AL
    set names [list $key]
    foreach {a p} [array get AL] {
        if {$p eq $key} {lappend names $a}
    }
    set out [dict create]
    foreach n $names {
        if {[info exists RB($n)]} {
            foreach f $RB($n) {dict set out $f 1}
        }
    }
    return [list [dict keys $out] $names]
}

# Gives the blocks of other pages that reference a page, as a list of
# {page key, block ids}, journals first and newest first.
proc ol::graph::backlinks {name} {
    variable FL; variable FP; variable PJ; variable BK
    set key [resolve $name]
    lassign [reffiles $key] files names
    set rows {}
    foreach f $files {
        if {$FP($f) eq $key} continue
        Load $f
        set ids {}
        foreach id $FL($f) {
            if {$BK($id) eq "head"} continue
            set refs [dict get [meta $id] refs]
            foreach n $names {
                if {[lsearch -exact -sorted $refs $n] >= 0} {lappend ids $id; break}
            }
        }
        if {[llength $ids]} {
            set p $FP($f)
            set day 0
            if {[info exists PJ($p)]} {set day $PJ($p)}
            lappend rows [list $day $p $ids]
        }
    }
    set out {}
    foreach r [lsort -decreasing -integer -index 0 [lsort -index 1 $rows]] {
        lappend out [list [lindex $r 1] [lindex $r 2]]
    }
    return $out
}

# Gives the count of the files that reference a page.
proc ol::graph::refcount {key} {
    variable RB
    if {[info exists RB($key)]} {return [llength $RB($key)]}
    return 0
}

# Gives the blocks that reference a block id.
proc ol::graph::blockrefs {uuid} {
    variable TX; variable FL; variable BC
    set out {}
    set needle "(($uuid))"
    foreach {f t} [array get TX] {
        if {[string first $needle $t] < 0} continue
        Load $f
        foreach id $FL($f) {
            if {[string first $needle [string tolower $BC($id)]] >= 0} {lappend out $id}
        }
    }
    return $out
}

# Gives the page names that a file references (for the graph view).
proc ol::graph::outrefs {key} {
    variable PF; variable IR
    if {![info exists PF($key)] || ![info exists IR($PF($key))]} {return {}}
    return $IR($PF($key))
}

# Loads each file. A query calls this before it reads all blocks.
proc ol::graph::loadall {} {
    variable allloaded; variable FE
    scanall
    foreach f [array names FE] {
        if {$FE($f)} {Load $f}
    }
    set allloaded 1
}

# Gives each block of the graph that a view can show.
proc ol::graph::allblocks {} {
    variable FL; variable BK
    loadall
    set out {}
    foreach {f ids} [array get FL] {
        foreach id $ids {
            if {$BK($id) ne "head"} {lappend out $id}
        }
    }
    return $out
}

# ---- Search --------------------------------------------------------------

# Searches the page names and the text of the blocks. The result is a list
# of {page KEY} and {block ID} rows.
proc ol::graph::search {query {limit 50}} {
    variable PN; variable TX; variable FL; variable BC; variable BK
    set q [string tolower [string trim $query]]
    if {$q eq ""} {return {}}
    set terms [split $q]
    set pages {}
    foreach {key name} [array get PN] {
        set ok 1
        foreach t $terms {
            if {[string first $t $key] < 0} {set ok 0; break}
        }
        if {$ok} {lappend pages [list [expr {$key eq $q ? 0 : ([string match "$q*" $key] ? 1 : 2)}] [string length $key] $key]}
    }
    set out {}
    foreach r [lrange [lsort -integer -index 0 [lsort -integer -index 1 $pages]] 0 [expr {$limit / 2}]] {
        lappend out [list page [lindex $r 2]]
    }
    set n 0
    foreach f [array names TX] {
        set t $TX($f)
        set ok 1
        foreach term $terms {
            if {[string first $term $t] < 0} {set ok 0; break}
        }
        if {!$ok} continue
        Load $f
        foreach id $FL($f) {
            if {$BK($id) eq "head"} continue
            set c [string tolower $BC($id)]
            set ok 1
            foreach term $terms {
                if {[string first $term $c] < 0} {set ok 0; break}
            }
            if {$ok} {
                lappend out [list block $id]
                if {[incr n] >= $limit} {return $out}
            }
        }
    }
    return $out
}

# Gives the templates of the graph as a list of {name block}.
proc ol::graph::templates {} {
    variable TX; variable FL; variable BK
    set out {}
    foreach f [array names TX] {
        if {[string first "template::" $TX($f)] < 0 && [string first ":template:" $TX($f)] < 0} continue
        Load $f
        foreach id $FL($f) {
            if {$BK($id) eq "head"} continue
            set props [dict get [meta $id] props]
            if {[dict exists $props template]} {
                lappend out [list [dict get $props template] $id]
            }
        }
    }
    return [lsort -index 0 $out]
}
