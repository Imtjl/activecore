module sqrt_pipeline (
    input  logic        clk_i,
    input  logic        rst_i,
    input  logic        valid_i,
    input  logic [31:0] x_bi,
    output logic        valid_o,
    output logic [31:0] y_bo
);
    logic [31:0] x [0:16], y [0:16];
    logic [16:0] valid;

    always_ff @(posedge clk_i) begin
        x[0] <= x_bi;
        y[0] <= 0;
        if (rst_i)
            valid <= '0;
        else
            valid <= {valid[15:0], valid_i};
    end

    for (genvar i = 0; i < 16; i++) begin : stage
        localparam logic [31:0] MASK = 32'h4000_0000 >> (2*i);
        wire [31:0] b = y[i] | MASK;

        always_ff @(posedge clk_i) begin
            if (x[i] >= b) begin
                x[i+1] <= x[i] - b;
                y[i+1] <= (y[i] >> 1) | MASK;
            end else begin
                x[i+1] <= x[i];
                y[i+1] <= y[i] >> 1;
            end
        end
    end

    assign valid_o = valid[16];
    assign y_bo = y[16];
endmodule
