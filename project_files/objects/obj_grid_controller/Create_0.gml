// =============================================================================
// GRID CONTROLLER OBJECT ARCHITECTURE OVERVIEW
// =============================================================================
// 
// --- PHASE 0: CONSTANTS & SOFT LIMITS (Create Event) ---
// 0.1 Cell dimension limits
// 0.2 Row and column quantity limits
// 0.3 Row and column shift limits
// 0.4 Scale limits
// 0.5 Tile rotation direction macros
// 0.6 Tile flip direction macros
// 
// --- PHASE 1: CONTROLLER INITIALIZATION (Create Event) ---
// 1.1 Singleton guard
// 1.2 Declare globals
// 
// --- PHASE 2: GRID CONSTRUCTOR SETUP (Create Event) ---
// 2.1 Initialise constructor
// 2.2 Set core variables
// 2.3 Import arguments from constructor
// 2.4 Build shared vertex format
// 
// --- PHASE 3: GRID API & METHODS (Constructor Scope) ---
// 3.1 Model & View Sub-Structs
//      3.1a grid_model (Grid state & mutation rules)
//      3.1b grid_view (Layout, vertex buffer & rendering)
//          - Sync view & reset previous build data [3.1b.1]
//          - Measure font metrics & calculate scaled bounds [3.1b.2]
//          - Build row labels (incorporating y_shift & y_scale) [3.1b.3]
//          - Build column labels (incorporating x_shift & x_scale) [3.1b.4]
//          - Restore font [3.1b.5]
//          - Build vertex buffer lines [3.1b.6]
//              - Build row lines [3.1b.6a]
//              - Build column lines [3.1b.6b]
//              - Close buffer [3.1b.6c]
//          - Build tile draw entries (origin & rotation compensated) [3.1b.7]
//              - Row loop & out of bounds guard [3.1b.7a]
//              - Column loop & out of bounds guard [3.1b.7b]
//              - Sprite corners relative to origin (incl. per-tile scale, negative when flipped) [3.1b.7c]
//              - Rotation values [3.1b.7d]
//              - Rotated bounding box top-left [3.1b.7e]
//              - Store draw entry aligned to cell top-left (carries tile scale) [3.1b.7f]
// 3.2 Internal Helpers & Utilities
//      3.2a convert_letters (Atlas-style coordinate converter)
//      3.2b guard_alive (Instance destruction validation guard)
//      3.2c get_x (Get column index from X coordinate, shifted or raw)
//      3.2d get_y (Get row index from Y coordinate, shifted or raw)
//      3.2e shift_x (Shift columns utility)
//      3.2f shift_y (Shift rows utility)
//      3.2g clamp_shifts (Keep both shifts valid for current quantities)
//      3.2h update_row (Change number of rows)
//      3.2i update_column (Change number of columns)
//      3.2j zoom (Zoom in/out preserving on-screen size)
//      3.2k set_coords (Highlight labels under a given point)
//      3.2l set_cursor (Pointer graphic while over the grid)
//      3.2m rotate_tile (Rotate tile at cell coordinates by 90 degrees)
//      3.2n delete_tile (Delete tile at cell coordinates by zeroing its scale)
//      3.2o flip_tile (Flip tile at cell coordinates by negating its scale)
// 3.3 Lifecycle & Event Methods
//      3.3a step (Frame update logic)
//          - Guard alive [3.3a.1]
//          - Zoom input [3.3a.2]
//          - Shift input [3.3a.3]
//          - Selection & cursor update [3.3a.4]
//      3.3b draw (State preservation & rendering)
//          - Guard destroyed check [3.3b.1]
//          - Sync & draw tiles (uses stored per-tile scale) [3.3b.2]
//          - Store current draw values [3.3b.3]
//          - Draw row labels [3.3b.4]
//          - Draw column labels [3.3b.5]
//          - Restore previous draw values [3.3b.6]
//          - Submit vertex buffer lines [3.3b.7]
//      3.3c destroy (Resource cleanup & self-unlinking)
//          - Already destroyed check [3.3c.1]
//          - Unlink from global list [3.3c.2]
//          - Free vertex buffer [3.3c.3]
//          - Restore cursor [3.3c.4]
//          - Mark destroyed & wipe data [3.3c.5]
// 
// --- PHASE 4: INITIALIZATION FINALIZE (Create Event) ---
// 4.1 Run initial grid build
// 4.2 Push instance to global list
// 
// --- PHASE 5: CONTROLLER STEP LOOP (Step Event) ---
// 5.1 Iterate active grids and execute step methods
// 
// --- PHASE 6: CONTROLLER DRAW LOOP (Draw Event) ---
// 6.1 Iterate active grids and execute draw methods
// 
// --- PHASE 7: CONTROLLER CLEANUP & SHUTDOWN (Cleanup Event) ---
// 7.1 Verify singleton ownership
// 7.2 Free active grids in reverse order
// 7.3 Free shared global vertex format buffer
// =============================================================================

