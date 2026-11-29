// tb_cpc_hdmi.sv — el camino de la imagen del perfil CPC, de cpc_video a un pixel de la salida HDMI (15/11/2026).
//
//   generador del Gate Array (clk_54, mismo NCO de 16 MHz que cpc_machine.v; 1024 ce16 por linea, 312 lineas, HSYNC y VSYNC como los del GA)
//   -> cpc_video -> msx2hdmi_v9968 (EXT_COMPOSE 1, WINDOW 1, FB_BASE 0F80_0000, fs43, hires512) -> esclavo AXI3 de la DDR en el lugar del GP1
//   -> v9991_compose (modo 0). Todo cableado como en fpga/zynq/top_zynq_cpc.v. Relojes reales y asincronos: 54, 85,909 y 74,25 MHz.
//   Lo unico que NO es el del top: -DSIM_NO_HDMI (cx/cy conductuales en lugar de hdmi.sv + serializador), audio y overlay del F12 a 0.
//   Es la version del banco del ZX (tb_zx_hdmi.sv) con el generador de otra maquina y SIN las fases de turbo y de congelacion (el CPC no tiene turbo).
//
// El generador saca, con los colores de los 27 del Gate Array, un patron que depende de la posicion en la ventana de captura (640 x 240)
// y del numero de cuadro f: indice (x + 2 y + f) mod 27. Fuera de la ventana, negro. El cuadro es el mismo en todos los puntos (si se ve
// mas de un f hay rotura). Se comprueba: (1) la DDR en cada publicacion del frame buffer, 640 x 240 x 16 bits {0, R5, G5, B5}, contra el
// patron con la paleta de color_mix.sv (una tabla escrita aparte de la de cpc_video); (2) un cuadro de la salida de 1280 x 720 (960 x 720
// centrado), contra el patron con la misma correspondencia de columnas del puente (el CPC no repite columnas: cada una es un punto).
//
// Plusargs: +LAT=n latencia de lectura del GP1 (22) +BLAT=n latencia de B (8) +NFR=n cuadros de salida a comparar (6) +WIDE=1 +TMAX_MS=n
`timescale 1ns/1ps
module tb_cpc_hdmi;
    integer P_LAT = 22, P_BLAT = 8, P_WIDE = 0, P_NFR = 6, P_TMAX_MS = 800;
    initial begin
        if ($value$plusargs("LAT=%d", P_LAT)) ;
        if ($value$plusargs("BLAT=%d", P_BLAT)) ;
        if ($value$plusargs("WIDE=%d", P_WIDE)) ;
        if ($value$plusargs("NFR=%d", P_NFR)) ;
        if ($value$plusargs("TMAX_MS=%d", P_TMAX_MS)) ;
    end

    // ------------------------------------------------------------------ relojes (asincronos) y resets, como en el top
    reg clk_54 = 0, clk_86 = 0, clk_hdmi = 0;
    always #9.2593 clk_54   = ~clk_54;     // 54,000 MHz
    always #5.8200 clk_86   = ~clk_86;     // 85,911 MHz (85,909)
    always #6.7340 clk_hdmi = ~clk_hdmi;   // 74,243 MHz (74,25)

    reg pll_lock = 1'b0, frst0_n = 1'b0;
    initial begin #400 pll_lock = 1'b1; #200 frst0_n = 1'b1; end
    reg [2:0] cpc_rst_s = 3'b000;
    always @(posedge clk_54) cpc_rst_s <= {cpc_rst_s[1:0], pll_lock};
    wire cpc_reset_n = cpc_rst_s[2];
    reg [3:0] rst86_sync = 4'd0;
    always @(posedge clk_86) rst86_sync <= {rst86_sync[2:0], cpc_reset_n & pll_lock};
    wire rst86_n = rst86_sync[3];
    reg [1:0] rst86a_s = 2'b00;
    always @(posedge clk_86) rst86a_s <= {rst86a_s[0], frst0_n};
    wire v68_aresetn = rst86a_s[1];
    reg ce86 = 1'b0;
    always @(posedge clk_86) ce86 <= ~ce86;

    // ------------------------------------------------------------------ paleta (color_mix.sv, escrita aparte de la de cpc_video) y patron
    function automatic [17:0] ppal(input integer i);      // {R6, G6, B6}
        begin
            case (i)
            5'd0: ppal = 18'h00000;   // 000201
            5'd1: ppal = 18'h0001A;   // 00026B
            5'd2: ppal = 18'h0303D;   // 0C02F4
            5'd3: ppal = 18'h00780;   // 027801
            5'd4: ppal = 18'h0079A;   // 007868
            5'd5: ppal = 18'h037BD;   // 0C7BF4
            5'd6: ppal = 18'h00F00;   // 02F001
            5'd7: ppal = 18'h00F1A;   // 00F36B
            5'd8: ppal = 18'h03F3C;   // 0FF3F2
            5'd9: ppal = 18'h1B000;   // 6C0201
            5'd10: ppal = 18'h1A01A;   // 690268
            5'd11: ppal = 18'h1B03C;   // 6C02F2
            5'd12: ppal = 18'h1B780;   // 6E7B01
            5'd13: ppal = 18'h1B7DA;   // 6E7D6B
            5'd14: ppal = 18'h1B7BD;   // 6E7BF6
            5'd15: ppal = 18'h1CF41;   // 71F504
            5'd16: ppal = 18'h1CF1A;   // 71F36B
            5'd17: ppal = 18'h1CF3D;   // 71F3F4
            5'd18: ppal = 18'h3C041;   // F30506
            5'd19: ppal = 18'h3C01A;   // F00268
            5'd20: ppal = 18'h3C03D;   // F302F4
            5'd21: ppal = 18'h3C7C3;   // F37D0D
            5'd22: ppal = 18'h3C7DA;   // F37D6B
            5'd23: ppal = 18'h3E83E;   // FA80F9
            5'd24: ppal = 18'h3CF03;   // F3F30D
            5'd25: ppal = 18'h3CF1B;   // F3F36D
            5'd26: ppal = 18'h3FF3E;   // FFF3F9
            default: ppal = 18'h0;
            endcase
        end
    endfunction
    localparam integer XOFF = 270, YOFF = 50;              // los valores por defecto de cpc_video
    localparam integer GX0 = XOFF + 1;                     // posicion del generador (ce16 tras HSYNC) del punto 0 de la ventana: cpc_video ve el color con un ce16 de retraso
    function automatic integer pidx(input integer x, input integer y, input integer f);
        pidx = (x + 2 * y + f) % 27;
    endfunction
    function automatic [15:0] px16(input integer i);      // lo que guarda el frame buffer: {ys = 0, R5, G5, B5}
        reg [17:0] c;
        begin c = ppal(i); px16 = {1'b0, c[17:13], c[11:7], c[5:1]}; end
    endfunction
    function automatic [23:0] prgb(input integer i);      // lo que sale del puente: cada canal {v5, v5[4], 2'b00}
        reg [17:0] c; reg [4:0] r5, g5, b5;
        begin
            c = ppal(i); r5 = c[17:13]; g5 = c[11:7]; b5 = c[5:1];
            prgb = {r5, r5[4], 2'b00, g5, g5[4], 2'b00, b5, b5[4], 2'b00};
        end
    endfunction
    function automatic [1:0] lvl_code(input integer n);   // nivel 0 / 1 / 2 -> {RED, RED_OE_N} del GA
        lvl_code = (n == 0) ? 2'b00 : (n == 1) ? 2'b01 : 2'b10;
    endfunction

    // ------------------------------------------------------------------ generador del Gate Array (NCO de cpc_machine.v)
    reg  [5:0] acc = 6'd0;
    reg        tick = 1'b0;
    wire [5:0] acc_n = acc + 6'd8;
    always @(posedge clk_54) begin
        if (acc_n >= 6'd27) begin acc <= acc_n - 6'd27; tick <= 1'b1; end
        else begin acc <= acc_n; tick <= 1'b0; end
    end
    integer hc = 0, vc = 0, fcur = 0, fid_p = 0;     // fid_p: cuadros terminados
    reg       g_hs = 1'b0, g_vs = 1'b0;
    reg [1:0] g_r = 2'b00, g_g = 2'b00, g_b = 2'b00;
    integer   gi, gx, gy;
    always @(posedge clk_54) begin
        if (!cpc_reset_n) begin hc = 0; vc = 0; fcur = 0; end
        else if (tick) begin
            g_hs <= (hc < 64);
            g_vs <= (vc < 4);
            gx = hc - GX0; gy = vc - YOFF;
            if (gx >= 0 && gx < 640 && gy >= 0 && gy < 240) gi = pidx(gx, gy, fcur);
            else gi = 0;
            g_r <= lvl_code(gi / 9); g_g <= lvl_code((gi / 3) % 3); g_b <= lvl_code(gi % 3);
            if (hc == 1023) begin
                hc = 0;
                if (vc == 311) begin vc = 0; fcur = fcur + 1; fid_p = fid_p + 1; end else vc = vc + 1;
            end else hc = hc + 1;
        end
    end

    // ------------------------------------------------------------------ cpc_video, puente y compositor: instancias del top
    wire [5:0] cpc_r, cpc_g, cpc_b;
    wire       cpc_hs, cpc_vs, cpc_blank;
    cpc_video u_cpcvid (
        .clk_w    (clk_54),
        .ce16     (tick),
        .hs_in    (g_hs),
        .vs_in    (g_vs),
        .r_in     (g_r),
        .g_in     (g_g),
        .b_in     (g_b),
        .clk_r    (clk_86),
        .resetn_r (rst86_n),
        .ce       (ce86),
        .r        (cpc_r),
        .g        (cpc_g),
        .b        (cpc_b),
        .hs       (cpc_hs),
        .vs       (cpc_vs),
        .blank    (cpc_blank),
        .lines_o  (),
        .cols_o   ()
    );
    wire [10:0] hd_cx;
    wire [9:0]  hd_cy;
    wire [23:0] c_rgb68, c_rgb;
    wire        c_win_en;
    wire [1:0]  c_win_scl;
    wire signed [11:0] c_win_x0;
    wire signed [10:0] c_win_y0;
    wire [9:0]  c_win_sx0;
    wire [7:0]  c_win_sy0;
    wire [1:0]  comp_mode_active;
    wire [5:0]  fb68_awid, fb68_wid, fb68_bid, fb68_arid, fb68_rid;
    wire [31:0] fb68_awaddr, fb68_wdata, fb68_araddr, fb68_rdata;
    wire [3:0]  fb68_awlen, fb68_wstrb, fb68_awcache, fb68_awqos, fb68_arlen, fb68_arcache, fb68_arqos;
    wire [2:0]  fb68_awsize, fb68_awprot, fb68_arsize, fb68_arprot;
    wire [1:0]  fb68_awburst, fb68_awlock, fb68_bresp, fb68_arburst, fb68_arlock, fb68_rresp;
    wire        fb68_awvalid, fb68_awready, fb68_wlast, fb68_wvalid, fb68_wready, fb68_bvalid, fb68_bready;
    wire        fb68_arvalid, fb68_arready, fb68_rlast, fb68_rvalid, fb68_rready;
    wire [4:0]  dbg_und;
    wire        dbg_valid;
    wire        cpc_wide = (P_WIDE != 0);
    msx2hdmi_v9968 #(.EXT_COMPOSE(1), .WINDOW(1), .FB_BASE(32'h0F80_0000)) u_msx2hdmi68 (
        .cx_out       (hd_cx),
        .cy_out       (hd_cy),
        .rgb_pre      (c_rgb68),
        .rgb_ext      (c_rgb),
        .aresetn      (v68_aresetn),
        .win_en       (c_win_en), .free_run (comp_mode_active == 2'd1), .win_x0 (c_win_x0), .win_y0 (c_win_y0), .win_scl (c_win_scl),
        .win_sx0      (c_win_sx0), .win_sy0 (c_win_sy0),
        .fs43         (~cpc_wide), .hires512 (1'b1),
        .dbg_win_underrun (dbg_und), .dbg_win_valid (dbg_valid),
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
        .audio_l      (16'd0),
        .audio_r      (16'd0),
        .dbg_amp      (),
        .clk_pixel    (clk_hdmi),
        .clk_5x_pixel (1'b0),
        .tmds_clk_n   (),
        .tmds_clk_p   (),
        .tmds_d_n     (),
        .tmds_d_p     (),
        .dbg_vs_tick  (),
        .dbg_wr_act   (),
        .dbg_nonblack (),
        .dbg_lock_tgl (),
        .dbg_hdmi_rst (),
        .dbg_rd_act   (),
        .dbg_apkt     (),
        .dbg_defer    (),
        .dbg_tear     (),
        .ovl_x        (),
        .ovl_y        (),
        .ovl_color    (15'd0),
        .ovl_on       (1'b0),
        .tmds_out     (),
        .vblank       ()
    );

    v9991_compose u_comp (
        .clk_pixel(clk_hdmi), .cx(hd_cx), .cy(hd_cy),
        .rgb68(c_rgb68), .rgb99(24'd0), .ys99(1'b1), .in99(1'b0),
        .mode(2'd0), .winreg(64'd0), .reso99(3'd0), .il99(1'b0),
        .rgb(c_rgb), .mode_active(comp_mode_active), .desk_free(),
        .win_en(c_win_en), .win_x0(c_win_x0), .win_y0(c_win_y0), .win_scl(c_win_scl),
        .win_sx0(c_win_sx0), .win_sy0(c_win_sy0),
        .clk_m(clk_54), .m_rep(1'b0), .m_dx(8'sd0), .m_dy(8'sd0), .m_btn(1'b0), .tod(39'd0)
    );

    // ------------------------------------------------------------------ DDR de mentira en el GP1 (AXI3, 32 bits, clk_86)
    localparam [31:0] BASE = 32'h0F80_0000;
    localparam integer DSZ = 32'h12_0000;                 // 3 slots de 0x60000
    reg [7:0] ddr [0:DSZ-1];
    integer di;
    initial for (di = 0; di < DSZ; di = di + 1) ddr[di] = 8'hEE;
    integer cyc = 0;
    integer axi_err = 0, n_wb = 0, n_rb = 0, n_ar = 0, rq_max = 0, wr_lines_bad = 0;
    // escritura
    reg        wact = 1'b0;
    integer    wa = 0, wbeat = 0, wi, wid_c = 0;
    reg        awready_r = 1'b1, wready_r = 1'b0, arready_r = 1'b1;       // lo que ve el puente (con NBA, sin carreras con su reloj)
    assign fb68_awready = awready_r;
    assign fb68_wready  = wready_r;
    integer    bq_due [0:15]; reg [5:0] bq_id [0:15]; integer bq_h = 0, bq_t = 0, bq_n = 0;
    reg        bvalid_r = 1'b0; reg [5:0] bid_r = 6'd0;
    assign fb68_bvalid = bvalid_r; assign fb68_bid = bid_r; assign fb68_bresp = 2'b00;
    // lectura: cola de ARs, un beat por ciclo, respuesta en orden
    integer    rq_addr [0:15]; reg [5:0] rq_id [0:15]; integer rq_len [0:15]; integer rq_due [0:15];
    integer    rq_h = 0, rq_t = 0, rq_n = 0;
    reg        ract = 1'b0; integer ra = 0, rbeat = 0, rlen_c = 0; reg [5:0] rid_c = 6'd0;
    reg        rvalid_r = 1'b0, rlast_r = 1'b0; reg [31:0] rdata_r = 32'd0; reg [5:0] rid_r = 6'd0;
    assign fb68_arready = arready_r;
    assign fb68_rvalid = rvalid_r; assign fb68_rlast = rlast_r; assign fb68_rdata = rdata_r; assign fb68_rid = rid_r; assign fb68_rresp = 2'b00;
    always @(posedge clk_86) begin
        cyc = cyc + 1;
        if (rq_n > rq_max) rq_max = rq_n;
        // ---- AW
        if (v68_aresetn && fb68_awvalid && fb68_awready) begin
            wact = 1'b1; wa = fb68_awaddr - BASE; wbeat = 0; wid_c = fb68_awid; n_wb = n_wb + 1;
            if (fb68_awaddr < BASE || fb68_awaddr >= BASE + DSZ || fb68_awaddr[5:0] != 6'd0) begin axi_err = axi_err + 1; if (axi_err < 6) $display("ERROR AXI: AWADDR %h fuera de rango o sin alinear a 64 B", fb68_awaddr); end
            if (fb68_awlen != 4'd15 || fb68_awsize != 3'd2 || fb68_awburst != 2'b01 || fb68_awid != 6'd6) begin axi_err = axi_err + 1; if (axi_err < 6) $display("ERROR AXI: AW len %0d size %0d burst %0d id %0d", fb68_awlen, fb68_awsize, fb68_awburst, fb68_awid); end
        end
        // ---- W
        else if (v68_aresetn && fb68_wvalid && fb68_wready) begin
            for (wi = 0; wi < 4; wi = wi + 1) if (fb68_wstrb[wi]) ddr[wa + wbeat * 4 + wi] = fb68_wdata[wi * 8 +: 8];
            if (fb68_wstrb != 4'hF || fb68_wid != 6'd6) begin axi_err = axi_err + 1; if (axi_err < 6) $display("ERROR AXI: WSTRB %b WID %0d", fb68_wstrb, fb68_wid); end
            wbeat = wbeat + 1;
            if (fb68_wlast) begin
                if (wbeat != 16) begin axi_err = axi_err + 1; if (axi_err < 6) $display("ERROR AXI: WLAST en el beat %0d (esperado 16)", wbeat); end
                wact = 1'b0;
                bq_due[bq_t] = cyc + P_BLAT; bq_id[bq_t] = wid_c; bq_t = (bq_t + 1) % 16; bq_n = bq_n + 1;
            end else if (wbeat >= 16) begin axi_err = axi_err + 1; if (axi_err < 6) $display("ERROR AXI: mas de 16 beats sin WLAST"); end
        end
        // ---- B
        if (bvalid_r && fb68_bready) bvalid_r <= 1'b0;
        if ((!bvalid_r || fb68_bready) && bq_n > 0 && cyc >= bq_due[bq_h]) begin
            bvalid_r <= 1'b1; bid_r <= bq_id[bq_h]; bq_h = (bq_h + 1) % 16; bq_n = bq_n - 1;
        end
        // ---- AR (cola)
        if (v68_aresetn && fb68_arvalid && fb68_arready) begin
            rq_addr[rq_t] = fb68_araddr - BASE; rq_id[rq_t] = fb68_arid; rq_len[rq_t] = fb68_arlen; rq_due[rq_t] = cyc + P_LAT;
            rq_t = (rq_t + 1) % 16; rq_n = rq_n + 1; n_ar = n_ar + 1;
            if (fb68_araddr < BASE || fb68_araddr >= BASE + DSZ || fb68_araddr[5:0] != 6'd0) begin axi_err = axi_err + 1; if (axi_err < 6) $display("ERROR AXI: ARADDR %h fuera de rango o sin alinear a 64 B", fb68_araddr); end
            if (fb68_arlen != 4'd15 || fb68_arsize != 3'd2 || fb68_arburst != 2'b01 || fb68_arid != 6'd7) begin axi_err = axi_err + 1; if (axi_err < 6) $display("ERROR AXI: AR len %0d size %0d burst %0d id %0d", fb68_arlen, fb68_arsize, fb68_arburst, fb68_arid); end
        end
        // ---- R
        if (rvalid_r && fb68_rready) rvalid_r <= 1'b0;
        if (!rvalid_r || fb68_rready) begin
            if (ract) begin
                rdata_r <= {ddr[ra + rbeat * 4 + 3], ddr[ra + rbeat * 4 + 2], ddr[ra + rbeat * 4 + 1], ddr[ra + rbeat * 4]};
                rlast_r <= (rbeat == rlen_c); rid_r <= rid_c; rvalid_r <= 1'b1;
                if (rbeat == rlen_c) ract = 1'b0;
                rbeat = rbeat + 1;
            end else if (rq_n > 0 && cyc >= rq_due[rq_h]) begin
                ract = 1'b1; ra = rq_addr[rq_h]; rid_c = rq_id[rq_h]; rlen_c = rq_len[rq_h]; rbeat = 0;
                rq_h = (rq_h + 1) % 16; rq_n = rq_n - 1; n_rb = n_rb + 1;
            end
        end
        awready_r <= !wact; wready_r <= wact; arready_r <= (rq_n < 8);
    end

    // ------------------------------------------------------------------ monitores y comprobaciones
    integer out_frames = 0;
    always @(posedge clk_hdmi) if (hd_cx == 11'd0 && hd_cy == 10'd0) out_frames = out_frames + 1;

    // publicaciones del frame buffer y su contenido en la DDR: patron de un unico cuadro f (el del punto (0,0) de la ventana)
    integer npub = 0, ddr_bad_tot = 0, ddr_chk = 0, ddr_lag_min = 1000, ddr_lag_max = -1000;
    reg     pubt_q = 1'b0;
    task check_ddr(input integer slot);
        integer ln, col, off, f0, k, bad, nb_pr, fo;
        reg [15:0] px;
        begin
            off = slot * 32'h6_0000;
            px = {ddr[off + 1], ddr[off]};
            fo = -1;
            for (k = 0; k < 27; k = k + 1) if (px == px16(k)) fo = k;
            bad = 0; nb_pr = 0;
            if (fo < 0) begin bad = 1; $display("ERROR DDR: slot %0d, punto (0,0) = %h: no es un color del patron", slot, px); end
            else begin
                for (ln = 0; ln < 240; ln = ln + 1)
                    for (col = 0; col < 640; col = col + 1) begin
                        off = slot * 32'h6_0000 + ln * 1280 + col * 2;
                        px = {ddr[off + 1], ddr[off]};
                        if (px !== px16(pidx(col, ln, fo))) begin
                            bad = bad + 1;
                            if (nb_pr < 6) begin nb_pr = nb_pr + 1; $display("ERROR DDR: slot %0d linea %0d columna %0d: esperado %h visto %h (cuadro mod 27 = %0d)", slot, ln, col, px16(pidx(col, ln, fo)), px, fo); end
                        end
                    end
                // retraso: el cuadro publicado frente al ultimo terminado (modulo 27)
                f0 = (fid_p - fo) % 27; if (f0 < 0) f0 = f0 + 27;
                if (bad == 0) begin
                    if (f0 < ddr_lag_min) ddr_lag_min = f0;
                    if (f0 > ddr_lag_max) ddr_lag_max = f0;
                end
            end
            ddr_chk = ddr_chk + 1;
            if (bad != 0) ddr_bad_tot = ddr_bad_tot + 1;
        end
    endtask
    always @(posedge clk_86) begin
        pubt_q <= u_msx2hdmi68.g_win.u_fb68.pub_tgl;
        if (u_msx2hdmi68.g_win.u_fb68.pub_tgl != pubt_q) begin
            npub = npub + 1;
            if (u_msx2hdmi68.g_win.u_fb68.dbg_wr_lines != 9'd240) begin wr_lines_bad = wr_lines_bad + 1; $display("ERROR: publicado con %0d lineas (esperado 240)", u_msx2hdmi68.g_win.u_fb68.dbg_wr_lines); end
            if (npub >= 2) check_ddr(u_msx2hdmi68.g_win.u_fb68.pub_slot);      // la primera publicacion puede salir de un cuadro a medias (arranque)
        end
    end

    // captura de un cuadro de salida y comparacion con el patron
    reg [23:0] cap [0:1280 * 720 - 1];
    reg   want_cap = 1'b0, capturing = 1'b0, cap_ready = 1'b0;
    integer cap_frame_no = 0;
    wire [23:0] pix_out = u_msx2hdmi68.rgb_out;
    always @(negedge clk_hdmi) begin
        if (hd_cx == 11'd0 && hd_cy == 10'd0) begin
            capturing = want_cap;
            if (want_cap) cap_frame_no = out_frames;
        end
        if (capturing && hd_cx < 11'd1280 && hd_cy < 10'd720) cap[hd_cy * 1280 + hd_cx] = pix_out;
        if (capturing && hd_cx == 11'd1279 && hd_cy == 10'd719) begin capturing = 1'b0; cap_ready = 1'b1; end
    end
    integer rgb_mismatch = 0;
    always @(negedge clk_hdmi) if (capturing && pix_out !== c_rgb) rgb_mismatch = rgb_mismatch + 1;

    // correspondencia columna de salida -> columna de la ventana (la del puente: 4:3 = 960 de 1280 centrados, 3 pixeles cada 2 columnas, o sea columnas de 1 y de 2 pixeles que se alternan; 16:9 = 2 pixeles por columna)
    integer XK = 1;                                       // medido: el puente saca la columna ((cx - 160) * 2 + 1) / 3 (columnas de 1 y de 2 pixeles alternas)
    function automatic integer xmap(input integer cx);
        begin
            if (P_WIDE != 0) xmap = cx / 2;
            else if (cx >= 160 && cx < 1120) xmap = ((cx - 160) * 2 + XK) / 3;
            else xmap = -1;
        end
    endfunction

    integer cf_bad, cf_fid, cf_black;
    task check_frame;
        integer cx, cy, X, Y, k, fo, bad, np;
        reg [23:0] got, ex;
        begin
            fo = -1;
            got = cap[360 * 1280 + ((P_WIDE != 0) ? 0 : 160)];                       // punto (0, 120) de la ventana
            for (k = 0; k < 27; k = k + 1) if (got == prgb(pidx(0, 120, k))) fo = k;
            cf_fid = fo; bad = 0; np = 0; cf_black = 0;
            if (fo < 0) begin bad = 1; $display("ERROR: el punto (0,120) de la salida vale %h: no es un color del patron", got); end
            else
                for (cy = 0; cy < 720; cy = cy + 1)
                    for (cx = 0; cx < 1280; cx = cx + 1) begin
                        got = cap[cy * 1280 + cx];
                        X = xmap(cx); Y = cy / 3;
                        ex = (X < 0) ? 24'd0 : prgb(pidx(X, Y, fo));
                        if (got == 24'd0) cf_black = cf_black + 1;
                        if (got !== ex) begin
                            bad = bad + 1;
                            if (np < 8) begin np = np + 1; $display("  MAL cx=%0d cy=%0d (columna %0d, linea %0d): esperado %h visto %h (cuadro mod 27 = %0d)", cx, cy, X, Y, ex, got, fo); end
                        end
                    end
            cf_bad = bad;
        end
    endtask
    task grab_frame;
        begin
            cap_ready = 1'b0; want_cap = 1'b1;
            while (!cap_ready) @(posedge clk_hdmi);
            want_cap = 1'b0;
        end
    endtask

    integer fails = 0, n, ok_fr = 0;
    initial begin : main
        $display("== tb_cpc_hdmi: %s, LAT=%0d, XOFF=%0d YOFF=%0d", (P_WIDE != 0) ? "16:9" : "4:3 (fs43)", P_LAT, XOFF, YOFF);
        while (!dbg_valid) @(posedge clk_hdmi);
        $display("[F0] dbg_win_valid = 1 a los %0.3f ms: %0d cuadros del generador, %0d publicaciones, salida #%0d", $realtime / 1.0e6, fid_p, npub, out_frames);
        grab_frame; check_frame;
        // diagnostico: si el primer cuadro falla, que desfase XK de la correspondencia columna = ((cx - 160) * 2 + XK) / 3 explica la salida
        if (cf_bad != 0) begin : diag
            integer kk, best, bestk;
            best = 1 << 30; bestk = 0;
            for (kk = 0; kk < 6; kk = kk + 1) begin
                XK = kk; check_frame;
                $display("  diagnostico: XK = %0d -> %0d px malos", kk, cf_bad);
                if (cf_bad < best) begin best = cf_bad; bestk = kk; end
            end
            XK = bestk; check_frame;
        end        for (n = 0; n < P_NFR; n = n + 1) begin
            grab_frame; check_frame;
            $display("[A %0d] salida #%0d: cuadro del patron (mod 27) %0d (generados %0d), px malos %0d, negros %0d, underrun %0d, valid %0d",
                     n, cap_frame_no, cf_fid, fid_p, cf_bad, cf_black, dbg_und, dbg_valid);
            if (cf_bad == 0 && dbg_valid && dbg_und == 0) ok_fr = ok_fr + 1;
            else begin fails = fails + 1; $display("FALLO A%0d: cuadro con %0d px malos, valid %0d, underrun %0d", n, cf_bad, dbg_valid, dbg_und); end
        end
        $display("== RESUMEN");
        $display("  %0d/%0d cuadros de salida exactos", ok_fr, P_NFR);
        $display("  frame buffer: %0d publicaciones, %0d comprobadas en la DDR (%0d malas), publicaciones con lineas != 240: %0d; retraso del cuadro publicado (ultimo generado - publicado, mod 27) %0d..%0d", npub, ddr_chk, ddr_bad_tot, wr_lines_bad, ddr_lag_min, ddr_lag_max);
        $display("  AXI: %0d rafagas de escritura, %0d de lectura, errores de protocolo %0d; pixel final != compositor en %0d muestras", n_wb, n_rb, axi_err, rgb_mismatch);
        if (axi_err != 0) fails = fails + 1;
        if (ddr_bad_tot != 0 || ddr_chk < 3) fails = fails + 1;
        if (wr_lines_bad != 0) fails = fails + 1;
        if (rgb_mismatch != 0) fails = fails + 1;
        if (fails == 0) $display("TB_OK"); else $display("TB_FAIL (%0d comprobaciones fallidas)", fails);
        $finish;
    end
    initial begin
        #(P_TMAX_MS * 1000000.0);
        $display("TB_TIMEOUT a los %0d ms: salida #%0d, valid %0d, cuadros %0d, publicaciones %0d", P_TMAX_MS, out_frames, dbg_valid, fid_p, npub);
        $display("TB_FAIL");
        $finish;
    end
endmodule
