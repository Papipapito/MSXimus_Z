// axi_ddr_model.sv — una DDR de mentira para los bancos del disco del perfil CPC: esclavo AXI3 de 64 bits con rafagas, solo con las tres zonas que usa
// cpc_fdd_axi: el bloque de control y estado (0x1FA00000), la imagen de A (0x1F800000, 1 MB) y la de B (0x1F900000, 1 MB). Latencia de lectura LAT
// ciclos por rafaga. Todo el contenido es accesible por nombre desde el banco (ctl, dsk0, dsk1: palabras de 64 bits, little endian).
module axi_ddr_model #(parameter LAT = 12) (
    input  wire        clk,
    input  wire [31:0] araddr, input wire [3:0] arlen, input wire arvalid, output reg arready,
    output reg  [63:0] rdata,  output reg rlast, output reg rvalid, input wire rready,
    input  wire [31:0] awaddr, input wire [3:0] awlen, input wire awvalid, output reg awready,
    input  wire [63:0] wdata,  input wire [7:0] wstrb, input wire wlast, input wire wvalid, output reg wready,
    output reg         bvalid, input wire bready
);
    reg [63:0] ctl  [0:15];
    reg [63:0] dsk0 [0:131071];
    reg [63:0] dsk1 [0:131071];
    integer i;
    initial begin
        for (i = 0; i < 16; i = i + 1) ctl[i] = 64'd0;
        arready = 1'b0; rvalid = 1'b0; rlast = 1'b0; awready = 1'b0; wready = 1'b0; bvalid = 1'b0; rdata = 64'd0;
    end
    function automatic [63:0] rdw(input [31:0] a);
        begin
            case (a[31:20])
            12'h1F8: rdw = dsk0[a[19:3]];
            12'h1F9: rdw = dsk1[a[19:3]];
            12'h1FA: rdw = ctl[a[6:3]];
            default: rdw = 64'hDEAD_BEEF_DEAD_BEEF;
            endcase
        end
    endfunction
    task automatic wrw(input [31:0] a, input [63:0] d);
        begin
            case (a[31:20])
            12'h1F8: dsk0[a[19:3]] = d;
            12'h1F9: dsk1[a[19:3]] = d;
            12'h1FA: ctl[a[6:3]] = d;
            default: $display("  MAL: escritura AXI fuera de las zonas: %08x", a);
            endcase
        end
    endtask

    // ---- lectura
    reg [31:0] ra = 32'd0; reg [4:0] rn = 5'd0; reg [7:0] rw = 8'd0; reg [1:0] rs = 2'd0;
    always @(posedge clk) begin
        case (rs)
        2'd0: begin
            arready <= 1'b1;
            if (arvalid && arready) begin arready <= 1'b0; ra <= araddr; rn <= {1'b0, arlen}; rw <= LAT; rs <= 2'd1; end
        end
        2'd1: begin
            if (rw != 8'd0) rw <= rw - 8'd1;
            else begin rvalid <= 1'b1; rdata <= rdw(ra); rlast <= (rn == 5'd0); rs <= 2'd2; end
        end
        default: begin
            if (rvalid && rready) begin
                if (rn == 5'd0) begin rvalid <= 1'b0; rlast <= 1'b0; rs <= 2'd0; end
                else begin ra <= ra + 32'd8; rn <= rn - 5'd1; rdata <= rdw(ra + 32'd8); rlast <= (rn == 5'd1); end
            end
        end
        endcase
    end
    // ---- escritura
    reg [31:0] wa = 32'd0; reg [1:0] wst = 2'd0;
    always @(posedge clk) begin
        case (wst)
        2'd0: begin awready <= 1'b1; if (awvalid && awready) begin awready <= 1'b0; wa <= awaddr; wst <= 2'd1; wready <= 1'b1; end end
        2'd1: begin
            if (wvalid && wready) begin
                wrw(wa, wdata); wa <= wa + 32'd8;
                if (wlast) begin wready <= 1'b0; bvalid <= 1'b1; wst <= 2'd2; end
            end
        end
        default: begin if (bvalid && bready) begin bvalid <= 1'b0; wst <= 2'd0; end end
        endcase
    end
endmodule
