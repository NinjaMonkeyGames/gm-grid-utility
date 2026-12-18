// =============================================================================
// GRID CONTROLLER OVERVIEW
// =============================================================================
//
// CREATE EVENT
//   0   Constants & soft limits
//       0.1 Cell size   0.2 Quantities   0.3 Shifts
//       0.4 Scale       0.5 Offset       0.6 Rotation
//       0.7 Flip
//   1   Controller initialisation
//       1.1 Singleton guard (paired with Cleanup 1.1)   1.2 Globals
//   2   Constructor setup
//       2.1 Constructor   2.2 Core variables
//       2.3 Arguments     2.4 Vertex format
//   3   Grid API
//       3.1a model            3.1b view & sync_view
//       3.2a convert_letters  3.2b guard_alive
//       3.2c get_x            3.2d get_y
//       3.2e shift_x          3.2f shift_y
//       3.2g clamp_shifts     3.2h update_row
//       3.2i update_column    3.2j zoom
//       3.2k set_coords       3.2l set_cursor
//       3.2m rotate_tile      3.2n delete_tile
//       3.2o flip_tile        3.2p set_tile_alpha
//       3.3a step             3.3b draw
//       3.3c destroy
//   4   Finalise: initial build & registration
//
// OTHER EVENTS
//   5   Step:    run each grid's step
//   6   Draw:    run each grid's draw
//   7   Cleanup: 7.1 singleton guard (ignore rejected duplicates)
//                7.2 destroy grids (reverse order)
//                7.3 free the vertex format
//                7.4 release the controller reference
// =============================================================================

// Cell size limits [0.1]

#macro LIMIT_CELL_WIDTH_MIN 8
#macro LIMIT_CELL_WIDTH_MAX 256
#macro LIMIT_CELL_HEIGHT_MIN 8
#macro LIMIT_CELL_HEIGHT_MAX 256

// Row and column quantity limits [0.2]

#macro LIMIT_ROW_QTY_MIN 1
#macro LIMIT_ROW_QTY_MAX 128
#macro LIMIT_COLUMN_QTY_MIN 1
#macro LIMIT_COLUMN_QTY_MAX 128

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

// Offset limits [0.5]
// The maximums follow the current window size, so they are read each time they are used.

#macro LIMIT_X_OFFSET_MIN 0
#macro LIMIT_X_OFFSET_MAX window_get_width()
#macro LIMIT_Y_OFFSET_MIN 0
#macro LIMIT_Y_OFFSET_MAX window_get_height()

// Tile rotation directions [0.6]

#macro TILE_ROTATE_CW  -90
#macro TILE_ROTATE_CCW  90

// Tile flip directions, as seen on screen [0.7]

#macro TILE_FLIP_HORIZONTAL 0
#macro TILE_FLIP_VERTICAL   1


// Singleton guard [1.1]
// A rejected duplicate still fires its Cleanup event, which is why Cleanup
// opens with its own guard (global.controller != id) [7.1].

if (variable_global_exists("controller") && instance_exists(global.controller))
{
    show_debug_message("A singleton pattern has been implemented for this object. Please don't call me again! RTFM");
    instance_destroy();
    exit;
}

// Globals [1.2]

global.controller   = id;           // Required by the singleton guard.
global.grid_list    = [];           // Active grid structs.
global.grid_vformat = undefined;    // Vertex format shared by all grids.

// Constructor [2.1]

/**
 @function grid
 @description Creates a 2D grid with row/column labels and optional tiles.
 @param {Real}  [_x_offset]               Horizontal draw position.
 @param {Real}  [_y_offset]               Vertical draw position.
 @param {Real}  [_cell_width]             Cell width.
 @param {Real}  [_cell_height]            Cell height.
 @param {Real}  [_row_qty]                Number of rows.
 @param {Real}  [_column_qty]             Number of columns.
 @param {Bool}  [_label_text_type_row]    Row labels: letters (true) or numbers (false).
 @param {Bool}  [_label_text_type_column] Column labels: letters (true) or numbers (false).
 @param {Real}  [_grid_colour]            Grid line colour.
 @param {Real}  [_text_colour]            Label colour.
 @param {Real}  [_text_selection_colour]  Highlighted label colour.
 @param {Real}  [_font]                   Label font.
 @param {Array} [_tile_data]              Tile structs indexed [row][column]: sprite, index, angle, alpha, and optional x_scale, y_scale (default 1).
 @returns {Struct.grid}
 */

