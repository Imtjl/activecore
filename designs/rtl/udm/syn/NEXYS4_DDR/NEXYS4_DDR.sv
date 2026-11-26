/*
 * NEXYS4_DDR.sv
 *
 *  Created on: 01.01.2020
 *      Author: Alexander Antonov <antonov.alex.alex@gmail.com>
 *     License: See LICENSE file for details
 */
 
interface MemSplit32 ();
    logic req;
    logic ack;
    logic [31:0] addr;
    logic we;
    logic [31:0] wdata;
    logic [3:0] be;
    logic resp;
    logic [31:0] rdata;

    modport Master  (output req, input ack, output addr, output we, output wdata, output be, input resp, input rdata);
    modport Slave   (input req, output ack, input addr, input we, input wdata, input be, output resp, output rdata);
endinterface


module NEXYS4_DDR
#( parameter SIM = "NO" )
(
	input 	CLK100MHZ
    , input   CPU_RESETN
    
    , input   [15:0] SW
    , output logic  [15:0] LED

    , input   UART_TXD_IN
    , output  UART_RXD_OUT
);

localparam UDM_BUS_TIMEOUT = (SIM == "YES") ? 100 : (1024*1024*100);
localparam UDM_RTX_EXTERNAL_OVERRIDE = (SIM == "YES") ? "YES" : "NO";

logic clk_gen;
logic pll_locked;

sys_clk sys_clk
(
    .clk_in1(CLK100MHZ)
    , .reset(!CPU_RESETN)
    , .clk_out1(clk_gen)
    , .locked(pll_locked)
);

logic arst;
assign arst = !(CPU_RESETN & pll_locked);

logic srst;
reset_sync reset_sync
(
	.clk_i(clk_gen),
	.arst_i(arst),
	.srst_o(srst)
);

logic udm_reset;

MemSplit32 udm_bus();

udm
#(
    .BUS_TIMEOUT(UDM_BUS_TIMEOUT)
    , .RTX_EXTERNAL_OVERRIDE(UDM_RTX_EXTERNAL_OVERRIDE)
) udm (
	.clk_i(clk_gen)
	, .rst_i(srst)

	, .rx_i(UART_TXD_IN)
	, .tx_o(UART_RXD_OUT)

	, .rst_o(udm_reset)
	
	, .bus_req_o(udm_bus.req)
	, .bus_we_o(udm_bus.we)
	, .bus_addr_bo(udm_bus.addr)
	, .bus_be_bo(udm_bus.be)
	, .bus_wdata_bo(udm_bus.wdata)
	, .bus_ack_i(udm_bus.ack)
	, .bus_resp_i(udm_bus.resp)
	, .bus_rdata_bi(udm_bus.rdata)
);

localparam CSR_LED_ADDR         = 32'h00000000;
localparam CSR_SW_ADDR          = 32'h00000004;
localparam TESTMEM_ADDR         = 32'h80000000;
localparam CSR_SQRT_X_ADDR      = 32'h10000000;
localparam CSR_SQRT_Y_ADDR      = 32'h20000000;
localparam CSR_SQRT_BUSY_ADDR   = 32'h20000004;

localparam TESTMEM_WSIZE_POW    = 10;
localparam TESTMEM_WSIZE        = 2**TESTMEM_WSIZE_POW;

logic udm_testmem_enb;
assign udm_testmem_enb = ((udm_bus.addr >= TESTMEM_ADDR) && (udm_bus.addr < (TESTMEM_ADDR + (TESTMEM_WSIZE*4))));
logic [31:0] udm_testmem_rdata;

logic testmem_p1_we;
logic [TESTMEM_WSIZE_POW-1:0] testmem_p1_addr;
logic [31:0] testmem_p1_wdata;
logic [31:0] testmem_p1_rdata;

// testmem's port1 is inactive
assign testmem_p1_we = 1'b0;
assign testmem_p1_addr = 0;
assign testmem_p1_wdata = 0;

ram_dual #(
    .init_type("none")
    , .init_data("nodata.hex")
    , .dat_width(32)
    , .adr_width(TESTMEM_WSIZE_POW)
    , .mem_size(TESTMEM_WSIZE)
) testmem (
    .clk(clk_gen)

    , .dat0_i(udm_bus.wdata)
    , .adr0_i(udm_bus.addr[31:2])
    , .we0_i(udm_bus.req && udm_bus.we && udm_testmem_enb)
    , .dat0_o(udm_testmem_rdata)

    , .dat1_i(testmem_p1_wdata)
    , .adr1_i(testmem_p1_addr)
    , .we1_i(testmem_p1_we)
    , .dat1_o(testmem_p1_rdata) 
);

