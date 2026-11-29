// zx_spectrum.v — ZX Spectrum 48K / 128K para el perfil ZX del MSXimus Z (14/11/2026)
//
// Una maquina entera en el dominio de clk (54 MHz), sin nada del MSX:
//   - Z80: el G80a de la casa (T80 0250 +k04), con sus dos habilitadores (flanco de subida y de bajada).
//   - ULA: contadores de linea y de cuadro, lectura de la pantalla de la RAM, borde, FLASH, interrupcion de cuadro,
//     puerto FEh (borde, MIC, altavoz, teclado, entrada de cinta) y bus flotante aproximado.
//   - Memoria en BRAM: 128 KB de RAM (8 paginas de 16 KB) y 48 KB de ROM (128K ROM 0, 128K ROM 1 y la del 48K).
//   - 128K: puerto 7FFDh (pagina en C000h, pantalla 5/7, ROM, bloqueo) y AY-3-8912 en FFFDh/BFFDh (el YM2149 de la casa).
//   - Teclado desde el bitmap HID del buzon y mando Kempston (puerto 1Fh) desde los mandos USB.
//
// Reloj: todo sale de un acumulador de fase sobre 54 MHz que da el punto de pixel EXACTO de cada maquina (7,000000 MHz
// en el 48K, 7,093800 MHz en el 128K) con un ciclo de 54 MHz de vaiven. La CPU va a medio punto (3,5 / 3,5469 MHz):
// habilitador de subida en los puntos pares de la linea y de bajada en los impares. Con turbo = N (2..7) el acumulador
// avanza N veces mas deprisa y la maquina ENTERA (CPU, video, interrupcion, AY) va N veces mas rapida: es lo que usa la
// carga de cinta: el reproductor de pulsos del buzon avanza N veces mas deprisa con la misma senal (speed).
//
// Cinta con motor automatico: la maquina sabe si alguien esta leyendo la cinta (lecturas seguidas del puerto FEh, como
// hacen la rutina de carga de la ROM y los cargadores propios) y solo entonces la deja avanzar (tape_run) y, si el turbo
// de carga esta puesto, sube la velocidad. Asi la cinta se para sola al acabar cada carga y sigue cuando el juego pide
// mas, y el juego no corre acelerado.
//
// Video: no hay barrido de salida aqui. Cada punto visible (ventana de 320 x 240: los 256 x 192 de la pantalla con 32
// puntos de borde a cada lado y 24 lineas arriba y abajo) se escribe con su coordenada en la RAM de cuadro de zx_video,
// que es quien fabrica el barrido para el puente HDMI. Asi el turbo no afecta a la salida.
//
// Lo que NO hace todavia: la contencion de memoria y de E/S de la ULA (la CPU no se frena al leer 4000h-7FFFh durante el
// dibujo). Los juegos funcionan; los efectos que cuentan estados T contra el haz (multicolor, bordes a medida) salen
// desplazados.
//
// Numeracion de la ULA usada aqui: hc = 0 es el primer punto capturado de la linea (32 puntos de borde antes de la
// pantalla), la pantalla va en hc 32..287 y la linea dura 448 puntos (48K) o 456 (128K). vc = 0..191 son las lineas de
// pantalla; el cuadro dura 312 lineas (48K) o 311 (128K). La interrupcion empieza en vc = 248, hc = 32: 64 (o 63)
// lineas justas antes del primer punto de pantalla, como en la maquina de verdad (14336 / 14364 estados T).

