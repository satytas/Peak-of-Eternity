shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Required by Zylann's VoxelMesherTransvoxel for seamless zero-crack LOD transitions
uniform int u_transition_mask;

// Preview studio overrides (0.0 in live game)
uniform float u_preview_no_fog = 0.0;
uniform float u_slope_heatmap = 0.0;
uniform float u_mix_lines = 0.0;
uniform int u_trans_count = 0;
uniform float u_trans_z[16];
uniform float u_trans_kind[16];
uniform float u_trans_smooth[16];
uniform float u_biome_map_on = 0.0;
uniform vec4 u_biome_bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform sampler2D u_biome_map : filter_linear, repeat_disable;
// Per-stage snow coverage amount (0.0 = bare, 1.0 = heavy full snowpack) for Stage I, II, III, IV
uniform vec4 u_stage_snow = vec4(0.0, 0.0, 0.55, 0.60);

// Live global atmosphere & stage uniforms (automatically shared across all instanced VoxelLodTerrain chunks!)
global uniform vec3 g_world_origin;
global uniform vec3 g_cam_pos;
global uniform vec2 g_cam_right;
global uniform float g_side_fog_strength;
global uniform float g_side_fog_start_angle;
global uniform vec4 g_fog_color;
global uniform float g_fog_density;
global uniform float g_render_distance;
global uniform float g_vista_distance;
global uniform float g_horizon_fade_start;
global uniform float g_approach_fog;
global uniform float g_fog_wall_near;
global uniform float g_fog_wall_far;
global uniform float g_fog_enabled;
global uniform vec4 g_sky_top_color;
global uniform float g_sky_curve;
global uniform vec4 g_mist_lit_color;
global uniform vec4 g_mist_shadow_color;
global uniform float g_cloud_top;
global uniform float g_above_cloud_fog;
global uniform float g_night_mix;
global uniform float g_stage2_y;
global uniform float g_stage3_y;
global uniform float g_stage4_y;
global uniform float g_terrain_tex_enabled;
global uniform float g_poly_faceting;
global uniform int g_tex_rand_mask;
global uniform float g_terrain_debug_mode;

uniform sampler2D u_detail_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D u_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;

// Real CC0 1K PBR surface maps (controlled live by g_terrain_tex_enabled / U toggle)
uniform sampler2D u_cliff_col : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_cliff_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_cliff_rgh : filter_linear_mipmap, repeat_enable;
uniform sampler2D u_snow_col : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_snow_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_snow_rgh : filter_linear_mipmap, repeat_enable;
uniform sampler2D u_dirt_col : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_dirt_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_grass_col : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_grass_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_ice_col : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_ice_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_pbr_enabled = 0.0;

varying vec3 v_world_pos;
varying vec3 v_world_norm;

float get_transvoxel_secondary_factor(int idata) {
	int cell_border_mask = (idata >> 0) & 63;
	int vertex_border_mask = (idata >> 8) & 63;
	int m = u_transition_mask & cell_border_mask;
	float t = float(m != 0);
	t *= float((vertex_border_mask & ~u_transition_mask) == 0);
	return t;
}

vec3 get_transvoxel_position(vec3 vertex_pos, vec4 fdata) {
	int idata = floatBitsToInt(fdata.a);
	float secondary_factor = get_transvoxel_secondary_factor(idata);
	vec3 secondary_position = fdata.xyz;
	vec3 pos = mix(vertex_pos, secondary_position, secondary_factor);

	int itransition = (idata >> 16) & 0xff;
	float transition_cull = float(itransition == 0 || (itransition & u_transition_mask) != 0);
	pos *= transition_cull;
	return pos;
}

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fog_hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 41.7);
	return fract(p.x * p.y);
}

float fog_noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(fog_hash21(i), fog_hash21(i + vec2(1.0, 0.0)), u.x),
		mix(fog_hash21(i + vec2(0.0, 1.0)), fog_hash21(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

// 3-octave rotated FBM for crisp organic biome edge breakup (no circles or splatters)
float s1_fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.54;
	v += fog_noise2d(p) * amp;
	p = vec2(p.x * 1.62 - p.y * 1.22, p.x * 1.22 + p.y * 1.62) + vec2(17.3, -11.9);
	amp *= 0.50;
	v += fog_noise2d(p) * amp;
	p = vec2(p.x * 1.62 - p.y * 1.22, p.x * 1.22 + p.y * 1.62) + vec2(-9.7, 23.1);
	amp *= 0.50;
	v += fog_noise2d(p) * amp;
	return v / 0.945;
}

// Shared precision-safe sweeping Stage I -> II treeline border (1:1 identical across GLSL, GDScript & terrain!)
// Smoothly sweeps ~22%..52% into lower Stage II valleys with broad wrapping S-curved arms & ZERO hollow bare holes
float stage1_treeline_limit(vec2 xz, float stage2_y, float stage3_y) {
	float s2_span = max(200.0, stage3_y - stage2_y);
	float ux = xz.x + sin(xz.y * 0.00105 + 1.1) * 380.0 + cos(xz.x * 0.00085 - 0.7) * 190.0;
	float uz = xz.y + cos(xz.x * 0.00100 - 0.6) * 260.0 + sin(xz.y * 0.00095 + 1.4) * 140.0;
	float w1 = sin(ux * 0.0022 + uz * 0.0007 + 0.6) * 0.5 + 0.5;
	float w2 = cos(ux * 0.0044 - uz * 0.0018 + 2.0) * 0.5 + 0.5;
	float w3 = sin(ux * 0.0088 + uz * 0.0042 - 1.3) * 0.5 + 0.5;
	float blend = w1 * 0.56 + w2 * 0.30 + w3 * 0.14;
	float wave_t = smoothstep(0.14, 0.86, blend);
	return stage2_y + mix(s2_span * 0.22, s2_span * 0.52, wave_t);
}

// Deeply meandering Stage II -> III and Stage III -> IV biome borders (matches voxel_mountain_gen.gd 1:1!)
float stage_border_warp(vec2 xz, float phase, float amp) {
	float wx = xz.x + sin(xz.y * 0.0016 + phase) * 340.0 + cos(xz.x * 0.0013 - phase * 0.7) * 220.0;
	float wz = xz.y + cos(xz.x * 0.0015 - phase * 0.5) * 340.0 + sin(xz.y * 0.0014 + phase * 1.1) * 190.0;
	float w1 = sin(wx * 0.0024 + wz * 0.0015 + phase);
	float w2 = cos(wx * 0.0048 - wz * 0.0036 + phase * 1.7);
	float w3 = sin(wx * 0.0095 + wz * 0.0072 - phase * 0.9);
	return (w1 * 0.54 + w2 * 0.30 + w3 * 0.16) * amp;
}

// Shared deterministic Stage I winding alpine dirt trails (returns vec2(trail_weight, rut_weight))
vec2 stage1_trail_metrics(vec3 wp, float stage2_y) {
	float elev_mask = (1.0 - smoothstep(stage2_y - 10.0, stage2_y + 14.0, wp.y)) * smoothstep(-32.0, -8.0, wp.y);
	if (elev_mask <= 0.001) {
		return vec2(0.0);
	}
	float main_cx = -4.0
		+ sin(wp.z * 0.0042 + 0.35) * 44.0
		+ sin(wp.z * 0.0108 - 1.15) * 19.0
		+ cos(wp.z * 0.0021 + 0.80) * 28.0;
	float main_w = 4.6 + sin(wp.z * 0.017 + 0.6) * 0.85;
	float d_main = abs(wp.x - main_cx) / main_w;

	float west_cx = -165.0
		+ sin(wp.z * 0.0051 - 0.90) * 52.0
		+ cos(wp.z * 0.0124 + 1.40) * 18.0;
	float d_west = abs(wp.x - west_cx) / 3.8;

	float east_cx = 195.0
		+ cos(wp.z * 0.0046 + 1.25) * 48.0
		+ sin(wp.z * 0.0115 - 0.70) * 17.0;
	float d_east = abs(wp.x - east_cx) / 3.8;

	float d_min = min(d_main, min(d_west, d_east));
	if (d_min > 1.55) {
		return vec2(0.0);
	}
	float edge_jit = (fog_noise2d(wp.xz * 0.095 + vec2(2.7, -5.3)) - 0.5) * 0.28;
	float d_eff = d_min + edge_jit;
	float trail_w = (1.0 - smoothstep(0.68, 1.20, d_eff)) * elev_mask;
	float rut_band = exp(-pow((d_min - 0.44) / 0.16, 2.0)) * trail_w;
	return vec2(trail_w, rut_band);
}

vec2 stoch_hash22(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453123);
}

