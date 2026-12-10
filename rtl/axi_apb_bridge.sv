`timescale 1ns/1ps

module axi_apb_bridge #(
    parameter int ADDR_WIDTH = 32,
    parameter int DATA_WIDTH = 32
) (
    input  logic clk,
    input  logic rst,

    // AXI4-Lite write address channel
    input  logic [ADDR_WIDTH-1:0] awaddr,
    input  logic                  awvalid,
    output logic                  awready,

    // AXI4-Lite write data channel
    input  logic [DATA_WIDTH-1:0]   wdata,
    input  logic [DATA_WIDTH/8-1:0] wstrb,
    input  logic                    wvalid,
    output logic                    wready,

    // AXI4-Lite write response channel
    output logic [1:0] bresp,
    output logic       bvalid,
    input  logic       bready,

    // AXI4-Lite read address channel
    input  logic [ADDR_WIDTH-1:0] araddr,
    input  logic                  arvalid,
    output logic                  arready,

    // AXI4-Lite read data channel
    output logic [DATA_WIDTH-1:0] rdata,
    output logic [1:0]            rresp,
    output logic                  rvalid,
    input  logic                  rready,

    // APB4 interface
    output logic [ADDR_WIDTH-1:0]   paddr,
    output logic [DATA_WIDTH-1:0]   pwdata,
    output logic [DATA_WIDTH/8-1:0] pstrb,
    output logic                    pwrite,
    output logic                    psel,
    output logic                    penable,
    input  logic                    pready,
    input  logic [DATA_WIDTH-1:0]   prdata,
    input  logic                    pslverr
);

    typedef enum logic [2:0] {
        ST_IDLE       = 3'd0,
        ST_APB_SETUP  = 3'd1,
        ST_APB_ACCESS = 3'd2,
        ST_BRESP      = 3'd3,
        ST_RDATA      = 3'd4
    } state_t;

    state_t state;

    // One-entry buffers for the independent AXI request channels.
    logic [ADDR_WIDTH-1:0] awaddr_reg;
    logic                  awaddr_buf_valid;

    logic [DATA_WIDTH-1:0]   wdata_reg;
    logic [DATA_WIDTH/8-1:0] wstrb_reg;
    logic                    wdata_buf_valid;

    logic [ADDR_WIDTH-1:0] araddr_reg;
    logic                  araddr_buf_valid;

    logic apb_write_reg;

    logic [1:0]            bresp_reg;
    logic [DATA_WIDTH-1:0] rdata_reg;
    logic [1:0]            rresp_reg;

    logic aw_fire;
    logic w_fire;
    logic ar_fire;
    logic write_start;
    logic read_start;

    // READY outputs depend only on registered state and buffer flags.
    // They do not depend combinationally on AWVALID/WVALID/ARVALID.
    always_comb begin
        awready = (state == ST_IDLE) && !awaddr_buf_valid;
        wready  = (state == ST_IDLE) && !wdata_buf_valid;
        arready = (state == ST_IDLE) && !araddr_buf_valid;

        bvalid = (state == ST_BRESP);
        rvalid = (state == ST_RDATA);

        bresp = bresp_reg;
        rdata = rdata_reg;
        rresp = rresp_reg;

        paddr   = apb_write_reg ? awaddr_reg : araddr_reg;
        pwdata  = wdata_reg;
        pstrb   = apb_write_reg ? wstrb_reg : '0;
        pwrite  = apb_write_reg;
        psel    = (state == ST_APB_SETUP) || (state == ST_APB_ACCESS);
        penable = (state == ST_APB_ACCESS);
    end

    assign aw_fire = awvalid && awready;
    assign w_fire  = wvalid  && wready;
    assign ar_fire = arvalid && arready;

    // A complete write has priority over a pending read.
    // A request accepted on this edge may be used immediately after the edge,
    // because its address/data are captured into registers on the same edge.
    assign write_start = (state == ST_IDLE) &&
                         (awaddr_buf_valid || aw_fire) &&
                         (wdata_buf_valid || w_fire);

    assign read_start = (state == ST_IDLE) &&
                        (araddr_buf_valid || ar_fire);

    always_ff @(posedge clk) begin
        if (rst) begin
            state             <= ST_IDLE;

            awaddr_reg        <= '0;
            awaddr_buf_valid  <= 1'b0;

            wdata_reg         <= '0;
            wstrb_reg         <= '0;
            wdata_buf_valid   <= 1'b0;

            araddr_reg        <= '0;
            araddr_buf_valid  <= 1'b0;

            apb_write_reg     <= 1'b0;

            bresp_reg         <= 2'b00;
            rdata_reg         <= '0;
            rresp_reg         <= 2'b00;
        end else begin
            case (state)
                ST_IDLE: begin
                    // Independently capture each channel handshake.
                    if (aw_fire) begin
                        awaddr_reg       <= awaddr;
                        awaddr_buf_valid <= 1'b1;
                    end

                    if (w_fire) begin
                        wdata_reg       <= wdata;
                        wstrb_reg       <= wstrb;
                        wdata_buf_valid <= 1'b1;
                    end

                    if (ar_fire) begin
                        araddr_reg       <= araddr;
                        araddr_buf_valid <= 1'b1;
                    end

                    if (write_start) begin
                        apb_write_reg    <= 1'b1;
                        awaddr_buf_valid <= 1'b0;
                        wdata_buf_valid  <= 1'b0;
                        state            <= ST_APB_SETUP;
                    end else if (read_start) begin
                        apb_write_reg    <= 1'b0;
                        araddr_buf_valid <= 1'b0;
                        state            <= ST_APB_SETUP;
                    end
                end

                ST_APB_SETUP: begin
                    state <= ST_APB_ACCESS;
                end

                ST_APB_ACCESS: begin
                    if (pready) begin
                        if (apb_write_reg) begin
                            bresp_reg <= pslverr ? 2'b10 : 2'b00;
                            state     <= ST_BRESP;
                        end else begin
                            rdata_reg <= prdata;
                            rresp_reg <= pslverr ? 2'b10 : 2'b00;
                            state     <= ST_RDATA;
                        end
                    end
                end

                ST_BRESP: begin
                    if (bready)
                        state <= ST_IDLE;
                end

                ST_RDATA: begin
                    if (rready)
                        state <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
