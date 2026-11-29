// ======================================================================
//  top_zynq_cpc.v -- TOP del perfil "CPC" (build.tcl ... bit cpc): el PL de la Zynq
//  sin el MSX, con un Amstrad CPC 6128 en su lugar.
//
//  Escrito A MANO (no sale de make_top_zynq.py); es top_zynq_zx.v con el Spectrum cambiado por el CPC. Mismo
//  modulo (top_zynq) y mismos puertos que top_zynq.v: el .xdc de pines y el hook del buzon son los de siempre.
//  Solo lleva la plataforma (relojes, resets, PS7, buzon, OSD del F12, puente HDMI) y el CPC
//  (fpga/cpc/cpc_machine.v + cpc_video.v + el nucleo de Amstrad_MiSTer en fpga/cpc/mister). Nada del MSX.
//
//  Que se conserva del top del MSX (mismos nombres de instancia y de net, para que los nombres de reloj de
//  Vivado coincidan con los del .xdc): pll_main (54 y 27), pll74_video (74,25 y 371,25), pll86_vdp (85,909),
//  u_mbox (dbg_mailbox_axi) en HP2 a clk_54m, u_iosys (el panel F12 del companion), u_msx2hdmi68 + u_comp
//  (modo 0) + fb68_* directo al GP1 a clk_86: exactamente como los perfiles TR sin V9990 y ZX.
//
//  Mando desde el ARM (MBOX+0x2C, mb_vid_ctl): bit 20 = estirar a 16:9 (los bits 16 y 19:17 del ZX no se usan).
//  MBOX+0xCC bit 5 = 1 (dbg_mailbox_axi, PERFIL_CPC): marca "este PL es el perfil CPC".
//  Cinta: la cinta virtual del buzon (anillo MBOX+0xA0000, el .CDT del companion) a la forma de siempre (motor = PPI C4 del CPC), sin el
//  motor automatico ni el turbo del ZX (tape_speed / tape_starve no existen aqui).
//  Disco: el u765 del core (dentro de cpc_machine, WITH_FDC) y cpc_fdd_axi.v, maestro de HP0 a clk_54m que lleva las imagenes .DSK de la DDR (A: 0x1F800000,
//  B: 0x1F900000, 1 MB cada una) al u765; el ARM le habla por un bloque de control en la DDR (0x1FA00000, ver cpc_fdd_axi.v).
// ======================================================================
`define ZYNQ

module top_zynq
#(
    parameter SD_SLOT = 3             // (sin uso aqui: se deja para que el modulo sea el mismo que el del MSX)
)(
    // ---- ZYNQ MINI: pines dedicados ----
    input  wire        clk50,          // K17, 50 MHz
    input  wire        key_s1_n,       // M19 (K2)
    input  wire        key_s2_n,       // M20 (K3)
    output wire        phy_ps_rst_n,   // G20 -> R73 -> PHYRSTB del PHY del PS (fijo a 1: ver top_zynq.v)
    output wire [3:0]  led_z,          // W13 V12 U12 T12 (activos a 1)

    // HDMI
    output wire [2:0]  data_p,
    output wire [2:0]  data_n,
    output wire        clk_p,
    output wire        clk_n,
    output wire        hdmi_out_en,    // H18

    // microSD del header CAM1 (aqui en reposo: el CPC no la usa todavia)
    output wire        sd_sclk,        // N18 (CAM1-34)
    inout  wire        sd_cmd,         // T20 (CAM1-33)
    inout  wire        sd_dat0,        // P20 (CAM1-35)
    output wire        sd_dat1,        // N20 (CAM1-36)
    output wire        sd_dat2,        // U20 (CAM1-31)
    output wire        sd_dat3,        // P18 (CAM1-32)

    // ESP32: UART1 del PS directa a los pines (el WiFi del ARM sigue funcionando)
    input  wire        esp_rx_i,       // W16 (CAM1-26) <- TX del ESP
    output wire        esp_tx_o,       // R18 (CAM1-28) -> RX del ESP
    output wire        esp_turbo_o,    // P19 (CAM1-30) -> GPIO del ESP (aqui siempre 0)

    // OLED 128x64 del conector J4: 4 GPIO EMIO del PS (lo conduce el ARM)
    inout  wire        oled_sclk,      // E18
    inout  wire        oled_sdin,      // E19
    inout  wire        oled_dc,        // F16
    inout  wire        oled_rst_n,     // F17

    // ---- PS7: DDR3 + MIO (pines fijos del PS, sin .xdc) ----
    inout  wire [14:0] DDR_addr,
    inout  wire [2:0]  DDR_ba,
    inout  wire        DDR_cas_n,
    inout  wire        DDR_ck_n,
    inout  wire        DDR_ck_p,
    inout  wire        DDR_cke,
    inout  wire        DDR_cs_n,
    inout  wire [1:0]  DDR_dm,
    inout  wire [15:0] DDR_dq,
    inout  wire [1:0]  DDR_dqs_n,
    inout  wire [1:0]  DDR_dqs_p,
    inout  wire        DDR_odt,
    inout  wire        DDR_ras_n,
    inout  wire        DDR_reset_n,
    inout  wire        DDR_we_n,
    inout  wire        FIXED_IO_ddr_vrn,
    inout  wire        FIXED_IO_ddr_vrp,
    inout  wire [53:0] FIXED_IO_mio,
    inout  wire        FIXED_IO_ps_clk,
    inout  wire        FIXED_IO_ps_porb,
    inout  wire        FIXED_IO_ps_srstb
);
    // ================================================================
    //  Pines en reposo
    // ================================================================
    wire ex_clk_27m = clk50;          // nombre historico (el cristal de 50 MHz)
    assign hdmi_out_en  = 1'b1;
    assign phy_ps_rst_n = 1'b1;       // PHY del PS fuera de reset
    assign esp_turbo_o  = 1'b0;
    // microSD en reposo, como en top_zynq.v sin tarjeta: SCLK y DAT1..3 a 1 (que la tarjeta no entre en modo SPI);
    // CMD y DAT0 no se conducen (los sujeta el PULLUP de top_zynq_sd.xdc)
    assign sd_sclk = 1'b1;
    assign sd_dat1 = 1'b1;
    assign sd_dat2 = 1'b1;
    assign sd_dat3 = 1'b1;

    // ================================================================
    //  Relojes (los mismos MMCM/PLL del top del MSX, con los mismos nombres)
    // ================================================================
    wire clock_locked;
    wire clk_54m, clk_27m;
    // ---- MMCM_A: 50 x 27 = VCO 1350 ----
    wire mA_fb, mA_fb_b, mA_54, mA_27;
    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(20.000), .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(27.000), .CLKFBOUT_PHASE(0.0),
        .CLKOUT1_DIVIDE(25),       .CLKOUT1_DUTY_CYCLE(0.5), .CLKOUT1_PHASE(0.0),   //  54
        .CLKOUT2_DIVIDE(50),       .CLKOUT2_DUTY_CYCLE(0.5), .CLKOUT2_PHASE(0.0),   //  27
        .REF_JITTER1(0.010), .STARTUP_WAIT("FALSE")
    ) pll_main (
        .CLKIN1(ex_clk_27m), .CLKFBIN(mA_fb_b), .CLKFBOUT(mA_fb), .CLKFBOUTB(),
        .CLKOUT0(), .CLKOUT0B(), .CLKOUT1(mA_54), .CLKOUT1B(),
        .CLKOUT2(mA_27),  .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .LOCKED(clock_locked), .PWRDWN(1'b0), .RST(1'b0)
    );
    BUFG bA_fb  (.I(mA_fb),  .O(mA_fb_b));
    BUFG bA_54  (.I(mA_54),  .O(clk_54m));
    BUFG bA_27  (.I(mA_27),  .O(clk_27m));

    // ---- MMCM_C: 27 x 27.5 = VCO 742.5 -> /10 = 74.25 ; /2 = 371.25 ----
    wire clk27_video = clk_27m;
    wire clk_hdmi;                    // 74.25 MHz pixel 720p
    wire clk_hdmi5;                   // 371.25 MHz TMDS x5
    wire mC_fb, mC_fb_b, mC_74, mC_371, mC_lock;
    MMCME2_BASE #(
        .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(37.037), .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT_F(27.500), .CLKFBOUT_PHASE(0.0),
        .CLKOUT0_DIVIDE_F(2.000), .CLKOUT0_DUTY_CYCLE(0.5), .CLKOUT0_PHASE(0.0),   // 371.25
        .CLKOUT1_DIVIDE(10),      .CLKOUT1_DUTY_CYCLE(0.5), .CLKOUT1_PHASE(0.0),   //  74.25
        .REF_JITTER1(0.010), .STARTUP_WAIT("FALSE")
    ) pll74_video (
        .CLKIN1(clk27_video), .CLKFBIN(mC_fb_b), .CLKFBOUT(mC_fb), .CLKFBOUTB(),
        .CLKOUT0(mC_371), .CLKOUT0B(), .CLKOUT1(mC_74), .CLKOUT1B(),
        .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .LOCKED(mC_lock), .PWRDWN(1'b0), .RST(~clock_locked)
    );
    BUFG bC_fb  (.I(mC_fb),  .O(mC_fb_b));
    BUFG bC_74  (.I(mC_74),  .O(clk_hdmi));
    BUFG bC_371 (.I(mC_371), .O(clk_hdmi5));

    // ---- PLLE2: 27 x 35 = VCO 945 -> /11 = 85.909 (reloj del puente HDMI y de cpc_video) ----
    wire clk_86, pll86_lock;
    wire pD_fb, pD_fb_b, pD_86;
    PLLE2_BASE #(
        .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(37.037), .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT(35), .CLKFBOUT_PHASE(0.0),
        .CLKOUT0_DIVIDE(11), .CLKOUT0_DUTY_CYCLE(0.5), .CLKOUT0_PHASE(0.0),
        .REF_JITTER1(0.010), .STARTUP_WAIT("FALSE")
    ) pll86_vdp (
        .CLKIN1(clk27_video), .CLKFBIN(pD_fb_b), .CLKFBOUT(pD_fb),
        .CLKOUT0(pD_86), .CLKOUT1(), .CLKOUT2(), .CLKOUT3(), .CLKOUT4(), .CLKOUT5(),
        .LOCKED(pll86_lock), .PWRDWN(1'b0), .RST(~clock_locked)
    );
    BUFG bD_fb (.I(pD_fb), .O(pD_fb_b));
    BUFG bD_86 (.I(pD_86), .O(clk_86));

    // ce de pixel de cpc_video / msx2hdmi_v9968: toggle libre a clk_86 (1 de cada 2 ciclos)
    reg ce86 = 1'b0;
    always @(posedge clk_86) ce86 <= ~ce86;

    // ================================================================
    //  PS7: relojes/reset y AXI (la instancia, al final)
    // ================================================================
    wire        fclk0;                // 150 MHz: aclk del HP0 (sin uso)
    wire        frst0_n;              // FCLK_RESET0_N (lo suelta ps7_post_config)
    // HP2 = buzon (dbg_mailbox_axi)
    wire [5:0]  hp2_awid;   wire [31:0] hp2_awaddr;  wire [3:0] hp2_awlen;   wire [2:0] hp2_awsize;
    wire [1:0]  hp2_awburst, hp2_awlock; wire [3:0] hp2_awcache; wire [2:0] hp2_awprot; wire [3:0] hp2_awqos;
    wire        hp2_awvalid;  wire hp2_awready;
    wire [5:0]  hp2_wid;    wire [63:0] hp2_wdata;   wire [7:0] hp2_wstrb;  wire hp2_wlast, hp2_wvalid;  wire hp2_wready;
    wire [5:0]  hp2_bid;    wire [1:0]  hp2_bresp;   wire hp2_bvalid;  wire hp2_bready;
    wire [5:0]  hp2_arid;   wire [31:0] hp2_araddr;  wire [3:0] hp2_arlen;   wire [2:0] hp2_arsize;
    wire [1:0]  hp2_arburst, hp2_arlock; wire [3:0] hp2_arcache; wire [2:0] hp2_arprot; wire [3:0] hp2_arqos;
    wire        hp2_arvalid;  wire hp2_arready;
    wire [5:0]  hp2_rid;    wire [63:0] hp2_rdata;   wire [1:0] hp2_rresp;  wire hp2_rlast, hp2_rvalid;  wire hp2_rready;
    // GP1 = frame buffer del puente HDMI (fb68_*), a clk_86
    wire [5:0]  gp1_awid;   wire [31:0] gp1_awaddr;  wire [3:0] gp1_awlen;   wire [2:0] gp1_awsize;
    wire [1:0]  gp1_awburst, gp1_awlock; wire [3:0] gp1_awcache; wire [2:0] gp1_awprot; wire [3:0] gp1_awqos;
    wire        gp1_awvalid;  wire gp1_awready;
    wire [5:0]  gp1_wid;    wire [31:0] gp1_wdata;   wire [3:0] gp1_wstrb;  wire gp1_wlast, gp1_wvalid;  wire gp1_wready;
    wire [5:0]  gp1_bid;    wire [1:0]  gp1_bresp;   wire gp1_bvalid;  wire gp1_bready;
    wire [5:0]  gp1_arid;   wire [31:0] gp1_araddr;  wire [3:0] gp1_arlen;   wire [2:0] gp1_arsize;
    wire [1:0]  gp1_arburst, gp1_arlock; wire [3:0] gp1_arcache; wire [2:0] gp1_arprot; wire [3:0] gp1_arqos;
    wire        gp1_arvalid;  wire gp1_arready;
    wire [5:0]  gp1_rid;    wire [31:0] gp1_rdata;   wire [1:0] gp1_rresp;  wire gp1_rlast, gp1_rvalid;  wire gp1_rready;
    // HP0 = los discos del CPC (cpc_fdd_axi, a clk_54m)
    wire [5:0]  hp0_awid;   wire [31:0] hp0_awaddr;  wire [3:0] hp0_awlen;   wire [2:0] hp0_awsize;
    wire [1:0]  hp0_awburst, hp0_awlock; wire [3:0] hp0_awcache; wire [2:0] hp0_awprot; wire [3:0] hp0_awqos;
    wire        hp0_awvalid;  wire hp0_awready;
    wire [5:0]  hp0_wid;    wire [63:0] hp0_wdata;   wire [7:0] hp0_wstrb;  wire hp0_wlast, hp0_wvalid;  wire hp0_wready;
    wire [5:0]  hp0_bid;    wire [1:0]  hp0_bresp;   wire hp0_bvalid;  wire hp0_bready;
    wire [5:0]  hp0_arid;   wire [31:0] hp0_araddr;  wire [3:0] hp0_arlen;   wire [2:0] hp0_arsize;
    wire [1:0]  hp0_arburst, hp0_arlock; wire [3:0] hp0_arcache; wire [2:0] hp0_arprot; wire [3:0] hp0_arqos;
    wire        hp0_arvalid;  wire hp0_arready;
    wire [5:0]  hp0_rid;    wire [63:0] hp0_rdata;   wire [1:0] hp0_rresp;  wire hp0_rlast, hp0_rvalid;  wire hp0_rready;
    // HP1, HP3 (64 bits) y GP0 (32 bits): sin maestro. valid a 0, bready/rready a 1, el resto a 0
    wire [5:0]  hp1_awid = 6'd0;   wire [31:0] hp1_awaddr = 32'd0;  wire [3:0] hp1_awlen = 4'd0;   wire [2:0] hp1_awsize = 3'd0;
    wire [1:0]  hp1_awburst = 2'd0, hp1_awlock = 2'd0; wire [3:0] hp1_awcache = 4'd0; wire [2:0] hp1_awprot = 3'd0; wire [3:0] hp1_awqos = 4'd0;
    wire        hp1_awvalid = 1'b0;  wire hp1_awready;
    wire [5:0]  hp1_wid = 6'd0;    wire [63:0] hp1_wdata = 64'd0;   wire [7:0] hp1_wstrb = 8'd0;  wire hp1_wlast = 1'b0, hp1_wvalid = 1'b0;  wire hp1_wready;
    wire [5:0]  hp1_bid;    wire [1:0]  hp1_bresp;   wire hp1_bvalid;  wire hp1_bready = 1'b1;
    wire [5:0]  hp1_arid = 6'd0;   wire [31:0] hp1_araddr = 32'd0;  wire [3:0] hp1_arlen = 4'd0;   wire [2:0] hp1_arsize = 3'd0;
    wire [1:0]  hp1_arburst = 2'd0, hp1_arlock = 2'd0; wire [3:0] hp1_arcache = 4'd0; wire [2:0] hp1_arprot = 3'd0; wire [3:0] hp1_arqos = 4'd0;
    wire        hp1_arvalid = 1'b0;  wire hp1_arready;
    wire [5:0]  hp1_rid;    wire [63:0] hp1_rdata;   wire [1:0] hp1_rresp;  wire hp1_rlast, hp1_rvalid;  wire hp1_rready = 1'b1;
    wire [5:0]  hp3_awid = 6'd0;   wire [31:0] hp3_awaddr = 32'd0;  wire [3:0] hp3_awlen = 4'd0;   wire [2:0] hp3_awsize = 3'd0;
    wire [1:0]  hp3_awburst = 2'd0, hp3_awlock = 2'd0; wire [3:0] hp3_awcache = 4'd0; wire [2:0] hp3_awprot = 3'd0; wire [3:0] hp3_awqos = 4'd0;
    wire        hp3_awvalid = 1'b0;  wire hp3_awready;
    wire [5:0]  hp3_wid = 6'd0;    wire [63:0] hp3_wdata = 64'd0;   wire [7:0] hp3_wstrb = 8'd0;  wire hp3_wlast = 1'b0, hp3_wvalid = 1'b0;  wire hp3_wready;
    wire [5:0]  hp3_bid;    wire [1:0]  hp3_bresp;   wire hp3_bvalid;  wire hp3_bready = 1'b1;
    wire [5:0]  hp3_arid = 6'd0;   wire [31:0] hp3_araddr = 32'd0;  wire [3:0] hp3_arlen = 4'd0;   wire [2:0] hp3_arsize = 3'd0;
    wire [1:0]  hp3_arburst = 2'd0, hp3_arlock = 2'd0; wire [3:0] hp3_arcache = 4'd0; wire [2:0] hp3_arprot = 3'd0; wire [3:0] hp3_arqos = 4'd0;
    wire        hp3_arvalid = 1'b0;  wire hp3_arready;
    wire [5:0]  hp3_rid;    wire [63:0] hp3_rdata;   wire [1:0] hp3_rresp;  wire hp3_rlast, hp3_rvalid;  wire hp3_rready = 1'b1;
    wire [5:0]  gp0_awid = 6'd0;   wire [31:0] gp0_awaddr = 32'd0;  wire [3:0] gp0_awlen = 4'd0;   wire [2:0] gp0_awsize = 3'd0;
    wire [1:0]  gp0_awburst = 2'd0, gp0_awlock = 2'd0; wire [3:0] gp0_awcache = 4'd0; wire [2:0] gp0_awprot = 3'd0; wire [3:0] gp0_awqos = 4'd0;
    wire        gp0_awvalid = 1'b0;  wire gp0_awready;
    wire [5:0]  gp0_wid = 6'd0;    wire [31:0] gp0_wdata = 32'd0;   wire [3:0] gp0_wstrb = 4'd0;  wire gp0_wlast = 1'b0, gp0_wvalid = 1'b0;  wire gp0_wready;
    wire [5:0]  gp0_bid;    wire [1:0]  gp0_bresp;   wire gp0_bvalid;  wire gp0_bready = 1'b1;
    wire [5:0]  gp0_arid = 6'd0;   wire [31:0] gp0_araddr = 32'd0;  wire [3:0] gp0_arlen = 4'd0;   wire [2:0] gp0_arsize = 3'd0;
    wire [1:0]  gp0_arburst = 2'd0, gp0_arlock = 2'd0; wire [3:0] gp0_arcache = 4'd0; wire [2:0] gp0_arprot = 3'd0; wire [3:0] gp0_arqos = 4'd0;
    wire        gp0_arvalid = 1'b0;  wire gp0_arready;
    wire [5:0]  gp0_rid;    wire [31:0] gp0_rdata;   wire [1:0] gp0_rresp;  wire gp0_rlast, gp0_rvalid;  wire gp0_rready = 1'b1;
    // ================================================================
    //  Buzon de depuracion / mandos del ARM (HP2, clk_54m)
    // ================================================================
    wire [127:0] kbd_mbox;            // bitmap HID del companion (teclado), dominio clk_54m
    wire [15:0]  joy1_mbox, joy2_mbox;// mandos USB del companion (formato SNES del BL616), clk_54m
    wire         mb_msx_run;          // MBOX+0x1C bit 0: 0 = maquina en reset hasta que el ARM la suelte
    wire [31:0]  mb_vid_ctl;          // MBOX+0x2C: bit 20 = estirar a 16:9
    wire         tape_in, tape_play;  // cinta virtual (anillo MBOX+0xA0000): el .CDT del companion (tape.c)
    wire         tape_mon, tape_nonextor;   // (sin uso en el perfil CPC)
    wire [31:0]  cpc_tel_a, cpc_tel_b;  // telemetria del CPC -> MBOX+0x60 / +0x64
    wire         cpc_freeze;          // maquina congelada (clk_54m): panel F12 abierto
    wire         cpc_osd_frz;         // panel F12 abierto
    wire         cpc_tape_motor;      // motor del casete (PPI C4)

    // reset AXI del PS sincronizado a clk_54m (aresetn del buzon)
    reg  [1:0] rst54_s = 2'b00;
    always @(posedge clk_54m) rst54_s <= {rst54_s[0], frst0_n};
    wire       rst54_n = rst54_s[1];

    dbg_mailbox_axi #(.MBOX(32'h1FF0_0000), .PERIOD(54000)) u_mbox (
        .clk(clk_54m), .aresetn(rst54_n),
        .kbd_mbox(kbd_mbox),
        .joy1(joy1_mbox), .joy2(joy2_mbox),
        .mouse_btn(), .mouse_dx(), .mouse_dy(), .mouse_rep(),
        .msx_run(mb_msx_run),
        .net_ps(), .s3_ps(),
        .cfg_in(), .mix_in(),
        .vid_ctl(mb_vid_ctl),
        .tel_cfg(32'd0), .tel_mix(32'd0), .tel_wifi(32'd0),
        .v9_en(), .v9_ent(), .v9_ent_v(), .v9_pop(1'b0),
        .v9_own(1'b0), .v9_busy(1'b0), .v9_tmo(4'd0),
        .z2a_ring(512'd0), .z2a_wi(8'd0),
        .wg_smp(), .wg_smp_r(),
        .tape_in(tape_in), .tape_play(tape_play), .tape_mon(tape_mon), .tape_nonextor(tape_nonextor),
        .tape_motor(cpc_tape_motor & ~cpc_osd_frz),   // motor del casete del CPC, y nunca con el panel F12 abierto
        .tb_pop(1'b0), .tq_seq(3'd0), .tq_kind(2'd0), .tq_casrd(1'b0), .tq_wait(1'b0),   // cinta rapida del MSX (tape_trap.v): aqui no
        .trace_arm(), .trace_auxonly(), .trace_full(1'b0), .trace_rd_addr(), .trace_rd_data(32'd0),
        .tel_lat(320'd0), .lat_clr(),
        .tel_hits(32'd0), .tel_miss(32'd0), .tel_status(32'd0), .tel_dbg(32'd0), .tel_dbg2(32'd0),
        .tel_dbg3(cpc_tel_b),               // +0x64
        .tel_dbg4(cpc_tel_a),               // +0x60
        .tel_vmiss(32'd0), .tel_vdrops(32'd0),
        .M_AWID(hp2_awid), .M_AWADDR(hp2_awaddr), .M_AWLEN(hp2_awlen), .M_AWSIZE(hp2_awsize),
        .M_AWBURST(hp2_awburst), .M_AWLOCK(hp2_awlock), .M_AWCACHE(hp2_awcache), .M_AWPROT(hp2_awprot),
        .M_AWQOS(hp2_awqos), .M_AWVALID(hp2_awvalid), .M_AWREADY(hp2_awready),
        .M_WID(hp2_wid), .M_WDATA(hp2_wdata), .M_WSTRB(hp2_wstrb), .M_WLAST(hp2_wlast),
        .M_WVALID(hp2_wvalid), .M_WREADY(hp2_wready),
        .M_BID(hp2_bid), .M_BRESP(hp2_bresp), .M_BVALID(hp2_bvalid), .M_BREADY(hp2_bready),
        .M_ARID(hp2_arid), .M_ARADDR(hp2_araddr), .M_ARLEN(hp2_arlen), .M_ARSIZE(hp2_arsize),
        .M_ARBURST(hp2_arburst), .M_ARLOCK(hp2_arlock), .M_ARCACHE(hp2_arcache), .M_ARPROT(hp2_arprot),
        .M_ARQOS(hp2_arqos), .M_ARVALID(hp2_arvalid), .M_ARREADY(hp2_arready),
        .M_RID(hp2_rid), .M_RDATA(hp2_rdata), .M_RRESP(hp2_rresp), .M_RLAST(hp2_rlast),
        .M_RVALID(hp2_rvalid), .M_RREADY(hp2_rready)
    );

    wire        cpc_wide = mb_vid_ctl[20];        // 0 = 4:3, 1 = estirado a 16:9

    // ================================================================
    //  Reset de la maquina: K2 (key_s1_n activo a 0) & relojes enganchados & MSX_RUN del
    //  buzon (el ARM reinicia el CPC bajando y subiendo MSX_RUN), sincronizado a clk_54m
    // ================================================================
    reg  [2:0] cpc_rst_s = 3'b000;
    always @(posedge clk_54m) cpc_rst_s <= {cpc_rst_s[1:0], key_s1_n & clock_locked & pll86_lock & mb_msx_run};
    wire       cpc_reset_n = cpc_rst_s[2];

    // rst86_n: reset del dominio clk_86 (puente HDMI y cpc_video), como en el top del MSX
    (* syn_maxfan = 16 *) reg [3:0] rst86_sync = 4'd0;
    always @(posedge clk_86) rst86_sync <= {rst86_sync[2:0], cpc_reset_n & pll86_lock};
    wire rst86_n = rst86_sync[3];

    // reset AXI del PS sincronizado al dominio clk_86 (frame buffer del puente)
    reg  [1:0] rst86a_s = 2'b00;
    always @(posedge clk_86) rst86a_s <= {rst86a_s[0], frst0_n};
    wire       v68_aresetn = rst86a_s[1];

    // ================================================================
    //  OSD del F12: iosys_bl616 por la UART0 del PS (el ARM hace de BL616) y overlay sobre
    //  la HDMI. Igual que en top_zynq.v, sin lo que es del MSX (estado, config, mandos del BL616).
    // ================================================================
    wire        bl616_jtagsel;        // = RX de la UART del iosys <- UART0_TX del PS (EMIO)
    wire        iosys_uart_tx;        // -> UART0_RX del PS
    wire        iosys_overlay;
    wire [7:0]  iosys_ovl_x, iosys_ovl_y;
    wire [14:0] iosys_ovl_color;

    // ~6 s a 27 MHz con el PLL enganchado: sin MCU el overlay se aparta solo (ver top_zynq.v)
    reg [27:0] iosys_demo_cnt = 28'd0;
    always @(posedge clk_27m) begin
        if (!clock_locked)                 iosys_demo_cnt <= 28'd0;
        else if (iosys_demo_cnt != 28'd162_000_000)
                                           iosys_demo_cnt <= iosys_demo_cnt + 28'd1;
    end
    wire iosys_demo_win = (iosys_demo_cnt != 28'd162_000_000);

    // Ha hablado el MCU? Con 6 ciclos de 27 MHz en bajo (bit de arranque a 2 Mbps) el mando del overlay es suyo
    reg  [1:0] v14_sync = 2'b11;
    reg  [2:0] v14_bajo = 3'd0;
    reg        mcu_visto = 1'b0;
    always @(posedge clk_27m) begin
        v14_sync <= {v14_sync[0], bl616_jtagsel};
        if (v14_sync[1]) v14_bajo <= 3'd0;
        else if (v14_bajo != 3'd6) v14_bajo <= v14_bajo + 3'd1;
        if (v14_bajo == 3'd6) mcu_visto <= 1'b1;
    end
    wire iosys_ovl_on = iosys_overlay & (mcu_visto | iosys_demo_win);

    // Teclado del companion (kbd_mbox, clk_54m) -> joy1 del iosys, que el MCU muestrea cada 20 ms:
    // flechas, Enter, Esc y F12 (0x84 entero: joy_choice compara por igualdad exacta). Indices HID:
    // flechas 79..82, Enter 40, Esc 41, F12 69.
    reg [6:0] kbd_osd_s1 = 7'd0, kbd_osd_s2 = 7'd0;
    always @(posedge clk_27m) begin
        kbd_osd_s1 <= {kbd_mbox[69], kbd_mbox[41], kbd_mbox[40], kbd_mbox[79], kbd_mbox[80], kbd_mbox[81], kbd_mbox[82]};
        kbd_osd_s2 <= kbd_osd_s1;
    end
    wire k_f12 = kbd_osd_s2[6], k_esc = kbd_osd_s2[5], k_ent = kbd_osd_s2[4];
    wire k_rt  = kbd_osd_s2[3], k_lf  = kbd_osd_s2[2], k_dn  = kbd_osd_s2[1], k_up = kbd_osd_s2[0];
    wire [11:0] iosys_joy = (k_ent ? 12'h100 : 12'd0) |   // A     = Enter
                            (k_esc ? 12'h001 : 12'd0) |   // B     = Esc
                            (k_up  ? 12'h010 : 12'd0) |   // arriba
                            (k_dn  ? 12'h020 : 12'd0) |   // abajo
                            (k_lf  ? 12'h040 : 12'd0) |   // pagina anterior
                            (k_rt  ? 12'h080 : 12'd0) |   // pagina siguiente
                            (k_f12 ? 12'h084 : 12'd0);    // OSD (exacto)

    iosys_bl616 #(
        .FREQ      (27_000_000),
        .CORE_ID   (16'd77),          // 'M'
        .COLOR_LOGO(15'b00000_10101_00000)
    ) u_iosys (
        .clk            (clk_27m),
        .hclk           (clk_hdmi),
        .resetn         (clock_locked),

        .overlay        (iosys_overlay),
        .overlay_x      (iosys_ovl_x),
        .overlay_y      (iosys_ovl_y),
        .overlay_color  (iosys_ovl_color),

        .joy1           (iosys_joy),
        .joy2           (12'd0),
        .hid1           (),            // mandos del BL616: no se usan (los mandos van por el buzon)
        .hid2           (),

        .rom_loading    (),
        .rom_do         (),
        .rom_do_valid   (),

        .mgmt_address   (),
        .mgmt_read      (),
        .mgmt_readdata  (16'd0),
        .mgmt_write     (),
        .mgmt_writedata (),
        .fdd_request    (2'd0),

        .kbd_data       (),
        .kbd_data_valid (),
        .core_config    (),
        .status_in      (64'd0),

        .uart_rx        (bl616_jtagsel),
        .uart_tx        (iosys_uart_tx)
    );

    // congelacion de la maquina mientras el panel esta abierto (overlay sincronizado a clk_54m)
    reg iosys_frz_0 = 1'b0;
    reg iosys_frz   = 1'b0;
    always @(posedge clk_54m) begin
        iosys_frz_0 <= iosys_ovl_on;
        iosys_frz   <= iosys_frz_0;
    end
    assign cpc_osd_frz = iosys_frz;
    assign cpc_freeze  = iosys_frz;

    // ================================================================
    //  El CPC (fpga/cpc/cpc_machine.v + cpc_video.v)
    // ================================================================
    wire        cpc_ce16, cpc_hs_ga, cpc_vs_ga;
    wire [1:0]  cpc_ga_r, cpc_ga_g, cpc_ga_b;
    wire [15:0] cpc_audio_l, cpc_audio_r;

    // ---- discos: el u765 del core (dentro de cpc_machine) y sus imagenes en la DDR (cpc_fdd_axi, HP0)
    wire [31:0] fd_lba;  wire [1:0] fd_rd, fd_wr;  wire fd_ack;  wire [8:0] fd_baddr;  wire [7:0] fd_bdout, fd_bdin;  wire fd_bwr;
    wire [1:0]  fd_mnt, fd_ready;  wire [31:0] fd_size;  wire fd_wp;  wire fd_motor;  wire [31:0] fd_dbg;

    cpc_machine #(.WITH_AMSDOS(1), .WITH_FDC(1)) u_cpc (
        .clk       (clk_54m),
        .reset_n   (cpc_reset_n),
        .freeze    (cpc_freeze),
        .kbd       (kbd_mbox),
        .joy1      (joy1_mbox),
        .joy2      (joy2_mbox),
        .tape_in   (tape_in),
        .tape_play (tape_play),
        .tape_motor(cpc_tape_motor),
        .ce16      (cpc_ce16),
        .hsync     (cpc_hs_ga),
        .vsync     (cpc_vs_ga),
        .ga_r      (cpc_ga_r),
        .ga_g      (cpc_ga_g),
        .ga_b      (cpc_ga_b),
        .audio_l   (cpc_audio_l),
        .audio_r   (cpc_audio_r),
        .tel_a     (cpc_tel_a),
        .tel_b     (cpc_tel_b),
        .sd_lba(fd_lba), .sd_rd(fd_rd), .sd_wr(fd_wr), .sd_ack(fd_ack), .sd_buff_addr(fd_baddr), .sd_buff_dout(fd_bdout), .sd_buff_din(fd_bdin),
        .sd_buff_wr(fd_bwr), .img_mounted(fd_mnt), .img_size(fd_size), .img_wp(fd_wp), .fdd_ready(fd_ready), .fdd_motor(fd_motor)
    );

    cpc_fdd_axi #(.CB(32'h1FA0_0000), .PERIOD(54000)) u_fdd (
        .clk(clk_54m), .rst_n(rst54_n),
        .sd_lba(fd_lba), .sd_rd(fd_rd), .sd_wr(fd_wr), .sd_ack(fd_ack), .sd_buff_addr(fd_baddr), .sd_buff_dout(fd_bdout), .sd_buff_din(fd_bdin),
        .sd_buff_wr(fd_bwr), .img_mounted(fd_mnt), .img_size(fd_size), .img_wp(fd_wp), .ready(fd_ready), .dbg(fd_dbg),
        .M_AWID(hp0_awid), .M_AWADDR(hp0_awaddr), .M_AWLEN(hp0_awlen), .M_AWSIZE(hp0_awsize),
        .M_AWBURST(hp0_awburst), .M_AWLOCK(hp0_awlock), .M_AWCACHE(hp0_awcache), .M_AWPROT(hp0_awprot),
        .M_AWQOS(hp0_awqos), .M_AWVALID(hp0_awvalid), .M_AWREADY(hp0_awready),
        .M_WID(hp0_wid), .M_WDATA(hp0_wdata), .M_WSTRB(hp0_wstrb), .M_WLAST(hp0_wlast),
        .M_WVALID(hp0_wvalid), .M_WREADY(hp0_wready),
        .M_BID(hp0_bid), .M_BRESP(hp0_bresp), .M_BVALID(hp0_bvalid), .M_BREADY(hp0_bready),
        .M_ARID(hp0_arid), .M_ARADDR(hp0_araddr), .M_ARLEN(hp0_arlen), .M_ARSIZE(hp0_arsize),
        .M_ARBURST(hp0_arburst), .M_ARLOCK(hp0_arlock), .M_ARCACHE(hp0_arcache), .M_ARPROT(hp0_arprot),
        .M_ARQOS(hp0_arqos), .M_ARVALID(hp0_arvalid), .M_ARREADY(hp0_arready),
        .M_RID(hp0_rid), .M_RDATA(hp0_rdata), .M_RRESP(hp0_rresp), .M_RLAST(hp0_rlast),
        .M_RVALID(hp0_rvalid), .M_RREADY(hp0_rready)
    );

    wire [5:0] cpc_r, cpc_g, cpc_b;
    wire       cpc_hs, cpc_vs, cpc_blank;
    wire [9:0] cpc_lines;
    wire [15:0] cpc_cols;
    cpc_video u_cpcvid (
        .clk_w    (clk_54m),
        .ce16     (cpc_ce16),
        .hs_in    (cpc_hs_ga),
        .vs_in    (cpc_vs_ga),
        .r_in     (cpc_ga_r),
        .g_in     (cpc_ga_g),
        .b_in     (cpc_ga_b),
        .clk_r    (clk_86),
        .resetn_r (rst86_n),
        .ce       (ce86),
        .r        (cpc_r),
        .g        (cpc_g),
        .b        (cpc_b),
        .hs       (cpc_hs),
        .vs       (cpc_vs),
        .blank    (cpc_blank),
        .lines_o  (cpc_lines),
        .cols_o   (cpc_cols)
    );

    // ================================================================
    //  Puente HDMI + compositor en modo 0, como el perfil TR sin V9990 (fb68_* directo al GP1 a clk_86)
    // ================================================================
    wire [10:0] hd_cx;
    wire [9:0]  hd_cy;
    wire [23:0] c_rgb68, c_rgb;
    wire        c_win_en;
    wire [1:0]  c_win_scl;
    wire signed [11:0] c_win_x0;
    wire signed [10:0] c_win_y0;
    wire [9:0]  c_win_sx0;
    wire [7:0]  c_win_sy0;
    wire [1:0]  comp_mode_active;     // modo del compositor que sale ahora (clk_pixel): siempre 0
    // AXI del frame buffer (fb68_*) -> GP1
    wire [5:0]  fb68_awid, fb68_wid, fb68_bid, fb68_arid, fb68_rid;
    wire [31:0] fb68_awaddr, fb68_wdata, fb68_araddr, fb68_rdata;
    wire [3:0]  fb68_awlen, fb68_wstrb, fb68_awcache, fb68_awqos, fb68_arlen, fb68_arcache, fb68_arqos;
    wire [2:0]  fb68_awsize, fb68_awprot, fb68_arsize, fb68_arprot;
    wire [1:0]  fb68_awburst, fb68_awlock, fb68_bresp, fb68_arburst, fb68_arlock, fb68_rresp;
    wire        fb68_awvalid, fb68_awready, fb68_wlast, fb68_wvalid, fb68_wready, fb68_bvalid, fb68_bready;
    wire        fb68_arvalid, fb68_arready, fb68_rlast, fb68_rvalid, fb68_rready;

    // 4:3 a 960x720 (fs43 + hires512 = sin Scale3x), o estirado a 16:9 (cpc_wide)
    msx2hdmi_v9968 #(.EXT_COMPOSE(1), .WINDOW(1), .FB_BASE(32'h0F80_0000)) u_msx2hdmi68 (
        .cx_out       (hd_cx),
        .cy_out       (hd_cy),
        .rgb_pre      (c_rgb68),
        .rgb_ext      (c_rgb),
        .aresetn      (v68_aresetn),
        .win_en       (c_win_en), .free_run (comp_mode_active == 2'd1), .win_x0 (c_win_x0), .win_y0 (c_win_y0), .win_scl (c_win_scl),
        .win_sx0      (c_win_sx0), .win_sy0 (c_win_sy0),
        .fs43         (~cpc_wide), .hires512 (1'b1),
        .dbg_win_underrun (), .dbg_win_valid (),
        .M_AWID(fb68_awid), .M_AWADDR(fb68_awaddr), .M_AWLEN(fb68_awlen), .M_AWSIZE(fb68_awsize),
        .M_AWBURST(fb68_awburst), .M_AWLOCK(fb68_awlock), .M_AWCACHE(fb68_awcache), .M_AWPROT(fb68_awprot),
        .M_AWQOS(fb68_awqos), .M_AWVALID(fb68_awvalid), .M_AWREADY(fb68_awready),
        .M_WID(fb68_wid), .M_WDATA(fb68_wdata), .M_WSTRB(fb68_wstrb), .M_WLAST(fb68_wlast),
        .M_WVALID(fb68_wvalid), .M_WREADY(fb68_wready),
        .M_BID(fb68_bid), .M_BRESP(fb68_bresp), .M_BVALID(fb68_bvalid), .M_BREADY(fb68_bready),
        .M_ARID(fb68_arid), .M_ARADDR(fb68_araddr), .M_ARLEN(fb68_arlen), .M_ARSIZE(fb68_arsize),
        .M_ARBURST(fb68_arburst), .M_ARLOCK(fb68_arlock), .M_ARCACHE(fb68_arcache), .M_ARPROT(fb68_arprot),
        .M_ARQOS(fb68_arqos), .M_ARVALID(fb68_arvalid), .M_ARREADY(fb68_arready),
        .M_RID(fb68_rid), .M_RDATA(fb68_rdata), .M_RRESP(fb68_rresp), .M_RLAST(fb68_rlast),
        .M_RVALID(fb68_rvalid), .M_RREADY(fb68_rready),
        .clk          (clk_86),
        .resetn       (rst86_n),
        .ce           (ce86),
        .r            (cpc_r),
        .g            (cpc_g),
        .b            (cpc_b),
        .hs_n         (cpc_hs),           // ACTIVO ALTO (convencion V9968)
        .vs_n         (cpc_vs),
        .blank        (cpc_blank),
        .pal_mode     (1'b0),
        .aspect_wide  (1'b0),
        .scanlines    (1'b0),
        .audio_l      (cpc_audio_l),      // el puente cruza de dominio, como con el audio del MSX
        .audio_r      (cpc_audio_r),
        .dbg_amp      (),
        .clk_pixel    (clk_hdmi),
        .clk_5x_pixel (clk_hdmi5),
        .tmds_clk_n   (clk_n),
        .tmds_clk_p   (clk_p),
        .tmds_d_n     (data_n),
        .tmds_d_p     (data_p),
        .dbg_vs_tick  (),
        .dbg_wr_act   (),
        .dbg_nonblack (),
        .dbg_lock_tgl (),
        .dbg_hdmi_rst (),
        .dbg_rd_act   (),
        .dbg_apkt     (),
        .dbg_defer    (),
        .dbg_tear     (),
        .ovl_x        (iosys_ovl_x),
        .ovl_y        (iosys_ovl_y),
        .ovl_color    (iosys_ovl_color),
        .ovl_on       (iosys_ovl_on),
        .tmds_out     (),
        .vblank       ()
    );

    // compositor en el modo 0 (pantalla completa) con un V9990 de mentira: siempre transparente y fuera de imagen
    v9991_compose u_comp (
        .clk_pixel(clk_hdmi), .cx(hd_cx), .cy(hd_cy),
        .rgb68(c_rgb68), .rgb99(24'd0), .ys99(1'b1), .in99(1'b0),
        .mode(2'd0), .winreg(64'd0), .reso99(3'd0), .il99(1'b0),
        .rgb(c_rgb), .mode_active(comp_mode_active), .desk_free(),
        .win_en(c_win_en), .win_x0(c_win_x0), .win_y0(c_win_y0), .win_scl(c_win_scl),
        .win_sx0(c_win_sx0), .win_sy0(c_win_sy0),
        .clk_m(clk_54m), .m_rep(1'b0), .m_dx(8'sd0), .m_dy(8'sd0), .m_btn(1'b0), .tod(39'd0)
    );

    // el unico maestro del GP1 es el frame buffer del puente (modo 0, ventana de pantalla completa): sin arbitros
    assign gp1_awid = fb68_awid;  assign gp1_awaddr = fb68_awaddr;  assign gp1_awlen = fb68_awlen;  assign gp1_awsize = fb68_awsize;
    assign gp1_awburst = fb68_awburst;  assign gp1_awlock = fb68_awlock;  assign gp1_awcache = fb68_awcache;  assign gp1_awprot = fb68_awprot;
    assign gp1_awqos = fb68_awqos;  assign gp1_awvalid = fb68_awvalid;  assign fb68_awready = gp1_awready;
    assign gp1_wid = fb68_wid;  assign gp1_wdata = fb68_wdata;  assign gp1_wstrb = fb68_wstrb;  assign gp1_wlast = fb68_wlast;
    assign gp1_wvalid = fb68_wvalid;  assign fb68_wready = gp1_wready;
    assign fb68_bid = gp1_bid;  assign fb68_bresp = gp1_bresp;  assign fb68_bvalid = gp1_bvalid;  assign gp1_bready = fb68_bready;
    assign gp1_arid = fb68_arid;  assign gp1_araddr = fb68_araddr;  assign gp1_arlen = fb68_arlen;  assign gp1_arsize = fb68_arsize;
    assign gp1_arburst = fb68_arburst;  assign gp1_arlock = fb68_arlock;  assign gp1_arcache = fb68_arcache;  assign gp1_arprot = fb68_arprot;
    assign gp1_arqos = fb68_arqos;  assign gp1_arvalid = fb68_arvalid;  assign fb68_arready = gp1_arready;
    assign fb68_rid = gp1_rid;  assign fb68_rdata = gp1_rdata;  assign fb68_rresp = gp1_rresp;  assign fb68_rlast = gp1_rlast;
    assign fb68_rvalid = gp1_rvalid;  assign gp1_rready = fb68_rready;

    // ================================================================
    //  LEDs: [0] cinta puesta, [1] nivel de la cinta, [2] motor del casete, [3] latido de 1 Hz
    // ================================================================
    reg [23:0] hb_cnt = 24'd0;
    reg        hb_led = 1'b0;
    always @(posedge clk_27m) begin
        if (hb_cnt == 24'd13_499_999) begin hb_cnt <= 24'd0; hb_led <= ~hb_led; end
        else                          hb_cnt <= hb_cnt + 24'd1;
    end
    assign led_z = {hb_led, cpc_tape_motor, tape_in, tape_play};

    // ================================================================
    //  PS7 (DDR3 + MIO + FCLK0 + HP0..HP3 + GP0/GP1). Block design: zynq/bd_ps7.tcl
    //  HP2 = buzon (u_mbox) a clk_54m; GP1 = frame buffer del puente a clk_86;
    //  HP0 = discos (u_fdd, a clk_54m); HP1, HP3 y GP0 sin maestro (ACLK validos, valid a 0).
    //  UART0 <-> iosys_bl616 (OSD); UART1 <-> pines del ESP (el WiFi del ARM); IRQ_F2P a 0
    // ================================================================
    ps7_bd_wrapper ps7 (
        .DDR_addr(DDR_addr), .DDR_ba(DDR_ba), .DDR_cas_n(DDR_cas_n), .DDR_ck_n(DDR_ck_n),
        .DDR_ck_p(DDR_ck_p), .DDR_cke(DDR_cke), .DDR_cs_n(DDR_cs_n), .DDR_dm(DDR_dm),
        .DDR_dq(DDR_dq), .DDR_dqs_n(DDR_dqs_n), .DDR_dqs_p(DDR_dqs_p), .DDR_odt(DDR_odt),
        .DDR_ras_n(DDR_ras_n), .DDR_reset_n(DDR_reset_n), .DDR_we_n(DDR_we_n),
        .FIXED_IO_ddr_vrn(FIXED_IO_ddr_vrn), .FIXED_IO_ddr_vrp(FIXED_IO_ddr_vrp),
        .FIXED_IO_mio(FIXED_IO_mio), .FIXED_IO_ps_clk(FIXED_IO_ps_clk),
        .FIXED_IO_ps_porb(FIXED_IO_ps_porb), .FIXED_IO_ps_srstb(FIXED_IO_ps_srstb),
        .FCLK_CLK0(fclk0), .FCLK_RESET0_N(frst0_n), .IRQ_F2P(1'b0),
        .UART0_TX(bl616_jtagsel), .UART0_RX(iosys_uart_tx),     // el ARM habla con iosys_bl616 (OSD)
        .UART1_TX(esp_tx_o), .UART1_RX(esp_rx_i), .UART1_CTSN(1'b0), .UART1_RTSN(),   // el ARM habla con el ESP32 del CAM1
        .HP0_ACLK(clk_54m), .HP1_ACLK(clk_54m), .HP2_ACLK(clk_54m), .HP3_ACLK(clk_27m),
        .GP0_ACLK(clk_54m), .GP1_ACLK(clk_86),
        .S_AXI_HP0_awid(hp0_awid), .S_AXI_HP0_awaddr(hp0_awaddr), .S_AXI_HP0_awlen(hp0_awlen),
        .S_AXI_HP0_awsize(hp0_awsize), .S_AXI_HP0_awburst(hp0_awburst), .S_AXI_HP0_awlock(hp0_awlock),
        .S_AXI_HP0_awcache(hp0_awcache), .S_AXI_HP0_awprot(hp0_awprot), .S_AXI_HP0_awqos(hp0_awqos),
        .S_AXI_HP0_awvalid(hp0_awvalid), .S_AXI_HP0_awready(hp0_awready),
        .S_AXI_HP0_wid(hp0_wid), .S_AXI_HP0_wdata(hp0_wdata), .S_AXI_HP0_wstrb(hp0_wstrb),
        .S_AXI_HP0_wlast(hp0_wlast), .S_AXI_HP0_wvalid(hp0_wvalid), .S_AXI_HP0_wready(hp0_wready),
        .S_AXI_HP0_bid(hp0_bid), .S_AXI_HP0_bresp(hp0_bresp), .S_AXI_HP0_bvalid(hp0_bvalid), .S_AXI_HP0_bready(hp0_bready),
        .S_AXI_HP0_arid(hp0_arid), .S_AXI_HP0_araddr(hp0_araddr), .S_AXI_HP0_arlen(hp0_arlen),
        .S_AXI_HP0_arsize(hp0_arsize), .S_AXI_HP0_arburst(hp0_arburst), .S_AXI_HP0_arlock(hp0_arlock),
        .S_AXI_HP0_arcache(hp0_arcache), .S_AXI_HP0_arprot(hp0_arprot), .S_AXI_HP0_arqos(hp0_arqos),
        .S_AXI_HP0_arvalid(hp0_arvalid), .S_AXI_HP0_arready(hp0_arready),
        .S_AXI_HP0_rid(hp0_rid), .S_AXI_HP0_rdata(hp0_rdata), .S_AXI_HP0_rresp(hp0_rresp),
        .S_AXI_HP0_rlast(hp0_rlast), .S_AXI_HP0_rvalid(hp0_rvalid), .S_AXI_HP0_rready(hp0_rready),
        .S_AXI_HP1_awid(hp1_awid), .S_AXI_HP1_awaddr(hp1_awaddr), .S_AXI_HP1_awlen(hp1_awlen),
        .S_AXI_HP1_awsize(hp1_awsize), .S_AXI_HP1_awburst(hp1_awburst), .S_AXI_HP1_awlock(hp1_awlock),
        .S_AXI_HP1_awcache(hp1_awcache), .S_AXI_HP1_awprot(hp1_awprot), .S_AXI_HP1_awqos(hp1_awqos),
        .S_AXI_HP1_awvalid(hp1_awvalid), .S_AXI_HP1_awready(hp1_awready),
        .S_AXI_HP1_wid(hp1_wid), .S_AXI_HP1_wdata(hp1_wdata), .S_AXI_HP1_wstrb(hp1_wstrb),
        .S_AXI_HP1_wlast(hp1_wlast), .S_AXI_HP1_wvalid(hp1_wvalid), .S_AXI_HP1_wready(hp1_wready),
        .S_AXI_HP1_bid(hp1_bid), .S_AXI_HP1_bresp(hp1_bresp), .S_AXI_HP1_bvalid(hp1_bvalid), .S_AXI_HP1_bready(hp1_bready),
        .S_AXI_HP1_arid(hp1_arid), .S_AXI_HP1_araddr(hp1_araddr), .S_AXI_HP1_arlen(hp1_arlen),
        .S_AXI_HP1_arsize(hp1_arsize), .S_AXI_HP1_arburst(hp1_arburst), .S_AXI_HP1_arlock(hp1_arlock),
        .S_AXI_HP1_arcache(hp1_arcache), .S_AXI_HP1_arprot(hp1_arprot), .S_AXI_HP1_arqos(hp1_arqos),
        .S_AXI_HP1_arvalid(hp1_arvalid), .S_AXI_HP1_arready(hp1_arready),
        .S_AXI_HP1_rid(hp1_rid), .S_AXI_HP1_rdata(hp1_rdata), .S_AXI_HP1_rresp(hp1_rresp),
        .S_AXI_HP1_rlast(hp1_rlast), .S_AXI_HP1_rvalid(hp1_rvalid), .S_AXI_HP1_rready(hp1_rready),
        .S_AXI_HP2_awid(hp2_awid), .S_AXI_HP2_awaddr(hp2_awaddr), .S_AXI_HP2_awlen(hp2_awlen),
        .S_AXI_HP2_awsize(hp2_awsize), .S_AXI_HP2_awburst(hp2_awburst), .S_AXI_HP2_awlock(hp2_awlock),
        .S_AXI_HP2_awcache(hp2_awcache), .S_AXI_HP2_awprot(hp2_awprot), .S_AXI_HP2_awqos(hp2_awqos),
        .S_AXI_HP2_awvalid(hp2_awvalid), .S_AXI_HP2_awready(hp2_awready),
        .S_AXI_HP2_wid(hp2_wid), .S_AXI_HP2_wdata(hp2_wdata), .S_AXI_HP2_wstrb(hp2_wstrb),
        .S_AXI_HP2_wlast(hp2_wlast), .S_AXI_HP2_wvalid(hp2_wvalid), .S_AXI_HP2_wready(hp2_wready),
        .S_AXI_HP2_bid(hp2_bid), .S_AXI_HP2_bresp(hp2_bresp), .S_AXI_HP2_bvalid(hp2_bvalid), .S_AXI_HP2_bready(hp2_bready),
        .S_AXI_HP2_arid(hp2_arid), .S_AXI_HP2_araddr(hp2_araddr), .S_AXI_HP2_arlen(hp2_arlen),
        .S_AXI_HP2_arsize(hp2_arsize), .S_AXI_HP2_arburst(hp2_arburst), .S_AXI_HP2_arlock(hp2_arlock),
        .S_AXI_HP2_arcache(hp2_arcache), .S_AXI_HP2_arprot(hp2_arprot), .S_AXI_HP2_arqos(hp2_arqos),
        .S_AXI_HP2_arvalid(hp2_arvalid), .S_AXI_HP2_arready(hp2_arready),
        .S_AXI_HP2_rid(hp2_rid), .S_AXI_HP2_rdata(hp2_rdata), .S_AXI_HP2_rresp(hp2_rresp),
        .S_AXI_HP2_rlast(hp2_rlast), .S_AXI_HP2_rvalid(hp2_rvalid), .S_AXI_HP2_rready(hp2_rready),
        .S_AXI_HP3_awid(hp3_awid), .S_AXI_HP3_awaddr(hp3_awaddr), .S_AXI_HP3_awlen(hp3_awlen),
        .S_AXI_HP3_awsize(hp3_awsize), .S_AXI_HP3_awburst(hp3_awburst), .S_AXI_HP3_awlock(hp3_awlock),
        .S_AXI_HP3_awcache(hp3_awcache), .S_AXI_HP3_awprot(hp3_awprot), .S_AXI_HP3_awqos(hp3_awqos),
        .S_AXI_HP3_awvalid(hp3_awvalid), .S_AXI_HP3_awready(hp3_awready),
        .S_AXI_HP3_wid(hp3_wid), .S_AXI_HP3_wdata(hp3_wdata), .S_AXI_HP3_wstrb(hp3_wstrb),
        .S_AXI_HP3_wlast(hp3_wlast), .S_AXI_HP3_wvalid(hp3_wvalid), .S_AXI_HP3_wready(hp3_wready),
        .S_AXI_HP3_bid(hp3_bid), .S_AXI_HP3_bresp(hp3_bresp), .S_AXI_HP3_bvalid(hp3_bvalid), .S_AXI_HP3_bready(hp3_bready),
        .S_AXI_HP3_arid(hp3_arid), .S_AXI_HP3_araddr(hp3_araddr), .S_AXI_HP3_arlen(hp3_arlen),
        .S_AXI_HP3_arsize(hp3_arsize), .S_AXI_HP3_arburst(hp3_arburst), .S_AXI_HP3_arlock(hp3_arlock),
        .S_AXI_HP3_arcache(hp3_arcache), .S_AXI_HP3_arprot(hp3_arprot), .S_AXI_HP3_arqos(hp3_arqos),
        .S_AXI_HP3_arvalid(hp3_arvalid), .S_AXI_HP3_arready(hp3_arready),
        .S_AXI_HP3_rid(hp3_rid), .S_AXI_HP3_rdata(hp3_rdata), .S_AXI_HP3_rresp(hp3_rresp),
        .S_AXI_HP3_rlast(hp3_rlast), .S_AXI_HP3_rvalid(hp3_rvalid), .S_AXI_HP3_rready(hp3_rready),
        .S_AXI_GP0_awid(gp0_awid), .S_AXI_GP0_awaddr(gp0_awaddr), .S_AXI_GP0_awlen(gp0_awlen),
        .S_AXI_GP0_awsize(gp0_awsize), .S_AXI_GP0_awburst(gp0_awburst), .S_AXI_GP0_awlock(gp0_awlock),
        .S_AXI_GP0_awcache(gp0_awcache), .S_AXI_GP0_awprot(gp0_awprot), .S_AXI_GP0_awqos(gp0_awqos),
        .S_AXI_GP0_awvalid(gp0_awvalid), .S_AXI_GP0_awready(gp0_awready),
        .S_AXI_GP0_wid(gp0_wid), .S_AXI_GP0_wdata(gp0_wdata), .S_AXI_GP0_wstrb(gp0_wstrb),
        .S_AXI_GP0_wlast(gp0_wlast), .S_AXI_GP0_wvalid(gp0_wvalid), .S_AXI_GP0_wready(gp0_wready),
        .S_AXI_GP0_bid(gp0_bid), .S_AXI_GP0_bresp(gp0_bresp), .S_AXI_GP0_bvalid(gp0_bvalid), .S_AXI_GP0_bready(gp0_bready),
        .S_AXI_GP0_arid(gp0_arid), .S_AXI_GP0_araddr(gp0_araddr), .S_AXI_GP0_arlen(gp0_arlen),
        .S_AXI_GP0_arsize(gp0_arsize), .S_AXI_GP0_arburst(gp0_arburst), .S_AXI_GP0_arlock(gp0_arlock),
        .S_AXI_GP0_arcache(gp0_arcache), .S_AXI_GP0_arprot(gp0_arprot), .S_AXI_GP0_arqos(gp0_arqos),
        .S_AXI_GP0_arvalid(gp0_arvalid), .S_AXI_GP0_arready(gp0_arready),
        .S_AXI_GP0_rid(gp0_rid), .S_AXI_GP0_rdata(gp0_rdata), .S_AXI_GP0_rresp(gp0_rresp),
        .S_AXI_GP0_rlast(gp0_rlast), .S_AXI_GP0_rvalid(gp0_rvalid), .S_AXI_GP0_rready(gp0_rready),
        .S_AXI_GP1_awid(gp1_awid), .S_AXI_GP1_awaddr(gp1_awaddr), .S_AXI_GP1_awlen(gp1_awlen),
        .S_AXI_GP1_awsize(gp1_awsize), .S_AXI_GP1_awburst(gp1_awburst), .S_AXI_GP1_awlock(gp1_awlock),
        .S_AXI_GP1_awcache(gp1_awcache), .S_AXI_GP1_awprot(gp1_awprot), .S_AXI_GP1_awqos(gp1_awqos),
        .S_AXI_GP1_awvalid(gp1_awvalid), .S_AXI_GP1_awready(gp1_awready),
        .S_AXI_GP1_wid(gp1_wid), .S_AXI_GP1_wdata(gp1_wdata), .S_AXI_GP1_wstrb(gp1_wstrb),
        .S_AXI_GP1_wlast(gp1_wlast), .S_AXI_GP1_wvalid(gp1_wvalid), .S_AXI_GP1_wready(gp1_wready),
        .S_AXI_GP1_bid(gp1_bid), .S_AXI_GP1_bresp(gp1_bresp), .S_AXI_GP1_bvalid(gp1_bvalid), .S_AXI_GP1_bready(gp1_bready),
        .S_AXI_GP1_arid(gp1_arid), .S_AXI_GP1_araddr(gp1_araddr), .S_AXI_GP1_arlen(gp1_arlen),
        .S_AXI_GP1_arsize(gp1_arsize), .S_AXI_GP1_arburst(gp1_arburst), .S_AXI_GP1_arlock(gp1_arlock),
        .S_AXI_GP1_arcache(gp1_arcache), .S_AXI_GP1_arprot(gp1_arprot), .S_AXI_GP1_arqos(gp1_arqos),
        .S_AXI_GP1_arvalid(gp1_arvalid), .S_AXI_GP1_arready(gp1_arready),
        .S_AXI_GP1_rid(gp1_rid), .S_AXI_GP1_rdata(gp1_rdata), .S_AXI_GP1_rresp(gp1_rresp),
        .S_AXI_GP1_rlast(gp1_rlast), .S_AXI_GP1_rvalid(gp1_rvalid), .S_AXI_GP1_rready(gp1_rready),
        .OLED_GPIO_tri_io({oled_rst_n, oled_dc, oled_sdin, oled_sclk})   // EMIO 3..0 = RST, D/C, D1, D0
    );

endmodule
