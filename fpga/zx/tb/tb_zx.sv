// tb_zx.sv — banco del perfil ZX: zx_spectrum + zx_video con el G80a de verdad (xsim; lo lanza run_zx.sh)
//
// Sin +REAL: una ROM de prueba (run_zx.sh la escribe) que pone el borde, llena la pantalla de AAh con el atributo 47h,
// deja marcas en la RAM, lee el teclado y cuenta interrupciones. Se comprueba la RAM, la RAM de cuadro y que el barrido
// de zx_video se captura como lo captura msx2hdmi_v9968 (misma logica de x_cnt / out_line / y0).
// Con +REAL: las ROM de verdad. Se deja correr +MS milisegundos de maquina y se vuelca la RAM de cuadro a frame.txt
// (240 lineas de 320 digitos hex {brillo,G,R,B}). Con +TAPLEN=n ademas se teclea LOAD "" (48K) o Intro (128K) y se
// reproduce la cinta de tape.hex (el contenido de un .TAP, un byte por linea) como bloques de velocidad normal.
//   +MS=n      milisegundos de MAQUINA (se dividen entre +TURBO)        +TURBO=k   1..7 (por defecto 7): la velocidad que se
//   +M128      la maquina es un 128K                                               FUERZA en el arranque y el tecleo (dut.tk)
//   +BOOT=n    ms de maquina antes de teclear                           +TLOAD=k   turbo de carga que se le da a la maquina (6)
// La cinta del banco es un modelo del reproductor del buzon: avanza `speed` ciclos de cinta por ciclo de 54 MHz y solo
// mientras la maquina la lee (tape_run), igual que dbg_mailbox_axi con PERFIL_ZX.
`timescale 1ns/1ps
module tb_zx;
    reg clk = 1'b0;    always #9.259 clk = ~clk;         // 54 MHz
    reg clk86 = 1'b0, clk86_on = 1'b1;                   // 85,909 MHz; con cinta se para (el barrido no hace falta y la
    always #5.820 if (clk86_on) clk86 = ~clk86;          // simulacion va bastante mas deprisa)
    reg ce = 1'b0;     always @(posedge clk86) ce <= ~ce;

    reg         reset_n = 1'b0, rst86_n = 1'b0;
    reg         m128 = 1'b0;
    reg  [2:0]  turbo = 3'd7;
    reg         freeze = 1'b0;
    reg  [127:0] kbd = 128'd0;
    reg         tape_in = 1'b1, tape_play = 1'b0;
    wire        v_we, v_fr;
    wire [8:0]  v_x;
    wire [7:0]  v_y;
    wire [3:0]  v_c;
    wire [15:0] au_l, au_r;
    wire        t_run;
    wire [2:0]  spd;
    wire [31:0] tel_a, tel_b;
    wire [5:0]  r, g, b;
    wire        hs, vs, blank;

    zx_spectrum #(.ROM48("zx48.hex"), .ROM128_0("zx128_0.hex"), .ROM128_1("zx128_1.hex")) dut (
        .clk(clk), .reset_n(reset_n), .model_128(m128), .turbo(turbo), .freeze(freeze),
        .kbd(kbd), .joy1(16'd0), .joy2(16'd0), .tape_in(tape_in), .tape_play(tape_play), .tape_run(t_run), .speed(spd),
        .vid_we(v_we), .vid_x(v_x), .vid_y(v_y), .vid_c(v_c), .vid_frame(v_fr),
        .audio_l(au_l), .audio_r(au_r), .tel_a(tel_a), .tel_b(tel_b)
    );
    zx_video vid (
        .clk_w(clk), .we(v_we), .x(v_x), .y(v_y), .c(v_c), .frame(v_fr),
        .clk_r(clk86), .resetn_r(rst86_n), .ce(ce),
        .r(r), .g(g), .b(b), .hs(hs), .vs(vs), .blank(blank)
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

    // ------------------------------------------------------------------ cinta y teclado
    real    mms;                              // ns por milisegundo de maquina con la velocidad forzada
    integer t_cyc = 0, t_run_cyc = 0, t_fast_cyc = 0;      // ciclos de 54 MHz de la fase de cinta: total, con motor, con turbo
    reg [7:0] tapmem [0:65535];
    integer taplen = 0, tappos = 0, blen = 0, boot_ms = 0, pilot_n = 0;
    // El motor es de la maquina: cuando el programa ya esta cargado deja de leer y la cinta se queda parada donde este (la
    // pausa final no se consume nunca). El banco lo da por «cinta parada» si el motor lleva t_idle_max ciclos seguidos
    // sin andar (0,5 s de pared; el LD-WAIT de la ROM, 1 s de maquina, son 0,17 s con el turbo x6) y sigue con el guion.
    integer t_idle = 0, t_idle_max = 27000000, n_blk = 0, blk_done = 0, stall_blk = 0;
    reg     t_stall = 1'b0;
    integer pfd;
    task prog(input string que);                                     // una linea en progreso.txt (se vacia al momento)
        begin
            $fdisplay(pfd, "%8.1f ms  %-12s PC=%04x LD-BYTES=%0d leyendo=%b armada=%b turbo=%b | cinta: byte %0d de %0d, bloques %0d, %0d ms",
                      $realtime / 1.0e6, que, tel_a[31:16], tel_b[31:24], tel_a[7], tel_a[6], tel_a[5], tappos, taplen, blk_done, t_cyc / 54000);
            $fflush(pfd);
        end
    endtask
    task wait_cyc(input integer c);                                  // c ciclos de cinta (54 MHz a velocidad real)
        integer rem;
        begin
            rem = c;
            while (rem > 0 && !t_stall) begin
                @(posedge clk);
                t_cyc = t_cyc + 1;
                if (t_run) begin
                    rem = rem - spd; t_run_cyc = t_run_cyc + 1; if (spd > 1) t_fast_cyc = t_fast_cyc + 1; t_idle = 0;
                end else begin
                    t_idle = t_idle + 1;
                    if (t_idle >= t_idle_max) begin t_stall = 1'b1; stall_blk = blk_done; prog("PARADA"); end
                end
            end
        end
    endtask
    task pulse(input integer t); begin tape_in = ~tape_in; wait_cyc((t * 108 + 3) / 7); end endtask
    task tape_block(input integer first, input integer n);
        integer i, j, np;
        reg [7:0] bb;
        begin
            np = (tapmem[first] < 8'h80) ? 8063 : 3223;
            if (pilot_n != 0) np = pilot_n;                             // +PILOT=n: piloto mas corto, para simulaciones rapidas
            for (i = 0; i < np; i = i + 1) pulse(2168);
            pulse(667); pulse(735);
            for (i = 0; i < n; i = i + 1) begin
                bb = tapmem[first + i];
                for (j = 7; j >= 0; j = j - 1) begin
                    if (bb[j]) begin pulse(1710); pulse(1710); end
                    else       begin pulse(855);  pulse(855);  end
                end
            end
            blk_done = blk_done + 1;
            prog("datos fuera");
            pulse(3500); tape_in = 1'b0; wait_cyc(999 * 54000);       // pausa de 1 s
        end
    endtask
    task key(input integer u, input integer m);                      // usage HID u, con el modificador m (0 = ninguno)
        begin
            kbd[u] = 1'b1; if (m != 0) kbd[m] = 1'b1;
            #(120.0 * mms);
            kbd = 128'd0;
            #(120.0 * mms);
        end
    endtask

    // ------------------------------------------------------------------ guion
    integer ms, k, kl, i, fd, errs, yy, xx;
    reg     run_pronto;
    reg [3:0] px;
    initial begin
        if (!$value$plusargs("MS=%d", ms)) ms = 200;
        if (!$value$plusargs("TURBO=%d", k)) k = 7;
        if (!$value$plusargs("TAPLEN=%d", taplen)) taplen = 0;
        if (!$value$plusargs("BOOT=%d", boot_ms)) boot_ms = 2500;
        if (!$value$plusargs("TLOAD=%d", kl)) kl = 6;
        if (!$value$plusargs("PILOT=%d", pilot_n)) pilot_n = 0;
        turbo = kl[2:0];
        m128  = $test$plusargs("M128");
        mms   = 1.0e6 / k;
        force dut.tk = k[2:0];                                          // arranque y tecleo a toda velocidad
        errs  = 0;
        #500 reset_n = 1'b1; rst86_n = 1'b1;

        if ($test$plusargs("REAL")) begin
            if (taplen > 0) begin
                $readmemh("tape.hex", tapmem);
                clk86_on = 1'b0;
                pfd = $fopen("progreso.txt", "w");
                fork forever begin #(50.0e6); prog("latido"); end join_none      // cada 50 ms de simulacion
                for (tappos = 0; tappos + 2 <= taplen; tappos = tappos + 2 + tapmem[tappos] + (tapmem[tappos + 1] << 8)) n_blk = n_blk + 1;
                #(boot_ms * mms);
                prog("arrancado");
                if (m128) key(40, 0);                                   // 128K: Intro sobre "Tape Loader"
                else begin key(13, 0); key(19, 104); key(19, 104); key(40, 0); end    // J, SYM+P, SYM+P, Intro: LOAD ""
                #(300.0 * mms);
                prog("tecleado");
                release dut.tk;                                         // desde aqui la maquina decide: turbo solo mientras lee la cinta
                tape_play = 1'b1; tape_in = 1'b0;
                tappos = 0;
                while (tappos + 2 <= taplen) begin
                    blen = tapmem[tappos] + (tapmem[tappos + 1] << 8);
                    prog("bloque");
                    tape_block(tappos + 2, blen);
                    tappos = tappos + 2 + blen;
                end
                prog("fin de cinta");
                $display("[cinta] fin; LD-BYTES %0d veces, PC = %04x; %0d ms de pared de maquina, motor el %0d %%, con turbo el %0d %% del motor",
                         tel_b[31:24], tel_a[31:16], t_cyc / 54000, (t_run_cyc * 100.0) / t_cyc, (t_fast_cyc * 100.0) / (t_run_cyc + 1));
                $display("[cinta] %0d bloques; la maquina dejo de leer = %b, con %0d bloques fuera", n_blk, t_stall, stall_blk);
                if (tel_b[31:24] < n_blk) begin errs = errs + 1; $display("  MAL: la ROM no ha entrado en LD-BYTES una vez por bloque"); end
                if (t_stall && stall_blk < n_blk) begin errs = errs + 1; $display("  MAL: la maquina dejo de leer con la cinta a medias"); end
                tape_play = 1'b0; tape_in = 1'b1;
                force dut.tk = k[2:0];
            end
            #(ms * mms);
            fd = $fopen("frame.txt", "w");
            for (yy = 0; yy < 240; yy = yy + 1) begin
                for (xx = 0; xx < 320; xx = xx + 1) begin px = vid.fb[yy * 320 + xx]; $fwrite(fd, "%h", px); end
                $fwrite(fd, "\n");
            end
            $fclose(fd);
            $display("[real] PC = %04x, 7FFD = %02x, FE = %02x, cuadros = %0d, LD-BYTES = %0d, cuadros de salida = %0d",
                     tel_a[31:16], tel_a[15:8], tel_a[4:0], tel_b[7:0], tel_b[31:24], n_frames);
            if (taplen > 0) begin prog("fin"); $fclose(pfd); end
            if (errs == 0) $display("TB_OK"); else $display("TB_FAIL (%0d)", errs);
            $finish;
        end

        // ---- ROM de prueba ----
        #(150.0 * mms);                 // la pantalla ya esta llena y aun no ha empezado a leer la cinta
        run_pronto = t_run;
        #((ms - 150) * mms);
        $display("[ram] 4000h = %02x, 57FFh = %02x, 5800h = %02x, 5AFFh = %02x", dut.ram[5*16384], dut.ram[5*16384 + 16'h17FF],
                 dut.ram[5*16384 + 16'h1800], dut.ram[5*16384 + 16'h1AFF]);
        if (dut.ram[5*16384] !== 8'hAA || dut.ram[5*16384 + 16'h17FF] !== 8'hAA) begin errs = errs + 1; $display("  MAL: imagen"); end
        if (dut.ram[5*16384 + 16'h1800] !== 8'h47 || dut.ram[5*16384 + 16'h1AFF] !== 8'h47) begin errs = errs + 1; $display("  MAL: atributos"); end
        $display("[ram] C000h = %02x (01), C001h = %02x (teclado: BF), C002h = %0d interrupciones", dut.ram[0], dut.ram[1], dut.ram[2]);
        if (dut.ram[0] !== 8'h01) begin errs = errs + 1; $display("  MAL: C000h"); end
        if (dut.ram[1] !== 8'hBF) begin errs = errs + 1; $display("  MAL: lectura de FEh"); end
        if (dut.ram[2] < 8'd2)    begin errs = errs + 1; $display("  MAL: interrupciones"); end
        $display("[cuadro] (32,24) = %h (f), (33,24) = %h (8), (287,215) = %h (8), (0,0) = %h, (319,239) = %h",
                 vid.fb[24*320 + 32], vid.fb[24*320 + 33], vid.fb[215*320 + 287], vid.fb[0], vid.fb[239*320 + 319]);
        if (vid.fb[24*320 + 32] !== 4'hF || vid.fb[24*320 + 33] !== 4'h8 || vid.fb[215*320 + 286] !== 4'hF ||
            vid.fb[215*320 + 287] !== 4'h8) begin errs = errs + 1; $display("  MAL: puntos de la pantalla"); end
        if (vid.fb[24*320 + 31][3] !== 1'b0 || vid.fb[24*320 + 288][3] !== 1'b0) begin errs = errs + 1; $display("  MAL: borde junto a la pantalla"); end
        $display("[barrido] %0d cuadros de salida; ultimo completo: %0d puntos con imagen (307200), %0d capturados (153600), y0 = %0d",
                 n_frames, n_act_last, n_cap_last, y0);
        if (n_frames < 2)            begin errs = errs + 1; $display("  MAL: cuadros de salida"); end
        if (n_act_last != 640*480)   begin errs = errs + 1; $display("  MAL: puntos con imagen"); end
        if (n_cap_last != 640*240)   begin errs = errs + 1; $display("  MAL: puntos capturados"); end
        // la captura frente a la RAM de cuadro, en la zona de pantalla (no cambia): columna 2x y 2x+1 = punto x
        for (yy = 24; yy < 216; yy = yy + 37)
            for (xx = 32; xx < 288; xx = xx + 5) begin
                px = vid.fb[yy * 320 + xx];
                if (cap[yy * 640 + 2 * xx] !== (px[0] ? 18'h3FFFF : 18'h00000) || cap[yy * 640 + 2 * xx + 1] !== cap[yy * 640 + 2 * xx]) begin
                    errs = errs + 1;
                    if (errs < 12) $display("  MAL: captura (%0d,%0d) = %h, cuadro %h", xx, yy, cap[yy * 640 + 2 * xx], px);
                end
            end
        $display("[tel] PC = %04x, FE = %02x, cuadros = %0d, lecturas de FEh/cuadro = %0d", tel_a[31:16], tel_a[4:0], tel_b[7:0], tel_b[23:8]);
        $display("[motor] leyendo = %b, armada = %b, tape_run = %b (1 1 1); a los 3 cuadros era %b (0)", tel_a[7], tel_a[6], t_run, run_pronto);
        if (!tel_a[7] || !tel_a[6] || !t_run || run_pronto || tel_b[23:8] < 16'd1000) begin errs = errs + 1; $display("  MAL: motor de la cinta"); end
        if (errs == 0) $display("TB_OK"); else $display("TB_FAIL (%0d)", errs);
        $finish;
    end
endmodule
