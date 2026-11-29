// tb_cpc.sv — banco del perfil CPC: cpc_machine + cpc_video con las ROM de verdad y el Z80 (T80pa) de verdad (xsim; lo lanza run_cpc.sh)
//
//   Prueba 1: arranque desde el reset hasta «Ready». Se sondea la memoria de video (se decodifican los caracteres con la
//             fuente de la ROM del OS) hasta que sale «Ready»; se exige el mensaje de arranque del 6128 («Amstrad 128K
//             Microcomputer», «BASIC 1.1», «Ready») en la memoria de video Y los mismos textos, pintados con la fuente, en la RAM
//             de cuadro de cpc_video (640 x 240 indices de color). Vuelca la RAM de cuadro a frame1.txt.
//   Prueba 3: el barrido de cpc_video se captura con la logica de msx2hdmi_v9968 (copia de la de tb_zx.sv): 307.200 puntos con
//             imagen por cuadro, 153.600 capturados, y lo capturado coincide con la RAM de cuadro y la paleta.
//   Prueba 2: teclea por la matriz (bitmap HID simulado) MODE 2, ?"HOLA" (el ? es PRINT) y SOUND 1,200,20: el modo de video cambia (en el
//             Gate Array y en la RAM de cuadro: hola en 80 columnas), el AY recibe los registros (periodo 200 en el canal A,
//             volumen) y el audio se mueve. Vuelca la RAM de cuadro a frame2.txt.
// Plusargs: +TMAX=n (tope de ms de maquina para llegar a Ready, 4000), +SLOW (clk86 encendido desde el principio), +BOOTONLY (termina tras la prueba 1),
//           +DBG=n (estado interno del CRTC y del Gate Array cada n ms). `WITH_AMSDOS (win.vh, run_cpc.sh --amsdos) pone la ROM del AMSDOS
`timescale 1ns/1ps
`include "win.vh"
module tb_cpc;
    reg clk = 1'b0;    always #9.259 clk = ~clk;         // 54 MHz
    reg clk86 = 1'b0, clk86_on = 1'b0;                   // 85,909 MHz; apagado hasta que hace falta (la simulacion va mucho mas deprisa)
    always #5.820 if (clk86_on) clk86 = ~clk86;
    reg ce = 1'b0;     always @(posedge clk86) ce <= ~ce;

    reg         reset_n = 1'b0, rst86_n = 1'b0;
    reg         freeze = 1'b0;
    reg  [127:0] kbd = 128'd0;
    wire        ce16, hsy, vsy, t_motor;
    wire [1:0]  gr, gg, gb;
    wire [15:0] au_l, au_r;
    wire [31:0] tel_a, tel_b;
    wire [5:0]  r, g, b;
    wire        hs, vs, blank;
    wire [9:0]  v_lines;
    wire [15:0] v_cols;

    cpc_machine #(.ROM_OS("os6128.hex"), .ROM_BASIC("basic11.hex"), .ROM_AMSDOS("amsdos.hex"), .WITH_AMSDOS(`WITH_AMSDOS)) dut (
        .clk(clk), .reset_n(reset_n), .freeze(freeze), .kbd(kbd), .joy1(16'd0), .joy2(16'd0),
        .tape_in(1'b1), .tape_play(1'b0), .tape_motor(t_motor),
        .ce16(ce16), .hsync(hsy), .vsync(vsy), .ga_r(gr), .ga_g(gg), .ga_b(gb),
        .audio_l(au_l), .audio_r(au_r), .tel_a(tel_a), .tel_b(tel_b),
        .sd_lba(), .sd_rd(), .sd_wr(), .sd_ack(1'b0), .sd_buff_addr(9'd0), .sd_buff_dout(8'd0), .sd_buff_din(), .sd_buff_wr(1'b0), .img_mounted(2'b00), .img_size(32'd0), .img_wp(1'b0), .fdd_ready(2'b00), .fdd_motor()
    );
    cpc_video #(.XOFF(`XOFF), .YOFF(`YOFF)) vid (
        .clk_w(clk), .ce16(ce16), .hs_in(hsy), .vs_in(vsy), .r_in(gr), .g_in(gg), .b_in(gb),
        .clk_r(clk86), .resetn_r(rst86_n), .ce(ce),
        .r(r), .g(g), .b(b), .hs(hs), .vs(vs), .blank(blank), .lines_o(v_lines), .cols_o(v_cols)
    );

    // ------------------------------------------------------------------ la captura de msx2hdmi_v9968 (copia de su logica)
    reg        hs_q = 0, hs_qq = 0, vs_q = 0, vs_qq = 0, blank_q = 1;
    reg [5:0]  r_q = 0, g_q = 0, b_q = 0;
    always @(posedge clk86) if (ce) begin
        hs_q <= hs; hs_qq <= hs_q; vs_q <= vs; vs_qq <= vs_q; blank_q <= blank;
        r_q <= r; g_q <= g; b_q <= b;
    end
    wire hs_lead = hs_q & ~hs_qq;
    wire vs_lead = vs_q & ~vs_qq;
    reg [9:0] out_line = 0, x_cnt = 10'h3FF, y0 = 0;
    reg       y0_valid = 0, frame_started = 0;
    integer   n_frames = 0, n_cap = 0, n_cap_last = 0, n_act = 0, n_act_last = 0;
    reg [17:0] cap [0:240*640-1];
    wire [9:0] y0_eff = y0_valid ? y0 : out_line;
    wire [9:0] rel    = out_line - y0_eff;
    wire [8:0] n_nat  = rel[9:1];
    wire cap_ok = frame_started && !blank_q && ~rel[0] && (n_nat < 240) && (x_cnt < 640);
    always @(posedge clk86) if (ce) begin
        if (hs_lead) x_cnt <= 10'd0;
        else if (!blank_q && x_cnt != 10'h3FF) x_cnt <= x_cnt + 10'd1;
        if (vs_lead) begin
            out_line <= 10'd0; y0_valid <= 1'b0; frame_started <= 1'b1;
            n_frames <= n_frames + 1; n_cap_last <= n_cap; n_cap <= 0; n_act_last <= n_act; n_act <= 0;
        end else if (hs_lead) out_line <= out_line + 10'd1;
        if (!vs_lead && frame_started && !blank_q && !y0_valid) begin y0 <= out_line; y0_valid <= 1'b1; end
        if (!blank_q && !vs_lead) n_act <= n_act + 1;
        if (cap_ok) begin
            cap[n_nat * 640 + x_cnt] <= {r_q, g_q, b_q};
            if (!vs_lead) n_cap <= n_cap + 1;
        end
    end

    // ------------------------------------------------------------------ lectura de la maquina (memoria de video, fuente, RAM de cuadro)
    reg [7:0] txt [0:24][0:79];                 // texto decodificado de la memoria de video
    integer   tcols;
    function automatic [7:0] vbyte(input [15:0] a);          // byte de la RAM base (la que ve el CRTC)
        reg [15:0] w;
        begin w = dut.ram[a[15:1]]; vbyte = a[0] ? w[15:8] : w[7:0]; end
    endfunction
    function automatic [7:0] font(input [7:0] c, input integer l);    // fuente del OS en la ROM baja (3800h + 8 * codigo)
        font = dut.rom[16'h3800 + c * 8 + l];
    endfunction
    function automatic [1:0] vmode();
        vmode = {dut.mb.GateArray.mode1, dut.mb.GateArray.mode0};
    endfunction
    // decodifica la pantalla de texto (modos 1 y 2, tinta = lápiz 1, papel = lápiz 0) a txt[][]; '?' = no es un caracter de la ROM
    task automatic decode_screen;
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
                                // modo 1, lapiz 1 y 0: cada byte son 4 puntos; el bit alto de cada punto debe ser 0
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
                                    ch = (k < 127 || k == 164) ? k[7:0] : "?";       // el 164 es el (c); el resto, graficos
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
    function automatic integer has_text(input string s);     // 1 si alguna fila de la pantalla de texto contiene s
        integer r, i, j;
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

    // busca s (fuente de la ROM) pintado en la RAM de cuadro de cpc_video: cada punto de la fuente ocupa sx columnas; tinta = indice
    // 24 (amarillo brillante, lapiz 1 por defecto), papel = indice 1 (azul, lapiz 0). Devuelve 1 y la posicion si lo encuentra.
    integer fnd_x, fnd_y;
    function automatic integer find_fb(input string s, input integer sx);
        integer x0, y0_, i, l, p, ok, ch;
        reg [7:0] gl;
        reg [4:0] px;
        begin
            find_fb = 0;
            for (y0_ = 0; y0_ <= 240 - 8 && !find_fb; y0_ = y0_ + 1)
                for (x0 = 0; x0 <= 640 - s.len() * 8 * sx && !find_fb; x0 = x0 + 1) begin
                    ok = 1;
                    for (i = 0; i < s.len() && ok; i = i + 1) begin
                        ch = s.getc(i);
                        for (l = 0; l < 8 && ok; l = l + 1) begin
                            gl = font(ch[7:0], l);
                            for (p = 0; p < 8 && ok; p = p + 1) begin
                                px = vid.fb[(y0_ + l) * 640 + x0 + (i * 8 + p) * sx];
                                if (px !== (gl[7 - p] ? 5'd24 : 5'd1)) ok = 0;
                            end
                        end
                    end
                    if (ok) begin find_fb = 1; fnd_x = x0; fnd_y = y0_; end
                end
        end
    endfunction

    task dump_fb(input string fname);
        integer fd, yy, xx;
        reg [4:0] px;
        begin
            fd = $fopen(fname, "w");
            for (yy = 0; yy < 240; yy = yy + 1) begin
                for (xx = 0; xx < 640; xx = xx + 1) begin px = vid.fb[yy * 640 + xx]; $fwrite(fd, "%02x", px); end
                $fwrite(fd, "\n");
            end
            $fclose(fd);
        end
    endtask

    // ------------------------------------------------------------------ teclado
    task key(input integer u, input integer m);                      // usage HID u, con el modificador m (0 = ninguno)
        begin
            kbd[u] = 1'b1; if (m != 0) kbd[m] = 1'b1;
            #(50.0e6);                                                   // el firmware explora el teclado cada 20 ms y pide dos lecturas iguales
            kbd = 128'd0;
            #(40.0e6);
        end
    endtask
    task type_str(input string s);                                    // letras, cifras, espacio, coma y punto en mayusculas
        integer i, ch;
        begin
            for (i = 0; i < s.len(); i = i + 1) begin
                ch = s.getc(i);
                if (ch >= "A" && ch <= "Z")      key(4 + ch - "A", 0);
                else if (ch >= "1" && ch <= "9") key(30 + ch - "1", 0);
                else if (ch == "0")              key(39, 0);
                else if (ch == " ")              key(44, 0);
                else if (ch == ",")              key(54, 0);
                else if (ch == "\"")             key(31, 105);       // MAYUS + 2
                else if (ch == "?")              key(56, 105);       // MAYUS + / (el ? de la tecla de la barra)
                else if (ch == ":")              key(52, 0);         // la tecla : del CPC esta donde la '  del PC
                else $display("  (type_str: caracter sin tecla: %0d)", ch);
            end
        end
    endtask

    // depuracion (+DBG=n: una linea cada n ms de maquina con el estado interno del CRTC y del Gate Array)
    integer dbg_n = 0, dbg_c = 0;
    integer n_cvs = 0, n_gvs = 0, n_ghs = 0, n_chs = 0;
    reg cvs_d = 0, gvs_d = 0, ghs_d = 0, chs_d = 0;
    initial if ($value$plusargs("DBG=%d", dbg_n) && dbg_n > 0) forever begin
        #(dbg_n * 1.0e6);
        $display("[dbg] %0t PC=%04x S=%b crtc: hs=%b vs=%b de=%b MA=%04x RA=%0d R0=%0d R1=%0d R2=%0d R3=%02x R4=%0d R6=%0d R7=%0d R9=%0d | ga: hsO=%b vsO=%b INT=%b mode=%b ce16/ms=%0d frames=%0d | flancos: crtc hs %0d vs %0d, ga hs %0d vs %0d | row=%0d line=%0d adj=%b R5=%0d R8=%0d VSr=%b",
                 $time, tel_a[31:16], dut.mb.GateArray.S, dut.mb.crtc_hs, dut.mb.crtc_vs, dut.mb.crtc_de, dut.mb.MA, dut.mb.RA,
                 dut.mb.CRTC.R0_h_total, dut.mb.CRTC.R1_h_displayed, dut.mb.CRTC.R2_h_sync_pos, {dut.mb.CRTC.R3_v_sync_width, dut.mb.CRTC.R3_h_sync_width},
                 dut.mb.CRTC.R4_v_total, dut.mb.CRTC.R6_v_displayed, dut.mb.CRTC.R7_v_sync_pos, dut.mb.CRTC.R9_v_max_line,
                 dut.mb.hsync_ga, dut.mb.vsync_ga, dut.mb.INT_n, vmode(), dbg_c, tel_b[7:0], n_chs, n_cvs, n_ghs, n_gvs, dut.mb.CRTC.row, dut.mb.CRTC.line, dut.mb.CRTC.in_adj, dut.mb.CRTC.R5_v_total_adj, {dut.mb.CRTC.R8_skew, dut.mb.CRTC.R8_interlace}, dut.mb.CRTC.VSYNC_r);
        dbg_c = 0;
    end
    always @(posedge clk) if (dbg_n > 0 && dut.mb.cclk_en_n && dut.mb.CRTC.line_new && dut.mb.CRTC.row >= 28 && dut.mb.CRTC.row <= 31 && $time > 12.0e6 && $time < 45.0e6)
        $display("  [crtc] %0t row=%0d line=%0d row_next=%0d R7=%0d line_last=%b row_new=%b VSr=%b VS=%b", $time, dut.mb.CRTC.row, dut.mb.CRTC.line, dut.mb.CRTC.row_next,
                 dut.mb.CRTC.R7_v_sync_pos, dut.mb.CRTC.line_last, dut.mb.CRTC.row_new, dut.mb.CRTC.VSYNC_r, dut.mb.CRTC.VSYNC);
    always @(posedge clk) begin
        if (ce16) dbg_c = dbg_c + 1;
        cvs_d <= dut.mb.crtc_vs; gvs_d <= dut.mb.vsync_ga; ghs_d <= dut.mb.hsync_ga; chs_d <= dut.mb.crtc_hs;
        if (dut.mb.crtc_vs && !cvs_d) n_cvs = n_cvs + 1;
        if (dut.mb.vsync_ga && !gvs_d) n_gvs = n_gvs + 1;
        if (dut.mb.hsync_ga && !ghs_d) n_ghs = n_ghs + 1;
        if (dut.mb.crtc_hs && !chs_d) n_chs = n_chs + 1;
    end

    // ------------------------------------------------------------------ guion
    integer errs = 0, ms_max, t_ms, i, w, nwr0, nwr1, fd;
    integer nbad, nchk, ax, ay;
    reg [4:0] px5;
    reg [17:0] want;
    integer au_min, au_max, au_n;
    reg  au_on;
    initial begin
        if (!$value$plusargs("TMAX=%d", ms_max)) ms_max = 4000;
        $display("[cfg] tope de arranque %0d ms, XOFF=%0d YOFF=%0d", ms_max, `XOFF, `YOFF);
        if ($test$plusargs("SLOW")) clk86_on = 1'b1;
        #500 reset_n = 1'b1; rst86_n = 1'b1;

        // ---------------- prueba 1: arranque hasta Ready
        t_ms = 0;
        begin : espera
            forever begin
                #(20.0e6); t_ms = t_ms + 20;
                decode_screen;
                if (t_ms % 100 == 0) $display("[progreso] %0d ms: PC = %04x, modo %0d, cuadros %0d, lineas %0d, ce16/linea %0d", t_ms, tel_a[31:16], vmode(), tel_b[7:0], v_lines, v_cols);
                if (has_text("Ready")) disable espera;
                if (t_ms >= ms_max) disable espera;
            end
        end
        if (!has_text("Ready")) begin
            $display("  MAL: no sale Ready en %0d ms", t_ms);
            dump_text("sin Ready");
            dump_fb("frame1.txt");
            $display("TB_FAIL (arranque)");
            $finish;
        end
        $display("[arranque] %0d ms de maquina; PC = %04x, modo %0d, cuadros = %0d, escrituras al AY = %0d", t_ms, tel_a[31:16], tel_a[11:10], tel_b[7:0], tel_b[31:24]);
        #(100.0e6);                                               // unos cuadros mas (parpadeo del cursor y demas)
        decode_screen;
        dump_text("tras el arranque");
        if (!has_text("Amstrad 128K Microcomputer")) begin errs = errs + 1; $display("  MAL: falta 'Amstrad 128K Microcomputer' en la memoria de video"); end
        if (!has_text("BASIC 1.1"))                  begin errs = errs + 1; $display("  MAL: falta 'BASIC 1.1' en la memoria de video"); end
        if (!has_text("Ready"))                      begin errs = errs + 1; $display("  MAL: falta 'Ready' en la memoria de video"); end
        if (vmode() != 2'd1)                         begin errs = errs + 1; $display("  MAL: el modo de video al arrancar deberia ser el 1"); end
        // lo mismo en la RAM de cuadro (640 x 240): modo 1 = dos columnas por punto
        $display("[cuadro] lineas por cuadro %0d (312), ce16 por linea %0d (1024)", v_lines, v_cols);
        if (find_fb("Amstrad 128K Microcomputer", 2)) $display("[cuadro] 'Amstrad 128K Microcomputer' en la RAM de cuadro, esquina (%0d, %0d)", fnd_x, fnd_y);
        else begin errs = errs + 1; $display("  MAL: 'Amstrad 128K Microcomputer' no esta en la RAM de cuadro"); end
        if (find_fb("BASIC 1.1", 2)) $display("[cuadro] 'BASIC 1.1' en la RAM de cuadro, esquina (%0d, %0d)", fnd_x, fnd_y);
        else begin errs = errs + 1; $display("  MAL: 'BASIC 1.1' no esta en la RAM de cuadro"); end
        if (find_fb("Ready", 2)) $display("[cuadro] 'Ready' en la RAM de cuadro, esquina (%0d, %0d)", fnd_x, fnd_y);
        else begin errs = errs + 1; $display("  MAL: 'Ready' no esta en la RAM de cuadro"); end
        if (v_lines < 300 || v_lines > 330) begin errs = errs + 1; $display("  MAL: lineas por cuadro"); end
        if (v_cols != 1024)                 begin errs = errs + 1; $display("  MAL: ce16 por linea"); end
        dump_fb("frame1.txt");
        if ($test$plusargs("BOOTONLY")) begin
            if (errs == 0) $display("TB_OK (solo arranque)"); else $display("TB_FAIL (%0d)", errs);
            $finish;
        end

        // ---------------- prueba 3: el barrido de cpc_video hacia el puente HDMI
        clk86_on = 1'b1;
        #(70.0e6);                                                // tres cuadros de salida (15,4 ms cada uno) y los de la maquina
        $display("[barrido] %0d cuadros de salida; ultimo completo: %0d puntos con imagen (307200), %0d capturados (153600), y0 = %0d",
                 n_frames, n_act_last, n_cap_last, y0);
        if (n_frames < 2)            begin errs = errs + 1; $display("  MAL: cuadros de salida"); end
        if (n_act_last != 640*480)   begin errs = errs + 1; $display("  MAL: puntos con imagen"); end
        if (n_cap_last != 640*240)   begin errs = errs + 1; $display("  MAL: puntos capturados"); end
        // lo capturado frente a la RAM de cuadro y la paleta: filas del texto del arranque (el cursor parpadea abajo)
        nbad = 0; nchk = 0;
        for (ay = 22; ay < 120; ay = ay + 1)
            for (ax = 0; ax < 640; ax = ax + 7) begin
                px5 = vid.fb[ay * 640 + ax];
                want = vid.palf(px5);
                nchk = nchk + 1;
                if (cap[ay * 640 + ax] !== want) begin
                    nbad = nbad + 1;
                    if (nbad < 6) $display("  MAL: captura (%0d,%0d) = %h, cuadro %0d -> %h", ax, ay, cap[ay * 640 + ax], px5, want);
                end
            end
        $display("[barrido] %0d puntos comparados con la RAM de cuadro y la paleta, %0d distintos", nchk, nbad);
        if (nbad != 0) errs = errs + 1;
        clk86_on = 1'b0;

        // ---------------- prueba 2: teclado, cambio de modo y sonido
        nwr0 = tel_b[31:24];
        type_str("MODE 2");
        key(40, 0);                                               // Intro
        #(60.0e6);
        decode_screen;
        $display("[teclado] tras MODE 2: modo de video %0d", vmode());
        if (vmode() != 2'd2) begin errs = errs + 1; $display("  MAL: el modo de video no ha cambiado a 2"); end
        if (!has_text("Ready")) begin errs = errs + 1; $display("  MAL: falta Ready tras MODE 2"); end
        type_str("?\"HOLA\"");           // el CPC escribe en minusculas (sin Mayus ni Bloq Mayus): la pantalla debe mostrar ?"hola" y hola
        key(40, 0);
        #(60.0e6);
        decode_screen;
        dump_text("tras ?\"hola\"");
        if (!has_text("?\"hola\"")) begin errs = errs + 1; $display("  MAL: la linea tecleada no esta en la pantalla"); end
        if (!has_text("hola"))           begin errs = errs + 1; $display("  MAL: falta hola"); end
        // SOUND 1,200,20 y el audio mientras suena
        au_min = 32767; au_max = -32768; au_n = 0;
        type_str("SOUND 1,200,20");
        kbd[40] = 1'b1;
        #(90.0e6);
        kbd = 128'd0;
        fork
            begin : mide_audio
                forever begin @(posedge clk); if (!($isunknown(au_l))) begin if ($signed(au_l) < au_min) au_min = $signed(au_l); if ($signed(au_l) > au_max) au_max = $signed(au_l); end au_n = au_n + 1; end
            end
        join_none
        #(120.0e6);
        disable mide_audio;
        $display("[sonido] AY: R0 = %02x R1 = %02x (periodo 200 = 00C8), R7 = %02x, R8 = %02x; escrituras al AY %0d -> %0d; audio_l %0d .. %0d",
                 dut.mb.PSG.ymreg[0], dut.mb.PSG.ymreg[1], dut.mb.PSG.ymreg[7], dut.mb.PSG.ymreg[8], nwr0, tel_b[31:24], au_min, au_max);
        if (dut.mb.PSG.ymreg[0] !== 8'hC8 || dut.mb.PSG.ymreg[1] !== 8'h00) begin errs = errs + 1; $display("  MAL: el periodo del AY no es 200"); end
        if (tel_b[31:24] == nwr0[7:0]) begin errs = errs + 1; $display("  MAL: el AY no ha recibido escrituras"); end
        if (au_max - au_min < 500) begin errs = errs + 1; $display("  MAL: el audio no se mueve"); end
        // el cambio de modo en la RAM de cuadro: hola en 80 columnas (una columna por punto)
        #(60.0e6);
        decode_screen;
        dump_text("tras sound 1,200,20");
        if (find_fb("hola", 1)) $display("[cuadro] 'hola' (modo 2) en la RAM de cuadro, esquina (%0d, %0d)", fnd_x, fnd_y);
        else begin errs = errs + 1; $display("  MAL: 'hola' no esta en la RAM de cuadro en modo 2"); end
        if (find_fb("Ready", 1)) $display("[cuadro] 'Ready' (modo 2) en la RAM de cuadro, esquina (%0d, %0d)", fnd_x, fnd_y);
        else begin errs = errs + 1; $display("  MAL: 'Ready' no esta en la RAM de cuadro en modo 2"); end
        dump_fb("frame2.txt");
        $display("[tel] PC = %04x, modo = %0d, cuadros = %0d, escrituras al AY = %0d", tel_a[31:16], tel_a[11:10], tel_b[7:0], tel_b[31:24]);
        if (errs == 0) $display("TB_OK"); else $display("TB_FAIL (%0d)", errs);
        $finish;
    end
endmodule
