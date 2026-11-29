// ============================================================================
//  tape_trap.v — CINTA RAPIDA del MSXimus Z (18/11/2026, docs/tecnica/10-cinta.md apartado 8)
// ----------------------------------------------------------------------------
//  Las cargas que pasan por la BIOS (CLOAD, BLOAD"CAS:", RUN"CAS:", y los juegos que llaman a la tabla de saltos) entran
//  por TAPION (00E1h), TAPIN (00E4h) y TAPIOF (00E7h). La BIOS es propietaria y no se parchea: este modulo mira el bus del
//  Z80 y, cuando el Z80 busca el codigo de una de esas entradas en la BIOS (slot 0-0, pagina 0), SUSTITUYE los bytes que lee
//  por un trocito de codigo hecho a medida mientras dura la llamada. Lo de fuera de la ventana (la pila, la RAM, una
//  interrupcion) se lee de verdad.
//
//  TAPION (siempre que la cinta rapida este activa): F3 (DI) y luego una "decision" en 00E2h que se repite con JR $ hasta
//    que el ARM contesta a la peticion (seq/kind en la telemetria; ack/res en el control +0x28):
//      res = 0 rapido : LD A,0Eh / OUT (A0h),A / LD A,8 / OUT (ABh),A / OR A / RET   (como la de verdad: PSG en el
//                       registro 14, motor en marcha, interrupciones cortadas, CY = 0)
//      res = 1 error  : SCF / RET
//      res = 2 normal : JP 00E1h saltandose este trap una vez: corre la TAPION de la BIOS sobre los pulsos de siempre
//  TAPIN (solo en modo rapido, bit 25 del control): decide en 00E4h con la cabeza de la FIFO de bytes del buzon:
//      dato           : LD A,nn / OR A / RET (y saca el byte de la FIFO)
//      error / BREAK  : SCF / RET (CTRL + STOP pulsados, fin de la cinta o bloque que la BIOS no sabria leer)
//      FIFO vacia     : JR $ (el ARM va con retraso)
//  TAPIOF (solo en modo rapido): espera al ARM (que deja la cinta de pulsos en el punto exacto en que se quedo la carga
//      rapida, por si luego lee un cargador propio) y salta a la TAPIOF de la BIOS (JP 00E7h saltandose el trap).
//  Si el ARM no contesta en ~2,5 s: TAPION y TAPIN dan error (CY = 1) y TAPIOF va a la BIOS de verdad. Nunca se cuelga el MSX.
//
//  Tiempos: el trap mira el principio de cada lectura de memoria (MREQ y RD bajos) a 54 MHz y tiene el byte listo un
//  ciclo despues; el Z80 lo lee mucho mas tarde (T3: 10-15 ciclos de 54 MHz a 5,37 / 3,58 MHz), igual que bios_req.
// ============================================================================
module tape_trap #(
    parameter TMO_W = 28                // espera maxima al ARM: 2^(TMO_W-1) ciclos de 54 MHz (28 = 2,5 s; el banco usa menos)
) (
    input  wire        clk,            // clk_54m
    input  wire        rst_n,
    // bus del Z80
    input  wire [15:0] addr,
    input  wire        mreq_n,
    input  wire        rd_n,
    input  wire        m1_n,
    input  wire        bios_sel,       // el slot de la pagina 0 es el de la BIOS (0-0) y no es el mapa del turbo R
    // control del ARM (MBOX+0x28)
    input  wire        en,             // bit 26: cinta rapida activa
    input  wire        fast,           // bit 25: modo rapido (la FIFO de la cinta lleva bytes, no pulsos)
    input  wire [1:0]  res,            // bits 23:22: respuesta a la ultima peticion (0 rapido, 1 error, 2 normal)
    input  wire [2:0]  ack,            // bits 21:19: numero de la peticion contestada
    input  wire        brk,            // CTRL + STOP pulsados
    // cabeza de la FIFO de bytes (dbg_mailbox_axi): {tipo[31:30] (0 dato, 1 error, 3 relleno), ..., dato[7:0]}
    input  wire        tb_have,
    input  wire [31:0] tb_ent,
    output reg         tb_pop,
    // al cpu_din
    output wire        ovr,
    output wire [7:0]  dat,
    // telemetria (MBOX+0xCC)
    output reg  [2:0]  seq,            // peticiones hechas (mod 8)
    output reg  [1:0]  kind,           // la ultima: 1 TAPION, 3 TAPIOF
    output wire        waiting         // el Z80 esta en el JR $ esperando
);
    localparam [1:0] A_NO = 2'd0, A_ION = 2'd1, A_IN = 2'd2, A_IOF = 2'd3;
    localparam [2:0] V_NONE = 3'd0, V_LOOP = 3'd1, V_FAST = 3'd2, V_ERR = 3'd3, V_PASS = 3'd4, V_DATA = 3'd5;

    reg  [1:0] act;          // trozo de codigo que se esta sirviendo
    reg  [2:0] vr;          // variante decidida en la "decision"
    reg  [7:0] base;         // direccion de la entrada (E1/E4/E7)
    reg  [7:0] byte_v;       // el dato sacado de la FIFO (V_DATA)
    reg        fin;          // ya se leyo el ultimo byte del trozo: la siguiente lectura es de verdad
    reg  [7:0] skip_a;       // 1 vez: la siguiente busqueda de codigo en esta direccion va a la BIOS (JP de vuelta)
    reg        skip_v;
    reg [TMO_W-1:0] tmo;     // ciclos esperando al ARM
    reg        rd_d;

    wire rd_now   = !mreq_n && !rd_n;
    wire rd_start = rd_now && !rd_d;
    wire in_page  = bios_sel && (addr[15:8] == 8'h00);
    wire [7:0] ofs = addr[7:0] - base;
    wire in_win   = in_page && (addr[7:0] >= base) && (ofs < 8'd16);
    wire answered = (ack == seq);
    wire timeout  = tmo[TMO_W-1];
    assign waiting = (act != A_NO) && (vr == V_LOOP);

    // byte del trozo en curso para la direccion leida
    reg [7:0] sb;
    always @(*) begin
        sb = 8'h00;
        case (act)
        A_ION: begin
            if (ofs == 8'd0) sb = 8'hF3;                                    // DI
            else case (vr)
                V_LOOP: sb = (ofs == 8'd1) ? 8'h18 : 8'hFE;                // JR $
                V_ERR:  sb = (ofs == 8'd1) ? 8'h37 : 8'hC9;                // SCF / RET
                V_PASS: sb = (ofs == 8'd1) ? 8'hC3 : (ofs == 8'd2) ? 8'hE1 : 8'h00;   // JP 00E1h
                default: case (ofs)                                        // V_FAST
                    8'd1: sb = 8'h3E;  8'd2: sb = 8'h0E;                   // LD A,0Eh
                    8'd3: sb = 8'hD3;  8'd4: sb = 8'hA0;                   // OUT (A0h),A
                    8'd5: sb = 8'h3E;  8'd6: sb = 8'h08;                   // LD A,8
                    8'd7: sb = 8'hD3;  8'd8: sb = 8'hAB;                   // OUT (ABh),A   (PC4 = 0: motor en marcha)
                    8'd9: sb = 8'hB7;                                      // OR A          (CY = 0)
                    default: sb = 8'hC9;                                   // RET
                    endcase
            endcase
        end
        A_IN: case (vr)
            V_LOOP: sb = (ofs == 8'd0) ? 8'h18 : 8'hFE;
            V_ERR:  sb = (ofs == 8'd0) ? 8'h37 : 8'hC9;
            default: sb = (ofs == 8'd0) ? 8'h3E : (ofs == 8'd1) ? byte_v : (ofs == 8'd2) ? 8'hB7 : 8'hC9;   // LD A,nn / OR A / RET
            endcase
        A_IOF: case (vr)
            V_LOOP: sb = (ofs == 8'd0) ? 8'h18 : 8'hFE;
            default: sb = (ofs == 8'd0) ? 8'hC3 : (ofs == 8'd1) ? 8'hE7 : 8'h00;   // JP 00E7h
            endcase
        default: sb = 8'h00;
        endcase
    end
    assign ovr = (act != A_NO) && rd_now && in_win;
    assign dat = sb;

    // ultimo byte de cada variante (al leerlo se acaba el trozo)
    function [7:0] last_ofs(input [1:0] a, input [2:0] v);
        case (a)
        A_ION:   last_ofs = (v == V_FAST) ? 8'd10 : (v == V_PASS) ? 8'd3 : (v == V_ERR) ? 8'd2 : 8'hFF;
        A_IN:    last_ofs = (v == V_DATA) ? 8'd3 : (v == V_ERR) ? 8'd1 : 8'hFF;
        A_IOF:   last_ofs = (v == V_PASS) ? 8'd2 : 8'hFF;
        default: last_ofs = 8'hFF;
        endcase
    endfunction

    // decision de TAPIN con lo que hay en la cabeza de la FIFO
    wire [1:0] tb_kind = tb_ent[31:30];

    always @(posedge clk) begin
        if (!rst_n) begin
            act <= A_NO; vr <= V_NONE; base <= 8'h00; byte_v <= 8'h00; fin <= 1'b0; skip_a <= 8'h00; skip_v <= 1'b0;
            tmo <= {TMO_W{1'b0}}; rd_d <= 1'b0; tb_pop <= 1'b0; seq <= 3'd0; kind <= 2'd0;
        end else begin
            rd_d <= rd_now;
            tb_pop <= 1'b0;
            if (vr == V_LOOP && act != A_NO) begin if (!timeout) tmo <= tmo + 1'b1; end
            else tmo <= {TMO_W{1'b0}};

            if (rd_start) begin
                if (act != A_NO && !fin) begin
                    // ---- dentro del trozo: decisiones en las busquedas de codigo. Una lectura fuera de la ventana (la pila,
                    //      una interrupcion con EI) no cambia nada: el trozo sigue hasta su ultimo byte ----
                    if (in_win && !m1_n) begin
                        if (act == A_ION && ofs == 8'd1) begin
                            if (!answered && !timeout) vr <= V_LOOP;
                            else if (!answered)        vr <= V_ERR;                   // el ARM no contesta: error de E/S (la BIOS de verdad no: el ARM podria contestar tarde y dejar la cinta en bytes)
                            else if (brk)              vr <= V_ERR;
                            else case (res)
                                2'd0: vr <= V_FAST;
                                2'd1: vr <= V_ERR;
                                default: vr <= V_PASS;
                            endcase
                        end else if (act == A_IN && ofs == 8'd0) begin
                            if (brk) vr <= V_ERR;
                            else if (tb_have && tb_kind == 2'd0) begin vr <= V_DATA; byte_v <= tb_ent[7:0]; tb_pop <= 1'b1; end
                            else if (tb_have && tb_kind == 2'd1) vr <= V_ERR;
                            else if (timeout) vr <= V_ERR;
                            else vr <= V_LOOP;                                         // vacia (o relleno que se va a tirar)
                        end else if (act == A_IOF && ofs == 8'd0) begin
                            vr <= (answered || timeout) ? V_PASS : V_LOOP;
                        end
                    end
                    if (in_win && ofs == last_ofs(act, vr)) begin
                        fin <= 1'b1;
                        if (act == A_ION && vr == V_PASS) begin skip_a <= 8'hE1; skip_v <= 1'b1; end
                        if (act == A_IOF && vr == V_PASS) begin skip_a <= 8'hE7; skip_v <= 1'b1; end
                    end
                end else begin
                    // ---- fuera de un trozo (o recien acabado): se acaba y se mira si empieza otro ----
                    act <= A_NO; fin <= 1'b0; vr <= V_NONE;
                    if (!m1_n) begin
                        if (skip_v) skip_v <= 1'b0;
                        if (skip_v && skip_a == addr[7:0] && in_page) begin
                            // el JP de vuelta: esta busqueda es la de la BIOS
                        end else if (en && in_page && addr[7:0] == 8'hE1) begin
                            act <= A_ION; base <= 8'hE1; vr <= V_NONE; seq <= seq + 3'd1; kind <= 2'd1;
                        end else if (en && fast && in_page && addr[7:0] == 8'hE4) begin
                            act <= A_IN; base <= 8'hE4;
                            if (brk) vr <= V_ERR;
                            else if (tb_have && tb_kind == 2'd0) begin vr <= V_DATA; byte_v <= tb_ent[7:0]; tb_pop <= 1'b1; end
                            else if (tb_have && tb_kind == 2'd1) vr <= V_ERR;
                            else vr <= V_LOOP;
                        end else if (en && fast && in_page && addr[7:0] == 8'hE7) begin
                            act <= A_IOF; base <= 8'hE7; vr <= V_LOOP; seq <= seq + 3'd1; kind <= 2'd3;
                        end
                    end
                end
            end
        end
    end
endmodule
