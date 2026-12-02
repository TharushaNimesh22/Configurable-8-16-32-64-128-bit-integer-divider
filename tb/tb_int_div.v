`timescale 1ns/1ps
module tb_int_div;
    parameter WIDTH = 8;
    parameter ARCH  = 0;
    parameter RPS   = 1;          // ROWS_PER_STAGE for ARCH 4
    parameter NRAND = 2000;

    localparam EXH    = (WIDTH == 8);
    localparam NDIR   = 16;
    localparam NTOTAL = EXH ? (1 << (2*WIDTH)) : (NDIR + NRAND);

    // DUT
    reg              clk = 1'b0, rst_n = 1'b0, in_valid = 1'b0;
    reg  [WIDTH-1:0] n = 0, d = 0;
    wire             in_ready, out_valid;
    wire [WIDTH-1:0] q, r;

    always #5 clk = ~clk;   // 100 MHz

    int_div_top #(.WIDTH(WIDTH), .ARCH(ARCH), .ROWS_PER_STAGE(RPS)) dut (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .in_ready(in_ready), .n(n), .d(d),
        .out_valid(out_valid), .q(q), .r(r));

    // vectors
    localparam [WIDTH-1:0] MAX = {WIDTH{1'b1}};
    localparam [WIDTH-1:0] ALT = {(WIDTH/2){2'b01}};
    localparam [WIDTH-1:0] MSB = {1'b1, {(WIDTH-1){1'b0}}};

    task get_vec(input integer k, output [WIDTH-1:0] vn, output [WIDTH-1:0] vd);
        reg [127:0] r1, r2;
        integer sh;
        begin
            if (EXH) begin
                vn = k[WIDTH-1:0];
                vd = k >> WIDTH;
            end else if (k < NDIR) begin
                case (k)
                    0:  begin vn = 0;       vd = 0;       end  // 0 / 0
                    1:  begin vn = MAX;     vd = 0;       end  // x / 0
                    2:  begin vn = 0;       vd = 1;       end
                    3:  begin vn = MAX;     vd = 1;       end  // largest quotient
                    4:  begin vn = MAX;     vd = MAX;     end  // q = 1
                    5:  begin vn = MAX - 1; vd = MAX;     end  // n < d
                    6:  begin vn = 1;       vd = MAX;     end
                    7:  begin vn = MAX;     vd = 2;       end
                    8:  begin vn = MAX;     vd = 3;       end
                    9:  begin vn = MSB;     vd = MSB;     end
                    10: begin vn = MAX;     vd = MSB;     end
                    11: begin vn = MSB - 1; vd = MSB;     end
                    12: begin vn = ALT;     vd = ~ALT;    end
                    13: begin vn = ~ALT;    vd = ALT;     end
                    14: begin vn = MAX;     vd = MSB + 1; end
                    default: begin vn = MAX; vd = MAX >> 1; end
                endcase
            end else begin
                r1 = {$random, $random, $random, $random};
                r2 = {$random, $random, $random, $random};
                sh = {$random} % WIDTH;               // clear 0..WIDTH-1 top bits
                vn = r1[WIDTH-1:0];
                vd = r2[WIDTH-1:0] >> sh;
            end
        end
    endtask

    //  checker
    function result_ok(input [WIDTH-1:0] fn, input [WIDTH-1:0] fd,
                       input [WIDTH-1:0] fq, input [WIDTH-1:0] fr);
        reg [2*WIDTH-1:0] back;
        begin
            if (fd == 0)
                result_ok = (fq === MAX) && (fr === fn);
            else begin
                back = {{WIDTH{1'b0}}, fq} * {{WIDTH{1'b0}}, fd} + fr;
                result_ok = (back === {{WIDTH{1'b0}}, fn}) && (fr < fd);
            end
        end
    endfunction

    //  scoreboard
    reg [WIDTH-1:0] in_n [0:NTOTAL-1];      // inputs, kept in order
    reg [WIDTH-1:0] in_d [0:NTOTAL-1];
    integer sent = 0, acc = 0, got = 0, errors = 0;
    integer cycle = 0, first_in = -1, first_out = -1, max_lat = 0;
    integer t_in [0:NTOTAL-1];
    reg [WIDTH-1:0] vn_, vd_;

    always @(posedge clk) begin
        cycle <= cycle + 1;
        if (rst_n) begin
            //  record an input accepted on this edge
            if (in_valid && in_ready) begin
                in_n[acc]  <= n;
                in_d[acc]  <= d;
                t_in[acc]  <= cycle;
                acc        <= acc + 1;
                if (first_in < 0) first_in <= cycle;
            end
            // drive the next input (only if the current one is not stalled)
            if (!in_valid || in_ready) begin
                if (sent < NTOTAL && (($random & 3) != 0)) begin
                    get_vec(sent, vn_, vd_);
                    n <= vn_;  d <= vd_;  in_valid <= 1'b1;  sent <= sent + 1;
                end else begin
                    in_valid <= 1'b0;
                end
            end
            // check every result
            if (out_valid) begin
                if (first_out < 0) first_out <= cycle;
                if (cycle - t_in[got] > max_lat) max_lat <= cycle - t_in[got];
                if (!result_ok(in_n[got], in_d[got], q, r)) begin
                    errors <= errors + 1;
                    if (errors < 10)
                        $display("ERROR #%0d: n=%h d=%h -> got q=%h r=%h",
                                 got, in_n[got], in_d[got], q, r);
                end
                got <= got + 1;
            end
        end
    end

    //  control
    initial begin
        repeat (3) @(posedge clk);
        rst_n <= 1'b1;
        wait (got == NTOTAL);
        @(posedge clk);
        $display("WIDTH=%0d ARCH=%0d : %0d tests, %0d errors, latency=%0d (max %0d) cycles -> %s",
                 WIDTH, ARCH, NTOTAL, errors, first_out - first_in, max_lat,
                 (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end

    initial begin
        #(64'd400_000_000);
        $display("TIMEOUT: only %0d of %0d results received", got, NTOTAL);
        $finish;
    end
endmodule
