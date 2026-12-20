shader_type spatial;
// Fogged material for flat overlays like the road: pulled toward the camera so coarse far ground
// can't swallow them.
#define DEPTH_PULL
#include "res://scripts/fogged.gdshaderinc"
