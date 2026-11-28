# Outliner: the light and the dark theme.
# SPDX-License-Identifier: AGPL-3.0-or-later

namespace eval ol::theme {
    variable name light
    variable size 11
    variable custom [dict create]   ;# colors that a plugin or the user set
    variable themes
    set themes(light) {
        bg #ffffff fg #1f2933 dim #8a94a0 link #1a6fb5 accent #2563eb accentfg #ffffff
        codebg #f1f3f5 markbg #fdeb9c selbg #dbeafe border #e3e6ea side #f7f8f9
        hover #eceff2 quote #5f6b7a tag #1a6fb5 done #9aa3ad embed #f5f8fc
        prio #b45309 todo #2563eb header #52606d node #5b8def edge #c9d1da field #ffffff
        selrow #e4efff caret #1f2933
    }
    set themes(dark) {
        bg #1b1e24 fg #d7dce2 dim #77818d link #6fb1ee accent #4c8df6 accentfg #ffffff
        codebg #262b33 markbg #6b5a12 selbg #2c4a78 border #2e343d side #15181d
        hover #262b33 quote #9aa5b1 tag #6fb1ee done #68727d embed #20252d
        prio #e0a458 todo #6fb1ee header #a3adb8 node #6fa0f5 edge #3a424d field #22262d
        selrow #253a5c caret #e6eaee
    }
}

proc ol::theme::color {key} {
    variable name
    variable themes
    variable custom
    if {[dict exists $custom $name $key]} {return [dict get $custom $name $key]}
    return [dict get $themes($name) $key]
}

# Sets one color of a theme. A plugin uses it.
proc ol::theme::setcolor {theme key value} {
    variable custom
    dict set custom $theme $key $value
}

# Gives the stylesheet of the widgets for the theme.
proc ol::theme::css {} {
    foreach k {bg fg dim link accent accentfg border side hover field selbg} {
        set $k [color $k]
    }
    return "
:root { --bg: $bg; --fg: $fg; --muted: $dim; --accent: $accent; --accent-fg: $accentfg; --border: $border; --field-bg: $field; }
Frame { background: $bg; }
Text { background: $bg; color: $fg; border: none; outline: none; caret-color: $fg; }
Text:focus { border: none; outline: none; }
Text::selection { background: $selbg; }
Canvas { background: $bg; }
Frame.side { background: $side; }
Frame.bar { background: $bg; }
Frame.line { background: $border; }
Frame.pop { background: $field; border: 1px solid $border; border-radius: 8px; box-shadow: 0 4px 16px rgba(0,0,0,0.18); }
Label { background: $bg; color: $fg; }
Label.side { background: $side; color: $fg; padding: 4px 10px; border-radius: 6px; }
Label.side:hover { background: $hover; }
Label.sidehead { background: $side; color: $dim; padding: 8px 10px 2px 10px; font-size: 11px; }
Label.tool { background: $bg; color: $fg; padding: 4px 9px; border-radius: 6px; font-size: 15px; }
Label.tool:hover { background: $hover; }
Label.plug { font-size: 12px; color: $dim; padding: 5px 9px; }
Label.status { background: $bg; color: $dim; font-size: 11px; padding: 2px 8px; }
Label.pophead { background: $field; color: $dim; font-size: 11px; padding: 4px 8px; }
Entry { background: $field; color: $fg; border: 1px solid $border; border-radius: 6px; padding: 4px 8px; }
Entry:focus { border: 1px solid $accent; }
Listbox { background: $field; color: $fg; border: none; }
Scrollbar { background: $bg; }
"
}

# Applies the theme to the widgets and to each view.
proc ol::theme::apply {{theme ""}} {
    variable name
    if {$theme ne ""} {set name $theme}
    ztk::style add [css]
    foreach t [ol::view::all] {tags $t}
}

proc ol::theme::toggle {} {
    variable name
    apply [expr {$name eq "light" ? "dark" : "light"}]
}

# Configures the tags of a view.
proc ol::theme::tags {t} {
    variable size
    set s $size
    set caret [expr {$::ol::view::V($t,erow) eq "" ? [color bg] : [color caret]}]
    $t configure -font [list TkDefaultFont $s] -insertbackground $caret \
        -selectbackground [color selbg] -selectforeground [color fg] \
        -background [color bg] -foreground [color fg]
    set ind 22
    for {set d 0} {$d < 24} {incr d} {
        set x [expr {4 + $d * $ind}]
        $t tag configure d$d -lmargin1 $x -lmargin2 [expr {$x + 30}] -tabs [list [expr {$x + 14}] [expr {$x + 30}]]
        $t tag configure e$d -lmargin1 [expr {$x + 30}] -lmargin2 [expr {$x + 30}]
        $t tag configure p$d -lmargin1 [expr {$x + 8}] -lmargin2 [expr {$x + 8}]
    }
    $t tag configure row -spacing1 3 -spacing3 3
    $t tag configure arrow -font [list TkDefaultFont [expr {$s - 5}]] -foreground [color dim]
    $t tag configure bullet -foreground [color dim]
    $t tag configure title -font [list TkDefaultFont [expr {$s + 11}] bold] -spacing1 14 -spacing3 10 -lmargin1 12 -lmargin2 12
    $t tag configure header -font [list TkDefaultFont [expr {$s + 1}] bold] -foreground [color header] -spacing1 16 -spacing3 6 -lmargin1 12 -lmargin2 12
    $t tag configure sub -font [list TkDefaultFont $s bold] -foreground [color link] -spacing1 8 -spacing3 2
    $t tag configure crumb -font [list TkDefaultFont [expr {$s - 2}]] -foreground [color dim]
    $t tag configure small -font [list TkDefaultFont [expr {$s - 2}]]
    $t tag configure dim -foreground [color dim]
    $t tag configure link -foreground [color link]
    $t tag configure tag -foreground [color tag]
    $t tag configure bref -foreground [color link] -underline 1
    $t tag configure strike -overstrike 1 -foreground [color done]
    $t tag configure done -foreground [color done]
    $t tag configure mark -background [color markbg]
    $t tag configure under -underline 1
    $t tag configure codebg -background [color codebg]
    $t tag configure quote -foreground [color quote]
    $t tag configure prio -foreground [color prio]
    $t tag configure todo -foreground [color todo]
    $t tag configure key -foreground [color dim]
    $t tag configure embed -background [color embed]
    $t tag configure hr -foreground [color border]
    $t tag configure selrow -background [color selrow]
    $t tag configure hit -background [color markbg]
    $t tag configure act
    foreach {tag spec} [list f_b [list TkDefaultFont $s bold] f_i [list TkDefaultFont $s italic] \
        f_bi [list TkDefaultFont $s bold italic] f_c [list TkFixedFont [expr {$s - 1}]] \
        f_h1 [list TkDefaultFont [expr {$s + 9}] bold] f_h2 [list TkDefaultFont [expr {$s + 6}] bold] \
        f_h3 [list TkDefaultFont [expr {$s + 4}] bold] f_h4 [list TkDefaultFont [expr {$s + 2}] bold] \
        f_h5 [list TkDefaultFont [expr {$s + 1}] bold] f_h6 [list TkDefaultFont $s bold]] {
        $t tag configure $tag -font $spec
    }
    # The continuation margin wins over the first-line margin.
    for {set d 0} {$d < 24} {incr d} {$t tag raise e$d}
    $t tag raise f_c
    $t tag raise selrow
    $t tag raise sel
}
