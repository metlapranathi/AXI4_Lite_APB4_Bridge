`timescale 1ns/1ps

module axi_apb_bridge_tb;
    localparam int ADDR_WIDTH = 32;
    localparam int DATA_WIDTH = 32;
    localparam int STRB_WIDTH = DATA_WIDTH / 8;
    localparam int TIMEOUT_CYCLES = 100;
    localparam int MAX_LOG = 64;

    logic clk;
    logic rst;

    logic [ADDR_WIDTH-1:0] awaddr;
    logic awvalid;
    logic awready;

    logic [DATA_WIDTH-1:0] wdata;
    logic [STRB_WIDTH-1:0] wstrb;
    logic wvalid;
    logic wready;

    logic [1:0] bresp;
    logic bvalid;
    logic bready;

    logic [ADDR_WIDTH-1:0] araddr;
    logic arvalid;
    logic arready;

    logic [DATA_WIDTH-1:0] rdata;
    logic [1:0] rresp;
    logic rvalid;
    logic rready;

    logic [ADDR_WIDTH-1:0] paddr;
    logic [DATA_WIDTH-1:0] pwdata;
    logic [STRB_WIDTH-1:0] pstrb;
    logic pwrite;
    logic psel;
    logic penable;
    logic pready;
    logic [DATA_WIDTH-1:0] prdata;
    logic pslverr;

    logic [DATA_WIDTH-1:0] apb_read_data;
    logic apb_error;
    integer apb_wait_cycles;
    integer apb_access_count;
    integer last_apb_access_cycles;

    integer access_count;
    logic [ADDR_WIDTH-1:0] access_addr [0:MAX_LOG-1];
    logic access_write [0:MAX_LOG-1];
    logic [DATA_WIDTH-1:0] access_wdata [0:MAX_LOG-1];
    logic [STRB_WIDTH-1:0] access_strb [0:MAX_LOG-1];
    logic [DATA_WIDTH-1:0] access_rdata [0:MAX_LOG-1];
    logic access_error [0:MAX_LOG-1];

    logic setup_seen;
    logic wait_active;
    logic [ADDR_WIDTH-1:0] held_paddr;
    logic [DATA_WIDTH-1:0] held_pwdata;
    logic [STRB_WIDTH-1:0] held_pstrb;
    logic held_pwrite;

    integer i;
    integer base_access_count;

    axi_apb_bridge #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(DATA_WIDTH)
    ) dut (
        .clk(clk), .rst(rst),
        .awaddr(awaddr), .awvalid(awvalid), .awready(awready),
        .wdata(wdata), .wstrb(wstrb), .wvalid(wvalid), .wready(wready),
        .bresp(bresp), .bvalid(bvalid), .bready(bready),
        .araddr(araddr), .arvalid(arvalid), .arready(arready),
        .rdata(rdata), .rresp(rresp), .rvalid(rvalid), .rready(rready),
        .paddr(paddr), .pwdata(pwdata), .pstrb(pstrb),
        .pwrite(pwrite), .psel(psel), .penable(penable),
        .pready(pready), .prdata(prdata), .pslverr(pslverr)
    );

    always #5 clk = ~clk;

    // APB peripheral model. PREADY is asserted after the selected number
    // of wait cycles. PRDATA and PSLVERR are programmable by the test.
    always_comb begin
        pready  = 1'b0;
        prdata  = apb_read_data;
        pslverr = apb_error;
        if (psel && penable && (apb_access_count >= apb_wait_cycles))
            pready = 1'b1;
    end

    // APB access counter and transaction log.
    always @(posedge clk) begin
        if (rst) begin
            apb_access_count       <= 0;
            last_apb_access_cycles <= 0;
            access_count            = 0;
        end else if (psel && !penable) begin
            apb_access_count <= 0;
        end else if (psel && penable) begin
            apb_access_count <= apb_access_count + 1;
            if (pready) begin
                last_apb_access_cycles <= apb_access_count + 1;
                if (access_count < MAX_LOG) begin
                    access_addr[access_count]  = paddr;
                    access_write[access_count] = pwrite;
                    access_wdata[access_count] = pwdata;
                    access_strb[access_count] = pstrb;
                    access_rdata[access_count] = prdata;
                    access_error[access_count] = pslverr;
                    access_count = access_count + 1;
                end else begin
                    $display("[FAIL] APB access log overflow");
                    $fatal(1);
                end
                $display("[%0t] APB ACCESS: %s ADDR=%h WDATA=%h STRB=%h ERROR=%b",
                         $time, pwrite ? "WRITE" : "READ",
                         paddr, pwdata, pstrb, pslverr);
            end
        end else begin
            apb_access_count <= 0;
        end
    end

    // Protocol checks: PSTRB must be zero on reads; APB access must follow
    // setup; APB control/address/data must remain stable during wait states.
    always @(posedge clk) begin
        if (rst) begin
            setup_seen <= 1'b0;
            wait_active <= 1'b0;
            held_paddr <= '0;
            held_pwdata <= '0;
            held_pstrb <= '0;
            held_pwrite <= 1'b0;
        end else begin
            if (psel && !pwrite && (pstrb !== '0)) begin
                $display("[FAIL] PSTRB must be zero during APB reads; got %b", pstrb);
                $fatal(1);
            end

            if (wait_active && !(psel && penable)) begin
                $display("[FAIL] PSEL/PENABLE dropped before the APB transfer completed");
                $fatal(1);
            end

            if (psel && !penable)
                setup_seen <= 1'b1;

            if (psel && penable) begin
                if (!setup_seen) begin
                    $display("[FAIL] APB ACCESS phase occurred without a preceding SETUP phase");
                    $fatal(1);
                end

                if (wait_active) begin
                    if ((paddr !== held_paddr) ||
                        (pwdata !== held_pwdata) ||
                        (pstrb !== held_pstrb) ||
                        (pwrite !== held_pwrite)) begin
                        $display("[FAIL] APB control/address/data changed during wait states");
                        $fatal(1);
                    end
                end

                if (!pready) begin
                    wait_active <= 1'b1;
                    held_paddr <= paddr;
                    held_pwdata <= pwdata;
                    held_pstrb <= pstrb;
                    held_pwrite <= pwrite;
                end else begin
                    wait_active <= 1'b0;
                    setup_seen <= 1'b0;
                end
            end

            if (!psel) begin
                setup_seen <= 1'b0;
                wait_active <= 1'b0;
            end
        end
    end

    task automatic wait_for_aw_handshake;
        integer cycles;
        begin
            cycles = 0;
            do begin
                @(posedge clk);
                cycles = cycles + 1;
            end while ((awready !== 1'b1) && (cycles < TIMEOUT_CYCLES));
            if (awready !== 1'b1) begin
                $display("[FAIL] Timeout waiting for AWREADY");
                $fatal(1);
            end
        end
    endtask

    task automatic wait_for_w_handshake;
        integer cycles;
        begin
            cycles = 0;
            do begin
                @(posedge clk);
                cycles = cycles + 1;
            end while ((wready !== 1'b1) && (cycles < TIMEOUT_CYCLES));
            if (wready !== 1'b1) begin
                $display("[FAIL] Timeout waiting for WREADY");
                $fatal(1);
            end
        end
    endtask

    task automatic wait_for_ar_handshake;
        integer cycles;
        begin
            cycles = 0;
            do begin
                @(posedge clk);
                cycles = cycles + 1;
            end while ((arready !== 1'b1) && (cycles < TIMEOUT_CYCLES));
            if (arready !== 1'b1) begin
                $display("[FAIL] Timeout waiting for ARREADY");
                $fatal(1);
            end
        end
    endtask

    task automatic check_b_response(
        input logic [1:0] expected_resp,
        input integer stall_cycles
    );
        integer cycles;
        integer j;
        begin
            cycles = 0;
            while ((bvalid !== 1'b1) && (cycles < TIMEOUT_CYCLES)) begin
                @(posedge clk);
                cycles = cycles + 1;
            end
            if (bvalid !== 1'b1) begin
                $display("[FAIL] Timeout waiting for BVALID");
                $fatal(1);
            end
            if (bresp !== expected_resp) begin
                $display("[FAIL] BRESP expected=%b got=%b", expected_resp, bresp);
                $fatal(1);
            end

            // Hold BREADY low and prove the response remains asserted/stable.
            for (j = 0; j < stall_cycles; j = j + 1) begin
                @(posedge clk);
                if ((bvalid !== 1'b1) || (bresp !== expected_resp)) begin
                    $display("[FAIL] B response did not remain stable under backpressure");
                    $fatal(1);
                end
            end

            @(negedge clk);
            bready = 1'b1;
            @(posedge clk);
            @(negedge clk);
            bready = 1'b0;
        end
    endtask

    task automatic check_r_response(
        input logic [DATA_WIDTH-1:0] expected_data,
        input logic [1:0] expected_resp,
        input integer stall_cycles
    );
        integer cycles;
        integer j;
        begin
            cycles = 0;
            while ((rvalid !== 1'b1) && (cycles < TIMEOUT_CYCLES)) begin
                @(posedge clk);
                cycles = cycles + 1;
            end
            if (rvalid !== 1'b1) begin
                $display("[FAIL] Timeout waiting for RVALID");
                $fatal(1);
            end
            if (rdata !== expected_data) begin
                $display("[FAIL] RDATA expected=%h got=%h", expected_data, rdata);
                $fatal(1);
            end
            if (rresp !== expected_resp) begin
                $display("[FAIL] RRESP expected=%b got=%b", expected_resp, rresp);
                $fatal(1);
            end

            // Hold RREADY low and prove the response remains asserted/stable.
            for (j = 0; j < stall_cycles; j = j + 1) begin
                @(posedge clk);
                if ((rvalid !== 1'b1) ||
                    (rdata !== expected_data) ||
                    (rresp !== expected_resp)) begin
                    $display("[FAIL] R response did not remain stable under backpressure");
                    $fatal(1);
                end
            end

            @(negedge clk);
            rready = 1'b1;
            @(posedge clk);
            @(negedge clk);
            rready = 1'b0;
        end
    endtask

    // Compare the actual completed APB transfer against the expected
    // transaction. The log entry is captured only when ACCESS completes.
    task automatic check_apb_log_entry(
        input integer index,
        input logic expected_write,
        input logic [ADDR_WIDTH-1:0] expected_addr,
        input logic [DATA_WIDTH-1:0] expected_wdata,
        input logic [STRB_WIDTH-1:0] expected_strb,
        input logic [DATA_WIDTH-1:0] expected_rdata,
        input logic expected_error
    );
        begin
            if ((index < 0) || (index >= access_count)) begin
                $display("[FAIL] APB log index %0d is invalid (access_count=%0d)",
                         index, access_count);
                $fatal(1);
            end

            if (access_write[index] !== expected_write) begin
                $display("[FAIL] APB direction mismatch at log[%0d]: expected write=%b got=%b",
                         index, expected_write, access_write[index]);
                $fatal(1);
            end
            if (access_addr[index] !== expected_addr) begin
                $display("[FAIL] APB address mismatch at log[%0d]: expected=%h got=%h",
                         index, expected_addr, access_addr[index]);
                $fatal(1);
            end
            if (access_strb[index] !== (expected_write ? expected_strb : '0)) begin
                $display("[FAIL] APB strobe mismatch at log[%0d]: expected=%h got=%h",
                         index, (expected_write ? expected_strb : '0), access_strb[index]);
                $fatal(1);
            end
            if (expected_write) begin
                if (access_wdata[index] !== expected_wdata) begin
                    $display("[FAIL] APB write-data mismatch at log[%0d]: expected=%h got=%h",
                             index, expected_wdata, access_wdata[index]);
                    $fatal(1);
                end
            end else begin
                if (access_rdata[index] !== expected_rdata) begin
                    $display("[FAIL] APB read-data mismatch at log[%0d]: expected=%h got=%h",
                             index, expected_rdata, access_rdata[index]);
                    $fatal(1);
                end
            end
            if (access_error[index] !== expected_error) begin
                $display("[FAIL] APB error mismatch at log[%0d]: expected=%b got=%b",
                         index, expected_error, access_error[index]);
                $fatal(1);
            end

            $display("[PASS] APB payload check: %s addr=%h",
                     expected_write ? "WRITE" : "READ", expected_addr);
        end
    endtask

    task automatic axi_write_both(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [DATA_WIDTH-1:0] data,
        input logic [STRB_WIDTH-1:0] strb,
        input logic [1:0] expected_resp,
        input integer b_stall
    );
        integer cycles;
        begin
            @(negedge clk);
            awaddr = addr;
            awvalid = 1'b1;
            wdata = data;
            wstrb = strb;
            wvalid = 1'b1;

            cycles = 0;
            do begin
                @(posedge clk);
                cycles = cycles + 1;
            end while (!((awready === 1'b1) && (wready === 1'b1)) &&
                         (cycles < TIMEOUT_CYCLES));
            if (!((awready === 1'b1) && (wready === 1'b1))) begin
                $display("[FAIL] Timeout waiting for simultaneous AW/W handshakes");
                $fatal(1);
            end

            @(negedge clk);
            awvalid = 1'b0;
            wvalid = 1'b0;

            check_b_response(expected_resp, b_stall);
            check_apb_log_entry(access_count-1, 1'b1, addr, data, strb,
                                '0, (expected_resp == 2'b10));
            $display("[PASS] AXI WRITE addr=%h data=%h strb=%h", addr, data, strb);
        end
    endtask

    task automatic axi_write_aw_first(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [DATA_WIDTH-1:0] data,
        input logic [STRB_WIDTH-1:0] strb
    );
        begin
            @(negedge clk);
            awaddr = addr;
            awvalid = 1'b1;
            wait_for_aw_handshake();
            @(negedge clk);
            awvalid = 1'b0;

            @(negedge clk);
            wdata = data;
            wstrb = strb;
            wvalid = 1'b1;
            wait_for_w_handshake();
            @(negedge clk);
            wvalid = 1'b0;

            check_b_response(2'b00, 0);
            check_apb_log_entry(access_count-1, 1'b1, addr, data, strb,
                                '0, 1'b0);
            $display("[PASS] AW-FIRST AXI WRITE addr=%h data=%h strb=%h", addr, data, strb);
        end
    endtask

    task automatic axi_write_w_first(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [DATA_WIDTH-1:0] data,
        input logic [STRB_WIDTH-1:0] strb
    );
        begin
            @(negedge clk);
            wdata = data;
            wstrb = strb;
            wvalid = 1'b1;
            wait_for_w_handshake();
            @(negedge clk);
            wvalid = 1'b0;

            @(negedge clk);
            awaddr = addr;
            awvalid = 1'b1;
            wait_for_aw_handshake();
            @(negedge clk);
            awvalid = 1'b0;

            check_b_response(2'b00, 0);
            check_apb_log_entry(access_count-1, 1'b1, addr, data, strb,
                                '0, 1'b0);
            $display("[PASS] W-FIRST AXI WRITE addr=%h data=%h strb=%h", addr, data, strb);
        end
    endtask

    task automatic axi_read(
        input logic [ADDR_WIDTH-1:0] addr,
        input logic [DATA_WIDTH-1:0] expected_data,
        input logic [1:0] expected_resp,
        input integer r_stall
    );
        begin
            @(negedge clk);
            araddr = addr;
            arvalid = 1'b1;
            wait_for_ar_handshake();
            @(negedge clk);
            arvalid = 1'b0;

            check_r_response(expected_data, expected_resp, r_stall);
            check_apb_log_entry(access_count-1, 1'b0, addr, '0, '0,
                                expected_data, (expected_resp == 2'b10));
            $display("[PASS] AXI READ addr=%h data=%h", addr, expected_data);
        end
    endtask

    task automatic test_simultaneous_read_write;
        integer cycles;
        begin
            base_access_count = access_count;
            @(negedge clk);
            awaddr = 32'h0000_5100;
            awvalid = 1'b1;
            wdata = 32'hA1B2_C3D4;
            wstrb = 4'b1111;
            wvalid = 1'b1;
            araddr = 32'h0000_5200;
            arvalid = 1'b1;

            cycles = 0;
            do begin
                @(posedge clk);
                cycles = cycles + 1;
            end while (!((awready === 1'b1) && (wready === 1'b1) &&
                         (arready === 1'b1)) && (cycles < TIMEOUT_CYCLES));
            if (!((awready === 1'b1) && (wready === 1'b1) &&
                  (arready === 1'b1))) begin
                $display("[FAIL] Timeout accepting simultaneous read/write requests");
                $fatal(1);
            end

            @(negedge clk);
            awvalid = 1'b0;
            wvalid = 1'b0;
            arvalid = 1'b0;

            check_b_response(2'b00, 0);
            check_r_response(32'hCAFE_5200, 2'b00, 0);

            if (access_count < (base_access_count + 2)) begin
                $display("[FAIL] Expected two APB accesses for simultaneous read/write test");
                $fatal(1);
            end
            check_apb_log_entry(base_access_count, 1'b1,
                                32'h0000_5100, 32'hA1B2_C3D4, 4'b1111,
                                '0, 1'b0);
            check_apb_log_entry(base_access_count+1, 1'b0,
                                32'h0000_5200, '0, '0,
                                32'hCAFE_5200, 1'b0);
            $display("[PASS] Simultaneous read/write: write serviced before pending read");
        end
    endtask

    task automatic test_reset_during_apb_access;
        integer cycles;
        begin
            apb_wait_cycles = 20;
            @(negedge clk);
            awaddr = 32'h0000_6100;
            awvalid = 1'b1;
            wdata = 32'hDEAD_6100;
            wstrb = 4'b1111;
            wvalid = 1'b1;

            cycles = 0;
            do begin
                @(posedge clk);
                cycles = cycles + 1;
            end while (!((awready === 1'b1) && (wready === 1'b1)) &&
                         (cycles < TIMEOUT_CYCLES));
            if (!((awready === 1'b1) && (wready === 1'b1))) begin
                $display("[FAIL] Timeout launching reset-during-access write");
                $fatal(1);
            end
            @(negedge clk);
            awvalid = 1'b0;
            wvalid = 1'b0;

            cycles = 0;
            while (!(psel && penable) && (cycles < TIMEOUT_CYCLES)) begin
                @(posedge clk);
                cycles = cycles + 1;
            end
            if (!(psel && penable)) begin
                $display("[FAIL] Timeout waiting for APB ACCESS before reset test");
                $fatal(1);
            end

            @(negedge clk);
            rst = 1'b1;
            @(posedge clk);
            @(negedge clk);
            rst = 1'b0;
            #1;

            if (psel || penable || bvalid || rvalid) begin
                $display("[FAIL] Reset did not clear active APB/AXI transaction state");
                $fatal(1);
            end
            apb_wait_cycles = 0;
            $display("[PASS] Reset during APB access cancels the in-flight transaction");
        end
    endtask

    initial begin
        clk = 1'b0;
        rst = 1'b1;

        awaddr = '0;
        awvalid = 1'b0;
        wdata = '0;
        wstrb = '0;
        wvalid = 1'b0;
        bready = 1'b0;

        araddr = '0;
        arvalid = 1'b0;
        rready = 1'b0;

        apb_read_data = 32'hA5A5_1234;
        apb_error = 1'b0;
        apb_wait_cycles = 0;
        apb_access_count = 0;
        last_apb_access_cycles = 0;
        access_count = 0;
        setup_seen = 1'b0;
        wait_active = 1'b0;
        held_paddr = '0;
        held_pwdata = '0;
        held_pstrb = '0;
        held_pwrite = 1'b0;
        base_access_count = 0;
        for (i = 0; i < MAX_LOG; i = i + 1) begin
            access_addr[i] = '0;
            access_write[i] = 1'b0;
            access_wdata[i] = '0;
            access_strb[i] = '0;
            access_rdata[i] = '0;
            access_error[i] = 1'b0;
        end

        $dumpfile("sim_results/axi_apb_bridge_wave.vcd");
        $dumpvars(0, axi_apb_bridge_tb);

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 1'b0;

        // 1. Normal full-strobe write.
        axi_write_both(32'h0000_1000, 32'hDEAD_BEEF, 4'b1111, 2'b00, 0);

        // 2. Normal read.
        apb_read_data = 32'h1234_5678;
        axi_read(32'h0000_2000, 32'h1234_5678, 2'b00, 0);

        // 3. AW channel arrives before W channel.
        axi_write_aw_first(32'h0000_2500, 32'h1122_3344, 4'b1111);

        // 4. W channel arrives before AW channel; partial byte strobe.
        axi_write_w_first(32'h0000_2700, 32'h5566_7788, 4'b0101);
        if (access_strb[access_count-1] !== 4'b0101) begin
            $display("[FAIL] W-first partial byte strobe was not forwarded correctly");
            $fatal(1);
        end
        $display("[PASS] Partial byte strobe 0101 forwarded correctly");

        // 5. APB read wait states.
        apb_wait_cycles = 2;
        apb_read_data = 32'h8765_4321;
        axi_read(32'h0000_2600, 32'h8765_4321, 2'b00, 0);
        if (last_apb_access_cycles < 3) begin
            $display("[FAIL] APB read wait-state test did not insert expected wait cycles");
            $fatal(1);
        end
        $display("[PASS] APB read wait states: %0d access cycles", last_apb_access_cycles);

        // 6. APB write wait states plus another partial strobe pattern.
        apb_wait_cycles = 2;
        axi_write_both(32'h0000_2800, 32'h89AB_CDEF, 4'b1010, 2'b00, 0);
        if (last_apb_access_cycles < 3) begin
            $display("[FAIL] APB write wait-state test did not insert expected wait cycles");
            $fatal(1);
        end
        if (access_strb[access_count-1] !== 4'b1010) begin
            $display("[FAIL] APB write partial strobe 1010 was not forwarded correctly");
            $fatal(1);
        end
        $display("[PASS] APB write wait states and partial strobe 1010");
        apb_wait_cycles = 0;

        // 7. Write response backpressure: BREADY held low for several cycles.
        axi_write_both(32'h0000_3000, 32'hCAFE_BABE, 4'b1111, 2'b00, 3);
        $display("[PASS] B-channel backpressure (3 cycles)");

        // 8. Read response backpressure: RREADY held low for several cycles.
        apb_read_data = 32'h0BAD_F00D;
        axi_read(32'h0000_4000, 32'h0BAD_F00D, 2'b00, 3);
        $display("[PASS] R-channel backpressure (3 cycles)");

        // 9. APB error mapping for write and read.
        apb_error = 1'b1;
        axi_write_both(32'h0000_4100, 32'hFACE_CAFE, 4'b1111, 2'b10, 0);
        apb_read_data = 32'hFEED_C0DE;
        axi_read(32'h0000_4200, 32'hFEED_C0DE, 2'b10, 0);
        apb_error = 1'b0;
        $display("[PASS] APB PSLVERR mapped to AXI SLVERR for read and write");

        // 10. Simultaneous read/write requests: write must be serviced first.
        apb_read_data = 32'hCAFE_5200;
        test_simultaneous_read_write();

        // 11. Reset while an APB transaction is stalled in ACCESS.
        test_reset_during_apb_access();

        // 12. Prove the bridge still accepts a fresh transaction after reset.
        axi_write_both(32'h0000_6200, 32'h1234_ABCD, 4'b1111, 2'b00, 0);
        $display("[PASS] Bridge accepts a new transaction after reset recovery");

        $display("");
        $display("====================================================");
        $display(" ALL AXI4-LITE TO APB4 BRIDGE TESTS PASSED");
        $display("====================================================");
        #20;
        $finish;
    end

endmodule