// SOFT LIMITS

// Cell dimension limits [0.1]

#macro  LIMIT_CELL_WIDTH_MIN 8
#macro  LIMIT_CELL_WIDTH_MAX 256
#macro  LIMIT_CELL_HEIGHT_MIN 8
#macro  LIMIT_CELL_HEIGHT_MAX 256

// Row and column quantity limits [0.2]

#macro  LIMIT_ROW_QTY_MIN 1
#macro  LIMIT_ROW_QTY_MAX 128
#macro  LIMIT_COLUMN_QTY_MIN 1
#macro  LIMIT_COLUMN_QTY_MAX 128

// Row and column shift limits [0.3]

#macro LIMIT_ROW_SHIFT_MIN 0
#macro LIMIT_ROW_SHIFT_MAX 99
#macro LIMIT_COLUMN_SHIFT_MIN 0
#macro LIMIT_COLUMN_SHIFT_MAX 99

// Scale limits [0.4]

#macro LIMIT_X_SCALE_MIN 0.25
#macro LIMIT_Y_SCALE_MIN 0.25
#macro LIMIT_X_SCALE_MAX 2
#macro LIMIT_Y_SCALE_MAX 2

// Tile rotation direction macros [0.5]

#macro TILE_ROTATE_CW  -90
#macro TILE_ROTATE_CCW  90

// Tile flip direction macros [0.6]

#macro TILE_FLIP_HORIZONTAL 0 // Mirrors left-right on screen.
#macro TILE_FLIP_VERTICAL   1 // Mirrors top-bottom on screen.

// Singleton guard [1.1]

if (variable_global_exists("controller") && instance_exists(global.controller))
{
    show_debug_message("A singleton pattern has been implemented for this object. Please don't call me again! RTFM");
    instance_destroy();
    exit;
}

// Declare globals [1.2]

global.controller   = id;           // Without this, the guard above can never trigger.
global.grid_list    = [];           // Stores array of grid structs.
global.grid_vformat = undefined;    // Shared vertex format for all grid instances.

// Initialise constructor [2.1]

/**
 @function                                    grid
 @description                                 Generates a 2D grid controller (Model + View + Controller coordination) with row/column labels and optional tiles.
 @param {Real}   [_x_offset]                  Draw position (horizontal).
 @param {Real}   [_y_offset]                  Draw position (vertical).
 @param {Real}   [_cell_width]                Width of a cell.
 @param {Real}   [_cell_height]               Height of a cell.
 @param {Real}   [_row_qty]                   Number of rows.
 @param {Real}   [_column_qty]                Number of columns.
 @param {Bool}   [_label_text_type_row]       Row labels as letters (true) or numbers (false).
 @param {Bool}   [_label_text_type_column]    Column labels as letters (true) or numbers (false).
 @param {Real}   [_grid_colour]               Colour of the grid lines.
 @param {Real}   [_text_colour]               Colour of label text.
 @param {Real}   [_text_selection_colour]     Colour of label text for the row/column under the cursor.
 @param {Real}   [_font]                      Set grid text font.
 @param {Array}  [_tile_data]                 Array of arrays of structs, indexed [row][column]. Each struct: (sprite, index, angle, alpha) plus optional (x_scale, y_scale), which multiply the grid scale and default to 1. A value of 0 deletes the tile (delete_tile) and a negative value flips it (flip_tile).
 @returns        {Struct.grid}
 */
