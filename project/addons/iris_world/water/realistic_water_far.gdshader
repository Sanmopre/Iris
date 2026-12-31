// Rivers, lakes and reservoirs far from the camera: opaque, under the haze (see the include).
shader_type spatial;
render_mode world_vertex_coords, cull_disabled;

#define FAR_WATER
#include "res://addons/iris_world/water/realistic_water.gdshaderinc"
