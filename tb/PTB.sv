// lê o arquivo do trace, decodifica as instruções e guarda em memória de referencia 
module PTB #(
    parameter string TRACE_FILE = "trace.txt",
    parameter string NAME = "PTB"
)(
    input logic clk,

    output logic [11:0] address = 12'd0,
    output logic [31:0] data_o = 32'd0,     // dado de escrita
    input logic [31:0] data_i,              // dado de leitura
    output logic ce = 1'b0,
    output logic rw = 1'b1,      // 1 leitura | 0 escrita
    input logic wait_i,

    output logic done = 1'b0,
    output int unsigned cycles = 0,
    output int unsigned n_rd = 0,
    output int unsigned n_wr = 0,
    output int unsigned errors = 0,
    output logic [31:0] read_hash = 32'd0
);

logic [31:0] ref_mem [0:4095] = '{default: 32'd0};
int unsigned cyc = 0;                 // ciclos do relogio global vistos pelo PTB

task automatic tick();                // avanca 1 ciclo do relogio global
    @(posedge clk);
    cyc++;
endtask

function automatic int unsigned hex2int(input string s);
    int unsigned v = 0;
    byte c;
    for (int i = 0; i < s.len(); i++) begin
        c = s[i];
        if (c == "x" || c == "X") v = 0;                       // descarta o prefixo 0x
        else if (c >= "0" && c <= "9") v = (v << 4) | (c - "0");
        else if (c >= "a" && c <= "f") v = (v << 4) | (c - "a" + 10);
        else if (c >= "A" && c <= "F") v = (v << 4) | (c - "A" + 10);
    end
    return v;
endfunction

bit first = 1'b1;
int unsigned cyc_start = 0, cyc_end = 0;

task automatic access(input bit is_rd, input logic [11:0] a, input logic [31:0] d);
    bit seen_ack = 1'b0;
    logic [31:0] got;
    // 1 requisicao
    address = a; 
    rw = is_rd; 
    data_o = d; 
    ce = 1'b1;
    if (first) begin cyc_start = cyc; first = 1'b0; end

    // 2 espera reconhecimento (wait=1) e depois conclusao (wait=0)
    forever begin
        tick();
        if (wait_i) seen_ack = 1'b1;
        else if (seen_ack) break;
    end

    // 3 captura e libera CE
    got = data_i;
    ce  = 1'b0;
    cyc_end = cyc;
    if (is_rd) begin
        n_rd++;
        read_hash = {read_hash[26:0], read_hash[31:27]} ^ got;
        if (got !== ref_mem[a]) begin
            errors++;
            $display("[%s] ERRO leitura 0x%03h: obtido 0x%08h, esperado 0x%08h",
                     NAME, a, got, ref_mem[a]);
        end
    end else begin
        n_wr++;
        ref_mem[a] = d;         // escreve na memoria de referencia
    end
    tick();                           // 1 ciclo com CE=0 entre acessos
endtask

initial begin
    int fd, r;
    string op, sa, sd;
    repeat (4) tick();                // fora da medicao (reset/inicializacao)
    fd = $fopen(TRACE_FILE, "r");
    if (fd == 0) begin
        $display("[%s] ERRO: nao foi possivel abrir %s", NAME, TRACE_FILE);
        $finish;
    end
    while (!$feof(fd)) begin
        r = $fscanf(fd, " %s", op);
        if (r != 1) break;
        if (op == "R") begin
            r = $fscanf(fd, " %s", sa);
            access(1'b1, 12'(hex2int(sa)), 32'd0);
        end else if (op == "W") begin
            r = $fscanf(fd, " %s %s", sa, sd);
            access(1'b0, 12'(hex2int(sa)), 32'(hex2int(sd)));
        end else begin
            $display("[%s] aviso: operacao desconhecida '%s' ignorada", NAME, op);
        end
    end
    $fclose(fd);
    cycles = cyc_end - cyc_start;     // tempo ate a conclusao do ultimo acesso
    done = 1'b1;
end

endmodule
