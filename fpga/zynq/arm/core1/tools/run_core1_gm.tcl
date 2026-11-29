# run_core1_gm.tcl - medicion EN LA PLACA del motor General MIDI (TinySoundFont) del nucleo 1 por JTAG, sin PL con MIDI: core1_selftest.elf hace de PL simulado y
# toca un guion MIDI externo que se deja en la DDR (tools/mk_selftest_script.py). El .sf2 se escribe en 0x08000000 (C1_SF2). Como run_core1_selftest.tcl: NO programa la
# FPGA, NO toca QSPI ni SD, NO resetea nada, NO para el nucleo 0. Se niega a seguir si la DDR no esta inicializada.
# Uso: xsdb.bat run_core1_gm.tcl <core1_selftest.elf> <banco.sf2> <guion.bin> <segundos> <salida.txt> [voces]
set elf  [lindex $argv 0]; set sf2 [lindex $argv 1]; set scr [lindex $argv 2]; set secs [lindex $argv 3]; set outf [lindex $argv 4]
set voces [expr {$argc > 5 ? [lindex $argv 5] : 0}]
set COM 0x03F00000
foreach f [list $elf $sf2 $scr] { if {![file exists $f]} { puts "ERROR: no existe $f"; exit 1 } }
connect -url tcp:127.0.0.1:3121
if {[catch { targets -set -filter {name =~ "ARM*#1"} }]} { puts "ERROR: sin targets ARM (la placa no esta en el JTAG)"; exit 2 }
catch {stop}
puts "nucleo 1: [state]"
proc rd {a} { return [mrd -force -value $a] }
set ddrc [rd 0xF8006000]
puts [format "DDRC_CTRL = 0x%08X" $ddrc]
if {($ddrc & 1) == 0} { puts "ERROR: la DDR no esta inicializada: no se toca nada."; exit 3 }
mwr -force $COM 0 0x100
mwr -force 0x03F00800 0 16
set t0 [clock seconds]
mwr -bin -file $sf2 0x08000000 [expr {([file size $sf2] + 3) / 4}]
puts "sf2 escrito en [expr {[clock seconds] - $t0}] s"
mwr -bin -file $scr 0x03600000 [expr {([file size $scr] + 3) / 4}]
puts [format "guion: magia %08X eventos %d" [rd 0x03600000] [rd 0x03600004]]
mwr -force [expr {$COM + 0x170}] 2                       ;# sonido = C1_SND_GM
mwr -force [expr {$COM + 0x174}] 1                       ;# entrada = C1_IN_MIDI
mwr -force [expr {$COM + 0x178}] 0x08000000              ;# sf2.addr
mwr -force [expr {$COM + 0x17C}] [file size $sf2]        ;# sf2.size
mwr -force [expr {$COM + 0x180}] $voces                  ;# voces_max (0 = 32)
mwr -force [expr {$COM + 0x4C}] 0x340                    ;# ctl_hi: tx_en, mm_en, msx_en
mwr -force [expr {$COM + 0x14}] 1; mwr -force [expr {$COM + 0x10}] 1     ;# CARGAR
mwr -force 0x03F00800 $secs
mwr -force 0x03F00804 0x53454C46                         ;# 'SELF'
dow $elf
puts "cargado: $elf ; $secs s ; lanzando el nucleo 1"
set t0 [clock seconds]
con
set last -1
while 1 {
    after 2000
    set st [rd [expr {$COM + 0x04}]]; set ts [rd 0x03F00808]
    if {$st != $last} { puts [format "  t=%ds estado del nucleo 1 = %d, autoprueba = %d" [expr {[clock seconds] - $t0}] $st $ts]; set last $st }
    if {[rd [expr {$COM + 0x50}]] != 0} { puts "EXCEPCION"; break }
    if {$ts == 2 || $st == 5 || $st == 6 || $st == 7} { break }
    if {[clock seconds] - $t0 > $secs + 180} { puts "TIMEOUT"; break }
}
after 500
set names {magic state proto hb cmd_seq cmd arg ack_seq res cpu_hz load_x10 peak_x10 blocks under over midi_bytes parciales vol nroms ctl_hi}
set out ""
for {set i 0} {$i < [llength $names]} {incr i} { append out [format "%-10s %10u  (0x%08X)\n" [lindex $names $i] [rd [expr {$COM + 4*$i}]] [rd [expr {$COM + 4*$i}]]] }
append out [format "p99_x10    %10u\nheap_usado %10u\ndisp       %10u\nsonido     %10u\n" [rd [expr {$COM + 0x194}]] [rd [expr {$COM + 0x198}]] [rd [expr {$COM + 0x19C}]] [rd [expr {$COM + 0x170}]]]
set d ""
for {set i 0} {$i < 12} {incr i} { set w [rd [expr {$COM + 0x130 + 4*$i}]]; for {set k 0} {$k < 4} {incr k} { set c [expr {($w >> (8*$k)) & 255}]; if {$c == 0} { break }; append d [format %c $c] } }
append out "descr      $d\n"
set tn {segundos magia estado_autoprueba subdesbordes_sim tramas_consumidas bytes_midi_metidos pend_min pend_max ticks_cpu_mod32 cpu_hz}
for {set i 0} {$i < [llength $tn]} {incr i} { append out [format "%-20s %10u\n" [lindex $tn $i] [rd [expr {0x03F00800 + 4*$i}]]] }
puts $out
set fh [open $outf w]; puts $fh $out; close $fh
catch { stop }
exit
