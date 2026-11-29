// zx_video.v — RAM de cuadro del perfil ZX y barrido para el puente HDMI (14/11/2026)
//
// El Spectrum (zx_spectrum.v, dominio clk_w = 54 MHz) escribe aqui cada punto visible con su coordenada: una ventana de
// 320 x 240 (pantalla de 256 x 192 con 32 puntos de borde a los lados y 24 lineas arriba y abajo), 4 bits por punto
// {brillo, G, R, B}. Al acabar cada cuadro da un pulso (frame).
//
// Del otro lado (clk_r = 85,909 MHz, con el mismo habilitador de punto ce que usa el V9968: 1 de cada 2 ciclos) este
// modulo fabrica un barrido con la MISMA forma que el del V9968, que es lo que sabe capturar msx2hdmi_v9968:
//   - HS y VS activos a 1; el puente pone a cero su contador de lineas en la subida de VS y cuenta una linea por cada
//     subida de HS; la columna 0 es el primer punto sin blank tras la subida de HS.
//   - 640 columnas por linea (cada punto del Spectrum, dos columnas) y 480 lineas (cada linea, dos veces; el puente se
//     queda con la primera de cada pareja): 240 lineas nativas.
// Un cuadro de salida arranca con el pulso frame y dura 484 lineas de 1368 puntos (~15,4 ms), menos que un cuadro del
// Spectrum (20 ms), asi que a velocidad normal sale un cuadro por cada cuadro de la maquina, y el lector va siempre por
// delante del escritor (no hay rotura de imagen). Con el turbo de carga la maquina hace varios cuadros en ese tiempo: los
// pulsos que llegan con un cuadro de salida a medias se quedan en uno pendiente.
// El paso a 60 Hz lo hace despues el frame buffer del puente (v9990_fb), que corre libre.

module zx_video (
    input  wire        clk_w,        // clk_54m
    input  wire        we,
    input  wire [8:0]  x,            // 0..319
    input  wire [7:0]  y,            // 0..239
    input  wire [3:0]  c,            // {brillo, G, R, B}
    input  wire        frame,        // pulso: cuadro terminado
    input  wire        clk_r,        // clk_86
    input  wire        resetn_r,     // rst86_n
    input  wire        ce,           // ce86 (1 de cada 2 ciclos)
    output wire [5:0]  r,
    output wire [5:0]  g,
    output wire [5:0]  b,
    output wire        hs,           // activo alto
    output wire        vs,           // activo alto
    output wire        blank         // 1 = sin imagen
);
    // ------------------------------------------------------------------ RAM de cuadro (doble reloj)
    (* ram_style = "block" *) reg [3:0] fb [0:76799];
    wire [16:0] waddr = {1'b0, y, 8'b0} + {3'b000, y, 6'b0} + {8'd0, x};      // y x 320 + x
    reg         we_q = 1'b0;
    reg  [16:0] wa_q = 17'd0;
    reg  [3:0]  wc_q = 4'd0;
    always @(posedge clk_w) begin
        we_q <= we && (x < 9'd320) && (y < 8'd240);
        wa_q <= waddr;
        wc_q <= c;
        if (we_q) fb[wa_q] <= wc_q;
    end

    // pulso de cuadro -> dominio de lectura (conmutador + 3 biestables)
    reg ftgl = 1'b0;
    always @(posedge clk_w) if (frame) ftgl <= ~ftgl;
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
    reg  [16:0] lbase = 17'd0;               // primera direccion de la linea nativa en curso
    wire        h_end = (ht == HT - 11'd1);
    wire        v_act = (vl >= V_PRE);
    wire [9:0]  va    = vl - V_PRE;          // 0..479
    wire        h_act = (ht >= H_ACT) && (ht < H_ACT + 11'd640);
    wire [10:0] hx    = ht - H_ACT;          // 0..639

    // etapa A: lo que toca en (ht, vl)
    reg         hs_a = 1'b0, vs_a = 1'b0, act_a = 1'b0;
    reg  [16:0] ra = 17'd0;
    // etapa B: el punto que sale
    reg         hs_b = 1'b0, vs_b = 1'b0, act_b = 1'b0;
    reg  [3:0]  fb_q = 4'd0;
    reg  [5:0]  r_b = 6'd0, g_b = 6'd0, b_b = 6'd0;
    always @(posedge clk_r) fb_q <= fb[ra];

    wire [5:0] lvl = fb_q[3] ? 6'd63 : 6'd53;        // brillo: FFh; normal: D7h
    always @(posedge clk_r or negedge resetn_r) begin
        if (!resetn_r) begin
            run <= 1'b0; pend <= 1'b0; ht <= 11'd0; vl <= 10'd0; lbase <= 17'd0;
            hs_a <= 1'b0; vs_a <= 1'b0; act_a <= 1'b0; ra <= 17'd0;
            hs_b <= 1'b0; vs_b <= 1'b0; act_b <= 1'b0;
            r_b <= 6'd0; g_b <= 6'd0; b_b <= 6'd0;
        end else begin
            if (ce) begin
                if (!run) begin
                    if (pend) begin
                        run <= 1'b1; pend <= 1'b0;
                        ht <= 11'd0; vl <= 10'd0; lbase <= 17'd0;
                    end
                end else if (h_end) begin
                    ht <= 11'd0;
                    if (v_act && va[0]) lbase <= lbase + 17'd320;        // tras la segunda copia, la linea siguiente
                    if (vl == V_PRE + V_ACT - 10'd1) run <= 1'b0;
                    else                             vl <= vl + 10'd1;
                end else
                    ht <= ht + 11'd1;

                hs_a  <= run && (ht < HS_W);
                vs_a  <= run && (vl < 10'd2);
                act_a <= run && v_act && h_act;
                ra    <= lbase + {8'd0, hx[9:1]};

                hs_b  <= hs_a;
                vs_b  <= vs_a;
                act_b <= act_a;
                r_b   <= fb_q[1] ? lvl : 6'd0;
                g_b   <= fb_q[2] ? lvl : 6'd0;
                b_b   <= fb_q[0] ? lvl : 6'd0;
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
