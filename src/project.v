`default_nettype none

module tt_um_jack065_sg_flag (
    input  wire [7:0] ui_in,    // (DIP switches)
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,   
    output wire [7:0] uio_out,  
    output wire [7:0] uio_oe, 
    input  wire       ena,  
    input  wire       clk,      
    input  wire       rst_n    
);

    assign uio_out = 8'b0;
    assign uio_oe  = 8'b0;

    // List all unused inputs to prevent Verilator UNUSEDSIGNAL warnings
    wire _unused = &{ena, ui_in[7:4], uio_in, 1'b0};

    reg [9:0] h_count;
    reg [9:0] v_count;

    wire h_end = (h_count == 10'd799);
    wire v_end = (v_count == 10'd524);

    always @(posedge clk) begin
        if (!rst_n) begin
            h_count <= 10'd0;
            v_count <= 10'd0;
        end else begin
            if (h_end) begin
                h_count <= 10'd0;
                if (v_end)
                    v_count <= 10'd0;
                else
                    v_count <= v_count + 10'd1;
            end else begin
                h_count <= h_count + 10'd1;
            end
        end
    end

    wire hsync = ~((h_count >= 10'd656) && (h_count < 10'd752));
    wire vsync = ~((v_count >= 10'd490) && (v_count < 10'd492));
    wire visible = (h_count < 10'd640) && (v_count < 10'd480);

    // -------------------------------------------------------------------------
    // DIP Switch Controls & Animation Phase Counter
    // -------------------------------------------------------------------------
    wire [1:0] wind_mode    = ui_in[1:0]; // 00=Off, 01=Light, 10=Med, 11=Strong
    wire       enable_3d    = ui_in[2];   // 1=3D perspective & fold lighting
    wire       show_pole    = ui_in[3];   // 1=Show flagpole

    reg [9:0] phase;
    wire frame_tick = (h_count == 10'd0) && (v_count == 10'd480);

    always @(posedge clk) begin
        if (!rst_n) begin
            phase <= 10'd0;
        end else if (frame_tick) begin
            case (wind_mode)
                2'b00: phase <= phase;              // No wind: freeze phase
                2'b01: phase <= phase + 10'd2;      // Light breeze
                2'b10: phase <= phase + 10'd5;      // Moderate wind
                2'b11: phase <= phase + 10'd9;      // Strong wind
            endcase
        end
    end

    // -------------------------------------------------------------------------
    // 3D Ray-Cloth Intersection & Perspective Projection
    // -------------------------------------------------------------------------
    // Flag world dimensions:
    //   X (width)  : 384 units (u in [0..383], aspect ratio 3)
    //   Y (height) : 256 units (v in [0..255], aspect ratio 2 -> 384:256 = 3:2)
    //   Anchored at flagpole x_screen = 128, top y_screen = 112.
    
    wire signed [10:0] sx = {1'b0, h_count} - 11'sd128; // Distance from flagpole
    wire signed [10:0] sy = {1'b0, v_count} - 11'sd112; // Distance from flag top

    // Approximate sine wave using a hardware-free triangle-to-parabola shaper
    // Wave travels along +X: theta = sx - phase
    wire [7:0] wave_angle = sx[8:1] - phase[7:0];
    // Convert sawtooth [0..255] into symmetric triangle [-64..+63]
    wire [6:0] tri_raw = wave_angle[7] ? ~wave_angle[6:0] : wave_angle[6:0];

    // wire [5:0] q_angle = wave_angle[6] ? ~wave_angle[5:0] : wave_angle[5:0];
    // Parabolic shaping y = x * (128 - x) >> 6
    // wire [6:0] inv_q = 7'd64 - {1'b0, q_angle};
    // wire [6:0] para = ({1'b0, q_angle} * inv_q);
    // wire [6:0] sin_mag = para[11:5];

    // wire signed [7:0] tri_signed = wave_angle[7] ? ~$signed({1'b0, sin_mag}) : $signed({1'b1, sin_mag});

    wire signed [7:0] tri_signed = {1'b0, tri_raw} - 8'sd64;

    // Scale wave amplitude by distance from flagpole (pinned at sx=0) and wind_mode
    // Distance envelope: 0 at flagpole, up to 3 at fly edge
    wire [1:0] dist_env = (sx < 11'sd64)  ? 2'd0 :
                          (sx < 11'sd160) ? 2'd1 :
                          (sx < 11'sd280) ? 2'd2 : 2'd3;

    wire signed [9:0] raw_z = tri_signed * $signed({1'b0, dist_env});

    // Apply wind speed attenuation
    wire signed [9:0] z_disp = (!enable_3d || wind_mode == 2'b00) ? 10'sd0 :
                               (wind_mode == 2'b01) ? (raw_z >>> 3) :
                               (wind_mode == 2'b10) ? (raw_z >>> 2) :
                                                      (raw_z >>> 1);

    // Perspective foreshortening: rays hitting parts of the cloth displaced in Z
    // shift slightly in apparent U and V, creating authentic 3D cloth folds
    wire signed [10:0] u_coord = sx + ({z_disp[9], z_disp} >>> 1);
    // wire signed [10:0] v_coord = sy + (z_disp >>> 1) + ((z_disp * (sy - 11'sd128)) >>> 7);
    wire signed [10:0] v_coord = sy + ((z_disp * (sy - 11'sd128)) >>> 9);

    // Check if ray intersects the 384 x 256 flag bounds
    wire hit_flag = (u_coord >= 11'sd0) && (u_coord < 11'sd384) &&
                    (v_coord >= 11'sd0) && (v_coord < 11'sd256);

    // Check if ray hits the vertical flagpole (x in [-10..-1], y >= -20)
    wire hit_pole = show_pole && (sx >= -11'sd10) && (sx < 11'sd0) && (sy >= -11'sd20);

    // -------------------------------------------------------------------------
    // Surface Normal Derivative & Fold Shading
    // -------------------------------------------------------------------------
    // Slope dz/dx determines whether the cloth fold faces toward or away from sun
    // Derivative of triangle wave is simply the sign bit (~wave_angle[7])
    wire in_shadow = (wave_angle >= 8'd140) && (wave_angle <= 8'd220);
    wire fold_lit = (~enable_3d) || (wind_mode == 2'b00) || (in_shadow);

    wire [8:0] u = u_coord[8:0];
    wire [7:0] v = v_coord[7:0];

    // Top half (v < 128) is Red; Bottom half (v >= 128) is White
    wire is_top_half = (v < 8'd128);

    // --- A. Crescent Moon (CSG subtraction of two circles in canton) ---
    // Official proportions scaled to 384x256:
    // Outer circle: center (74, 64), radius R1 = 46 -> R1^2 = 2116
    // Inner circle: center (90, 64), radius R2 = 42 -> R2^2 = 1764
    wire signed [9:0] dx1 = $signed({1'b0, u}) - 10'sd74;
    wire signed [9:0] dy1 = $signed({1'b0, v}) - 10'sd64;
    wire signed [9:0] dx2 = $signed({1'b0, u}) - 10'sd90;

    wire [17:0] d1_sq = (dx1 * dx1) + (dy1 * dy1);
    wire [17:0] d2_sq = (dx2 * dx2) + (dy1 * dy1);

    wire in_crescent = is_top_half && (d1_sq < 18'd2116) && (d2_sq >= 18'd1764);

    // --- B. Five Stars Arranged in a Pentagon ---
    // Pentagon center: (116, 64), ring radius = 26
    // Star centers:
    //   S0 (Top)         : (116, 38)
    //   S1 (Upper Right) : (141, 56)
    //   S2 (Lower Right) : (131, 85)
    //   S3 (Lower Left)  : (101, 85)
    //   S4 (Upper Left)  : ( 91, 56)
    wire in_star0, in_star1, in_star2, in_star3, in_star4;

    sg_star_eval star0 (.u(u), .v(v), .cx(9'd116), .cy(8'd38), .hit(in_star0));
    sg_star_eval star1 (.u(u), .v(v), .cx(9'd141), .cy(8'd56), .hit(in_star1));
    sg_star_eval star2 (.u(u), .v(v), .cx(9'd131), .cy(8'd85), .hit(in_star2));
    sg_star_eval star3 (.u(u), .v(v), .cx(9'd101), .cy(8'd85), .hit(in_star3));
    sg_star_eval star4 (.u(u), .v(v), .cx(9'd91),  .cy(8'd56), .hit(in_star4));

    wire in_any_star = is_top_half && (in_star0 || in_star1 || in_star2 || in_star3 || in_star4);
    wire is_white_emblem = in_crescent || in_any_star;

    reg [1:0] r, g, b;

    always @(*) begin
        if (!visible) begin
            r = 2'b00; g = 2'b00; b = 2'b00;
        end else if (hit_flag) begin
            if (!is_top_half || is_white_emblem) begin
                // White fabric / crescent / stars (shaded on back-facing folds)
                r = fold_lit ? 2'b11 : 2'b10;
                g = fold_lit ? 2'b11 : 2'b10;
                b = fold_lit ? 2'b11 : 2'b10;
            end else begin
                // Singapore Red (#EE2536 -> bright red in RGB222, darker in folds)
                r = fold_lit ? 2'b11 : 2'b10;
                g = 2'b00;
                b = 2'b00;
            end
        end else if (hit_pole) begin
            // Metallic grey flagpole with cylindrical highlight
            if (sx >= -11'sd7 && sx <= -11'sd5) begin
                r = 2'b11; g = 2'b11; b = 2'b11;
            end else begin
                r = 2'b01; g = 2'b01; b = 2'b01;
            end
        end else begin
            // Sky background gradient
            r = 2'b01;
            g = (v_count < 10'd240) ? 2'b10 : 2'b11;
            b = 2'b11;
        end
    end

    // TinyVGA Pmod standard pinout
    assign uo_out = {hsync, b[0], g[0], r[0], vsync, b[1], g[1], r[1]};

endmodule

// =============================================================================
// Compact 5-Pointed Star Evaluator (15x15 Bounding Box Bitmap)
// =============================================================================
module sg_star_eval (
    input  wire [8:0] u,
    input  wire [7:0] v,
    input  wire [8:0] cx,
    input  wire [7:0] cy,
    output reg        hit
);
    wire signed [9:0] dx = $signed({1'b0, u}) - $signed({1'b0, cx});
    wire signed [8:0] dy = $signed({1'b0, v}) - $signed({1'b0, cy});

    wire in_box = (dx >= -10'sd7) && (dx <= 10'sd7) &&
                  (dy >= -9'sd7)  && (dy <= 9'sd7);

    wire signed [8:0] dy_off = dy + 9'sd7;
    wire signed [9:0] dx_off = dx + 10'sd7;

    wire [3:0] row = dy_off[3:0];
    wire [3:0] col = dx_off[3:0];

    reg [14:0] star_row;
    always @(*) begin
        case (row)
            4'd0:  star_row = 15'b000000010000000;
            4'd1:  star_row = 15'b000000010000000;
            4'd2:  star_row = 15'b000000111000000;
            4'd3:  star_row = 15'b000000111000000;
            4'd4:  star_row = 15'b000001111100000;
            4'd5:  star_row = 15'b111111111111111;
            4'd6:  star_row = 15'b011111111111110;
            4'd7:  star_row = 15'b001111111111100;
            4'd8:  star_row = 15'b000111111111000;
            4'd9:  star_row = 15'b000111111111000;
            4'd10: star_row = 15'b001111101111100;
            4'd11: star_row = 15'b001110000011100;
            4'd12: star_row = 15'b011000000000110;
            4'd13: star_row = 15'b010000000000010;
            4'd14: star_row = 15'b000000000000000;
            default: star_row = 15'd0;
        endcase

        hit = in_box ? star_row[4'd14 - col] : 1'b0;
    end
endmodule
