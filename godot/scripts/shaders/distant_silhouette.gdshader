shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;

global uniform vec3 g_world_origin;

uniform vec3 u_cam_pos = vec3(0.0);
uniform vec2 u_cam_right = vec2(1.0, 0.0);
uniform vec2 u_cam_fwd = vec2(0.0, -1.0);
uniform float u_side_fog_strength = 0.35;
uniform float u_side_fog_start_angle = 0.36;
uniform float u_curve_amount = 0.85;
uniform vec3 u_fog_color : source_color = vec3(0.604, 0.722, 0.831);
uniform float u_fog_density = 0.0024;
uniform float u_render_distance = 850.0;
uniform float u_horizon_fade_start = 0.80;

uniform float u_approach_fog = 0.0;
uniform float u_fog_wall_near = 850.0;
uniform float u_fog_wall_far = 850.0;
uniform vec3 u_sky_top_color : source_color = vec3(0.345, 0.576, 0.820);
uniform float u_sky_curve = 0.16;
uniform float u_mist_band_y = 256.0;
uniform float u_mist_band_depth = 155.0;
uniform float u_mist_band_strength = 0.0;
uniform vec3 u_mist_lit_color : source_color = vec3(0.86, 0.91, 0.96);
uniform vec3 u_mist_shadow_color : source_color = vec3(0.50, 0.62, 0.75);
uniform float u_cloud_top = 1760.0;
uniform float u_above_cloud_fog = 0.0;

varying vec3 v_curve_world_pos;
varying vec3 v_world_norm;
varying float v_raw_world_x;
varying float v_raw_world_y;

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_raw_world_x = world_pos.x;
	v_raw_world_y = world_pos.y;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_curve_world_pos = world_pos;
}

void fragment() {
	vec3 cam_to_frag = v_curve_world_pos - u_cam_pos;
	float v_fog_depth = max(0.0, -VERTEX.z);

	// Only render beyond loaded high-res terrain chunks and below the Sea of Clouds
	float true_wy = v_raw_world_y + g_world_origin.y;
	float true_cam_y = u_cam_pos.y + g_world_origin.y;
	float dist_in = smoothstep(u_render_distance * 0.78, u_render_distance * 0.99, v_fog_depth);
	float below_clouds = 1.0 - smoothstep(u_cloud_top - 220.0, u_cloud_top - 8.0, true_wy);
	float cam_below_clouds = smoothstep(u_cloud_top - 35.0, u_cloud_top - 220.0, true_cam_y);
	float wing_fade = 1.0 - smoothstep(1450.0, 2700.0, abs(v_raw_world_x - u_cam_pos.x));

	vec3 view_dir = normalize(cam_to_frag);
	float sky_t = 0.0;
	if (view_dir.y > 0.0) {
		float v_ang = acos(clamp(view_dir.y, 0.0, 1.0));
		sky_t = clamp(1.0 - pow(v_ang / 1.5707963, 1.0 / max(0.02, u_sky_curve)), 0.0, 1.0);
	}
	vec3 sky_match_col = mix(u_fog_color, u_sky_top_color, sky_t);

	float ridge_lit = clamp(dot(normalize(v_world_norm), normalize(vec3(0.45, 0.72, 0.45))) * 0.5 + 0.5, 0.0, 1.0);
	vec3 deep_sil = mix(sky_match_col * vec3(0.62, 0.70, 0.82), u_fog_color * 0.74, 0.46);
	vec3 lit_sil = mix(deep_sil, sky_match_col, 0.42);
	vec3 sil_col = mix(deep_sil, lit_sil, ridge_lit);

	// Faint atmospheric presence: stronger right past render_distance (~0.28), tapering to a ghostly trace (~0.11) near the clouds
	float alt_taper = mix(0.28, 0.11, smoothstep(u_render_distance * 0.95, u_render_distance * 3.1, v_fog_depth));
	float wall_damp = 1.0 - clamp(u_approach_fog * 1.45, 0.0, 0.94);
	float storm_damp = 1.0 - smoothstep(0.0022, 0.0055, u_fog_density);

	ALBEDO = sil_col;
	ALPHA = clamp(alt_taper * dist_in * below_clouds * cam_below_clouds * wing_fade * wall_damp * storm_damp, 0.0, 0.40);
}
