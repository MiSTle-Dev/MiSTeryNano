module atariclks (
        // System clocks
        input  clk_in,
        output clk_32m,
        output clk_flash,
        output clk_mspi,
        output clk_sdram,

	output locked,

	// video clocks
`ifdef ENABLE_HDMI
	output clk_hdmi,
`endif
	output clk_pixel
);

`define PIXEL_CLOCK 32_000_000

wire pll_lock_sys;
wire pll_lock_flash;
assign locked = pll_lock_sys && pll_lock_flash;   
   
flash_pll pll_flash (
               .clkout(clk_flash),     // 100 Mhz
	       .clkoutp(clk_mspi),     // -"- shifted by 22.5 deg
               .lock(pll_lock_flash),
               .clkin(clk_in)
               );

`ifdef ENABLE_HDMI
pll_160m pll_hdmi (
               .clkout(clk_hdmi),
               .lock(pll_lock_sys),
               .clkin(clk_in)
               );
   
Gowin_CLKDIV clk_div_5 (
        .hclkin(clk_hdmi),      // input hclkin
        .resetn(pll_lock_sys),  // input resetn
        .clkout(clk_pixel)      // output clkout
    );
`else // !`ifdef ENABLE_HDMI

// without HDMI, the 32MHz are directly generated   
pll_32m pll_32m (
    .clkout( clk_pixel ),
    .lock(pll_lock_sys),
    .clkin(clk_in)
);
`endif
   
assign clk_32m = clk_pixel;   

// The sdram clock has an inverter of its own. With "~clk_pixel" the synthesis also
// uses that inverter to clock all falling edge registers of the core. They'd then run
// from a clock that is routed through a lut, instead of using the inverted clock input
// of the registers on the global clock.
INV sdram_clk_inv ( .I(clk_pixel), .O(clk_sdram) ) /* synthesis syn_dont_touch=1 */;
   
endmodule

