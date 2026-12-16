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

    // Declare remaining registers here


    // Execution state encodings
    localparam [1:0] IDLE = 2'b00;
    localparam [1:0] LOADING = 2'b01;
    localparam [1:0] RUNNING = 2'b10;
    localparam [1:0] HALTED = 2'b11;

    // Define remaining states here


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
    end


    // Combinational logic
    assign uio_out = write_reg;
    assign uio_oe = dir_reg;
    assign uo_out = 8'd0;


endmodule
