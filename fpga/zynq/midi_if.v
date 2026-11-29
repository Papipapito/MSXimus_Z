// midi_if.v -- interfaces MIDI del MSX (solo TRANSMISION) para el MSXimus Z: docs/tecnica/18-midi.md
//
//   * Philips Music Module NMS-1205: MC6850 ACIA. Escritura 00h = control, 01h = dato; lectura 04h = estado, 05h = dato.
//     Sin interrupcion al bus (el NMS-1205 no la conecta). Reloj 500 kHz / 16 = 31 250 baudios.
//   * MSX-MIDI (FS-A1GT, MSX Datapack vol. 3): 8251 en E8h (dato) / E9h (modo, comando, estado), EAh = libera la interrupcion del
//     temporizador, 8253 en ECh-EEh (contadores 0, 1, 2) y EFh (palabra de control). Contador 0 (4 MHz) = reloj del 8251;
//     contador 1 cuenta la salida del contador 2; contador 2 = interrupcion periodica (DSR del estado del 8251 + /INT).
//   Modelo basado en MusicModuleMIDI.cc, MC6850.cc, MSXMidi.cc, I8251.cc de openMSX. Los bytes que "salen" (al acabar su caracter) se
//   entregan por tx_stb / tx_byte / tx_src (1 = MC6850, 2 = MSX-MIDI) a dbg_mailbox_axi, que los lleva al ARM.
//   mm_en / msx_en = 0 -> la interfaz no existe para el MSX (los puertos no responden) y su estado se mantiene en reset.
//   Todo en clk_54m con el bus del Z80/R800 crudo (como musica_sound.v): las escrituras se detectan por flanco de la decodificacion
//   y se aplican un ciclo despues; el 8253 cuenta a 4 MHz exactos (54 MHz * 2/27) sea cual sea la CPU.
module midi_if #(
    parameter LITE = 0            // 1 = solo el MC6850 (sin MSX-MIDI: 8251, 8253 ni interrupcion): para el perfil Dual, que no tiene sitio para mas (docs/tecnica/18-midi.md)
)(
    input  wire        clk,          // clk_54m
    input  wire        rst_n,        // bus_reset_n
    input  wire [7:0]  addr,         // bus_addr[7:0]
    input  wire [7:0]  din,          // cpu_dout
    input  wire        iorq_n,
    input  wire        rd_n,
    input  wire        wr_n,
    input  wire        m1_n,
    input  wire        mm_en,        // MC6850 visible
    input  wire        msx_en,       // MSX-MIDI visible
    output wire [7:0]  dout,
    output wire        dout_sel,     // 1: este modulo contesta la lectura en curso
    output wire        int_n,        // interrupcion del temporizador del MSX-MIDI (activo bajo)
    output reg         tx_stb,       // un byte ha salido (pulso de un ciclo)
    output reg  [7:0]  tx_byte,
    output reg  [1:0]  tx_src,
    output wire [1:0]  act           // {8251 con transmisor habilitado, MC6850 fuera del reset maestro}
);
    // ------------------------------------------------------------ decodificacion y flancos
    wire io_wr = ~iorq_n & m1_n & ~wr_n;
    wire io_rd = ~iorq_n & m1_n & ~rd_n;
    wire mm_w_sel = mm_en  & (addr[7:1] == 7'b0000000);   // 00h-01h
    wire mm_r_sel = mm_en  & (addr[7:1] == 7'b0000010);   // 04h-05h
    wire msx_en_i = (LITE != 0) ? 1'b0 : msx_en;
    wire mx_sel  = msx_en_i & (addr[7:3] == 5'b11101);     // E8h-EFh
    wire w_any = io_wr & (mm_w_sel | mx_sel);
    wire r_any = io_rd & (mm_r_sel | mx_sel);
    assign dout_sel = r_any;

    reg [1:0] d_w = 2'b00, d_r = 2'b00;
    reg [7:0] wa = 8'd0, wd = 8'd0, ra = 8'd0;
    always @(posedge clk) begin
        d_w <= {d_w[0], w_any};
        d_r <= {d_r[0], r_any};
        if (w_any && !d_w[0]) begin wa <= addr; wd <= din; end   // direccion y dato del primer ciclo del strobe
        if (r_any) ra <= addr;
    end
    wire w_stb  = d_w[0] & ~d_w[1];
    wire rd_end = ~d_r[0] & d_r[1];                              // fin de la lectura (las lecturas con efecto lo aplican al final)
    wire w_mm   = w_stb & (wa[7:1] == 7'b0000000);
    wire w_mx   = w_stb & (wa[7:3] == 5'b11101);
    wire rd_mx_end = rd_end & (ra[7:3] == 5'b11101);

    // ------------------------------------------------------------ relojes: 500 kHz (/108) y 4 MHz (acumulador 4/54)
    reg [6:0] c500_n = 7'd0;
    reg       c500 = 1'b0;
    always @(posedge clk) begin
        if (c500_n == 7'd107) begin c500_n <= 7'd0; c500 <= 1'b1; end
        else begin c500_n <= c500_n + 7'd1; c500 <= 1'b0; end
    end
    reg [5:0] t4_acc = 6'd0;
    reg       t4 = 1'b0;
    wire [6:0] t4_n = {1'b0, t4_acc} + 7'd4;
    always @(posedge clk) begin
        if (t4_n >= 7'd54) begin t4_acc <= t4_n - 7'd54; t4 <= 1'b1; end
        else begin t4_acc <= t4_n[5:0]; t4 <= 1'b0; end
    end

    // ------------------------------------------------------------ MC6850 (Music Module)
    reg [7:0] mm_ctl  = 8'h03;
    reg       mm_tdre = 1'b0;
    reg [7:0] mm_txd = 8'd0, mm_sh = 8'd0;
    reg       mm_shv = 1'b0, mm_sync = 1'b0;
    reg [3:0] mm_cnt = 4'd0;
    reg [5:0] mm_div = 6'd0;
    reg       mm_e = 1'b0;
    reg [7:0] mm_e_byte = 8'd0;
    wire      mm_mr = (mm_ctl[1:0] == 2'b11);
    wire [5:0] mm_dmax = (mm_ctl[1:0] == 2'b00) ? 6'd0 : (mm_ctl[1:0] == 2'b01) ? 6'd15 : 6'd63;
    wire      mm_tick = c500 & (mm_div >= mm_dmax);
    // 1 + bits + paridad + parada segun WS (MC6850.cc): 0,1: 11; 2,3: 10; 4: 11; 5: 10; 6,7: 11
    wire [3:0] mm_len = (mm_ctl[4:2] == 3'd2 || mm_ctl[4:2] == 3'd3 || mm_ctl[4:2] == 3'd5) ? 4'd10 : 4'd11;
    always @(posedge clk) begin
        mm_e <= 1'b0;
        if (!rst_n || !mm_en) begin
            mm_ctl <= 8'h03; mm_tdre <= 1'b0; mm_shv <= 1'b0; mm_sync <= 1'b0; mm_cnt <= 4'd0; mm_div <= 6'd0;
        end else begin
            if (c500) mm_div <= (mm_div >= mm_dmax) ? 6'd0 : mm_div + 6'd1;
            if (mm_tick && mm_sync) begin
                if (mm_cnt != 4'd0) mm_cnt <= mm_cnt - 4'd1;
                else begin
                    if (mm_shv) begin mm_e <= 1'b1; mm_e_byte <= mm_sh; mm_shv <= 1'b0; end
                    if (mm_tdre) mm_sync <= 1'b0;
                    else begin mm_tdre <= 1'b1; mm_sh <= mm_txd; mm_shv <= 1'b1; mm_cnt <= mm_len - 4'd1; end
                end
            end
            if (w_mm && !wa[0]) begin                                 // 00h: control
                mm_ctl <= wd;
                mm_div <= 6'd0;
                if ((wd[1:0] ^ mm_ctl[1:0]) != 2'b00) begin
                    if (wd[1:0] == 2'b11) begin mm_tdre <= 1'b0; mm_shv <= 1'b0; mm_sync <= 1'b0; end   // reset maestro
                    else mm_tdre <= 1'b1;                                                           // sale del reset maestro
                end
            end
            if (w_mm && wa[0] && !mm_mr) begin                        // 01h: dato
                mm_txd <= wd; mm_tdre <= 1'b0;
                if (!mm_sync) begin mm_sync <= 1'b1; mm_cnt <= 4'd0; end
            end
        end
    end
    wire mm_irq = (mm_ctl[6:5] == 2'b01) & mm_tdre;
    wire [7:0] mm_status = {mm_irq, 5'b00000, mm_tdre, 1'b0};

    // ------------------------------------------------------------ 8253: tres contadores
    wire [23:0] c_dout_v;
    wire [2:0]  c_out_v, c_rise_v;
    wire       ctl_w  = w_mx & (wa[2:0] == 3'd7);
    wire       rst_mx = ~rst_n | ~msx_en_i;
    genvar gi;
    generate for (gi = 0; gi < 3; gi = gi + 1) begin : g_ctr
        localparam [1:0] IDX = gi;
        localparam [2:0] PRT = 3'd4 + gi;
        wire ce = (gi == 1) ? c_rise_v[2] : t4;
        i8253_ctr u_c (
            .clk(clk), .rst(rst_mx), .ce(ce),
            .ctl_wr(ctl_w && wd[7:6] == IDX), .ctl_v(wd),
            .dwr(w_mx && wa[2:0] == PRT), .din(wd),
            .rd_adv(rd_mx_end && ra[2:0] == PRT),
            .dout(c_dout_v[gi*8 +: 8]), .out(c_out_v[gi]), .rise(c_rise_v[gi])
        );
    end endgenerate

    // ------------------------------------------------------------ 8251 (MSX-MIDI)
    reg [1:0] u_ph = 2'd0;                // 0 modo, 1 sync1, 2 sync2, 3 comando
    reg [7:0] u_mode = 8'd0, u_cmd = 8'd0;
    reg       u_txrdy = 1'b1, u_txempty = 1'b1, u_send = 1'b0;
    reg [7:0] u_sh = 8'd0, u_buf = 8'd0;
    reg [9:0] u_cnt = 10'd0;
    reg       u_e = 1'b0;
    reg [7:0] u_e_byte = 8'd0;
    reg       tirq = 1'b0;
    wire      dtr = u_cmd[1];
    // caracter en pulsos del reloj del contador 0: (2*(1+bits+paridad) + parada*2) * factor / 2
    wire [4:0] u_half = 5'd2 * (5'd1 + 5'd5 + {3'b000, u_mode[3:2]} + {4'b0000, u_mode[4]})
                      + ((u_mode[7:6] == 2'b10) ? 5'd3 : (u_mode[7:6] == 2'b11) ? 5'd4 : 5'd2);
    wire [10:0] u_len = (u_mode[1:0] == 2'b10) ? ({6'd0, u_half} << 3) :
                        (u_mode[1:0] == 2'b11) ? ({6'd0, u_half} << 5) : ({6'd0, u_half} >> 1);
    wire       u_tick = c_rise_v[0];   // pulso del reloj del 8251 = flanco de subida de la salida del contador 0 (periodico en los modos 2 y 3)
    always @(posedge clk) begin
        u_e <= 1'b0;
        if (rst_mx) begin
            u_ph <= 2'd0; u_mode <= 8'd0; u_cmd <= 8'd0; u_txrdy <= 1'b1; u_txempty <= 1'b1; u_send <= 1'b0; u_cnt <= 10'd0; tirq <= 1'b0;
        end else begin
            if (u_tick && u_send) begin
                if (u_cnt != 10'd0) u_cnt <= u_cnt - 10'd1;
                else begin
                    u_e <= 1'b1; u_e_byte <= u_sh;
                    if (u_txrdy) begin u_txempty <= 1'b1; u_send <= 1'b0; end
                    else begin u_txrdy <= 1'b1; u_sh <= u_buf; u_cnt <= u_len[9:0] - 10'd1; end
                end
            end
            if (c_rise_v[2] && dtr && !tirq) tirq <= 1'b1;
            if (w_mx && wa[2:0] == 3'd2) tirq <= 1'b0;                // EAh
            if (w_mx && wa[2:0] == 3'd0 && u_cmd[0]) begin            // E8h: dato
                if (u_txempty) begin u_txempty <= 1'b0; u_sh <= wd; u_send <= 1'b1; u_cnt <= u_len[9:0] - 10'd1; end
                else begin u_buf <= wd; u_txrdy <= 1'b0; end
            end
            if (w_mx && wa[2:0] == 3'd1) begin                        // E9h: modo / sync / comando
                case (u_ph)
                2'd0: begin u_mode <= wd; u_ph <= (wd[1:0] == 2'b00) ? 2'd1 : 2'd3; end
                2'd1: u_ph <= u_mode[7] ? 2'd3 : 2'd2;
                2'd2: u_ph <= 2'd3;
                default: begin
                    if (wd[6]) u_ph <= 2'd0;
                    else begin
                        u_cmd <= wd;
                        if (!wd[0]) begin u_txrdy <= 1'b1; u_txempty <= 1'b1; u_send <= 1'b0; end
                    end
                end
                endcase
            end
        end
    end
    assign int_n = ~(tirq & dtr);
    assign act = {u_ph == 2'd3 && u_cmd[0], ~mm_mr & mm_en};

    // ------------------------------------------------------------ lecturas
    wire [2:0] ra_cur = addr[2:0];
    wire [7:0] mx_data = (ra_cur == 3'd0) ? 8'h00 :
                         (ra_cur == 3'd1) ? {(tirq & dtr), 4'b0000, u_txempty, 1'b0, u_txrdy} :
                         (ra_cur == 3'd4) ? c_dout_v[7:0] :
                         (ra_cur == 3'd5) ? c_dout_v[15:8] :
                         (ra_cur == 3'd6) ? c_dout_v[23:16] : 8'hFF;
    assign dout = mx_sel ? mx_data : (addr[0] ? 8'h00 : mm_status);

    // ------------------------------------------------------------ salida de bytes
    always @(posedge clk) begin
        tx_stb <= 1'b0;
        if (mm_e) begin tx_stb <= 1'b1; tx_byte <= mm_e_byte; tx_src <= 2'd1; end
        else if (u_e) begin tx_stb <= 1'b1; tx_byte <= u_e_byte; tx_src <= 2'd2; end
    end
endmodule

// Un contador del 8253 (binario de 16 bits; modos 0, 2, 3 y 4; GATE siempre a 1, asi que los modos 1 y 5 no arrancan).
// ce = pulso de cuenta (flanco del reloj del contador). rise = pulso cuando la salida sube por la cuenta.
module i8253_ctr (
    input  wire       clk,
    input  wire       rst,
    input  wire       ce,
    input  wire       ctl_wr,       // palabra de control dirigida a este contador
    input  wire [7:0] ctl_v,
    input  wire       dwr,          // escritura del registro de cuenta
    input  wire [7:0] din,
    input  wire       rd_adv,       // fin de una lectura de la cuenta
    output wire [7:0] dout,
    output reg        out,
    output reg        rise
);
    reg [2:0]  mode;
    reg [1:0]  rw;
    reg [15:0] reload, cnt, lat;
    reg        run, pend, wph, rph, latv;
    wire [15:0] h = (reload == 16'd0) ? 16'h8000 : ((reload + 16'd1) >> 1);
    wire [15:0] l0 = (reload == 16'd0) ? 16'h8000 : (reload >> 1);
    wire [15:0] l = (l0 == 16'd0) ? 16'd1 : l0;
    wire [15:0] src = latv ? lat : cnt;
    assign dout = (rw == 2'd2) ? src[15:8] : (rw == 2'd3 && rph) ? src[15:8] : src[7:0];
    always @(posedge clk) begin
        rise <= 1'b0;
        if (rst) begin
            mode <= 3'd0; rw <= 2'd3; reload <= 16'd0; cnt <= 16'd0; lat <= 16'd0; run <= 1'b0; pend <= 1'b0;
            wph <= 1'b0; rph <= 1'b0; latv <= 1'b0; out <= 1'b0;
        end else begin
            if (ce && run) begin
                case (mode)
                3'd0: begin
                    cnt <= cnt - 16'd1;
                    if (cnt == 16'd1) begin out <= 1'b1; if (!out) rise <= 1'b1; end
                end
                3'd4: begin
                    if (!out) begin out <= 1'b1; rise <= 1'b1; run <= 1'b0; end
                    else begin cnt <= cnt - 16'd1; if (cnt == 16'd1) out <= 1'b0; end
                end
                3'd2: begin
                    if (!out) begin out <= 1'b1; rise <= 1'b1; cnt <= reload; end
                    else begin cnt <= cnt - 16'd1; if (cnt == 16'd2) out <= 1'b0; end
                end
                3'd3: begin
                    if (cnt == 16'd1) begin
                        out <= ~out; cnt <= out ? l : h;
                        if (!out) rise <= 1'b1;
                    end else cnt <= cnt - 16'd1;
                end
                default: ;
                endcase
            end
            if (ce && pend && (!run || mode == 3'd0 || mode == 3'd4)) begin
                pend <= 1'b0;
                if (mode == 3'd0 || mode == 3'd2 || mode == 3'd3 || mode == 3'd4) begin
                    run <= 1'b1;
                    cnt <= (mode == 3'd3) ? h : reload;
                    out <= (mode == 3'd0) ? 1'b0 : 1'b1;
                end
            end else if (pend && run) pend <= 1'b0;                    // modos 2/3 en marcha: el valor nuevo vale en el proximo ciclo
            if (ctl_wr) begin
                if (ctl_v[5:4] == 2'b00) begin lat <= cnt; latv <= 1'b1; end
                else begin
                    rw <= ctl_v[5:4];
                    mode <= (ctl_v[3:1] == 3'd6) ? 3'd2 : (ctl_v[3:1] == 3'd7) ? 3'd3 : ctl_v[3:1];
                    run <= 1'b0; pend <= 1'b0; wph <= 1'b0; rph <= 1'b0; latv <= 1'b0;
                    out <= (ctl_v[3:1] == 3'd0) ? 1'b0 : 1'b1;
                end
            end
            if (dwr) begin
                case (rw)
                2'd1: begin reload <= {8'd0, din}; pend <= 1'b1; end
                2'd2: begin reload <= {din, 8'd0}; pend <= 1'b1; end
                default: if (!wph) begin reload[7:0] <= din; wph <= 1'b1; end
                         else begin reload[15:8] <= din; wph <= 1'b0; pend <= 1'b1; end
                endcase
                if (mode == 3'd0) out <= 1'b0;
            end
            if (rd_adv) begin
                if (rw == 2'd3 && !rph) rph <= 1'b1;
                else begin rph <= 1'b0; latv <= 1'b0; end
            end
        end
    end
endmodule
