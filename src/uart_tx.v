module uart_tx #(
    parameter CLK_FREQ = 60_000_000,
    parameter BAUD_RATE = 115200
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] data_in,
    input  wire       start_tx,

    output wire       tx,
    output wire       busy
);

    // --------------------------------------
    // Parameters
    // --------------------------------------
    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;

    // --------------------------------------
    // Internal signals
    // --------------------------------------
    reg o_data;
    reg [1:0] next_state;
    // TODO: Declare the FSM state register
    reg [1:0] state;
    // TODO: Declare the baud counter
    reg [9:0] baud_ctr; //can count till 2^10=1023
    // TODO: Declare the data-bit tracker
    reg [3:0] bit_idx;
    // TODO: Declare the 8-bit PISO register
    reg [7:0] PISO_reg;
    // TODO: Declare baud_tick
    wire baud_tick;
    reg start_count;
    
    // --------------------------------------
    // FSM state definitions
    // --------------------------------------

    // TODO: Define IDLE, START, DATA, STOP
    localparam IDLE = 2'b00,
                START = 2'b01,
                DATA = 2'b10,
                STOP = 2'b11;
    // --------------------------------------
    // Sequential logic
    // --------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin 
            state <= IDLE;
            baud_ctr <= 0;
            bit_idx <= 0;
            start_count <= 0;
            o_data <= 1;
        end
        else begin 
            state <= next_state;
            baud_ctr <= (baud_ctr==10'd520)? 0 : (!start_count ? 0 : baud_ctr + 1); // if the count has reached 520, reset the counter as a bit period has elapsed
            case(state)
                IDLE: begin
                    if(start_tx) begin 
                        start_count <= 0;
                        PISO_reg <= data_in;
                    end
                end
                START: begin
                    start_count <= 1;
                    o_data <= 0;
                    bit_idx <= 0;
                    if (baud_tick) begin
                        o_data <= PISO_reg[bit_idx];
                        bit_idx <= 1;
                    end
                end
                DATA: begin
                    if (baud_tick && bit_idx == 4'b1000) begin 
                        bit_idx <= 0;
                        o_data <= 1;
                    end
                    if (baud_tick && bit_idx != 4'b1000) begin 
                        bit_idx <=  bit_idx + 1;
                        o_data <= PISO_reg[bit_idx];
                    end
                end
            endcase
        end
    end

    always @(*) begin
        if (!rst_n) begin
            // TODO: Reset registers
            next_state = 2'b00;
        end
        else begin
            // TODO: Register updates
            next_state = IDLE;
            case(state)
                IDLE: begin
                    if(start_tx) begin 
                        next_state = START; //wait till start_tx = 1 and switch to START state
                    end
                    else begin 
                        next_state = IDLE;
                    end
                end
                START: begin
                    if (baud_tick) begin
                        next_state = DATA;
                    end
                    else begin
                        next_state = START;
                    end
                end
                DATA: begin
                    if (baud_tick && bit_idx == 4'b1000) begin 
                        next_state = STOP;
                    end
                    else next_state = DATA;
                end
                STOP:
                    if (baud_tick) begin 
                        next_state = IDLE;
                    end
                    else next_state = STOP;
            endcase
            //baud counter update
            
        end
    end

    // --------------------------------------
    // Combinational logic
    // --------------------------------------
    //baud_tick logic 
    assign baud_tick =  (baud_ctr==10'd520)? 1 : 0; // assert a baud_tick if count has reached 520
    // TODO: FSM next-state logic
    // TODO: TX output selection
    assign tx = o_data;
    // TODO: Busy indication
    assign busy = !(state==IDLE);

endmodule