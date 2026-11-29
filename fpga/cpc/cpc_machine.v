// cpc_machine.v — Amstrad CPC 6128 para el perfil CPC del MSXimus Z (15/11/2026)
//
// El nucleo es el de Amstrad_MiSTer (fpga/cpc/mister, GPL v2+): Amstrad_motherboard.v con el Gate Array (GA40010), el CRTC
// (UM6845R), el PPI (i8255), el AY (YM2149), la MMU y el Z80 (T80pa). Esto es lo que lo rodea, sin SDRAM ni nada del MiSTer:
//   - reloj: todo en clk (54 MHz) con un acumulador de fase que da el ce16 de 16 MHz EXACTOS (54 x 8/27); el Gate Array saca
//     de ahi la CPU a 4 MHz (phi_en_p / phi_en_n) y el CRTC y el AY a 1 MHz (cclk_en_*). Como en el core original, lo que
//     no lleva habilitador (los latches de sincronismo, la deteccion de flancos) mira clk directamente: alli clk = 64 MHz
//     (4 ciclos por ce16); aqui son 3,375 de media (3 o 4), sin diferencia observable.
//   - memoria en BRAM: 128 KB de RAM (64K base + 64K del 6128, en palabras de 16 bits con escritura por byte: el segundo
//     puerto lee las dos mitades de cada palabra de video de una vez) y las ROM del CPC 6128: OS (16 KB, ROM baja), BASIC 1.1
//     (ROM alta 0) y, si WITH_AMSDOS = 1, AMSDOS (ROM alta 7). La expansion de 512 KB no existe: lo que la MMU direcciona fuera
//     de los 128 KB se lee FFh y no se escribe.
//   - teclado: matriz de 10 filas x 8 desde el bitmap HID del buzon (el mismo que traduce zx_spectrum.v); la fila la elige el
//     PPI C[3:0] y el AY la lee por su puerto A. Joysticks en las filas 9 (mando 1) y 6 (mando 2).
//   - sonido: el AY en estereo ABC como el original (izquierda = A + B/2, derecha = C + B/2).
//   - disco: con WITH_FDC = 1 el u765 del core (y WITH_AMSDOS = 1 la ROM del AMSDOS) con dos unidades cuyas imagenes sirve cpc_fdd_axi.v
//     desde la DDR. Sin FDC los puertos sin dueno leen FFh, y WITH_AMSDOS = 0 quita tambien la ROM del AMSDOS, para que el arranque no
//     se quede esperando a un controlador que no contesta.
//   - video: no hay barrido aqui; se sacan el sincronismo, el ce16 y el color del Gate Array y cpc_video los captura.
//
// Modelo CPC 6128 fijo (ppi_jumpers = 1111: Amstrad, 50 Hz; CRTC tipo 1 como el core por defecto).

module cpc_machine #(
    parameter ROM_OS      = "cpc_rom/os6128.hex",    // 16 KB, un byte hex por linea
    parameter ROM_BASIC   = "cpc_rom/basic11.hex",
    parameter ROM_AMSDOS  = "cpc_rom/amsdos.hex",
    parameter WITH_AMSDOS = 0,
    parameter WITH_FDC    = 0,                       // 1 = el controlador u765 del core (puertos FA7E/FB7E/FB7F) con sus discos en sd_* (cpc_fdd_axi.v)
    parameter FDC_FAST    = 0,                       // 1 = u765 en modo "Fast" (busqueda y sector inmediatos): solo para acelerar las simulaciones
    parameter [5:0] STEP  = 6'd8                     // 16 MHz = 54 MHz x 8/27; otro valor solo para acelerar las simulaciones
) (
    input  wire         clk,          // 54 MHz (clk_54m)
    input  wire         reset_n,      // 0 = maquina en reset (sincrono a clk)
    input  wire         freeze,       // 1 = maquina congelada (panel F12 abierto)
    input  wire [127:0] kbd,          // bitmap HID del buzon (dominio clk)
    input  wire [15:0]  joy1,         // mando 1, formato SNES del buzon (dominio clk)
    input  wire [15:0]  joy2,
    input  wire         tape_in,      // nivel de la cinta (dbg_mailbox_axi.tape_in)
    input  wire         tape_play,    // hay una cinta puesta y en marcha
    output wire         tape_motor,   // motor del casete (PPI C4)
    output wire         ce16,         // pulso de 1 ciclo de clk cada 16 MHz: hay un punto nuevo del Gate Array
    output wire         hsync,        // HSYNC / VSYNC del Gate Array (activos a 1)
    output wire         vsync,
    output wire [1:0]   ga_r,         // color del Gate Array: {nivel 100 %, apagado a 50 %} por canal
    output wire [1:0]   ga_g,
    output wire [1:0]   ga_b,
    output wire [15:0]  audio_l,      // complemento a dos
    output wire [15:0]  audio_r,
    output wire [31:0]  tel_a,        // {PC de la ultima M1 [31:16], modo de video [11:10], motor del casete [4]}
    output wire [31:0]  tel_b,        // {escrituras al AY mod 256 [31:24], cuadros [7:0]}
    // discos (WITH_FDC = 1): el lado "SD" del u765, que atiende cpc_fdd_axi. Sin FDC: las entradas no se usan y las salidas valen 0
    output wire [31:0]  sd_lba,
    output wire [1:0]   sd_rd,
    output wire [1:0]   sd_wr,
    input  wire         sd_ack,
    input  wire [8:0]   sd_buff_addr,
    input  wire [7:0]   sd_buff_dout,
    output wire [7:0]   sd_buff_din,
    input  wire         sd_buff_wr,
    input  wire [1:0]   img_mounted,
    input  wire [31:0]  img_size,
    input  wire         img_wp,
    input  wire [1:0]   fdd_ready,
    output wire         fdd_motor     // motor de las unidades (FA7E bit 0)
);
    // ------------------------------------------------------------------ reset
    reg [15:0] rstc = 16'd0;
    always @(posedge clk) begin
        if (!reset_n)        rstc <= 16'd0;
        else if (!rstc[15])  rstc <= rstc + 16'd1;
    end
    wire reset = ~(reset_n & rstc[15]);        // la maquina sale del reset ~0,6 ms despues de MSX_RUN

    // ------------------------------------------------------------------ ce16: 54 MHz x STEP / 27
    reg  [5:0] acc = 6'd0;
    reg        tick = 1'b0;
    wire [5:0] acc_n = acc + STEP;
    always @(posedge clk) begin
        if (freeze)
            tick <= 1'b0;
        else if (acc_n >= 6'd27) begin
            acc  <= acc_n - 6'd27;
            tick <= 1'b1;
        end else begin
            acc  <= acc_n;
            tick <= 1'b0;
        end
    end
    assign ce16 = tick;

    // ------------------------------------------------------------------ teclado: bitmap HID -> matriz del CPC
    // Usages HID: a..z = 4..29, 1..9 = 30..38, 0 = 39, Intro 40, Esc 41, Retroceso 42, Tab 43, Espacio 44, - 45, = 46, [ 47,
    // ] 48, \ 49, ; 51, ' 52, ` 53, coma 54, punto 55, / 56, BloqMayus 57, F1..F12 58..69, Insert 73, Supr 76, flechas 79 (der)
    // 80 (izq) 81 (abajo) 82 (arriba), KP/ 84, KP- 86, KP Intro 88, KP1..9 89..97, KP0 98, KP. 99, \ de ISO 100,
    // modificadores en 104 + n (Ctrl 104/108, Shift 105/109, Alt 106/110). F12 (69) es del panel del companion.
    wire [3:0] kbd_y;
    // f0..f9 del CPC: F10 y F1..F9 del PC o el teclado numerico 0..9
    wire f0 = kbd[67] | kbd[98], f1 = kbd[58] | kbd[89], f2 = kbd[59] | kbd[90], f3 = kbd[60] | kbd[91], f4 = kbd[61] | kbd[92];
    wire f5 = kbd[62] | kbd[93], f6 = kbd[63] | kbd[94], f7 = kbd[64] | kbd[95], f8 = kbd[65] | kbd[96], f9 = kbd[66] | kbd[97];
    wire [7:0] krow0 = {kbd[99], kbd[88], f3, f6, f9, kbd[81], kbd[79], kbd[82]};                    // F.  ENTER f3 f6 f9 abajo der arriba
    wire [7:0] krow1 = {f0, f2, f1, f5, f8, f7, kbd[73] | kbd[106] | kbd[110], kbd[80]};             // f0 f2 f1 f5 f8 f7 COPY izq
    wire [7:0] krow2 = {kbd[104] | kbd[108], kbd[100] | kbd[53], kbd[105] | kbd[109], f4, kbd[49], kbd[40], kbd[48], kbd[76]};   // CTRL \ SHIFT f4 ] RETURN [ CLR
    wire [7:0] krow3 = {kbd[55], kbd[56] | kbd[84], kbd[52], kbd[51], kbd[19], kbd[47], kbd[45] | kbd[86], kbd[46]};   // . / : ; P @ - ^
    wire [7:0] krow4 = {kbd[54], kbd[16], kbd[14], kbd[15], kbd[12], kbd[18], kbd[38], kbd[39]};     // , M K L I O 9 0
    wire [7:0] krow5 = {kbd[44], kbd[17], kbd[13], kbd[11], kbd[28], kbd[24], kbd[36], kbd[37]};     // ESPACIO N J H Y U 7 8
    wire [7:0] krow6 = {kbd[25], kbd[5],  kbd[9],  kbd[10], kbd[23], kbd[21], kbd[34], kbd[35]};     // V B F G T R 5 6
    wire [7:0] krow7 = {kbd[27], kbd[6],  kbd[7],  kbd[22], kbd[26], kbd[8],  kbd[32], kbd[33]};     // X C D S W E 3 4
    wire [7:0] krow8 = {kbd[29], kbd[57], kbd[4],  kbd[43], kbd[20], kbd[41], kbd[31], kbd[30]};     // Z CAPS A TAB Q ESC 2 1
    wire [7:0] krow9 = {kbd[42], 7'd0};                                                              // DEL (Retroceso)
    // Mandos: la palabra SNES del buzon (bit 0 B, 1 Y, 4 arriba, 5 abajo, 6 izquierda, 7 derecha, 8 A, 9 X) -> fila 9 (mando 1)
    // y fila 6 (mando 2): bits 0 arriba, 1 abajo, 2 izquierda, 3 derecha, 4 disparo 2 (A, X), 5 disparo 1 (B, Y)
    wire [7:0] j1b = {2'b00, joy1[0] | joy1[1], joy1[8] | joy1[9], joy1[7], joy1[6], joy1[5], joy1[4]};
    wire [7:0] j2b = {2'b00, joy2[0] | joy2[1], joy2[8] | joy2[9], joy2[7], joy2[6], joy2[5], joy2[4]};    reg  [7:0] kbd_x;
    always @(*) begin
        case (kbd_y)
        4'd0: kbd_x = ~krow0;
        4'd1: kbd_x = ~krow1;
        4'd2: kbd_x = ~krow2;
        4'd3: kbd_x = ~krow3;
        4'd4: kbd_x = ~krow4;
        4'd5: kbd_x = ~krow5;
        4'd6: kbd_x = ~(krow6 | j2b);
        4'd7: kbd_x = ~krow7;
        4'd8: kbd_x = ~krow8;
        4'd9: kbd_x = ~(krow9 | j1b);
        default: kbd_x = 8'hFF;
        endcase
    end

    // ------------------------------------------------------------------ la placa base del core
    wire [22:0] mem_addr;
    wire        mem_rd, mem_wr, romen;
    wire [14:0] vram_addr;
    reg  [15:0] vram_din;
    wire [15:0] cpu_addr;
    wire [7:0]  cpu_dout;
    reg  [7:0]  cpu_din;
    wire        io_iorq, io_mreq, io_rd, io_wr, io_m1;
    wire [1:0]  mode;
    wire [7:0]  a_l, a_r;
    wire        j1s, j2s, tape_out_unused;
    // El 8255 pone a 0 todas sus salidas (el motor del casete, PPI C4, entre ellas) cada vez que se le escribe la palabra de control, y el firmware lo hace
    // al explorar el teclado: unos microsegundos de «motor apagado» que a un casete de verdad le dan igual y que al reproductor del buzon (solo avanza con el
    // motor en marcha) le estropean la duracion de un pulso de 333 us. El motor se da por apagado cuando lleva 0,5 ms seguidos a 0.
    wire        tape_motor_raw;
    reg  [14:0] tm_cnt = 15'd0;
    reg         tm_f   = 1'b0;
    always @(posedge clk) begin
        if (reset || tape_motor_raw) begin tm_f <= tape_motor_raw & ~reset; tm_cnt <= 15'd0; end
        else if (tm_f) begin
            tm_cnt <= tm_cnt + 15'd1;
            if (tm_cnt == 15'd27000) tm_f <= 1'b0;
        end
    end
    assign tape_motor = tm_f;
    wire        hsync_o, vsync_o;

    // ROM alta 7 = AMSDOS (si esta); cualquier otra, la BASIC (0): un slot sin ROM lee el BASIC, como en la maquina
    wire [255:0] rom_map = 256'h1 | (WITH_AMSDOS ? 256'h80 : 256'h0);

    Amstrad_motherboard mb (
        .reset(reset),
        .clk(clk),
        .ce_16(ce16),
        .kbd_y(kbd_y),
        .kbd_x(kbd_x),
        .joy1_sel(j1s),
        .joy2_sel(j2s),
        .ppi_jumpers(4'b1111),
        .crtc_type(1'b1),
        .no_wait(1'b0),
        .sna_load(1'b0),
        .sna_cpu_dir(212'd0),
        .sna_crtc_addr(5'd0),
        .sna_crtc_regs(144'd0),
        .sna_ga_inksel(5'd0),
        .sna_ga_palette(136'd0),
        .sna_ga_config(8'd0),
        .sna_ram_config(8'd0),
        .sna_rom_select(8'd0),
        .sna_ppi_a(8'd0),
        .sna_ppi_b(8'd0),
        .sna_ppi_c(8'd0),
        .sna_ppi_control(8'd0),
        .sna_psg_addr(4'd0),
        .sna_psg_regs(128'd0),
        .tape_in(tape_play ? tape_in : 1'b0),
        .tape_out(tape_out_unused),
        .tape_motor(tape_motor_raw),
        .audio_l(a_l),
        .audio_r(a_r),
        .mode(mode),
        .red(ga_r),
        .green(ga_g),
        .blue(ga_b),
        .hblank(),
        .vblank(),
        .hsync(hsync_o),
        .vsync(vsync_o),
        .field(),
        .vram_din(vram_din),
        .vram_addr(vram_addr),
        .rom_map(rom_map),
        .ram64k(1'b0),
        .mem_addr(mem_addr),
        .mem_rd(mem_rd),
        .mem_wr(mem_wr),
        .romen(romen),
        .phi_n(),
        .phi_en_n(),
        .phi_en_p(),
        .cpu_addr(cpu_addr),
        .cpu_dout(cpu_dout),
        .cpu_din(cpu_din),
        .iorq(io_iorq),
        .mreq(io_mreq),
        .rd(io_rd),
        .wr(io_wr),
        .m1(io_m1),
        .ga_ready(),
        .irq(1'b0),
        .nmi(1'b0),
        .cursor()
    );
    assign hsync = hsync_o;
    assign vsync = vsync_o;

    // ------------------------------------------------------------------ memoria
    // ROM: OS en 0000h-3FFFh, BASIC en 4000h-7FFFh, AMSDOS en 8000h-BFFFh (indices del array).
    (* rom_style = "block" *) reg [7:0] rom [0:49151];
    initial begin
        $readmemh(ROM_OS,     rom, 0, 16383);
        $readmemh(ROM_BASIC,  rom, 16384, 32767);
        if (WITH_AMSDOS) $readmemh(ROM_AMSDOS, rom, 32768, 49151);
    end
    // RAM: 65536 palabras de 16 bits = 128 KB. Puerto de la CPU (palabra mem_addr[16:1], byte mem_addr[0]) y puerto de
    // video (las dos mitades de la palabra que pide el CRTC). La MMU del core numera las paginas de 16 KB con
    // mem_addr[22:14]: 8..11 = los 64 KB base y 12..15 = los 64 KB del 6128; el resto (expansiones) no existe.
    (* ram_style = "block" *) reg [15:0] ram [0:65535];
    // synthesis translate_off
    integer ri;
    initial for (ri = 0; ri < 65536; ri = ri + 1) ram[ri] = 16'h0000;       // solo en simulacion: sin X en la pantalla
    // synthesis translate_on
    wire        ram_ok = (mem_addr[22:17] == 6'b000001);
    wire [15:0] wa     = mem_addr[16:1];
    wire        we_lo  = mem_wr & ram_ok & ~mem_addr[0];
    wire        we_hi  = mem_wr & ram_ok &  mem_addr[0];
    reg  [15:0] ram_q;
    reg         a0_q = 1'b0;
    always @(posedge clk) begin
        if (we_lo) ram[wa][7:0]  <= cpu_dout;
        if (we_hi) ram[wa][15:8] <= cpu_dout;
        ram_q <= ram[wa];
        a0_q  <= mem_addr[0];
    end
    always @(posedge clk) vram_din <= ram[{1'b0, vram_addr}];

    wire [1:0]  rsel = (mem_addr[22:14] == 9'd0) ? 2'd0 : ((WITH_AMSDOS != 0 && mem_addr[22:14] == 9'h107) ? 2'd2 : 2'd1);
    reg  [7:0]  rom_q;
    always @(posedge clk) rom_q <= rom[{rsel, mem_addr[13:0]}];

    // ------------------------------------------------------------------ disco: el u765 del core (como en Amstrad.sv: puertos FA7E motor, FB7E estado y FB7F datos)
    wire [3:0] fdc_sel = {cpu_addr[10], cpu_addr[8], cpu_addr[7], cpu_addr[0]};
    wire       fdc_rd  = (WITH_FDC != 0) & io_iorq & io_rd & (fdc_sel[3:1] == 3'b010);
    wire       fdc_wr  = (WITH_FDC != 0) & io_iorq & io_wr & (fdc_sel[3:1] == 3'b010);
    wire [7:0] u765_dout;
    reg        fdc_mot = 1'b0, iowr_d = 1'b0;
    always @(posedge clk) begin
        iowr_d <= io_iorq & io_wr;
        if (reset)                                                                  fdc_mot <= 1'b0;
        else if (!iowr_d && io_iorq && io_wr && fdc_sel[3:1] == 3'b000)             fdc_mot <= cpu_dout[0];
    end
    assign fdd_motor = fdc_mot;
    reg ce8_t = 1'b0;                                                               // 8 MHz = ce16 / 2 (la referencia del u765, CYCLES = 4000 ciclos por ms)
    always @(posedge clk) if (ce16) ce8_t <= ~ce8_t;
    wire ce8 = ce16 & ce8_t;
    generate if (WITH_FDC != 0) begin : g_fdc
        u765 #(.CYCLES(20'd4000)) fdc (
            .reset(reset), .clk_sys(clk), .ce(ce8), .fast(FDC_FAST != 0),
            .a0(fdc_sel[0]), .ready(fdd_ready), .motor({fdc_mot, fdc_mot}), .available(2'b11),
            .nRD(~fdc_rd), .nWR(~fdc_wr), .din(cpu_dout), .dout(u765_dout),
            .img_mounted(img_mounted), .img_wp(img_wp), .img_size(img_size),
            .sd_lba(sd_lba), .sd_rd(sd_rd), .sd_wr(sd_wr), .sd_ack(sd_ack),
            .sd_buff_addr(sd_buff_addr), .sd_buff_dout(sd_buff_dout), .sd_buff_din(sd_buff_din), .sd_buff_wr(sd_buff_wr)
        );
    end else begin : g_nofdc
        assign u765_dout = 8'hFF;
        assign sd_lba = 32'd0;  assign sd_rd = 2'b00;  assign sd_wr = 2'b00;  assign sd_buff_din = 8'd0;
    end endgenerate

    always @(*) begin
        if (romen)                 cpu_din = rom_q;
        else if (fdc_rd)           cpu_din = u765_dout;
        else if (mem_rd && ram_ok) cpu_din = a0_q ? ram_q[15:8] : ram_q[7:0];
        else                       cpu_din = 8'hFF;        // sin MF2 ni expansiones: los puertos sin dueno leen FFh
    end

    // ------------------------------------------------------------------ sonido
    // 8 bits sin signo por canal en el core (izquierda = A/2 + B/4, derecha = C/2 + B/4, <= 190). Se escala x128 y se quita
    // la continua con un paso alto de ~8 Hz, a ~52,7 kHz (como zx_spectrum.v).
    wire [15:0] x_l = {1'b0, a_l, 7'd0};
    wire [15:0] x_r = {1'b0, a_r, 7'd0};
    reg  [9:0]  smp_div = 10'd0;
    always @(posedge clk) smp_div <= smp_div + 10'd1;
    wire        smp = (smp_div == 10'd0);
    reg  signed [27:0] dc_l = 28'sd0, dc_r = 28'sd0;                                    // la continua x 1024
    wire signed [17:0] o_l = $signed({2'b00, x_l}) - $signed(dc_l[27:10]);
    wire signed [17:0] o_r = $signed({2'b00, x_r}) - $signed(dc_r[27:10]);
    reg  [15:0] out_l = 16'd0, out_r = 16'd0;
    always @(posedge clk) begin
        if (smp) begin
            dc_l  <= dc_l + {{10{o_l[17]}}, o_l};
            dc_r  <= dc_r + {{10{o_r[17]}}, o_r};
            out_l <= o_l[15:0];                 // |o| <= 24320: cabe en 16 bits con signo
            out_r <= o_r[15:0];
        end
    end
    assign audio_l = out_l;
    assign audio_r = out_r;

    // ------------------------------------------------------------------ telemetria para el ARM
    // +0x60: {PC de la ultima M1 [31:16], 0 [15:12], modo de video [11:10], 00 [9:8], 0 [7:5], motor del casete [4], 0 [3:0]}
    // +0x64: {escrituras al AY (registro + dato, mod 256) [31:24], 0 [23:8], cuadros [7:0]}
    wire m1_fetch = io_m1 & io_mreq & io_rd;
    reg  m1_d = 1'b0, wr_d = 1'b0, vs_d = 1'b0;
    reg  [15:0] pc_m1 = 16'd0;
    reg  [7:0]  ay_wr = 8'd0;
    reg  [7:0]  frames = 8'd0;
    always @(posedge clk) begin
        m1_d <= m1_fetch;
        wr_d <= io_iorq & io_wr;
        if (reset) begin
            ay_wr <= 8'd0; frames <= 8'd0;
        end else begin
            if (m1_fetch && !m1_d) pc_m1 <= cpu_addr;
            // escritura al puerto C del PPI (F6xx: A11 = 0, A9:A8 = 10) con BDIR = 1, BC = 0: el AY recibe un dato
            if (io_iorq && io_wr && !wr_d && !cpu_addr[11] && cpu_addr[9:8] == 2'b10 && cpu_dout[7:6] == 2'b10)
                ay_wr <= ay_wr + 8'd1;
            if (ce16) begin
                vs_d <= vsync_o;
                if (vsync_o && !vs_d) frames <= frames + 8'd1;
            end
        end
    end
    assign tel_a = {pc_m1, 4'd0, mode, 2'b00, 3'd0, tape_motor, 4'd0};
    assign tel_b = {ay_wr, 16'd0, frames};
endmodule