vec3 sample_pbr_col(sampler2D tex, vec2 uv, bool rand_on) {
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	if (!rand_on) {
		return textureGrad(tex, uv, dx, dy).rgb;
	}
	vec2 cuv = uv * 0.65;
	vec2 i = floor(cuv);
	vec2 f = fract(cuv);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float w00 = (1.0 - u.x) * (1.0 - u.y);
	float w10 = u.x * (1.0 - u.y);
	float w01 = (1.0 - u.x) * u.y;
	float w11 = u.x * u.y;
	w00 *= w00; w10 *= w10; w01 *= w01; w11 *= w11;
	float wsum = w00 + w10 + w01 + w11;
	vec3 acc = vec3(0.0);
	for (int oy = 0; oy <= 1; oy++) {
		for (int ox = 0; ox <= 1; ox++) {
			vec2 cell = i + vec2(float(ox), float(oy));
			vec2 rnd = stoch_hash22(cell);
			float ang = rnd.x * 6.2831853;
			float ca = cos(ang);
			float sa = sin(ang);
			mat2 rm = mat2(vec2(ca, -sa), vec2(sa, ca));
			vec2 uv_r = rm * uv + rnd * 3.7;
			float w = (ox == 0) ? ((oy == 0) ? w00 : w01) : ((oy == 0) ? w10 : w11);
			acc += textureGrad(tex, uv_r, rm * dx, rm * dy).rgb * w;
		}
	}
	return acc / wsum;
}

vec2 sample_pbr_nrm(sampler2D tex, vec2 uv, bool rand_on) {
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	if (!rand_on) {
		return textureGrad(tex, uv, dx, dy).rg * 2.0 - 1.0;
	}
	vec2 cuv = uv * 0.65;
	vec2 i = floor(cuv);
	vec2 f = fract(cuv);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float w00 = (1.0 - u.x) * (1.0 - u.y);
	float w10 = u.x * (1.0 - u.y);
	float w01 = (1.0 - u.x) * u.y;
	float w11 = u.x * u.y;
	w00 *= w00; w10 *= w10; w01 *= w01; w11 *= w11;
	float wsum = w00 + w10 + w01 + w11;
	vec2 acc = vec2(0.0);
	for (int oy = 0; oy <= 1; oy++) {
		for (int ox = 0; ox <= 1; ox++) {
			vec2 cell = i + vec2(float(ox), float(oy));
			vec2 rnd = stoch_hash22(cell);
			float ang = rnd.x * 6.2831853;
			float ca = cos(ang);
			float sa = sin(ang);
			mat2 rm = mat2(vec2(ca, -sa), vec2(sa, ca));
			mat2 inv_rm = mat2(vec2(ca, sa), vec2(-sa, ca));
			vec2 uv_r = rm * uv + rnd * 3.7;
			vec2 n_s = textureGrad(tex, uv_r, rm * dx, rm * dy).rg * 2.0 - 1.0;
			float w = (ox == 0) ? ((oy == 0) ? w00 : w01) : ((oy == 0) ? w10 : w11);
			acc += (inv_rm * n_s) * w;
		}
	}
	return acc / wsum;
}

vec3 triplanar_col(sampler2D tex, vec3 p, vec3 bw, float sc, bool rand_on) {
	return sample_pbr_col(tex, p.zy * sc, rand_on) * bw.x
		+ sample_pbr_col(tex, p.xz * sc, rand_on) * bw.y
		+ sample_pbr_col(tex, p.xy * sc, rand_on) * bw.z;
}

vec3 triplanar_col_dual(sampler2D tex, vec3 p, vec3 bw, float sc_near, float macro_t, bool rand_on) {
	vec3 c_near = triplanar_col(tex, p, bw, sc_near, rand_on);
	if (macro_t <= 0.01) {
		return c_near;
	}
	vec3 c_far = triplanar_col(tex, p, bw, sc_near * 0.35, rand_on);
	return mix(c_near, c_far, macro_t);
}

vec3 pbr_value_mod(vec3 c_tex, float neutral_luma, float contrast, float hue_keep) {
	float luma = dot(c_tex, vec3(0.299, 0.587, 0.114));
	float rel = clamp(1.0 + (luma - neutral_luma) * contrast, 0.52, 1.48);
	vec3 hue_norm = c_tex / max(0.08, luma);
	return mix(vec3(rel), hue_norm * rel, hue_keep);
}