function grid
(
    _x_offset = 1921, _y_offset = 32,
    _cell_width = 256, _cell_height = 256,
    _row_qty = 4, _column_qty = 6,
    _label_text_type_row = false, _label_text_type_column = true,
    _grid_colour = c_lime, _text_colour = c_white, _text_selection_colour = c_red,
    _font = fnt_grid,
    _tile_data = undefined
)
constructor
{
	validate("grid", 
			[_x_offset, 
			_y_offset, 
			_cell_width, 
			_cell_height, 
			_row_qty, 
			_column_qty, 
			_label_text_type_row, 
			_label_text_type_column, 
			_grid_colour, 
			_text_colour, 
			_text_selection_colour, 
			_font, 
			_tile_data]);
    
	// Core variables [2.2]

    is_destroyed               = false;
    label_text_grid_gap_column = 6;
    label_text_grid_gap_row    = 12;
    cache_cursor               = window_get_cursor();

    // Arguments [2.3]

    x_offset               = _x_offset;
    y_offset               = _y_offset;
    cell_width             = _cell_width;
    cell_height            = _cell_height;
    row_qty                = _row_qty;
    column_qty             = _column_qty;
    label_text_type_row    = _label_text_type_row;
    label_text_type_column = _label_text_type_column;
    grid_colour            = _grid_colour;
    text_colour            = _text_colour;
    text_selection_colour  = _text_selection_colour;
    font                   = _font;
    tile_data              = _tile_data;

    // Shared vertex format [2.4]

    if (is_undefined(global.grid_vformat))
    {
        vertex_format_begin();
        vertex_format_add_position();
        vertex_format_add_colour();

        global.grid_vformat = vertex_format_end();
    }

    // Model: grid state [3.1a]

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

    // View: layout & rendering data [3.1b]

    view =
    {
        vbuff                 : -1,
        row_labels            : [],
        column_labels         : [],
        tile_positions        : [],    // Cached draw data for visible tiles.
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

    // guard_alive [3.2b]

    /**
 @function guard_alive()
 @description Throws if this grid has been destroyed.
     */
    static guard_alive = function()
    {
        if (is_destroyed) then throw "GRID INSTANCE HAS BEEN DESTROYED";
    };

    // sync_view [3.1b]

    /**
 @function sync_view()
 @description Rebuilds labels, grid lines and tile draw data if the model is dirty.
     */
    static sync_view = function()
    {
        guard_alive();

        if (!model.is_dirty) then return;

        // Reset previous build

        view.row_labels     = [];
        view.column_labels  = [];
        view.tile_positions = [];

        if (view.vbuff != -1)
        {
            vertex_delete_buffer(view.vbuff);
            view.vbuff = -1;
        }

        // Font & scaled bounds

        var _old_font = draw_get_font();
        draw_set_font(view.font);

        var _cell_w = model.cell_width  * model.x_scale;
        var _cell_h = model.cell_height * model.y_scale;

        view.grid_x1 = model.x_offset;
        view.grid_y1 = model.y_offset;
        view.grid_x2 = model.x_offset + (model.column_qty * _cell_w);
        view.grid_y2 = model.y_offset + (model.row_qty    * _cell_h);

        // Row labels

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

        // Column labels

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

        draw_set_font(_old_font);

        // Grid lines

        view.vbuff = vertex_create_buffer();
        vertex_begin(view.vbuff, global.grid_vformat);

        for (var _row = 0; _row <= model.row_qty; ++_row)
        {
            var _y = model.y_offset + (_row * _cell_h);

            vertex_position(view.vbuff, view.grid_x1, _y); vertex_colour(view.vbuff, view.grid_colour, 1);
            vertex_position(view.vbuff, view.grid_x2, _y); vertex_colour(view.vbuff, view.grid_colour, 1);
        }

        for (var _column = 0; _column <= model.column_qty; ++_column)
        {
            var _x = model.x_offset + (_column * _cell_w);

            vertex_position(view.vbuff, _x, view.grid_y1); vertex_colour(view.vbuff, view.grid_colour, 1);
            vertex_position(view.vbuff, _x, view.grid_y2); vertex_colour(view.vbuff, view.grid_colour, 1);
        }

        vertex_end(view.vbuff);
        vertex_freeze(view.vbuff);

        // Tile draw data

        if (!is_undefined(model.tile_data))
        {
            var _tile_data_row_qty = array_length(model.tile_data);

            for (var _row = 0; _row < model.row_qty; ++_row)
            {
                var _tile_row = _row + model.y_shift;

                if (_tile_row >= _tile_data_row_qty) then break;

                // Rows may differ in length.
                var _tile_data_column_qty = array_length(model.tile_data[_tile_row]);

                for (var _column = 0; _column < model.column_qty; ++_column)
                {
                    var _tile_column = _column + model.x_shift;

                    if (_tile_column >= _tile_data_column_qty) then break;

                    var _tile   = model.tile_data[_tile_row][_tile_column];
                    var _sprite = _tile.sprite;
                    var _angle  = _tile.angle;

                    // Tile scale multiplies grid scale (0 = deleted, negative = flipped).
                    var _tile_x_scale = model.x_scale * (_tile[$ "x_scale"] ?? 1);
                    var _tile_y_scale = model.y_scale * (_tile[$ "y_scale"] ?? 1);

                    // Sprite corners relative to origin
                    var _dx0 = -sprite_get_xoffset(_sprite) * _tile_x_scale;
                    var _dx1 = _dx0 + sprite_get_width(_sprite)  * _tile_x_scale;
                    var _dy0 = -sprite_get_yoffset(_sprite) * _tile_y_scale;
                    var _dy1 = _dy0 + sprite_get_height(_sprite) * _tile_y_scale;

                    var _cos = dcos(_angle);
                    var _sin = dsin(_angle);

                    // Avoid float error on right angles.
                    if (_angle mod 90 == 0)
                    {
                        _cos = round(_cos);
                        _sin = round(_sin);
                    }

                    // Top-left of the rotated bounding box
                    var _min_x = min(_dx0 * _cos, _dx1 * _cos) + min(_dy0 * _sin, _dy1 * _sin);
                    var _min_y = min(-_dx0 * _sin, -_dx1 * _sin) + min(_dy0 * _cos, _dy1 * _cos);

                    // Align that corner to the cell's top-left.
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

    // convert_letters [3.2a]

    /**
 @function convert_letters
 @description Converts a number to a spreadsheet-style label (0 = A, 25 = Z, 26 = AA).
 @param {Real} _number Number to convert.
 @returns {String}
     */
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

    // get_x [3.2c]

    /**
 @function get_x()
 @description Gets the column at an X coordinate, clamped to the visible columns.
 @param {Real} [_x] X coordinate (default: mouse).
 @param {Bool} [_shifted] Include x_shift (default: true).
 @returns {Real}
     */
    static get_x = function(_x = mouse_x, _shifted = true)
    {
        guard_alive();

        var _column = clamp(floor((_x - model.x_offset) / (model.cell_width * model.x_scale)), 0, floor(model.column_qty) - 1);

        return _shifted ? _column + model.x_shift : _column;
    }

    // get_y [3.2d]

    /**
 @function get_y()
 @description Gets the row at a Y coordinate, clamped to the visible rows.
 @param {Real} [_y] Y coordinate (default: mouse).
 @param {Bool} [_shifted] Include y_shift (default: true).
 @returns {Real}
     */
    static get_y = function(_y = mouse_y, _shifted = true)
    {
        guard_alive();

        var _row = clamp(floor((_y - model.y_offset) / (model.cell_height * model.y_scale)), 0, floor(model.row_qty) - 1);

        return _shifted ? _row + model.y_shift : _row;
    }

    // shift_x [3.2e]

    /**
 @function shift_x()
 @description Shifts columns (negative = left).
 @param {Real} _value Amount to shift.
     */
    static shift_x = function(_value)
    {
        guard_alive();

        model.x_shift += _value;
        clamp_shifts();
        model.is_dirty = true;
    }

    // shift_y [3.2f]

    /**
 @function shift_y()
 @description Shifts rows (negative = up).
 @param {Real} _value Amount to shift.
     */
    static shift_y = function(_value)
    {
        guard_alive();

        model.y_shift += _value;
        clamp_shifts();
        model.is_dirty = true;
    }

    // clamp_shifts [3.2g]

    /**
 @function clamp_shifts()
 @description Keeps both shifts within limits for the current quantities.
     */
    static clamp_shifts = function()
    {
        // max() stops the upper bound dropping below the lower bound.
        model.x_shift = clamp(model.x_shift, LIMIT_COLUMN_SHIFT_MIN, max(LIMIT_COLUMN_SHIFT_MIN, 1 + LIMIT_COLUMN_SHIFT_MAX - model.column_qty));
        model.y_shift = clamp(model.y_shift, LIMIT_ROW_SHIFT_MIN,    max(LIMIT_ROW_SHIFT_MIN,    1 + LIMIT_ROW_SHIFT_MAX    - model.row_qty));
    }

    // update_row [3.2h]

    /**
 @function update_row()
 @description Sets the number of rows.
 @param {Real} _value Row quantity.
     */
    static update_row = function(_value)
    {
        guard_alive();

        model.row_qty = clamp(_value, LIMIT_ROW_QTY_MIN, LIMIT_ROW_QTY_MAX);
        clamp_shifts();
        model.is_dirty = true;
    }

    // update_column [3.2i]

    /**
 @function update_column()
 @description Sets the number of columns.
 @param {Real} _value Column quantity.
     */
    static update_column = function(_value)
    {
        guard_alive();

        model.column_qty = clamp(_value, LIMIT_COLUMN_QTY_MIN, LIMIT_COLUMN_QTY_MAX);
        clamp_shifts();
        model.is_dirty = true;
    }

    // zoom [3.2j]

    /**
 @function zoom()
 @description Doubles or halves the scale, adjusting quantities to keep roughly the same screen size.
 Ignored if any limit would be broken.
 @param {Bool} [_zoom_direction] True = in (default), false = out.
     */
    static zoom = function(_zoom_direction = true)
    {
        guard_alive();

        var _factor      = _zoom_direction ? 2 : 0.5;
        var _new_x_scale = model.x_scale * _factor;
        var _new_y_scale = model.y_scale * _factor;
        var _new_col     = ceil(model.column_qty / _factor);
        var _new_row     = ceil(model.row_qty    / _factor);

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

        clamp_shifts();
        model.is_dirty = true;
    }

    // set_coords [3.2k]

    /**
 @function set_coords()
 @description Highlights the labels for the cell under a point.
 @param {Real} [_x] X coordinate (default: mouse).
 @param {Real} [_y] Y coordinate (default: mouse).
     */
    static set_coords = function(_x = mouse_x, _y = mouse_y)
    {
        guard_alive();
        sync_view();

        var _inside = point_in_rectangle(_x, _y, view.grid_x1, view.grid_y1, view.grid_x2, view.grid_y2);

        // Labels use on-screen (unshifted) indices.
        var _select_x = _inside ? get_x(_x, false) : -1;
        var _select_y = _inside ? get_y(_y, false) : -1;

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

    // set_cursor [3.2l]

    /**
 @function set_cursor()
 @description Shows the hand pointer while a point is over the grid.
 @param {Real} [_x] X coordinate (default: mouse).
 @param {Real} [_y] Y coordinate (default: mouse).
     */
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

    // rotate_tile [3.2m]

    /**
 @function rotate_tile()
 @description Rotates a tile by 90 degrees.
 @param {Real} _x Column.
 @param {Real} _y Row.
 @param {Real} [_direction] TILE_ROTATE_CW (default) or TILE_ROTATE_CCW.
     */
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

    // delete_tile [3.2n]

    /**
 @function delete_tile()
 @description Hides a tile by zeroing its scale. Its other data is kept.
 @param {Real} _x Column.
 @param {Real} _y Row.
     */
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

    // flip_tile [3.2o]

    /**
 @function flip_tile()
 @description Mirrors a tile on screen. Call again to undo.
 @param {Real} _x Column.
 @param {Real} _y Row.
 @param {Real} [_direction] TILE_FLIP_HORIZONTAL (default) or TILE_FLIP_VERTICAL.
     */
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

        if (_x_scale == 0 || _y_scale == 0) then return; // Deleted tile.

        // Scale applies before rotation, so quarter turns swap the axes.

        var _flip_local_x = (_direction == TILE_FLIP_HORIZONTAL);

        if ((((_tile.angle mod 180) + 180) mod 180) == 90) then _flip_local_x = !_flip_local_x;

        _tile.x_scale = _flip_local_x ? -_x_scale : _x_scale;
        _tile.y_scale = _flip_local_x ? _y_scale : -_y_scale;
        model.is_dirty = true;
    }

    // set_tile_alpha [3.2p]

    /**
 @function set_tile_alpha()
 @description Sets a tile's transparency.
 @param {Real} _x Column.
 @param {Real} _y Row.
 @param {Real} _alpha 0 (transparent) to 1 (opaque).
     */
    static set_tile_alpha = function(_x, _y, _alpha)
    {
        guard_alive();

        if (is_undefined(model.tile_data)) then return;

        var _col = floor(_x);
        var _row = floor(_y);

        if (_row < 0 || _row >= array_length(model.tile_data)) then return;
        if (_col < 0 || _col >= array_length(model.tile_data[_row])) then return;

        var _tile = model.tile_data[_row][_col];

        _tile.alpha = clamp(_alpha, 0, 1);
        model.is_dirty = true;
    }

    // step [3.3a]

    /**
 @function step
 @description Example input: wheel zoom, arrow key shift, left click flip, right click rotate.
     */
    static step = function()
    {
        guard_alive();

        if (mouse_wheel_down()) then zoom(true);
        if (mouse_wheel_up())   then zoom(false);

        if (keyboard_check_pressed(vk_left))  then shift_x(-1);
        if (keyboard_check_pressed(vk_right)) then shift_x(1);
        if (keyboard_check_pressed(vk_up))    then shift_y(-1);
        if (keyboard_check_pressed(vk_down))  then shift_y(1);

        // Sync first so highlights are never a frame behind.
        sync_view();
        set_coords(mouse_x, mouse_y);
        set_cursor(mouse_x, mouse_y);

        if (mouse_check_button_released(mb_left))
        {
            set_tile_alpha(get_x(), get_y(), 0.5);
        }
    }

    // draw [3.3b]

    /**
 @function draw
 @description Draws tiles, labels and grid lines.
     */
    static draw = function()
    {
        if (is_destroyed) then return;

        sync_view();

        // Tiles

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

        // Labels (draw settings are saved and restored)

        var _old_colour = draw_get_colour();
        var _old_font   = draw_get_font();
        var _old_halign = draw_get_halign();
        var _old_valign = draw_get_valign();

        draw_set_font(view.font);
        draw_set_halign(fa_left);
        draw_set_valign(fa_top);

        for (var _i = 0; _i < array_length(view.row_labels); ++_i)
        {
            var _row_label = view.row_labels[_i];

            draw_set_colour(_row_label.colour);
            draw_text(_row_label.x, _row_label.y, _row_label.text);
        }

        for (var _i = 0; _i < array_length(view.column_labels); ++_i)
        {
            var _column_label = view.column_labels[_i];

            draw_set_colour(_column_label.colour);
            draw_text(_column_label.x, _column_label.y, _column_label.text);
        }

        draw_set_colour(_old_colour);
        draw_set_font(_old_font);
        draw_set_halign(_old_halign);
        draw_set_valign(_old_valign);

        // Grid lines

        vertex_submit(view.vbuff, pr_linelist, -1);
    }

    // destroy [3.3c]

    /**
 @function destroy
 @description Unregisters the grid, frees its buffer, restores the cursor and clears its data.
     */
    static destroy = function()
    {
        if (is_destroyed) then return;

        var _index = array_get_index(global.grid_list, self);

        if (_index != -1) then array_delete(global.grid_list, _index, 1);

        if (!is_undefined(view) && view.vbuff != -1)
        {
            vertex_delete_buffer(view.vbuff);
            view.vbuff = -1;
        }

        window_set_cursor(cache_cursor);

        is_destroyed = true;

        var _names = variable_struct_get_names(self);

        for (var _i = 0; _i < array_length(_names); ++_i)
        {
            var _name = _names[_i];

            if (_name == "is_destroyed") then continue;
            if (is_method(variable_struct_get(self, _name))) then continue;

            variable_struct_set(self, _name, undefined);
        }
    }

    // Finalise [4]

    sync_view(); // Must follow all static method definitions.

    array_push(global.grid_list, self);
}