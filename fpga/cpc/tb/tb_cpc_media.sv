// tb_cpc_media.sv — banco de la cinta (.CDT) y el disco (.DSK) del perfil CPC: cpc_machine con las ROM de verdad y el Z80 (T80pa) de verdad
// (xsim; lo lanza run_cpc_media.sh). Sin video: solo se mira la memoria de video decodificada con la fuente de la ROM, como tb_cpc.sv.
//
//   +DSK : disco (con WITH_FDC_ON, run_cpc_media.sh --dsk): arranca con el AMSDOS, monta disco.dsk en A: como el ARM (bloque de control en la DDR de mentira), CAT, RUN"A, SAVE"N\n//          (la escritura llega a la DDR y N.BAS esta en su directorio), un segundo CAT y, con disco2.dsk montado en B:, RUN"B:B.\n//   +CDT : cinta. Arranca hasta Ready, teclea RUN" + Intro, espera «Press PLAY then any key:», pulsa una tecla y reproduce pulsos.hex (lo que
//          genera cdt_pulsos con el tape.c REAL del companion) contra la entrada de cinta de la maquina. El reproductor es el de
//          dbg_mailbox_axi: las entradas {nivel, ciclos de 54 MHz} solo avanzan mientras el motor del casete (PPI C4) esta en marcha.
//          Pasa si el programa cargado se ejecuta y escribe el texto +TEXT (por defecto «MSXIMUS CPC OK») en la pantalla.
// Plusargs: +TMAX=n (tope de ms de maquina para llegar a Ready, 4000), +TLOAD=n (tope de ms de maquina para la carga, 12000), +TEXT=...
`timescale 1ns/1ps
`include "win.vh"
module tb_cpc_media;
    reg clk = 1'b0;    always #9.259 clk = ~clk;         // 54 MHz
    reg         reset_n = 1'b0;
    reg  [127:0] kbd = 128'd0;
    wire        t_motor, ce16, hsy, vsy;
    wire [1:0]  gr, gg, gb;
    wire [15:0] au_l, au_r;
    wire [31:0] tel_a, tel_b;
    reg         tape_in = 1'b1, tape_play = 1'b0;

    // el disco (WITH_FDC = 1): u765 en cpc_machine + cpc_fdd_axi + una DDR de mentira, como en top_zynq_cpc.v
    wire [31:0] sd_lba, img_size; wire [1:0] sd_rd, sd_wr, img_mounted, fdd_ready; wire sd_ack, sd_buff_wr, img_wp, fdd_motor; wire [8:0] sd_buff_addr; wire [7:0] sd_buff_dout, sd_buff_din;
    cpc_machine #(.ROM_OS("os6128.hex"), .ROM_BASIC("basic11.hex"), .ROM_AMSDOS("amsdos.hex"), .WITH_AMSDOS(`WITH_AMSDOS), .WITH_FDC(`WITH_FDC), .FDC_FAST(1)) dut (
        .clk(clk), .reset_n(reset_n), .freeze(1'b0), .kbd(kbd), .joy1(16'd0), .joy2(16'd0),
        .tape_in(tape_in), .tape_play(tape_play), .tape_motor(t_motor),
        .ce16(ce16), .hsync(hsy), .vsync(vsy), .ga_r(gr), .ga_g(gg), .ga_b(gb),
        .audio_l(au_l), .audio_r(au_r), .tel_a(tel_a), .tel_b(tel_b),
        .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr), .img_mounted(img_mounted), .img_size(img_size), .img_wp(img_wp), .fdd_ready(fdd_ready), .fdd_motor(fdd_motor)
    );