function grid
(
    _x_offset = 32, _y_offset = 32,
    _cell_width = 256, _cell_height = 256, 
    _row_qty = 4, _column_qty = 6, 
    _label_text_type_row = false, _label_text_type_column = true, 
    _grid_colour = c_lime, _text_colour = c_white, _text_selection_colour = c_red,
    _font = fnt_grid,
    _tile_data = undefined
) 
constructor
{
    // Set core variables [2.2]
    
    is_destroyed                 = false; // Set true by destroy(). Public methods check this before running.

    label_text_grid_gap_column   = 6;
    label_text_grid_gap_row      = 12;
    
    cache_cursor                 = window_get_cursor();
    
    // Import arguments from constructor [2.3]
    
    x_offset                     = _x_offset;
    y_offset                     = _y_offset;

    cell_width                   = _cell_width;
    cell_height                  = _cell_height;

    row_qty                      = _row_qty;
    column_qty                   = _column_qty;

    label_text_type_row          = _label_text_type_row;
    label_text_type_column       = _label_text_type_column;

    grid_colour                  = _grid_colour;
    text_colour                  = _text_colour;
    text_selection_colour        = _text_selection_colour;
    
    font                         = _font;
    
    tile_data                    = _tile_data;

    // Build shared vertex format [2.4]
    
    if (is_undefined(global.grid_vformat))
    {
        vertex_format_begin();
        vertex_format_add_position();
        vertex_format_add_colour();

        global.grid_vformat = vertex_format_end();
    }

    // 3.1 Model & View Sub-Structs [3.1]

    // grid_model (Grid state & mutation rules) [3.1a]

    model =
    {
        x_offset               : x_offset,
        y_offset               : y_offset,
        cell_width             : cell_width,
        cell_height            : cell_height,
        row_qty                : row_qty,
        column_qty             : column_qty,
        label_text_type_row    : label_text_type_row,
        label_text_type_column : label_text_type_column,
        tile_data              : tile_data,
        x_scale                : 1,
        y_scale                : 1,
        x_shift                : 0,
        y_shift                : 0,
        is_dirty               : true,
    };

    // grid_view (Layout, vertex buffer & rendering) [3.1b]

    view =
    {
        vbuff                 : -1,
        row_labels            : [],
        column_labels         : [],
        tile_positions        : [],    // Precomputed tile draw structs (x, y, sprite, index, angle, alpha, x_scale, y_scale) for visible cells (populated by sync_view).
        grid_x1               : 0,
        grid_y1               : 0,
        grid_x2               : 0,
        grid_y2               : 0,
        grid_colour           : grid_colour,
        text_colour           : text_colour,
        text_selection_colour : text_selection_colour,
        font                  : font,
        gap_column            : label_text_grid_gap_column,
        gap_row               : label_text_grid_gap_row,
    };
    
    // --- PHASE 3: GRID API & METHODS ---
    
    // Guard alive (Instance destruction validation guard) [3.2b]

    /**
 @function guard_alive()
 @description Throws if this instance has already been destroyed. Single source of truth for the
 use-after-destroy check. Call at the top of any method that reads vbuff/labels or mutates grid state.
 @since v0.1.0.
     */
    static guard_alive = function()
    {
        if (is_destroyed) then throw "GRID INSTANCE HAS BEEN DESTROYED";
    };

    // Sync view & reset previous build data [3.1b.1]

    /**
 @function sync_view()
 @description Rebuilds label positions, grid line vertex buffer, and tile draw list when model.is_dirty is true.
 @self {struct.grid}
     */
    static sync_view = function()
    {
        guard_alive(); // Prevents error if called mid deletion.

        if (!model.is_dirty) then return;

        view.row_labels     = [];
        view.column_labels  = [];
        view.tile_positions = [];
        
        if (view.vbuff != -1)
        {
            vertex_delete_buffer(view.vbuff);
            view.vbuff = -1;
        }

        // Measure font metrics & calculate scaled bounds [3.1b.2]
        
        var _old_font = draw_get_font();
        draw_set_font(view.font);
        
        var _cell_w = model.cell_width  * model.x_scale;
        var _cell_h = model.cell_height * model.y_scale;

        view.grid_x1 = model.x_offset;
        view.grid_y1 = model.y_offset;
        view.grid_x2 = model.x_offset + (model.column_qty * _cell_w);
        view.grid_y2 = model.y_offset + (model.row_qty    * _cell_h);
        
        // Build row labels (incorporating y_shift & y_scale) [3.1b.3]
        
        for (var _row = 0; _row < model.row_qty; ++_row)
        {
            var _actual_row = _row + model.y_shift;
            var _text = model.label_text_type_row ? convert_letters(_actual_row) : string(_actual_row); 
            
            array_push(view.row_labels,
            {
                text   : _text,
                x      : (model.x_offset - string_width(_text)) - view.gap_row,
                y      : model.y_offset + (_row * _cell_h) + _cell_h / 2 - string_height(_text) / 2,
                colour : view.text_colour,
            });
        }

        // Build column labels (incorporating x_shift & x_scale) [3.1b.4]
        
        for (var _column = 0; _column < model.column_qty; ++_column)
        {
            var _actual_column = _column + model.x_shift;
            var _text = model.label_text_type_column ? convert_letters(_actual_column) : string(_actual_column); 
            
            array_push(view.column_labels,
            {
                text   : _text,
                x      : model.x_offset + (_column * _cell_w) + _cell_w / 2 - string_width(_text) / 2,
                y      : (model.y_offset - string_height(_text)) - view.gap_column,
                colour : view.text_colour,
            });
        }
        
        // Restore font [3.1b.5]
        
        draw_set_font(_old_font); 

        // Build vertex buffer lines [3.1b.6]
        
        view.vbuff = vertex_create_buffer();
        vertex_begin(view.vbuff, global.grid_vformat);
        
        // Build row lines [3.1b.6a]
        
        for (var _row = 0; _row <= model.row_qty; ++_row)
        {
            var _y = model.y_offset + (_row * _cell_h);

            vertex_position(view.vbuff, view.grid_x1, _y); vertex_colour(view.vbuff, view.grid_colour, 1);
            vertex_position(view.vbuff, view.grid_x2, _y); vertex_colour(view.vbuff, view.grid_colour, 1);
        }
        
        // Build column lines [3.1b.6b]
        
        for (var _column = 0; _column <= model.column_qty; ++_column)
        {
            var _x = model.x_offset + (_column * _cell_w);

            vertex_position(view.vbuff, _x, view.grid_y1); vertex_colour(view.vbuff, view.grid_colour, 1);
            vertex_position(view.vbuff, _x, view.grid_y2); vertex_colour(view.vbuff, view.grid_colour, 1);
        }
        
        // Close buffer [3.1b.6c]
        
        vertex_end(view.vbuff);
        vertex_freeze(view.vbuff); // Static until the model changes and sync_view() runs again.
        
        // Build tile draw entries (origin & rotation compensated) [3.1b.7]
        
        if (!is_undefined(model.tile_data))
        {
            var _tile_data_row_qty = array_length(model.tile_data);
            
            // Row loop & out of bounds guard [3.1b.7a]
            
            for (var _row = 0; _row < model.row_qty; ++_row)
            {
                var _tile_row = _row + model.y_shift;
                
                if (_tile_row >= _tile_data_row_qty) then break; // No more tile rows.
                
                // Column count is read per row, as rows are not guaranteed to be the same length.
                
                var _tile_data_column_qty = array_length(model.tile_data[_tile_row]);
                
                // Column loop & out of bounds guard [3.1b.7b]
                
                for (var _column = 0; _column < model.column_qty; ++_column)
                {
                    var _tile_column = _column + model.x_shift;
                    
                    if (_tile_column >= _tile_data_column_qty) then break; // Row is shorter.
                    
                    var _tile   = model.tile_data[_tile_row][_tile_column];
                    var _sprite = _tile.sprite;
                    var _angle  = _tile.angle;
                    
                    // Sprite corners relative to origin (incl. per-tile scale) [3.1b.7c]
                    
                    // Per-tile scale is optional (defaults to 1) and multiplies the grid scale. delete_tile() sets it to 0.
                    // flip_tile() makes it negative, which mirrors the sprite about its origin. That puts _dx1 below _dx0
                    // (and/or _dy1 below _dy0), which is fine as the bounding box below uses min() over both corners.
                    
                    var _tile_x_scale = model.x_scale * (_tile[$ "x_scale"] ?? 1);
                    var _tile_y_scale = model.y_scale * (_tile[$ "y_scale"] ?? 1);
                    
                    var _dx0 = -sprite_get_xoffset(_sprite) * _tile_x_scale;
                    var _dx1 = _dx0 + sprite_get_width(_sprite)  * _tile_x_scale;
                    var _dy0 = -sprite_get_yoffset(_sprite) * _tile_y_scale;
                    var _dy1 = _dy0 + sprite_get_height(_sprite) * _tile_y_scale;
                    
                    // Rotation values [3.1b.7d]
                    
                    // GameMaker rotates counter-clockwise. Round for exact multiples of 90 to avoid float error.
                    
                    var _cos = dcos(_angle);
                    var _sin = dsin(_angle);
                    
                    if (_angle mod 90 == 0)
                    {
                        _cos = round(_cos);
                        _sin = round(_sin);
                    }
                    
                    // Rotated bounding box top-left [3.1b.7e]
                    
                    // x' = dx*cos + dy*sin, y' = -dx*sin + dy*cos (separable, so min of sums = sum of mins).
                    // draw_sprite_ext applies scale first, then rotation, which matches the order used here, so a flipped
                    // tile's bounding box (and therefore its draw position) stays aligned to the cell top-left.
                    
                    var _min_x = min(_dx0 * _cos, _dx1 * _cos) + min(_dy0 * _sin, _dy1 * _sin);
                    var _min_y = min(-_dx0 * _sin, -_dx1 * _sin) + min(_dy0 * _cos, _dy1 * _cos);
                    
                    // Store draw entry aligned to cell top-left (carries tile scale) [3.1b.7f]
                    
                    array_push(view.tile_positions,
                    {
                        x       : (model.x_offset + (_column * _cell_w)) - _min_x,
                        y       : (model.y_offset + (_row    * _cell_h)) - _min_y,
                        sprite  : _sprite,
                        index   : _tile.index,
                        angle   : _angle,
                        alpha   : _tile.alpha,
                        x_scale : _tile_x_scale,
                        y_scale : _tile_y_scale,
                    });
                }
            }
        }

        model.is_dirty = false;
    }
    
    // 3.2 Internal Helpers & Utilities [3.2]
    
    /**
 @function convert_letters
 @description Converts a number to a letter label, as on an atlas or spreadsheet (0 = A, 25 = Z, 26 = AA).
 @param {Real} _number The number to convert.
 @returns {String}
     */
    
    // convert_letters (Atlas-style coordinate converter) [3.2a]
    
    static convert_letters = function(_number)
    {
        var _num = floor(_number) + 1;
        var _string = "";

        while (_num > 0)
        {
            _num--;
            _string = chr((_num mod 26) + 65) + _string;
            _num = _num div 26;
        }

        return _string;
    }
    
    /**
 @function get_x()
 @description Gets the column index under the given X coordinate. By default the index includes x_shift, so it can be passed straight to tile_data / rotate_tile / delete_tile.
 @since v0.1.0.
 @param {Real} [_x] X coordinate to check (mouse pointer by default).
 @param {Bool} [_shifted] True (default) returns the shifted column index (raw + x_shift). False returns the raw on-screen column index (0 = leftmost visible column).
 @returns {Real} Column index, clamped to the visible columns before any shift is added.
 @self {struct.grid}
     */
    
    // get_x (Get column index from X coordinate, shifted or raw) [3.2c]
    
    static get_x = function(_x = mouse_x, _shifted = true) 
    {
        guard_alive(); // Prevents error if called mid deletion. 
        
        var _column = clamp(floor((_x - model.x_offset) / (model.cell_width * model.x_scale)), 0, floor(model.column_qty) - 1);

        return _shifted ? _column + model.x_shift : _column;
    }
    
    /**
 @function get_y()
 @description Gets the row index under the given Y coordinate. By default the index includes y_shift, so it can be passed straight to tile_data / rotate_tile / delete_tile.
 @since v0.1.0.
 @param {Real} [_y] Y coordinate to check (mouse pointer by default).
 @param {Bool} [_shifted] True (default) returns the shifted row index (raw + y_shift). False returns the raw on-screen row index (0 = topmost visible row).
 @returns {Real} Row index, clamped to the visible rows before any shift is added.
 @self {struct.grid}
     */
    
    // get_y (Get row index from Y coordinate, shifted or raw) [3.2d]
    
    static get_y = function(_y = mouse_y, _shifted = true) 
    {
        guard_alive(); // Prevents error if called mid deletion.

        var _row = clamp(floor((_y - model.y_offset) / (model.cell_height * model.y_scale)), 0, floor(model.row_qty) - 1);

        return _shifted ? _row + model.y_shift : _row;
    }
    
    /**
 @function shift_x()
 @description Shifts columns in the model and marks the view dirty. (Negative values shift left.)
 @since v0.1.0.
 @param {Real} _value Amount to add to the current column shift.
 @self {struct.grid}
     */

    // shift_x (Shift columns utility) [3.2e]
    
    static shift_x = function(_value) 
    {
        guard_alive(); // Prevents error if called mid deletion.
        
        model.x_shift = clamp(model.x_shift + _value, LIMIT_COLUMN_SHIFT_MIN, max(LIMIT_COLUMN_SHIFT_MIN, 1 + LIMIT_COLUMN_SHIFT_MAX - model.column_qty));
        model.is_dirty = true;
    }
    
    /**
 @function shift_y()
 @description Shifts rows in the model and marks the view dirty. (Negative values shift up.)
 @since v0.1.0.
 @param {Real} _value Amount to add to the current row shift.
 @self {struct.grid}
     */
    
    // shift_y (Shift rows utility) [3.2f]
    
    static shift_y = function(_value) 
    {
        guard_alive(); // Prevents error if called mid deletion.

        model.y_shift = clamp(model.y_shift + _value, LIMIT_ROW_SHIFT_MIN, max(LIMIT_ROW_SHIFT_MIN, 1 + LIMIT_ROW_SHIFT_MAX - model.row_qty));
        model.is_dirty = true;
    }
    
    /**
 @function clamp_shifts()
 @description Re-clamps both model shifts against the current row/column quantities. The max() guards
 against a quantity exceeding (1 + SHIFT_MAX), which would otherwise invert clamp()'s bounds
 and let a shift go negative.
 @since v0.1.0.
 @self {struct.grid}
     */
    
    // clamp_shifts (Keep both shifts valid for current quantities) [3.2g]
    
    static clamp_shifts = function()
    {
        model.x_shift = clamp(model.x_shift, LIMIT_COLUMN_SHIFT_MIN, max(LIMIT_COLUMN_SHIFT_MIN, 1 + LIMIT_COLUMN_SHIFT_MAX - model.column_qty));
        model.y_shift = clamp(model.y_shift, LIMIT_ROW_SHIFT_MIN,    max(LIMIT_ROW_SHIFT_MIN,    1 + LIMIT_ROW_SHIFT_MAX    - model.row_qty));
    }
    
    /**
 @function update_row()
 @description Changes the number of rows in the model and marks the view dirty.
 @since v0.1.0.
 @param {Real} _value Number of rows in the new grid.
 @self {struct.grid}
     */
    
    // update_row (Change number of rows) [3.2h]
    
    static update_row = function(_value)
    {
        guard_alive();
        
        model.row_qty = clamp(_value, LIMIT_ROW_QTY_MIN, LIMIT_ROW_QTY_MAX);
        clamp_shifts();
        model.is_dirty = true;
    }
    
    /**
 @function update_column()
 @description Changes the number of columns in the model and marks the view dirty.
 @since v0.1.0.
 @param {Real} _value Number of columns in the new grid.
 @self {struct.grid}
     */
    
    // update_column (Change number of columns) [3.2i]
    
    static update_column = function(_value)
    {
        guard_alive();
        
        model.column_qty = clamp(_value, LIMIT_COLUMN_QTY_MIN, LIMIT_COLUMN_QTY_MAX);
        clamp_shifts();
        model.is_dirty = true;
    }
    
    /**
 @function zoom()
 @description Zooms model in/out while preserving the grid's total on-screen size and marks the view dirty.
 Zooming out halves the scale and doubles the quantities; zooming in does the reverse.
 Does nothing if the result would break a scale or quantity limit.
 @since v0.1.0.
 @param {Bool} [_zoom_direction] True to zoom in, false to zoom out.
 @self {struct.grid}
     */
    
    // zoom (Zoom in/out preserving on-screen size) [3.2j]
    
    static zoom = function(_zoom_direction = true)
    {
        guard_alive();
        
        var _new_x_scale;
        var _new_y_scale;
        var _new_col;
        var _new_row;
        
        if (_zoom_direction)
        {
            // Zooming in: double the scale, halve the quantities.
            
            _new_x_scale = model.x_scale * 2;
            _new_y_scale = model.y_scale * 2;
            _new_col     = ceil(model.column_qty / 2);
            _new_row     = ceil(model.row_qty    / 2);
        }
        else
        {
            // Zooming out: halve the scale, double the quantities.
            
            _new_x_scale = model.x_scale / 2;
            _new_y_scale = model.y_scale / 2;
            _new_col     = model.column_qty * 2;
            _new_row     = model.row_qty    * 2;
        }
        
        // Only apply if the new state respects every absolute limit.
        
        if (_new_x_scale >= LIMIT_X_SCALE_MIN && _new_x_scale <= LIMIT_X_SCALE_MAX &&
            _new_y_scale >= LIMIT_Y_SCALE_MIN && _new_y_scale <= LIMIT_Y_SCALE_MAX &&
            _new_col     >= LIMIT_COLUMN_QTY_MIN && _new_col <= LIMIT_COLUMN_QTY_MAX &&
            _new_row     >= LIMIT_ROW_QTY_MIN    && _new_row <= LIMIT_ROW_QTY_MAX)
        {
            model.x_scale    = _new_x_scale;
            model.y_scale    = _new_y_scale;
            model.column_qty = _new_col;
            model.row_qty    = _new_row;
        }
        
        // Re-clamp shifts against the (possibly changed) quantities, then mark view dirty.
        
        clamp_shifts();
        model.is_dirty = true;
    }
    
    /**
 @function set_coords()
 @description Highlights the row/column labels under a given point. Clears the highlight when the point is off the grid.
 @since v0.1.0.
 @param {Real} [_x] X coordinate to test (mouse pointer by default).
 @param {Real} [_y] Y coordinate to test (mouse pointer by default).
 @self {struct.grid}
     */
    
    // set_coords (Highlight labels under a given point) [3.2k]
    
    static set_coords = function(_x = mouse_x, _y = mouse_y)
    {
        guard_alive();
        sync_view();
        
        var _inside   = point_in_rectangle(_x, _y, view.grid_x1, view.grid_y1, view.grid_x2, view.grid_y2);
        // Labels are indexed by on-screen position, so request the raw (unshifted) indices.

        var _select_x = _inside ? get_x(_x, false) : -1;
        var _select_y = _inside ? get_y(_y, false) : -1;
        
        // Grab each label struct into a local and write through it, instead of a chained
        // array[_i].field = ... write.
        
        for (var _i = 0; _i < array_length(view.row_labels); ++_i)
        {
            var _row_label = view.row_labels[_i];
            _row_label.colour = (_i == _select_y) ? view.text_selection_colour : view.text_colour;
        }
        
        for (var _i = 0; _i < array_length(view.column_labels); ++_i)
        {
            var _column_label = view.column_labels[_i];
            _column_label.colour = (_i == _select_x) ? view.text_selection_colour : view.text_colour;
        }
    }
    
    /**
 @function set_cursor()
 @description Sets the mouse pointer graphic depending on whether the given point is over the grid.
 @since v0.1.0.
 @param {Real} [_x] X coordinate to check (mouse pointer by default).
 @param {Real} [_y] Y coordinate to check (mouse pointer by default).
 @self {struct.grid}
     */
    
    // set_cursor (Pointer graphic while over the grid) [3.2l]
    
    static set_cursor = function(_x = mouse_x, _y = mouse_y)
    {
        guard_alive();
        sync_view();

        if (point_in_rectangle(_x, _y, view.grid_x1, view.grid_y1, view.grid_x2, view.grid_y2))
        {
            if (window_get_cursor() != cr_handpoint) then cache_cursor = window_get_cursor();

            window_set_cursor(cr_handpoint);
        }
        else
        {
            window_set_cursor(cache_cursor);
        }
    }

    /**
 @function rotate_tile()
 @description Rotates the tile at integer cell coordinates (_x, _y) by 90 degrees in the given direction and marks the view dirty.
 @param {Real} _x Integer column coordinate of the target cell.
 @param {Real} _y Integer row coordinate of the target cell.
 @param {Real} [_direction] Rotation step in degrees (TILE_ROTATE_CW or TILE_ROTATE_CCW).
 @self {struct.grid}
     */

    // rotate_tile (Rotate tile at cell coordinates by 90 degrees) [3.2m]

    static rotate_tile = function(_x, _y, _direction = TILE_ROTATE_CW)
    {
        guard_alive();

        if (is_undefined(model.tile_data)) then return;

        var _col = floor(_x);
        var _row = floor(_y);

        if (_row < 0 || _row >= array_length(model.tile_data)) then return;
        if (_col < 0 || _col >= array_length(model.tile_data[_row])) then return;

        var _tile = model.tile_data[_row][_col];
		
        _tile.angle = (((_tile.angle + _direction) mod 360) + 360) mod 360;
        model.is_dirty = true;
    }

    /**
 @function delete_tile()
 @description Deletes the tile at integer cell coordinates (_x, _y) by setting its x and y scale to 0, so it draws nothing, and marks the view dirty.
 The tile struct stays in tile_data, so its sprite, index, angle and alpha are preserved. Set x_scale and y_scale back to 1 to restore it.
 @param {Real} _x Integer column coordinate of the target cell.
 @param {Real} _y Integer row coordinate of the target cell.
 @self {struct.grid}
     */

    // delete_tile (Delete tile at cell coordinates by zeroing its scale) [3.2n]

    static delete_tile = function(_x, _y)
    {
        guard_alive();

        if (is_undefined(model.tile_data)) then return;

        var _col = floor(_x);
        var _row = floor(_y);

        if (_row < 0 || _row >= array_length(model.tile_data)) then return;
        if (_col < 0 || _col >= array_length(model.tile_data[_row])) then return;

        var _tile = model.tile_data[_row][_col];

        _tile.x_scale = 0;
        _tile.y_scale = 0;
        model.is_dirty = true;
    }
    
    /**
 @function flip_tile()
 @description Flips the tile at integer cell coordinates (_x, _y) by negating its x or y scale, and marks the view dirty.
 Calling it again with the same direction flips the tile back.
 The direction is relative to the screen, not the sprite: GameMaker scales first and rotates second, so on a tile
 rotated 90 or 270 degrees a negative x scale would mirror top-bottom on screen. The scale axis is swapped for those
 angles so TILE_FLIP_HORIZONTAL always mirrors left-right. The angle is left unchanged, so rotate_tile() still turns the
 tile the same visual way after a flip. Deleted tiles (scale 0) are ignored, and the sign of their scale is preserved.
 Assumes tile angles are multiples of 90, as produced by rotate_tile().
 @param {Real} _x Integer column coordinate of the target cell.
 @param {Real} _y Integer row coordinate of the target cell.
 @param {Real} [_direction] TILE_FLIP_HORIZONTAL (default) or TILE_FLIP_VERTICAL.
 @self {struct.grid}
     */

    // flip_tile (Flip tile at cell coordinates by negating its scale) [3.2o]

    static flip_tile = function(_x, _y, _direction = TILE_FLIP_HORIZONTAL)
    {
        guard_alive();

        if (is_undefined(model.tile_data)) then return;

        var _col = floor(_x);
        var _row = floor(_y);

        if (_row < 0 || _row >= array_length(model.tile_data)) then return;
        if (_col < 0 || _col >= array_length(model.tile_data[_row])) then return;

        var _tile    = model.tile_data[_row][_col];
        var _x_scale = _tile[$ "x_scale"] ?? 1;
        var _y_scale = _tile[$ "y_scale"] ?? 1;

        if (_x_scale == 0 || _y_scale == 0) then return; // Deleted tile, nothing to flip.

        // Decide which local axis to negate. Rotation is applied after scale, so on a quarter-turned tile
        // (90 or 270) the sprite's local x axis points up/down on screen and the axes trade places.
        // mod keeps the sign of the dividend in GML, so normalise before comparing.

        var _flip_local_x = (_direction == TILE_FLIP_HORIZONTAL);

        if ((((_tile.angle mod 180) + 180) mod 180) == 90) then _flip_local_x = !_flip_local_x;

        if (_flip_local_x)
        {
            _tile.x_scale = -_x_scale;
            _tile.y_scale = _y_scale; // Writes the default back so both fields exist.
        }
        else
        {
            _tile.x_scale = _x_scale;
            _tile.y_scale = -_y_scale;
        }

        model.is_dirty = true;
    }

    // 3.3 Lifecycle & Event Methods [3.3]
    
    /**
 @function step
 @description Executes example grid functionality: wheel zoom, arrow key shifting, label highlight and cursor.
     */
    
    // step (Frame update logic) [3.3a]
    
    static step = function()
    {
        // Guard alive [3.3a.1]
        
        guard_alive();
        
        // Zoom input [3.3a.2]

        if (mouse_wheel_down()) then zoom(true);
        if (mouse_wheel_up())   then zoom(false);
        
        // Shift input [3.3a.3]
        
        if (keyboard_check_pressed(vk_left))  then shift_x(-1);
        if (keyboard_check_pressed(vk_right)) then shift_x(1);
        if (keyboard_check_pressed(vk_up))    then shift_y(-1);
        if (keyboard_check_pressed(vk_down))  then shift_y(1);
        
        // Selection & cursor update (after any rebuild above, so highlights are never a frame stale) [3.3a.4]
        
        sync_view();
		
        set_coords(mouse_x, mouse_y);
        set_cursor(mouse_x, mouse_y);
		
		if mouse_check_button_released(mb_left)
		{
			flip_tile(get_x(), get_y(), TILE_FLIP_HORIZONTAL);
		}
		
		if mouse_check_button_released(mb_right)
		{
			rotate_tile(get_x(), get_y(), TILE_ROTATE_CCW);
		}
	}

    // draw (State preservation & rendering) [3.3b]

    /**
 @function draw
 @description Syncs view if needed and draws the precomputed tiles, the labels and the grid lines.
     */
    
    static draw = function()
    {
        // Guard destroyed check [3.3b.1]
        
        if (is_destroyed) return;  // Prevents error if called mid deletion.

        sync_view();
        
        // Draw tiles (uses stored per-tile scale) [3.3b.2]
        
        var _tile_count = array_length(view.tile_positions);
        
        for (var _i = 0; _i < _tile_count; ++_i)
        {
            var _tile = view.tile_positions[_i];
            
            draw_sprite_ext
            (
                _tile.sprite, _tile.index,
                _tile.x, _tile.y,
                _tile.x_scale, _tile.y_scale, _tile.angle, c_white, _tile.alpha
            );
        }
        
        // Store current draw values [3.3b.3]
        
        var _old_colour = draw_get_colour();
        var _old_font   = draw_get_font();
        var _old_halign = draw_get_halign();
        var _old_valign = draw_get_valign();

        draw_set_font(view.font);
        draw_set_halign(fa_left);
        draw_set_valign(fa_top);
        
        // Draw row labels [3.3b.4]
        
        for (var _i = 0; _i < array_length(view.row_labels); ++_i)
        {
            var _row_label = view.row_labels[_i];
            
            draw_set_colour(_row_label.colour);
            draw_text(_row_label.x, _row_label.y, _row_label.text);
        }

        // Draw column labels [3.3b.5]

        for (var _i = 0; _i < array_length(view.column_labels); ++_i)
        {
            var _column_label = view.column_labels[_i];
            
            draw_set_colour(_column_label.colour);
            draw_text(_column_label.x, _column_label.y, _column_label.text);
        }
        
        // Restore previous draw values [3.3b.6]
        
        draw_set_colour(_old_colour);
        draw_set_font(_old_font);
        draw_set_halign(_old_halign);
        draw_set_valign(_old_valign);

        // Submit vertex buffer lines [3.3b.7]
        
        vertex_submit(view.vbuff, pr_linelist, -1);
    }
    
    // destroy (Resource cleanup & self-unlinking) [3.3c]
    
    /**
 @function destroy
 @description Removes this grid from the global list, frees GPU resources, restores the cursor, and wipes all instance data.
     */
    
    static destroy = function() 
    {
        // Already destroyed check [3.3c.1]
        
        if is_destroyed == true return; // Safe no-op.

        // Unlink from global list [3.3c.2]
        
        var _index = array_get_index(global.grid_list, self);

        if (_index != -1) then array_delete(global.grid_list, _index, 1);

        // Free vertex buffer [3.3c.3]
        
        if (!is_undefined(view) && view.vbuff != -1)
        {
            vertex_delete_buffer(view.vbuff);
            view.vbuff = -1;
        }
        
        // Restore cursor [3.3c.4]
        
        window_set_cursor(cache_cursor); // Don't leave the hand pointer behind if destroyed while hovering.

        // Mark destroyed & wipe data [3.3c.5]
        
        is_destroyed = true; // Set before the wipe below, since the wipe would otherwise erase it too.

        var _names = variable_struct_get_names(self);

        for (var _i = 0; _i < array_length(_names); ++_i)
        {
            var _name = _names[_i];

            if (_name == "is_destroyed") then continue;
            if (is_method(variable_struct_get(self, _name))) then continue;

            variable_struct_set(self, _name, undefined);
        }
    }

    // --- PHASE 4: INITIALIZATION FINALIZE ---
    
    // Run initial grid build [4.1]
    
    sync_view(); // Called last, after every static method it depends on is defined.
    
    // Push instance to global list [4.2]
    
    array_push(global.grid_list, self); 
}
