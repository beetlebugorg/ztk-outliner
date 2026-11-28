# Outliner: plugins. A plugin is a Tcl script in a safe interpreter or a
# WebAssembly module. It has no JavaScript.
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# The plugin system of Logseq (src/main/frontend/handler/plugin.cljs, libs/)
# gives a plugin the whole graph. Outliner differs on purpose:
#   - A plugin is off until the user turns it on for a page or for the graph.
#   - A plugin has only the grants of its manifest.
#   - Each call of a plugin goes in an activity log with a hash chain, with
#     the page and the block that the call touched, and with its result.
#   - A call outside the grants or the scope is blocked, and the log has it.

namespace eval ol::plugin {
    variable P [dict create]        ;# id to manifest
    variable RT                     ;# runtime data: RT(id,key)
    array set RT {}
    variable scope [dict create]    ;# id to {mode off|graph|pages pages {key ...}}
    variable log {}                 ;# the entries, oldest first
    variable seq 0
    variable hashed 0               ;# the count of entries that the file has
    variable lasthash [string repeat 0 64]
    variable logfile ""
    variable listeners {}
    variable limit 5000000          ;# the compute units of one call
    variable grants {read read-pages write commands notify network files}
    variable level ""               ;# the isolation level of this program
    variable levelnote ""
    # The script that each plugin runtime starts with. A plugin asks the
    # host with a yield, and the host answers with a resume. Only data
    # crosses: the host runs no text of a plugin.
    variable prelude {
        namespace eval plug {variable n 0}
        proc plug::ask {words} {
            lassign [yield [list req $words]] code val
            if {$code eq "err"} {return -code error $val}
            return $val
        }
        proc outliner {args} {return [plug::ask $args]}
        proc plug::start {script} {
            variable n
            variable cur ::plug::co[incr n]
            return [coroutine $cur plug::Body $script]
        }
        proc plug::Body {script} {
            if {[catch {uplevel #0 $script} res]} {return [list fail $res]}
            return [list done $res]
        }
        proc plug::resume {answer} {
            variable cur
            return [$cur $answer]
        }
    }
    variable words
    array set words {
        read "Read single blocks of the pages that it is on"
        read-pages "Read whole pages that it is on"
        write "Change the blocks of the pages that it is on"
        commands "Add commands to the command list and the slash menu"
        notify "Show messages in the status line"
        network "Use the network"
        files "Read files outside the graph"
    }
}

# ---- Manifests and scope -------------------------------------------------

# Reads the plugins of a folder. Each plugin is a folder with plugin.json.
proc ol::plugin::discover {dir} {
    variable P
    foreach f [glob -nocomplain -directory $dir -- */plugin.json] {
        if {[catch {
            package require json
            set m [json::json2dict [ol::graph::readfile $f]]
            set id [dict get $m id]
            if {![regexp {^[a-z0-9][a-z0-9._-]*$} $id]} {error "bad id"}
            foreach {k default} {name "" version 0 description "" kind tcl main "" grants {}} {
                if {![dict exists $m $k]} {dict set m $k $default}
            }
            if {[dict get $m name] eq ""} {dict set m name $id}
            if {[dict get $m kind] ni {tcl wasm}} {error "bad kind"}
            dict set m dir [file dirname $f]
            dict set P $id $m
        } err]} {
            Record "" load [file dirname $f] "error: $err" ""
        }
    }
}

proc ol::plugin::ids {} {
    variable P
    return [lsort [dict keys $P]]
}

proc ol::plugin::manifest {id} {
    variable P
    return [dict get $P $id]
}

# Gives the grants of a plugin as {name host-or-empty} pairs.
proc ol::plugin::Grants {id} {
    variable P
    set out {}
    foreach g [dict get $P $id grants] {
        set i [string first : $g]
        if {$i > 0} {
            lappend out [string range $g 0 [expr {$i - 1}]] [string range $g [expr {$i + 1}] end]
        } else {
            lappend out $g ""
        }
    }
    return $out
}

proc ol::plugin::has_grant {id grant} {
    foreach {g arg} [Grants $id] {
        if {$g eq $grant} {return 1}
    }
    return 0
}

# Gives one sentence for each grant of a plugin, for the plugin panel.
proc ol::plugin::grant_text {id} {
    variable words
    set out {}
    foreach {g arg} [Grants $id] {
        if {[info exists words($g)]} {
            set s $words($g)
            if {$arg ne ""} {append s ": $arg"}
        } else {
            set s "Unknown grant: $g"
        }
        lappend out $s
    }
    return $out
}

proc ol::plugin::scope_of {id} {
    variable scope
    if {[dict exists $scope $id]} {return [dict get $scope $id]}
    return {mode off pages {}}
}

proc ol::plugin::mode {id} {
    return [dict get [scope_of $id] mode]
}

# Tells if a plugin is on for a page.
proc ol::plugin::in_scope {id key} {
    set s [scope_of $id]
    switch -- [dict get $s mode] {
        graph {return 1}
        pages {return [expr {$key in [dict get $s pages]}]}
    }
    return 0
}

# Sets the scope of a plugin. mode is off, graph, or pages.
proc ol::plugin::set_scope {id mode {pages {}}} {
    variable scope
    variable RT
    set old [scope_of $id]
    if {$mode eq "pages" && ![llength $pages]} {set mode off}
    dict set scope $id [dict create mode $mode pages $pages]
    if {$old ne [dict get $scope $id]} {
        set names {}
        foreach p $pages {lappend names [ol::graph::pagename $p]}
        Record $id scope [join $names ", "] ok "The user set the scope to $mode."
    }
    if {$mode eq "off"} {
        unload $id
    } elseif {![info exists RT($id,loaded)]} {
        load $id
    }
    SaveScope
}

# Turns a plugin on or off for one page.
proc ol::plugin::set_page {id key on} {
    set s [scope_of $id]
    set pages [dict get $s pages]
    set mode [dict get $s mode]
    if {$mode eq "graph"} {
        if {$on} return
        set pages {}
    }
    set i [lsearch -exact $pages $key]
    if {$on && $i < 0} {lappend pages $key}
    if {!$on && $i >= 0} {set pages [lreplace $pages $i $i]}
    set_scope $id pages $pages
}

proc ol::plugin::SaveScope {} {
    variable scope
    if {[llength [info commands ::ol::settings_set]]} {
        ol::settings_set "plugins $::ol::graph::root" $scope
    }
}

# Reads the plugins and their scope, and loads the plugins that are on.
proc ol::plugin::load_all {{dirs ""}} {
    variable scope
    variable logfile
    if {$dirs eq ""} {
        set dirs [list [file join $::ol::graph::root logseq outliner-plugins]]
        if {[llength [info commands ::ol::datadir]] && [ol::datadir] ne ""} {
            lappend dirs [file join [ol::datadir] plugins]
            set name [file tail [ol::cachepath $::ol::graph::root]]
            set logfile [file join [ol::datadir] activity [file rootname $name].log]
        }
    }
    foreach d $dirs {discover $d}
    if {[llength [info commands ::ol::setting]]} {
        set scope [ol::setting "plugins $::ol::graph::root" [dict create]]
    }
    ReadLog
    foreach id [ids] {
        if {[mode $id] ne "off"} {catch {load $id}}
    }
}

# ---- The activity log ----------------------------------------------------

proc ol::plugin::Now {} {
    if {[llength [info commands ::clock]]} {return [clock milliseconds]}
    return 0
}

# Adds an entry. result is ok, "blocked: REASON", or "error: TEXT".
proc ol::plugin::Record {id action target result detail} {
    variable log
    variable seq
    variable listeners
    incr seq
    lappend log [dict create seq $seq time [Now] plugin $id action $action target $target result $result detail $detail]
    if {[llength $log] > 20000} {
        variable hashed
        flushlog
        set drop [expr {[llength $log] - 10000}]
        set log [lrange $log $drop end]
        incr hashed -$drop
    }
    foreach cmd $listeners {after idle $cmd}
}

proc ol::plugin::listen {cmd} {
    variable listeners
    if {$cmd ni $listeners} {lappend listeners $cmd}
}

# Gives the text of an entry that the hash chain signs.
proc ol::plugin::EntryText {e} {
    set parts {}
    foreach k {seq time plugin action target result detail} {
        lappend parts "\"$k\":[ol::export::jstr [dict get $e $k]]"
    }
    return [join $parts ,]
}

# Writes the new entries to the log file. Each line has the hash of the
# line before it, so a change or a removal of a line shows.
proc ol::plugin::flushlog {} {
    variable log
    variable hashed
    variable lasthash
    variable logfile
    set lines {}
    set n [llength $log]
    for {set i $hashed} {$i < $n} {incr i} {
        set e [lindex $log $i]
        set body [EntryText $e]
        set h [ol::sha256::hex "$lasthash\n$body"]
        lappend lines "{$body,\"prev\":\"$lasthash\",\"hash\":\"$h\"}"
        set lasthash $h
    }
    set hashed $n
    if {$logfile ne "" && [llength $lines]} {
        file mkdir [file dirname $logfile]
        set ch [open $logfile a]
        fconfigure $ch -translation binary
        puts -nonewline $ch [encoding convertto utf-8 "[join $lines \n]\n"]
        close $ch
    }
    return [llength $lines]
}

# Reads the log file at the start: the last entries and the last hash.
proc ol::plugin::ReadLog {} {
    variable log
    variable hashed
    variable lasthash
    variable logfile
    variable seq
    if {$logfile eq "" || ![file exists $logfile]} return
    package require json
    set lines [split [string trimright [ol::graph::readfile $logfile] \n] \n]
    set old {}
    foreach line [lrange $lines end-1999 end] {
        if {[catch {set d [json::json2dict $line]}]} continue
        set lasthash [dict get $d hash]
        set seq [dict get $d seq]
        dict unset d prev
        dict unset d hash
        lappend old $d
    }
    set log [concat $old $log]
    set hashed [llength $old]
}

# Checks the hash chain of the log file. Gives {ok COUNT} or {bad LINE}.
proc ol::plugin::verify {} {
    variable logfile
    flushlog
    if {$logfile eq "" || ![file exists $logfile]} {return {ok 0}}
    set prev [string repeat 0 64]
    set n 0
    foreach line [split [string trimright [ol::graph::readfile $logfile] \n] \n] {
        incr n
        if {![regexp {^\{(.*),"prev":"([0-9a-f]{64})","hash":"([0-9a-f]{64})"\}$} $line -> body p h]} {
            return [list bad $n]
        }
        if {$p ne $prev || [ol::sha256::hex "$prev\n$body"] ne $h} {return [list bad $n]}
        set prev $h
    }
    return [list ok $n]
}

# Gives the entries, newest first. filter is a text, plugin is an id or "".
proc ol::plugin::entries {{filter ""} {plugin ""} {max 500}} {
    variable log
    set out {}
    set f [string tolower $filter]
    for {set i [expr {[llength $log] - 1}]} {$i >= 0 && [llength $out] < $max} {incr i -1} {
        set e [lindex $log $i]
        if {$plugin ne "" && [dict get $e plugin] ne $plugin} continue
        if {$f ne "" && [string first $f [string tolower [dict values $e]]] < 0} continue
        lappend out $e
    }
    return $out
}

# Gives what a plugin did: the pages that it read and changed, and counts.
proc ol::plugin::summary {id} {
    variable log
    set read [dict create]
    set written [dict create]
    set blocked 0
    set calls 0
    foreach e $log {
        if {[dict get $e plugin] ne $id} continue
        incr calls
        set r [dict get $e result]
        if {[string match "blocked*" $r]} {incr blocked; continue}
        if {$r ne "ok"} continue
        set page [lindex [split [dict get $e target] ›] 0]
        set page [string trim $page]
        switch -glob -- [dict get $e action] {
            read* {if {$page ne ""} {dict incr read $page}}
            write* {if {$page ne ""} {dict incr written $page}}
        }
    }
    return [dict create calls $calls blocked $blocked read $read written $written]
}

# ---- Private data --------------------------------------------------------
#
# No plugin sees a private page, a private block, or a private property,
# with any grant and any scope:
#   - a page with the property private:: true, or a page of the list
#     :plugins/private-pages of config.edn;
#   - a block with the property private:: true, and its descendants;
#   - a property of the list :plugins/private-properties of config.edn.

proc ol::plugin::PrivateConfig {} {
    variable privcfg
    variable privroot
    if {[info exists privcfg] && $privroot eq $::ol::graph::root} {return $privcfg}
    set raw [ol::graph::config raw]
    set pages {}
    foreach x [lindex [ol::edn::get $raw plugins/private-pages {vec {}}] 1] {
        lappend pages [ol::graph::lc [ol::edn::scalar $x]]
    }
    set props {}
    foreach x [lindex [ol::edn::get $raw plugins/private-properties {vec {}}] 1] {
        lappend props [string tolower [ol::edn::scalar $x]]
    }
    set privroot $::ol::graph::root
    set privcfg [list $pages $props]
    return $privcfg
}

proc ol::plugin::page_private {key} {
    lassign [PrivateConfig] pages props
    if {$key in $pages} {return 1}
    if {![ol::graph::exists $key]} {return 0}
    set p [ol::query::PageProps $key]
    return [expr {[dict exists $p private] && [dict get $p private] eq "true"}]
}

proc ol::plugin::block_private {b} {
    while {$b ne ""} {
        set c [ol::graph::content $b]
        if {[string first private $c] >= 0} {
            set p [dict get [ol::graph::meta $b] props]
            if {[dict exists $p private] && [dict get $p private] eq "true"} {return 1}
        }
        set b [ol::graph::parent $b]
    }
    return 0
}

# Gives block content with the private properties removed.
proc ol::plugin::Public {content} {
    lassign [PrivateConfig] pages props
    if {![llength $props] || [string first :: $content] < 0} {return $content}
    set out {}
    foreach l [split $content \n] {
        if {[regexp {^\s*([^\s:]+)::} $l -> k] && [string tolower $k] in $props} continue
        lappend out $l
    }
    return [join $out \n]
}

# Gives what a plugin received: a list of {page text count time}, for the
# blocks and the pages of each read with the result ok. page is a page
# name, or "" for each page. id is a plugin, or "" for each plugin.
proc ol::plugin::seen {id {page ""}} {
    variable log
    set d [dict create]
    foreach e $log {
        if {$id ne "" && [dict get $e plugin] ne $id} continue
        if {[dict get $e result] ne "ok" || ![string match "read:*" [dict get $e action]]} continue
        set target [dict get $e target]
        set i [string first " \u203A " $target]
        if {$i >= 0} {
            set p [string range $target 0 [expr {$i - 1}]]
            set what [string range $target [expr {$i + 3}] end]
        } else {
            set p $target
            set what "([string range [dict get $e action] 6 end])"
        }
        if {$p eq "" || ($page ne "" && ![string equal -nocase $p $page])} continue
        set k [list [dict get $e plugin] $p $what]
        if {[dict exists $d $k]} {
            lassign [dict get $d $k] c t
            dict set d $k [list [incr c] [dict get $e time]]
        } else {
            dict set d $k [list 1 [dict get $e time]]
        }
    }
    set out {}
    dict for {k v} $d {
        lassign $k plug p what
        lappend out [list $plug $p $what [lindex $v 0] [lindex $v 1]]
    }
    return [lsort -index 1 [lsort -index 0 $out]]
}

# ---- Checks --------------------------------------------------------------

proc ol::plugin::Blocked {id action target reason} {
    Record $id $action $target "blocked: $reason" ""
    return -code error -errorcode {OUTLINER BLOCKED} "blocked: $reason"
}

# Checks a grant and the scope of a page. An error stops the call.
proc ol::plugin::Check {id grant action target key} {
    variable P
    if {![has_grant $id $grant]} {
        Blocked $id $action $target "the plugin has no grant \"$grant\""
    }
    if {$key ne "" && ![in_scope $id $key]} {
        Blocked $id $action $target "the plugin is not on for this page"
    }
    if {$key ne "" && [page_private $key]} {
        Blocked $id $action "a private page" "the page is private"
    }
}

proc ol::plugin::Excerpt {text} {
    set t [lindex [split $text \n] 0]
    if {[string length $t] > 60} {set t "[string range $t 0 57]..."}
    return $t
}

proc ol::plugin::Target {b} {
    return "[ol::graph::pagename [ol::graph::page_of $b]] › [Excerpt [ol::graph::content $b]]"
}

# Gives the block of a handle, or stops with an error.
proc ol::plugin::Block {id action b} {
    if {![string is integer -strict $b] || ![ol::graph::alive $b]} {
        Record $id $action $b "error: no such block" ""
        return -code error "no such block: $b"
    }
    return $b
}

# ---- The API -------------------------------------------------------------

proc ol::plugin::CurrentPage {} {
    if {[llength [info commands ::ol::app::current_page]]} {return [ol::app::current_page]}
    variable testpage
    if {[info exists testpage]} {return $testpage}
    return ""
}

proc ol::plugin::page_current {id} {
    set key [CurrentPage]
    if {$key eq ""} {return ""}
    Check $id read "read: current page" [ol::graph::pagename $key] $key
    Record $id "read: current page" [ol::graph::pagename $key] ok ""
    return [ol::graph::pagename $key]
}

proc ol::plugin::page_list {id} {
    Check $id read "read: page list" "" ""
    set out {}
    set hidden 0
    foreach key [ol::graph::pages] {
        if {[in_scope $id $key] && ![page_private $key]} {lappend out [ol::graph::pagename $key]} else {incr hidden}
    }
    Record $id "read: page list" "" ok "[llength $out] names given, $hidden names withheld"
    return [lsort -dictionary $out]
}

proc ol::plugin::page_blocks {id name} {
    set key [ol::graph::resolve $name]
    Check $id read-pages "read: blocks of a page" [ol::graph::pagename $key] $key
    if {![ol::graph::exists $key]} {
        Record $id "read: blocks of a page" $name ok "no such page"
        return {}
    }
    set ids {}
    set hidden 0
    foreach b [ol::graph::blocks $key] {
        if {[block_private $b]} {incr hidden} else {lappend ids $b}
    }
    Record $id "read: blocks of a page" [ol::graph::pagename $key] ok "[llength $ids] block handles given, $hidden private blocks withheld"
    return $ids
}

proc ol::plugin::page_read {id name} {
    set key [ol::graph::resolve $name]
    Check $id read-pages "read: page text" [ol::graph::pagename $key] $key
    if {![ol::graph::exists $key]} {
        Record $id "read: page text" $name ok "no such page"
        return ""
    }
    set out {}
    set hidden 0
    foreach b [ol::graph::blocks $key] {
        if {[block_private $b]} {incr hidden; continue}
        set c [Public [lindex [ol::block::split_hidden [ol::graph::content $b] [ol::graph::format_of $b]] 0]]
        if {[ol::graph::kind $b] eq "block"} {
            lappend out [ol::fmt::blocksrc md block [ol::graph::level $b] $c "\t"]
        } else {
            lappend out $c ""
        }
    }
    set text "[join $out \n]\n"
    Record $id "read: page text" [ol::graph::pagename $key] ok "[string length $text] characters, [llength $out] blocks, $hidden private blocks withheld"
    return $text
}

proc ol::plugin::block_get {id b} {
    set b [Block $id "read: block" $b]
    set key [ol::graph::page_of $b]
    if {[block_private $b]} {
        Blocked $id "read: block" "a private block of [ol::graph::pagename $key]" "the block is private"
    }
    Check $id read "read: block" [Target $b] $key
    set m [ol::graph::meta $b]
    set content [Public [ol::graph::content $b]]
    set props [dict get $m props]
    foreach k [lindex [PrivateConfig] 1] {dict unset props $k}
    Record $id "read: block" [Target $b] ok "[string length $content] characters"
    return [dict create id $b content $content level [ol::graph::level $b] \
        page [ol::graph::pagename $key] marker [dict get $m marker] priority [dict get $m priority] \
        properties $props refs [dict get $m refs] uuid [dict get $m uuid]]
}

proc ol::plugin::block_set {id b content} {
    set b [Block $id "write: block" $b]
    set key [ol::graph::page_of $b]
    Check $id write "write: block" [Target $b] $key
    set target [Target $b]
    ol::graph::begin
    ol::graph::set_content $b $content
    ol::graph::commit
    Record $id "write: block" $target ok "The text that it wrote: [string range $content 0 400]"
    return ""
}

proc ol::plugin::block_insert {id b where content} {
    set b [Block $id "write: new block" $b]
    set key [ol::graph::page_of $b]
    Check $id write "write: new block" [Target $b] $key
    if {$where ni {before after child}} {return -code error "bad place \"$where\": must be before, after, or child"}
    ol::graph::begin
    set new [ol::outline::insert $b $where $content]
    ol::graph::commit
    Record $id "write: new block" "[ol::graph::pagename $key] › [Excerpt $content]" ok "$where the block: [Excerpt [ol::graph::content $b]]. The text that it wrote: [string range $content 0 400]"
    return $new
}

proc ol::plugin::page_append {id name content} {
    set key [ol::graph::resolve $name]
    Check $id write "write: new block" [ol::graph::pagename $key] $key
    set ids [ol::graph::blocks $key]
    set last [lindex $ids end]
    ol::graph::begin
    if {[llength $ids] == 1 && [ol::graph::content $last] eq ""} {
        ol::graph::set_content $last $content
        set new $last
    } else {
        set f [ol::graph::file_of $last]
        set new [ol::graph::new_block $f [llength [ol::graph::order $f]] 1 $content]
    }
    ol::graph::commit
    Record $id "write: new block" "[ol::graph::pagename $key] › [Excerpt $content]" ok "At the end of the page. The text that it wrote: [string range $content 0 400]"
    return $new
}

proc ol::plugin::block_delete {id b} {
    set b [Block $id "write: delete block" $b]
    set key [ol::graph::page_of $b]
    Check $id write "write: delete block" [Target $b] $key
    set target [Target $b]
    ol::graph::begin
    ol::outline::delete [list $b]
    ol::graph::commit
    Record $id "write: delete block" $target ok ""
    return ""
}

proc ol::plugin::query {id text} {
    Check $id read "read: query" $text ""
    set res [ol::query::run $text [CurrentPage]]
    set out {}
    set hidden 0
    foreach it [dict get $res items] {
        lassign $it kind v
        if {$kind eq "block"} {
            if {[in_scope $id [ol::graph::page_of $v]] && ![page_private [ol::graph::page_of $v]] && ![block_private $v]} {
                lappend out $v
            } else {
                incr hidden
            }
        }
    }
    Record $id "read: query" $text ok "[llength $out] blocks given, $hidden blocks withheld"
    return $out
}

proc ol::plugin::notify {id text} {
    Check $id notify "notify" [Excerpt $text] ""
    Record $id notify [Excerpt $text] ok ""
    if {[llength [info commands ::ol::app::build]]} {set ::ol::app::status "[dict get [manifest $id] name]: $text"}
    return ""
}

proc ol::plugin::logtext {id text} {
    Record $id log [Excerpt $text] ok ""
    return ""
}

# The network and the files outside the graph are not open to a plugin in
# this version. Each try is in the log.
proc ol::plugin::http {id url} {
    set host ""
    regexp {^[a-z]+://([^/:]+)} $url -> host
    set ok 0
    foreach {g arg} [Grants $id] {
        if {$g eq "network" && ($arg eq "" || $arg eq $host)} {set ok 1}
    }
    if {!$ok} {Blocked $id network $url "the plugin has no grant for the host \"$host\""}
    Blocked $id network $url "this version has no network for plugins"
}

proc ol::plugin::file_read {id path} {
    if {![has_grant $id files]} {Blocked $id "file: read" $path "the plugin has no grant \"files\""}
    Blocked $id "file: read" $path "this version has no file access for plugins"
}

# Adds a command of a plugin. kind is command (the command list) or slash.
proc ol::plugin::command_add {id kind label handle} {
    variable RT
    Check $id commands "command: add" $label ""
    set full "[dict get [manifest $id] name]: $label"
    lappend RT($id,cmds) [list $kind $full]
    dict set RT($id,handles) $label $handle
    if {$kind eq "slash"} {
        if {[llength [info commands ::ol::popup::add_command]]} {
            ol::popup::add_command $full [list ol::plugin::RunSlash $id $handle]
        }
    } else {
        if {[llength [info commands ::ol::app::add_command]]} {
            ol::app::add_command $full [list ol::plugin::run $id $handle ""]
        }
    }
    Record $id "command: add" $label ok $kind
    return ""
}

# ---- Tcl plugins ---------------------------------------------------------

# The command "outliner" of a Tcl plugin calls this.
proc ol::plugin::Api {id args} {
    set a [lindex $args 0]
    set b [lindex $args 1]
    set rest [lrange $args 2 end]
    switch -- "$a $b" {
        "page current" {return [page_current $id]}
        "page list" {return [page_list $id]}
        "page blocks" {return [page_blocks $id {*}$rest]}
        "page read" {return [page_read $id {*}$rest]}
        "page append" {return [page_append $id {*}$rest]}
        "block get" {return [block_get $id {*}$rest]}
        "block set" {return [block_set $id {*}$rest]}
        "block insert" {return [block_insert $id {*}$rest]}
        "block delete" {return [block_delete $id {*}$rest]}
        "file read" {return [file_read $id {*}$rest]}
    }
    set rest [lrange $args 1 end]
    switch -- $a {
        query {return [query $id {*}$rest]}
        notify {return [notify $id {*}$rest]}
        log {return [logtext $id {*}$rest]}
        http {return [http $id {*}$rest]}
        command {return [command_add $id command [lindex $rest 0] [list tcl [lindex $rest 1]]]}
        slash {return [command_add $id slash [lindex $rest 0] [list tcl [lindex $rest 1]]]}
        on {
            variable RT
            lappend RT($id,on,[lindex $rest 0]) [lindex $rest 1]
            return ""
        }
    }
    return -code error "unknown outliner command \"$args\""
}

# Finds the isolation level that this program can give a plugin.
#   vm       a guest of ztcl::vm with its own kernel
#   process  a child process in the sandbox of the system
#   sandbox  a safe interpreter (Tcl) or the WebAssembly engine, in the
#            process of the app
proc ol::plugin::isolation {} {
    variable level
    variable levelnote
    if {$level ne ""} {return $level}
    set level sandbox
    set levelnote "This build of ztk gives a plugin no virtual machine and no child process."
    if {![catch {package require Thread}]} {
        foreach lv {vm process} {
            if {![catch {thread::create -isolation $lv {thread::wait}} t]} {
                catch {thread::release $t}
                # A thread that can serve calls with no "thread" capability
                # is needed for a safe driver. See docs/dev/plugins.md.
                set levelnote "The level $lv exists on this host. This version does not use it yet."
                break
            }
        }
    }
    return $level
}

# Gives the isolation of one plugin as a sentence for the plugin panel.
proc ol::plugin::isolation_text {id} {
    variable levelnote
    isolation
    if {[dict get [manifest $id] kind] eq "wasm"} {
        set s "WebAssembly sandbox inside the app. The module has only its own memory."
    } else {
        set s "Safe interpreter inside the app. The script has no file, network, or program command."
    }
    return "$s $levelnote"
}

# Loads a plugin: runs its main script or makes its WebAssembly instance.
proc ol::plugin::load {id} {
    variable RT
    variable P
    variable prelude
    if {[info exists RT($id,loaded)]} return
    set m [dict get $P $id]
    set main [file join [dict get $m dir] [dict get $m main]]
    set RT($id,loaded) 1
    set RT($id,cmds) {}
    set RT($id,handles) [dict create]
    set t0 [Micros]
    if {[dict get $m kind] eq "tcl"} {
        # A new interpreter for each session. It keeps no data after unload.
        set i [interp create -safe]
        set RT($id,interp) $i
        interp eval $i $prelude
        set script [ol::graph::readfile $main]
        Invoke $id load $script
        Record $id load [dict get $m name] ok "Tcl, [string length $script] characters, started in [format %.1f [expr {([Micros] - $t0) / 1000.0}]] ms"
    } else {
        LoadWasm $id $main
        Record $id load [dict get $m name] ok "WebAssembly, started in [format %.1f [expr {([Micros] - $t0) / 1000.0}]] ms"
    }
}

proc ol::plugin::Micros {} {
    if {[llength [info commands ::clock]]} {return [clock microseconds]}
    return 0
}

# Runs a script in the runtime of a Tcl plugin. The plugin gives each of
# its requests as data. The host checks, answers, and records each one.
proc ol::plugin::Invoke {id what script} {
    variable RT
    set i $RT($id,interp)
    set r [Guard $id $what [list interp eval $i [list plug::start $script]]]
    set n 0
    while {[lindex $r 0] eq "req"} {
        if {[incr n] > 100000} {
            Record $id $what "" "error: too many calls in one run" ""
            return ""
        }
        set code [catch {Api $id {*}[lindex $r 1]} val]
        set r [Guard $id $what [list interp eval $i [list plug::resume [list [expr {$code ? "err" : "ok"}] $val]]]]
    }
    if {[lindex $r 0] eq "fail"} {
        Record $id $what "" "error: [Excerpt [lindex $r 1]]" ""
        return ""
    }
    return [lindex $r 1]
}

# Unloads a plugin and removes its commands.
proc ol::plugin::unload {id} {
    variable RT
    if {![info exists RT($id,loaded)]} return
    foreach c $RT($id,cmds) {
        lassign $c kind label
        if {$kind eq "slash"} {
            catch {ol::popup::remove_command $label}
        } else {
            catch {ol::app::remove_command $label}
        }
    }
    if {[info exists RT($id,interp)]} {catch {interp delete $RT($id,interp)}}
    if {[info exists RT($id,wasm)]} {catch {ztcl::wasm delete $RT($id,wasm) $RT($id,module)}}
    array unset RT $id,*
    Record $id unload [dict get [manifest $id] name] ok ""
}

# Runs a script of the host for a plugin, inside the compute limit.
proc ol::plugin::Guard {id what script} {
    variable limit
    if {[llength [info commands ::ztk::limit]]} {
        set code [catch {ztk::limit -compute $limit $script} res opts]
    } else {
        set code [catch {uplevel #0 $script} res opts]
    }
    if {$code == 1} {
        Record $id $what "" "error: [Excerpt $res]" ""
        return ""
    }
    return $res
}

# Runs a command of a plugin. arg is the block of a slash command, or "".
proc ol::plugin::run {id handle arg} {
    variable RT
    if {![info exists RT($id,loaded)]} return
    set key [CurrentPage]
    if {$key ne "" && ![in_scope $id $key]} {
        Record $id "command: run" [ol::graph::pagename $key] "blocked: the plugin is not on for this page" ""
        if {[llength [info commands ::ol::app::build]]} {
            set ::ol::app::status "[dict get [manifest $id] name] is not on for this page."
        }
        return
    }
    lassign $handle kind what
    Record $id "command: run" [expr {$key eq "" ? "" : [ol::graph::pagename $key]}] ok ""
    if {$kind eq "tcl"} {
        Invoke $id "command: run" [list apply [list {block} $what] $arg]
    } else {
        Guard $id "command: run" [list ztcl::wasm call $RT($id,wasm) run $what]
    }
}

# Runs a command of a plugin by its label. A test uses it.
proc ol::plugin::run_label {id label {arg ""}} {
    variable RT
    run $id [dict get $RT($id,handles) $label] $arg
}

# Runs a slash command of a plugin for the block in the editor.
proc ol::plugin::RunSlash {id handle t} {
    set b $::ol::view::V($t,eid)
    set r $::ol::view::V($t,erow)
    ol::edit::stop $t
    run $id $handle $b
    ol::edit::focus_block $t $b end $r
}

# Tells the plugins about an event of a page: change or open.
proc ol::plugin::emit {event key} {
    variable RT
    foreach id [ids] {
        if {![info exists RT($id,loaded)] || ![in_scope $id $key]} continue
        if {[info exists RT($id,on,$event)]} {
            foreach script $RT($id,on,$event) {
                Record $id "event: $event" [ol::graph::pagename $key] ok ""
                Invoke $id "event: $event" [list apply [list {page} $script] [ol::graph::pagename $key]]
            }
        }
        if {[info exists RT($id,wasm)] && [info exists RT($id,export,on_$event)]} {
            Record $id "event: $event" [ol::graph::pagename $key] ok ""
            Guard $id "event: $event" [list ztcl::wasm call $RT($id,wasm) on_$event]
        }
    }
}

# ---- WebAssembly plugins -------------------------------------------------
#
# A module imports its host functions from the module "outliner". A text
# goes to the host as an address and a length in the memory of the module.
# A text from the host goes into a buffer of the module: the function gets
# the address and the size of the buffer, and gives the length of the text,
# or -1 when the call is blocked. docs/dev/plugins.md has each function.

proc ol::plugin::LoadWasm {id main} {
    variable RT
    package require ztcl::wasm
    set ch [open $main r]
    fconfigure $ch -translation binary
    set bytes [read $ch]
    close $ch
    set mod [ztcl::wasm new $bytes]
    set RT($id,module) $mod
    set imports {}
    foreach {m name kind type} [ztcl::wasm imports $mod] {
        if {$m ne "outliner" || $kind ne "func"} continue
        if {[llength [info commands ::ol::plugin::W_$name]]} {
            lappend imports $name [list ol::plugin::W_$name $id]
        } else {
            lappend imports $name [list ol::plugin::W_unknown $id $name]
        }
    }
    set w [ztcl::wasm instantiate $mod -imports [list outliner $imports]]
    set RT($id,wasm) $w
    foreach {name kind type} [ztcl::wasm exports $mod] {
        if {$kind eq "func"} {set RT($id,export,$name) 1}
    }
    if {[info exists RT($id,export,init)]} {
        Guard $id load [list ztcl::wasm call $w init]
    }
}

proc ol::plugin::WStr {id ptr len} {
    variable RT
    if {$len <= 0} {return ""}
    return [encoding convertfrom utf-8 [ztcl::wasm memory $RT($id,wasm) read $ptr $len]]
}

# Writes a text into a buffer of the module. Gives the length in bytes.
proc ol::plugin::WOut {id text buf cap} {
    variable RT
    set bytes [encoding convertto utf-8 $text]
    set n [string length $bytes]
    if {$n > $cap} {set bytes [string range $bytes 0 [expr {$cap - 1}]]}
    if {$cap > 0 && $n > 0} {ztcl::wasm memory $RT($id,wasm) write $buf $bytes}
    return $n
}

proc ol::plugin::W_unknown {id name args} {
    Record $id "call: $name" "" "blocked: the host has no function \"$name\"" ""
    return -1
}

proc ol::plugin::W_log {id ptr len} {
    logtext $id [WStr $id $ptr $len]
    return
}

proc ol::plugin::W_notify {id ptr len} {
    if {[catch {notify $id [WStr $id $ptr $len]}]} {return -1}
    return 0
}

proc ol::plugin::W_page_current {id buf cap} {
    if {[catch {page_current $id} name]} {return -1}
    return [WOut $id $name $buf $cap]
}

proc ol::plugin::W_page_list {id buf cap} {
    if {[catch {page_list $id} names]} {return -1}
    return [WOut $id [join $names \n] $buf $cap]
}

proc ol::plugin::W_page_read {id nptr nlen buf cap} {
    if {[catch {page_read $id [WStr $id $nptr $nlen]} text]} {return -1}
    return [WOut $id $text $buf $cap]
}

proc ol::plugin::W_page_append {id nptr nlen tptr tlen} {
    if {[catch {page_append $id [WStr $id $nptr $nlen] [WStr $id $tptr $tlen]}]} {return -1}
    return 0
}

proc ol::plugin::W_block_set {id nptr nlen index tptr tlen} {
    set name [WStr $id $nptr $nlen]
    if {[catch {
        set ids [page_blocks $id $name]
        block_set $id [lindex $ids $index] [WStr $id $tptr $tlen]
    }]} {return -1}
    return 0
}

proc ol::plugin::W_query {id qptr qlen buf cap} {
    if {[catch {query $id [WStr $id $qptr $qlen]} ids]} {return -1}
    set lines {}
    foreach b $ids {
        lappend lines "[ol::graph::pagename [ol::graph::page_of $b]]\t[lindex [split [ol::graph::content $b] \n] 0]"
    }
    return [WOut $id [join $lines \n] $buf $cap]
}

proc ol::plugin::W_command_add {id lptr llen cmd} {
    if {[catch {command_add $id command [WStr $id $lptr $llen] [list wasm $cmd]}]} {return -1}
    return 0
}

proc ol::plugin::W_http_get {id uptr ulen buf cap} {
    catch {http $id [WStr $id $uptr $ulen]}
    return -1
}

proc ol::plugin::W_file_read {id pptr plen buf cap} {
    catch {file_read $id [WStr $id $pptr $plen]}
    return -1
}