`ifdef WITH_FDC_ON
    wire [5:0] awid, wid, arid; wire [31:0] awaddr, araddr; wire [3:0] awlen, arlen; wire [2:0] awsize, arsize, awprot, arprot; wire [1:0] awburst, arburst, awlock, arlock;
    wire [3:0] awcache, arcache, awqos, arqos; wire awvalid, awready, wlast, wvalid, wready, bready, bvalid, arvalid, arready, rready, rvalid, rlast; wire [63:0] wdata, rdata; wire [7:0] wstrb;
    wire [31:0] fdd_dbg;
    cpc_fdd_axi #(.CB(32'h1FA0_0000), .PERIOD(54000)) fdd (
        .clk(clk), .rst_n(reset_n),
        .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack), .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din),
        .sd_buff_wr(sd_buff_wr), .img_mounted(img_mounted), .img_size(img_size), .img_wp(img_wp), .ready(fdd_ready), .dbg(fdd_dbg),
        .M_AWID(awid), .M_AWADDR(awaddr), .M_AWLEN(awlen), .M_AWSIZE(awsize), .M_AWBURST(awburst), .M_AWLOCK(awlock), .M_AWCACHE(awcache), .M_AWPROT(awprot),
        .M_AWQOS(awqos), .M_AWVALID(awvalid), .M_AWREADY(awready),
        .M_WID(wid), .M_WDATA(wdata), .M_WSTRB(wstrb), .M_WLAST(wlast), .M_WVALID(wvalid), .M_WREADY(wready),
        .M_BID(6'd0), .M_BRESP(2'b00), .M_BVALID(bvalid), .M_BREADY(bready),
        .M_ARID(arid), .M_ARADDR(araddr), .M_ARLEN(arlen), .M_ARSIZE(arsize), .M_ARBURST(arburst), .M_ARLOCK(arlock), .M_ARCACHE(arcache), .M_ARPROT(arprot),
        .M_ARQOS(arqos), .M_ARVALID(arvalid), .M_ARREADY(arready),
        .M_RID(6'd0), .M_RDATA(rdata), .M_RRESP(2'b00), .M_RLAST(rlast), .M_RVALID(rvalid), .M_RREADY(rready)
    );
    axi_ddr_model #(.LAT(12)) ddr (
        .clk(clk), .araddr(araddr), .arlen(arlen), .arvalid(arvalid), .arready(arready), .rdata(rdata), .rlast(rlast), .rvalid(rvalid), .rready(rready),
        .awaddr(awaddr), .awlen(awlen), .awvalid(awvalid), .awready(awready), .wdata(wdata), .wstrb(wstrb), .wlast(wlast), .wvalid(wvalid), .wready(wready),
        .bvalid(bvalid), .bready(bready)
    );
`else
    assign sd_ack = 1'b0; assign sd_buff_addr = 9'd0; assign sd_buff_dout = 8'd0; assign sd_buff_wr = 1'b0; assign img_mounted = 2'b00; assign img_size = 32'd0; assign img_wp = 1'b0; assign fdd_ready = 2'b00;