vec3 triplanar_nrm_pert(sampler2D tex, vec3 p, vec3 bw, float sc, bool rand_on) {
	vec2 nx_s = sample_pbr_nrm(tex, p.zy * sc, rand_on);
	vec2 ny_s = sample_pbr_nrm(tex, p.xz * sc, rand_on);
	vec2 nz_s = sample_pbr_nrm(tex, p.xy * sc, rand_on);
	return vec3(0.0, nx_s.y, nx_s.x) * bw.x
		+ vec3(ny_s.x, 0.0, ny_s.y) * bw.y
		+ vec3(nz_s.x, nz_s.y, 0.0) * bw.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn_raw = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float wn_len = length(wn_raw);
	v_world_norm = wn_len > 1e-6 ? wn_raw / wn_len : vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec3 render_wp = v_world_pos;
	vec3 wp = u_preview_no_fog > 0.5 ? render_wp : (render_wp + g_world_origin);
	vec3 cam_to_frag = render_wp - CAMERA_POSITION_WORLD;
	float cam_dist = length(cam_to_frag);

	// Uniform circular 360° horizon cutoff matching settings.render_distance (forward = backward = sideways!)
	if (u_preview_no_fog < 0.5 && cam_dist > g_render_distance * 1.04) {
		discard;
	}

	vec3 smooth_n = normalize(v_world_norm);

	// Crisp low-poly flat-face normals tuned for Dual Surface Nets uniform facets (v0.59)
	vec3 dpdx_v = dFdx(VERTEX);
	vec3 dpdy_v = dFdy(VERTEX);
	vec3 flat_v = cross(dpdy_v, dpdx_v);
	vec3 flat_n = smooth_n;
	float raw_ndot = 1.0;
	float sliver_safe = 1.0;
	if (length(flat_v) > 1e-10) {
		flat_n = normalize((INV_VIEW_MATRIX * vec4(flat_v, 0.0)).xyz);
		float ndot = dot(flat_n, smooth_n);
		if (ndot < 0.0) {
			flat_n = -flat_n;
			ndot = -ndot;
		}
		raw_ndot = clamp(ndot, 0.0, 1.0);
		// Keep full crispness on clean Surface Nets quads & ridge crests while guarding extreme folds
		sliver_safe = smoothstep(0.45, 0.74, ndot);
		vec3 tang = flat_n - smooth_n * ndot;
		float tang_len = length(tang);
		if (tang_len > 0.47) {
			flat_n = normalize(smooth_n * 0.8827 + (tang / tang_len) * 0.47);
		}
	}

	float poly_amt = clamp(g_poly_faceting, 0.0, 1.0);
	float s1_w = 1.0 - smoothstep(g_stage2_y - 18.0, g_stage2_y + 32.0, wp.y);
	float dist_facet = u_preview_no_fog > 0.5 ? 1.0 : mix(0.50, 1.0, 1.0 - smoothstep(180.0, 360.0, cam_dist));
	float facet_blend = mix(min(0.98, poly_amt * 1.15), min(0.44, poly_amt * 0.50), s1_w) * dist_facet * sliver_safe;
	vec3 wn = normalize(mix(smooth_n, flat_n, facet_blend));

	vec3 cp = wp;
	float ny = smooth_n.y;

	float patch_n = vnoise3(cp * 0.011);
	float grain_n = vnoise3(cp * 0.048 + vec3(3.7, -2.1, 6.4));
	float strata_n = vnoise3(vec3(cp.x * 0.0065, cp.y * 0.036, cp.z * 0.0065));
	float flat_f = smoothstep(0.52, 0.78, ny);

	// Deeply winding, organic stage transitions (wider II->III color/snow blend while keeping Stage I trees locked!)
	float stage_warp_3 = stage_border_warp(cp.xz, 1.35, 210.0);
	float stage_warp_4 = stage_border_warp(cp.xz, 3.85, 240.0);
	float s3_w = smoothstep(g_stage3_y - 130.0, g_stage3_y + 155.0, cp.y + stage_warp_3);
	float s4_w = smoothstep(g_stage4_y - 75.0, g_stage4_y + 90.0, cp.y + stage_warp_4);

	// STAGE II: Authentic weathered alpine granite, dark slate-talus bands & subtle olive-lichen shelves
	float s2_talus = s1_fbm(cp.xz * 0.0085 + vec2(3.4, -5.2));
	vec3 s2_steep = vec3(0.068, 0.074, 0.088) + vec3(0.038, 0.036, 0.034) * strata_n + (grain_n - 0.5) * 0.014;
	vec3 s2_scree_warm = vec3(0.184, 0.174, 0.158) + vec3(0.032, 0.028, 0.024) * patch_n;
	vec3 s2_scree_slate = vec3(0.122, 0.128, 0.142) + vec3(0.024, 0.024, 0.026) * strata_n;
	vec3 s2_scree = mix(s2_scree_warm, s2_scree_slate, smoothstep(0.40, 0.72, s2_talus) * 0.56) + (grain_n - 0.5) * 0.015;
	if (s3_w < 0.99) {
		float lichen_n = smoothstep(0.52, 0.74, vnoise3(cp * 0.018 + vec3(8.4, -3.1, 4.9)));
		s2_scree = mix(s2_scree, vec3(0.124, 0.148, 0.102), lichen_n * 0.36 * (1.0 - s3_w));
	}

	// STAGE III: Cold frost-rimed steel-blue granite underlying alpine snowfields
	vec3 s3_steep = vec3(0.082, 0.098, 0.128) + vec3(0.034, 0.040, 0.050) * strata_n + (grain_n - 0.5) * 0.012;
	vec3 s3_scree = vec3(0.195, 0.214, 0.242) + vec3(0.032, 0.038, 0.046) * patch_n + (grain_n - 0.5) * 0.012;

	// STAGE IV: Natural monumental moonlit basalt-slate massif with fractured geological grain (no artificial horizontal stripes)
	float rock_fract = vnoise3(vec3(cp.x * 0.020, cp.y * 0.024, cp.z * 0.020) + vec3(2.1, -4.3, 1.7));
	float basalt_band = smoothstep(0.22, 0.84, strata_n * 0.62 + rock_fract * 0.38);
	vec3 s4_steep = vec3(0.058, 0.070, 0.098) + vec3(0.036, 0.044, 0.062) * basalt_band + (grain_n - 0.5) * 0.014;
	vec3 s4_scree = vec3(0.142, 0.160, 0.200) + vec3(0.042, 0.048, 0.064) * patch_n + (grain_n - 0.5) * 0.012;

	vec3 steep_rock = mix(mix(s2_steep, s3_steep, s3_w), s4_steep, s4_w);
	vec3 scree_rock = mix(mix(s2_scree, s3_scree, s3_w), s4_scree, s4_w);
	// Let darker stratified granite cliff ribs emerge clearly on medium-to-steep Stage II climbing slopes
	float rock_flat_f = mix(smoothstep(0.62, 0.87, ny), flat_f, s3_w);
	vec3 col = mix(steep_rock, scree_rock, rock_flat_f);
	float green_dom = 0.0;
	float earth_dom = 0.0;
	float trail_dom = 0.0;

	// STAGE I: Preserved v0.66 alpine meadow & winding dirt trails + long, organic Stage I -> II transition
	// (gradual green -> golden-heather -> warm brown earth -> weathered scree -> alpine granite; zero trees on stone!)
	float s2_tl_ceil = g_stage2_y + max(200.0, g_stage3_y - g_stage2_y) * 0.58 + 220.0;
	if (cp.y < s2_tl_ceil) {
		float tl_limit = stage1_treeline_limit(cp.xz, g_stage2_y, g_stage3_y);
		float fbm_edge = s1_fbm(cp.xz * 0.024 + vec2(4.1, -7.3));
		float fbm_detail = s1_fbm(cp.xz * 0.068 + vec2(-8.3, 5.9));
		float edge_jit = (fbm_edge - 0.5) * 14.0 + (fbm_detail - 0.5) * 5.0;

		// Slope-driven geological treeline: flat benches & valleys carry turf/soil higher while steep rock ribs emerge first
		float s2_ext_t = smoothstep(g_stage2_y - 16.0, g_stage2_y + 90.0, cp.y);
		float eff_y = cp.y - (ny - 0.80) * 34.0 + max(0.0, 0.84 - ny) * 180.0 * s2_ext_t;
		float above_tl = eff_y - tl_limit + edge_jit;

		float core_s1 = 1.0 - smoothstep(g_stage2_y - 58.0, g_stage2_y - 40.0, cp.y);
		float walk_slope = smoothstep(mix(0.42, 0.72, s2_ext_t), mix(0.70, 0.85, s2_ext_t), ny);
		float earth_slope = smoothstep(mix(0.28, 0.60, s2_ext_t), mix(0.62, 0.79, s2_ext_t), ny);

		// 0) Wide warm-dusty foothill patina on lower Stage II stone shelves so brown earth dissolves long and naturally into granite
		float foothill_warm = (1.0 - smoothstep(24.0, 165.0, above_tl + (fbm_edge - 0.5) * 28.0))
			* smoothstep(0.36, 0.78, ny) * (1.0 - core_s1);
		vec3 foothill_patina = mix(vec3(0.188, 0.168, 0.144), vec3(0.168, 0.162, 0.136), fbm_detail);
		col = mix(col, foothill_patina, foothill_warm * 0.58);

		// 1) Wide, rich alpine brown-earth -> dusty-tawny -> weathered-scree transition belt (trees stay locked to grass_zone!)
		float earth_zone = max(1.0 - smoothstep(8.0, 86.0, above_tl + (fbm_edge - 0.5) * 18.0), core_s1);
		float earth_w = earth_zone * earth_slope;
		vec3 humic_brown = vec3(0.145, 0.108, 0.076) + vec3(0.024, 0.019, 0.014) * patch_n;
		vec3 warm_loam = vec3(0.205, 0.158, 0.114) + vec3(0.024, 0.018, 0.013) * grain_n;
		vec3 dry_tawny = vec3(0.194, 0.162, 0.130) + vec3(0.022, 0.018, 0.015) * patch_n;
		vec3 weathered_scree = vec3(0.182, 0.172, 0.160) + vec3(0.022, 0.020, 0.016) * fbm_detail;
		float loam_var = s1_fbm(cp.xz * 0.026 + vec2(-5.2, 8.4));
		vec3 alpine_earth = mix(humic_brown, warm_loam, smoothstep(0.26, 0.76, loam_var));
		float tawny_t = smoothstep(2.0, 44.0, above_tl) * (1.0 - core_s1 * 0.90);
		float scree_edge = smoothstep(28.0, 82.0, above_tl) * (1.0 - core_s1 * 0.92);
		alpine_earth = mix(alpine_earth, dry_tawny, tawny_t * 0.62);
		alpine_earth = mix(alpine_earth, weathered_scree, scree_edge * 0.78);
		col = mix(col, alpine_earth, earth_w * 0.94);

		// 2) Stage I Alpine Meadow (preserved v0.66 palette + long gradual subalpine olive/russet fade into brown earth)
		// Extends generously past the outermost treeline trees (above_tl <= -10) so every tree sits inside lush greenery!
		float grass_zone = max(1.0 - smoothstep(-10.0, 24.0, above_tl + (fbm_edge - 0.5) * 9.0), core_s1);
		float grass_w = grass_zone * walk_slope;
		if (grass_w > 0.005) {
			float spot_gold = smoothstep(0.42, 0.80, fog_noise2d(cp.xz * 0.014 + vec2(4.2, -7.1)));
			float spot_lime = smoothstep(0.32, 0.74, fog_noise2d(cp.xz * 0.018 + vec2(-9.5, 3.8)));
			float spot_russet = smoothstep(0.56, 0.86, fog_noise2d(cp.xz * 0.022 + vec2(11.3, 12.6)));
			float spot_sage = smoothstep(0.30, 0.74, fog_noise2d(cp.xz * 0.015 + vec2(-2.1, -13.4)));

			vec3 deep_spruce = vec3(0.046, 0.116, 0.062);
			vec3 alpine_sage = vec3(0.080, 0.152, 0.112);
			vec3 mountain_moss = vec3(0.094, 0.168, 0.068);
			vec3 frosted_sedge = vec3(0.178, 0.204, 0.126);
			vec3 alpine_heather = vec3(0.164, 0.116, 0.090);

			vec3 meadow_col = mix(deep_spruce, alpine_sage, spot_sage * 0.70);
			meadow_col = mix(meadow_col, mountain_moss, spot_lime * 0.66);
			meadow_col = mix(meadow_col, frosted_sedge, spot_gold * 0.68);
			meadow_col = mix(meadow_col, alpine_heather, spot_russet * 0.52);
			meadow_col = meadow_col * 0.94 + (grain_n - 0.5) * 0.016;

			// Gradual subalpine shift toward olive-sedge & warm russet-heather across the upper treeline belt
			float subalpine_t = smoothstep(-48.0, 14.0, above_tl) * (1.0 - core_s1);
			vec3 subalpine_turf = mix(frosted_sedge * 0.88, alpine_heather, 0.36 + 0.44 * fbm_detail);
			meadow_col = mix(meadow_col, subalpine_turf, subalpine_t * 0.72);

			// Soft organic pine-duff & warm forest earth clearings (FBM-feathered so edges stay natural)
			float clearing_n = s1_fbm(cp.xz * 0.017 + vec2(-11.4, 8.9));
			float clearing_w = smoothstep(0.62, 0.82, clearing_n) * core_s1;
			vec3 duff_earth = mix(humic_brown, warm_loam, 0.35);
			meadow_col = mix(meadow_col, duff_earth, clearing_w * 0.78);

			col = mix(col, meadow_col, grass_w);
			green_dom = grass_w * (1.0 - clearing_w * 0.80) * (1.0 - subalpine_t * 0.55);
			earth_dom = max(earth_w * (1.0 - grass_w), max(clearing_w * grass_w, grass_w * subalpine_t * 0.55));
		} else {
			earth_dom = earth_w;
		}

		// 3) Winding Stage I alpine dirt road / packed gravel expedition trail
		vec2 tr_m = stage1_trail_metrics(cp, g_stage2_y);
		float trail_w = tr_m.x * earth_slope;
		if (trail_w > 0.005) {
			float gravel_n = fog_noise2d(cp.xz * 0.36 + vec2(6.1, -3.4));
			vec3 trail_base = mix(vec3(0.215, 0.168, 0.122), vec3(0.278, 0.228, 0.172), gravel_n * 0.65 + patch_n * 0.35);
			// Subtle compacted wheel-track grooves along the trail
			trail_base = mix(trail_base, vec3(0.155, 0.116, 0.082), tr_m.y * 0.42);
			col = mix(col, trail_base, trail_w * 0.92);
			green_dom *= (1.0 - trail_w * 0.95);
			earth_dom = max(earth_dom, trail_w);
			trail_dom = trail_w;
		}
	}

	// Per-Stage Physically Consistent Alpine Snowpack (driven by u_stage_snow.x/y/z/w for Stage I–IV)
	// Default vec4(0.0, 0.0, 0.55, 0.85) preserves bare Stage I–II, gradual Stage III snow, and cohesive Stage IV peak snow!
	float s1_snow_band = 1.0 - smoothstep(g_stage2_y - 30.0, g_stage2_y + 60.0, cp.y);
	float s2_snow_band = (1.0 - s1_snow_band) * (1.0 - s3_w);
	float s3_snow_band = s3_w * (1.0 - s4_w);
	float s4_snow_band = s4_w;
	float stage_snow_amt = clamp(
		s1_snow_band * u_stage_snow.x
		+ s2_snow_band * u_stage_snow.y
		+ s3_snow_band * u_stage_snow.z
		+ s4_snow_band * u_stage_snow.w,
		0.0,
		1.0
	);

	float snow_mix = 0.0;
	float ice_w = 0.0;
	if (stage_snow_amt > 0.004) {
		// Consistent prevailing alpine wind direction across the entire mountain:
		// Leeward sheltered slopes accumulate steeper snow; windward faces scour cleanly to rock
		vec2 wind_dir = normalize(vec2(-0.72, 0.69));
		float wind_aspect = dot(smooth_n.xz, wind_dir);

		// Fine crisp rock-fracture micro-ledges ONLY (NO low-frequency circular scour blotches!)
		float cliff_fbm = s1_fbm(vec2(cp.x * 0.072 + cp.z * 0.042, cp.y * 0.115));
		float cliff_micro = (strata_n - 0.5) * 0.022 + (cliff_fbm - 0.5) * 0.032;
		float true_ny = mix(ny, smooth_n.y, 0.55);
		float snow_ny = true_ny + wind_aspect * 0.058 + cliff_micro;

		// Smoothly map stage_snow_amt (0..1) to slope retention threshold:
		// low (0.15) = only flattest pockets, mid (0.55) = alpine benches/basins, high (0.85+) = steep faces & ridges
		float ny_lo_base = mix(0.975, 0.38, pow(stage_snow_amt, 0.85));
		// Gentle natural upward snow buildup within Stage III when Stage III snow is partial
		float s3_prog = clamp((cp.y - g_stage3_y) / max(1.0, g_stage4_y - g_stage3_y), 0.0, 1.0);
		float s3_ramp_shift = s3_snow_band * (1.0 - smoothstep(0.75, 0.98, u_stage_snow.z)) * mix(0.065, -0.045, s3_prog);
		float ny_lo = clamp(ny_lo_base + s3_ramp_shift, 0.25, 0.985);
		float ny_hi = min(1.0, ny_lo + 0.065);

		float snow_hold = smoothstep(ny_lo, ny_hi, snow_ny);
		float snow_density = smoothstep(0.0, 0.12, stage_snow_amt);
		// Natural entry fade into Stage III when Stage II is bare and Stage III is snowy
		float s3_entry_fade = 1.0;
		if (u_stage_snow.y < 0.02 && u_stage_snow.z > 0.02) {
			float entry_s3 = smoothstep(g_stage3_y + 20.0, g_stage3_y + 280.0, cp.y + stage_warp_3);
			s3_entry_fade = mix(1.0, entry_s3, s3_snow_band * (1.0 - smoothstep(0.78, 0.98, u_stage_snow.z)));
		}
		snow_mix = clamp(snow_hold * snow_density * s3_entry_fade, 0.0, 1.0);

		// Sculpted alpine snow albedo: cool sky-blue shadow tint + crisp sunlit white + subtle wind-packed sastrugi ripples
		float drift_n = s1_fbm(cp.xz * 0.014 + vec2(cp.y * 0.008, -cp.y * 0.006));
		float sastrugi_n = s1_fbm(cp.xz * 0.056 + vec2(cp.y * 0.015, 0.0));
		float drift_t = smoothstep(0.20, 0.82, drift_n * 0.72 + sastrugi_n * 0.28);
		vec3 s3_snow_col = mix(vec3(0.66, 0.75, 0.86), vec3(0.84, 0.89, 0.94), drift_t) + (grain_n - 0.5) * 0.012;
		vec3 s4_snow_col = mix(vec3(0.64, 0.74, 0.87), vec3(0.83, 0.88, 0.95), drift_t) + (grain_n - 0.5) * 0.011;
		vec3 snow_col = mix(s3_snow_col, s4_snow_col, s4_w);

		// Crisp fine frost tucked strictly into horizontal micro-ledges right next to the snowline
		float frost_lo = max(0.32, ny_lo - 0.14);
		float frost_hi = max(frost_lo + 0.08, ny_lo);
		float frost_dust = smoothstep(frost_lo, frost_hi, snow_ny) * (1.0 - snow_mix) * snow_density * s3_entry_fade * smoothstep(0.56, 0.80, cliff_fbm);
		col = mix(col, mix(col, snow_col, 0.38), frost_dust * mix(0.32, 0.44, s4_w));
		col = mix(col, snow_col, snow_mix);

		// Subtle directional wind-glazed glacial blue-ice sheen along steep snowy chutes
		float glac_streak = s1_fbm(vec2((cp.x * 0.72 + cp.z * 0.69) * 0.016, (cp.z * 0.72 - cp.x * 0.69) * 0.006 + cp.y * 0.012));
		float ice_slope_w = smoothstep(0.56, 0.64, true_ny) * (1.0 - smoothstep(0.68, 0.78, true_ny));
		float ice_wind_w = smoothstep(0.25, -0.35, wind_aspect);
		float ice_alt_w = smoothstep(g_stage3_y + 220.0, g_stage4_y + 120.0, cp.y + stage_warp_4 * 0.5);
		ice_w = smoothstep(0.58, 0.78, glac_streak) * snow_density * s3_entry_fade * ice_slope_w * ice_wind_w * mix(0.25, 0.82, ice_alt_w) * smoothstep(0.35, 0.80, stage_snow_amt);
		if (ice_w > 0.01) {
			vec3 view_dir_ws = normalize(CAMERA_POSITION_WORLD - render_wp);
			float fresnel = pow(1.0 - clamp(dot(wn, view_dir_ws), 0.0, 1.0), 2.4);
			vec3 ice_s3 = mix(vec3(0.54, 0.73, 0.88), vec3(0.76, 0.88, 0.96), fresnel * 0.38 + drift_n * 0.24);
			vec3 ice_s4 = mix(vec3(0.42, 0.62, 0.82), vec3(0.68, 0.83, 0.94), fresnel * 0.40 + drift_n * 0.22);
			col = mix(col, mix(ice_s3, ice_s4, s4_w), ice_w * mix(0.26, 0.32, s4_w));
		}
	}

	// Soft natural overhang / cave ceiling granite shading
	float overhang_w = 1.0 - smoothstep(-0.32, 0.06, ny);
	if (overhang_w > 0.01) {
		vec3 cave_rock = mix(vec3(0.064, 0.074, 0.094), vec3(0.046, 0.056, 0.080), s4_w) + grain_n * 0.008;
		col = mix(col, cave_rock, overhang_w * 0.70);
	}

	// Tactile surface detail (CC0 PBR triplanar textures when u_pbr_enabled & g_terrain_tex_enabled are ON)
	float tex_on = clamp(g_terrain_tex_enabled, 0.0, 1.0);
	float s1_ground = clamp(max(green_dom, earth_dom), 0.0, 1.0);
	float close_clean = mix(smoothstep(2.0, 8.5, cam_dist), smoothstep(0.5, 2.4, cam_dist), s1_ground);
	float dist_atten = close_clean * mix(0.14, mix(0.52, 0.88, s1_ground), 1.0 - smoothstep(26.0, 195.0, cam_dist)) * tex_on;
	float surface_pat = 0.5;
	float pbr_rough_override = -1.0;
	if (u_pbr_enabled > 0.5 && tex_on > 0.01) {
		// Dual-scale near->macro sampling stays continuous all the way to the horizon (ZERO disappearing ring!)
		float macro_t = smoothstep(90.0, 260.0, cam_dist);
		float vista_str = mix(1.0, 0.58, smoothstep(240.0, 760.0, cam_dist)) * tex_on;
		float nrm_fade = (1.0 - smoothstep(75.0, 320.0, cam_dist)) * tex_on;
		vec3 bw = pow(abs(wn), vec3(6.0));
		bw /= max(0.001, bw.x + bw.y + bw.z);

		float w_snow = snow_mix;
		float w_ice = ice_w;
		float w_grass = green_dom * (1.0 - snow_mix);
		float w_dirt = clamp(max(earth_dom, trail_dom) * (1.0 - green_dom * 0.85) * (1.0 - snow_mix), 0.0, 1.0);
		float w_rock = clamp(1.0 - clamp(w_snow + w_ice + w_grass + w_dirt, 0.0, 1.0), 0.0, 1.0);

		vec3 nrm_acc = vec3(0.0);
		float rgh_acc = 0.0;
		float rgh_w = 0.0;

		if (w_rock > 0.02) {
			bool r_cliff = (g_tex_rand_mask & 1) != 0;
			vec3 c_rock = triplanar_col_dual(u_cliff_col, wp, bw, 0.070, macro_t, r_cliff);
			col = mix(col, col * pbr_value_mod(c_rock, 0.42, 0.92 * vista_str, 0.14), w_rock * 0.88 * tex_on);
			rgh_acc += triplanar_col_dual(u_cliff_rgh, wp, bw, 0.070, macro_t, r_cliff).r * w_rock;
			rgh_w += w_rock;
			if (nrm_fade > 0.01) {
				nrm_acc += triplanar_nrm_pert(u_cliff_nrm, wp, bw, 0.070, r_cliff) * (0.34 * nrm_fade * w_rock);
			}
		}
		if (w_grass > 0.02) {
			bool r_grass = (g_tex_rand_mask & 16) != 0;
			vec3 c_grass = triplanar_col_dual(u_grass_col, wp, bw, 0.15, macro_t, r_grass);
			col = mix(col, col * pbr_value_mod(c_grass, 0.36, 0.85 * vista_str, 0.22), w_grass * 0.82 * tex_on);
			rgh_acc += 0.90 * w_grass;
			rgh_w += w_grass;
			if (nrm_fade > 0.01) {
				nrm_acc += triplanar_nrm_pert(u_grass_nrm, wp, bw, 0.15, r_grass) * (0.26 * nrm_fade * w_grass);
			}
		}
		if (w_dirt > 0.02) {
			bool r_dirt = (g_tex_rand_mask & 8) != 0;
			vec3 c_dirt = triplanar_col_dual(u_dirt_col, wp, bw, 0.17, macro_t, r_dirt);
			col = mix(col, col * pbr_value_mod(c_dirt, 0.38, 0.90 * vista_str, 0.24), w_dirt * 0.84 * tex_on);
			rgh_acc += 0.92 * w_dirt;
			rgh_w += w_dirt;
			if (nrm_fade > 0.01) {
				nrm_acc += triplanar_nrm_pert(u_dirt_nrm, wp, bw, 0.17, r_dirt) * (0.32 * nrm_fade * w_dirt);
			}
		}
		if (w_snow > 0.02) {
			bool r_snow = (g_tex_rand_mask & 4) != 0;
			vec3 c_snow = triplanar_col_dual(u_snow_col, wp, bw, 0.095, macro_t, r_snow);
			col = mix(col, col * pbr_value_mod(c_snow, 0.72, 0.65 * vista_str, 0.06), w_snow * 0.78 * tex_on);
			rgh_acc += triplanar_col_dual(u_snow_rgh, wp, bw, 0.095, macro_t, r_snow).r * w_snow;
			rgh_w += w_snow;
			if (nrm_fade > 0.01) {
				nrm_acc += triplanar_nrm_pert(u_snow_nrm, wp, bw, 0.095, r_snow) * (0.22 * nrm_fade * w_snow);
			}
		}
		if (w_ice > 0.02) {
			bool r_ice = (g_tex_rand_mask & 32) != 0;
			vec3 c_ice = triplanar_col_dual(u_ice_col, wp, bw, 0.12, macro_t, r_ice);
			col = mix(col, col * pbr_value_mod(c_ice, 0.56, 0.85 * vista_str, 0.25), w_ice * 0.84 * tex_on);
			rgh_acc += 0.28 * w_ice;
			rgh_w += w_ice;
			if (nrm_fade > 0.01) {
				nrm_acc += triplanar_nrm_pert(u_ice_nrm, wp, bw, 0.12, r_ice) * (0.30 * nrm_fade * w_ice);
			}
		}
		if (dot(nrm_acc, nrm_acc) > 1e-6) {
			wn = normalize(wn + nrm_acc);
		}
		if (rgh_w > 0.02) {
			pbr_rough_override = clamp(mix(0.86, rgh_acc / rgh_w, tex_on), 0.22, 0.98);
		}
	} else if (dist_atten > 0.01 && ice_w < 0.45) {
		vec3 bw = pow(abs(wn), vec3(6.0));
		bw /= max(0.001, bw.x + bw.y + bw.z);
		float det_uv_scale = mix(0.11, 0.22, s1_ground);
		vec3 det_x = texture(u_detail_tex, wp.zy * det_uv_scale).rgb;
		vec3 det_y = texture(u_detail_tex, wp.xz * det_uv_scale).rgb;
		vec3 det_z = texture(u_detail_tex, wp.xy * det_uv_scale).rgb;
		vec3 det = det_x * bw.x + det_y * bw.y + det_z * bw.z;

		float rock_w = clamp((1.0 - flat_f) * (1.0 - s1_ground * 0.75), 0.0, 1.0);
		surface_pat = mix(det.g, det.r, green_dom);
		surface_pat = mix(surface_pat, det.g, trail_dom * 0.85);
		surface_pat = mix(surface_pat, det.b, rock_w * 0.82);
		float grain_str = mix(0.24, mix(0.34, 0.44, max(earth_dom, trail_dom)), s1_ground);
		float shade_mod = 1.0 + (surface_pat - 0.5) * grain_str * dist_atten * (1.0 - snow_mix * 0.76);
		col *= shade_mod;

		// Subtle triplanar micro-rock normal relief on close-range Stage II-IV bare rock & scree
		float bare_rock_bump = (1.0 - s1_ground) * (1.0 - snow_mix) * (1.0 - smoothstep(28.0, 96.0, cam_dist)) * close_clean * tex_on;
		if (bare_rock_bump > 0.01) {
			vec2 nx_s = texture(u_normal_tex, wp.zy * 0.13).rg * 2.0 - 1.0;
			vec2 ny_s = texture(u_normal_tex, wp.xz * 0.13).rg * 2.0 - 1.0;
			vec2 nz_s = texture(u_normal_tex, wp.xy * 0.13).rg * 2.0 - 1.0;
			vec3 rock_n_pert = vec3(0.0, nx_s.y, nx_s.x) * bw.x + vec3(ny_s.x, 0.0, ny_s.y) * bw.y + vec3(nz_s.x, nz_s.y, 0.0) * bw.z;
			wn = normalize(wn + rock_n_pert * (0.14 * bare_rock_bump));
		}
	}

	// Wind-carved directional snow sastrugi ripples across Stage III-IV snowfields (tactile windswept light catch!)
	if (snow_mix > 0.12 && tex_on > 0.05) {
		float sas_fade = snow_mix * (1.0 - smoothstep(42.0, 165.0, cam_dist)) * smoothstep(2.0, 7.5, cam_dist) * tex_on;
		if (sas_fade > 0.01) {
			vec2 w_dir = normalize(vec2(-0.72, 0.69));
			vec2 w_perp = vec2(-w_dir.y, w_dir.x);
			float u_w = dot(wp.xz, w_dir);
			float v_w = dot(wp.xz, w_perp);
			float sas_wave = cos(v_w * 0.42 + sin(u_w * 0.10) * 2.4) * 0.64 + cos(v_w * 0.88 - u_w * 0.16) * 0.36;
			wn = normalize(wn + vec3(w_perp.x * sas_wave, 0.0, w_perp.y * sas_wave) * (0.058 * sas_fade));
		}
	}

	// Terrain Lab walkability slope heatmap overlay (0 = off in game)
	if (u_slope_heatmap > 0.5) {
		vec3 col_walk = vec3(0.22, 0.74, 0.36);
		vec3 col_scramble = vec3(0.86, 0.62, 0.18);
		vec3 col_cliff = vec3(0.80, 0.22, 0.22);
		vec3 heat = mix(col_cliff, col_scramble, smoothstep(0.38, 0.50, ny));
		heat = mix(heat, col_walk, smoothstep(0.64, 0.74, ny));
		col = mix(col, heat, 0.62);
	}

	// F4 Terrain Diagnostic Inspector overlay (0 = off, 1 = Kink/Fold, 2 = Slope/Overhang, 3 = Chunk/LOD Seams, 4 = Smooth Normals)
	int dbg_mode = int(round(g_terrain_debug_mode));
	vec3 dbg_emit = vec3(0.0);
	if (dbg_mode > 0) {
		// Subtle 2.25m LOD-0 voxel cell grid lines so single-voxel aliasing is immediately visible
		vec3 v_frac = abs(fract(wp / 2.25 + 0.5) - 0.5);
		float v_line = 1.0 - smoothstep(0.025, 0.065, min(min(v_frac.x, v_frac.y), v_frac.z));
		float v_fade = 1.0 - smoothstep(45.0, 140.0, cam_dist);
		float v_grid = v_line * v_fade;
		vec3 dbg_col = col;

		if (dbg_mode == 1) {
			// Mode 1: Normal Kink & Fold Detector (angle between mesh triangle & smooth SDF normal)
			float kink_deg = degrees(acos(clamp(raw_ndot, 0.0, 1.0)));
			vec3 c_clean = vec3(0.14, 0.72, 0.34);
			vec3 c_ridge = vec3(0.95, 0.84, 0.16);
			vec3 c_kink  = vec3(0.96, 0.24, 0.12);
			vec3 c_fold  = vec3(1.00, 0.06, 0.92);
			dbg_col = mix(c_clean, c_ridge, smoothstep(8.0, 18.0, kink_deg));
			dbg_col = mix(dbg_col, c_kink,  smoothstep(18.0, 32.0, kink_deg));
			dbg_col = mix(dbg_col, c_fold,  smoothstep(32.0, 44.0, kink_deg));
			dbg_col = mix(dbg_col, vec3(0.05, 0.07, 0.10), v_grid * 0.42);
		} else if (dbg_mode == 2) {
			// Mode 2: Slope & Overhang Fold Map (highlights pinched overhang lips in bright cyan/magenta)
			vec3 c_walk  = vec3(0.16, 0.74, 0.36);
			vec3 c_scram = vec3(0.92, 0.78, 0.18);
			vec3 c_cliff = vec3(0.94, 0.38, 0.12);
			vec3 c_vert  = vec3(0.10, 0.88, 0.98);
			vec3 c_over  = vec3(1.00, 0.08, 0.82);
			dbg_col = mix(c_over,  c_vert,  smoothstep(-0.14, -0.02, ny));
			dbg_col = mix(dbg_col, c_cliff, smoothstep(0.08,  0.18,  ny));
			dbg_col = mix(dbg_col, c_scram, smoothstep(0.40,  0.50,  ny));
			dbg_col = mix(dbg_col, c_walk,  smoothstep(0.62,  0.70,  ny));
			dbg_col = mix(dbg_col, vec3(0.04, 0.06, 0.08), v_grid * 0.36);
		} else if (dbg_mode == 3) {
			// Mode 3: Chunk & LOD Seam Map (36m LOD0 chunks + 72m LOD1 borders)
			vec3 chk = floor(wp / 36.0);
			float ch_h = hash31(chk + vec3(17.3, 41.7, 83.1));
			float ch_h2 = hash31(chk * 1.7 + vec3(5.1, 29.4, 11.9));
			vec3 chk_tint = vec3(0.28 + 0.56 * ch_h, 0.30 + 0.52 * ch_h2, 0.34 + 0.54 * fract(ch_h + ch_h2));
			vec3 c36_f = abs(fract(wp / 36.0 + 0.5) - 0.5);
			float b36 = 1.0 - smoothstep(0.006, 0.018, min(min(c36_f.x, c36_f.y), c36_f.z));
			vec3 c72_f = abs(fract(wp / 72.0 + 0.5) - 0.5);
			float b72 = 1.0 - smoothstep(0.004, 0.012, min(min(c72_f.x, c72_f.y), c72_f.z));
			dbg_col = mix(chk_tint, vec3(0.08, 0.10, 0.12), v_grid * 0.28);
			dbg_col = mix(dbg_col, vec3(1.0, 0.94, 0.15), b36 * 0.92);
			dbg_col = mix(dbg_col, vec3(0.08, 0.96, 1.0), b72 * 0.95);
		} else {
			// Mode 4: Smooth Normal RGB + Voxel Grid
			dbg_col = smooth_n * 0.5 + 0.5;
			dbg_col = mix(dbg_col, vec3(0.04, 0.05, 0.08), v_grid * 0.40);
		}

		col = dbg_col;
		dbg_emit = dbg_col * 0.44;
	}

	// Terrain Lab visual transition lines & 2D biome patch circles (0 = off in live game)
	// Hierarchy: Stage-to-Stage borders = clear warm gold with subtle dark edge (reads on rock & snow);
	// Intra-stage preset splits = thinner, softer dashed coral (+ soft blend ribbon when Smooth is ON);
	// Per-zone 2D biome patches = crisp subtle cyan-teal contour circles where biomes meet!
	if (u_mix_lines > 0.5) {
		if (u_biome_map_on > 0.5) {
			vec2 bm_uv = (wp.xz - u_biome_bounds.xy) / max(vec2(1.0), u_biome_bounds.zw);
			if (bm_uv.x >= 0.0 && bm_uv.x <= 1.0 && bm_uv.y >= 0.0 && bm_uv.y <= 1.0) {
				vec4 bm = texture(u_biome_map, bm_uv);
				if (bm.a > 0.96) {
					float fw_b = max(0.0040, fwidth(bm.r) * 1.85);
					float d_iso = abs(bm.r - bm.g);
					if (bm.b < 0.96) {
						d_iso = min(d_iso, abs(bm.r - bm.b));
					}
					float ring_core = 1.0 - smoothstep(fw_b * 0.55, fw_b * 1.35, d_iso);
					float ring_halo = 1.0 - smoothstep(fw_b * 1.35, fw_b * 2.25, d_iso);
					if (ring_halo > 0.001) {
						col = mix(col, vec3(0.10, 0.03, 0.04), ring_halo * 0.44);
					}
					if (ring_core > 0.001) {
						vec3 c_bio = vec3(0.98, 0.28, 0.34);
						col = mix(col, c_bio, ring_core * 0.92);
						dbg_emit += c_bio * ring_core * 0.36;
					}
				}
			}
		}

		float fw_z = max(2.2, fwidth(wp.z) * 2.4);
		float preset_line_w = 0.0;
		float preset_smooth_w = 0.0;
		float stage_core_w = 0.0;
		float stage_halo_w = 0.0;
		int t_cnt = clamp(u_trans_count, 0, 16);
		for (int ti = 0; ti < 16; ti++) {
			if (ti >= t_cnt) {
				break;
			}
			float dz = abs(wp.z - u_trans_z[ti]);
			if (u_trans_kind[ti] < 1.5) {
				// Subtle thin dashed coral/red preset split line inside a stage
				float lw = 1.0 - smoothstep(fw_z * 0.32, fw_z * 0.78, dz);
				if (lw > 0.001) {
					float dash = smoothstep(0.32, 0.44, fract(wp.x / max(28.0, fw_z * 10.0)));
					preset_line_w = max(preset_line_w, lw * (0.28 + 0.72 * dash));
				}
				if (u_trans_smooth[ti] > 0.5) {
					float sw_band = (1.0 - smoothstep(fw_z * 0.9, fw_z * 9.5, dz)) * 0.22;
					preset_smooth_w = max(preset_smooth_w, sw_band);
				}
			} else {
				// Clean noticeable solid warm-gold stage boundary (with soft dark edge for crisp snow contrast)
				float core = 1.0 - smoothstep(fw_z * 0.62, fw_z * 1.25, dz);
				float halo = 1.0 - smoothstep(fw_z * 1.25, fw_z * 2.05, dz);
				stage_core_w = max(stage_core_w, core);
				stage_halo_w = max(stage_halo_w, halo);
			}
		}
		if (preset_smooth_w > 0.001) {
			vec3 c_sub_s = vec3(0.92, 0.36, 0.40);
			col = mix(col, c_sub_s, preset_smooth_w);
		}
		if (preset_line_w > 0.001) {
			vec3 c_sub = vec3(0.92, 0.32, 0.36);
			col = mix(col, c_sub, preset_line_w * 0.58);
			dbg_emit += c_sub * preset_line_w * 0.22;
		}
		if (stage_halo_w > 0.001) {
			float edge_only = clamp(stage_halo_w - stage_core_w, 0.0, 1.0);
			col = mix(col, vec3(0.06, 0.07, 0.10), edge_only * 0.55);
		}
		if (stage_core_w > 0.001) {
			vec3 c_stg = vec3(0.98, 0.74, 0.24);
			col = mix(col, c_stg, stage_core_w * 0.88);
			dbg_emit += c_stg * stage_core_w * 0.42;
		}
	}

	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
	EMISSION = dbg_emit;
	float base_rough = pbr_rough_override >= 0.0 ? pbr_rough_override : clamp(mix(0.90, 0.82, snow_mix) + (0.5 - surface_pat) * 0.08 * dist_atten, 0.72, 0.98);
	ROUGHNESS = dbg_mode > 0 ? 0.92 : (pbr_rough_override >= 0.0 ? base_rough : mix(base_rough, mix(0.38, 0.44, s4_w), ice_w));
	METALLIC = dbg_mode > 0 ? 0.0 : mix(0.01, 0.04, ice_w);
	SPECULAR = dbg_mode > 0 ? 0.05 : mix(mix(0.20, 0.12, green_dom), 0.40, ice_w);

	// Skip atmospheric fog inside the isolated Terrain Lab 3D preview viewport
	if (u_preview_no_fog > 0.5) {
		FOG = vec4(0.0);
	} else {
		vec2 frag_to_cam_xz = cam_to_frag.xz;
		float horiz_len = length(frag_to_cam_xz);
		float abs_sin_angle = horiz_len > 0.01 ? abs(dot(frag_to_cam_xz, g_cam_right)) / horiz_len : 0.0;
		float angle_weight = smoothstep(g_side_fog_start_angle, 0.94, abs_sin_angle);
		float dist_fade = smoothstep(24.0, 96.0, cam_dist) * smoothstep(18.0, 72.0, horiz_len);
		float side_boost = angle_weight * angle_weight * dist_fade * g_side_fog_strength;

		float eff_depth = cam_dist * (1.0 + side_boost * 1.05);
		float base_fog = 1.0 - exp(-g_fog_density * g_fog_density * eff_depth * eff_depth);

		float approach_w = clamp(g_approach_fog, 0.0, 1.0);
		float mist_tex = 0.5;
		if (approach_w > 0.005) {
			float wisp_a = fog_noise2d(wp.xz * 0.0085 + vec2(TIME * 0.028, -TIME * 0.014));
			float wisp_b = fog_noise2d(vec2(wp.x * 0.018 - TIME * 0.036, wp.y * 0.022 + wp.z * 0.011));
			mist_tex = wisp_a * 0.62 + wisp_b * 0.38;
		}
		float fog_start_frac = mix(g_horizon_fade_start, 0.46, clamp(approach_w * 1.10, 0.0, 0.80));
		float default_start = g_render_distance * fog_start_frac;
		float default_end = g_render_distance * 0.94;
		float wall_blend = clamp(approach_w * 1.15, 0.0, 0.85);
		float fog_start_dist = mix(default_start, min(default_start, g_fog_wall_near), wall_blend) + (mist_tex - 0.5) * 44.0 * approach_w;
		float fog_end_dist = mix(default_end, min(default_end, g_fog_wall_far), wall_blend);
		fog_start_dist = min(fog_start_dist, fog_end_dist - 12.0);
		float ramp_raw = smoothstep(fog_start_dist, fog_end_dist, cam_dist + side_boost * 85.0);
		float horizon_fog = pow(ramp_raw, 1.35) * clamp(g_fog_enabled, 0.0, 1.0);

		float below_cloud_veil = g_above_cloud_fog * (1.0 - smoothstep(g_cloud_top - 65.0, g_cloud_top - 4.0, wp.y));
		float final_fog = clamp(max(max(base_fog, horizon_fog), below_cloud_veil), 0.0, 1.0);

		vec3 view_dir = normalize(cam_to_frag);
		float sky_t = 0.0;
		if (view_dir.y > 0.0) {
			float v_ang = acos(clamp(view_dir.y, 0.0, 1.0));
			sky_t = clamp(1.0 - pow(v_ang / 1.5707963, 1.0 / max(0.02, g_sky_curve)), 0.0, 1.0);
		}
		vec3 sky_match_col = mix(g_fog_color.rgb, g_sky_top_color.rgb, sky_t);

		vec3 mist_col = mix(g_mist_shadow_color.rgb, g_mist_lit_color.rgb, clamp(mist_tex * 1.10 - 0.05, 0.0, 1.0));
		vec3 base_fog_col = mix(g_fog_color.rgb, mist_col, clamp(approach_w * 0.24, 0.0, 0.24));
		base_fog_col = mix(base_fog_col, vec3(0.09, 0.14, 0.26), below_cloud_veil * 0.78);

		vec3 horizon_haze_col = mix(g_fog_color.rgb, sky_match_col, smoothstep(0.0, 0.34, view_dir.y) * 0.42 + 0.14);
		horizon_haze_col = mix(horizon_haze_col, sky_match_col, smoothstep(0.30, 0.85, g_night_mix));

		vec3 final_fog_col = mix(base_fog_col, horizon_haze_col, horizon_fog);
		if (dbg_mode > 0) {
			final_fog *= 0.12;
		}
		FOG = vec4(final_fog_col, final_fog);
	}
}
