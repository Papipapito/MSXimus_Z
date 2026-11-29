# run_core1_selftest.tcl - prueba EN LA PLACA del nucleo 1 (MIDI interno) por JTAG, sin PL con MIDI: core1_selftest.elf hace de PL simulado.
# Uso:  xsdb.bat run_core1_selftest.tcl <core1_selftest.elf> <segundos> <directorio con MT32_CONTROL.ROM y MT32_PCM.ROM> [salida.txt]
# Hace SOLO: parar el nucleo 1, escribir en la zona de DDR 0x02000000-0x03FFFFFF (core1, ROM, bloque de comunicacion y el PL simulado en 0x03F20000),
# ejecutarlo y leer. NO programa la FPGA, NO toca QSPI ni SD, NO resetea nada, NO para el nucleo 0 (solo pregunta su estado).
# Se niega a seguir si el controlador de DDR esta en reset (no hay DDR que usar); ps7_init NO esta aqui: si la DDR no esta viva, la prueba espera a que el usuario arranque la placa.
set elf  [lindex $argv 0]
set secs [expr {$argc > 1 ? [lindex $argv 1] : 30}]
set romd [expr {$argc > 2 ? [lindex $argv 2] : "D:/proyectosAI/msx/upstream_midi/rom_mt32/legacy"}]
set outf [expr {$argc > 3 ? [lindex $argv 3] : ""}]
set COM 0x03F00000
set ROMS 0x02D00000
foreach f [list $elf "$romd/MT32_CONTROL.ROM" "$romd/MT32_PCM.ROM"] { if {![file exists $f]} { puts "ERROR: no existe $f"; exit 1 } }
connect -url tcp:127.0.0.1:3121
catch { targets -set -filter {name =~ "ARM*#0"}; puts "nucleo 0: [state]" }
targets -set -filter {name =~ "ARM*#1"}
catch {stop}
puts "nucleo 1: [state]"
set ddrc [mrd -force -value 0xF8006000]
puts [format "DDRC_CTRL = 0x%08X (bit 0 = 1: controlador fuera de reset)" $ddrc]
if {($ddrc & 1) == 0} { puts "ERROR: la DDR no esta inicializada: no se toca nada."; exit 3 }
proc rd {a} { return [mrd -force -value $a] }
# bloque de comunicacion a cero, tabla de ROM y orden CARGAR (midi_if.h)
mwr -force $COM 0 0x100
mwr -force 0x03F00800 0 16
dow -data "$romd/MT32_CONTROL.ROM" $ROMS
dow -data "$romd/MT32_PCM.ROM" 0x02D20000
mwr -force [expr {$COM + 0x48}] 2
mwr -force [expr {$COM + 0x70}] $ROMS;      mwr -force [expr {$COM + 0x74}] [file size "$romd/MT32_CONTROL.ROM"]
mwr -force [expr {$COM + 0x78}] 0x02D20000; mwr -force [expr {$COM + 0x7C}] [file size "$romd/MT32_PCM.ROM"]
mwr -force [expr {$COM + 0x4C}] 0x340                                ;# ctl_hi: tx_en, mm_en, msx_en
mwr -force [expr {$COM + 0x14}] 1                                    ;# cmd = CARGAR
mwr -force [expr {$COM + 0x10}] 1                                    ;# cmd_seq
mwr -force 0x03F00800 $secs
mwr -force 0x03F00804 0x53454C46                                     ;# 'SELF'
dow $elf
puts "cargado: $elf ; $secs s ; lanzando el nucleo 1"
set t0 [clock seconds]
con
set last -1
while 1 {
    after 2000
    set st [rd [expr {$COM + 0x04}]]; set ts [rd 0x03F00808]
    set exc [rd [expr {$COM + 0x50}]]
    if {$st != $last} { puts [format "  t=%ds estado del nucleo 1 = %d, autoprueba = %d" [expr {[clock seconds] - $t0}] $st $ts]; set last $st }
    if {$exc != 0} { puts "EXCEPCION"; break }
    if {$ts == 2 || $st == 5 || $st == 6 || $st == 7} { break }
    if {[clock seconds] - $t0 > $secs + 120} { puts "TIMEOUT"; break }
}
after 500
set names {magic state proto hb cmd_seq cmd arg ack_seq res cpu_hz load_x10 peak_x10 blocks under over midi_bytes parciales vol nroms ctl_hi}
set out ""
for {set i 0} {$i < [llength $names]} {incr i} { append out [format "%-10s %10u  (0x%08X)\n" [lindex $names $i] [rd [expr {$COM + 4*$i}]] [rd [expr {$COM + 4*$i}]]] }
set d ""
for {set i 0} {$i < 12} {incr i} { set w [rd [expr {$COM + 0x130 + 4*$i}]]; for {set k 0} {$k < 4} {incr k} { set c [expr {($w >> (8*$k)) & 255}]; if {$c == 0} { break }; append d [format %c $c] } }
append out "descr      $d\n"
set m ""
for {set i 0} {$i < 4} {incr i} { set w [rd [expr {$COM + 0x160 + 4*$i}]]; for {set k 0} {$k < 4} {incr k} { set c [expr {($w >> (8*$k)) & 255}]; if {$c == 0} { break }; append m [format %c $c] } }
append out "maquina    $m\n"
set tn {segundos magia estado_autoprueba subdesbordes_sim tramas_consumidas bytes_midi_metidos pend_min pend_max ticks_cpu_mod32 cpu_hz}
for {set i 0} {$i < [llength $tn]} {incr i} { append out [format "%-20s %10u\n" [lindex $tn $i] [rd [expr {0x03F00800 + 4*$i}]]] }
append out [format "exc[0..5]   %08X %08X %08X %08X %08X %08X\n" [rd [expr {$COM+0x50}]] [rd [expr {$COM+0x54}]] [rd [expr {$COM+0x58}]] [rd [expr {$COM+0x5C}]] [rd [expr {$COM+0x60}]] [rd [expr {$COM+0x64}]]]
puts $out
if {$outf != ""} { set fh [open $outf w]; puts $fh $out; close $fh }
catch { stop }
catch { puts "nucleo 1: [state]" }
catch { targets -set -filter {name =~ "ARM*#0"}; puts "nucleo 0: [state]" }
exit
