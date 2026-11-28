# The files in memory, as in the web version, and the shims of the web build.
set N \n
set ol::fs::virtual 1
array unset ol::fs::VF
ol::fs::put /graph/pages/A.md "- one \[\[B\]\]${N}- two${N}"
ol::fs::put /graph/journals/2026_11_27.md "- today #a${N}"
ol::fs::put /graph/logseq/config.edn "{:file/name-format :triple-lowbar}"
ol::date::now_set 20261127
check "virtual files" [ol::graph::open /graph ""] 2
ol::graph::scanall
check "virtual pages" [lsort [ol::graph::pages]] {a {nov 27th, 2026}}
check "virtual backlinks" [lindex [lindex [ol::graph::backlinks b] 0] 0] a
set ids [ol::graph::blocks a]
ol::graph::begin
ol::graph::set_content [lindex $ids 1] "changed"
ol::graph::commit
ol::graph::flush
check "virtual save" $ol::fs::VF(/graph/pages/A.md) "- one \[\[B\]\]${N}- changed${N}"
set ol::fs::virtual 0
# The shims, under other names so that the commands of this program stay.
rename ::file ::file_real
rename ::encoding ::encoding_real
source [file_real join $::src lib webshim.tcl]
check "shim join" [file join /graph pages A.md] /graph/pages/A.md
check "shim tail" [file tail /graph/pages/A.md] A.md
check "shim rootname" [file rootname "/graph/pages/My page.v2.md"] "/graph/pages/My page.v2"
check "shim extension" [file extension /graph/pages/A.md] .md
check "shim dirname" [file dirname /graph/pages/A.md] /graph/pages
check "shim split" [file split /graph/pages/A.md] {/ graph pages A.md}
set text "aé中\U0001F600z"
check "shim utf-8 bytes" [encoding convertto utf-8 $text] [encoding_real convertto utf-8 $text]
check "shim utf-8 text" [encoding convertfrom utf-8 [encoding_real convertto utf-8 $text]] $text
rename ::file ""
rename ::encoding ""
rename ::file_real ::file
rename ::encoding_real ::encoding
