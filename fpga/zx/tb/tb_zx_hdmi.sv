// tb_zx_hdmi.sv — el camino de la imagen del perfil ZX, de zx_video a un pixel de la salida HDMI (14/11/2026).
//
//   generador del Spectrum (clk_54, mismo NCO / contadores / ventana que zx_spectrum.v) -> zx_video -> msx2hdmi_v9968
//   (EXT_COMPOSE 1, WINDOW 1, FB_BASE 0F80_0000, fs43, hires512) -> esclavo AXI3 de la DDR en el lugar del GP1 -> v9991_compose (modo 0)
//   Todo cableado como en fpga/zynq/top_zynq_zx.v. Relojes reales y asincronos: 54, 85,909 y 74,25 MHz.
//   Lo unico que NO es el del top: -DSIM_NO_HDMI (cx/cy conductuales en lugar de hdmi.sv + serializador), audio y overlay del F12 a 0,
//   clk_5x sin conectar. El pixel que se comprueba es el que entra al hdmi: u_msx2hdmi68.rgb_out (== c_rgb del compositor).
//
// El generador escribe un cuadro patron en zx_video con la temporizacion de verdad del Spectrum: la ventana de 320 x 240 se escribe
// punto a punto, las 24 lineas de arriba al final del cuadro de la ULA y el resto al principio del siguiente (15,36 ms seguidos), y el
// pulso frame llega justo al acabar (hc 0, vc 216). A velocidad normal un cuadro cada 20 ms; con el turbo de carga (K veces mas deprisa).
//
// Patron (x = 0..319, y = 0..239), color 4 bits {brillo, G, R, B}:
//   esquinas de la ventana (3 x 3 puntos): TL 14, TR 13, BL 11, BR 15;  rayas de la ventana: x = 0 -> 10, x = 319 -> 9, y = 0 -> 12, y = 239 -> 7
//   pantalla (x 32..287, y 24..215): (x - 32 + 2 (y - 24)) mod 16 (los 16 colores), esquinas de 2 x 2: TL 3, TR 5, BL 6, BR 1
//   borde: un solo color por cuadro, 1 + (n mod 6), n = numero de cuadro (asi se sabe que cuadro se esta viendo y si hay rotura)
// Salida esperada (fs43 + hires512, ventana de pantalla completa del compositor en modo 0): 960 x 720 centrada (cx 160..1119), cada punto
// = bloque de 3 x 3, negro a los lados; con +WIDE=1 (zx_wide) 1280 x 720, cada punto 4 x 3.
//
// Fases: 0 arranque (hasta que dbg_win_valid) -> 1 normal (20 ms), cuadros comparados pixel a pixel -> 2 turbo (+TURBO=K, por defecto 6:
// un cuadro cada 3,3 ms), valida la imagen salvo el color del borde (que cambia por lineas al haber rotura) -> 3 vuelta a 20 ms:
// debe recuperarse sola y acabar con cuadros estrictos otra vez. Comprueba ademas la DDR a cada publicacion, el AXI y los underrun.
//
// Plusargs: +LAT=n latencia de lectura del GP1 (ciclos de clk_86, 22) +BLAT=n latencia de B (8) +M128=1 (128K) +WIDE=1
//           +TURBO=k +NSTRICT=n +NTURBO=n +NREC=n +TRACE=1 +TMAX_MS=n
`timescale 1ns/1ps
module tb_zx_hdmi;
    integer P_LAT = 22, P_BLAT = 8, P_M128 = 0, P_WIDE = 0, P_TURBO = 6, P_NSTRICT = 4, P_NTURBO = 6, P_NREC = 8, P_TRACE = 0, P_TMAX_MS = 1500;
    initial begin
        if ($value$plusargs("LAT=%d", P_LAT)) ;
        if ($value$plusargs("BLAT=%d", P_BLAT)) ;
        if ($value$plusargs("M128=%d", P_M128)) ;
        if ($value$plusargs("WIDE=%d", P_WIDE)) ;
        if ($value$plusargs("TURBO=%d", P_TURBO)) ;
        if ($value$plusargs("NSTRICT=%d", P_NSTRICT)) ;
        if ($value$plusargs("NTURBO=%d", P_NTURBO)) ;
        if ($value$plusargs("NREC=%d", P_NREC)) ;
        if ($value$plusargs("TRACE=%d", P_TRACE)) ;
        if ($value$plusargs("TMAX_MS=%d", P_TMAX_MS)) ;
    end

    // ------------------------------------------------------------------ relojes (asincronos) y resets, como en el top
    reg clk_54 = 0, clk_86 = 0, clk_hdmi = 0;
    always #9.2593 clk_54   = ~clk_54;     // 54,000 MHz
    always #5.8200 clk_86   = ~clk_86;     // 85,911 MHz (85,909)
    always #6.7340 clk_hdmi = ~clk_hdmi;   // 74,243 MHz (74,25)

    reg pll_lock = 1'b0, frst0_n = 1'b0;
    initial begin #400 pll_lock = 1'b1; #200 frst0_n = 1'b1; end
    reg [2:0] zx_rst_s = 3'b000;
    always @(posedge clk_54) zx_rst_s <= {zx_rst_s[1:0], pll_lock};
    wire zx_reset_n = zx_rst_s[2];
    reg [3:0] rst86_sync = 4'd0;
    always @(posedge clk_86) rst86_sync <= {rst86_sync[2:0], zx_reset_n & pll_lock};
    wire rst86_n = rst86_sync[3];
    reg [1:0] rst86a_s = 2'b00;
    always @(posedge clk_86) rst86a_s <= {rst86a_s[0], frst0_n};
    wire v68_aresetn = rst86a_s[1];
    reg ce86 = 1'b0;
    always @(posedge clk_86) ce86 <= ~ce86;

    // ------------------------------------------------------------------ patron
    function automatic [3:0] zcol(input integer x, input integer y, input integer fid);
        begin
            if      (x < 3   && y < 3)     zcol = 4'd14;
            else if (x >= 317 && y < 3)    zcol = 4'd13;
            else if (x < 3   && y >= 237)  zcol = 4'd11;
            else if (x >= 317 && y >= 237) zcol = 4'd15;
            else if (x == 0)               zcol = 4'd10;
            else if (x == 319)             zcol = 4'd9;
            else if (y == 0)               zcol = 4'd12;
            else if (y == 239)             zcol = 4'd7;
            else if (x >= 32 && x < 288 && y >= 24 && y < 216) begin
                if      (x < 34   && y < 26)   zcol = 4'd3;
                else if (x >= 286 && y < 26)   zcol = 4'd5;
                else if (x < 34   && y >= 214) zcol = 4'd6;
                else if (x >= 286 && y >= 214) zcol = 4'd1;
                else                           zcol = (x - 32 + 2 * (y - 24)) & 15;
            end
            else zcol = 1 + (fid % 6);
        end
    endfunction
    // clase del punto: 0 borde (color de cuadro), 1 pantalla, 2 marcas y rayas
    function automatic integer zcls(input integer x, input integer y);
        begin
            if (x < 3 && y < 3 || x >= 317 && y < 3 || x < 3 && y >= 237 || x >= 317 && y >= 237 || x == 0 || x == 319 || y == 0 || y == 239) zcls = 2;
            else if (x >= 32 && x < 288 && y >= 24 && y < 216) zcls = (x < 34 && y < 26 || x >= 286 && y < 26 || x < 34 && y >= 214 || x >= 286 && y >= 214) ? 2 : 1;
            else zcls = 0;
        end
    endfunction
    // Color esperado a la salida. zx_video saca 6 bits por canal (brillo 63, normal 53); el puente se queda con los 5 altos y
    // los saca como {v5, v5[4], 2'b00} (msx2hdmi_v9968.sv, linea del rgb <= {rd_pix[17:13], rd_pix[17], 2'b00, ...}).
    function automatic [4:0] zv5(input [3:0] c);
        zv5 = c[3] ? (6'd63 >> 1) : (6'd53 >> 1);
    endfunction
    function automatic [23:0] zrgb(input [3:0] c);
        reg [4:0] v; reg [7:0] lv;
        begin
            v = zv5(c); lv = {v, v[4], 2'b00};
            zrgb = {c[1] ? lv : 8'd0, c[2] ? lv : 8'd0, c[0] ? lv : 8'd0};
        end
    endfunction
    function automatic [15:0] zpx16(input [3:0] c);    // lo que guarda el frame buffer en la DDR: {ys = 0, r5, g5, b5}
        reg [4:0] v;
        begin v = zv5(c); zpx16 = {1'b0, c[1] ? v : 5'd0, c[2] ? v : 5'd0, c[0] ? v : 5'd0}; end
    endfunction

    // ------------------------------------------------------------------ generador del Spectrum (copia de la ULA de zx_spectrum.v)
    integer kspeed = 1;
    wire        m128 = (P_M128 != 0);
    wire [19:0] step = (m128 ? 20'd35469 : 20'd35000) * kspeed;
    reg  [19:0] acc = 20'd0;
    reg         tick = 1'b0;
    wire [19:0] acc_n = acc + step;
    always @(posedge clk_54) begin
        if (acc_n >= 20'd270000) begin acc <= acc_n - 20'd270000; tick <= 1'b1; end
        else begin acc <= acc_n; tick <= 1'b0; end
    end
    wire [8:0] HTOT = m128 ? 9'd456 : 9'd448;
    wire [8:0] VTOT = m128 ? 9'd311 : 9'd312;
    wire [8:0] vtop = VTOT - 9'd24;
    reg  [8:0] hc = 9'd0, vc = 9'd0;
    always @(posedge clk_54) begin
        if (!zx_reset_n) begin hc <= 9'd0; vc <= vtop; end     // arranca al principio de las 24 lineas de arriba: el primer cuadro sale entero
        else if (tick) begin
            if (hc == HTOT - 9'd1) begin
                hc <= 9'd0;
                if (vc == VTOT - 9'd1) vc <= 9'd0; else vc <= vc + 9'd1;
            end else hc <= hc + 9'd1;
        end
    end
    wire       y_top = (vc >= vtop);
    wire       y_ok  = y_top | (vc < 9'd216);
    wire [8:0] cyy   = y_top ? (vc - vtop) : (vc + 9'd24);
    integer    fid_p = 0;                       // cuadros terminados (pulsos frame dados)
    reg        vid_we = 1'b0, vid_frame = 1'b0;
    reg  [8:0] vid_x = 9'd0;
    reg  [7:0] vid_y = 8'd0;
    reg  [3:0] vid_c = 4'd0;
    real       t_pulse [0:8191];                // instante (ns) del pulso de cada cuadro
    real       t_first [0:8191];                // y de su primera escritura
    always @(posedge clk_54) begin
        vid_we    <= tick && (hc < 9'd320) && y_ok;
        vid_x     <= hc;
        vid_y     <= cyy[7:0];
        vid_c     <= zcol(hc, cyy, fid_p + 1);
        vid_frame <= tick && (hc == 9'd0) && (vc == 9'd216);
        if (tick && hc == 9'd0 && vc == 9'd216 && zx_reset_n) begin
            fid_p <= fid_p + 1;
            if (fid_p + 1 < 8192) t_pulse[fid_p + 1] = $realtime;
        end
        if (tick && hc == 9'd0 && cyy == 9'd0 && y_ok && zx_reset_n && fid_p + 1 < 8192) t_first[fid_p + 1] = $realtime;
    end

    // ------------------------------------------------------------------ zx_video, puente y compositor: instancias del top
    wire [5:0] zx_r, zx_g, zx_b;
    wire       zx_hs, zx_vs, zx_blank;
    zx_video u_zxvid (
        .clk_w    (clk_54),
        .we       (vid_we),
        .x        (vid_x),
        .y        (vid_y),
        .c        (vid_c),
        .frame    (vid_frame),
        .clk_r    (clk_86),
        .resetn_r (rst86_n),
        .ce       (ce86),
        .r        (zx_r),
        .g        (zx_g),
        .b        (zx_b),
        .hs       (zx_hs),
        .vs       (zx_vs),
        .blank    (zx_blank)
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
    wire        zx_wide = (P_WIDE != 0);

    msx2hdmi_v9968 #(.EXT_COMPOSE(1), .WINDOW(1), .FB_BASE(32'h0F80_0000)) u_msx2hdmi68 (
        .cx_out       (hd_cx),
        .cy_out       (hd_cy),
        .rgb_pre      (c_rgb68),
        .rgb_ext      (c_rgb),
        .aresetn      (v68_aresetn),
        .win_en       (c_win_en), .free_run (comp_mode_active == 2'd1), .win_x0 (c_win_x0), .win_y0 (c_win_y0), .win_scl (c_win_scl),
        .win_sx0      (c_win_sx0), .win_sy0 (c_win_sy0),
        .fs43         (~zx_wide), .hires512 (1'b1),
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
        .r            (zx_r),
        .g            (zx_g),
        .b            (zx_b),
        .hs_n         (zx_hs),           // ACTIVO ALTO (convencion V9968)
        .vs_n         (zx_vs),
        .blank        (zx_blank),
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

    // ------------------------------------------------------------------ fases, contadores, monitores
    integer phase = 0;                                       // 0 arranque, 1 normal, 2 turbo, 3 recuperacion
    integer out_frames = 0;
    always @(posedge clk_hdmi) if (hd_cx == 11'd0 && hd_cy == 10'd0) out_frames = out_frames + 1;

    // publicaciones del frame buffer y su contenido en la DDR
    integer npub = 0, npub_ph [0:4];
    reg     pubt_q = 1'b0;
    integer ddr_bad_tot = 0, ddr_chk = 0;
    integer ph_i;
    initial for (ph_i = 0; ph_i < 5; ph_i = ph_i + 1) npub_ph[ph_i] = 0;

    function automatic integer dec_fid(input integer cidx);    // el cuadro mas reciente (hasta 5 atras) cuyo color de borde es cidx
        integer f; integer r;
        begin
            r = -1;
            for (f = fid_p; f >= fid_p - 5 && f >= 1; f = f - 1)
                if (r < 0 && (1 + (f % 6)) == cidx) r = f;
            dec_fid = r;
        end
    endfunction

    integer ddr_last_bad = 0, ddr_last_fid = -1;
    task check_ddr(input integer slot, input integer strict, input integer quiet);
        integer ln, col, off, fo, ci, bad, c, cl; reg [15:0] px, ex; reg [3:0] cc; integer nb_pr;
        begin
            off = slot * 32'h6_0000 + 120 * 1280 + 32 * 2;
            px = {ddr[off + 1], ddr[off]};
            fo = -1;
            for (ci = 1; ci <= 6; ci = ci + 1) if (px == zpx16(ci[3:0])) fo = dec_fid(ci);
            bad = 0; nb_pr = 0;
            if (fo < 0) begin
                bad = 1; if (!quiet) $display("ERROR DDR: slot %0d, punto (16,120) = %h: no es un color de borde de un cuadro reciente", slot, px);
            end else begin
                for (ln = 0; ln < 240; ln = ln + 1)
                    for (col = 0; col < 640; col = col + 1) begin
                        off = slot * 32'h6_0000 + ln * 1280 + col * 2;
                        px = {ddr[off + 1], ddr[off]};
                        cc = zcol(col >> 1, ln, fo); cl = zcls(col >> 1, ln);
                        ex = zpx16(cc);
                        if (px !== ex && !(!strict && cl == 0 && (px == zpx16(4'd1) || px == zpx16(4'd2) || px == zpx16(4'd3) || px == zpx16(4'd4) || px == zpx16(4'd5) || px == zpx16(4'd6)))) begin
                            bad = bad + 1;
                            if (nb_pr < 6 && !quiet) begin nb_pr = nb_pr + 1; $display("ERROR DDR: slot %0d linea %0d columna %0d (punto %0d): esperado %h visto %h (cuadro %0d)", slot, ln, col, col >> 1, ex, px, fo); end
                        end
                    end
            end
            ddr_last_bad = bad; ddr_last_fid = fo;
            if (P_TRACE || (bad != 0 && !quiet))
                $display("[%0.3f ms] PUB #%0d slot %0d: cuadro %0d (pulsos dados %0d, retraso %0d), lineas escritas %0d, DDR %s", $realtime / 1.0e6, npub, slot, fo, fid_p, fid_p - fo, u_msx2hdmi68.g_win.u_fb68.dbg_wr_lines, bad == 0 ? "OK" : "MAL");
        end
    endtask
    integer ddr_clean3 = 0, ddr_trans = 0;                   // fase 3: primera publicacion limpia (antes, los barridos que empezaron en turbo salen rotos: transitorio)
    integer ddr_lag_min = 1000, ddr_lag_max = -1000;

    always @(posedge clk_86) begin
        pubt_q <= u_msx2hdmi68.g_win.u_fb68.pub_tgl;
        if (u_msx2hdmi68.g_win.u_fb68.pub_tgl != pubt_q) begin
            npub = npub + 1; npub_ph[phase] = npub_ph[phase] + 1;
            if (u_msx2hdmi68.g_win.u_fb68.dbg_wr_lines != 9'd240) begin wr_lines_bad = wr_lines_bad + 1; $display("ERROR: publicado con %0d lineas (esperado 240)", u_msx2hdmi68.g_win.u_fb68.dbg_wr_lines); end
            if (phase == 3 && !ddr_clean3) begin
                check_ddr(u_msx2hdmi68.g_win.u_fb68.pub_slot, 1, 1);
                if (ddr_last_bad == 0) ddr_clean3 = 1; else ddr_trans = ddr_trans + 1;
                if (ddr_last_bad != 0) $display("[%0.3f ms] PUB #%0d (transitorio tras el turbo): cuadro roto en la DDR, normal", $realtime / 1.0e6, npub);
                ddr_chk = ddr_chk + 1;
            end else begin
                check_ddr(u_msx2hdmi68.g_win.u_fb68.pub_slot, (phase == 2) ? 0 : 1, 0);
                ddr_chk = ddr_chk + 1;
                if (ddr_last_bad != 0) ddr_bad_tot = ddr_bad_tot + 1;
                else if (phase == 1 || phase == 3 || phase == 4) begin
                    if (fid_p - ddr_last_fid < ddr_lag_min) ddr_lag_min = fid_p - ddr_last_fid;
                    if (fid_p - ddr_last_fid > ddr_lag_max) ddr_lag_max = fid_p - ddr_last_fid;
                end
            end
        end
    end
    // maximo de la FIFO del escritor y escrituras pendientes
    integer f_cnt_max = 0, wr_out_max = 0;
    always @(posedge clk_86) begin
        if (v68_aresetn && rst86_n && u_msx2hdmi68.g_win.u_fb68.f_cnt > f_cnt_max) f_cnt_max = u_msx2hdmi68.g_win.u_fb68.f_cnt;
        if (v68_aresetn && rst86_n && u_msx2hdmi68.g_win.u_fb68.wr_outstanding > wr_out_max) wr_out_max = u_msx2hdmi68.g_win.u_fb68.wr_outstanding;
    end

    // escritor (Spectrum) contra lector (zx_video): ventaja en lineas nativas = linea que lee zx_video - linea que se escribe; <= 0 = rotura
    integer lead_min [0:4], lead_n [0:4], tear_w [0:4], scans [0:4], pulses [0:4], lead_now;
    reg run_q = 1'b0;
    initial for (ph_i = 0; ph_i < 5; ph_i = ph_i + 1) begin lead_min[ph_i] = 100000; lead_n[ph_i] = 0; tear_w[ph_i] = 0; scans[ph_i] = 0; pulses[ph_i] = 0; end
    always @(posedge clk_54) begin
        if (vid_we && u_zxvid.run && u_zxvid.v_act) begin
            lead_now = u_zxvid.lbase / 320 - vid_y;
            lead_n[phase] = lead_n[phase] + 1;
            if (lead_now < lead_min[phase]) lead_min[phase] = lead_now;
            if (lead_now <= 0) tear_w[phase] = tear_w[phase] + 1;
        end
        if (vid_frame) pulses[phase] = pulses[phase] + 1;
    end
    // barridos de zx_video: ritmo y duracion
    real t_scan0 = 0.0, scan_dur_min = 1.0e12, scan_dur_max = 0.0;
    always @(posedge clk_86) begin
        run_q <= u_zxvid.run;
        if (u_zxvid.run && !run_q) begin scans[phase] = scans[phase] + 1; t_scan0 = $realtime; end
        if (!u_zxvid.run && run_q) begin
            if ($realtime - t_scan0 < scan_dur_min) scan_dur_min = $realtime - t_scan0;
            if ($realtime - t_scan0 > scan_dur_max) scan_dur_max = $realtime - t_scan0;
        end
    end
    // underrun y valid por cuadro de salida: se leen en la linea 722, despues de que el puente cierre la cuenta del cuadro que acaba de salir
    integer und_sum [0:4], und_max = 0, valid_low [0:4];
    initial for (ph_i = 0; ph_i < 5; ph_i = ph_i + 1) begin und_sum[ph_i] = 0; valid_low[ph_i] = 0; end
    integer und_last = 0, valid_last = 0;
    always @(posedge clk_hdmi) if (hd_cy == 10'd722 && hd_cx == 11'd40) begin
        und_last = dbg_und; valid_last = dbg_valid;
        if (phase != 0) begin
            und_sum[phase] = und_sum[phase] + dbg_und;
            if (dbg_und > und_max) und_max = dbg_und;
            if (!dbg_valid) valid_low[phase] = valid_low[phase] + 1;
        end
    end

    // ------------------------------------------------------------------ captura de un cuadro de salida y comparacion
    reg [23:0] cap [0:1280 * 720 - 1];
    reg   want_cap = 1'b0, capturing = 1'b0, cap_ready = 1'b0;
    real  cap_t0 = 0.0;
    integer cap_fidp0 = 0, cap_frame_no = 0;
    wire [23:0] pix_out = u_msx2hdmi68.rgb_out;
    always @(negedge clk_hdmi) begin
        if (hd_cx == 11'd0 && hd_cy == 10'd0) begin
            capturing = want_cap; cap_t0 = $realtime; cap_fidp0 = fid_p;
            if (want_cap) cap_frame_no = out_frames;
        end
        if (capturing && hd_cx < 11'd1280 && hd_cy < 10'd720) cap[hd_cy * 1280 + hd_cx] = pix_out;
        if (capturing && hd_cx == 11'd1279 && hd_cy == 10'd719) begin capturing = 1'b0; cap_ready = 1'b1; end
    end
    // antes de que haya un cuadro publicado la salida tiene que ser negra (win_novalid): no se cuenta el primer cuadro de salida, que arranca a mitad
    integer pre_nonblack = 0, pre_frames = 0;
    always @(negedge clk_hdmi) begin
        if (hd_cx == 11'd0 && hd_cy == 10'd0 && !dbg_valid && out_frames >= 2) pre_frames = pre_frames + 1;
        if (!dbg_valid && out_frames >= 2 && hd_cx < 11'd1280 && hd_cy < 10'd720 && pix_out !== 24'd0) pre_nonblack = pre_nonblack + 1;
    end
    // el pixel final tambien tiene que ser el del compositor (rgb_ext)
    integer rgb_mismatch = 0;
    always @(negedge clk_hdmi) if (capturing && pix_out !== c_rgb) rgb_mismatch = rgb_mismatch + 1;

    integer cf_bad, cf_fid, cf_bad_side, cf_bad_bord, cf_bad_pan, cf_bad_mark, cf_black_pix;
    function automatic [23:0] cap_at(input integer cx, input integer cy);
        cap_at = cap[cy * 1280 + cx];
    endfunction
    function automatic integer exp_cls(input integer cx, input integer cy);     // 0 borde, 1 pantalla, 2 marcas, 3 lateral
        integer X, Y;
        begin
            if (P_WIDE != 0) begin X = cx / 4; Y = cy / 3; end
            else if (cx >= 160 && cx < 1120) begin X = (cx - 160) / 3; Y = cy / 3; end
            else begin X = -1; Y = -1; end
            exp_cls = (X < 0) ? 3 : zcls(X, Y);
        end
    endfunction
    function automatic [23:0] exp_at(input integer cx, input integer cy, input integer fid);
        integer X, Y;
        begin
            if (P_WIDE != 0) begin X = cx / 4; Y = cy / 3; end
            else if (cx >= 160 && cx < 1120) begin X = (cx - 160) / 3; Y = cy / 3; end
            else begin X = -1; Y = -1; end
            exp_at = (X < 0) ? 24'h000000 : zrgb(zcol(X, Y, fid));
        end
    endfunction
    function automatic is_bcol(input [23:0] v);
        integer k;
        begin
            is_bcol = 0;
            for (k = 1; k <= 6; k = k + 1) if (v == zrgb(k[3:0])) is_bcol = 1;
        end
    endfunction

    // compara el cuadro capturado; strict = 1: pixel a pixel contra un unico cuadro del patron; 0: el borde puede ser de cualquier cuadro reciente
    task check_frame(input integer strict);
        integer cx, cy, ci, fo, bad, np, cls, dx, dy, sc, best, bdx, bdy, sx, sy, k, tot;
        reg [23:0] ex, got, probe;
        begin
            fo = -1;
            probe = cap_at(160 + 3 * 16 + 1, 3 * 120 + 1);
            if (P_WIDE != 0) probe = cap_at(4 * 16 + 1, 3 * 120 + 1);
            for (ci = 1; ci <= 6; ci = ci + 1) if (probe == zrgb(ci[3:0])) fo = dec_fid(ci);
            cf_fid = fo; bad = 0; np = 0; cf_bad_side = 0; cf_bad_bord = 0; cf_bad_pan = 0; cf_bad_mark = 0; cf_black_pix = 0;
            if (fo < 0) begin
                $display("ERROR: el punto (16,120) del cuadro vale %h: no es un color de borde de un cuadro reciente", probe);
                bad = 1;
            end else begin
                for (cy = 0; cy < 720; cy = cy + 1)
                    for (cx = 0; cx < 1280; cx = cx + 1) begin
                        got = cap_at(cx, cy);
                        ex = exp_at(cx, cy, fo); cls = exp_cls(cx, cy);
                        if (got == 24'd0) cf_black_pix = cf_black_pix + 1;
                        if (got !== ex && !(!strict && cls == 0 && is_bcol(got))) begin
                            bad = bad + 1;
                            case (cls) 0: cf_bad_bord = cf_bad_bord + 1; 1: cf_bad_pan = cf_bad_pan + 1; 2: cf_bad_mark = cf_bad_mark + 1; default: cf_bad_side = cf_bad_side + 1; endcase
                            if (np < 8) begin np = np + 1; $display("  MAL cx=%0d cy=%0d (punto %0d,%0d): esperado %h visto %h (cuadro %0d)", cx, cy, (P_WIDE != 0) ? cx / 4 : (cx - 160) / 3, cy / 3, ex, got, fo); end
                        end
                    end
            end
            // si falla, busca el desplazamiento global (dx, dy) que mejor explica lo visto (sobre una muestra)
            if (bad > 0 && fo >= 0) begin
                best = -1; bdx = 0; bdy = 0;
                for (dy = -4; dy <= 4; dy = dy + 1)
                    for (dx = -6; dx <= 6; dx = dx + 1) begin
                        sc = 0;
                        for (sy = 20; sy < 700; sy = sy + 13)
                            for (sx = 200; sx < 1080; sx = sx + 11) begin
                                got = cap_at(sx, sy);
                                if (got == exp_at(sx + dx, sy + dy, fo)) sc = sc + 1;
                            end
                        if (sc > best) begin best = sc; bdx = dx; bdy = dy; end
                    end
                $display("  diagnostico: el mejor desplazamiento (visto en x,y = esperado en x%0d,y%0d, desplazamientos con signo) acierta %0d de la muestra", bdx, bdy, best);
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

    // ------------------------------------------------------------------ secuencia
    integer fails = 0, n, i;
    integer strict_ok = 0, turbo_ok = 0, rec_ok = 0, rec_first = -1, rec_tail = 0;
    real    lat_pulse_min = 1.0e9, lat_pulse_max = 0.0, lat_first_min = 1.0e9, lat_first_max = 0.0, lat;
    integer lag_min = 1000, lag_max = -1;
    integer pulses_at_valid = 0, frz_pulses = 0, frz_fid0 = -2, frz_ok = 0;
    real    t_valid = 0.0;
    reg [23:0] q_norm, q_bri;

    task report_frame(input string tag, input integer idx);
        begin
            $display("[%s %0d] salida #%0d (%0.3f ms): cuadro visto %0d (pulsos dados %0d, retraso %0d), px malos %0d (borde %0d, pantalla %0d, marcas %0d, laterales %0d), negros %0d, underrun %0d, valid %0d",
                     tag, idx, cap_frame_no, cap_t0 / 1.0e6, cf_fid, cap_fidp0, (cf_fid >= 0) ? cap_fidp0 - cf_fid : -1, cf_bad, cf_bad_bord, cf_bad_pan, cf_bad_mark, cf_bad_side, cf_black_pix, und_last, valid_last);
        end
    endtask

    initial begin : main
        $display("== tb_zx_hdmi: %s, %s, LAT=%0d, turbo x%0d", m128 ? "128K" : "48K", (P_WIDE != 0) ? "16:9 (zx_wide)" : "4:3 (fs43)", P_LAT, P_TURBO);
        // ---- fase 0: arranque hasta que el puente tiene un cuadro publicado
        while (!dbg_valid) @(posedge clk_hdmi);
        t_valid = $realtime; pulses_at_valid = fid_p;
        $display("[F0] dbg_win_valid = 1 a los %0.3f ms: %0d cuadros del Spectrum pulsados, %0d barridos de zx_video, %0d publicaciones, salida #%0d", t_valid / 1.0e6, fid_p, scans[0], npub, out_frames);
        phase = 1;
        // ---- fase 1: cuadros estrictos a 20 ms
        for (n = 0; n < P_NSTRICT; n = n + 1) begin
            grab_frame; check_frame(1);
            report_frame("A", n);
            if (cf_bad == 0 && valid_last == 1 && und_last == 0) strict_ok = strict_ok + 1;
            else begin fails = fails + 1; $display("FALLO A%0d: cuadro con %0d px malos, valid %0d, underrun %0d", n, cf_bad, valid_last, und_last); end
            if (cf_fid >= 0) begin
                lat = cap_t0 - t_pulse[cf_fid]; if (lat / 1.0e6 < lat_pulse_min) lat_pulse_min = lat / 1.0e6; if (lat / 1.0e6 > lat_pulse_max) lat_pulse_max = lat / 1.0e6;
                lat = cap_t0 - t_first[cf_fid]; if (lat / 1.0e6 < lat_first_min) lat_first_min = lat / 1.0e6; if (lat / 1.0e6 > lat_first_max) lat_first_max = lat / 1.0e6;
                if (cap_fidp0 - cf_fid < lag_min) lag_min = cap_fidp0 - cf_fid;
                if (cap_fidp0 - cf_fid > lag_max) lag_max = cap_fidp0 - cf_fid;
            end
            if (n == 0) begin
                // cuantizacion observada: punto de la pantalla con color 7 (blanco normal: (35,34)) y 15 (blanco brillante: (43,34))
                if (P_WIDE != 0) begin q_norm = cap_at(4 * 35 + 1, 3 * 34 + 1); q_bri = cap_at(4 * 43 + 1, 3 * 34 + 1); end
                else begin q_norm = cap_at(160 + 3 * 35 + 1, 3 * 34 + 1); q_bri = cap_at(160 + 3 * 43 + 1, 3 * 34 + 1); end
                $display("[A] cuantizacion observada: blanco normal (color 7) = %h, blanco brillante (color 15) = %h; lado izquierdo (cx 0) = %h, lado derecho (cx 1279) = %h", q_norm, q_bri, cap_at(0, 360), cap_at(1279, 360));
            end
        end
        // ---- fase 2: turbo de carga (los pulsos llegan K veces mas deprisa)
        phase = 2; kspeed = P_TURBO;
        $display("[B] turbo x%0d: pulsos cada %0.2f ms", kspeed, (m128 ? 19.99 : 19.97) / kspeed);
        i = out_frames; while (out_frames < i + 2) @(posedge clk_hdmi);
        for (n = 0; n < P_NTURBO; n = n + 1) begin
            grab_frame; check_frame(0);
            report_frame("B", n);
            if (cf_bad == 0 && valid_last == 1) turbo_ok = turbo_ok + 1;
            else begin fails = fails + 1; $display("FALLO B%0d: cuadro con %0d px malos (borde excluido), valid %0d", n, cf_bad, valid_last); end
        end
        // ---- fase 3: de vuelta a 20 ms, tiene que recuperarse sola
        phase = 3; kspeed = 1;
        $display("[C] vuelta a velocidad normal");
        for (n = 0; n < P_NREC; n = n + 1) begin
            grab_frame; check_frame(1);
            report_frame("C", n);
            if (cf_bad == 0 && valid_last == 1) begin rec_ok = rec_ok + 1; rec_tail = rec_tail + 1; if (rec_first < 0) rec_first = n; end
            else rec_tail = 0;
        end
        if (rec_tail < 3) begin fails = fails + 1; $display("FALLO C: no se recupera: los ultimos %0d cuadros estrictos seguidos (se piden 3 de %0d)", rec_tail, P_NREC); end
        // ---- fase 4: maquina congelada (panel F12 / cinta sin datos: no llegan mas pulsos frame): la imagen no puede desaparecer ni cambiar
        phase = 4; kspeed = 0; frz_pulses = fid_p;
        $display("[D] maquina congelada (sin pulsos frame), ultimo pulso dado: %0d", frz_pulses);
        i = out_frames; while (out_frames < i + 2) @(posedge clk_hdmi);
        frz_fid0 = -2;
        for (n = 0; n < 3; n = n + 1) begin
            grab_frame; check_frame(1);
            report_frame("D", n);
            if (n == 0) frz_fid0 = cf_fid;
            if (cf_bad == 0 && valid_last == 1 && cf_fid == frz_fid0) frz_ok = frz_ok + 1;
            else begin fails = fails + 1; $display("FALLO D%0d: cuadro con %0d px malos, valid %0d, cuadro %0d (el primero fue el %0d)", n, cf_bad, valid_last, cf_fid, frz_fid0); end
        end
        $display("[D] congelada tras el pulso %0d: se sigue viendo el cuadro %0d (el %0d no se publica hasta que llegue otro pulso)", frz_pulses, frz_fid0, frz_pulses);
        kspeed = 1;
        // ---- resumen
        $display("== RESUMEN");
        $display("  fase A (normal): %0d/%0d cuadros exactos; underrun acumulado %0d, valid a 0 en %0d cuadros", strict_ok, P_NSTRICT, und_sum[1], valid_low[1]);
        $display("  fase B (turbo):  %0d/%0d cuadros validos (borde excluido); underrun acumulado %0d, valid a 0 en %0d cuadros; barridos %0d y pulsos %0d en la fase; publicaciones %0d", turbo_ok, P_NTURBO, und_sum[2], valid_low[2], scans[2], pulses[2], npub_ph[2]);
        $display("  fase C (vuelta): %0d/%0d cuadros exactos, primero estricto = el %0d, cola de estrictos %0d; underrun %0d", rec_ok, P_NREC, rec_first, rec_tail, und_sum[3]);
        $display("  fase D (congelada): %0d/3 cuadros identicos y exactos; underrun %0d, valid a 0 en %0d; antes del primer cuadro publicado, pixeles no negros dentro de la ventana: %0d (cuadros de salida previos %0d)", frz_ok, und_sum[4], valid_low[4], pre_nonblack, pre_frames);
        $display("  recuperacion: publicaciones transitorias rotas tras el turbo %0d; con retraso de publicacion en cuadros (ultimo pulsado - publicado) %0d..%0d", ddr_trans, ddr_lag_min, ddr_lag_max);
        $display("  zx_video: barrido de %0.3f a %0.3f ms (cuadro de entrada de 484 lineas x 1368 puntos); ventaja del lector sobre el escritor (lineas nativas): fase 1 min %0d (%0d escrituras, %0d con rotura), fase 2 min %0d (%0d con rotura de %0d), fase 3 min %0d (%0d con rotura)",
                 scan_dur_min / 1.0e6, scan_dur_max / 1.0e6, lead_min[1], lead_n[1], tear_w[1], lead_min[2], tear_w[2], lead_n[2], lead_min[3], tear_w[3]);
        $display("  latencia fase A: del pulso del cuadro al inicio de la salida que lo muestra %0.2f..%0.2f ms; desde su primera escritura %0.2f..%0.2f ms; cuadro visto = ultimo pulsado - (%0d..%0d)", lat_pulse_min, lat_pulse_max, lat_first_min, lat_first_max, lag_min, lag_max);
        $display("  frame buffer: %0d publicaciones, %0d comprobadas en la DDR (%0d malas), publicaciones con lineas != 240: %0d; FIFO del escritor max %0d de 1024 palabras, escrituras en vuelo max %0d; ARs en cola max %0d", npub, ddr_chk, ddr_bad_tot, wr_lines_bad, f_cnt_max, wr_out_max, rq_max);
        $display("  AXI: %0d rafagas de escritura, %0d de lectura, errores de protocolo %0d; pixel final != compositor en %0d muestras; underrun max por cuadro %0d", n_wb, n_rb, axi_err, rgb_mismatch, und_max);
        if (axi_err != 0) fails = fails + 1;
        if (ddr_bad_tot != 0) fails = fails + 1;
        if (wr_lines_bad != 0) fails = fails + 1;
        if (rgb_mismatch != 0) fails = fails + 1;
        if (und_sum[1] + und_sum[2] + und_sum[3] + und_sum[4] != 0) fails = fails + 1;
        if (valid_low[1] + valid_low[2] + valid_low[3] + valid_low[4] != 0) fails = fails + 1;
        if (pre_nonblack != 0) $display("AVISO: %0d pixeles no negros dentro de la ventana antes de que haya un cuadro publicado (basura del anillo o del frame buffer en el arranque)", pre_nonblack);
        if (npub_ph[2] < 3) begin fails = fails + 1; $display("FALLO: en la fase de turbo solo %0d publicaciones: el puente se ha quedado sin publicar", npub_ph[2]); end
        if (fails == 0) $display("TB_OK"); else $display("TB_FAIL (%0d comprobaciones fallidas)", fails);
        $finish;
    end

    initial begin
        #(P_TMAX_MS * 1000000.0);
        $display("TB_TIMEOUT a los %0d ms: fase %0d, salida #%0d, valid %0d, pulsos %0d, barridos %0d, publicaciones %0d", P_TMAX_MS, phase, out_frames, dbg_valid, fid_p, scans[0] + scans[1] + scans[2] + scans[3], npub);
        $display("TB_FAIL");
        $finish;
    end
endmodule
