// executa o tb 10 vezes, 5 traces nas 2 organizacoes
module tb_top;

localparam int NT = 5;
localparam string TRACES [NT] = '{
    "traces/trace1.txt", "traces/trace2.txt", "traces/trace3.txt", "traces/trace4.txt", "traces/trace5.txt"
};

logic clk = 1'b0;
always #5 clk = ~clk;                         // periodo = 10 unidades

logic        done_m [NT], done_h [NT];
int unsigned cyc_m  [NT], cyc_h  [NT];
int unsigned rd_m   [NT], rd_h   [NT];
int unsigned wr_m   [NT], wr_h   [NT];
int unsigned err_m  [NT], err_h  [NT];
logic [31:0] hash_m [NT], hash_h [NT];
logic [31:0] l1h [NT], l1m [NT], l2h [NT], l2m [NT];
logic [31:0] u1 [NT], u2 [NT], u3 [NT], u4 [NT];   // saidas nao usadas (PTB-MEM)

for (genvar i = 0; i < NT; i++) begin : g
    tb #(.USE_CACHES(1'b0), .TRACE_FILE(TRACES[i]), .NAME($sformatf("T%0d PTB-MEM", i+1))) dut_ptbmem (
        .clk(clk), .done(done_m[i]), .cycles(cyc_m[i]), .n_rd(rd_m[i]), .n_wr(wr_m[i]),
        .errors(err_m[i]), .read_hash(hash_m[i]),
        .l1_hits(u1[i]), .l1_miss(u2[i]), .l2_hits(u3[i]), .l2_miss(u4[i]));

    tb #(.USE_CACHES(1'b1), .TRACE_FILE(TRACES[i]), .NAME($sformatf("T%0d PTB-L1-L2-MEM", i+1))) dut_caches (
        .clk(clk), .done(done_h[i]), .cycles(cyc_h[i]), .n_rd(rd_h[i]), .n_wr(wr_h[i]),
        .errors(err_h[i]), .read_hash(hash_h[i]),
        .l1_hits(l1h[i]), .l1_miss(l1m[i]), .l2_hits(l2h[i]), .l2_miss(l2m[i]));
end

function automatic string pct(input int unsigned h, input int unsigned m);
    return (h + m == 0) ? "  -  " : $sformatf("%5.1f", 100.0 * h / (h + m));
endfunction

initial begin
    int fd;
    bit all_ok = 1'b1;
    bit ok;
    wait (&{done_m[0], done_m[1], done_m[2], done_m[3], done_m[4],
            done_h[0], done_h[1], done_h[2], done_h[3], done_h[4]});
    repeat (2) @(posedge clk);

    $display("");
    $display("Trace |   Ops (R/W)   | Ciclos PTB-MEM | Ciclos PTB-L1-L2-MEM | Speedup | L1 hit/miss (taxa%%) | L2 hit/miss (taxa%%) | Validacao");
    $display("------+---------------+----------------+----------------------+---------+---------------------+---------------------+----------");
    fd = $fopen("results.csv", "w");
    $fwrite(fd, "trace,ops,reads,writes,cycles_ptb_mem,cycles_hier,speedup,l1_hits,l1_misses,l1_hit_rate,l2_hits,l2_misses,l2_hit_rate,validacao\n");
    
    for (int i = 0; i < NT; i++) begin

        ok = (err_m[i] == 0) && (err_h[i] == 0) && (hash_m[i] === hash_h[i])
             && (rd_m[i] == rd_h[i]) && (wr_m[i] == wr_h[i])
             && (l1h[i] + l1m[i] == rd_h[i] + wr_h[i]);      // 1 contagem por requisicao recebida
        all_ok &= ok;

        $display("  %0d   | %4d (%4d/%4d) | %14d | %20d | %7.2f | %5d/%5d (%s) | %5d/%5d (%s) | %s",
                 i+1, rd_h[i]+wr_h[i], rd_h[i], wr_h[i], cyc_m[i], cyc_h[i],
                 1.0*cyc_m[i]/cyc_h[i],
                 l1h[i], l1m[i], pct(l1h[i], l1m[i]), l2h[i], l2m[i], pct(l2h[i], l2m[i]),
                 ok ? "SUCESSO" : "FALHA");

        $fwrite(fd, "%0d,%0d,%0d,%0d,%0d,%0d,%.3f,%0d,%0d,%.3f,%0d,%0d,%.3f,%s\n",
                i+1, rd_h[i]+wr_h[i], rd_h[i], wr_h[i], cyc_m[i], cyc_h[i],
                1.0*cyc_m[i]/cyc_h[i], l1h[i], l1m[i], 100.0*l1h[i]/(l1h[i]+l1m[i]),
                l2h[i], l2m[i], (l2h[i]+l2m[i]) ? 100.0*l2h[i]/(l2h[i]+l2m[i]) : 0.0,
                ok ? "SUCESSO" : "FALHA");
    end
    $fclose(fd);
    $display("");
    $display("RESULTADO GERAL: %s", all_ok ? "SUCESSO (todas as leituras corretas nas duas organizacoes)" : "FALHA");
    $finish;
end

initial begin #200000000; $display("TIMEOUT"); $finish; end

endmodule
