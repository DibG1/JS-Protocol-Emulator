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
    // Keep bit 8 so advancing past address 255 faults instead of wrapping.
    reg [8:0] pc;
    reg [7:0] write_reg;
    reg [7:0] read_reg;
    reg [7:0] dir_reg;
    reg [12:0] wait_buffer;
    reg [16:0] instruction_mem [255:0];
    reg [1:0] status_reg;

    // Declare combinational signals
    wire [16:0] instruction;
    wire [3:0]  opcode;
    wire [12:0] operand;
    wire [1:0] host_state;
    wire [5:0] data_in;
    reg [8:0] next_pc;
    reg [1:0] next_status;
    reg [7:0] next_write_reg;
    reg [7:0] next_dir_reg;
    reg [7:0] next_read_reg;
    reg [2:0] bit_idx;
    reg [12:0] next_wait_buffer;

    //Loader Registers
    reg [1:0] chunk_counter;
    reg [16:0] assembly_reg;
    reg [7:0] write_addr;
    reg [8:0] instruction_count;
    reg done_reg;
    reg error_reg;
    reg mem_write_en;

    // Loader next-state signals
    reg [1:0] next_chunk_counter;
    reg [16:0] next_assembly_reg;
    reg [7:0] next_write_addr;
    reg [8:0] next_instruction_count;
    reg next_done_reg;
    reg next_error_reg;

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

    //HOST commands
    localparam [1:0] HOST_IDLE = 2'b00;
    localparam [1:0] HOST_START = 2'b01;
    localparam [1:0] HOST_LOAD = 2'b10;
    localparam [1:0] HOST_STOP = 2'b11;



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
            chunk_counter <= 0;
            assembly_reg <= 0;
            write_addr <= 0;
            instruction_count <= 0;
            done_reg <= 0;
            error_reg <= 0;
        end
        else begin
            pc <= next_pc;
            status_reg <= next_status;
            dir_reg <= next_dir_reg;
            write_reg <= next_write_reg;
            read_reg <= next_read_reg;
            wait_buffer <= next_wait_buffer;
            chunk_counter <= next_chunk_counter;
            assembly_reg <= next_assembly_reg;
            write_addr <= next_write_addr;
            instruction_count <= next_instruction_count;
            done_reg <= next_done_reg;
            error_reg <= next_error_reg;
            if (mem_write_en)
                instruction_mem[write_addr] <= next_assembly_reg;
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
    next_chunk_counter = chunk_counter;
    next_assembly_reg = assembly_reg;
    next_write_addr = write_addr;
    next_instruction_count = instruction_count;
    next_done_reg = done_reg;
    next_error_reg = error_reg;
    mem_write_en = 0;
    // Implement opcode-dependent logic here
        if(host_state == HOST_IDLE) begin 
            next_done_reg = 0;
            if(status_reg == LOADING) next_error_reg = 0;
        end
        if (ena == 0) begin
            next_status = IDLE;
            next_dir_reg = 0;
            next_instruction_count = 0;
            next_done_reg = 0;
            next_error_reg = 0;
        end
        else if(host_state == HOST_START && done_reg==0 && status_reg!=LOADING) begin 
            next_status = LOADING; //if host initiates start signal when asic is idle, running, or halted, done=0 means ready to accept
            next_done_reg = 1; //acknowledge sent to host from asic
            next_chunk_counter = 0;
            next_assembly_reg = 0;
            next_write_addr = 0;
            next_instruction_count = 0;
            next_wait_buffer = 0;
            next_dir_reg = 0;
            next_error_reg = 0;
        end
        else if(host_state == HOST_LOAD && done_reg==0 && status_reg == LOADING) begin 
            //implement loading
            if(instruction_count >= 9'd256) next_error_reg = 1; //overflow
            else begin
                if(chunk_counter==0) begin
                    next_assembly_reg[5:0] = data_in;
                    next_chunk_counter = next_chunk_counter + 1;
                    next_done_reg = 1;
                end
                else if(chunk_counter==1) begin
                    next_assembly_reg[11:6] = data_in;
                    next_chunk_counter = next_chunk_counter + 1;
                    next_done_reg = 1;
                end
                else if(chunk_counter==2) begin
                    next_assembly_reg[16:12] = data_in[4:0];
                    mem_write_en = 1; //write to memory
                    next_chunk_counter = 0;
                    next_write_addr = next_write_addr + 1;
                    next_instruction_count = next_instruction_count + 1;
                    next_done_reg = 1;
                end
            end
        end
        else if(host_state == HOST_STOP && done_reg == 0 && status_reg == LOADING) begin
            if(instruction_count > 0 && chunk_counter == 0) begin
                next_status = RUNNING;
                next_pc = 0;
                next_done_reg = 1;
            end
            else next_error_reg = 1;
        end
        else if(status_reg == RUNNING && wait_buffer!=0) begin
            next_wait_buffer = wait_buffer - 1;
        end
        else if(status_reg == RUNNING && pc >= instruction_count) begin
            next_status = HALTED;
            next_error_reg = 1;
            next_dir_reg = 0;
        end
        else if(status_reg == RUNNING) begin
            case(opcode) 
                JUMP: begin
                    if(operand[12:9] != 0 ) begin
                        next_status = HALTED;
                        next_error_reg = 1;
                        next_dir_reg = 0;
                    end
                    else next_pc = operand[8:0];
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
                    next_status = HALTED;
                    next_error_reg = 1;
                    next_dir_reg = 0;
                end
            endcase
        end
        else next_pc = pc;
    end


    assign uio_out = write_reg;
    assign uio_oe = dir_reg;
    //assign uo_out = 8'd0;

    //instruction fetch
    assign instruction = instruction_mem[pc[7:0]];
    assign opcode = instruction[16:13];
    assign operand = instruction[12:0];

    //output from host
    assign host_state = ui_in[7:6];
    assign data_in = ui_in[5:0];

    assign uo_out[0] = done_reg;
    assign uo_out[1] = error_reg;
    assign uo_out[7:2] = 6'd0;

endmodule