// Four consecutive word addresses. Writing the fourth starts the batch.
localparam BATCH_X_BASE = 32'h1000_0010;
localparam BATCH_Y_BASE = 32'h2000_0010;
logic [31:0] inputs_q [0:3], results_q [0:3];
logic [2:0] send_pos, recv_pos;  // 0..3: word index; 4: finished
wire sqrt_busy = recv_pos < 4;
wire write_req = udm_bus.req && udm_bus.ack && udm_bus.we;
wire batch_write = write_req && udm_bus.addr[31:4] == BATCH_X_BASE[31:4]
                             && udm_bus.addr[1:0] == 0;
wire [1:0] word_index = udm_bus.addr[3:2];
wire result_valid;
wire [31:0] sqrt_y;

always_ff @(posedge clk_gen) begin
    if (srst) begin
        send_pos <= 4;
        recv_pos <= 4;
        for (int i = 0; i < 4; i++) begin
            inputs_q[i] <= 0;
            results_q[i] <= 0;
        end
    end else if (sqrt_busy) begin
        if (send_pos < 4)
            send_pos <= send_pos + 1'b1;
        if (result_valid) begin
            results_q[recv_pos[1:0]] <= sqrt_y;
            recv_pos <= recv_pos + 1'b1;
        end
    end else if (batch_write) begin
        inputs_q[word_index] <= udm_bus.wdata;
        if (word_index == 3) begin
            send_pos <= 0;
            recv_pos <= 0;
        end
    end else if (write_req && udm_bus.addr == CSR_SQRT_X_ADDR) begin
        // Old X/Y interface runs just the last slot.
        inputs_q[3] <= udm_bus.wdata;
        send_pos <= 3;
        recv_pos <= 3;
    end
end

(* keep_hierarchy = "yes" *)
sqrt_pipeline sqrt_pipeline (
    .clk_i(clk_gen), .rst_i(srst),
    .valid_i(send_pos < 4), .x_bi(inputs_q[send_pos[1:0]]),
    .valid_o(result_valid), .y_bo(sqrt_y)
);

assign udm_bus.ack = udm_bus.req;   // bus always ready to accept request
logic udm_csr_resp, udm_testmem_resp;
logic [31:0] udm_csr_rdata;

// bus request
always @(posedge clk_gen)
    begin
    udm_csr_resp <= 1'b0;
    udm_testmem_resp <= 1'b0;
    
    if (srst)
        begin
        LED <= 16'hffff;
        end
    
    else
        begin
        
        if (udm_bus.req && udm_bus.ack)
            begin
            
            if (udm_bus.we)     // writing
                begin
                if (udm_bus.addr == CSR_LED_ADDR) LED <= udm_bus.wdata;
                end
            
            else                // reading
                begin
                if (udm_bus.addr == CSR_LED_ADDR)
                    begin
                    udm_csr_resp <= 1'b1;
                    udm_csr_rdata <= LED;
                    end
                if (udm_bus.addr == CSR_SW_ADDR)
                    begin
                    udm_csr_resp <= 1'b1;
                    udm_csr_rdata <= SW;
                    end
                if (udm_bus.addr == CSR_SQRT_X_ADDR)
                    begin
                    udm_csr_resp <= 1'b1;
                    udm_csr_rdata <= inputs_q[3];
                    end
                if (udm_bus.addr == CSR_SQRT_Y_ADDR)
                    begin
                    udm_csr_resp <= 1'b1;
                    udm_csr_rdata <= results_q[3];
                    end
                if (udm_bus.addr[31:4] == BATCH_Y_BASE[31:4] && udm_bus.addr[1:0] == 0)
                    begin
                    udm_csr_resp <= 1'b1;
                    udm_csr_rdata <= results_q[word_index];
                    end
                if (udm_bus.addr == CSR_SQRT_BUSY_ADDR)
                    begin
                    udm_csr_resp <= 1'b1;
                    udm_csr_rdata <= {31'd0, sqrt_busy};
                    end
                udm_testmem_resp <= udm_testmem_enb;
                end
            end
        
        end
    end

// bus response
assign udm_bus.resp = udm_csr_resp | udm_testmem_resp;
assign udm_bus.rdata = (udm_csr_rdata & {32{udm_csr_resp}}) | (udm_testmem_rdata & {32{udm_testmem_resp}});

endmodule
