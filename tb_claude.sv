// ============================================================================
// Testbench de validacao (PTB simplificado + memoria de referencia)
//   HIER = 0 : PTB - MEM
//   HIER = 1 : PTB - L1 - L2 - MEM
// PTB na subida; L1 na descida; L2 na subida; MEM na descida.
// ============================================================================
module tb_hierarchy #(parameter bit HIER = 1);

logic clk = 1'b0;
always #5 clk = ~clk;

// ---- PTB ----
logic [11:0] ptb_addr  = 12'd0;
logic [31:0] ptb_wdata = 32'd0;
logic [31:0] ptb_rdata;
logic        ptb_ce    = 1'b0;
logic        ptb_rw    = 1'b1;
logic        ptb_wait;

logic [31:0] l1_hits, l1_miss, l2_hits, l2_miss;

// ---- ligacao com a MEM ----
logic [11:0] mp_addr;
logic [31:0] mp_wdata, mp_rdata;
logic        mp_ce, mp_rw, mp_wait;

if (HIER) begin : g_hier
    logic [11:0]  a12;  logic [127:0] d_l1_to_l2, d_l2_to_l1;
    logic [3:0]   we12; logic c12, rw12, w12;

    L1_cache u_l1 (.clk(clk),
        .address_p(ptb_addr), .data_i_p(ptb_wdata), .data_o_p(ptb_rdata),
        .ce_p(ptb_ce), .rw_p(ptb_rw), .wait_p(ptb_wait),
        .address_l2(a12), .data_i_l2(d_l2_to_l1), .data_o_l2(d_l1_to_l2),
        .we_l2(we12), .ce_l2(c12), .rw_l2(rw12), .wait_l2(w12),
        .hits(l1_hits), .misses(l1_miss));

    L2_cache u_l2 (.clk(clk),
        .address_l1(a12), .data_i_l1(d_l1_to_l2), .we_l1(we12),
        .data_o_l1(d_l2_to_l1), .ce_l1(c12), .rw_l1(rw12), .wait_l1(w12),
        .address_mp(mp_addr), .data_i_mp(mp_rdata), .data_o_mp(mp_wdata),
        .ce_mp(mp_ce), .rw_mp(mp_rw), .wait_mp(mp_wait),
        .hits(l2_hits), .misses(l2_miss));
end else begin : g_flat
    assign mp_addr  = ptb_addr;
    assign mp_wdata = ptb_wdata;
    assign mp_ce    = ptb_ce;
    assign mp_rw    = ptb_rw;
    assign ptb_rdata = mp_rdata;
    assign ptb_wait  = mp_wait;
end

MP u_mp (.clk(clk), .address(mp_addr), .data_i(mp_wdata), .data_o(mp_rdata),
         .ce(mp_ce), .rw(mp_rw), .wait_o(mp_wait));

// ---- memoria de referencia e contadores ----
logic [31:0] ref_mem [0:4095] = '{default: 32'd0};
int errors = 0, n_rd = 0, n_wr = 0;
longint t_start, t_end;

// Um acesso do PTB seguindo o handshake obrigatorio
task automatic access(input logic rw, input logic [11:0] a, input logic [31:0] d);
    logic seen_ack = 1'b0;
    logic [31:0] got;
    @(posedge clk);
    ptb_addr = a; ptb_rw = rw; ptb_wdata = d; ptb_ce = 1'b1;
    forever begin
        @(posedge clk);
        if (ptb_wait) seen_ack = 1'b1;
        else if (seen_ack) break;          // wait=0 SO conta apos ter visto wait=1
    end
    got = ptb_rdata;
    ptb_ce = 1'b0;
    if (rw) begin
        n_rd++;
        if (got !== ref_mem[a]) begin
            errors++;
            $display("  ERRO leitura 0x%03h: obtido 0x%08h esperado 0x%08h", a, got, ref_mem[a]);
        end
    end else begin
        n_wr++;
        ref_mem[a] = d;
    end
endtask

task automatic rd(input logic [11:0] a);                    access(1'b1, a, 32'd0); endtask
task automatic wr(input logic [11:0] a, input logic [31:0] d); access(1'b0, a, d);  endtask

// ---- sequencia de teste ----
initial begin
    automatic int seed = 1;
    automatic logic [11:0] a;
    repeat (4) @(posedge clk);
    t_start = $time;

    // exemplo do enunciado
    wr(12'h020, 32'h00002020); wr(12'h1A0, 32'h00001A00); wr(12'h2B4, 32'h00002B40);
    rd(12'h020); wr(12'h3C8, 32'h00003C80); rd(12'h1A0); rd(12'h2B4);
    wr(12'h020, 32'hDEADBEEF); rd(12'h020); rd(12'h3C8);

    // 1/2: miss compulsorio, hits, localidade espacial
    rd(12'h100); rd(12'h100); rd(12'h101); rd(12'h102); rd(12'h103); rd(12'h104);
    // 3: conflito na L1 (mesma linha: addr[4:2] igual)
    rd(12'h100); rd(12'h120); rd(12'h100); rd(12'h120);
    // 5/6: escrita hit/miss na L1; miss na L2
    wr(12'h100, 32'hAAAA0001); rd(12'h100); wr(12'h555, 32'hBBBB0002); rd(12'h555);
    // 7: encher 16 linhas da L2 (blocos de 8 palavras), escrever (dirty), 17o e 18o blocos
    for (int b = 0; b < 16; b++) wr({b[8:0], 3'd0} + 12'h400, 32'hC0DE0000 + b);
    for (int b = 0; b < 20; b++) rd({b[8:0], 3'd0} + 12'h800);
    for (int b = 0; b < 16; b++) rd({b[8:0], 3'd0} + 12'h400);   // vitimas dirty tem de voltar corretas
    // 8: aleatorio intercalado, regiao pequena (conflitos) e grande
    for (int i = 0; i < 4000; i++) begin
        a = (i % 3 == 0) ? 12'($urandom(seed) % 4096) : 12'(12'h300 + $urandom % 200);
        if ($urandom % 2) wr(a, $urandom); else rd(a);
    end
    // varredura final de tudo que foi escrito
    for (int i = 0; i < 4096; i++) if (ref_mem[i] !== 32'd0) rd(12'(i));

    t_end = $time;
    $display("[%s] ops=%0d (R=%0d W=%0d) ciclos=%0d erros=%0d  => %s",
             HIER ? "PTB-L1-L2-MEM" : "PTB-MEM ", n_rd+n_wr, n_rd, n_wr,
             (t_end - t_start)/10, errors, errors == 0 ? "SUCESSO" : "FALHA");
    if (HIER) $display("   L1 hits=%0d misses=%0d | L2 hits=%0d misses=%0d",
             l1_hits, l1_miss, l2_hits, l2_miss);
    $finish;
end

initial begin #500000000; $display("TIMEOUT"); $finish; end
endmodule