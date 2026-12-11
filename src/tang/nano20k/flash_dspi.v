//
// flash_dspi.v - reading W25Q64FV, 64MBit spi flash
//
// This module runs a SPI flash in DSPI/IO mode. In this mode the
// flash uses 2 bit IO for address and data. A full random 16 bit
// read cycle takes 32 clocks in this mode. Furthermore the
// “Continuous Read Mode” is being enabled in the first read which
// allows one 16 bit read in 24 cycles.
//
// At 80MHz this results in a random access time of 300 ns. At
// 100 Mhz, it would be 240ns and at the max allowed 104MHz it
// would be 230ns
//
// With stream_en (used when the Mega STE CPU runs at 16 MHz) the
// flash keeps sending the following words after a random read,
// 8 clocks each. STREAM_WORDS of them are kept in a buffer, then the
// flash is deselected. There are two such buffers, so that code and
// data read in turn each keep their stream. The system side decides
// whether a request is for a word in one of them (stream_hit,
// stream_buf, stream_word), which buffer a new stream goes into, and
// when a word has arrived (see atarist.v): everything here has a fixed
// timing. Any other request ends the running stream and starts a
// random read.
//
// With DISABLE_ROM_READAHEAD defined (see top.sv) the controller is the
// plain one without read ahead (stream_ok = 0).

`ifndef DISABLE_ROM_READAHEAD

module flash
(
 input		   clk,
 input		   resetn,
 output		   ready, 
 input		   stream_en,   // read ahead
 output		   stream_ok,   // this controller can read ahead
 input		   stream_hit,  // the request is for word stream_word of the stream
 input		   stream_buf,  // in buffer stream_buf (or the buffer for a new stream)
 input [3:0]	   stream_word,

 // chipset read interface
 input [21:0]	   address, // 16 bit word address
 input		   cs, 
 output [15:0]	   dout,
 
 // interface to the chip
 output reg	   mspi_cs,
 inout		   mspi_di, // data in into flash chip
 inout		   mspi_hold,
 inout		   mspi_wp,
 inout		   mspi_do, // data out from flash chip
 
`ifdef VERILATOR		
 input [1:0]	   mspi_din, 
`endif
 
 output reg	   busy
);

reg		   dspi_mode;

wire [1:0]	   dspi_out;
   
// drive hold and wp to their static default
assign mspi_hold = 1'b1;
assign mspi_wp   = 1'b0;

wire [1:0] output_en = { 
    dspi_mode?(state<=6'd22):1'b0,    // io1 is do in SPI mode and thus never driven
    dspi_mode?(state<=6'd22):1'b1     // io0 is di in SPI mode and thus always driven
};
      
wire [1:0] data_out = {
    dspi_mode?dspi_out[1]:1'bx,      // never driven in SPI mode
    dspi_mode?dspi_out[0]:spi_di       
};

assign mspi_do   = output_en[1]?data_out[1]:1'bz;
assign mspi_di   = output_en[0]?data_out[0]:1'bz;

// use "fast read dual IO" command
wire [7:0]   CMD_RD_DIO = 8'hbb;  

// M(5:4) = 1,0 -> “Continuous Read Mode”
wire [7:0] M = 8'b0010_0000;
     
reg [7:0] state;
reg [4:0] init;

// flash is ready when init phase has ended
assign ready = (init == 5'd0);  
   
// send 16 1's during init on IO0 to make sure M4 = 1 and dspi is left
wire spi_di = (init>1)?1'b1:CMD_RD_DIO[3'd7-state[2:0]];  // the command is sent in spi mode
   
assign dspi_out = 
		  (state== 6'd8)?{1'b0,address[21]}:
		  (state== 6'd9)?address[20:19]:
		  (state==6'd10)?address[18:17]:
		  (state==6'd11)?address[16:15]:
		  (state==6'd12)?address[14:13]:
		  (state==6'd13)?address[12:11]:
		  (state==6'd14)?address[10:9]:
		  (state==6'd15)?address[8:7]:
		  (state==6'd16)?address[6:5]:
		  (state==6'd17)?address[4:3]:
		  (state==6'd18)?address[2:1]:
		  (state==6'd19)?{address[0],1'b0}:
		  (state==6'd20)?M[7:6]:
		  (state==6'd21)?M[5:4]:
		  (state==6'd22)?M[3:2]:
		  (state==6'd23)?M[1:0]:
		  2'bzz;   
   
`ifdef VERILATOR
wire [1:0] dspi_in = mspi_din;  
`else
wire [1:0] dspi_in = { mspi_do, mspi_di };  
`endif
   
localparam STREAM_WORDS = 4'd15;  // atarist.v relies on this and on the timing below
assign stream_ok = 1'b1;

