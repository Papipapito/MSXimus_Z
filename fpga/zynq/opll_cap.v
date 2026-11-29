// opll_cap.v -- captura de las escrituras de registro del OPLL (YM2413, MSX-MUSIC, puertos 7Ch/7Dh) para el MIDI-PAC del ARM.
// docs/tecnica/18-midi.md, apartado 14. SOLO MIRA el bus: no cambia nada de lo que ve el OPLL.
//
//   * Usa el mismo strobe que el OPLL (req_n, activo bajo, ya con la puerta de separacion del TR), a/din registrados en clk_54m.
//     La escritura se da por hecha al FINAL del strobe (flanco de subida de req_n), con el a0 y el dato del ultimo ciclo en que
//     estuvo activo (el dato es estable al final del OUT del Z80/R800).
//   * Lleva el latch de direccion del chip (escritura a 7Ch) y empareja: una escritura a 7Dh = un evento {registro[5:0], dato}.
//     Las direcciones >= 40h se descartan (el chip no tiene registros ahi).
//   * Sombra de los 64 registros (RAM distribuida), siempre al dia aunque no se capture: al pasar en de 0 a 1 se vuelcan los 64
//     por la misma salida (despues de los eventos en vivo que haya pendientes), para que el ARM conozca el estado.
//   * Salida con handshake: ev_v / ev_reg / ev_dat hasta que el buzon pulse take. El evento en vivo es de una sola plaza (la
//     separacion minima entre dos OUT a 7Dh es de cientos de ciclos de 54 MHz; el buzon lo recoge en unos pocos).
module opll_cap (
    input  wire       clk,         // clk_54m
    input  wire       rst_n,       // bus_reset_n
    input  wire       en,          // control del ARM: op_cap
    input  wire       req_n,       // strobe de escritura al OPLL (activo bajo)
    input  wire       a0,          // 0 = direccion (7Ch), 1 = dato (7Dh)
    input  wire [7:0] din,
    input  wire       take,        // el buzon ha recogido el evento en cabeza
    output wire       ev_v,
    output wire [5:0] ev_reg,
    output wire [7:0] ev_dat
);
    reg        req_p = 1'b1, la = 1'b0;
    reg [7:0]  ld = 8'd0, lat = 8'd0;
    always @(posedge clk) begin
        req_p <= req_n;
        if (!req_n) begin la <= a0; ld <= din; end
    end
    wire       wr_end = req_n & ~req_p;                // fin de un strobe
    wire       wdat   = wr_end & la & (lat[7:6] == 2'b00);

    reg [7:0]  shadow [0:63];
    reg [6:0]  clr = 7'd0;                             // barrido a cero tras el reset (el chip tambien se pone a 0)
    wire       clr_on = ~clr[6];
    always @(posedge clk) begin
        if (!rst_n) clr <= 7'd0;
        else if (clr_on) clr <= clr + 7'd1;
        if (clr_on) shadow[clr[5:0]] <= 8'd0;
        else if (wdat) shadow[lat[5:0]] <= ld;
    end
    always @(posedge clk) begin
        if (!rst_n) lat <= 8'd0;
        else if (wr_end & ~la) lat <= ld;
    end

    reg        en_d = 1'b0, dump = 1'b0, lv = 1'b0;
    reg [5:0]  dix = 6'd0, lv_reg = 6'd0;
    reg [7:0]  lv_dat = 8'd0;
    always @(posedge clk) begin
        en_d <= en & rst_n;
        if (!rst_n || !en) begin dump <= 1'b0; lv <= 1'b0; end
        else begin
            if (en && !en_d) begin dump <= 1'b1; dix <= 6'd0; end
            if (take) begin
                if (lv) lv <= 1'b0;
                else if (dump) begin dix <= dix + 6'd1; if (dix == 6'd63) dump <= 1'b0; end
            end
            if (wdat) begin lv <= 1'b1; lv_reg <= lat[5:0]; lv_dat <= ld; end
        end
    end
    assign ev_v   = lv | dump;
    assign ev_reg = lv ? lv_reg : dix;
    assign ev_dat = lv ? lv_dat : shadow[dix];
endmodule
