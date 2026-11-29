// cpc_fdd_axi.v — los discos del perfil CPC: lleva las imagenes .DSK/.EDSK desde la DDR al controlador u765 del core (y las escrituras de vuelta)
// (16/11/2026)
//
// El u765 de Amstrad_MiSTer (fpga/cpc/mister/u765) habla con "la SD" por bloques de 512 bytes (sd_lba / sd_rd / sd_wr / sd_ack / sd_buff_*), el
// protocolo del hps_io del MiSTer. Aqui ese lado lo atiende un maestro AXI3 de 64 bits (HP0 del PS, a clk_54m) contra las imagenes enteras, que
// el companion (cpc.c) deja en la DDR: la lba del u765 es relativa a la imagen, asi que la direccion es base_de_la_unidad + 512 * lba.
//
// El ARM manda y recibe por dos bloques de 32 bytes en la DDR (CB = 0x1FA00000, justo tras la imagen de B; zona sin cache en el companion, mmu.c) que este modulo sondea cada ~1 ms:
//   CONTROL, en CB (el ARM escribe; vale solo con la clave en la palabra 0):
//     +0x00 clave 0xFDC0C7A1   +0x04 {generacion B[31:16], generacion A[15:0]}: cada cambio = un montaje nuevo (o la expulsion, con tamano 0)
//     +0x08 base de A (direccion de la DDR)   +0x0C tamano de A en bytes (0 = sin disco)
//     +0x10 base de B                         +0x14 tamano de B
//     +0x18 banderas: bit 0 = A protegido, bit 1 = B protegido   +0x1C {ack B[31:16], ack A[15:0]}: cada cambio pone a cero el rango sucio de la unidad
//   ESTADO, en CB + 0x40 (lo escribe el PL, tras cada montaje o escritura):
//     +0x00 'FDC1' (0x31434446)  +0x04 {generacion B vista, generacion A vista}
//     +0x08 escrituras de bloques a A (cuenta de 32 bits)   +0x0C idem a B
//     +0x10 lba minima escrita en A (0xFFFFFFFF = ninguna)  +0x14 lba maxima de A (los bloques de 512 bytes tocados desde el ultimo ack)
//     +0x18 minima de B   +0x1C maxima de B
// Imagenes de hasta 1 MB - 1 KB (el hueco de la DDR de cada unidad es de 1 MB). Una lba fuera de la imagen se lee como ceros y no se escribe.
// El u765 sube sd_rd (o sd_wr) con sd_lba y espera sd_ack (nivel); durante sd_ack sube los datos con sd_buff_wr / sd_buff_addr / sd_buff_dout
// (lectura) o los toma de sd_buff_din (escritura, 1 ciclo de retardo del RAM del u765).
module cpc_fdd_axi #(
    parameter [31:0] CB     = 32'h1FA0_0000,
    parameter        PERIOD = 54000                 // ciclos entre lecturas del bloque de control (~1 ms a 54 MHz)
) (
    input  wire        clk,
    input  wire        rst_n,
    // lado del u765
    input  wire [31:0] sd_lba,
    input  wire [1:0]  sd_rd,
    input  wire [1:0]  sd_wr,
    output reg         sd_ack,
    output reg  [8:0]  sd_buff_addr,
    output reg  [7:0]  sd_buff_dout,
    input  wire [7:0]  sd_buff_din,
    output reg         sd_buff_wr,
    output reg  [1:0]  img_mounted,
    output reg  [31:0] img_size,
    output reg         img_wp,
    output reg  [1:0]  ready,
    output wire [31:0] dbg,                         // {escrituras A[15:0], escrituras B[15:0]} (depuracion)
    // maestro AXI3 (HP0, 64 bits)
    output wire [5:0]  M_AWID,   output reg  [31:0] M_AWADDR, output reg  [3:0] M_AWLEN, output wire [2:0] M_AWSIZE,
    output wire [1:0]  M_AWBURST, output wire [1:0] M_AWLOCK, output wire [3:0] M_AWCACHE, output wire [2:0] M_AWPROT,
    output wire [3:0]  M_AWQOS,  output reg  M_AWVALID, input  wire M_AWREADY,
    output wire [5:0]  M_WID,    output reg  [63:0] M_WDATA, output wire [7:0] M_WSTRB, output reg M_WLAST, output reg M_WVALID, input wire M_WREADY,
    input  wire [5:0]  M_BID,    input  wire [1:0]  M_BRESP, input  wire M_BVALID, output reg M_BREADY,
    output wire [5:0]  M_ARID,   output reg  [31:0] M_ARADDR, output reg  [3:0] M_ARLEN, output wire [2:0] M_ARSIZE,
    output wire [1:0]  M_ARBURST, output wire [1:0] M_ARLOCK, output wire [3:0] M_ARCACHE, output wire [2:0] M_ARPROT,
    output wire [3:0]  M_ARQOS,  output reg  M_ARVALID, input  wire M_ARREADY,
    input  wire [5:0]  M_RID,    input  wire [63:0] M_RDATA, input  wire [1:0] M_RRESP, input wire M_RLAST, input wire M_RVALID, output reg M_RREADY
);
    assign M_AWID = 6'd0;  assign M_AWSIZE = 3'd3;  assign M_AWBURST = 2'd1;  assign M_AWLOCK = 2'd0;  assign M_AWCACHE = 4'd0;
    assign M_AWPROT = 3'd0;  assign M_AWQOS = 4'd0;  assign M_WID = 6'd0;  assign M_WSTRB = 8'hFF;
    assign M_ARID = 6'd0;  assign M_ARSIZE = 3'd3;  assign M_ARBURST = 2'd1;  assign M_ARLOCK = 2'd0;  assign M_ARCACHE = 4'd0;
    assign M_ARPROT = 3'd0;  assign M_ARQOS = 4'd0;

    localparam [31:0] KEY = 32'hFDC0_C7A1;
    localparam [31:0] MAXSZ = 32'h000F_FC00;        // 1 MB - 1 KB

    localparam [4:0] S_IDLE = 5'd0,  S_CAR = 5'd1,  S_CR = 5'd2,   S_MNT = 5'd3,
                     S_RAR = 5'd4,   S_RR = 5'd5,   S_RE = 5'd6,   S_FIN = 5'd7,
                     S_WAW = 5'd8,   S_WG = 5'd9,   S_WP = 5'd10,  S_WW = 5'd11,  S_WB = 5'd12,
                     S_SAW = 5'd13,  S_SW = 5'd14,  S_SB = 5'd15,  S_ZR = 5'd16;
    reg [4:0]  st = S_IDLE;

    // ---- lo que dice el ARM
    reg [63:0] cw [0:3];                            // las 4 palabras de 64 bits del bloque de control
    reg [15:0] genA_s = 16'd0, genB_s = 16'd0;      // generaciones montadas
    reg [15:0] ackA_s = 16'd0, ackB_s = 16'd0;
    reg [31:0] baseA = 32'd0, baseB = 32'd0;        // base de cada unidad (la del ultimo montaje)
    reg [31:0] sizeA = 32'd0, sizeB = 32'd0;
    reg [1:0]  mnt_d = 2'd0;                        // unidad que se esta montando
    reg [2:0]  mnt_c = 3'd0;
    // ---- estado hacia el ARM
    reg [31:0] wrA = 32'd0, wrB = 32'd0, minA = 32'hFFFF_FFFF, maxA = 32'd0, minB = 32'hFFFF_FFFF, maxB = 32'd0;
    reg        st_dirty = 1'b1;
    assign dbg = {wrA[15:0], wrB[15:0]};

    reg [31:0] tmr = 32'd0;
    reg        ctl_ok = 1'b0;
    reg [1:0]  cnt_r = 2'd0;                        // palabra del bloque de control que llega
    // ---- peticion del u765 en curso
    reg        q_d = 1'b0, q_w = 1'b0, q_oor = 1'b0;
    reg [31:0] q_lba = 32'd0, q_addr = 32'd0;
    reg [1:0]  q_b = 2'd0;                          // rafaga (4 de 128 bytes)
    reg [63:0] sh = 64'd0;
    reg [3:0]  k = 4'd0;
    reg [5:0]  beat = 6'd0;                         // beat de 8 bytes dentro del sector (0..63)
    reg        r_last = 1'b0;
    reg [63:0] gath = 64'd0;
    reg [1:0]  sbeat = 2'd0;
    reg [3:0]  fin_c = 4'd0;
    reg        p_vac = 1'b0;

    wire [31:0] ba = q_d ? baseB : baseA;

    always @(posedge clk) begin
        sd_buff_wr <= 1'b0;
        img_mounted <= (mnt_c != 3'd0) ? ((mnt_d[0]) ? 2'b01 : 2'b10) : 2'b00;
        if (!rst_n) begin
            st <= S_IDLE; sd_ack <= 1'b0; M_AWVALID <= 1'b0; M_WVALID <= 1'b0; M_BREADY <= 1'b0; M_ARVALID <= 1'b0; M_RREADY <= 1'b0;
            img_mounted <= 2'b00; img_size <= 32'd0; img_wp <= 1'b0; ready <= 2'b00; sd_buff_addr <= 9'd0; sd_buff_dout <= 8'd0;
            genA_s <= 16'd0; genB_s <= 16'd0; ackA_s <= 16'd0; ackB_s <= 16'd0; baseA <= 32'd0; baseB <= 32'd0; sizeA <= 32'd0; sizeB <= 32'd0;
            wrA <= 32'd0; wrB <= 32'd0; minA <= 32'hFFFF_FFFF; maxA <= 32'd0; minB <= 32'hFFFF_FFFF; maxB <= 32'd0;
            st_dirty <= 1'b1; tmr <= 32'd0; mnt_c <= 3'd0; M_AWADDR <= 32'd0; M_ARADDR <= 32'd0; M_AWLEN <= 4'd0; M_ARLEN <= 4'd0;
            M_WDATA <= 64'd0; M_WLAST <= 1'b0;
        end else begin
            if (tmr != 32'd0) tmr <= tmr - 32'd1;
            if (mnt_c != 3'd0) mnt_c <= mnt_c - 3'd1;
            case (st)
            // ------------------------------------------------------------ reposo: peticiones del u765 primero, luego el bloque de control, luego el estado
            S_IDLE: begin
                sd_ack <= 1'b0;
                if ((sd_rd != 2'b00 || sd_wr != 2'b00) && !sd_ack) begin
                    q_d <= (sd_rd[1] | sd_wr[1]); q_w <= (sd_wr != 2'b00); q_lba <= sd_lba;
                    q_oor <= (|sd_lba[31:11]) | (((sd_rd[1] | sd_wr[1]) ? sizeB : sizeA) == 32'd0);
                    q_b <= 2'd0; beat <= 6'd0; sd_buff_addr <= 9'd0;
                    sd_ack <= 1'b1;
                    st <= S_ZR;
                end else if (tmr == 32'd0 && mnt_c == 3'd0) begin
                    M_ARADDR <= CB; M_ARLEN <= 4'd3; M_ARVALID <= 1'b1; cnt_r <= 2'd0; st <= S_CAR;
                end else if (st_dirty && mnt_c == 3'd0) begin
                    M_AWADDR <= CB + 32'h40; M_AWLEN <= 4'd3; M_AWVALID <= 1'b1; sbeat <= 2'd0; st_dirty <= 1'b0; st <= S_SAW;
                end
            end
            // ------------------------------------------------------------ lectura del bloque de control
            S_CAR: begin
                if (M_ARVALID && M_ARREADY) begin M_ARVALID <= 1'b0; M_RREADY <= 1'b1; st <= S_CR; end
            end
            S_CR: begin
                if (M_RVALID && M_RREADY) begin
                    cw[cnt_r] <= M_RDATA; cnt_r <= cnt_r + 2'd1;
                    if (M_RLAST) begin M_RREADY <= 1'b0; tmr <= PERIOD; st <= S_MNT; end
                end
            end
            // ------------------------------------------------------------ aplicar el bloque de control: montajes y acuses
            S_MNT: begin
                st <= S_IDLE;
                if (cw[0][31:0] == KEY) begin
                    if (cw[0][47:32] != genA_s) begin                           // montaje (o expulsion) de A
                        genA_s <= cw[0][47:32]; baseA <= cw[1][31:0];
                        sizeA <= (cw[1][63:32] <= MAXSZ) ? cw[1][63:32] : 32'd0;
                        img_size <= (cw[1][63:32] <= MAXSZ) ? cw[1][63:32] : 32'd0; img_wp <= cw[3][0];
                        ready[0] <= (cw[1][63:32] != 32'd0) && (cw[1][63:32] <= MAXSZ);
                        mnt_d <= 2'b01; mnt_c <= 3'd6;
                        minA <= 32'hFFFF_FFFF; maxA <= 32'd0; st_dirty <= 1'b1;
                    end else if (cw[0][63:48] != genB_s) begin                  // montaje de B (uno por vuelta: img_size es uno solo)
                        genB_s <= cw[0][63:48]; baseB <= cw[2][31:0];
                        sizeB <= (cw[2][63:32] <= MAXSZ) ? cw[2][63:32] : 32'd0;
                        img_size <= (cw[2][63:32] <= MAXSZ) ? cw[2][63:32] : 32'd0; img_wp <= cw[3][1];
                        ready[1] <= (cw[2][63:32] != 32'd0) && (cw[2][63:32] <= MAXSZ);
                        mnt_d <= 2'b10; mnt_c <= 3'd6;
                        minB <= 32'hFFFF_FFFF; maxB <= 32'd0; st_dirty <= 1'b1;
                    end
                    if (cw[3][47:32] != ackA_s) begin ackA_s <= cw[3][47:32]; minA <= 32'hFFFF_FFFF; maxA <= 32'd0; st_dirty <= 1'b1; end
                    if (cw[3][63:48] != ackB_s) begin ackB_s <= cw[3][63:48]; minB <= 32'hFFFF_FFFF; maxB <= 32'd0; st_dirty <= 1'b1; end
                end
            end
            // ------------------------------------------------------------ peticion del u765: lectura o escritura de un bloque de 512 bytes
            S_ZR: begin                                                         // la direccion de DDR de este bloque
                q_addr <= ba + {q_lba[10:0], 9'd0};
                if (q_oor) begin                                                // fuera de la imagen: ceros (y nada que escribir)
                    sh <= 64'd0; k <= 4'd0; r_last <= 1'b0;
                    st <= q_w ? S_FIN : S_RE;
                    fin_c <= 4'd0;
                end else if (q_w) begin
                    st <= S_WAW; M_AWADDR <= ba + {q_lba[10:0], 9'd0}; M_AWLEN <= 4'd15; M_AWVALID <= 1'b1;
                end else begin
                    st <= S_RAR; M_ARADDR <= ba + {q_lba[10:0], 9'd0}; M_ARLEN <= 4'd15; M_ARVALID <= 1'b1;
                end
            end
            // lectura: 4 rafagas de 16 beats de 8 bytes; cada beat sale a sd_buff_* en 8 ciclos (rready baja mientras tanto)
            S_RAR: begin
                if (M_ARVALID && M_ARREADY) begin M_ARVALID <= 1'b0; M_RREADY <= 1'b1; st <= S_RR; end
            end
            S_RR: begin
                if (M_RVALID && M_RREADY) begin
                    M_RREADY <= 1'b0; sh <= M_RDATA; r_last <= M_RLAST; k <= 4'd0; st <= S_RE;
                end
            end
            S_RE: begin
                sd_buff_wr <= 1'b1; sd_buff_dout <= sh[7:0]; sd_buff_addr <= {beat, k[2:0]};
                sh <= {8'd0, sh[63:8]}; k <= k + 4'd1;
                if (k[2:0] == 3'd7) begin
                    beat <= beat + 6'd1;
                    if (q_oor) begin
                        if (beat == 6'd63) begin st <= S_FIN; fin_c <= 4'd0; end
                    end else if (r_last) begin
                        if (q_b == 2'd3) begin st <= S_FIN; fin_c <= 4'd0; end
                        else begin
                            q_b <= q_b + 2'd1; M_ARADDR <= q_addr + {q_b + 2'd1, 7'd0}; M_ARLEN <= 4'd15; M_ARVALID <= 1'b1; st <= S_RAR;
                        end
                    end else begin
                        M_RREADY <= 1'b1; st <= S_RR;
                    end
                end
            end
            S_FIN: begin                                                         // deja pasar la ultima escritura de sd_buff_* y baja sd_ack
                fin_c <= fin_c + 4'd1;
                if (fin_c == 4'd6) begin sd_ack <= 1'b0; st <= S_IDLE; end
            end
            // escritura: por cada rafaga de 16 beats, AW, y por cada beat se juntan 8 bytes de sd_buff_din (retardo de 2 ciclos desde sd_buff_addr)
            S_WAW: begin
                if (M_AWVALID && M_AWREADY) begin M_AWVALID <= 1'b0; k <= 4'd0; st <= S_WG; end
            end
            S_WG: begin
                if (k < 4'd8) sd_buff_addr <= {beat, k[2:0]};
                if (k >= 4'd2) gath[{k[2:0] - 3'd2, 3'd0} +: 8] <= sd_buff_din;
                k <= k + 4'd1;
                if (k == 4'd9) st <= S_WP;
            end
            S_WP: begin
                M_WDATA <= gath; M_WVALID <= 1'b1; M_WLAST <= (beat[3:0] == 4'd15); st <= S_WW;
            end
            S_WW: begin
                if (M_WVALID && M_WREADY) begin
                    M_WVALID <= 1'b0; M_WLAST <= 1'b0; beat <= beat + 6'd1;
                    if (M_WLAST) begin M_BREADY <= 1'b1; st <= S_WB; end
                    else begin k <= 4'd0; st <= S_WG; end
                end
            end
            S_WB: begin
                if (M_BVALID && M_BREADY) begin
                    M_BREADY <= 1'b0;
                    if (q_b == 2'd3) begin
                        if (q_d) begin wrB <= wrB + 32'd1; if (q_lba < minB) minB <= q_lba; if (q_lba > maxB) maxB <= q_lba; end
                        else     begin wrA <= wrA + 32'd1; if (q_lba < minA) minA <= q_lba; if (q_lba > maxA) maxA <= q_lba; end
                        st_dirty <= 1'b1; st <= S_FIN; fin_c <= 4'd0;
                    end else begin
                        q_b <= q_b + 2'd1; M_AWADDR <= q_addr + {q_b + 2'd1, 7'd0}; M_AWLEN <= 4'd15; M_AWVALID <= 1'b1; st <= S_WAW;
                    end
                end
            end
            // ------------------------------------------------------------ estado hacia el ARM: 4 beats
            S_SAW: begin
                if (M_AWVALID && M_AWREADY) begin M_AWVALID <= 1'b0; st <= S_SW; end
            end
            S_SW: begin                                                          // un beat cada 2 ciclos: se carga, se entrega
                if (!M_WVALID) begin
                    M_WVALID <= 1'b1; M_WLAST <= (sbeat == 2'd3);
                    case (sbeat)
                    2'd0: M_WDATA <= {genB_s, genA_s, 32'h3143_4446};
                    2'd1: M_WDATA <= {wrB, wrA};
                    2'd2: M_WDATA <= {maxA, minA};
                    default: M_WDATA <= {maxB, minB};
                    endcase
                end else if (M_WREADY) begin
                    M_WVALID <= 1'b0; M_WLAST <= 1'b0;
                    if (sbeat == 2'd3) begin M_BREADY <= 1'b1; st <= S_SB; end
                    else sbeat <= sbeat + 2'd1;
                end
            end            S_SB: begin
                if (M_BVALID && M_BREADY) begin M_BREADY <= 1'b0; st <= S_IDLE; end
            end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule
