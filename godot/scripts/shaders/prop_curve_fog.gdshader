shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 u_albedo : source_color = vec3(1.0);
uniform float u_roughness = 0.9;
uniform float u_metallic = 0.0;
uniform float u_snow_cap_y = 99999.0;
uniform float u_ice_rim = 0.0;
uniform float u_terrain_rock_match = 0.0;
uniform float u_apron_blend = 0.0;
uniform float u_glacier_ice = 0.0;
uniform vec4 u_stage_snow = vec4(0.0, 0.0, 0.55, 0.60);
uniform sampler2D u_detail_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D u_pbr_col : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_pbr_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_pbr_rgh : filter_linear_mipmap, repeat_enable;
uniform sampler2D u_pbr_top_col : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D u_pbr_top_nrm : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float u_use_pbr_tex = 0.0;
uniform float u_pbr_uv_scale = 0.14;
uniform float u_prop_fade_start = 99999.0;
uniform float u_prop_fade_end = 99999.0;

uniform vec3 u_cam_pos = vec3(0.0);
uniform vec2 u_cam_right = vec2(1.0, 0.0);
uniform vec2 u_cam_fwd = vec2(0.0, -1.0);
uniform float u_side_fog_strength = 0.35;
uniform float u_side_fog_start_angle = 0.36;
uniform float u_curve_amount = 0.0;
uniform vec3 u_fog_color : source_color = vec3(0.604, 0.722, 0.831);
uniform float u_fog_density = 0.0024;
uniform float u_render_distance = 850.0;
uniform float u_horizon_fade_start = 0.56;

uniform float u_approach_fog = 0.0;
uniform float u_fog_wall_near = 850.0;
uniform float u_fog_wall_far = 850.0;
uniform float u_fog_enabled = 1.0;
uniform vec3 u_sky_top_color : source_color = vec3(0.345, 0.576, 0.820);
uniform float u_sky_curve = 0.16;
uniform float u_mist_band_y = 256.0;
uniform float u_mist_band_depth = 155.0;
uniform float u_mist_band_strength = 0.0;
uniform vec3 u_mist_lit_color : source_color = vec3(0.86, 0.91, 0.96);
uniform vec3 u_mist_shadow_color : source_color = vec3(0.50, 0.62, 0.75);
uniform float u_cloud_top = 1760.0;
uniform float u_above_cloud_fog = 0.0;
uniform float u_night_mix = 0.0;

global uniform vec3 g_world_origin;
global uniform float g_stage2_y;
global uniform float g_stage3_y;
global uniform float g_stage4_y;
global uniform float g_terrain_tex_enabled;
global uniform int g_tex_rand_mask;

varying vec3 v_raw_world_pos;
varying vec3 v_world_norm;
varying float v_local_y;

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

float stage_border_warp(vec2 xz, float phase, float amp) {
	float wx = xz.x + sin(xz.y * 0.0016 + phase) * 340.0 + cos(xz.x * 0.0013 - phase * 0.7) * 220.0;
	float wz = xz.y + cos(xz.x * 0.0015 - phase * 0.5) * 340.0 + sin(xz.y * 0.0014 + phase * 1.1) * 190.0;
	float w1 = sin(wx * 0.0024 + wz * 0.0015 + phase);
	float w2 = cos(wx * 0.0048 - wz * 0.0036 + phase * 1.7);
	float w3 = sin(wx * 0.0095 + wz * 0.0072 - phase * 0.9);
	return (w1 * 0.54 + w2 * 0.30 + w3 * 0.16) * amp;
}

float bayer4(vec2 p) {
	int ix = int(mod(floor(p.x), 4.0));
	int iy = int(mod(floor(p.y), 4.0));
	int idx = iy * 4 + ix;
	if (idx == 0) return 0.03125;
	if (idx == 1) return 0.53125;
	if (idx == 2) return 0.15625;
	if (idx == 3) return 0.65625;
	if (idx == 4) return 0.78125;
	if (idx == 5) return 0.28125;
	if (idx == 6) return 0.90625;
	if (idx == 7) return 0.40625;
	if (idx == 8) return 0.21875;
	if (idx == 9) return 0.71875;
	if (idx == 10) return 0.09375;
	if (idx == 11) return 0.59375;
	if (idx == 12) return 0.96875;
	if (idx == 13) return 0.46875;
	if (idx == 14) return 0.84375;
	return 0.34375;
}

vec2 stoch_hash22_p(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return fract(sin(p) * 43758.5453123);
}

vec3 sample_pbr_col_p(sampler2D tex, vec2 uv, bool rand_on) {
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
			vec2 rnd = stoch_hash22_p(cell);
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

vec2 sample_pbr_nrm_p(sampler2D tex, vec2 uv, bool rand_on) {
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
			vec2 rnd = stoch_hash22_p(cell);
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

vec3 triplanar_col_p(sampler2D tex, vec3 p, vec3 bw, float sc, bool rand_on) {
	return sample_pbr_col_p(tex, p.zy * sc, rand_on) * bw.x
		+ sample_pbr_col_p(tex, p.xz * sc, rand_on) * bw.y
		+ sample_pbr_col_p(tex, p.xy * sc, rand_on) * bw.z;
}

vec3 triplanar_col_dual_p(sampler2D tex, vec3 p, vec3 bw, float sc_near, float macro_t, bool rand_on) {
	vec3 c_near = triplanar_col_p(tex, p, bw, sc_near, rand_on);
	if (macro_t <= 0.01) {
		return c_near;
	}
	vec3 c_far = triplanar_col_p(tex, p, bw, sc_near * 0.35, rand_on);
	return mix(c_near, c_far, macro_t);
}

vec3 pbr_value_mod_p(vec3 c_tex, float neutral_luma, float contrast, float hue_keep) {
	float luma = dot(c_tex, vec3(0.299, 0.587, 0.114));
	float rel = clamp(1.0 + (luma - neutral_luma) * contrast, 0.52, 1.48);
	vec3 hue_norm = c_tex / max(0.08, luma);
	return mix(vec3(rel), hue_norm * rel, hue_keep);
}

vec3 triplanar_nrm_pert_p(sampler2D tex, vec3 p, vec3 bw, float sc, bool rand_on) {
	vec2 nx_s = sample_pbr_nrm_p(tex, p.zy * sc, rand_on);
	vec2 ny_s = sample_pbr_nrm_p(tex, p.xz * sc, rand_on);
	vec2 nz_s = sample_pbr_nrm_p(tex, p.xy * sc, rand_on);
	return vec3(0.0, nx_s.y, nx_s.x) * bw.x
		+ vec3(ny_s.x, 0.0, ny_s.y) * bw.y
		+ vec3(nz_s.x, nz_s.y, 0.0) * bw.z;
}

void vertex() {
	v_local_y = VERTEX.y;
	v_raw_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 wn = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float wl = length(wn);
	v_world_norm = wl > 1e-5 ? (wn / wl) : vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec3 cam_to_frag_early = v_raw_world_pos - u_cam_pos;
	float cam_dist_early = length(cam_to_frag_early);
	if (u_prop_fade_end < 50000.0 && cam_dist_early > u_prop_fade_start) {
		float fade_t = smoothstep(u_prop_fade_start, u_prop_fade_end, cam_dist_early);
		if (fade_t > 0.001 && bayer4(FRAGCOORD.xy) < fade_t) {
			discard;
		}
	}

	vec3 base_col = u_albedo * COLOR.rgb;
	float rough_val = u_roughness;
	float spec_val = 0.5;
	vec3 out_wn = normalize(v_world_norm);
	if (u_terrain_rock_match > 0.5 && u_apron_blend > 0.5) {
		// Stage II-III Monumental Valley Glacial Erratics: 1:1 BIT-FOR-BIT matched to voxel_terrain.gdshader!
		vec3 cp = v_raw_world_pos + g_world_origin;
		float ny = out_wn.y;
		float patch_n = vnoise3(cp * 0.011);
		float grain_n = vnoise3(cp * 0.048 + vec3(3.7, -2.1, 6.4));
		float strata_n = vnoise3(vec3(cp.x * 0.0065, cp.y * 0.036, cp.z * 0.0065));

		float stage_warp_3 = stage_border_warp(cp.xz, 1.35, 210.0);
		float stage_warp_4 = stage_border_warp(cp.xz, 3.85, 240.0);
		float s3_w = smoothstep(g_stage3_y - 130.0, g_stage3_y + 155.0, cp.y + stage_warp_3);
		float s4_w = smoothstep(g_stage4_y - 75.0, g_stage4_y + 90.0, cp.y + stage_warp_4);

		// 1:1 Stage II & Stage III rock + valley scree palettes matching voxel_terrain.gdshader
		float s2_talus = s1_fbm(cp.xz * 0.0085 + vec2(3.4, -5.2));
		vec3 s2_steep = vec3(0.068, 0.074, 0.088) + vec3(0.038, 0.036, 0.034) * strata_n + (grain_n - 0.5) * 0.014;
		vec3 s2_scree_warm = vec3(0.184, 0.174, 0.158) + vec3(0.032, 0.028, 0.024) * patch_n;
		vec3 s2_scree_slate = vec3(0.122, 0.128, 0.142) + vec3(0.024, 0.024, 0.026) * strata_n;
		vec3 s2_scree = mix(s2_scree_warm, s2_scree_slate, smoothstep(0.40, 0.72, s2_talus) * 0.56) + (grain_n - 0.5) * 0.015;
		if (s3_w < 0.99) {
			float lichen_n = smoothstep(0.52, 0.74, vnoise3(cp * 0.018 + vec3(8.4, -3.1, 4.9)));
			s2_scree = mix(s2_scree, vec3(0.124, 0.148, 0.102), lichen_n * 0.36 * (1.0 - s3_w));
		}
		vec3 s3_steep = vec3(0.082, 0.098, 0.128) + vec3(0.034, 0.040, 0.050) * strata_n + (grain_n - 0.5) * 0.012;
		vec3 s3_scree = vec3(0.195, 0.214, 0.242) + vec3(0.032, 0.038, 0.046) * patch_n + (grain_n - 0.5) * 0.012;
		vec3 s4_steep = vec3(0.058, 0.070, 0.098) + vec3(0.036, 0.044, 0.062) * strata_n + (grain_n - 0.5) * 0.014;
		vec3 s4_scree = vec3(0.142, 0.160, 0.200) + vec3(0.042, 0.048, 0.064) * patch_n + (grain_n - 0.5) * 0.012;

		vec3 steep_rock = mix(mix(s2_steep, s3_steep, s3_w), s4_steep, s4_w);
		vec3 scree_rock = mix(mix(s2_scree, s3_scree, s3_w), s4_scree, s4_w);

		// Decode Blender erratic vertex masks: R = bevel catch, G = base ground-contact melt, B = sub-block tone
		float bevel_hi = COLOR.r;
		float melt_raw = COLOR.g;
		float slab_var = COLOR.b;

		// Goldilocks rock body: rich warm-weathered granite harmonizing with Stage II scree/cliffs
		// and bold frost-blue alpine granite contrasting cleanly against Stage III snowpacks!
		float rock_up_f = smoothstep(0.46, 0.88, ny);
		vec3 s2_wall = mix(steep_rock * 0.94, scree_rock * 0.84, 0.24 + strata_n * 0.16);
		vec3 s2_crown = mix(steep_rock * 1.12, scree_rock * 0.92, 0.66);
		vec3 s3_wall = mix(steep_rock * 0.86, steep_rock * 1.16, strata_n);
		vec3 s3_crown = mix(steep_rock * 1.05, scree_rock * 0.88, 0.52);
		vec3 rock_wall_col = mix(s2_wall, s3_wall, s3_w);
		vec3 rock_crown_col = mix(s2_crown, s3_crown, s3_w);
		vec3 match_col = mix(rock_wall_col, rock_crown_col, rock_up_f);
		// Crisp stylized geological strata bands + sunlit chamfered ridge highlights + per-block contrast
		float rock_strata_band = s1_fbm(vec2((cp.x + cp.z) * 0.048, cp.y * 0.24));
		match_col *= mix(0.86, 1.15, rock_strata_band);
		match_col *= mix(0.88, 1.28, smoothstep(0.56, 0.98, bevel_hi));
		match_col *= mix(0.84, 1.14, slab_var);

		if (u_glacier_ice > 0.5) {
			// Broad wind-fluted Stage III glacial blue-ice shelves (rich authentic glacier blue-teal, ZERO neon glow!)
			vec3 ice_deep = vec3(0.16, 0.39, 0.65);
			vec3 ice_mid = vec3(0.36, 0.62, 0.84);
			vec3 ice_frost = vec3(0.68, 0.82, 0.93);
			vec3 ice_col = mix(ice_deep, ice_mid, smoothstep(0.18, 0.72, ny) * 0.65 + rock_strata_band * 0.35);
			ice_col = mix(ice_col, ice_frost, smoothstep(0.58, 0.98, bevel_hi) * 0.58);
			ice_col *= mix(0.88, 1.12, slab_var);
			match_col = ice_col;
		}

		// Matching triplanar granite mineral grain (or real stylized PBR rock/ice maps when u_use_pbr_tex > 0.5)
		float tex_on = clamp(g_terrain_tex_enabled, 0.0, 1.0);
		float det_fade = (1.0 - smoothstep(26.0, 210.0, cam_dist_early)) * smoothstep(2.0, 7.5, cam_dist_early) * tex_on;
		float macro_t_p = smoothstep(85.0, 250.0, cam_dist_early);
		float vista_p = mix(1.0, 0.60, smoothstep(220.0, 680.0, cam_dist_early)) * tex_on;
		float nrm_fade_p = (1.0 - smoothstep(65.0, 280.0, cam_dist_early)) * tex_on;
		float pbr_rgh_mod = -1.0;
		vec3 pbr_nrm_base = vec3(0.0);
		vec3 pbr_nrm_snow = vec3(0.0);
		if (u_use_pbr_tex > 0.5 && tex_on > 0.01) {
			vec3 bw_p = pow(abs(out_wn), vec3(6.0));
			bw_p /= max(0.001, bw_p.x + bw_p.y + bw_p.z);
			bool r_base_p = (u_glacier_ice > 0.5) ? ((g_tex_rand_mask & 32) != 0) : ((g_tex_rand_mask & 2) != 0);
			vec3 c_pbr = triplanar_col_dual_p(u_pbr_col, cp, bw_p, u_pbr_uv_scale, macro_t_p, r_base_p);
			if (u_glacier_ice > 0.5) {
				match_col = mix(match_col, match_col * pbr_value_mod_p(c_pbr, 0.56, 0.85 * vista_p, 0.25), 0.84 * tex_on);
				if (nrm_fade_p > 0.01) {
					pbr_nrm_base = triplanar_nrm_pert_p(u_pbr_nrm, cp, bw_p, u_pbr_uv_scale, r_base_p) * (0.28 * nrm_fade_p);
				}
				pbr_rgh_mod = mix(0.32, clamp(triplanar_col_dual_p(u_pbr_rgh, cp, bw_p, u_pbr_uv_scale, macro_t_p, r_base_p).r * 0.68, 0.16, 0.60), tex_on);
			} else {
				match_col = mix(match_col, match_col * pbr_value_mod_p(c_pbr, 0.42, 0.92 * vista_p, 0.14), 0.88 * tex_on);
				if (nrm_fade_p > 0.01) {
					pbr_nrm_base = triplanar_nrm_pert_p(u_pbr_nrm, cp, bw_p, u_pbr_uv_scale, r_base_p) * (0.34 * nrm_fade_p);
				}
				pbr_rgh_mod = mix(0.90, clamp(triplanar_col_dual_p(u_pbr_rgh, cp, bw_p, u_pbr_uv_scale, macro_t_p, r_base_p).r, 0.45, 0.98), tex_on);
			}
		} else if (det_fade > 0.01) {
			vec3 bw = pow(abs(out_wn), vec3(6.0));
			bw /= max(0.001, bw.x + bw.y + bw.z);
			vec3 det_r = texture(u_detail_tex, cp.zy * 0.11).rgb * bw.x
				+ texture(u_detail_tex, cp.xz * 0.11).rgb * bw.y
				+ texture(u_detail_tex, cp.xy * 0.11).rgb * bw.z;
			float r_pat = mix(det_r.b, det_r.g, rock_up_f);
			match_col *= 1.0 + (r_pat - 0.5) * 0.28 * det_fade;
		}

		// 1:1 Stage III-IV snowpack sync (exact same stage_snow_amt, stage_border_warp & wind_dir as terrain!)
		float s1_snow_band = 1.0 - smoothstep(g_stage2_y - 30.0, g_stage2_y + 60.0, cp.y);
		float s2_snow_band = (1.0 - s1_snow_band) * (1.0 - s3_w);
		float s3_snow_band = s3_w * (1.0 - s4_w);
		float stage_snow_amt = clamp(
			s1_snow_band * u_stage_snow.x
			+ s2_snow_band * u_stage_snow.y
			+ s3_snow_band * u_stage_snow.z
			+ s4_w * u_stage_snow.w,
			0.0, 1.0
		);
		vec2 wind_dir = normalize(vec2(-0.72, 0.69));
		float wind_aspect = dot(out_wn.xz, wind_dir);
		float snow_on_ground = 0.0;
		float snow_on_ledge = 0.0;
		vec3 snow_col = vec3(0.78, 0.84, 0.91);
		if (stage_snow_amt > 0.004) {
			float cliff_fbm = s1_fbm(vec2(cp.x * 0.072 + cp.z * 0.042, cp.y * 0.115));
			float ny_lo_base = mix(0.975, 0.38, pow(stage_snow_amt, 0.85));
			float s3_prog = clamp((cp.y - g_stage3_y) / max(1.0, g_stage4_y - g_stage3_y), 0.0, 1.0);
			float s3_ramp_shift = s3_snow_band * (1.0 - smoothstep(0.75, 0.98, u_stage_snow.z)) * mix(0.065, -0.045, s3_prog);
			float ny_lo = clamp(ny_lo_base + s3_ramp_shift, 0.25, 0.985);
			float ny_hi = min(1.0, ny_lo + 0.065);
			float snow_density = smoothstep(0.0, 0.12, stage_snow_amt);
			float s3_entry_fade = 1.0;
			if (u_stage_snow.y < 0.02 && u_stage_snow.z > 0.02) {
				float entry_s3 = smoothstep(g_stage3_y + 20.0, g_stage3_y + 280.0, cp.y + stage_warp_3);
				s3_entry_fade = mix(1.0, entry_s3, s3_snow_band * (1.0 - smoothstep(0.78, 0.98, u_stage_snow.z)));
			}
			// Snow on surrounding gentle valley floor (ny ~ 0.92)
			snow_on_ground = clamp(smoothstep(ny_lo, ny_hi, 0.92 + (cliff_fbm - 0.5) * 0.03) * snow_density * s3_entry_fade, 0.0, 1.0);
			// Crisp snow blanket crowning broad upper shelves (ny > 0.58) while steep granite walls stay boldly exposed!
			float ledge_ny = ny + wind_aspect * 0.06 + (cliff_fbm - 0.5) * 0.05;
			snow_on_ledge = clamp(smoothstep(0.58, 0.72, ledge_ny) * snow_on_ground, 0.0, 1.0);

			float drift_n = s1_fbm(cp.xz * 0.014 + vec2(cp.y * 0.008, -cp.y * 0.006));
			float sastrugi_n = s1_fbm(cp.xz * 0.056 + vec2(cp.y * 0.015, 0.0));
			float drift_t = smoothstep(0.20, 0.82, drift_n * 0.72 + sastrugi_n * 0.28);
			vec3 s3_sn = mix(vec3(0.66, 0.75, 0.86), vec3(0.84, 0.89, 0.94), drift_t) + (grain_n - 0.5) * 0.012;
			vec3 s4_sn = mix(vec3(0.64, 0.74, 0.87), vec3(0.83, 0.88, 0.95), drift_t) + (grain_n - 0.5) * 0.011;
			snow_col = mix(s3_sn, s4_sn, s4_w);
			if (u_use_pbr_tex > 0.5 && tex_on > 0.01 && snow_on_ground > 0.02) {
				vec3 bw_sn = pow(abs(out_wn), vec3(6.0));
				bw_sn /= max(0.001, bw_sn.x + bw_sn.y + bw_sn.z);
				bool r_sn_t = (g_tex_rand_mask & 4) != 0;
				vec3 c_sn_t = triplanar_col_dual_p(u_pbr_top_col, cp, bw_sn, 0.095, macro_t_p, r_sn_t);
				snow_col = mix(snow_col, snow_col * pbr_value_mod_p(c_sn_t, 0.72, 0.65 * vista_p, 0.06), 0.78 * tex_on);
				if (nrm_fade_p > 0.01) {
					pbr_nrm_snow = triplanar_nrm_pert_p(u_pbr_top_nrm, cp, bw_sn, 0.095, r_sn_t) * (0.22 * nrm_fade_p);
				}
			}
			match_col = mix(match_col, snow_col, snow_on_ledge * 0.96);
		}

		// ORGANIC NOISE-FEATHERED GROUND-CONTACT MELT:
		// Sweeps warm valley scree (Stage II), extended green alpine earth/meadow (lower Stage II valleys), or wind-packed snowdrifts (Stage III) organically up the base!
		float melt_n = s1_fbm(cp.xz * 0.22 + vec2(cp.y * 0.16, -cp.y * 0.12));
		float melt_lo = mix(0.22, 0.14, snow_on_ground);
		float base_melt = smoothstep(melt_lo, 0.88, melt_raw + (melt_n - 0.5) * 0.30 + snow_on_ground * wind_aspect * 0.16);
		vec3 ground_col = mix(scree_rock, snow_col, snow_on_ground);
		float s2_tl_ceil = g_stage2_y + max(200.0, g_stage3_y - g_stage2_y) * 0.58 + 120.0;
		if (cp.y < s2_tl_ceil && snow_on_ground < 0.05) {
			float tl_lim_r = stage1_treeline_limit(cp.xz, g_stage2_y, g_stage3_y);
			float fbm_e_r = s1_fbm(cp.xz * 0.024 + vec2(4.1, -7.3));
			float fbm_d_r = s1_fbm(cp.xz * 0.068 + vec2(-8.3, 5.9));
			float s2_ext_r = smoothstep(g_stage2_y - 16.0, g_stage2_y + 90.0, cp.y);
			float ny_g = 0.90;
			float eff_y_r = cp.y - (ny_g - 0.80) * 34.0 + max(0.0, 0.84 - ny_g) * 180.0 * s2_ext_r;
			float above_tl_r = eff_y_r - tl_lim_r + (fbm_e_r - 0.5) * 14.0 + (fbm_d_r - 0.5) * 5.0;
			float earth_slope_r = smoothstep(mix(0.28, 0.60, s2_ext_r), mix(0.62, 0.79, s2_ext_r), ny_g);
			float walk_slope_r = smoothstep(mix(0.42, 0.72, s2_ext_r), mix(0.70, 0.85, s2_ext_r), ny_g);
			float earth_w_r = (1.0 - smoothstep(8.0, 86.0, above_tl_r + (fbm_e_r - 0.5) * 18.0)) * earth_slope_r;
			float grass_w_r = (1.0 - smoothstep(-10.0, 24.0, above_tl_r + (fbm_e_r - 0.5) * 9.0)) * walk_slope_r;
			vec3 earth_base_r = mix(vec3(0.145, 0.108, 0.076), vec3(0.194, 0.162, 0.130), smoothstep(2.0, 44.0, above_tl_r) * 0.62);
			vec3 meadow_base_r = mix(vec3(0.080, 0.152, 0.112), vec3(0.178, 0.204, 0.126), smoothstep(-48.0, 14.0, above_tl_r) * 0.65);
			ground_col = mix(ground_col, earth_base_r, earth_w_r * 0.90);
			ground_col = mix(ground_col, meadow_base_r, grass_w_r * 0.92);
		}
		match_col = mix(match_col, ground_col, base_melt * 0.96);
		float total_snow = clamp(max(snow_on_ledge, base_melt * snow_on_ground), 0.0, 1.0);
		vec3 final_nrm_pert = mix(pbr_nrm_base * (1.0 - base_melt * 0.75), pbr_nrm_snow, total_snow);
		if (dot(final_nrm_pert, final_nrm_pert) > 1e-6) {
			out_wn = normalize(out_wn + final_nrm_pert);
		}
		out_wn = normalize(mix(out_wn, vec3(0.0, 1.0, 0.0), base_melt * base_melt * 0.36));

		if (u_glacier_ice > 0.5) {
			float ice_r = pbr_rgh_mod >= 0.0 ? pbr_rgh_mod : 0.32;
			rough_val = mix(ice_r, 0.82, total_snow);
			spec_val = mix(0.38, 0.20, total_snow);
		} else {
			float rock_r = pbr_rgh_mod >= 0.0 ? pbr_rgh_mod : 0.90;
			rough_val = mix(rock_r, 0.82, total_snow);
			spec_val = 0.20;
		}
		base_col = match_col;
	} else if (u_terrain_rock_match > 0.5) {
		vec3 true_p = v_raw_world_pos + g_world_origin;
		float true_wy = true_p.y;
		float s1_m = 1.0 - smoothstep(g_stage2_y - 24.0, g_stage2_y + 24.0, true_wy);
		float s3_m = smoothstep(g_stage3_y - 110.0, g_stage3_y + 130.0, true_wy);
		float s4_m = smoothstep(g_stage4_y - 75.0, g_stage4_y + 90.0, true_wy);

		// Decode baked Firewatch/Over-the-Hill masks from vertex color (R=bevel catch, G=AO, B=slab tone)
		float bevel_hi = COLOR.r;
		float rock_ao = clamp(COLOR.g, 0.25, 1.0);
		float slab_var = COLOR.b;

		// Stylized painterly world-space rock strata & broad planar value variation (zero UV seams!)
		float strata = fog_noise2d(vec2(true_p.x * 0.075 + true_p.z * 0.075, true_p.y * 0.38));
		float painter_n = fog_noise2d(true_p.xz * 0.048 + vec2(true_p.y * 0.03, -true_p.y * 0.02));
		float up_lit = smoothstep(0.32, 0.82, v_world_norm.y);

		// Harmonious mid-value palettes per stage (matched 1:1 to terrain lighting — zero chalky grey or black pimples!)
		vec3 s1_rock = mix(vec3(0.095, 0.094, 0.086), vec3(0.158, 0.152, 0.138), up_lit);
		vec3 s2_rock = mix(vec3(0.102, 0.105, 0.116), vec3(0.208, 0.198, 0.184), up_lit);
		vec3 s3_rock = mix(vec3(0.140, 0.168, 0.218), vec3(0.228, 0.256, 0.305), up_lit);
		vec3 s4_rock = mix(vec3(0.108, 0.135, 0.196), vec3(0.188, 0.218, 0.286), up_lit);
		vec3 match_col = mix(mix(mix(s2_rock, s3_rock, s3_m), s4_rock, s4_m), s1_rock, s1_m);

		// Apply crisp bevel rim highlight, painterly strata, slab separation & crevice/base AO
		match_col *= mix(0.90, 1.24, smoothstep(0.56, 0.98, bevel_hi));
		match_col *= mix(0.88, 1.12, slab_var);
		match_col *= mix(0.90, 1.09, strata * 0.65 + painter_n * 0.35);
		match_col *= mix(0.62, 1.0, rock_ao);
		match_col *= mix(0.76, 1.0, smoothstep(-0.15, 0.55, v_local_y));

		// Stage I lush stylized alpine moss draping over tops AND upper shoulder bevels (clearly visible from ground eye-level!)
		float moss_patch = fog_noise2d(true_p.xz * 0.38 + vec2(true_p.y * 0.28, -true_p.y * 0.22));
		float s1_top_moss = smoothstep(0.36, 0.58, v_world_norm.y + (moss_patch - 0.5) * 0.22);
		float s1_drape = smoothstep(0.22, 0.52, v_world_norm.y) * smoothstep(0.45, 1.35, v_local_y) * smoothstep(0.36, 0.70, moss_patch);
		float s1_moss = s1_m * clamp(max(s1_top_moss, s1_drape * 0.85), 0.0, 1.0);
		vec3 moss_col = mix(vec3(0.068, 0.128, 0.052), vec3(0.118, 0.188, 0.074), moss_patch);
		if (u_use_pbr_tex > 0.5 && g_terrain_tex_enabled > 0.01) {
			float tex_b = clamp(g_terrain_tex_enabled, 0.0, 1.0);
			float macro_b = smoothstep(70.0, 220.0, cam_dist_early);
			float nrm_b = (1.0 - smoothstep(55.0, 240.0, cam_dist_early)) * tex_b;
			vec3 bw_b = pow(abs(out_wn), vec3(6.0));
			bw_b /= max(0.001, bw_b.x + bw_b.y + bw_b.z);
			bool r_rb = (g_tex_rand_mask & 2) != 0;
			vec3 c_rb = triplanar_col_dual_p(u_pbr_col, true_p, bw_b, u_pbr_uv_scale, macro_b, r_rb);
			match_col = mix(match_col, match_col * pbr_value_mod_p(c_rb, 0.42, 0.90, 0.14), 0.85 * tex_b);
			vec3 n_rb = nrm_b > 0.01 ? triplanar_nrm_pert_p(u_pbr_nrm, true_p, bw_b, u_pbr_uv_scale, r_rb) * (0.34 * nrm_b) : vec3(0.0);
			if (s1_moss > 0.02) {
				bool r_mb = (g_tex_rand_mask & 128) != 0;
				vec3 c_mb = triplanar_col_dual_p(u_pbr_top_col, true_p, bw_b, u_pbr_uv_scale * 1.45, macro_b, r_mb);
				moss_col = mix(moss_col, moss_col * pbr_value_mod_p(c_mb, 0.38, 0.82, 0.22), 0.82 * tex_b);
				if (nrm_b > 0.01) {
					n_rb = mix(n_rb, triplanar_nrm_pert_p(u_pbr_top_nrm, true_p, bw_b, u_pbr_uv_scale * 1.45, r_mb) * (0.26 * nrm_b), s1_moss);
				}
			}
			if (dot(n_rb, n_rb) > 1e-6) {
				out_wn = normalize(out_wn + n_rb);
			}
		}
		match_col = mix(match_col, moss_col, s1_moss * 0.92);
		rough_val = mix(rough_val, 0.94, s1_moss * 0.7);

		// Stage III-IV crisp sculpted Over-the-Hill snow cap blanketing flat upper shelves!
		float s3_snow = smoothstep(g_stage3_y + 15.0, g_stage3_y + 210.0, true_wy);
		float up_snow = smoothstep(0.50, 0.64, v_world_norm.y + (painter_n - 0.5) * 0.10) * s3_snow;
		vec3 snow_cap_col = mix(vec3(0.84, 0.89, 0.96), vec3(0.78, 0.85, 0.95), s4_m);
		match_col = mix(match_col, snow_cap_col, up_snow * 0.94);
		rough_val = mix(rough_val, 0.72, up_snow * 0.75);

		base_col = match_col;
	} else if (u_snow_cap_y < 50000.0) {
		float true_wy = v_raw_world_pos.y + g_world_origin.y;
		float s3_snow = smoothstep(u_snow_cap_y - 30.0, u_snow_cap_y + 70.0, true_wy);
		float s4_dark = smoothstep(u_snow_cap_y + 760.0, u_snow_cap_y + 920.0, true_wy);
		// Shift Stage IV rocks slightly darker toward moonlit basalt
		base_col = mix(base_col, base_col * vec3(0.62, 0.68, 0.82), s4_dark * 0.72);
		// Crisp alpine snow dusting on upward-facing granite ledges in Stage III-IV
		float up_snow = smoothstep(0.50, 0.78, v_world_norm.y) * s3_snow * (1.0 - s4_dark * 0.45);
		base_col = mix(base_col, vec3(0.84, 0.89, 0.96), up_snow * 0.88);
		rough_val = mix(rough_val, 0.74, up_snow * 0.6);
	}
	if (u_terrain_rock_match < 0.5 && u_use_pbr_tex > 0.5 && g_terrain_tex_enabled > 0.01) {
		float tex_bk = clamp(g_terrain_tex_enabled, 0.0, 1.0);
		float nrm_bk = (1.0 - smoothstep(45.0, 180.0, cam_dist_early)) * tex_bk;
		vec3 wp_bk = v_raw_world_pos + g_world_origin;
		vec3 bw_bk = pow(abs(out_wn), vec3(6.0));
		bw_bk /= max(0.001, bw_bk.x + bw_bk.y + bw_bk.z);
		bool r_bk = (g_tex_rand_mask & 64) != 0;
		vec3 c_bk = triplanar_col_p(u_pbr_col, wp_bk, bw_bk, u_pbr_uv_scale, r_bk);
		base_col = mix(base_col, base_col * pbr_value_mod_p(c_bk, 0.36, 0.88, 0.25), 0.84 * tex_bk);
		if (nrm_bk > 0.01) {
			vec3 n_bk = triplanar_nrm_pert_p(u_pbr_nrm, wp_bk, bw_bk, u_pbr_uv_scale, r_bk) * (0.36 * nrm_bk);
			if (dot(n_bk, n_bk) > 1e-6) {
				out_wn = normalize(out_wn + n_bk);
			}
		}
	}
	if ((u_terrain_rock_match > 0.5) || (u_use_pbr_tex > 0.5 && g_terrain_tex_enabled > 0.01)) {
		NORMAL = normalize((VIEW_MATRIX * vec4(out_wn, 0.0)).xyz);
	}
	ALBEDO = base_col;
	ROUGHNESS = rough_val;
	METALLIC = u_metallic;
	SPECULAR = spec_val;
	if (u_ice_rim > 0.01) {
		float fres = pow(1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0), 2.5);
		EMISSION = vec3(0.28, 0.72, 0.96) * fres * u_ice_rim * (0.45 + 0.55 * u_night_mix);
	}

	vec3 cam_to_frag = v_raw_world_pos - u_cam_pos;
	float cam_dist = length(cam_to_frag);
	vec2 frag_to_cam_xz = cam_to_frag.xz;
	float horiz_len = length(frag_to_cam_xz);
	float abs_sin_angle = horiz_len > 0.01 ? abs(dot(frag_to_cam_xz, u_cam_right)) / horiz_len : 0.0;
	float angle_weight = smoothstep(u_side_fog_start_angle, 0.94, abs_sin_angle);
	float dist_fade = smoothstep(24.0, 96.0, cam_dist) * smoothstep(18.0, 72.0, horiz_len);
	float side_boost = angle_weight * angle_weight * dist_fade * u_side_fog_strength;

	float eff_depth = cam_dist * (1.0 + side_boost * 1.05);
	float base_fog = 1.0 - exp(-u_fog_density * u_fog_density * eff_depth * eff_depth);

	vec3 true_wp = v_raw_world_pos + g_world_origin;
	float wisp_a = fog_noise2d(true_wp.xz * 0.0085 + vec2(TIME * 0.028, -TIME * 0.014));
	float wisp_b = fog_noise2d(vec2(true_wp.x * 0.018 - TIME * 0.036, true_wp.y * 0.022 + true_wp.z * 0.011));
	float mist_tex = wisp_a * 0.62 + wisp_b * 0.38;

	float approach_w = clamp(u_approach_fog, 0.0, 1.0);
	float fog_start_frac = mix(u_horizon_fade_start, 0.46, clamp(approach_w * 1.10, 0.0, 0.80));
	float default_start = u_render_distance * fog_start_frac;
	float default_end = u_render_distance * 0.94;
	float wall_blend = clamp(approach_w * 1.15, 0.0, 0.85);
	float fog_start_dist = mix(default_start, min(default_start, u_fog_wall_near), wall_blend) + (mist_tex - 0.5) * 44.0 * approach_w;
	float fog_end_dist = mix(default_end, min(default_end, u_fog_wall_far), wall_blend);
	fog_start_dist = min(fog_start_dist, fog_end_dist - 12.0);
	float ramp_raw = smoothstep(fog_start_dist, fog_end_dist, cam_dist + side_boost * 85.0);
	float horizon_fog = pow(ramp_raw, 1.35) * clamp(u_fog_enabled, 0.0, 1.0);

	float below_cloud_veil = u_above_cloud_fog * (1.0 - smoothstep(u_cloud_top - 65.0, u_cloud_top - 4.0, true_wp.y));

	float final_fog = clamp(max(max(base_fog, horizon_fog), below_cloud_veil), 0.0, 1.0);
	if (u_prop_fade_end < 50000.0) {
		float pf = smoothstep(u_prop_fade_start, u_prop_fade_end, cam_dist);
		final_fog = max(final_fog, pf * 0.65);
	}

	vec3 view_dir = normalize(cam_to_frag);
	float sky_t = 0.0;
	if (view_dir.y > 0.0) {
		float v_ang = acos(clamp(view_dir.y, 0.0, 1.0));
		sky_t = clamp(1.0 - pow(v_ang / 1.5707963, 1.0 / max(0.02, u_sky_curve)), 0.0, 1.0);
	}
	vec3 sky_match_col = mix(u_fog_color, u_sky_top_color, sky_t);

	vec3 mist_col = mix(u_mist_shadow_color, u_mist_lit_color, clamp(mist_tex * 1.10 - 0.05, 0.0, 1.0));
	vec3 base_fog_col = mix(u_fog_color, mist_col, clamp(approach_w * 0.24, 0.0, 0.24));
	base_fog_col = mix(base_fog_col, vec3(0.09, 0.14, 0.26), below_cloud_veil * 0.78);

	vec3 horizon_haze_col = mix(u_fog_color, sky_match_col, smoothstep(0.0, 0.34, view_dir.y) * 0.42 + 0.14);
	horizon_haze_col = mix(horizon_haze_col, sky_match_col, smoothstep(0.30, 0.85, u_night_mix));

	vec3 final_fog_col = mix(base_fog_col, horizon_haze_col, horizon_fog);
	FOG = vec4(final_fog_col, final_fog);
}
