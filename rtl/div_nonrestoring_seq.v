
module div_nonrestoring_seq #(
    parameter WIDTH = 8
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire             start,
    input  wire [WIDTH-1:0] n,
    input  wire [WIDTH-1:0] d,
    output reg              busy,
    output reg              done,
    output wire [WIDTH-1:0] q,
    output wire [WIDTH-1:0] r
);
    localparam RW = WIDTH + 2;                    // signed remainder width
    localparam CW = $clog2(WIDTH + 2);

    reg  [RW-1:0]    rem;                         // two's complement
    reg  [WIDTH-1:0] nq, d_r;
    reg  [CW-1:0]    cnt;
    reg              fix;                         // 1 = correction cycle

    wire [RW-1:0] dx     = {2'b00, d_r};
    wire [RW-1:0] rem_sh = {rem[RW-2:0], nq[WIDTH-1]};
    wire          neg    = rem[RW-1];

    // the single add/subtract unit 
    wire [RW-1:0] op_a = fix ? rem : rem_sh;
    wire [RW-1:0] op_b = neg ? dx : (fix ? {RW{1'b0}} : ~dx);
    wire          cin  = ~fix & ~neg;
    wire [RW-1:0] sum  = op_a + op_b + cin;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rem <= 0; nq <= 0; d_r <= 0; cnt <= 0; fix <= 1'b0;
            busy <= 1'b0; done <= 1'b0;
        end else begin
            done <= 1'b0;
            if (start && !busy) begin
                rem <= 0; nq <= n; d_r <= d; cnt <= 0; fix <= 1'b0;
                busy <= 1'b1;
            end else if (busy) begin
                rem <= sum;
                if (!fix) begin
                    nq  <= {nq[WIDTH-2:0], ~sum[RW-1]};
                    cnt <= cnt + 1'b1;
                    if (cnt == WIDTH-1) fix <= 1'b1;
                end else begin
                    fix  <= 1'b0;
                    busy <= 1'b0;
                    done <= 1'b1;
                end
            end
        end
    end

    assign q = nq;
    assign r = rem[WIDTH-1:0];
endmodule