module zx_spectrum #(
    parameter ROM48    = "zx_rom/zx48.hex",     // 16 KB, un byte hex por linea
    parameter ROM128_0 = "zx_rom/zx128_0.hex",  // 128K: ROM 0 (editor y menu)
    parameter ROM128_1 = "zx_rom/zx128_1.hex"   // 128K: ROM 1 (BASIC 48)
) (
    input  wire         clk,          // 54 MHz (clk_54m)
    input  wire         reset_n,      // 0 = maquina en reset (sincrono a clk)
    input  wire         model_128,    // 0 = 48K, 1 = 128K; se toma al salir del reset
    input  wire [2:0]   turbo,        // turbo de carga: 0 o 1 = no; 2..7 = xN mientras se lee la cinta
    input  wire         freeze,       // 1 = maquina congelada (panel F12 abierto)
    input  wire [127:0] kbd,          // bitmap HID del buzon (dominio clk)
    input  wire [15:0]  joy1,         // mando 1, formato SNES del buzon (dominio clk)
    input  wire [15:0]  joy2,
    input  wire         tape_in,      // nivel de la cinta (dbg_mailbox_axi.tape_in)
    input  wire         tape_play,    // hay una cinta puesta y en marcha (dbg_mailbox_axi.tape_play)
    output wire         tape_run,     // motor: la maquina esta leyendo la cinta (a dbg_mailbox_axi.tape_motor)
    output wire [2:0]   speed,        // velocidad en curso: 1 o el turbo (a dbg_mailbox_axi.tape_speed)
    output wire         vid_we,       // pulso de 1 ciclo de clk: pixel valido
    output wire [8:0]   vid_x,        // 0..319
    output wire [7:0]   vid_y,        // 0..239
    output wire [3:0]   vid_c,        // {brillo, G, R, B}
    output wire         vid_frame,    // pulso de 1 ciclo de clk: cuadro terminado
    output wire [15:0]  audio_l,      // complemento a dos
    output wire [15:0]  audio_r,
    output wire [31:0]  tel_a,        // {PC de la ultima M1, ultimo 7FFDh, leyendo, armada, turbo en curso, ultimo OUT a FEh[4:0]}
    output wire [31:0]  tel_b         // {entradas en LD-BYTES, lecturas de FEh en el ultimo cuadro, cuadros}
);
    // ------------------------------------------------------------------ reset y modelo
    reg        m128 = 1'b0;
    reg [15:0] rstc = 16'd0;
    always @(posedge clk) begin
        if (!reset_n) begin
            rstc <= 16'd0;
            m128 <= model_128;
        end else if (!rstc[15])
            rstc <= rstc + 16'd1;
    end
    wire cpu_rst_n = reset_n & rstc[15];      // la CPU sale del reset ~0,6 ms despues que el resto

    // ------------------------------------------------------------------ punto de pixel (acumulador de fase)
    // 54 MHz x 35000 / 270000 = 7,000000 MHz (48K);  54 MHz x 35469 / 270000 = 7,093800 MHz (128K)
    localparam [19:0] NCO_MOD = 20'd270000;
    wire        t_hot, t_armed;                                              // (mas abajo) la maquina lee la cinta / la ha leido hace poco
    wire [2:0]  tk = (turbo >= 3'd2 && tape_play && (t_hot || t_armed)) ? turbo : 3'd1;
    assign speed = tk;
    reg  [19:0] step = 20'd35000;
    always @(posedge clk) step <= (m128 ? 20'd35469 : 20'd35000) * tk;      // <= 248283
    reg  [19:0] acc = 20'd0;
    reg         tick = 1'b0;
    wire [19:0] acc_n = acc + step;                                          // < 518283: cabe en 20 bits
    always @(posedge clk) begin
        if (freeze)
            tick <= 1'b0;
        else if (acc_n >= NCO_MOD) begin
            acc  <= acc_n - NCO_MOD;
            tick <= 1'b1;
        end else begin
            acc  <= acc_n;
            tick <= 1'b0;
        end
    end

    // ------------------------------------------------------------------ contadores de la ULA
    wire [8:0] HTOT = m128 ? 9'd456 : 9'd448;
    wire [8:0] VTOT = m128 ? 9'd311 : 9'd312;
    reg  [8:0] hc = 9'd0;
    reg  [8:0] vc = 9'd0;
    reg  [4:0] fcnt = 5'd0;                   // cuadros: el FLASH cambia cada 16
    wire       h_last = (hc == HTOT - 9'd1);
    wire       v_last = (vc == VTOT - 9'd1);
    always @(posedge clk) begin
        if (!reset_n) begin
            hc <= 9'd0; vc <= 9'd0;
        end else if (tick) begin
            if (h_last) begin
                hc <= 9'd0;
                if (v_last) begin vc <= 9'd0; fcnt <= fcnt + 5'd1; end
                else        vc <= vc + 9'd1;
            end else
                hc <= hc + 9'd1;
        end
    end
    wire cen_p = tick & ~hc[0];               // flanco de subida del reloj de la CPU
    wire cen_n = tick &  hc[0];               // flanco de bajada

    wire int_n = ~((vc == 9'd248) && (hc >= 9'd32) && (hc < (m128 ? 9'd104 : 9'd96)));   // 32 T (48K) o 36 T (128K)

    // ------------------------------------------------------------------ el Z80
    wire        m1_n, mreq_n, iorq_n, rd_n, wr_n;
    wire [15:0] a;
    wire [7:0]  dout;
    reg  [7:0]  din;
    G80a #(
        .Mode   (0),
        .IOWait (1)
    ) cpu (
        .RESET_n    (cpu_rst_n),
        .CLK_n      (clk),
        .clk_enable (cen_p),
        .clk_falling(cen_n),
        .WAIT_n     (1'b1),
        .INT_n      (int_n),
        .NMI_n      (1'b1),
        .BUSRQ_n    (1'b1),
        .M1_n       (m1_n),
        .MREQ_n     (mreq_n),
        .IORQ_n     (iorq_n),
        .RD_n       (rd_n),
        .WR_n       (wr_n),
        .RFSH_n     ( ),
        .HALT_n     ( ),
        .BUSAK_n    ( ),
        .A          (a),
        .update_addr( ),
        .DI         (din),
        .DO         (dout),
        .Data_Reverse( )
    );
    wire io_rd = ~iorq_n & m1_n & ~rd_n;
    wire io_wr = ~iorq_n & m1_n & ~wr_n;

    // ------------------------------------------------------------------ puertos: FEh (ULA), 7FFDh (paginacion), AY, Kempston
    wire ula_sel  = ~a[0];                                 // cualquier puerto par
    wire pg_sel   = ~a[15] & ~a[1];                        // 7FFDh (decodificacion parcial del 128K)
    wire ay_sel   =  a[15] & ~a[1];                        // FFFDh (registro / lectura) y BFFDh (dato)
    wire kemp_sel =  a[0] & (a[7:5] == 3'b000);            // 1Fh

    reg [4:0] fe_out = 5'd0;                               // {altavoz, MIC, borde[2:0]}
    reg [7:0] p7ffd  = 8'd0;
    always @(posedge clk) begin
        if (!cpu_rst_n) begin
            fe_out <= 5'd0;
            p7ffd  <= 8'd0;
        end else begin
            if (io_wr && ula_sel) fe_out <= dout[4:0];
            if (io_wr && pg_sel && m128 && !p7ffd[5]) p7ffd <= dout;
        end
    end
    wire [2:0] border   = fe_out[2:0];
    wire [2:0] ram_page = m128 ? p7ffd[2:0] : 3'd0;
    wire [2:0] scr_page = (m128 && p7ffd[3]) ? 3'd7 : 3'd5;
    wire [1:0] rom_idx  = m128 ? {1'b0, p7ffd[4]} : 2'd2;   // 0 = 128K ROM 0, 1 = 128K ROM 1, 2 = 48K

    // ------------------------------------------------------------------ teclado: bitmap HID -> las 8 medias filas
    // Usages HID: a..z = 4..29, 1..9 = 30..38, 0 = 39, Intro 40, Esc 41, Retroceso 42, Tab 43, Espacio 44, - 45, = 46,
    // ; 51, ' 52, coma 54, punto 55, / 56, BloqMayus 57, flechas 79 (der) 80 (izq) 81 (abajo) 82 (arriba), Intro del
    // teclado numerico 88; modificadores en 104 + n (Ctrl 104/108, Shift 105/109, Alt 106/110).
    // CAPS SHIFT = Shift. SYMBOL SHIFT = Ctrl o Alt. Y unas teclas de PC que valen por una combinacion del Spectrum:
    // Retroceso = CAPS+0, flechas = CAPS+5/6/7/8, Esc = CAPS+ESPACIO (BREAK), BloqMayus = CAPS+2, Tab = CAPS+SYMBOL (modo
    // extendido), coma = SYM+N, punto = SYM+M, ; = SYM+O, ' = SYM+7, / = SYM+V, - = SYM+J, = (igual) = SYM+L.
    wire k_caps = kbd[105] | kbd[109] | kbd[42] | kbd[79] | kbd[80] | kbd[81] | kbd[82] | kbd[41] | kbd[57] | kbd[43];
    wire k_sym  = kbd[104] | kbd[108] | kbd[106] | kbd[110] | kbd[43] | kbd[54] | kbd[55] | kbd[51] | kbd[52] | kbd[56] |
                  kbd[45] | kbd[46];
    wire [4:0] row0 = {kbd[25] | kbd[56], kbd[6],  kbd[27], kbd[29], k_caps};                        // V C X Z CAPS
    wire [4:0] row1 = {kbd[10], kbd[9],  kbd[7],  kbd[22], kbd[4]};                                  // G F D S A
    wire [4:0] row2 = {kbd[23], kbd[21], kbd[8],  kbd[26], kbd[20]};                                 // T R E W Q
    wire [4:0] row3 = {kbd[34] | kbd[80], kbd[33], kbd[32], kbd[31] | kbd[57], kbd[30]};             // 5 4 3 2 1
    wire [4:0] row4 = {kbd[35] | kbd[81], kbd[36] | kbd[82] | kbd[52], kbd[37] | kbd[79], kbd[38], kbd[39] | kbd[42]};   // 6 7 8 9 0
    wire [4:0] row5 = {kbd[28], kbd[24], kbd[12], kbd[18] | kbd[51], kbd[19]};                       // Y U I O P
    wire [4:0] row6 = {kbd[11], kbd[13] | kbd[45], kbd[14], kbd[15] | kbd[46], kbd[40] | kbd[88]};   // H J K L INTRO
    wire [4:0] row7 = {kbd[5],  kbd[17] | kbd[54], kbd[16] | kbd[55], k_sym, kbd[44] | kbd[41]};     // B N M SYM ESPACIO
    wire [4:0] keys = ~( (a[8]  ? 5'd0 : row0) | (a[9]  ? 5'd0 : row1) | (a[10] ? 5'd0 : row2) | (a[11] ? 5'd0 : row3) |
                         (a[12] ? 5'd0 : row4) | (a[13] ? 5'd0 : row5) | (a[14] ? 5'd0 : row6) | (a[15] ? 5'd0 : row7) );

    // Kempston: 000FUDLR, activo a 1. Palabra SNES del buzon: bit 0 B, 1 Y, 4 arriba, 5 abajo, 6 izquierda, 7 derecha, 8 A, 9 X
    wire [15:0] joy = joy1 | joy2;
    wire [4:0]  kemp = {joy[0] | joy[1] | joy[8] | joy[9], joy[4], joy[5], joy[6], joy[7]};

    // Entrada de cinta (bit 6 de FEh): la cinta cuando suena; si no, el eco del altavoz (placa "issue 3")
    wire ear_in = tape_play ? tape_in : fe_out[4];

    // ------------------------------------------------------------------ memoria
    // ROM: tres imagenes de 16 KB. RAM: 8 paginas de 16 KB, con un segundo puerto de lectura para la ULA.
    (* rom_style = "block" *) reg [7:0] rom [0:49151];
    initial begin
        $readmemh(ROM128_0, rom, 0, 16383);
        $readmemh(ROM128_1, rom, 16384, 32767);
        $readmemh(ROM48,    rom, 32768, 49151);
    end
    (* ram_style = "block" *) reg [7:0] ram [0:131071];
    // synthesis translate_off
    integer ri;
    initial for (ri = 0; ri < 131072; ri = ri + 1) ram[ri] = 8'h00;      // solo en simulacion: sin X en la pantalla
    // synthesis translate_on

    wire [15:0] rom_addr = {rom_idx, a[13:0]};
    wire [2:0]  cpu_page = (a[15:14] == 2'b01) ? 3'd5 : (a[15:14] == 2'b10) ? 3'd2 : ram_page;
    wire [16:0] ram_addr = {cpu_page, a[13:0]};
    wire        ram_we   = ~mreq_n & ~wr_n & (a[15:14] != 2'b00);
    reg  [7:0]  rom_q, ram_q;
    always @(posedge clk) rom_q <= rom[rom_addr];
    always @(posedge clk) begin
        if (ram_we) ram[ram_addr] <= dout;
        ram_q <= ram[ram_addr];
    end
    reg  [16:0] vaddr = 17'd0;                // puerto de la ULA
    reg  [7:0]  vram_q;
    always @(posedge clk) vram_q <= ram[vaddr];

    // ------------------------------------------------------------------ ULA: lectura de la pantalla y punto de salida
    // Para el bloque de 8 puntos que empieza en hc = 8n (pantalla: 32..280): en el punto 2 del bloque anterior se pone
    // la direccion del byte de imagen, en el 4 se guarda y se pone la del atributo, en el 6 se guarda, y al pasar al
    // bloque se cargan el registro de desplazamiento y el atributo. Entre poner una direccion y usar el dato hay dos
    // puntos (al menos dos ciclos de clk, tambien con el turbo a tope): la BRAM contesta en uno.
    wire        paper_line = (vc < 9'd192);
    wire [5:0]  blk  = hc[8:3];                              // bloque actual; el que se prepara es blk + 1
    wire        f_ok = paper_line && (blk >= 6'd3) && (blk <= 6'd34);
    wire [4:0]  fcol = blk[4:0] - 5'd3;                      // columna 0..31 del bloque que se prepara
    reg  [7:0]  bmp_l = 8'd0, att_l = 8'd0;
    reg         f_v = 1'b0;
    reg  [7:0]  sh = 8'd0, att = 8'd0;
    reg         pap = 1'b0;
    always @(posedge clk) begin
        if (tick) begin
            case (hc[2:0])
            3'd2: begin
                      vaddr <= {scr_page, 1'b0, vc[7:6], vc[2:0], vc[5:3], fcol};
                      f_v   <= f_ok;
                  end
            3'd4: begin
                      bmp_l <= vram_q;
                      vaddr <= {scr_page, 4'b0110, vc[7:3], fcol};
                  end
            3'd6:     att_l <= vram_q;
            default: ;
            endcase
            if (hc[2:0] == 3'd7) begin
                sh  <= bmp_l;
                att <= att_l;
                pap <= f_v;
            end else
                sh <= {sh[6:0], 1'b0};
        end
    end
    wire       ink  = sh[7] ^ (att[7] & fcnt[4]);
    wire [2:0] pcol = ink ? att[2:0] : att[5:3];
    wire [3:0] pix  = pap ? {att[6], pcol} : {1'b0, border};       // {brillo, G, R, B}: los colores del Spectrum ya van en ese orden

    // ventana capturada: 24 lineas de borde, las 192 de pantalla y otras 24 de borde
    wire [8:0] vtop  = VTOT - 9'd24;
    wire       y_top = (vc >= vtop);
    wire       y_ok  = y_top | (vc < 9'd216);
    wire [8:0] cy    = y_top ? (vc - vtop) : (vc + 9'd24);
    reg        we_r = 1'b0, fr_r = 1'b0;
    reg [8:0]  x_r = 9'd0;
    reg [7:0]  y_r = 8'd0;
    reg [3:0]  c_r = 4'd0;
    always @(posedge clk) begin
        we_r <= tick && (hc < 9'd320) && y_ok;
        x_r  <= hc;
        y_r  <= cy[7:0];
        c_r  <= pix;
        fr_r <= tick && (hc == 9'd0) && (vc == 9'd216);
    end
    assign vid_we = we_r;
    assign vid_x  = x_r;
    assign vid_y  = y_r;
    assign vid_c  = c_r;
    assign vid_frame = fr_r;

    // bus flotante (aproximado): en la zona de pantalla, un puerto sin dueno devuelve lo ultimo que leyo la ULA
    wire [7:0] float_bus = (paper_line && hc >= 9'd32 && hc < 9'd288) ? (hc[2] ? att_l : bmp_l) : 8'hFF;

    // ------------------------------------------------------------------ AY-3-8912 (el YM2149 de la casa)
    wire        ay_bdir = ay_sel & io_wr;                          // FFFDh: latch del registro; BFFDh: dato
    wire        ay_bc1  = ay_sel & a[14] & (io_wr | io_rd);        // FFFDh
    wire [7:0]  ay_do;
    wire [7:0]  ay_a, ay_b, ay_c;
    wire [7:0]  ay_pb;
    wire        ay_ce = tick & (hc[1:0] == 2'b11);                 // un cuarto del punto: 1,75 / 1,7734 MHz
    YM2149 psg (
        .I_DA(dout), .O_DA(ay_do), .O_DA_OE_L(),
        .I_A9_L(1'b0), .I_A8(1'b1),
        .I_BDIR(ay_bdir), .I_BC2(1'b1), .I_BC1(ay_bc1), .I_SEL_L(1'b1),
        .O_AUDIO(), .O_AUDIO_A(ay_a), .O_AUDIO_B(ay_b), .O_AUDIO_C(ay_c),
        .I_IOA(8'hFF), .O_IOA(), .O_IOA_OE_L(),
        .I_IOB(ay_pb), .O_IOB(ay_pb), .O_IOB_OE_L(),
        .ENA(ay_ce), .RESET_L(cpu_rst_n), .CLK(clk), .clkHigh(clk), .debug()
    );

    // ------------------------------------------------------------------ lo que lee la CPU
    always @(*) begin
        if (!mreq_n)
            din = (a[15:14] == 2'b00) ? rom_q : ram_q;
        else if (io_rd) begin
            if (ula_sel)              din = {1'b1, ear_in, 1'b1, keys};
            else if (ay_sel && a[14]) din = ay_do;
            else if (kemp_sel)        din = {3'b000, kemp};
            else                      din = float_bus;
        end else
            din = 8'hFF;                       // tambien el vector de la interrupcion (IM 2): FFh
    end

    // ------------------------------------------------------------------ sonido
    // Altavoz (bit 4), MIC (bit 3) y la cinta mientras suena, mas el AY en estereo ACB (A a la izquierda, B a la derecha,
    // C al centro). Se quita la continua con un paso alto de ~8 Hz, a ~52,7 kHz.
    wire [14:0] beep = (fe_out[4] ? 15'd12000 : 15'd0) + (fe_out[3] ? 15'd2500 : 15'd0) +
                       ((tape_play & tape_in) ? 15'd2500 : 15'd0);                       // <= 17000
    wire [9:0]  ay_l = {1'b0, ay_a, 1'b0} + {2'b00, ay_c};                              // 2A + C, <= 765
    wire [9:0]  ay_r = {1'b0, ay_b, 1'b0} + {2'b00, ay_c};
    wire [15:0] x_l  = {1'b0, beep} + ({6'd0, ay_l} << 3) + ({6'd0, ay_l} << 2);        // + 12 x AY, <= 26180
    wire [15:0] x_r2 = {1'b0, beep} + ({6'd0, ay_r} << 3) + ({6'd0, ay_r} << 2);
    reg  [9:0]  smp_div = 10'd0;
    always @(posedge clk) smp_div <= smp_div + 10'd1;
    wire        smp = (smp_div == 10'd0);
    reg  signed [27:0] dc_l = 28'sd0, dc_r = 28'sd0;                                    // la continua x 1024
    wire signed [17:0] o_l = $signed({2'b00, x_l})  - $signed(dc_l[27:10]);
    wire signed [17:0] o_r = $signed({2'b00, x_r2}) - $signed(dc_r[27:10]);
    reg  [15:0] out_l = 16'd0, out_r = 16'd0;
    always @(posedge clk) begin
        if (smp) begin
            dc_l  <= dc_l + {{10{o_l[17]}}, o_l};
            dc_r  <= dc_r + {{10{o_r[17]}}, o_r};
            out_l <= o_l[15:0];                 // |o| <= 26180: cabe en 16 bits con signo
            out_r <= o_r[15:0];
        end
    end
    assign audio_l = out_l;
    assign audio_r = out_r;

    // ------------------------------------------------------------------ telemetria para el ARM
    wire m1_fetch = ~m1_n & ~mreq_n & ~rd_n;
    reg  m1_d = 1'b0, iord_d = 1'b0;
    reg  [15:0] pc_m1 = 16'd0;
    reg  [7:0]  ld_cnt = 8'd0;                  // veces que la ROM del BASIC 48 ha entrado en LD-BYTES (0556h)
    reg  [15:0] fe_rd = 16'd0, fe_rd_last = 16'd0;
    reg  [7:0]  frames = 8'd0;
    wire rom48_in = m128 ? p7ffd[4] : 1'b1;     // la ROM del BASIC 48 esta paginada
    wire fe_read  = io_rd & ula_sel;
    always @(posedge clk) begin
        m1_d   <= m1_fetch;
        iord_d <= fe_read;
        if (!cpu_rst_n) begin
            ld_cnt <= 8'd0; fe_rd <= 16'd0; fe_rd_last <= 16'd0; frames <= 8'd0;
        end else begin
            if (m1_fetch && !m1_d) begin
                pc_m1 <= a;
                if (a == 16'h0556 && rom48_in) ld_cnt <= ld_cnt + 8'd1;
            end
            if (tick && h_last && v_last) begin
                frames     <= frames + 8'd1;
                fe_rd_last <= fe_rd;
                fe_rd      <= 16'd0;
            end else if (fe_read && !iord_d && fe_rd != 16'hFFFF)
                fe_rd <= fe_rd + 16'd1;
        end
    end
    // ------------------------------------------------------------------ motor de la cinta: quien lee el puerto FEh
    // Un cargador muestrea la cinta sin parar: la ROM lee FEh cada 59 estados T. Un juego lee el teclado unas pocas veces
    // por cuadro. Nivel `lis`: +256 por lectura de FEh, -1 por estado T (aguanta si hay una lectura cada 256 T o menos).
    //   t_hot   : lis >= 16384 (unas 83 lecturas seguidas, ~1,4 ms): alguien esta cargando. Se apaga por debajo de 8192
    //             (~16 ms sin lecturas).
    //   t_armed : los 3 segundos (150 cuadros) siguientes a la ultima vez que t_hot estuvo a 1. En ese rato la cinta
    //             vuelve a andar a la PRIMERA lectura: la ROM, tras encontrar el primer flanco, espera 1 s sin leer y al
    //             volver exige dos flancos en ~1,7 ms; con el arranque lento no llegarian y empezaria de nuevo sin fin.
    // No cuentan las lecturas con la parte alta de la direccion a 00h (todas las filas a la vez): son de los bucles de
    // "pulsa una tecla", no de un cargador (la ROM y casi todos leen con 7Fh, la fila de BREAK).
    // Con el turbo todo esto va en tiempo de maquina (estados T y cuadros), no de pared.
    wire        lis_evt = fe_read & ~iord_d & (a[15:8] != 8'h00);
    reg  [15:0] lis = 16'd0;
    reg         hot = 1'b0;
    reg  [7:0]  armed = 8'd0;
    always @(posedge clk) begin
        if (!cpu_rst_n) begin
            lis <= 16'd0; hot <= 1'b0; armed <= 8'd0;
        end else begin
            if (lis_evt)                    lis <= (lis > 16'd65279) ? 16'd65535 : lis + 16'd256;
            else if (cen_p && lis != 16'd0) lis <= lis - 16'd1;
            if (lis >= 16'd16384)     hot <= 1'b1;
            else if (lis < 16'd8192)  hot <= 1'b0;
            if (hot)                                        armed <= 8'd150;
            else if (tick && h_last && v_last && armed != 8'd0) armed <= armed - 8'd1;
        end
    end
    assign t_hot    = hot;
    assign t_armed  = (armed != 8'd0);
    assign tape_run = hot | (t_armed & (lis != 16'd0));

    assign tel_a = {pc_m1, p7ffd, hot, t_armed, (tk != 3'd1), fe_out};
    assign tel_b = {ld_cnt, fe_rd_last, frames};
endmodule