reg        stream_s1, stream_s;   // stream_en in this clock domain
reg        sstream;               // the current read streams
reg [15:0] sbuf [0:31];           // two buffers: the word read and the ones streamed after it
reg        fbuf;                  // buffer filled by the current read
reg [4:0]  sel;                   // buffer and word requested
reg [13:0] sshift;
reg [1:0]  sabort;                // counts down the deselect time after a stream was ended

assign dout = sbuf[sel];

// word n of a read is complete in state 32+8*n
wire       wnow = busy && state >= 8'd32 && state[2:0] == 3'd0;
wire [3:0] wk   = state[6:3] - 4'd4;

always @(posedge clk or negedge resetn) begin
   reg csD, csD2, csD3;
   reg sreq;
   
   if(!resetn) begin
      // initially assume regular spi mode
      dspi_mode <= 1'b0;
      mspi_cs <= 1'b1;      
      busy <= 1'b0;
      init <= 5'd20;
      csD <= 1'b0;
      stream_s1 <= 1'b0;
      stream_s <= 1'b0;
      sstream <= 1'b0;
      sabort <= 2'd0;
      sreq <= 1'b0;
   end else begin
      csD <= cs;     // bring cs into local clock domain
      csD2 <= csD;   // delay to detect rising edge
      csD3 <= csD2;
      // With read ahead a request is taken one clock later than without, from this
      // register: stream_hit and stream_word have settled for sure then, and cs must
      // have been seen twice, as it's decoded from AS and may glitch (even in cycles
      // that don't go to ROM).
      sreq <= stream_s && csD && csD2 && !csD3;
      stream_s1 <= stream_en;
      stream_s <= stream_s1;

      // send 16 1's on IO0 to make sure M4 = 1 and dspi is left and we are in a known state
      if(init != 5'd0) begin
        if(init == 5'd20) mspi_cs <= 1'b0;  // select flash chip at begin of 16 1's	 
        if(init == 5'd4)  mspi_cs <= 1'b1;  // de-select flash chip at end of 16 1's
	 
        if(init != 5'd1 || !busy)
            init <= init - 5'd1;
      end

      if(sabort != 2'd0) sabort <= sabort - 2'd1;

      if(sreq) begin
        if(stream_hit)
          sel <= { stream_buf, stream_word };
        else begin
          sel <= { stream_buf, 4'd0 };
          fbuf <= stream_buf;
          if(busy) begin
            busy <= 1'b0;
            mspi_cs <= 1'b1;
            sabort <= 2'd2;    // deselected for 2 clocks (the flash needs 10ns)
          end
        end
      end

      // a stream that is still running when read ahead is switched off is ended at once
      if(!stream_s && busy && sstream && state > 8'd32) begin
        busy <= 1'b0;
        mspi_cs <= 1'b1;
      end

      // start a random read on the rising edge of cs (without read ahead it's ignored
      // while busy), after a stream has been ended for it, or at the end of the init phase
      if((!stream_s && csD && !csD2 && !busy) ||
         (sreq && !busy && !stream_hit) ||
         (sabort == 2'd1) || (init == 5'd2)) begin
        mspi_cs <= 1'b0;	  // select flash chip	 
        busy <= 1'b1;
        // the read at the end of the init phase isn't a request and doesn't stream
        sstream <= stream_s && init != 5'd2;
        // (with read ahead the buffer was chosen with the request)
        if(!stream_s || init == 5'd2) begin
          fbuf <= 1'b0;
          sel <= 5'd0;
        end

        // skip sending command if already in DSPI mode and M(5:4) == (1:0) sent
        if(dspi_mode) state <= 8'd8;
        else	      state <= 8'd0;
      end 

      // run state machine
      if(busy) begin
        state <= state + 8'd1;

        // enter dspi mode after command has been sent
        if(state == 8'd7)
            dspi_mode <= 1'b1;

        // collect the data
        if(state >= 8'd25) sshift <= { sshift[11:0], dspi_in };
        if(wnow) sbuf[{ fbuf, wk }] <= { sshift, dspi_in };

        // signal that the transfer is done
        if(state == (sstream ? 8'd32 + 8'd8 * STREAM_WORDS : 8'd32)) begin
            state <= 8'd0;	    
            busy <= 1'b0;
            mspi_cs <= 1'b1;	// deselect flash chip	 
        end
      end
   end
end
   
endmodule

`else // DISABLE_ROM_READAHEAD: the plain controller without read ahead

module flash
(
 input		   clk,
 input		   resetn,
 output		   ready, 
 input             stream_en,  // read ahead: not supported here
 output            stream_ok,
 input             stream_hit,
 input             stream_buf,
 input [3:0]       stream_word,

 // chipset read interface
 input [21:0]	   address, // 16 bit word address
 input		   cs, 
 output reg [15:0] dout,
 
 // interface to the chip
 output reg	   mspi_cs,
 inout		   mspi_di, // data in into flash chip
 inout		   mspi_hold,
 inout		   mspi_wp,
 inout		   mspi_do, // data out from flash chip
 
`ifdef VERILATOR		
 input [1:0]	   mspi_din, 
`endif
 
 output reg	   busy
);

reg		   dspi_mode;

wire [1:0]	   dspi_out;
   
// drive hold and wp to their static default
assign mspi_hold = 1'b1;
assign mspi_wp   = 1'b0;

wire [1:0] output_en = { 
    dspi_mode?(state<=6'd22):1'b0,    // io1 is do in SPI mode and thus never driven
    dspi_mode?(state<=6'd22):1'b1     // io0 is di in SPI mode and thus always driven
};
      
wire [1:0] data_out = {
    dspi_mode?dspi_out[1]:1'bx,      // never driven in SPI mode
    dspi_mode?dspi_out[0]:spi_di       
};

assign mspi_do   = output_en[1]?data_out[1]:1'bz;
assign mspi_di   = output_en[0]?data_out[0]:1'bz;

// use "fast read dual IO" command
wire [7:0]   CMD_RD_DIO = 8'hbb;  

// M(5:4) = 1,0 -> “Continuous Read Mode”
wire [7:0] M = 8'b0010_0000;
     
reg [5:0] state;
reg [4:0] init;

// flash is ready when init phase has ended
assign ready = (init == 5'd0);  
   
// send 16 1's during init on IO0 to make sure M4 = 1 and dspi is left
wire spi_di = (init>1)?1'b1:CMD_RD_DIO[3'd7-state[2:0]];  // the command is sent in spi mode
   
assign dspi_out = 
		  (state== 6'd8)?{1'b0,address[21]}:
		  (state== 6'd9)?address[20:19]:
		  (state==6'd10)?address[18:17]:
		  (state==6'd11)?address[16:15]:
		  (state==6'd12)?address[14:13]:
		  (state==6'd13)?address[12:11]:
		  (state==6'd14)?address[10:9]:
		  (state==6'd15)?address[8:7]:
		  (state==6'd16)?address[6:5]:
		  (state==6'd17)?address[4:3]:
		  (state==6'd18)?address[2:1]:
		  (state==6'd19)?{address[0],1'b0}:
		  (state==6'd20)?M[7:6]:
		  (state==6'd21)?M[5:4]:
		  (state==6'd22)?M[3:2]:
		  (state==6'd23)?M[1:0]:
		  2'bzz;   
   
`ifdef VERILATOR
wire [1:0] dspi_in = mspi_din;  
`else
wire [1:0] dspi_in = { mspi_do, mspi_di };  
`endif
   
assign stream_ok = 1'b0;

always @(posedge clk or negedge resetn) begin
   reg csD, csD2;
   
   if(!resetn) begin
      // initially assume regular spi mode
      dspi_mode <= 1'b0;
      mspi_cs <= 1'b1;      
      busy <= 1'b0;
      init <= 5'd20;
      csD <= 1'b0;
   end else begin
      csD <= cs;     // bring cs into local clock domain
      csD2 <= csD;   // delay to detect rising edge

      // send 16 1's on IO0 to make sure M4 = 1 and dspi is left and we are in a known state
      if(init != 5'd0) begin
        if(init == 5'd20) mspi_cs <= 1'b0;  // select flash chip at begin of 16 1's	 
        if(init == 5'd4)  mspi_cs <= 1'b1;  // de-select flash chip at end of 16 1's
	 
        if(init != 5'd1 || !busy)
            init <= init - 5'd1;
      end
	 
      // wait for rising edge of cs or end of init phase
      if((csD && !csD2 && !busy)||(init == 5'd2)) begin
        mspi_cs <= 1'b0;	  // select flash chip	 
        busy <= 1'b1;

        // skip sending command if already in DSPI mode and M(5:4) == (1:0) sent
        if(dspi_mode) state <= 6'd8;
        else	      state <= 6'd0;
      end 

      // run state machine
      if(busy) begin
        state <= state + 6'd1;

        // enter dspi mode after command has been sent
        if(state == 6'd7)
            dspi_mode <= 1'b1;

        // latch output
        if(state == 6'd25) dout[15:14] <= dspi_in;
        if(state == 6'd26) dout[13:12] <= dspi_in;
        if(state == 6'd27) dout[11:10] <= dspi_in;
        if(state == 6'd28) dout[9:8]   <= dspi_in;
        if(state == 6'd29) dout[7:6]   <= dspi_in;
        if(state == 6'd30) dout[5:4]   <= dspi_in;
        if(state == 6'd31) dout[3:2]   <= dspi_in;
        if(state == 6'd32) dout[1:0]   <= dspi_in;

        // signal that the transfer is done
        if(state == 6'd32) begin
            state <= 6'd0;	    
            busy <= 1'b0;
            mspi_cs <= 1'b1;	// deselect flash chip	 
        end
      end
   end
end
   
endmodule

`endif // DISABLE_ROM_READAHEAD
