# Outliner: SHA-256 in Tcl, from FIPS 180-4. The activity log of the plugins
# uses it for its hash chain.
# SPDX-License-Identifier: AGPL-3.0-or-later

namespace eval ol::sha256 {
    variable K {
        0x428a2f98 0x71374491 0xb5c0fbcf 0xe9b5dba5 0x3956c25b 0x59f111f1 0x923f82a4 0xab1c5ed5
        0xd807aa98 0x12835b01 0x243185be 0x550c7dc3 0x72be5d74 0x80deb1fe 0x9bdc06a7 0xc19bf174
        0xe49b69c1 0xefbe4786 0x0fc19dc6 0x240ca1cc 0x2de92c6f 0x4a7484aa 0x5cb0a9dc 0x76f988da
        0x983e5152 0xa831c66d 0xb00327c8 0xbf597fc7 0xc6e00bf3 0xd5a79147 0x06ca6351 0x14292967
        0x27b70a85 0x2e1b2138 0x4d2c6dfc 0x53380d13 0x650a7354 0x766a0abb 0x81c2c92e 0x92722c85
        0xa2bfe8a1 0xa81a664b 0xc24b8b70 0xc76c51a3 0xd192e819 0xd6990624 0xf40e3585 0x106aa070
        0x19a4c116 0x1e376c08 0x2748774c 0x34b0bcb5 0x391c0cb3 0x4ed8aa4a 0x5b9cca4f 0x682e6ff3
        0x748f82ee 0x78a5636f 0x84c87814 0x8cc70208 0x90befffa 0xa4506ceb 0xbef9a3f7 0xc67178f2
    }
}

# Gives the SHA-256 of a text (its UTF-8 bytes) as 64 hex digits.
proc ol::sha256::hex {text} {
    variable K
    set data [encoding convertto utf-8 $text]
    set len [string length $data]
    append data \x80
    set pad [expr {(56 - ($len + 1) % 64 + 64) % 64}]
    append data [string repeat \x00 $pad]
    append data [binary format W [expr {$len * 8}]]
    set h0 0x6a09e667; set h1 0xbb67ae85; set h2 0x3c6ef372; set h3 0xa54ff53a
    set h4 0x510e527f; set h5 0x9b05688c; set h6 0x1f83d9ab; set h7 0x5be0cd19
    set n [string length $data]
    for {set off 0} {$off < $n} {incr off 64} {
        binary scan [string range $data $off [expr {$off + 63}]] Iu16 w
        for {set i 16} {$i < 64} {incr i} {
            set x [lindex $w [expr {$i - 15}]]
            set y [lindex $w [expr {$i - 2}]]
            set s0 [expr {(($x >> 7) | ($x << 25)) ^ (($x >> 18) | ($x << 14)) ^ ($x >> 3)}]
            set s1 [expr {(($y >> 17) | ($y << 15)) ^ (($y >> 19) | ($y << 13)) ^ ($y >> 10)}]
            lappend w [expr {([lindex $w [expr {$i - 16}]] + $s0 + [lindex $w [expr {$i - 7}]] + $s1) & 0xffffffff}]
        }
        set a $h0; set b $h1; set c $h2; set d $h3
        set e $h4; set f $h5; set g $h6; set h $h7
        set i 0
        foreach k $K {
            set s1 [expr {((($e >> 6) | ($e << 26)) ^ (($e >> 11) | ($e << 21)) ^ (($e >> 25) | ($e << 7))) & 0xffffffff}]
            set ch [expr {($e & $f) ^ (~$e & $g)}]
            set t1 [expr {($h + $s1 + $ch + $k + [lindex $w $i]) & 0xffffffff}]
            set s0 [expr {((($a >> 2) | ($a << 30)) ^ (($a >> 13) | ($a << 19)) ^ (($a >> 22) | ($a << 10))) & 0xffffffff}]
            set maj [expr {($a & $b) ^ ($a & $c) ^ ($b & $c)}]
            set t2 [expr {($s0 + $maj) & 0xffffffff}]
            set h $g; set g $f; set f $e
            set e [expr {($d + $t1) & 0xffffffff}]
            set d $c; set c $b; set b $a
            set a [expr {($t1 + $t2) & 0xffffffff}]
            incr i
        }
        set h0 [expr {($h0 + $a) & 0xffffffff}]; set h1 [expr {($h1 + $b) & 0xffffffff}]
        set h2 [expr {($h2 + $c) & 0xffffffff}]; set h3 [expr {($h3 + $d) & 0xffffffff}]
        set h4 [expr {($h4 + $e) & 0xffffffff}]; set h5 [expr {($h5 + $f) & 0xffffffff}]
        set h6 [expr {($h6 + $g) & 0xffffffff}]; set h7 [expr {($h7 + $h) & 0xffffffff}]
    }
    return [format %08x%08x%08x%08x%08x%08x%08x%08x $h0 $h1 $h2 $h3 $h4 $h5 $h6 $h7]
}
