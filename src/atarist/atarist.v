/********************************************/
/*       Atari ST/STe/Mega STe core         */
/********************************************/

module atarist (
	// System clocks / reset / settings
	input wire		   clk_32,
	input wire		   porb,
	input wire		   resb,

	// Video output
	input wire		   mono_detect, // low for monochrome
	output wire [3:0]  r,
	output wire [3:0]  g,
	output wire [3:0]  b,
	output wire		   hsync_n,
	output wire		   vsync_n,
	output wire		   de,
	output wire		   blank_n,

    // keyboard, mouse and joystick(s)
	output wire [14:0] keyboard_matrix_out,
	input wire [7:0]   keyboard_matrix_in,
	input wire [5:0]   joy0,
	input wire [4:0]   joy1,

	// Sound output
	output wire [14:0] audio_mix_l,
	output wire [14:0] audio_mix_r,

    // floppy disk/sd card interface
	output [31:0]	   sd_lba,
	output [1:0]	   sd_rd,
	output [1:0]	   sd_wr,
	input			   sd_ack,
	input [8:0]		   sd_buff_addr,
	input [7:0]		   sd_dout,
	output [7:0]	   sd_din,
	input			   sd_dout_strobe,

	// generic sd card services
	input [3:0]		   sd_img_mounted,
	input [63:0]	   sd_img_size,

    // ACSI disk/sd card interface
	output [1:0]	   acsi_rd_req,
	output [1:0]	   acsi_wr_req,
	output [31:0]	   acsi_sd_lba,
 	input			   acsi_sd_done,
 	input			   acsi_sd_busy,
	input			   acsi_sd_rd_byte_strobe,
	input [7:0]		   acsi_sd_rd_byte,
	output [7:0]	   acsi_sd_wr_byte,
	input [8:0]		   acsi_sd_byte_addr,

    // RTC real time data e.g. via NTP
	input [11:0]	   rtc,
					 
    // serial/rs232 to MCU
	output [31:0]	   serial_status,
	output [7:0]	   serial_tx_available,
	input			   serial_tx_strobe,
	output [7:0]	   serial_tx_data,
	output [7:0]	   serial_rx_available,
	input			   serial_rx_strobe,
	input [7:0]		   serial_rx_data,
				
	// MIDI UART
	input wire		   midi_rx,
	output wire		   midi_tx,

	// printer signals
	output			   parallel_strobe_oe,
	input			   parallel_strobe_in, 
	output			   parallel_strobe_out, 
	output			   parallel_data_oe,
	input [7:0]		   parallel_data_in,
	output [7:0]	   parallel_data_out,
	input			   parallel_busy, 

    // enable STE and extra 8MB ram
    input wire		   ste,
    input wire		   mste,         // Mega STE (requires ste)
    input wire		   enable_extra_ram,
    input wire		   blitter_en,
    input [1:0]		   floppy_protected, // floppy A/B write protect
	input			   cubase_en,
				
	// DRAM interface
	output wire		   ram_ras_n,
	output wire		   ram_cash_n,
	output wire		   ram_casl_n,
	output wire		   ram_we_n,
	output wire		   ram_ref,
	output wire [23:1] ram_addr,
	output wire [15:0] ram_data_in,
	input wire [15:0]  ram_data_out,

	// TOS ROM interface
	output wire		   rom_n, 
	output wire [23:1] rom_addr,
	input wire [15:0]  rom_data_out,
	output wire		   rom_stream,      // ask the flash controller to read ahead
	input wire		   rom_stream_ok,   // the flash controller can read ahead
	output wire		   rom_stream_hit,  // this ROM cycle reads word rom_stream_word
	output wire [3:0]  rom_stream_word,  // of the stream in buffer rom_stream_buf
	output wire		   rom_stream_buf,   // (or the buffer for a new stream)
				
	// export all LEDs
	output wire [3:0]  leds
);

// registered reset signals
reg         reset;
reg         peripheral_reset;
reg         mcu_reset_n = 1'b1;
reg   [6:0] reset_cnt = 7'h7f;
reg         cpu_reset_n_d;
wire        ext_reset = !resb;

// rom cartridge related signals
wire 	    cart_n;   
wire [15:0] cart_data_out;
   
always @(posedge clk_32) begin

    cpu_reset_n_d <= cpu_reset_n_o;

	reset <= reset_cnt != 0;

	if (reset_cnt != 0) reset_cnt <= reset_cnt - 1'd1;
	if (ext_reset) reset_cnt <= 7'h7f;

	peripheral_reset <= reset | ~cpu_reset_n_o;

	// don't keep the GSTMCU in reset, because its signals are needed for the SDRAM controller
	if (reset_cnt == 10) mcu_reset_n <= 0;
	else if (reset_cnt < 8) mcu_reset_n <= 1;
	if (~cpu_reset_n_o & cpu_reset_n_d) mcu_reset_n <= 0;
end

// generate 2.4576MHz MFP clock
reg [31:0]  clk_cnt_mfp;
reg 	    clk_mfp_en;

localparam SYSTEM_CLOCK = 32'd32_084_988;
localparam MFP_CLOCK    =  32'd2_457_600;

always @(posedge clk_32) begin
    if(!porb) begin
        clk_cnt_mfp <= 32'd0;
	    clk_mfp_en <= 1'b0;
    end else begin
	    clk_mfp_en <= 1'b0;
	   
        if(clk_cnt_mfp < SYSTEM_CLOCK)
            clk_cnt_mfp <= clk_cnt_mfp + MFP_CLOCK;
        else begin
            clk_cnt_mfp <= clk_cnt_mfp - SYSTEM_CLOCK + MFP_CLOCK;
            clk_mfp_en <= 1'b1;
        end
    end   
end
   
// MCU signals

wire        mhz4, mhz4_en, clk16;
wire        mcu_dtack_n;
wire        ras0_n, ras1_n;
wire        cas0h_n, cas0l_n, cas1h_n, cas1l_n;
assign      ram_cash_n = cas0h_n & cas1h_n;
assign      ram_casl_n = cas0l_n & cas1l_n;   
wire        mfpint_n, mfpcs_n, mfpiack_n;
wire        sndir, sndcs;
wire        n6850, fcs_n;
wire        rtccs_n, rtcrd_n, rtcwr_n;
wire        sint;
wire [15:0] mcu_dout;
wire        mcu_oe_l, mcu_oe_h;
assign      ram_ras_n = ras0_n & ras1_n;
wire        button_n, joywe_n, joyrl_n, joywl, joyrh_n;

// dma
wire        rdy_o, rdy_i, mcu_bg_n, mcu_br_n, mcu_bgack_n;

// for other peripherals
wire        iodevice = ~as_n & fc2 & (fc0 ^ fc1) & mbus_a[23:16] == 8'hff;

// CPU signals
wire        mhz8, mhz8_en1, mhz8_en2;
wire        berr_n /* verilator public */;
wire        ipl0_n, ipl1_n, ipl2_n;
wire        cpu_fc0, cpu_fc1, cpu_fc2;
wire        cpu_as_n, cpu_rw, cpu_uds_n, cpu_lds_n, vma_n, vpa_n, cpu_E;
wire        cpu_reset_n_o;
wire [15:0] cpu_din, cpu_dout;
wire [23:1] cpu_a /* verilator public */;

// Blitter signals needed beforehand
wire        blitter_br_n;
wire        blitter_bgack_n;
wire        blitter_bg_n;
wire        blitter_sel;
wire [15:0] blitter_data_out;

wire [15:0] dma_data_out;

// Mega STE SCU and cache/cpu control registers (defined below)
wire        mste_dtack;
wire        mste_oe;
wire [15:0] mste_dout;
wire        mste_16mhz, mste_cache;
wire        cache_hit;
wire        as16_wait;
wire [15:0] cache_dout;
// a CPU bus cycle that the GSTMCU doesn't see (yet): at 16 MHz, a cycle
// waiting for the 8 MHz bus. That includes all cache hits: the cache
// decides in the first clk32 cycle of AS, before a cycle can leave the
// wait, and a hit never leaves it. (Not using cache_hit here keeps the tag
// compare out of the GSTMCU's half-cycle paths.)
wire        cpu_as_hidden = as16_wait;
wire        gstmcu_as_n;    // as_n | cpu_as_hidden, see below

assign rom_addr = mbus_a; // cpu_a;
   
wire [7:0] snd_data_out;  
   