`endif

    // ------------------------------------------------------------------ lectura de la maquina (memoria de video y fuente)
    reg [7:0] txt [0:24][0:79];
    integer   tcols;
    function automatic [7:0] vbyte(input [15:0] a);
        reg [15:0] w;
        begin w = dut.ram[a[15:1]]; vbyte = a[0] ? w[15:8] : w[7:0]; end
    endfunction
    function automatic [7:0] font(input [7:0] c, input integer l);
        font = dut.rom[16'h3800 + c * 8 + l];
    endfunction
    function automatic [1:0] vmode();
        vmode = {dut.mb.GateArray.mode1, dut.mb.GateArray.mode0};
    endfunction
    task automatic decode_screen;                        // texto de la pantalla en los modos 1 y 2 (tinta = lapiz 1, papel = lapiz 0)
        integer r, c, l, k, cb;
        reg [13:0] ma, st;
        reg [7:0]  g8 [0:7];
        reg [7:0]  b0, b1;
        reg        okc;
        reg [7:0]  ch;
        begin
            st = {dut.mb.CRTC.R12_start_addr_h, dut.mb.CRTC.R13_start_addr_l};
            tcols = (vmode() == 2'd2) ? 80 : 40;
            for (r = 0; r < 25; r = r + 1)
                for (c = 0; c < 80; c = c + 1) begin
                    txt[r][c] = " ";
                    if (c < tcols && vmode() != 2'd0 && vmode() != 2'd3) begin
                        okc = 1'b1;
                        for (l = 0; l < 8; l = l + 1) begin
                            cb = (vmode() == 2'd2) ? c : 2 * c;
                            ma = st + r * 40 + (cb >> 1);
                            b0 = vbyte({ma[13:12], l[2:0], ma[9:0], 1'b0});
                            b1 = vbyte({ma[13:12], l[2:0], ma[9:0], 1'b1});
                            if (vmode() == 2'd2) g8[l] = (cb[0] ? b1 : b0);
                            else begin
                                if ((b0 & 8'h0F) != 0 || (b1 & 8'h0F) != 0) okc = 1'b0;
                                g8[l] = (b0 & 8'hF0) | (b1 >> 4);
                            end
                        end
                        ch = "?";
                        if (okc) begin
                            for (k = 32; k < 256; k = k + 1)
                                if (ch == "?" && font(k[7:0], 0) === g8[0] && font(k[7:0], 1) === g8[1] && font(k[7:0], 2) === g8[2] &&
                                    font(k[7:0], 3) === g8[3] && font(k[7:0], 4) === g8[4] && font(k[7:0], 5) === g8[5] &&
                                    font(k[7:0], 6) === g8[6] && font(k[7:0], 7) === g8[7])
                                    ch = (k < 127 || k == 164) ? k[7:0] : "?";
                        end
                        txt[r][c] = ch;
                    end
                end
        end
    endtask
    function automatic string row_str(input integer r);
        string s;
        integer c;
        begin
            s = "";
            for (c = 0; c < 80; c = c + 1) if (c < tcols) s = {s, string'(txt[r][c] == 8'hA4 ? 8'h63 : txt[r][c])};
            row_str = s;
        end
    endfunction
    function automatic integer has_text(input string s);
        integer r, i;
        string rs;
        begin
            has_text = 0;
            for (r = 0; r < 25; r = r + 1) begin
                rs = row_str(r);
                for (i = 0; i + s.len() <= rs.len(); i = i + 1)
                    if (rs.substr(i, i + s.len() - 1) == s) has_text = 1;
            end
        end
    endfunction
    task automatic dump_text(input string title);
        integer r;
        begin
            $display("[pantalla] %s: modo %0d, %0d columnas", title, vmode(), tcols);
            for (r = 0; r < 25; r = r + 1) $display("   |%s", row_str(r));
        end
    endtask

    // ------------------------------------------------------------------ teclado
    task key(input integer u, input integer m);
        begin
            kbd[u] = 1'b1; if (m != 0) kbd[m] = 1'b1;
            #(50.0e6);
            kbd = 128'd0;
            #(40.0e6);
        end
    endtask
    task type_str(input string s);                      // letras, cifras, espacio, coma, punto, comillas, ? y : (el CPC escribe en minusculas)
        integer i, ch;
        begin
            for (i = 0; i < s.len(); i = i + 1) begin
                ch = s.getc(i);
                if (ch >= "A" && ch <= "Z")      key(4 + ch - "A", 0);
                else if (ch >= "1" && ch <= "9") key(30 + ch - "1", 0);
                else if (ch == "0")              key(39, 0);
                else if (ch == " ")              key(44, 0);
                else if (ch == ",")              key(54, 0);
                else if (ch == ".")              key(55, 0);
                else if (ch == "\"")             key(31, 105);       // MAYUS + 2
                else if (ch == "?")              key(56, 105);
                else if (ch == ":")              key(52, 0);
                else if (ch == "|")              key(47, 105);       // MAYUS + @ (el | del CPC)
                else $display("  (type_str: caracter sin tecla: %0d)", ch);
            end
        end
    endtask

    // ------------------------------------------------------------------ la cinta: el reproductor de dbg_mailbox_axi
    reg [31:0] tpm [0:262143];                          // las entradas {nivel[31], ciclos[30:0]} de pulsos.hex (el resto, X)
    integer    tp_idx = 0, tp_n_ent = 0;
    reg [30:0] tp_cnt = 31'd0;
    integer    mot_on_c = 0, mot_edges = 0, tp_edges = 0;
    reg        mot_d = 1'b0;
    always @(posedge clk) begin
        mot_d <= t_motor;
        if (t_motor && !mot_d) mot_edges <= mot_edges + 1;
        if (t_motor) mot_on_c <= mot_on_c + 1;
        if (tape_play && t_motor) begin
            if (tp_cnt != 31'd0) tp_cnt <= tp_cnt - 31'd1;
            else if ((^tpm[tp_idx]) !== 1'bx) begin
                tape_in <= tpm[tp_idx][31]; tp_cnt <= (tpm[tp_idx][30:0] == 31'd0) ? 31'd0 : tpm[tp_idx][30:0] - 31'd1;
                tp_idx <= tp_idx + 1; tp_edges <= tp_edges + 1;
            end
        end
    end

    // ------------------------------------------------------------------ el disco: el ARM de mentira (imagenes en la DDR de mentira y bloque de control)
`ifdef WITH_FDC_ON
    reg [7:0] dimg [0:262143];
    integer gen_a = 0, gen_b = 0, sz_a = 0, sz_b = 0, kk;
    task automatic dsk_carga(input string nombre, input integer drv, output integer n);
        integer fd, i;
        reg [63:0] w;
        begin
            fd = $fopen(nombre, "rb");
            if (fd == 0) begin $display("  MAL: no se puede abrir %s", nombre); $finish; end
            n = $fread(dimg, fd); $fclose(fd);
            for (i = 0; i < n; i = i + 8) begin
                w = 64'd0;
                for (kk = 0; kk < 8; kk = kk + 1) if (i + kk < n) w[8 * kk +: 8] = dimg[i + kk];
                if (drv == 0) ddr.dsk0[i >> 3] = w; else ddr.dsk1[i >> 3] = w;
            end
            $display("[arm] %s: %0d bytes en la DDR de la unidad %0d", nombre, n, drv);
        end
    endtask
    task automatic ctl_pon;
        begin
            ddr.ctl[1] = {sz_a[31:0], 32'h1F80_0000};
            ddr.ctl[2] = {sz_b[31:0], 32'h1F90_0000};
            ddr.ctl[3] = 64'd0;
            ddr.ctl[0] = {gen_b[15:0], gen_a[15:0], 32'hFDC0_C7A1};
        end
    endtask
    function automatic [7:0] ddr_byte0(input integer off);
        reg [63:0] w;
        begin w = ddr.dsk0[off >> 3]; ddr_byte0 = w >> ((off & 7) * 8); end
    endfunction
`endif
    function automatic integer count_text(input string s);       // veces que sale s en la pantalla (el CAT del AMSDOS pone dos ficheros por fila)
        integer r, i, n;
        string rs;
        begin
            n = 0;
            for (r = 0; r < 25; r = r + 1) begin
                rs = row_str(r);
                for (i = 0; i + s.len() <= rs.len(); i = i + 1)
                    if (rs.substr(i, i + s.len() - 1) == s) n = n + 1;
            end
            count_text = n;
        end
    endfunction
    task automatic espera_texto(input string s, input integer ms_tope, output integer ok);    // espera hasta que s salga en la pantalla (o el tope)
        integer ms;
        begin
            ms = 0; ok = 0;
            while (!ok && ms < ms_tope) begin
                #(50.0e6); ms = ms + 50;
                if (ms % 100 == 0) begin decode_screen; if (has_text(s)) ok = 1; end
                if (ms % 2000 == 0 && !ok) begin integer rr; $display("[espera «%s»] %0d ms: PC = %04x, FDC motor = %b", s, ms, tel_a[31:16], fdd_motor); for (rr = 0; rr < 25; rr = rr + 1) if (row_str(rr) != "                                        " && row_str(rr) != "") $display("   ~%s", row_str(rr)); end
            end
        end
    endtask
    // ------------------------------------------------------------------ guion
    integer errs = 0, ms_max, ms_load, t_ms, i, w, nbyt, okt, nwr0, nfound, nready;
    string  texto;
    initial begin
        if (!$value$plusargs("TMAX=%d", ms_max)) ms_max = 4000;
        if (!$value$plusargs("TLOAD=%d", ms_load)) ms_load = 12000;
        if (!$value$plusargs("TEXT=%s", texto)) texto = $test$plusargs("DSK") ? "MSXIMUS DSK OK" : "MSXIMUS CPC OK";
        #500 reset_n = 1'b1;

        // ---------------- arranque hasta Ready
        t_ms = 0;
        begin : espera
            forever begin
                #(50.0e6); t_ms = t_ms + 50;
                if (t_ms >= 500) begin
                    decode_screen;
                    if (has_text("Ready")) disable espera;
                end
                if (t_ms % 200 == 0) $display("[progreso] %0d ms: PC = %04x, modo %0d, cuadros %0d", t_ms, tel_a[31:16], vmode(), tel_b[7:0]);
                if (t_ms >= ms_max) disable espera;
            end
        end
        if (!has_text("Ready")) begin
            $display("  MAL: no sale Ready en %0d ms", t_ms);
            dump_text("sin Ready");
            $display("TB_FAIL (arranque)");
            $finish;
        end
        $display("[arranque] Ready a los %0d ms de maquina", t_ms);

        if ($test$plusargs("CDT")) begin
            // ---------------- cinta: RUN" y la carga
            $readmemh("pulsos.hex", tpm);
            for (i = 0; i < 262144 && (^tpm[i]) !== 1'bx; i = i + 1) tp_n_ent = tp_n_ent + 1;
            $display("[cinta] %0d entradas de pulsos en pulsos.hex", tp_n_ent);
            tape_play = 1'b1;                           // como el companion: la cinta esta puesta (y no se mueve hasta que el motor se enciende)
            type_str("RUN\"");
            key(40, 0);
            t_ms = 0;
            begin : espera_play
                forever begin
                    #(50.0e6); t_ms = t_ms + 50;
                    decode_screen;
                    if (has_text("Press PLAY")) disable espera_play;
                    if (t_ms >= 3000) disable espera_play;
                end
            end
            dump_text("tras RUN\"");
            if (!has_text("Press PLAY then any key")) begin errs = errs + 1; $display("  MAL: no sale «Press PLAY then any key:»"); end
            $display("[cinta] motor = %b (aun sin pulsar la tecla)", t_motor);
            key(44, 0);                                 // una tecla (espacio)
            t_ms = 0;
            begin : carga
                forever begin
                    #(100.0e6); t_ms = t_ms + 100;
                    if (t_ms % 500 == 0) begin
                        decode_screen;
                        $display("[carga] %0d ms: motor = %b, pulso %0d de %0d, flancos de motor %0d, PC = %04x", t_ms, t_motor, tp_idx, tp_n_ent, mot_edges, tel_a[31:16]);
                        $display("   [cas] B1E5..B1EC = %02x %02x %02x %02x %02x %02x %02x %02x (sync esperado, L, H = umbral, ..., CRC)", vbyte(16'hB1E5), vbyte(16'hB1E6), vbyte(16'hB1E7), vbyte(16'hB1E8), vbyte(16'hB1E9), vbyte(16'hB1EA), vbyte(16'hB1EB), vbyte(16'hB1EC));
                        for (i = 0; i < 25; i = i + 1) if (row_str(i) != "                                        " && row_str(i) != "") $display("   ~%s", row_str(i));
                        if (has_text(texto)) disable carga;
                    end
                    if (t_ms >= ms_load) disable carga;
                end
            end
            decode_screen;
            dump_text("tras la carga");
            $display("[cinta] pulsos consumidos %0d de %0d; motor encendido %0d ms; PC = %04x", tp_idx, tp_n_ent, mot_on_c / 54000, tel_a[31:16]);
            if (!has_text("Loading"))  begin errs = errs + 1; $display("  MAL: falta «Loading» en la pantalla"); end
            if (!has_text(texto))      begin errs = errs + 1; $display("  MAL: el programa cargado no ha escrito «%s»", texto); end
            if (!has_text("Ready"))    begin errs = errs + 1; $display("  MAL: falta Ready al terminar el programa"); end
        end
`ifdef WITH_FDC_ON
        if ($test$plusargs("DSK")) begin
            if ($test$plusargs("BONLY")) begin                       // (depuracion) solo la unidad B: se montan las dos y se ejecuta RUN"B:B
                dsk_carga("disco.dsk", 0, nbyt);  sz_a = nbyt; gen_a = 1;
                dsk_carga("disco2.dsk", 1, nbyt); sz_b = nbyt; gen_b = 1;
                ctl_pon;
                wait (ddr.ctl[8][47:32] == 16'd1 && ddr.ctl[8][63:48] == 16'd1);
                $display("[disco] montadas A y B; ready = %b", fdd_ready);
                #(60.0e6);
                type_str("RUN\"B:B"); key(40, 0);
                espera_texto("UNIDAD B OK", 15000, okt);
                dump_text("tras RUN\"B:B");
                if (!okt) begin errs = errs + 1; $display("  MAL: RUN\"B:B no ha ejecutado el programa de la unidad B"); end
            end else begin            // ---------------- disco: montar A, CAT, RUN"A, SAVE"N (la escritura llega a la DDR) y RUN"B:B desde la unidad B
            dsk_carga("disco.dsk", 0, nbyt);
            sz_a = nbyt; gen_a = 1; ctl_pon;
            wait (ddr.ctl[8][31:0] == 32'h3143_4446 && ddr.ctl[8][47:32] == 16'd1);
            $display("[disco] el PL ha visto el montaje de A; ready = %b", fdd_ready);
            if (fdd_ready != 2'b01) begin errs = errs + 1; $display("  MAL: ready tras el montaje"); end
            #(60.0e6);
            type_str("CAT"); key(40, 0);
            espera_texto("K free", 12000, okt);
            dump_text("tras CAT");
            if (!okt)                    begin errs = errs + 1; $display("  MAL: CAT no termina (no sale «K free»)"); end
            if (count_text(".BAS") != 2) begin errs = errs + 1; $display("  MAL: el CAT deberia dar dos ficheros .BAS (da %0d)", count_text(".BAS")); end
            if (!has_text("Drive A:"))   begin errs = errs + 1; $display("  MAL: falta «Drive A:» en el CAT"); end
            type_str("RUN\"A"); key(40, 0);
            espera_texto(texto, 15000, okt);
            dump_text("tras RUN\"A");
            if (!okt) begin errs = errs + 1; $display("  MAL: RUN\"A no ha ejecutado el programa del disco («%s»)", texto); end
            $display("[disco] escrituras de bloques a A hasta ahora: %0d", ddr.ctl[9][31:0]);
            nwr0 = ddr.ctl[9][31:0];
            decode_screen; nready = count_text("Ready");
            type_str("SAVE\"N"); key(40, 0);
            t_ms = 0;
            while (ddr.ctl[9][31:0] == nwr0 && t_ms < 15000) begin #(50.0e6); t_ms = t_ms + 50; end
            $display("[disco] SAVE: escrituras de bloques a A = %0d (rango lba %0d .. %0d) tras %0d ms", ddr.ctl[9][31:0], ddr.ctl[10][31:0], ddr.ctl[10][63:32], t_ms);
            if (ddr.ctl[9][31:0] == nwr0) begin errs = errs + 1; $display("  MAL: SAVE no ha escrito nada en el disco"); end
            t_ms = 0;                                                            // el AMSDOS escribe el fichero y el directorio; el «Ready» nuevo dice que ha acabado
            begin : fin_save
                forever begin
                    #(100.0e6); t_ms = t_ms + 100;
                    decode_screen;
                    if (count_text("Ready") > nready) disable fin_save;
                    if (t_ms >= 40000) disable fin_save;
                end
            end
            $display("[disco] SAVE acabado a los %0d ms de esperar; escrituras de bloques a A = %0d (rango lba %0d .. %0d)", t_ms, ddr.ctl[9][31:0], ddr.ctl[10][31:0], ddr.ctl[10][63:32]);
            #(300.0e6);
            decode_screen;
            dump_text("tras SAVE\"N");
            // el directorio en la DDR: busca N.BAS en los cuatro primeros sectores (pista 0, ids C1..C4 en orden fisico C1 C6 C2 C7 C3 C8 C4 C9 C5)
            nfound = 0;
            for (i = 0; i < 4; i = i + 1) begin
                case (i) 0: kk = 0; 1: kk = 2; 2: kk = 4; default: kk = 6; endcase                // posicion fisica del sector C(i+1)
                for (w = 0; w < 16; w = w + 1)
                    if (ddr_byte0(512 + kk * 512 + w * 32 + 1) == "N" && ddr_byte0(512 + kk * 512 + w * 32 + 2) == " " &&
                        ddr_byte0(512 + kk * 512 + w * 32 + 9) == "B" && ddr_byte0(512 + kk * 512 + w * 32 + 10) == "A" && ddr_byte0(512 + kk * 512 + w * 32 + 11) == "S")
                        nfound = nfound + 1;
            end
            $display("[disco] entradas «N       BAS» en el directorio de la DDR: %0d", nfound);
            if (nfound < 1) begin errs = errs + 1; $display("  MAL: el directorio de la DDR no tiene N.BAS"); end
            decode_screen; nready = count_text("K free");
            type_str("CAT"); key(40, 0);
            t_ms = 0;
            begin : fin_cat2
                forever begin
                    #(100.0e6); t_ms = t_ms + 100;
                    decode_screen;
                    if (count_text("K free") > nready) disable fin_cat2;
                    if (t_ms >= 20000) disable fin_cat2;
                end
            end
            #(100.0e6); decode_screen;
            dump_text("tras el segundo CAT");
            if (count_text(".BAS") < 3) begin errs = errs + 1; $display("  MAL: tras SAVE el CAT deberia dar al menos tres .BAS (da %0d)", count_text(".BAS")); end
            // la unidad B
            dsk_carga("disco2.dsk", 1, nbyt);
            sz_b = nbyt; gen_b = 1; ctl_pon;
            wait (ddr.ctl[8][63:48] == 16'd1);
            $display("[disco] el PL ha visto el montaje de B; ready = %b", fdd_ready);
            type_str("RUN\"B:B"); key(40, 0);
            espera_texto("UNIDAD B OK", 15000, okt);
            dump_text("tras RUN\"B:B");
            if (!okt) begin errs = errs + 1; $display("  MAL: RUN\"B:B no ha ejecutado el programa de la unidad B"); end
            end
        end
`endif        if (errs == 0) $display("TB_OK"); else $display("TB_FAIL (%0d)", errs);
        $finish;
    end
endmodule
