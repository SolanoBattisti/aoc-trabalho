// teste de 1 trace em 1 organizacao (PTB-MEM ou caches)
module tb #(
    parameter bit USE_CACHES = 1'b1,
    parameter string TRACE_FILE = "trace.txt",
    parameter string NAME = "tb"
)(
    input logic clk,
    output logic done,
    output int unsigned cycles, n_rd, n_wr, errors,
    output logic [31:0] read_hash,
    output logic [31:0] l1_hits, l1_miss, l2_hits, l2_miss
);

logic [11:0] ptb_addr;  
logic [31:0] ptb_wdata, ptb_rdata;
logic ptb_ce, ptb_rw, ptb_wait;

logic [11:0] mp_addr;   
logic [31:0] mp_wdata, mp_rdata;
logic mp_ce, mp_rw, mp_wait;

PTB #(.TRACE_FILE(TRACE_FILE), .NAME(NAME)) u_ptb (
    .clk(clk), .address(ptb_addr), .data_o(ptb_wdata), .data_i(ptb_rdata),
    .ce(ptb_ce), .rw(ptb_rw), .wait_i(ptb_wait),
    .done(done), .cycles(cycles), .n_rd(n_rd), .n_wr(n_wr),
    .errors(errors), .read_hash(read_hash));

if (USE_CACHES) begin : caches  // organizacao com caches
    logic [11:0] a12;
    logic [127:0] d12, d21;
    logic [3:0] we12;
    logic c12, rw12, w12;

    L1_cache u_l1 (.clk(clk),
        .address_p(ptb_addr), .data_i_p(ptb_wdata), .data_o_p(ptb_rdata),
        .ce_p(ptb_ce), .rw_p(ptb_rw), .wait_p(ptb_wait),
        .address_l2(a12), .data_i_l2(d21), .data_o_l2(d12), .we_l2(we12),
        .ce_l2(c12), .rw_l2(rw12), .wait_l2(w12),
        .hits(l1_hits), .misses(l1_miss));

    L2_cache u_l2 (.clk(clk),
        .address_l1(a12), .data_i_l1(d12), .we_l1(we12), .data_o_l1(d21),
        .ce_l1(c12), .rw_l1(rw12), .wait_l1(w12),
        .address_mp(mp_addr), .data_i_mp(mp_rdata), .data_o_mp(mp_wdata),
        .ce_mp(mp_ce), .rw_mp(mp_rw), .wait_mp(mp_wait),
        .hits(l2_hits), .misses(l2_miss));

end else begin : ptb_mem        // organizacao PTB-MEM
    assign mp_addr = ptb_addr;
    assign mp_wdata  = ptb_wdata;
    assign mp_ce = ptb_ce;
    assign mp_rw = ptb_rw;
    assign ptb_rdata = mp_rdata;
    assign ptb_wait = mp_wait;
    assign l1_hits = 0; 
    assign l1_miss = 0; 
    assign l2_hits = 0; 
    assign l2_miss = 0;
end

MP u_mp (.clk(clk), .address(mp_addr), .data_i(mp_wdata), .data_o(mp_rdata),
         .ce(mp_ce), .rw(mp_rw), .wait_o(mp_wait));

endmodule
