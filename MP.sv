module MP (
    input logic clk,

    input logic [11:0] address,

    input logic [31:0] data_i,
    output logic [31:0] data_o = 32'd0,

    input logic ce,
    input logic rw,

    output logic wait_o = 1'b0
);

logic [31:0] mem [0:4095] = '{default: 32'd0};
logic [4:0] count = 5'd0;

typedef enum logic [1:0] {
    IDLE,
    ACCESS,
    DONE
} state_t;

state_t state = IDLE;

always_ff @(negedge clk) begin
    case (state)
        IDLE: begin
            if (ce) begin               // aceitacao da requisicao
                wait_o <= 1'b1;
                count  <= 5'd0;
                state  <= ACCESS;
            end
        end

        ACCESS: begin
            count <= count + 5'd1;
            if (count == 5'd15) begin   // 16o periodo apos a aceitacao
                if (rw) data_o <= mem[address];
                else mem[address] <= data_i;
                wait_o <= 1'b0;         // conclusao
                state  <= DONE;
            end
        end

        DONE: begin                  // espera o requisitante baixar CE
            if (!ce) state <= IDLE;
        end

        default: state <= IDLE;

    endcase
end

endmodule