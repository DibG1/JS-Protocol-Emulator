`default_nettype none

module protocol_engine (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);

    // Architectural registers
    reg [8:0] pc;
    reg [7:0] write_reg;
    reg [7:0] read_reg;
    reg [7:0] dir_reg;
    reg [12:0] wait_buffer;
    reg [16:0] instruction_mem [511:0];
    reg [1:0] status_reg;

    // Declare combinational signals
    wire [16:0] instruction;
    wire [3:0]  opcode;
    wire [12:0] operand;
    reg [8:0] next_pc;
    reg [1:0] next_status;
    reg [7:0] next_write_reg;
    reg [7:0] next_dir_reg;
    reg [7:0] next_read_reg;
    reg [2:0] bit_idx;
    reg [12:0] next_wait_buffer;



    // Execution state encodings
    localparam [1:0] IDLE = 2'b00;
    localparam [1:0] LOADING = 2'b01;
    localparam [1:0] RUNNING = 2'b10;
    localparam [1:0] HALTED = 2'b11;

    // Opcode constants
    localparam [3:0] WRITE = 4'b0000;
    localparam [3:0] WAIT = 4'b0001;
    localparam [3:0] JUMP = 4'b0010;
    localparam [3:0] HALT = 4'b0011;
    localparam [3:0] SAMPLE = 4'b0100;
    localparam [3:0] BRANCH = 4'b0101;
    localparam [3:0] DIR = 4'b0110;


    // Sequential logic
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Reset architectural registers
            pc          <= 9'd0;
            write_reg   <= 8'd0;
            read_reg    <= 8'd0;
            dir_reg     <= 8'd0;
            wait_buffer <= 13'd0;
            status_reg  <= IDLE;
            // The loader must supply a valid program before execution.
        end
        else begin
            pc <= next_pc;
            status_reg <= next_status;
            dir_reg <= next_dir_reg;
            write_reg <= next_write_reg;
            read_reg <= next_read_reg;
            wait_buffer <= next_wait_buffer;
        end
    end


    // Combinational logic
    always @(*) begin
    next_pc     = pc;
    next_status = status_reg;
    next_dir_reg = dir_reg;
    next_write_reg = write_reg;
    next_read_reg = read_reg;
    bit_idx = 0;
    next_wait_buffer = wait_buffer;

    // Implement opcode-dependent logic here
        if(status_reg == RUNNING && wait_buffer!=0) begin
            next_wait_buffer = wait_buffer - 1;
        end
        else if(status_reg == RUNNING) begin
            case(opcode) 
                JUMP: begin
                    next_pc = operand[8:0];
                end
                HALT: begin
                    next_status = HALTED;
                end
                DIR: begin
                    next_dir_reg = operand[7:0];
                    next_pc = pc + 1;
                end
                WRITE: begin
                    next_write_reg = operand[7:0];
                    next_pc = pc + 1;
                end
                SAMPLE: begin
                    next_read_reg = uio_in;
                    next_pc = pc + 1;
                end
                BRANCH: begin
                    bit_idx = operand[12:10];
                    if (read_reg[bit_idx] == operand[9]) next_pc = operand[8:0];
                    else next_pc = pc + 1;
                end
                WAIT: begin 
                    next_wait_buffer = operand;
                    next_pc = pc + 1;
                end
                default: begin
                    next_pc = pc + 1;
                end
            endcase
        end
        else next_pc = pc;
    end


    assign uio_out = write_reg;
    assign uio_oe = dir_reg;
    assign uo_out = 8'd0;

    //instruction fetch
    assign instruction = instruction_mem[pc];
    assign opcode = instruction[16:13];
    assign operand = instruction[12:0];


endmodule
