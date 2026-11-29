# run_core1_prod.tcl - prueba EN LA PLACA de la imagen de PRODUCCION del nucleo 1 (build/core1.elf, la misma que incrusta el companion) por JTAG, con los anillos
# REALES en MIDI_BASE (0x1FFC0000) y xsdb haciendo de PL: mete bytes MIDI en la FIFO, consume el anillo de PCM a golpes y mira que el nucleo 1 contesta.
# No prueba el arranque por 0xFFFFFFF0 + SEV (el nucleo 1 se carga y se lanza por JTAG). Uso: xsdb.bat run_core1_prod.tcl <core1.elf> <directorio ROM> [salida.txt]
set elf  [lindex $argv 0]
set romd [expr {$argc > 1 ? [lindex $argv 1] : "D:/proyectosAI/msx/upstream_midi/rom_mt32/legacy"}]
set outf [expr {$argc > 2 ? [lindex $argv 2] : ""}]
set COM 0x03F00000
set PL  0x1FFC0000
proc rd {a} { return [mrd -force -value $a] }
connect -url tcp:127.0.0.1:3121
catch { targets -set -filter {name =~ "ARM*#0"}; puts "nucleo 0: [state]" }
targets -set -filter {name =~ "ARM*#1"}
catch {stop}
if {([rd 0xF8006000] & 1) == 0} { puts "ERROR: DDR sin inicializar"; exit 3 }
mwr -force $COM 0 0x100
mwr -force $PL 0 0x10                                           ;# cabeceras y control a cero
mwr -force [expr {$PL + 4}] [expr {(0x4D49 << 16) | (1 << 8)}]   ;# firma 'MI', version 1
dow -data "$romd/MT32_CONTROL.ROM" 0x02D00000
dow -data "$romd/MT32_PCM.ROM" 0x02D20000
mwr -force [expr {$COM + 0x48}] 2
mwr -force [expr {$COM + 0x70}] 0x02D00000; mwr -force [expr {$COM + 0x74}] [file size "$romd/MT32_CONTROL.ROM"]
mwr -force [expr {$COM + 0x78}] 0x02D20000; mwr -force [expr {$COM + 0x7C}] [file size "$romd/MT32_PCM.ROM"]
mwr -force [expr {$COM + 0x4C}] 0x340
mwr -force [expr {$COM + 0x14}] 1
mwr -force [expr {$COM + 0x10}] 1
dow $elf
con
after 3000
set out ""
proc com {n} { global COM; return [rd [expr {$COM + $n}]] }
append out [format "tras 3 s: estado=%d blocks=%d hb=%d ctl_lo=%08X ctl_hi=%08X (esperado: estado 4, 3 bloques = 768 tramas, play, tx|mm|msx|level 8)\n" [com 4] [com 0x30] [com 0xC] [rd [expr {$PL + 0x20}]] [rd [expr {$PL + 0x24}]]]
set hb1 [com 0xC]; after 1000; set hb2 [com 0xC]
append out [format "latido: %d vueltas en 1 s (anillo lleno: el nucleo 1 espera)\n" [expr {$hb2 - $hb1}]]
# tres bytes de nota en la FIFO (entradas con indice y hora, y luego wr en la cabecera 1), como hace el PL
set n 0
foreach b {0x91 0x3C 0x64} {
    mwr -force [expr {$PL + 0x1000 + 8*$n}] [expr {$b | (2 << 8) | ($n << 16)}]
    mwr -force [expr {$PL + 0x1004 + 8*$n}] [expr {$n * 10}]
    incr n
}
mwr -force [expr {$PL + 8}] 3
after 200
append out [format "tras meter 3 bytes: midi_bytes=%d (esperado 3)\n" [com 0x3C]]
# el "PL" consume: pcm_rd = pcm_wr cada ~20 ms durante ~2 s (130 bloques de ventana de medida = 3 por golpe -> ~45 golpes)
for {set i 0} {$i < 60} {incr i} {
    set wr [expr {[rd [expr {$PL + 0x20}]] & 0xFFFF}]
    mwr -force $PL $wr
    after 15
}
append out [format "(la nota va al canal 2 = parte 1 del MT-32)\ntras consumir: blocks=%d parciales=%d load_x10=%d peak_x10=%d over=%d under=%d vol=%d state=%d\n" [com 0x30] [com 0x40] [com 0x28] [com 0x2C] [com 0x38] [com 0x34] [com 0x44] [com 4]]
# volumen y reset por el bloque de comunicacion (como hace midi.c)
mwr -force [expr {$COM + 0x18}] 3; mwr -force [expr {$COM + 0x14}] 3; mwr -force [expr {$COM + 0x10}] 2
after 300
append out [format "volumen 3: ack=%d ctl_hi=%08X vol=%d (esperado ctl_hi 0x343)\n" [com 0x1C] [rd [expr {$PL + 0x24}]] [com 0x44]]
mwr -force [expr {$COM + 0x14}] 2; mwr -force [expr {$COM + 0x10}] 3
after 300
append out [format "reset MIDI: ack=%d midi_bytes=%d (esperado ack 3; los bytes del reset no pasan por la FIFO: sigue 3)\n" [com 0x1C] [com 0x3C]]
mwr -force [expr {$COM + 0x14}] 4; mwr -force [expr {$COM + 0x10}] 4
after 300
append out [format "parar: ack=%d state=%d ctl_lo=%08X (esperado estado 2, play a 0)\n" [com 0x1C] [com 4] [rd [expr {$PL + 0x20}]]]
puts $out
if {$outf != ""} { set fh [open $outf w]; puts $fh $out; close $fh }
catch { stop }
catch { puts "nucleo 1: [state]" }
exit
