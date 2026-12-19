shader_type spatial;
// v0.0.22 flora: grass blades and flowers (open, two-sided, normals point up).
render_mode world_vertex_coords, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;
#define TWO_SIDED
#include "res://scripts/flight/flora.gdshaderinc"
