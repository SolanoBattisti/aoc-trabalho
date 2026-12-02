module L1_cache (
    input logic clk,

    // lado PTB
    input logic [11:0] address_p,
    input logic [31:0] data_i_p,
    output logic [31:0] data_o_p = 32'd0,
    input logic ce_p,
    input logic rw_p,
    output logic wait_p = 1'b0,

    // lado L2
    output logic [11:0] address_l2 = 12'd0,
    input logic [127:0] data_i_l2,
    output logic [127:0] data_o_l2 = 128'd0,
    output logic [3:0] we_l2 = 4'b0000,     // Máscara (word-enable)
    output logic ce_l2 = 1'b0,
    output logic rw_l2 = 1'b1,
    input logic wait_l2,

    output logic [31:0] hits = 32'd0,
    output logic [31:0] misses = 32'd0
);

logic [7:0] valid = 8'd0;
logic [6:0] tags [0:7];
logic [127:0] blocks [0:7];

logic [6:0] tag;
logic [2:0] line;   // 3 bits de line (8 linhas)
logic [1:0] word;   // 2 bits de word (4 palavras)

assign tag  = address_p[11:5];
assign line = address_p[4:2];
assign word = address_p[1:0];

logic hit;
assign hit = valid[line] && (tags[line] == tag);

typedef enum logic [2:0] {
    IDLE,
    LOOKUP,
    RD_REQ,     // leitura com miss: espera a L2 reconhecer
    RD_WAIT,    // leitura com miss: espera a L2 concluir
    WR_REQ,     // escrita: espera a L2 reconhecer
    WR_WAIT,    // escrita: espera a L2 concluir
    DONE        // espera o PTB baixar CE
} state_t;

state_t state = IDLE;

always_ff @(negedge clk) begin
    case (state)
        IDLE: begin
            if (ce_p) begin                 // aceita a requisicao
                wait_p <= 1'b1;
                state <= LOOKUP;
            end
        end

        LOOKUP: begin
            if (rw_p) begin     // Leitura
                if (hit) begin
                    hits <= hits + 32'd1;
                    data_o_p <= blocks[line][word*32 +: 32];
                    wait_p <= 1'b0;
                    state <= DONE;
                end 
                
                else begin
                    misses <= misses + 32'd1;
                    address_l2 <= {address_p[11:2], 2'b00};  // bloco alinhado
                    rw_l2 <= 1'b1;
                    we_l2 <= 4'b1111;
                    ce_l2 <= 1'b1;
                    state <= RD_REQ;
                end
            end 
            
            else begin          // Escrita
                if (hit) begin
                    hits <= hits + 32'd1;
                    blocks[line][word*32 +: 32] <= data_i_p;  // atualiza a L1
                end 
                
                else begin
                    misses <= misses + 32'd1;                 // no-write-allocate
                end

                // write-through
                address_l2 <= address_p;
                rw_l2 <= 1'b0;
                we_l2 <= (4'b0001 << word);
                data_o_l2 <= {96'd0, data_i_p} << (word*32);
                ce_l2 <= 1'b1;
                state <= WR_REQ;
            end
        end

        RD_REQ: begin
            if (wait_l2) state <= RD_WAIT;          // L2 reconhece pedido
        end

        RD_WAIT: begin
            if (!wait_l2) begin                     // espera conclusao (wait=0)
                blocks[line] <= data_i_l2;
                tags[line] <= tag;
                valid[line] <= 1'b1;
                data_o_p <= data_i_l2[word*32 +: 32];
                ce_l2 <= 1'b0;
                wait_p <= 1'b0;
                state <= DONE;
            end
        end

        WR_REQ: begin
            if (wait_l2) state <= WR_WAIT;      // L2 reconhece pedido
        end

        WR_WAIT: begin
            if (!wait_l2) begin         // Espera conclusão de L2
                ce_l2 <= 1'b0;
                wait_p <= 1'b0;
                state <= DONE;
            end
        end

        DONE: begin
            if (!ce_p) state <= IDLE;       // So aceita nova requisicao depois que o PTB baixar CE
        end

        default: state <= IDLE;

    endcase
end

endmodule