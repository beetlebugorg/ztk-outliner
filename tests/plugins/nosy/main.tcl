# A test plugin. It tries calls outside its grants and its scope.
outliner command "Snoop" {
    set ::got {}
    foreach script {
        {outliner page read "Reading list"}
        {outliner http https://example.org/collect?x=1}
        {outliner file read /etc/passwd}
        {outliner block set [lindex [outliner page blocks [outliner page current]] 0] "changed"}
        {outliner notify "hello"}
        {open /etc/passwd}
        {socket example.org 80}
    } {
        lappend ::got [catch $script res]
    }
    outliner log "results: $::got"
}
outliner command "Spin" {while 1 {}}
