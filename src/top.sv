/*
    top.sv - atarist on tang nano 20k toplevel

    This top level implements the default variant for 20k with M0S
    Dock, DB9-Joystick and MIDI
*/ 

// Uncomment to leave the ROM read ahead out of the build (Mega STE at
// 16 MHz: ROM code then runs with a wait for every word read from the flash)
// `define DISABLE_ROM_READAHEAD

module top(
  input								 clk,

`ifdef RESET_N
  input								 reset_n,		// button S2
`else
  input								 reset,
`endif

  // buttons
`ifdef USER_N
  input								 user_n,		// button S1
`else
  input								 user,
`endif

`ifdef LEDS_N
  output [`LEDS-1:0]				 leds_n,
`else
  output [`LEDS-1:0]				 leds,
`endif

`ifdef ENABLE_WS2812
  output							 ws2812,
`endif

`ifdef ENABLE_EXT
  // generic extension pins, usage tbd
  input [5:0]						 ext,
`endif
		   
  // interface to Tang onboard BL616 UART
  input								 uart_rx,

`ifdef ENABLE_BL616_MON
  // output		uart_tx,
  // onboard Bl616 monitor console port interface
  output							 bl616_mon_tx,
  input								 bl616_mon_rx,
`endif

  // spi flash interface
  output							 mspi_cs,
  output							 mspi_clk,
  inout								 mspi_di,
  inout								 mspi_hold,
  inout								 mspi_wp,
  inout								 mspi_do,

  // "Magic" port names that the gowin compiler connects to the on-chip SDRAM
  output							 O_sdram_clk,
`ifdef SDRAM_CKE
  output							 O_sdram_cke,
`endif
  output							 O_sdram_cs_n,	// chip select
  output							 O_sdram_cas_n,	// columns address select
  output							 O_sdram_ras_n,	// row address select
  output							 O_sdram_wen_n,	// write enable
  inout [`SDRAM_DATA_WIDTH-1:0]		 IO_sdram_dq,	// 32 bit bidirectional data bus
  output [`SDRAM_RAS_WIDTH-1:0]		 O_sdram_addr,	// 11 bit multiplexed address bus
  output [1:0]						 O_sdram_ba,	// two banks
  output [(`SDRAM_DATA_WIDTH/8)-1:0] O_sdram_dqm,	// 32/4

`ifdef ENABLE_DB9A
  // generic IO, used for mouse/joystick/...
  input [5:0]						 joya,
`endif

`ifdef ENABLE_DB9B
  // generic IO, used for 2nd joystick
  input [5:0]						 joyb,
`endif

`ifdef EXTERNAL_COMPANION
  // FPGA Companion
  input								 companion_din,
  output							 companion_dout,
  input								 companion_clk,
  input								 companion_ss,
  output							 companion_intn,
`endif
 
`ifdef ENABLE_MIDI
  // MIDI
  input								 midi_in,
  output							 midi_out,
`endif

`ifdef ENABLE_LCD
  // internal lcd
  output							 lcd_dclk,
`ifdef LCD_HS
  output							 lcd_hs,		// lcd horizontal synchronization
`endif
`ifdef LCD_HS
  output							 lcd_vs,		// lcd vertical synchronization        
`endif
  output							 lcd_de,		// lcd data enable     
  output							 lcd_bl,		// lcd backlight control
  output [`LCD_R-1:0]				 lcd_r,			// lcd red
  output [`LCD_G-1:0]				 lcd_g,			// lcd green
  output [`LCD_B-1:0]				 lcd_b,			// lcd blue
`endif

`ifdef ENABLE_HDMI
  // hdmi/tdms
  output							 tmds_clk_n,
  output							 tmds_clk_p,
  output [2:0]						 tmds_d_n,
  output [2:0]						 tmds_d_p,
`endif

`ifdef ENABLE_I2S
  // audio
  output							 hp_bck,
  output							 hp_ws,
  output							 hp_din,
  output							 pa_en,
`endif

`ifdef INTERNAL_COMPANION
  // SPI connection to on-board BL616 for 3921 assemblies 
  // By default an external connection is used with a M0S Dock
  input								 spi_sclk,		// in 
  input								 spi_csn,		// in
  output							 spi_dir,		// out
  input								 spi_dat,		// in
  output							 spi_irqn,		// out
`endif
		   
  // SD card slot
  output							 sd_clk,
  inout								 sd_cmd,		// MOSI
  inout [3:0]						 sd_dat			// 0: MISO	   
);

// ========================== leds and buttons polarity  =====================

// there are always 6 'virtual' leds which are mapped to the physical ones
// of possible
wire [5:0]      led_n;
`ifdef LEDS_N
assign leds_n = led_n[`LEDS-1:0];
`else
assign leds = ~led_n[`LEDS-1:0];
`endif

`ifdef USER_N
 wire user = !user_n;
`endif
   
`ifdef RESET_N
 wire reset = !reset_n;
`endif
   

`ifdef ENABLE_BL616_MON
// connect onboard BL616 console to hw pins for an USB-UART adapter
// assign uart_tx = bl616_mon_rx;
assign bl616_mon_tx = uart_rx;
`endif
   
wire clk32;
wire flash_clk;
wire pll_lock;   

// The pll lock is asynchronous to clk32: assert the power on reset at once,
// but release it synchronously
reg [1:0] por_sync = 2'b11;
always @(posedge clk32, negedge pll_lock) begin
   if(!pll_lock) por_sync <= 2'b11;
   else          por_sync <= { por_sync[0], 1'b0 };
end
wire por = por_sync[1];

// -------------------------- Companion MCU interface -----------------------

wire spi_io_dout;
wire spi_io_intn;   
wire spi_io_din;   
wire spi_io_ss; 
wire spi_io_clk;   

`ifdef INTERNAL_COMPANION                  
assign spi_dir = spi_io_dout;
assign spi_irqn = spi_io_intn;
`endif

`ifdef EXTERNAL_COMPANION
assign companion_intn = spi_io_intn;
assign companion_dout = spi_io_dout;
`endif


`ifdef EXTERNAL_COMPANION
`ifdef INTERNAL_COMPANION
reg spi_ext;
// internal _and_ external companion are implemented
   
// by default the internal companion is being used. Once there is
// a select from the external spi, then the connection is
// being switched
always @(posedge clk32, posedge por) begin
   if(por)
     spi_ext <= 1'b0;
   else begin
      // spi_ext is activated once the external companions ss is
      // driven low by the companion. This means that a external
      // companion is connected and the FPGA switches its inputs to the
      // companion. Until then the inputs of the internal BL616 are
      // being used.
      if(companion_ss == 1'b0)
        spi_ext <= 1'b1;
   end
end

// switch between internal SPI connected to the on-board bl616
// or to the external one possibly connected to an external companion
assign spi_io_din = spi_ext?companion_din:spi_dat;
assign spi_io_ss = spi_ext?companion_ss:spi_csn;
assign spi_io_clk = spi_ext?companion_clk:spi_sclk;
`endif
`endif

`ifndef EXTERNAL_COMPANION
`ifdef INTERNAL_COMPANION
// only internal compantion
assign spi_io_din = spi_dat;
assign spi_io_ss = spi_csn;
assign spi_io_clk = spi_sclk;
`endif
`endif
   
`ifdef EXTERNAL_COMPANION
`ifndef INTERNAL_COMPANION
// only external compantion
assign spi_io_din = companion_din;
assign spi_io_ss = companion_ss;
assign spi_io_clk = companion_clk;
`endif
`endif
   
`ifndef EXTERNAL_COMPANION
`ifndef INTERNAL_COMPANION
// neither internal nor external companion
$error "No companion enabled"
`endif   
`endif
   
wire [15:0] audio [2];
wire        vreset;
wire [1:0]  vmode;
wire [1:0]  screen;

wire [5:0]  r;
wire [5:0]  g;
wire [5:0]  b;

misterynano misterynano (
  .reset ( reset ),
  .user  ( user ),

  // clock and power on reset from system
  .clk32 ( clk32 ),         // 32 Mhz system clock input
  .flash_clk ( flash_clk ),
  .por   ( por ),

  .leds_n ( led_n ),
`ifdef ENABLE_WS2812
  .ws2812 ( ws2812 ),
`endif
						 
  // spi flash interface
  .mspi_cs   ( mspi_cs   ),
  .mspi_di   ( mspi_di   ),
  .mspi_hold ( mspi_hold ),
  .mspi_wp   ( mspi_wp   ),
  .mspi_do   ( mspi_do   ),

  // SDRAM
`ifdef SDRAM_CKE
  .sdram_cke   ( O_sdram_cke    ),
`else
  .sdram_cke   ( ),
`endif
  .sdram_cs_n  ( O_sdram_cs_n   ), // chip select
  .sdram_cas_n ( O_sdram_cas_n  ), // columns address select
  .sdram_ras_n ( O_sdram_ras_n  ), // row address select
  .sdram_wen_n ( O_sdram_wen_n  ), // write enable
  .sdram_dq    ( IO_sdram_dq    ), // 32 bit bidirectional data bus
  .sdram_addr  ( O_sdram_addr   ), // 11 bit multiplexed address bus
  .sdram_ba    ( O_sdram_ba     ), // two banks
  .sdram_dqm   ( O_sdram_dqm    ), // 32/4

`ifdef ENABLE_DB9A
  // generic IO, used for mouse/joystick/...
  .joya ( joya ),
`endif

`ifdef ENABLE_DB9A
  // generic IO, used for 2nd DB9 joystick
  .joyb ( joyb ),
`endif

  // mcu interface
  .mcu_sclk ( spi_io_clk  ),
  .mcu_csn  ( spi_io_ss   ),
  .mcu_miso ( spi_io_dout ), // from FPGA to MCU
  .mcu_mosi ( spi_io_din  ), // from MCU to FPGA
  .mcu_intn ( spi_io_intn ),

  // parallel port is unconnected
		   
`ifdef ENABLE_MIDI
  // MIDI
  .midi_in  ( midi_in  ),
  .midi_out ( midi_out ),
`endif
		   
  // SD card slot
  .sd_clk ( sd_clk ),
  .sd_cmd ( sd_cmd ), // MOSI
  .sd_dat ( sd_dat ), // 0: MISO

  .vreset ( vreset ),
  .vmode  ( vmode  ),
  .screen ( screen ),
	   
  // scandoubled digital video to be
  // used with lcds
`ifdef ENABLE_LCD
  .lcd_clk  ( lcd_dclk ),
 `ifdef LCD_HS
  .lcd_hs_n ( lcd_hs ),
 `endif
 `ifdef LCD_VS
  .lcd_vs_n ( lcd_vs ),
`endif
  .lcd_de   ( lcd_de ),
`endif
  // lcd rgb are always used and also fed into hdmi encoder
  .lcd_r    ( r ),
  .lcd_g    ( g ),
  .lcd_b    ( b ),

  // digital 16 bit audio output
  .audio ( audio )
);

`ifdef ENABLE_LCD
// rgb666
assign lcd_r = r[5:6-`LCD_R];
assign lcd_g = g[5:6-`LCD_G];
assign lcd_b = b[5:6-`LCD_B];

// enable lcd backlight if cpu is out of reset
assign lcd_bl = !por;
`endif
   
`ifdef ENABLE_HDMI
wire		clk_pixel_x5;
`endif
wire		clk_pixel;   

atariclks clks (
   .clk_in(clk),
   .clk_32m(clk32),          // 32MHz
   .clk_flash(flash_clk),    // 100Mhz
   .clk_mspi(mspi_clk),      // 100Mhz, 22.5° shift
   .clk_sdram(O_sdram_clk),
				
   .locked(pll_lock),

	// video clocks
`ifdef ENABLE_HDMI
   .clk_hdmi(clk_pixel_x5),
`endif
   .clk_pixel(clk_pixel)
);

`ifdef ENABLE_HDMI
video2hdmi #(.PIXEL_CLOCK(`PIXEL_CLOCK)) video2hdmi (
    .clk_pixel_x5 ( clk_pixel_x5  ),      // hdmi clock
    .clk_pixel    ( clk_pixel     ),      // pixel clock

    .vreset ( vreset ),
    .vmode ( vmode ),
    .screen ( screen ),

    .r( r ),
    .g( g ),
    .b( b ),
    .audio ( audio ),
    
    // tdms to be used with hdmi or dvi
    .tmds_clk_n ( tmds_clk_n ),
    .tmds_clk_p ( tmds_clk_p ),
    .tmds_d_n   ( tmds_d_n   ),
    .tmds_d_p   ( tmds_d_p   )
);
`endif

`ifdef ENABLE_I2S
  /* ------------------- audio processing --------------- */

assign pa_en = !por;   // enable amplifier

reg clk_audio;
reg [7:0] aclk_cnt;
always @(posedge clk32) begin
    if(aclk_cnt < `PIXEL_CLOCK / (24000*32) / 2 - 1)
        aclk_cnt <= aclk_cnt + 8'd1;
    else begin
        aclk_cnt <= 8'd0;
        clk_audio <= ~clk_audio;
    end
end

// mix both stereo channels into one mono channel
// clk_audio rises right after a clk32 edge, when the audio may just be changing.
// Take it over in the middle between the edges of clk_audio.
reg [15:0] audio_mixed;
always @(posedge clk32)
	if(aclk_cnt == `PIXEL_CLOCK / (24000*32) / 4)
		audio_mixed <= audio[0] + audio[1];

// count 32 bits
reg [15:0] audio_signed;
reg [4:0] audio_bit_cnt;
always @(posedge clk_audio) begin
    if(por) audio_bit_cnt <= 5'd0;
    else    audio_bit_cnt <= audio_bit_cnt + 5'd1;

   // latch data so it's stable during transmission
   if(audio_bit_cnt == 5'd31)
	 audio_signed <= 16'h8000 + audio_mixed; 
end

// generate i2s signals
assign hp_bck = !clk_audio;
assign hp_ws = por?1'b0:audio_bit_cnt[4];
assign hp_din = por?1'b0:audio_signed[15-audio_bit_cnt[3:0]];
`endif
 
endmodule

// To match emacs with gw_ide default
// Local Variables:
// tab-width: 4
// End:

