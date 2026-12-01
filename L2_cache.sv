module L2_cache (
    input logic clk,

    // lado L1
    input logic [11:0] address_l1,
    input logic [127:0] data_i_l1,
    input logic [3:0] we_l1,
    output logic [127:0] data_o_l1 = 128'd0,
    input logic ce_l1,
    input logic rw_l1,
    output logic wait_l1 = 1'b0,

    // lado MEM (32 bits)
    output logic [11:0] address_mp = 12'd0,
    input logic [31:0] data_i_mp,
    output logic [31:0] data_o_mp = 32'd0,
    output logic ce_mp = 1'b0,
    output logic rw_mp = 1'b1,
    input logic wait_mp,

    output logic [31:0] hits = 32'd0,
    output logic [31:0] misses = 32'd0
);

logic [15:0] valid = 16'd0;
logic [15:0] dirty = 16'd0;
logic [8:0] tags  [0:15];
logic [31:0] words [0:15][0:7];     // 32 bits por palavra, 16 linhas, 8 palavras por linha

logic [8:0] tag_data_i_l1;
assign tag_data_i_l1 = address_l1[11:3];

// busca associativa
logic hit;
logic [3:0] hit_idx;

// primeira linha livre
logic has_free;
logic [3:0] free_idx;

always_comb begin
    hit = 1'b0;
    has_free = 1'b0;
    hit_idx = 4'd0;
    free_idx = 4'd0;
    for (int i = 15; i >= 0; i--) begin
        if (valid[i] && (tags[i] == tag_data_i_l1)) begin
            hit = 1'b1;
            hit_idx = i[3:0];   // Linha que deu hit
        end
        if (!valid[i]) begin
            has_free = 1'b1;
            free_idx = i[3:0];  // Linha livre de menor índice
        end
    end
end

// escolha aleatoria da vitima: LFSR 16 bits 
logic [15:0] lfsr = 16'hACE1;     // semente 
always_ff @(posedge clk)
    lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};

// le as 4 palavras da metade selecionada por address_l1[2]
function automatic logic [127:0] read_half(input logic [3:0] idx);
    logic h;
    h = address_l1[2];
    return {words[idx][{h, 2'd3}], words[idx][{h, 2'd2}], words[idx][{h, 2'd1}], words[idx][{h, 2'd0}]};
endfunction

typedef enum logic [2:0] {
    IDLE,
    ACCESS,     // consulta (latencia basica de 4 ciclos)
    M_START,    // inicia operacao de 1 palavra na MP (write-back ou fill)
    M_ACK,      // espera a MEM reconhecer (wait=1)
    M_DONE,     // espera a MEM concluir (wait=0)
    APPLY,      // aplica a leitura/escrita na linha e conclui para a L1
    DONE        // espera a L1 baixar CE
} state_t;

state_t state = IDLE;

logic [2:0] cnt = 3'd0;
logic [2:0] word_cnt = 3'd0;   // palavra corrente na transferencia com a MEM
logic [3:0] current_line = 4'd0;   // linha em uso (hit ou vitima)
logic write_back = 1'b0;  // 1: write-back da vitima | 0: preenchimento

logic [3:0] sel;   // vitima escolhida
always_comb sel = has_free ? free_idx : lfsr[3:0];

always_ff @(posedge clk) begin
    case (state)
        IDLE: begin
            if (ce_l1) begin    // aceita a requisicao
                wait_l1 <= 1'b1;
                cnt <= 3'd0;
                state <= ACCESS;
            end
        end

        ACCESS: begin
            if (cnt != 3'd2) begin
                cnt <= cnt + 3'd1;
            end else if (hit) begin
                hits <= hits + 32'd1;
                current_line <= hit_idx;
                state <= APPLY;
            end else begin
                misses <= misses + 32'd1;
                current_line <= sel;
                word_cnt <= 3'd0;
                if (valid[sel] && dirty[sel]) begin
                    write_back <= 1'b1;       // vitima dirty: escreve 8 palavras
                end else begin
                    write_back   <= 1'b0;     // vitima limpa/livre: so preenche
                    valid[sel] <= 1'b0;
                end
                state <= M_START;
            end
        end

        // começo de transferencia de 1 palvra com a MP
        M_START: begin
            ce_mp <= 1'b1;
            if (write_back) begin
                rw_mp <= 1'b0;  // escrita
                address_mp <= {tags[current_line], word_cnt};
                data_o_mp  <= words[current_line][word_cnt];
            end else begin
                rw_mp <= 1'b1;
                address_mp <= {tag_data_i_l1, word_cnt};
            end
            state <= M_ACK;
        end

        M_ACK: begin
            if (wait_mp) state <= M_DONE;   // reconhecimento (wait=1)
        end

        M_DONE: begin
            if (!wait_mp) begin             // conclusao (wait=0)
                ce_mp <= 1'b0;
                if (!write_back) words[current_line][word_cnt] <= data_i_mp;
                if (word_cnt == 3'd7) begin
                    word_cnt <= 3'd0;
                    if (write_back) begin     // write-back terminou -> preenche
                        write_back  <= 1'b0;
                        dirty[current_line] <= 1'b0;
                        valid[current_line] <= 1'b0;
                        state <= M_START;
                    end else begin
                        state <= APPLY; // preenchimento terminou
                    end
                end else begin
                    word_cnt <= word_cnt + 3'd1;
                    state <= M_START;
                end
            end
        end

        APPLY: begin
            tags[current_line]  <= tag_data_i_l1;
            valid[current_line] <= 1'b1;
            if (rw_l1) begin    // Leitura
                data_o_l1 <= read_half(current_line);
            end else begin      // Escrita
                dirty[current_line] <= 1'b1;         // write-back: marca dirty
                for (int k = 0; k < 4; k++)
                    if (we_l1[k])
                        words[current_line][{address_l1[2], 2'(k)}] <= data_i_l1[k*32 +: 32];
            end
            wait_l1 <= 1'b0;
            state <= DONE;
        end

        DONE: begin
            if (!ce_l1) state <= IDLE;
        end

        default: state <= IDLE;

    endcase
end

endmodule