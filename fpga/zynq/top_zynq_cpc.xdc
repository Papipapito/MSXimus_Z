# top_zynq_cpc.xdc - perfil CPC (build.tcl ... cpc): el top_zynq_cpc.v (Amstrad CPC 6128). Mismos pines y relojes que top_zynq_zx.xdc.
# Solo existen los relojes de ese top (los mismos que el del ZX): MMCM_A 54 (mA_54) y 27 (mA_27), MMCM_C 74,25 (mC_74) y 371,25 (mC_371),
# PLLE2 85,909 (pD_86) y FCLK0 del PS (clk_fpga_0). Sin 108, 135, 37,5 (OPL4), 43 (geo3d) ni 12 MHz (USB):
# nombrar un reloj que no existe haria fallar el set_clock_groups.

# ---- reloj del PL: 50 MHz ----
set_property PACKAGE_PIN K17      [get_ports clk50]
set_property IOSTANDARD  LVCMOS33 [get_ports clk50]
create_clock -period 20.000 -name clk50 [get_ports clk50]

# ---- botones (activos a 0) ----
set_property PACKAGE_PIN M19      [get_ports key_s1_n]
set_property PACKAGE_PIN M20      [get_ports key_s2_n]
set_property IOSTANDARD  LVCMOS33 [get_ports {key_s1_n key_s2_n}]

# ---- reset del PHY Ethernet del PS (RTL8211E U18): G20 -> R73 1k -> PHYRSTB (25/09, Ethernet P0) ----
# Sin este puerto el pin queda con el pull-down de los no usados y el PHY no arranca (o solo a ratos).
set_property PACKAGE_PIN G20      [get_ports phy_ps_rst_n]
set_property IOSTANDARD  LVCMOS33 [get_ports phy_ps_rst_n]

# ---- LEDs del PL (activos a 1) ----
set_property PACKAGE_PIN W13      [get_ports {led_z[0]}]
set_property PACKAGE_PIN V12      [get_ports {led_z[1]}]
set_property PACKAGE_PIN U12      [get_ports {led_z[2]}]
set_property PACKAGE_PIN T12      [get_ports {led_z[3]}]
set_property IOSTANDARD  LVCMOS33 [get_ports {led_z[*]}]

# ---- HDMI (TMDS; el lado N lo coloca Vivado en la pareja del pad) ----
set_property PACKAGE_PIN H16      [get_ports clk_p]
set_property PACKAGE_PIN D19      [get_ports {data_p[0]}]
set_property PACKAGE_PIN C20      [get_ports {data_p[1]}]
set_property PACKAGE_PIN B19      [get_ports {data_p[2]}]
set_property IOSTANDARD  TMDS_33  [get_ports {clk_p clk_n data_p[*] data_n[*]}]
set_property PACKAGE_PIN H18      [get_ports hdmi_out_en]
set_property IOSTANDARD  LVCMOS33 [get_ports hdmi_out_en]

# (microSD del MSXimus: top_zynq_sd.xdc, lo anade build.tcl)

# ---- dominios de reloj asincronos entre si (los cruces van por CDC explicitos) ----
# {pad 50, 54, 27} el nucleo (CPC, buzon, iosys) y los cruces de cpc_video (54 -> 86) por toggle
# . video HDMI {74.25, 371.25} . puente/cpc_video {85.909} . PS {FCLK0 150}
set_clock_groups -asynchronous \
    -group [get_clocks {clk50 mA_54 mA_27}] \
    -group [get_clocks {mC_74 mC_371}] \
    -group [get_clocks {pD_86}] \
    -group [get_clocks {clk_fpga_0}]

set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