assign      cpu_din = 
              ((~fcs_n & rw) ? dma_data_out : 16'hffff) &
              (blitter_sel ? blitter_data_out : 16'hffff) &
              (rdat_n ? 16'hffff : shifter_dout) &
              {8'hff, (mfpcs_n & mfpiack_n) ? 8'hff : mfp_data_out} &
			  (cart_n ? 16'hffff : cart_data_out ) &
              (rom_n ? 16'hffff : rom_data_out) &
              {(n6850 & rw) ? (mbus_a[2] ? midi_acia_data_out : kbd_acia_data_out) : 8'hff, 8'hff} &
              {snd_data_oe_l ? 8'hff : snd_data_out, 8'hff} &
// STE only       {12'hfff, button_n ? 4'hf : ste_buttons} &
// STE only       {joyrh_n ? 8'hff : ste_joy_in[15:8], joyrl_n ? 8'hff : ste_joy_in[7:0]} &
              {12'hfff, (rtccs_n & rw) ? 4'hf : rtc_data_out} &
              (mste_oe ? mste_dout : 16'hffff) &
              (cache_hit ? cache_dout : 16'hffff) &
              {mcu_oe_h ? mcu_dout[15:8] : 8'hff, mcu_oe_l ? mcu_dout[7:0] : 8'hff};

// Shifter signals
wire        cmpcs_n, latch, rdat_n, wdat_n, dcyc_n, sreq, sload_n, mono;
wire [15:0] shifter_dout;
wire [ 7:0] dma_snd_l, dma_snd_r;
wire        mw_clk, mw_data, mw_en_n;   // MicroWire from shifter to LMC1992

`ifndef DISABLE_BLITTER
// combined bus signals
wire        fc0 = blitter_has_bus ? blitter_fc0 : cpu_fc0;
wire        fc1 = blitter_has_bus ? blitter_fc1 : cpu_fc1;
wire        fc2 = blitter_has_bus ? blitter_fc2 : cpu_fc2;
wire        as_n = blitter_has_bus ? blitter_as_n : cpu_as_n;
wire        rw = blitter_has_bus ? blitter_rw_n : cpu_rw;
wire        uds_n = blitter_has_bus ? blitter_ds_n : cpu_uds_n;
wire        lds_n = blitter_has_bus ? blitter_ds_n : cpu_lds_n;
wire        cpu_has_bus = !blitter_has_bus;
wire [23:1] mbus_a = blitter_has_bus ? blitter_addr : cpu_a;
// dout from the current bus master - TODO: merge with cpu_din after adding output enables to GSTMCU
wire [15:0] mbus_dout = !rdat_n ? shifter_dout :
                        !rom_n   ? rom_data_out :
                        blitter_sel ? blitter_data_out :
                        ~rdy_i ? dma_data_out :
                        cpu_dout;

wire        dtack_n = mcu_dtack_n & ~mfp_dtack & blitter_dtack_n & ~mste_dtack;
`else
// combined bus signals
wire        fc0 = cpu_fc0;
wire        fc1 = cpu_fc1;
wire        fc2 = cpu_fc2;
wire        as_n = cpu_as_n;
wire        rw = cpu_rw;
wire        uds_n = cpu_uds_n;
wire        lds_n = cpu_lds_n;
wire        cpu_has_bus = 1'b1;
wire [23:1] mbus_a = cpu_a;
wire [15:0] mbus_dout = !rdat_n ? shifter_dout :
                        !rom_n   ? rom_data_out :
                        ~rdy_i ? dma_data_out :
                        cpu_dout;

wire        dtack_n = mcu_dtack_n & ~mfp_dtack & ~mste_dtack;

// remove blitter from br/bg/bgack chains (keeping some of the blitter signal names)
assign blitter_br_n = 1'b1;
assign blitter_bgack_n = mcu_bgack_n;
assign mcu_bg_n = blitter_bg_n;        // usually chained inside blitter
assign blitter_sel = 1'b0;
assign blitter_data_out = 16'h0000;
wire blitter_irq_n = 1'b1;

`endif

/* ------------------------------------------------------------------------------ */
/* ------------------------- Mega STE SCU and cache control --------------------- */
/* ------------------------------------------------------------------------------ */

// The Mega STE answers in two places where the STE gives a bus error
// (real machine bus error dumps, byte and word access):
// - $FF8E00-$FF8E0F, the SCU (system control unit). An 8 bit device on the
//   lower data lines: byte access works on odd addresses only, word access everywhere.
// - $FF8E20-$FF8E23, the cache/processor control. $FF8E21 bit 0 = cache enable,
//   bit 1 = 16 MHz. The cache can't be enabled at 8 MHz (it reads back as 0 then).
// TOS 2.06 detects a Mega STE by reading $FF8E09 without a bus error.
// - $FF8C80-$FF8C87, the SCC (Z85C30) for the second serial port and LAN. TOS
//   2.06 sets it up at boot and crashes if it isn't there. Only its registers are
//   modelled: no ports, the transmitter is always empty and nothing is received.
// Not implemented: SCU interrupt masking, VME.

wire mste_io  = mste && iodevice;
wire scu_sel  = mste_io && mbus_a[15:4] == 12'h8e0 && !lds_n;
wire mctl_sel = mste_io && mbus_a[15:2] == 14'h2388 && (!lds_n || !uds_n);
wire scc_sel  = mste_io && mbus_a[15:3] == 13'h1190 && (!lds_n || !uds_n);

reg [7:0] scu_sys_mask, scu_sys_int, scu_vme_int, scu_gpr1, scu_gpr2, scu_vme_mask;
reg [7:0] mste_ctl;

assign mste_dtack = scu_sel || mctl_sel || scc_sel;
assign mste_oe    = (scu_sel || mctl_sel || scc_sel) && rw;
assign mste_16mhz = mste && mste_ctl[1];
assign mste_cache = mste && mste_ctl[0];

reg [7:0] scu_dout;
always @(*) begin
	case(mbus_a[3:1])
		3'd0: scu_dout = scu_sys_mask;  // $FF8E01 system interrupt mask
		3'd1: scu_dout = 8'h00;         // $FF8E03 system interrupt state (not modelled)
		3'd2: scu_dout = scu_sys_int;   // $FF8E05 system interrupter
		3'd3: scu_dout = scu_vme_int;   // $FF8E07 VME interrupter
		3'd4: scu_dout = scu_gpr1;      // $FF8E09 general purpose register 1
		3'd5: scu_dout = scu_gpr2;      // $FF8E0B general purpose register 2
		3'd6: scu_dout = scu_vme_mask;  // $FF8E0D VME interrupt mask
		3'd7: scu_dout = 8'h00;         // $FF8E0F VME interrupt state (not modelled)
	endcase
end

// SCC: $FF8C81 control A, $FF8C83 data A, $FF8C85 control B, $FF8C87 data B.
// Control accesses go to the register selected by the previous write to
// register 0, then the pointer returns to 0.
reg  [3:0] scc_ptr;
reg  [7:0] scc_wr2, scc_wr12[0:1], scc_wr13[0:1], scc_wr15[0:1];
reg        scc_sel_d, scc_rw_l, scc_data_l, scc_ch_l, scc_lds_l;
reg  [7:0] scc_din_l;
wire       scc_ch = mbus_a[2];     // 0: channel A, 1: channel B
reg  [7:0] scc_dout;
always @(*) begin
	scc_dout = 8'h00;
	if (!mbus_a[1]) begin
		case (scc_ptr)
			4'd0, 4'd4:   scc_dout = 8'h04;                // RR0: transmit buffer empty
			4'd1, 4'd5:   scc_dout = 8'h01;                // RR1: all sent
			4'd2, 4'd6:   scc_dout = scc_wr2;              // RR2: interrupt vector
			4'd12:        scc_dout = scc_wr12[scc_ch];     // RR12/13: baud rate
			4'd9, 4'd13:  scc_dout = scc_wr13[scc_ch];
			4'd11, 4'd15: scc_dout = scc_wr15[scc_ch];     // RR15: interrupt enables
			default:      scc_dout = 8'h00;
		endcase
	end
end

always @(posedge clk_32) begin
	scc_sel_d <= scc_sel;
	if (scc_sel) begin
		scc_rw_l   <= rw;
		scc_data_l <= mbus_a[1];
		scc_ch_l   <= mbus_a[2];
		scc_lds_l  <= !lds_n;
		scc_din_l  <= mbus_dout[7:0];
	end
	if (peripheral_reset) begin
		scc_ptr <= 4'd0;
	end else if (scc_sel_d && !scc_sel && !scc_data_l) begin
		// end of a control register access
		if (scc_rw_l || !scc_lds_l)
			scc_ptr <= 4'd0;
		else if (scc_ptr == 4'd0)
			scc_ptr <= { scc_din_l[5:3] == 3'b001, scc_din_l[2:0] };
		else begin
			scc_ptr <= 4'd0;
			case (scc_ptr)
				4'd2:  scc_wr2 <= scc_din_l;
				4'd12: scc_wr12[scc_ch_l] <= scc_din_l;
				4'd13: scc_wr13[scc_ch_l] <= scc_din_l;
				4'd15: scc_wr15[scc_ch_l] <= scc_din_l;
				default: ;
			endcase
		end
	end
end

assign mste_dout = scc_sel ? { 8'hff, scc_dout } :
                   scu_sel ? { 8'hff, scu_dout } :
                   (mbus_a[1] == 1'b0) ? { 8'hff, mste_ctl } : 16'hffff;

always @(posedge clk_32) begin
	if (!porb) scu_gpr2 <= 8'h00;          // only cleared at power up
	if (peripheral_reset) begin
		scu_sys_mask <= 8'h00;
		scu_sys_int  <= 8'h00;
		scu_vme_int  <= 8'h00;
		scu_vme_mask <= 8'h00;
		scu_gpr1     <= 8'h01;              // as in Hatari: "TOS v2/v3 crash unless gpr1 is 1"
		mste_ctl     <= 8'h00;              // 8 MHz, no cache
	end else if (!rw) begin
		if (scu_sel) begin
			case(mbus_a[3:1])
				3'd0: scu_sys_mask <= mbus_dout[7:0];
				3'd2: scu_sys_int  <= mbus_dout[7:0];
				3'd3: scu_vme_int  <= mbus_dout[7:0];
				3'd4: scu_gpr1     <= mbus_dout[7:0];
				3'd5: scu_gpr2     <= mbus_dout[7:0];
				3'd6: scu_vme_mask <= mbus_dout[7:0];
				default: ;
			endcase
		end
		if (mctl_sel && mbus_a[1] == 1'b0 && !lds_n)
			mste_ctl <= { mbus_dout[7:1], mbus_dout[0] & mbus_dout[1] };
	end
end

/* ------------------------------------------------------------------------------ */
/* ------------------------------ GSTMCU + Shifter ------------------------------ */
/* ------------------------------------------------------------------------------ */

// auto detect TOS ROM location at end of rom cycle (rising edge of rom_n)
// analyze the reset vector stored at address 4
reg	    rom_nD;
reg	    rom192k;
	    
always @(posedge clk_32) begin
   if( !porb ) begin
      rom192k <= 1'b1;
      rom_nD <= 1'b1;
   end else begin  
      rom_nD <= rom_n;
      if(rom_n == 1'b1 && rom_nD == 1'b0)
	if(rom_addr == 23'd2)
	  rom192k <= rom_data_out == 16'h00fc;
   end
end
   
gstmcu gstmcu (
	.clk32      ( clk_32 ),
	.resb       ( mcu_reset_n ),
	.porb       ( porb ),
	.FC0        ( fc0 ),
	.FC1        ( fc1 ),
	.FC2        ( fc2 ),
	.AS_N       ( gstmcu_as_n ),
	.RW         ( rw ),
	.UDS_N      ( uds_n ),
	.LDS_N      ( lds_n ),
	.VMA_N      ( vma_n ),
	.MFPINT_N   ( mfpint_n ),
	.A          ( mbus_a ), // from CPU bus
	.ADDR       ( ram_addr ),  // to RAM
	// DIN - only interested in sources which can be bus masters (+shifter) - to avoid long combinatorial paths
	.DIN        ( ~rdy_i ? dma_data_out : blitter_sel ? blitter_data_out : !rdat_n  ? shifter_dout : cpu_dout ),
	.DOUT       ( mcu_dout ),
	.OE_L       ( mcu_oe_l ),
	.OE_H       ( mcu_oe_h ),
	.CLK_O      ( clk16 ),
	.MHZ8       ( mhz8 ),
	.MHZ8_EN1   ( mhz8_en1 ),
	.MHZ8_EN2   ( mhz8_en2 ),
	.MHZ4       ( mhz4 ),
	.MHZ4_EN    ( mhz4_en ),
	.RDY_N_I    ( rdy_o ),
	.RDY_N_O    ( rdy_i ),
	// DMA may only take the bus between CPU cycles that the GSTMCU can see
	// (a bus master has to wait for AS to go high after BG)
	.BG_N       ( mcu_bg_n | cpu_as_hidden ),
	.BR_N_I     ( blitter_br_n ),
	.BR_N_O     ( mcu_br_n ),
	.BGACK_N_I  ( 1'b1 ),
	.BGACK_N_O  ( mcu_bgack_n ),
	.BERR_N     ( berr_n ),
	.IPL0_N     ( ipl0_n ),
	.IPL1_N     ( ipl1_n ),
	.IPL2_N     ( ipl2_n ),
	.DTACK_N_I  ( dtack_n ),
	.DTACK_N_O  ( mcu_dtack_n ),
	.IACK_N     ( mfpiack_n),
	.ROM0_N     ( ),           // unused E8xxxx-EBxxxx
	.ROM1_N     ( ),           // unused E4xxxx-E7xxxx
	.ROM2_N     ( rom_n ),     // TOS rom E0xxxx/FCxxxx
	.ROM3_N     ( cart_n ),    // cartridge FBxxxx
	.ROM4_N     ( ),           // cartridge FAxxxx
	.ROM5_N     ( ),           // unused D4xxxx-D7xxxx
	.ROM6_N     ( ),           // unused D0xxxx-D3xxxx
	.ROMP_N     ( ),           // unused FE0xxx-FE1xxx
	.RAM_N      ( ),
	.RAS0_N     ( ras0_n ),
	.RAS1_N     ( ras1_n ),
	.CAS0L_N    ( cas0l_n ),
	.CAS0H_N    ( cas0h_n ),
	.CAS1L_N    ( cas1l_n ),
	.CAS1H_N    ( cas1h_n ),
	.RAM_LDS    ( ),
	.RAM_UDS    ( ),
	.REF        ( ram_ref ),
	.VPA_N      ( vpa_n ),
	.MFPCS_N    ( mfpcs_n ),
	.SNDIR      ( sndir ),
	.SNDCS      ( sndcs ),
	.N6850      ( n6850 ),
	.FCS_N      ( fcs_n ),
	.RTCCS_N    ( rtccs_n ),
	.RTCRD_N    ( rtcrd_n ),
	.RTCWR_N    ( rtcwr_n ),
	.LATCH      ( latch ),
	.HSYNC_N    ( hsync_n ),
	.VSYNC_N    ( vsync_n ),
	.DE         ( de ),
	.BLANK_N    ( blank_n ),
	.RDAT_N     ( rdat_n ),
	.WE_N       ( ram_we_n ),
	.WDAT_N     ( wdat_n ),
	.CMPCS_N    ( cmpcs_n ),
	.DCYC_N     ( dcyc_n ),
	.SREQ       ( sreq),
	.SLOAD_N    ( sload_n),
	.SINT       ( sint ),

	.BUTTON_N   ( button_n ),
	.JOYWE_N    ( joywe_n  ),
	.JOYRL_N    ( joyrl_n  ),
	.JOYWL      ( joywl    ),
	.JOYRH_N    ( joyrh_n  ),

	.st            ( ~ste ),
	.extra_ram     ( enable_extra_ram ),     // Tang Nano might offer 8MB
	.tos192k       ( rom192k ), 
	.turbo         ( 1'b0 ),     // no turbo
	.viking_at_c0  ( 1'b0 ),
	.viking_at_e8  ( 1'b0 ),
	.bus_cycle     ( )
);

gstshifter gstshifter (
	.clk32      ( clk_32 ),
	.ste        ( ste ),
	// resb originally cmpcs_n | dcyc_n internally in shifter,
	// but we have the luxury of having a reset pin
	.resb       ( ~peripheral_reset ),

	// CPU/RAM interface
	.CS         ( ~cmpcs_n ),
	.A          ( mbus_a[6:1] ),
	.DIN        ( mbus_dout ),
	.DOUT       ( shifter_dout ),
	.LATCH      ( latch ),
	.RDAT_N     ( rdat_n ),   // latched MDIN -> DOUT
	.WDAT_N     ( wdat_n ),   // DIN  -> MDOUT
	.RW         ( rw ),
	.MDIN       ( ram_data_out ),
	.MDOUT      ( ram_data_in  ),

	// VIDEO
	.MONO_OUT   ( mono ),
	.LOAD_N     ( dcyc_n ),
	.DE         ( de ),
	.BLANK_N    ( blank_n ),
	.R          ( r ),
	.G          ( g ),
	.B          ( b ),

	// DMA SOUND
	.SLOAD_N    ( sload_n ),
	.SREQ       ( sreq ),
	.audio_left ( dma_snd_l ),
	.audio_right( dma_snd_r ),

	// MICROWIRE
	.MW_CLK     ( mw_clk  ),
	.MW_DATA    ( mw_data ),
	.MW_EN_N    ( mw_en_n )
);

/* ------------------------------------------------------------------------------ */
/* ------------------------------------ CPU ------------------------------------- */
/* ------------------------------------------------------------------------------ */

/* --- Mega STE 16 MHz mode --- */

// The CPU runs from the 16 MHz clock when $FF8E21 bit 1 is set. Everything
// else (GSTMCU, Shifter, DMA, Blitter, MFP ...) stays at 8 MHz.
//
// The 16 MHz phi2 is placed on the clk32 cycles of the 8 MHz phi2 (mhz8_en2),
// so the speed can be switched right after an mhz8_en2 without breaking the
// phi1/phi2 alternation. The switch is only done between bus cycles.
reg  cpu_16mhz = 1'b0;
always @(posedge clk_32) begin
	if (reset) cpu_16mhz <= 1'b0;
	else if (mhz8_en2 && cpu_as_n) cpu_16mhz <= mste_16mhz;
end

wire		phi1 = cpu_16mhz ?  clk16 : mhz8_en1;
wire		phi2 = cpu_16mhz ? ~clk16 : mhz8_en2;

// Accesses handled by the 8 MHz bus (GSTMCU, MFP, ...): the 8 MHz CPU samples
// DTACK on an mhz8_en2 cycle E and latches the data one 8 MHz clock later (E+4).
// The 16 MHz CPU latches one 16 MHz clock after sampling DTACK, so it gets DTACK
// two clk32 cycles later: it samples on E+2 and latches on E+4 like the 8 MHz CPU.
// Its bus cycles thus end exactly where the 8 MHz bus cycle would have ended.
// (the read and write halves of a read-modify-write cycle (TAS) are separate)
//
// The GSTMCU acknowledges ROM cycles at once, so at 16 MHz ROM cycles end
// like all other bus cycles. The ROM here is a SPI flash that needs about
// 300ns for a random read, so a ROM cycle is held until the data is there.
// To hide most of that, the flash controller reads ahead at 16 MHz: after a
// random read it streams the next STREAM_WORDS words, one every 8 flash clocks
// (2.56 clk32). Which words the stream holds is decided here, and since the
// timing is fixed it's known here when a word has arrived (see flash_dspi.v).
localparam ROM16_WAIT = 4'd10;   // clk32 cycles from ROM select to data
reg  [3:0] rom_cnt;
always @(posedge clk_32) begin
	if (rom_n) rom_cnt <= 4'd0;
	else if (rom_cnt != 4'hf) rom_cnt <= rom_cnt + 4'd1;
end

`ifndef DISABLE_ROM_READAHEAD
// (only for the CPU: the Blitter's ROM reads aren't held until the word is there)
assign rom_stream = cpu_16mhz && rom_stream_ok && cpu_has_bus;

localparam STREAM_WORDS = 4'd15;  // words streamed after a random read, as in flash_dspi.v

// The flash controller has two stream buffers, so code and data read from ROM
// in turn each keep their stream. A new stream goes into the buffer that was
// used less recently. Only the newest stream (in buffer rs_cur) may still be
// running, its words arrive at fixed times after its random read. A stream
// that a new one ended early keeps the words that had arrived (rs_avail).
reg  [17:1] rs_base[0:1];  // address of the random read a stream started with
reg  [1:0]  rs_valid = 2'b00;
reg  [4:0]  rs_avail[0:1]; // words of an ended stream that can be read
reg         rs_cur = 1'b0; // buffer of the newest stream
reg         rs_mru = 1'b0; // buffer used last
reg  [5:0]  rs_cnt = 6'd63; // clk32 cycles since the newest stream's read (like rom_cnt)
reg         rs_late = 1'b0; // that read had to end a stream first (2 flash clocks)
reg         rs_hit = 1'b0;  // the current ROM cycle reads word rs_k of a stream
reg         rs_hit_cur;    // of the newest stream
reg  [3:0]  rs_k;
reg         rs_rom_n;
reg         rs_new = 1'b0; // a new stream starts with this ROM cycle
reg  [17:1] rs_next;
reg  [4:0]  rs_cur_avail;

// Words of the newest stream that have arrived: word 0 is there at rs_cnt ==
// ROM16_WAIT-2 (+1 if late), word k 8*k flash clocks later. That's 2.56*k
// clk32 with the HDMI build's clocks, and 2.59*k with the LCD build's 32.4 MHz.
// Counting 8/3 clk32 per word covers both: word k is there once
// rs_cnt - t0 >= 8*k/3, i.e. k <= (rs_cnt - t0) * 3/8.
wire [6:0]  rs_x = { 1'b0, rs_cnt } - (ROM16_WAIT - 7'd2 + rs_late);
wire [7:0]  rs_x3 = rs_x[5:0] * 2'd3;
wire [4:0]  rs_arrived = rs_x[6] ? 5'd0 :
                         rs_x3[7:3] >= STREAM_WORDS ? STREAM_WORDS + 5'd1 :
                         rs_x3[7:3] + 5'd1;

// The flash controller takes these at some point during the ROM cycle, so the
// streams only change between ROM cycles. The address is stable well before
// rom_n goes low.
wire [17:0] rs_diff0 = { 1'b0, rom_addr[17:1] } - { 1'b0, rs_base[0] };
wire [17:0] rs_diff1 = { 1'b0, rom_addr[17:1] } - { 1'b0, rs_base[1] };
wire rs_in0 = rs_valid[0] && rs_diff0 <= STREAM_WORDS && (rs_cur == 1'b0 || rs_diff0[3:0] < rs_avail[0]);
wire rs_in1 = rs_valid[1] && rs_diff1 <= STREAM_WORDS && (rs_cur == 1'b1 || rs_diff1[3:0] < rs_avail[1]);
assign rom_stream_hit  = rom_stream && (rs_in0 || rs_in1);
assign rom_stream_buf  = rom_stream_hit ? !rs_in0 : !rs_mru;
assign rom_stream_word = rs_in0 ? rs_diff0[3:0] : rs_diff1[3:0];

always @(posedge clk_32) begin
	rs_rom_n <= rom_n;
	if (rs_cnt != 6'd63) rs_cnt <= rs_cnt + 6'd1;

	if (!rom_n && rs_rom_n) begin
		rs_hit <= rom_stream_hit;
		rs_hit_cur <= rom_stream_buf == rs_cur;
		rs_k <= rom_stream_word;
		if (rom_stream_hit) rs_mru <= rom_stream_buf;
		if (rom_stream && !rom_stream_hit) begin
			rs_next <= rom_addr[17:1];
			rs_new <= 1'b1;
			rs_cnt <= 6'd1;
			// the newest stream ran for 32+8*STREAM_WORDS flash clocks (48 clk32,
			// 3 more for the request to reach the controller)
			rs_late <= rs_cnt < 6'd51;
			// if it's still running it ends now with the words that are there
			rs_cur_avail <= rs_arrived;
		end
	end
	if (rom_n && rs_new) begin
		rs_avail[rs_cur] <= rs_cur_avail;
		rs_cur <= !rs_mru;
		rs_mru <= !rs_mru;
		rs_base[!rs_mru] <= rs_next;
		rs_valid[!rs_mru] <= 1'b1;
		rs_new <= 1'b0;
	end
	if (!rom_stream) begin
		rs_valid <= 2'b00;
		rs_new <= 1'b0;
	end
end

// the CPU latches the data 2 clk32 cycles after it sees DTACK
wire rom_ready = !rom_n && (rs_hit ?
	(rom_cnt != 4'd0 && (!rs_hit_cur || rs_k < rs_arrived)) :
	(rom_cnt >= ROM16_WAIT - 4'd2 + rs_late));

`else
// DISABLE_ROM_READAHEAD (see top.sv): every 16 MHz ROM cycle is held for a
// random read from the flash
assign rom_stream      = 1'b0;
assign rom_stream_hit  = 1'b0;
assign rom_stream_buf  = 1'b0;
assign rom_stream_word = 4'd0;

// the CPU latches the data 2-3 clk32 cycles after it sees DTACK
wire rom_ready = !rom_n && rom_cnt >= ROM16_WAIT - 4'd2;
`endif

reg  dtack16_d, dtack16, cpu_rw_d;
always @(posedge clk_32) begin
	cpu_rw_d  <= cpu_rw;
`ifndef DISABLE_ROM_READAHEAD
	dtack16_d <= !dtack_n && !cpu_as_n && cpu_rw == cpu_rw_d && mhz8_en2 && (rom_n || rom_ready);
`else
	dtack16_d <= !dtack_n && !cpu_as_n && cpu_rw == cpu_rw_d && (rom_n ? mhz8_en2 : rom_ready);
`endif
	if (cpu_as_n || cpu_rw != cpu_rw_d) dtack16 <= 1'b0;
	else if (dtack16_d) dtack16 <= 1'b1;
end

wire cpu_dtack_n = cpu_16mhz ? !(dtack16 || cache_hit) : dtack_n;

// At 16 MHz the CPU's AS reaches the 8 MHz bus (GSTMCU) through a synchronizer,
// so a bus cycle that starts late in an 8 MHz bus slot has to wait for the next one.
// It is released at once at the end of the cycle. With AS taken over on mhz8_en1
// a loop that only waits for the bus runs exactly as fast as at 8 MHz, and
// CoreMark gets the same 16 MHz/8 MHz ratio as on a real Mega STE.
// (a TAS whose read half hits the cache synchronizes its write half)
reg  as16_sync_n;
always @(posedge clk_32) begin
	if (cpu_as_n || cache_hit) as16_sync_n <= 1'b1;
	else if (mhz8_en1) as16_sync_n <= 1'b0;
end
assign as16_wait = cpu_16mhz && !cpu_as_n && as16_sync_n;

// The AS that the GSTMCU sees is as_n | cpu_as_hidden, written so that it doesn't
// glitch: cpu_as_hidden contains !cpu_as_n, so when the CPU's AS falls, as_n
// falls and cpu_as_hidden rises at the same time and the OR could pulse low. The
// GSTMCU decodes AS combinationally (e.g. the ROM select for the flash), so such
// a pulse could start a ROM read for a cycle that's then a cache hit, and the
// next real ROM read would find the flash busy. Since x | (!x & y) == x | y and
// cpu_as_n is high while the Blitter has the bus, this is the same without the
// hazard: only one input changes at a time.
assign gstmcu_as_n = as_n | (cpu_has_bus && cpu_16mhz && as16_sync_n);

// fx68k samples DTACK on a phi2 and takes the read data on the next phi2,
// where a write cycle ends as well. cpu_latch16 marks that phi2: the cache
// stores what is on the bus then. (In a read-modify-write cycle (TAS) AS stays
// low after the read and dtack16_seen stays set, but the data strobes go high:
// the phi2s until the write starts must not store anything.)
reg  dtack16_seen;
always @(posedge clk_32) begin
	if (cpu_as_n || cpu_rw != cpu_rw_d) dtack16_seen <= 1'b0;
	else if (phi2) dtack16_seen <= dtack16;
end
wire cpu_latch16 = cpu_16mhz && phi2 && dtack16_seen && !cpu_as_n && (!cpu_uds_n || !cpu_lds_n);

// Mega STE cache: only works at 16 MHz. A hit is a zero wait state cycle.
mste_cache cache (
	.clk       ( clk_32 ),
	.enable    ( cpu_16mhz && mste_cache ),
	.flush     ( reset || peripheral_reset || !blitter_bgack_n || !berr_n ),  // BGACK of DMA or Blitter
	.addr      ( cpu_a ),
	.as_n      ( cpu_as_n ),
	.rw        ( cpu_rw ),
	.uds_n     ( cpu_uds_n ),
	.lds_n     ( cpu_lds_n ),
	.supervisor( cpu_fc2 ),
	.din       ( cpu_dout ),
	.bus_din   ( cpu_din ),
	.bus_latch ( cpu_latch16 ),
	.hit       ( cache_hit ),
	.dout      ( cache_dout )
);

fx68k fx68k (
	.clk        ( clk_32     ),
	.extReset   ( reset      ),
	.pwrUp      ( !porb      ),
	.enPhi1     ( phi1       ),
	.enPhi2     ( phi2       ),

	.eRWn       ( cpu_rw    ),
	.ASn        ( cpu_as_n  ),
	.LDSn       ( cpu_lds_n ),
	.UDSn       ( cpu_uds_n ),
	.E          ( cpu_E     ),
	.VMAn       ( vma_n     ),
	.FC0        ( cpu_fc0   ),
	.FC1        ( cpu_fc1   ),
	.FC2        ( cpu_fc2   ),
	.BGn        ( blitter_bg_n  ),
	.oRESETn    ( cpu_reset_n_o ),
	.oHALTEDn   (),
	.DTACKn     ( cpu_dtack_n ),
	.VPAn       ( vpa_n      ),
	.BERRn      ( berr_n     ),
	.HALTn      ( 1'b1       ),
	.BRn        ( blitter_br_n & mcu_br_n ),
	.BGACKn     ( blitter_bgack_n ),
	.IPL0n      ( ipl0_n     ),
	.IPL1n      ( ipl1_n     ),
	.IPL2n      ( ipl2_n     ),
	.iEdb       ( cpu_din    ),
	.oEdb       ( cpu_dout   ),
	.eab        ( cpu_a      )
);

/* ------------------------------------------------------------------------------ */
/* ------------------------------------ MFP ------------------------------------- */
/* ------------------------------------------------------------------------------ */

wire acia_irq = kbd_acia_irq || midi_acia_irq;

// the STE delays the xsirq by 1/250000 second before feeding it into timer_a
// 74ls164
wire      xsint = ~sint;
reg [7:0] xsint_delay;
always @(posedge clk_32 or negedge xsint) begin
	if(!xsint) xsint_delay <= 8'h00;            // async reset
	else if (clk_2_en) xsint_delay <= {xsint_delay[6:0], xsint};
end

wire xsint_delayed = xsint_delay[7];

// mfp io7 is mono_detect which in ste is xor'd with the dma sound irq
wire mfp_io7 = mono_detect ^ (ste?xsint:1'b0);

wire acsi_irq, fdc_irq;

// inputs 1,2 and 6 are outputs from an MC1489 serial receiver
wire  [7:0] mfp_gpio_in = {mfp_io7, 1'b1, !(acsi_irq | fdc_irq), !acia_irq, blitter_irq_n, 2'b11, parallel_busy};
wire  [1:0] mfp_timer_in = {de, ste?xsint_delayed:parallel_busy};
wire  [7:0] mfp_data_out;
wire        mfp_dtack;

wire        mfp_int;
wire        mfp_iack = ~mfpiack_n;
assign      mfpint_n = ~mfp_int;

mfp mfp (
	// cpu register interface
	.clk      ( clk_32        ),
	.clk_en   ( mhz4_en       ),
	.reset    ( peripheral_reset ),
	.din      ( mbus_dout[7:0]),
	.sel      ( ~mfpcs_n      ),
	.addr     ( mbus_a[5:1]   ),
	.ds       ( lds_n         ),
	.rw       ( rw            ),
	.dout     ( mfp_data_out  ),
	.irq      ( mfp_int       ),
	.iack     ( mfp_iack      ),
	.dtack    ( mfp_dtack     ),

	// serial/rs232 interface io-controller<->mfp
	.serial_status_out         (serial_status),

	.serial_data_out_available (serial_tx_available),
	.serial_strobe_out         (serial_tx_strobe),
	.serial_data_out           (serial_tx_data),

	.serial_data_in_free       (serial_rx_available),
	.serial_strobe_in          (serial_rx_strobe),
	.serial_data_in            (serial_rx_data),

	// input signals
	.clk_ext  ( clk_mfp_en    ),  // 2.457MHz clock enable
	.t_i      ( mfp_timer_in  ),  // timer a/b inputs
	.i        ( mfp_gpio_in   )   // gpio-in
);

/* ------------------------------------------------------------------------------ */
/* ---------------------------------- IKBD -------------------------------------- */
/* ------------------------------------------------------------------------------ */

wire ikbd_tx, ikbd_rx;

ikbd #( .DIV(4) ) ikbd (
	.clk(clk_32),		    // clock is divided to 2MHz (/16 == 2^4) inside ikbd
	.res(peripheral_reset),
      
	.tx(ikbd_tx),
	.rx(ikbd_rx),
	   
    .matrix_out(keyboard_matrix_out),
    .matrix_in(keyboard_matrix_in),

    .caps_lock(),

	.joystick0({joy0[5:4], joy0[0], joy0[1], joy0[2], joy0[3]}),
	.joystick1({joy1[  4], joy1[0], joy1[1], joy1[2], joy1[3]})
);

/* ------------------------------------------------------------------------------ */
/* ------------------------------- keyboard ACIA -------------------------------- */
/* ------------------------------------------------------------------------------ */

wire [7:0] kbd_acia_data_out;
wire       kbd_acia_irq;

acia #( .INPUT_FILTER(0) ) kbd_acia (
	// cpu interface
	.clk      ( clk_32             ),
	.E        ( cpu_E              ),
	.reset    ( reset              ),
	.din      ( mbus_dout[15:8]    ),
	.sel      ( n6850 & ~mbus_a[2] ),
	.rs       ( mbus_a[1]          ),
	.rw       ( rw                 ),
	.dout     ( kbd_acia_data_out  ),
	.irq      ( kbd_acia_irq       ),

    .rxtxclk_sel( 1'b0             ),
    .dout_strobe(                  ),

	.rx       ( ikbd_tx            ),
	.tx       ( ikbd_rx            )
);

/* ------------------------------------------------------------------------------ */
/* --------------------------------- MIDI ACIA ---------------------------------- */
/* ------------------------------------------------------------------------------ */

wire [7:0] midi_acia_data_out;
wire       midi_acia_irq;

acia midi_acia (
	// cpu interface
	.clk      ( clk_32             ),
	.E        ( cpu_E              ),
	.reset    ( reset              ),
	.din      ( mbus_dout[15:8]    ),
	.sel      ( n6850 & mbus_a[2]  ),
	.rs       ( mbus_a[1]          ),
	.rw       ( rw                 ),
	.dout     ( midi_acia_data_out ),
	.irq      ( midi_acia_irq      ),

    .rxtxclk_sel( 1'b0             ),

	.rx       ( midi_rx            ),
	.tx       ( midi_tx            ),

	// redirected midi interface
	.dout_strobe ( )
);

/* ------------------------------------------------------------------------------ */
/* ------------------------------------ PSG ------------------------------------- */
/* ------------------------------------------------------------------------------ */

wire       snd_data_oe_l;
wire [7:0] ym_a_out, ym_b_out, ym_c_out;

wire [9:0] ym_audio_out_l;
wire [9:0] ym_audio_out_r;

reg clk_2_en;
always @(posedge clk_32) begin
	reg [3:0] cnt;
	clk_2_en <= (cnt == 0);
	cnt <= cnt + 1'd1;
end

wire [7:0] port_a_in = { port_a_out[7:6], parallel_strobe_in, port_a_out[4:0] };
wire [7:0] port_a_out;
wire	   port_a_oe;
   
wire [7:0] port_b_in = parallel_data_in;
wire [7:0] port_b_out;
wire	   port_b_oe;   
   
wire       floppy_side = port_a_out[0];
wire [1:0] floppy_sel = port_a_out[2:1];

assign  parallel_strobe_oe = port_a_oe;   
assign  parallel_strobe_out = port_a_out[5];
assign  parallel_data_oe = port_b_oe;
assign  parallel_data_out = port_b_out;

assign ym_audio_out_r = ym_audio_out_l;   
assign snd_data_oe_l = !(sndir == 1'b0 && sndcs == 1'b1); 
   
jt49_bus jt49_bus (
 .rst_n(~peripheral_reset),
 .clk(clk_32),     // signal on positive edge
 .clk_en(clk_2_en)   /* synthesis direct_enable = 1 */,
 // bus control pins of original chip
 .bdir(sndir),
 .bc1(sndcs),
 .din(mbus_dout[15:8]),
 
 .sel(1'b1), // if sel is low, the clock is divided by 2
 .dout(snd_data_out),
 .sound(ym_audio_out_l),  // combined channel output
 .A(),      // linearised channel output
 .B(),
 .C(),
 .sample(),
 
 .IOA_in(port_a_in),
 .IOA_out(port_a_out),
 .IOA_oe(port_a_oe),
 
 .IOB_in(port_b_in),
 .IOB_out(port_b_out),
 .IOB_oe(port_b_oe)
 );
  
// audio output processing

wire [9:0] ym_audio_out_l_signed = ym_audio_out_l - 10'h200;
wire [9:0] ym_audio_out_r_signed = ym_audio_out_r - 10'h200;
wire [7:0] ste_audio_out_l_signed = dma_snd_l - 8'h80;
wire [7:0] ste_audio_out_r_signed = dma_snd_r - 8'h80;

// STE: YM and DMA audio are mixed and processed by the LMC1992 which is
// controlled by the CPU via the MicroWire interface of the shifter. The
// LMC1992 output has both sources at half scale, so the upper 15 bits
// match the levels of the plain ST mixing below.
wire [15:0] lmc_audio_l, lmc_audio_r;

lmc1992 lmc1992 (
	.clk     ( clk_32 ),
	.reset   ( peripheral_reset ),

	.mw_clk  ( mw_clk  ),
	.mw_data ( mw_data ),
	.mw_en_n ( mw_en_n ),

	.dma_l   ( { ste_audio_out_l_signed, ste_audio_out_l_signed } ),
	.dma_r   ( { ste_audio_out_r_signed, ste_audio_out_r_signed } ),
	.ym_l    ( { ym_audio_out_l_signed, ym_audio_out_l_signed[9:4] } ),
	.ym_r    ( { ym_audio_out_r_signed, ym_audio_out_r_signed[9:4] } ),

	.audio_l ( lmc_audio_l ),
	.audio_r ( lmc_audio_r )
);

// ST: there's no LMC1992. YM and STE audio channels are expanded to 14 bits
// and added resulting in 15 bits for the sigmadelta dac taken from the minimig
wire [14:0] st_audio_l =
        { ym_audio_out_l_signed[9], ym_audio_out_l_signed, ym_audio_out_l_signed[9:6]} +
        { ste_audio_out_l_signed[7], ste_audio_out_l_signed, ste_audio_out_l_signed[7:2] };
wire [14:0] st_audio_r =
        { ym_audio_out_r_signed[9], ym_audio_out_r_signed, ym_audio_out_r_signed[9:6]} +
        { ste_audio_out_r_signed[7], ste_audio_out_r_signed, ste_audio_out_r_signed[7:2] };

assign audio_mix_l = ste ? lmc_audio_l[15:1] : st_audio_l;
assign audio_mix_r = ste ? lmc_audio_r[15:1] : st_audio_r;

/* ------------------------------------------------------------------------------ */
/* ---------------------------------- Blitter ----------------------------------- */
/* ------------------------------------------------------------------------------ */
`ifndef DISABLE_BLITTER
wire        blitter_irq_n;

wire        blitter_as_n;
wire        blitter_ds_n;
wire        blitter_rw_n;
wire        blitter_fc0 = 1'b1, blitter_fc1 = 1'b0, blitter_fc2 = 1'b1;
wire        blitter_dtack_n;
wire [23:1] blitter_addr;
wire        blitter_has_bus;

`ifdef BLT_CLKS_STRUCT
// Using the blt_clks struct to interface between files does not work in efinity.
// It's thus disabled by default. This does not harm other plattforms
blt_clks Clks;

assign Clks.clk = clk_32;
assign Clks.aRESETn = !peripheral_reset;
assign Clks.sReset = !porb | peripheral_reset;
assign Clks.pwrUp = !porb;

assign Clks.enPhi1 = mhz8_en1;   // the blitter always runs at 8 MHz
assign Clks.enPhi2 = mhz8_en2;
assign Clks.anyPhi = Clks.enPhi2 | Clks.enPhi1;

assign { Clks.extReset, Clks.phi1, Clks.phi2} = 3'b000;
`endif

wire mblit_selected;
wire mblit_oBGACKn;

stBlitter stBlitter(
`ifdef BLT_CLKS_STRUCT
	.Clks     ( Clks ),
`else
    .clk        (clk_32),
    .aRESETn    (!peripheral_reset),
    .pwrUp      (!porb),

    .enPhi1     (mhz8_en1),     // the blitter always runs at 8 MHz
    .enPhi2     (mhz8_en2),
`endif    
	.ASn      ( as_n | ~blitter_en ),
	.RWn      ( cpu_rw ),
	.LDSn     ( lds_n ),
	.UDSn     ( uds_n ),
	.FC0      ( fc0 ),
	.FC1      ( fc1 ),
	.FC2      ( fc2 ),
	.BERRn    ( berr_n ),
	.iDTACKn  ( dtack_n ),
	.ctrlOe   ( blitter_has_bus ),
	.dataOe   ( blitter_sel ),
	.oASn     ( blitter_as_n ),
	.oDSn     ( blitter_ds_n ),
	.oRWn     ( blitter_rw_n ),
	.oDTACKn  ( blitter_dtack_n ),
	.selected ( mblit_selected ),
	.iBRn     ( mcu_br_n ),
	.BGIn     ( blitter_bg_n ),
	.iBGACKn  ( mcu_bgack_n ),
	.oBRn     ( blitter_br_n ),
	.oBGACKn  ( mblit_oBGACKn ),
	.INTn     ( blitter_irq_n ),
	.BGOn     ( mcu_bg_n ),
	.dmaInput ( mbus_dout ),
	.iABUS    ( mbus_a ),
	.oABUS    ( blitter_addr ),
	.iDBUS    ( cpu_dout ),
	.oDBUS    ( blitter_data_out )
);

assign blitter_bgack_n = mblit_oBGACKn & mcu_bgack_n;		// This really happens inside Blitter
assign { blitter_fc2, blitter_fc1, blitter_fc0} = 3'b101;
`endif
   
/* ------------------------------------------------------------------------------ */
/* ---------------------------- STe controller ports ---------------------------- */
/* ------------------------------------------------------------------------------ */

wire [15:0] ste_joy_in;
wire  [3:0] ste_buttons;
reg   [7:0] ste_joy_out;

wire  [7:0] ste_joy_out_pins = joywe_n ? 8'hff : ste_joy_out;

always @(posedge clk_32) begin
	if (joywl) ste_joy_out <= mbus_dout[7:0];
end

ste_joypad ste_joypad0 (
	.joy      ( 16'd0 ),
	.din      ( ste_joy_out_pins[3:0] ),
	.dout     ( { ste_joy_in[11:8], ste_joy_in[3:0] } ),
	.buttons  ( ste_buttons[1:0] )
);

ste_joypad ste_joypad1 (
	.joy      ( 16'd0 ),
	.din      ( ste_joy_out_pins[7:4] ),
	.dout     ( { ste_joy_in[15:12], ste_joy_in[7:4] } ),
	.buttons  ( ste_buttons[3:2] )
);

/* ------------------------------------------------------------------------------ */
/* ------------------------------- Real-time clock ------------------------------ */
/* ------------------------------------------------------------------------------ */

// a dummy time to start with ...

// day of week, year, month, day, hour, minute, seconds                    
//wire [51:0] rtc = { 4'h6, 8'h23,8'h09,8'h03, 8'h13,8'h33,8'h00 };

reg rtc_present = 1'b0;   
   
reg [3:0] rtc_data_out;
reg       rtc_bank;
reg [3:0] rtc_bank1[16];

reg [3:0] rtc_reg_0;  // seconds ones
reg [3:0] rtc_reg_1;  // seconds tens
reg [3:0] rtc_reg_2;  // minutes ones
reg [3:0] rtc_reg_3;  // minutes tens
reg [3:0] rtc_reg_4;  // hours ones
reg [3:0] rtc_reg_5;  // hours tens
reg [3:0] rtc_reg_6;  // days ones
reg [3:0] rtc_reg_7;  // days tens
reg [3:0] rtc_reg_8;  // months ones
reg [3:0] rtc_reg_9;  // months tens
reg [3:0] rtc_reg_A;  // years ones
reg [3:0] rtc_reg_B;  // years tens
reg [3:0] rtc_reg_C;  // weekday

// RP5C15
always @(*) begin
	casez ({rtc_bank, mbus_a[4:1]})
		5'b0_0000: rtc_data_out = rtc_reg_0; // sec
		5'b0_0001: rtc_data_out = rtc_reg_1;
		5'b0_0010: rtc_data_out = rtc_reg_2; // min
		5'b0_0011: rtc_data_out = rtc_reg_3;
		5'b0_0100: rtc_data_out = rtc_reg_4; // hour
		5'b0_0101: rtc_data_out = rtc_reg_5;
		5'b0_0110: rtc_data_out = rtc_reg_C; // day of week
		5'b0_0111: rtc_data_out = rtc_reg_6; // day
		5'b0_1000: rtc_data_out = rtc_reg_7;
		5'b0_1001: rtc_data_out = rtc_reg_8; // month
		5'b0_1010: rtc_data_out = rtc_reg_9;
		5'b0_1011: rtc_data_out = rtc_reg_A; // year
  	    5'b0_1100: rtc_data_out = rtc_reg_B;
		5'b?_1101: rtc_data_out = {1'b1, 2'b00, rtc_bank };
		5'b?_1110: rtc_data_out = 4'h0;
		5'b?_1111: rtc_data_out = 4'hc;
		5'b1_????: rtc_data_out = rtc_bank1[mbus_a[4:1]];
		default: rtc_data_out = 4'hf;
	endcase
	// make the RTC invisible if no valid RTC data arrives from the IO Controller
	if (!rtc_present) rtc_data_out = 4'hf;
end // always @ (*)   

// hours, minutes and seconds are just BCD encoded. But months and days need preprocessing
// and the years ten digit can be > 9 which the bcd encoder already handles
wire [7:0] b2c_in = 
	   (rtc[10:8] == 3'd0)?(rtc[7:0]-80):     // years 1900+ to 1980+
	   (rtc[10:8] == 3'd1)?(rtc[7:0]+1):      // months 0..11 -> 1..12
	   (rtc[10:8] == 3'd2)?{3'd0,rtc[4:0]}:   // days excl. weekday bits
	   rtc[7:0];                              // h/m/s

reg [7:0] bcd;  // 2 BCD digits: {tens, ones}

// 8 bit to 2*4 digit double dabble algorithm. The add-5 step
// is omitted for the tens digit, allowing for the "digits" 10,11,...
// which is needed for years > 99
always @(*) begin
   integer i;   
   bcd = 8'h00;     // clear result      
   for (i = 7; i >= 0; i = i - 1) begin
      // "add 3" step: if any BCD digit >= 5, add 3 to it
      if (bcd[3:0] >= 5) bcd[3:0] = bcd[3:0] + 4'd3;  // ones
      // shift-left one bit, bringing in the next binary bit
      bcd = {bcd[6:0], b2c_in[i]};
   end
end
   
always @(posedge clk_32) begin
   reg old_flg = 1'b0;
   reg [31:0] cnt;

   // check if new value is being provided externally
   old_flg <= rtc[11];
   if(old_flg ^ rtc[11]) begin
	  rtc_present <= 1'b1;	  
      if(rtc[10:8] == 3'd0) { rtc_reg_B, rtc_reg_A } <= bcd;  // years
      if(rtc[10:8] == 3'd1) { rtc_reg_9, rtc_reg_8 } <= bcd;  // months
      if(rtc[10:8] == 3'd2) { rtc_reg_7, rtc_reg_6 } <= bcd;  // days
      if(rtc[10:8] == 3'd3) { rtc_reg_5, rtc_reg_4 } <= bcd;  // hours
      if(rtc[10:8] == 3'd4) { rtc_reg_3, rtc_reg_2 } <= bcd;  // minutes
      if(rtc[10:8] == 3'd5) { rtc_reg_1, rtc_reg_0 } <= bcd;  // seconds

      // weekday is encoded in 3 msb of day
      if(rtc[10:8] == 3'd2) rtc_reg_C <= { 1'b0, rtc[7:5] };  // weekday
   end
   else if(cnt < 32'd32_000_000) cnt <= cnt + 32'd1;
   else begin
      cnt <= 32'd0;
	  
      // the following chain increases the bcd encoded time and
      // date registers by one second
      
      // advance the ones of seconds
      if(rtc_reg_0 < 9) 
		rtc_reg_0 <= rtc_reg_0 + 4'd1;
      else begin
		 // seconds ones rollover
		 rtc_reg_0 <= 4'h0;	 
		 // advance the tens of seconds		   
		 if(rtc_reg_1 < 5) 
		   rtc_reg_1 <= rtc_reg_1 + 4'd1;
		 else begin
			// seconds rollover
			rtc_reg_1 <= 4'h0;
			// advance the ones of minutes
			if(rtc_reg_2 < 9) 
			  rtc_reg_2 <= rtc_reg_2 + 4'd1;
			else begin
			   // minutes ones rollover
			   rtc_reg_2 <= 4'h0;	 
			   // advance the tens of minutes
			   if(rtc_reg_2 < 5) 
				 rtc_reg_2 <= rtc_reg_2 + 4'd1;
			   else begin
				  // minutes rollover
				  rtc_reg_2 <= 4'h0;
				  // advance the ones of hours
				  if(rtc_reg_3 < 9) 
					rtc_reg_3 <= rtc_reg_3 + 4'd1;
				  else begin
					 // hours ones rollover
					 rtc_reg_3 <= 4'h0;	 
					 // advance the tens of hours
					 if(rtc_reg_4 < 5) 
					   rtc_reg_4 <= rtc_reg_4 + 4'd1;
					 else begin
						// hours rollover
						rtc_reg_4 <= 4'h0;
						
						// TODO: Expand this to days, months and years ...
						// But with NTP as the signal source this is less important
						// as the periodic updates from NTP will update all
						// registers.			
					 end
				  end
			   end
			end
		 end
      end
   end
end // always @ (posedge clk)
   
always @(posedge clk_32) begin
	if (peripheral_reset) begin
		rtc_bank <= 0;
	end else begin
		if (!(rtccs_n | rtcwr_n)) begin
			if (mbus_a[4:1] == 4'hd)
				rtc_bank <= cpu_dout[0];
			else
				rtc_bank1[mbus_a[4:1]] <= cpu_dout[3:0];
		end
	end
end

/* ------------------------------------------------------------------------------ */
/* ------------------------------------- DMA ------------------------------------ */
/* ------------------------------------------------------------------------------ */

assign     leds[1:0] = floppy_sel ^ 2'b11;   
wire       fdc_drq;
wire [1:0] fdc_addr;
wire       fdc_sel;
wire       fdc_rw;
wire [7:0] fdc_din;
wire [7:0] fdc_dout;

wire dma_write, dma_read;

dma dma (
	// system interface
	.clk          ( clk_32        ),
	.clk_en       ( mhz8_en1      ),
	.reset        ( reset         ),

	// cpu interface
	.cpu_din      ( mbus_dout     ),
	.cpu_sel      ( ~fcs_n        ),
	.cpu_a1       ( mbus_a[1]     ),
	.cpu_rw       ( rw            ),
	.cpu_dout     ( dma_data_out  ),

	// SD card interface for ACSI
	.img_mounted  ( sd_img_mounted[3:2]         ), // signaling that new ACSI image has been mounted
	.img_size     ( sd_img_size                 ), // size of image mounted
	.acsi_rd_req  ( acsi_rd_req                 ),
	.acsi_wr_req  ( acsi_wr_req                 ),
	.acsi_lba     ( acsi_sd_lba                 ),
 	.sd_done      ( acsi_sd_done                ),
 	.sd_busy      ( acsi_sd_busy                ),
	.sd_rd_byte_strobe ( acsi_sd_rd_byte_strobe ),
	.sd_rd_byte   ( acsi_sd_rd_byte             ),
	.sd_wr_byte   ( acsi_sd_wr_byte             ),
	.sd_byte_addr ( acsi_sd_byte_addr           ),

	// additional signals for ACSI interface
	.acsi_irq     ( acsi_irq    ),

	// FDC interface
	.fdc_drq      ( fdc_drq  ),
	.fdc_addr     ( fdc_addr ),
	.fdc_sel      ( fdc_sel  ),
	.fdc_rw       ( fdc_rw   ),
	.fdc_din      ( fdc_din  ),
	.fdc_dout     ( fdc_dout ),

	// ram interface
	.rdy_i        ( rdy_i        ),
	.rdy_o        ( rdy_o        ),
	.ram_din      ( shifter_dout ),

    .hdd_leds     ( leds[3:2] )
);

// Some broken software selects both drives at the same time. On real hardware this
// only works if no second drive is present. In our setup the second drive is present
// but we can simply map all such broken accesses to drive A only
wire [1:0] floppy_sel_exclusive = (floppy_sel == 2'b00)?2'b10:floppy_sel;

// TODO: check why floppy is not detected at all if no image is mounted
// -> waits for spin up, but no index pulses
// Fix: Floppy should generate index pulses even without disk inserted
   
fdc1772 fdc1772 (
	.clkcpu         ( clk_32           ), // system cpu clock.
	.clk8m_en       ( mhz8_en1         ),

	// external set signals
	.floppy_drive   ( floppy_sel_exclusive ),
	.floppy_side    ( floppy_side      ),
	.floppy_reset   ( ~peripheral_reset),
    .floppy_step    (                  ),
    .floppy_motor   ( 1'b0             ),  // unused in ST

	// interrupts
	.irq            ( fdc_irq          ),
	.drq            ( fdc_drq          ),

	.cpu_addr       ( fdc_addr         ),
	.cpu_sel        ( fdc_sel          ),
	.cpu_rw         ( fdc_rw           ),
	.cpu_din        ( fdc_din          ),
	.cpu_dout       ( fdc_dout         ),

	// place any signals that need to be passed up to the top after here.
	.img_ds         ( 1'b0                ), // "double sided" image. Unused in ST
	.img_type       ( 3'd1                ), // Atari ST floppy type
	.img_wp         ( floppy_protected    ), // write protect
	.img_mounted    ( sd_img_mounted[1:0] ), // signaling that new image has been mounted
	.img_size       ( sd_img_size[31:0]   ), // size of image in bytes, 737280 for 80 tracks, 9 spt double sided

	.sd_lba         ( sd_lba              ), // sector requested by fdc to be read/written
	.sd_rd          ( sd_rd               ), // read request for two floppy drives
	.sd_wr          ( sd_wr               ), // write request for two floppy drives
	.sd_ack         ( sd_ack              ), // ackknowledge data transfer
	.sd_buff_addr   ( sd_buff_addr        ), // number of byte being transferred
	.sd_dout        ( sd_dout             ), // data read by fdc
	.sd_din         ( sd_din              ), // data written by fdc
	.sd_dout_strobe ( sd_dout_strobe      )  // byte ready to be read by fdc
);

/* ------------------------------------------------------------------------------ */
/* ------------------------------- Cubase dongle  ------------------------------- */
/* ------------------------------------------------------------------------------ */
assign cart_data_out = { cubase_en ? cubase_dout : 8'hff, 8'hff};  

wire        cubase3_d8;
wire  [7:0] cubase2_dout;
wire  [7:0] cubase_dout = cubase_sel ? cubase2_dout : {7'h7f, cubase3_d8};
reg         cubase_sel; // Cubase3/2 dongle
reg         cubase_lock;

always @(posedge clk_32) begin
	if (peripheral_reset) begin
		cubase_sel <= 0;
		cubase_lock <= 0;
	end
	else if (cubase_en & !cart_n & !cubase_lock) begin
		cubase_sel <= |mbus_a[7:1];
		cubase_lock <= 1;
	end
end

cubase2_dongle cubase2_dongle (
	.clk        ( clk_32           ),
	.reset      ( peripheral_reset ),
	.uds_n      ( uds_n            ),
	.A          ( mbus_a[8:1]      ),
	.D          ( cubase2_dout     )
);

cubase3_dongle cubase3_dongle (
	.clk        ( clk_32           ),
	.reset      ( peripheral_reset ),
	.rom3_n     ( cart_n           ),
	.a8         ( mbus_a[8]        ),
	.d8         ( cubase3_d8       )
);

endmodule

// To match emacs with gw_ide default
// Local Variables:
// tab-width: 4
// End:

