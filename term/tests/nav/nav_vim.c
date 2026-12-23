/* vimnav.c, with one thing put right that the C! has right too: when a search moved
 * the cursor in visual mode, the selection stayed behind until the next motion,
 * and y copied other text, or crashed. */
#include <wchar.h>
#include "../../../st.h"
static void ref_next(int dir);
#define search_next ref_next
#include "../../../vimnav.c"
#undef search_next
void ref_update(void) { if (vimnav_is_visual()) vimnav_update_selection(); }
static void ref_next(int dir) { search_next(dir); ref_update(); }
