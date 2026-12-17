// =============================================================================
// GRID CONTROLLER: CLEANUP EVENT [Phase 7]
// =============================================================================
// 1. Singleton guard (ignore rejected duplicates).
// 2. Destroy grids (reverse order).
// 3. Free the shared vertex format.
// 4. Release the controller reference.
// =============================================================================

// [1] SINGLETON GUARD //

/**
 * @description A rejected duplicate also triggers Cleanup. It must not
 * tear down the original controller's grids.
 */
if (global.controller != id) then exit; // [1.1]


// [2] DESTROY GRIDS //

/**
 * @description destroy() removes each grid from global.grid_list, so the
 * list is walked backwards.
 */
for (var _i = array_length(global.grid_list) - 1; _i >= 0; --_i) // [2.1]
{
    global.grid_list[_i].destroy();
}

global.grid_list = []; // [2.2]


// [3] FREE VERTEX FORMAT //

if (!is_undefined(global.grid_vformat)) // [3.1]
{
    vertex_format_delete(global.grid_vformat);
    global.grid_vformat = undefined;
}


// [4] RELEASE CONTROLLER //

global.controller = noone; // [4.1]