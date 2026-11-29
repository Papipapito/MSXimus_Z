// cpc_video.v — RAM de cuadro del perfil CPC y barrido para el puente HDMI (15/11/2026)
//
// Es zx_video.v con otra entrada: en vez de que la maquina diga la coordenada de cada punto, esta capturando la salida
// de color del Gate Array (un punto por cada ce16, 16 MHz: en el modo 2 un punto del CPC, en el 1 dos ce16 por punto, en
// el 0 cuatro) y la coloca por el SINCRONISMO, no por el CRTC: la columna se cuenta desde la subida de HSYNC del Gate Array y
// la linea desde la subida de su VSYNC (que a su vez cuenta HSYNC), como un monitor. Asi los trucos de CRTC (R2/R7, cambios de
// anchura, rasters) salen donde saldrian en un monitor de verdad y no donde el programa creyo que estaba la pantalla.
//
// Ventana capturada: 640 columnas (XOFF..XOFF+639 ce16 despues de la subida de HSYNC) x 240 lineas (YOFF..YOFF+239 lineas
// despues de la subida de VSYNC). Con la pantalla normal del firmware (R1 = 40 caracteres de 16 ce16, R6 = 25 filas) las 640
// columnas son exactamente la zona de imagen (sin borde lateral) y las 240 lineas llevan 20 de borde arriba y 20 abajo.
// Cada punto es el color del Gate Array en los 27 que sabe sacar (tres niveles por canal: 0, 50 % o 100 %): se guarda su
// indice de 5 bits (r*9 + g*3 + b, niveles 0/1/2) y la paleta lo pasa a RGB a la salida (los valores de color_mix.sv del core).
//
// Del otro lado (clk_r = 85,909 MHz, con el mismo habilitador ce que usa el V9968: 1 de cada 2 ciclos) se fabrica un barrido
// con la MISMA forma que el del V9968, que es lo que sabe capturar msx2hdmi_v9968 (ver zx_video.v): HS y VS activos a 1,
// 640 columnas por linea (aqui cada columna es un punto distinto) y 480 lineas (cada linea, dos veces), a 1.368 puntos por
// linea. Un cuadro de salida arranca con el pulso frame (fin de la ventana) y dura ~15,4 ms; el escritor va 4,6 ms por detras
// del lector (las 72 lineas que sobran del cuadro de 312) y a la misma cadencia, asi que nunca lo adelanta: sin rotura.
// El paso a 60 Hz lo hace despues el frame buffer del puente (v9990_fb), que corre libre.

module cpc_video #(
    parameter [10:0] XOFF = 11'd270,   // ce16 entre la subida de HSYNC del GA y la primera columna capturada (medido con el firmware: la imagen de 40 caracteres empieza en 271 en los modos 0 y 1 y en 270 en el 2)
    parameter [9:0]  YOFF = 10'd50     // lineas entre la subida de VSYNC del GA y la primera linea capturada (la imagen empieza 20 lineas despues)
) (
    input  wire        clk_w,        // clk_54m
    input  wire        ce16,         // pulso de 1 ciclo de clk_w: hay un punto nuevo del Gate Array
    input  wire        hs_in,        // HSYNC del Gate Array
    input  wire        vs_in,        // VSYNC del Gate Array
    input  wire [1:0]  r_in,         // {nivel 100 %, apagado a 50 %}: el formato {RED, RED_OE_N} del GA
    input  wire [1:0]  g_in,
    input  wire [1:0]  b_in,
    input  wire        clk_r,        // clk_86
    input  wire        resetn_r,     // rst86_n
    input  wire        ce,           // ce86 (1 de cada 2 ciclos)
    output wire [5:0]  r,
    output wire [5:0]  g,
    output wire [5:0]  b,
    output wire        hs,           // activo alto
    output wire        vs,           // activo alto
    output wire        blank,        // 1 = sin imagen
    output wire [9:0]  lines_o,      // (telemetria / banco) lineas contadas en el ultimo cuadro, de VSYNC a VSYNC
    output wire [15:0] cols_o        // (telemetria / banco) ce16 por linea de la ultima linea, de HSYNC a HSYNC
);
    // ------------------------------------------------------------------ captura anclada al sincronismo
    // nivel 0 / 1 / 2 de cada canal: {RED, RED_OE_N} = 00 -> 0 ; x1 -> 1 (50 %) ; 10 -> 2 (100 %)
    function [1:0] niv(input [1:0] c);
        niv = c[0] ? 2'd1 : (c[1] ? 2'd2 : 2'd0);
    endfunction
    wire [1:0] nr = niv(r_in), ng = niv(g_in), nb = niv(b_in);
    wire [4:0] idx = {3'd0, nr} * 5'd9 + {3'd0, ng} * 5'd3 + {3'd0, nb};

    reg         hs_d = 1'b0, vs_d = 1'b0;
    reg  [10:0] xc = 11'd0;                      // ce16 desde la subida de HSYNC (se satura)
    reg  [9:0]  yc = 10'd0;                      // lineas desde la subida de VSYNC
    reg  [9:0]  nl = 10'd0;
    reg  [9:0]  nlines = 10'd0;
    reg  [15:0] ncols = 16'd0, cols_last = 16'd0;
    wire        hs_up = hs_in & ~hs_d;
    wire        vs_up = vs_in & ~vs_d;
    wire [9:0]  yc_n  = yc + 10'd1;
    reg         fr_r = 1'b0;
    always @(posedge clk_w) begin
        fr_r <= 1'b0;
        if (ce16) begin
            hs_d <= hs_in;
            vs_d <= vs_in;
            ncols <= ncols + 16'd1;
            if (hs_up) begin
                xc <= 11'd0;
                cols_last <= ncols; ncols <= 16'd1;
                if (vs_up)                  begin yc <= 10'd0; nlines <= nl; nl <= 10'd0; end
                else if (yc >= 10'd400)     begin yc <= 10'd0; nlines <= nl; nl <= 10'd0; end    // sin VSYNC: se sigue con un cuadro propio
                else                        begin yc <= yc_n;  nl <= nl + 10'd1; end
                if (!vs_up && yc_n == YOFF + 10'd240) fr_r <= 1'b1;                    // fin de la ventana: cuadro terminado
            end else begin
                if (xc != 11'h7FF) xc <= xc + 11'd1;
                if (vs_up) begin yc <= 10'd0; nlines <= nl; nl <= 10'd0; end
            end
        end
    end
    assign lines_o = nlines;
    assign cols_o  = cols_last;

    wire [10:0] xw    = xc - XOFF;               // columna dentro de la ventana
    wire [9:0]  yw    = yc - YOFF;
    wire        x_ok  = (xc >= XOFF) && (xw < 11'd640);
    wire        y_ok  = (yc >= YOFF) && (yw < 10'd240);
    reg         we_q = 1'b0;
    reg  [17:0] wa_q = 18'd0;
    reg  [4:0]  wc_q = 5'd0;
    wire [17:0] waddr = {8'd0, yw} * 18'd640 + {7'd0, xw};
    always @(posedge clk_w) begin
        we_q <= ce16 && x_ok && y_ok;
        wa_q <= waddr;
        wc_q <= idx;
    end

    // ------------------------------------------------------------------ RAM de cuadro (doble reloj)
    (* ram_style = "block" *) reg [4:0] fb [0:153599];
    always @(posedge clk_w) if (we_q) fb[wa_q] <= wc_q;

    // pulso de cuadro -> dominio de lectura (conmutador + 3 biestables)
    reg ftgl = 1'b0;
    always @(posedge clk_w) if (fr_r) ftgl <= ~ftgl;
    (* ASYNC_REG = "TRUE" *) reg [2:0] fs = 3'b000;
    always @(posedge clk_r) fs <= {fs[1:0], ftgl};
    wire ftrig = fs[2] ^ fs[1];

    // ------------------------------------------------------------------ barrido de salida
    localparam [10:0] HT     = 11'd1368;     // puntos por linea (los del V9968 doblado: ~31,4 kHz)
    localparam [10:0] HS_W   = 11'd16;       // HS a 1
    localparam [10:0] H_ACT  = 11'd48;       // primer punto con imagen
    localparam [9:0]  V_PRE  = 10'd4;        // lineas sin imagen al principio (VS en las dos primeras)
    localparam [9:0]  V_ACT  = 10'd480;

    reg         run = 1'b0, pend = 1'b0;
    reg  [10:0] ht = 11'd0;
    reg  [9:0]  vl = 10'd0;
    reg  [17:0] lbase = 18'd0;               // primera direccion de la linea nativa en curso
    wire        h_end = (ht == HT - 11'd1);
    wire        v_act = (vl >= V_PRE);
    wire [9:0]  va    = vl - V_PRE;          // 0..479
    wire        h_act = (ht >= H_ACT) && (ht < H_ACT + 11'd640);
    wire [10:0] hx    = ht - H_ACT;          // 0..639

    // etapa A: lo que toca en (ht, vl)
    reg         hs_a = 1'b0, vs_a = 1'b0, act_a = 1'b0;
    reg  [17:0] ra = 18'd0;
    // etapa B: el punto que sale
    reg         hs_b = 1'b0, vs_b = 1'b0, act_b = 1'b0;
    reg  [4:0]  fb_q = 5'd0;
    reg  [5:0]  r_b = 6'd0, g_b = 6'd0, b_b = 6'd0;
    always @(posedge clk_r) fb_q <= fb[ra];

    // paleta del Gate Array (color_mix.sv de Amstrad_MiSTer, de grimware.org): indice r*9 + g*3 + b -> {R, G, B} de 6 bits
    function [17:0] palf(input [4:0] i);
    begin
        case (i)
        5'd0:  palf = {6'd0,  6'd0,  6'd0};      // 000201
        5'd1:  palf = {6'd0,  6'd0,  6'd26};     // 00026B
        5'd2:  palf = {6'd3,  6'd0,  6'd61};     // 0C02F4
        5'd3:  palf = {6'd0,  6'd30, 6'd0};      // 027801
        5'd4:  palf = {6'd0,  6'd30, 6'd26};     // 007868
        5'd5:  palf = {6'd3,  6'd30, 6'd61};     // 0C7BF4
        5'd6:  palf = {6'd0,  6'd60, 6'd0};      // 02F001
        5'd7:  palf = {6'd0,  6'd60, 6'd26};     // 00F36B
        5'd8:  palf = {6'd3,  6'd60, 6'd60};     // 0FF3F2
        5'd9:  palf = {6'd27, 6'd0,  6'd0};      // 6C0201
        5'd10: palf = {6'd26, 6'd0,  6'd26};     // 690268
        5'd11: palf = {6'd27, 6'd0,  6'd60};     // 6C02F2
        5'd12: palf = {6'd27, 6'd30, 6'd0};      // 6E7B01
        5'd13: palf = {6'd27, 6'd31, 6'd26};     // 6E7D6B
        5'd14: palf = {6'd27, 6'd30, 6'd61};     // 6E7BF6
        5'd15: palf = {6'd28, 6'd61, 6'd1};      // 71F504
        5'd16: palf = {6'd28, 6'd60, 6'd26};     // 71F36B
        5'd17: palf = {6'd28, 6'd60, 6'd61};     // 71F3F4
        5'd18: palf = {6'd60, 6'd1,  6'd1};      // F30506
        5'd19: palf = {6'd60, 6'd0,  6'd26};     // F00268
        5'd20: palf = {6'd60, 6'd0,  6'd61};     // F302F4
        5'd21: palf = {6'd60, 6'd31, 6'd3};      // F37D0D
        5'd22: palf = {6'd60, 6'd31, 6'd26};     // F37D6B
        5'd23: palf = {6'd62, 6'd32, 6'd62};     // FA80F9
        5'd24: palf = {6'd60, 6'd60, 6'd3};      // F3F30D
        5'd25: palf = {6'd60, 6'd60, 6'd27};     // F3F36D
        5'd26: palf = {6'd63, 6'd60, 6'd62};     // FFF3F9
        default: palf = 18'd0;
        endcase
    end
    endfunction
    wire [17:0] pal = palf(fb_q);

    always @(posedge clk_r or negedge resetn_r) begin
        if (!resetn_r) begin
            run <= 1'b0; pend <= 1'b0; ht <= 11'd0; vl <= 10'd0; lbase <= 18'd0;
            hs_a <= 1'b0; vs_a <= 1'b0; act_a <= 1'b0; ra <= 18'd0;
            hs_b <= 1'b0; vs_b <= 1'b0; act_b <= 1'b0;
            r_b <= 6'd0; g_b <= 6'd0; b_b <= 6'd0;
        end else begin
            if (ce) begin
                if (!run) begin
                    if (pend) begin
                        run <= 1'b1; pend <= 1'b0;
                        ht <= 11'd0; vl <= 10'd0; lbase <= 18'd0;
                    end
                end else if (h_end) begin
                    ht <= 11'd0;
                    if (v_act && va[0]) lbase <= lbase + 18'd640;        // tras la segunda copia, la linea siguiente
                    if (vl == V_PRE + V_ACT - 10'd1) run <= 1'b0;
                    else                             vl <= vl + 10'd1;
                end else
                    ht <= ht + 11'd1;

                hs_a  <= run && (ht < HS_W);
                vs_a  <= run && (vl < 10'd2);
                act_a <= run && v_act && h_act;
                ra    <= lbase + {7'd0, hx};

                hs_b  <= hs_a;
                vs_b  <= vs_a;
                act_b <= act_a;
                r_b   <= pal[17:12];
                g_b   <= pal[11:6];
                b_b   <= pal[5:0];
            end
            if (ftrig) pend <= 1'b1;
        end
    end
    assign r = act_b ? r_b : 6'd0;
    assign g = act_b ? g_b : 6'd0;
    assign b = act_b ? b_b : 6'd0;
    assign hs = hs_b;
    assign vs = vs_b;
    assign blank = ~act_b;
endmodule
