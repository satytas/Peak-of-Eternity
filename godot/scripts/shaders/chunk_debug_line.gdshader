shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled;

uniform vec3 u_cam_pos = vec3(0.0);
uniform vec2 u_cam_right = vec2(1.0, 0.0);
uniform vec2 u_cam_fwd = vec2(0.0, -1.0);
uniform float u_curve_amount = 0.0;
uniform vec3 u_fog_color : source_color = vec3(0.604, 0.722, 0.831);
uniform float u_fog_density = 0.0042;
uniform float u_side_fog_strength = 0.35;
uniform float u_side_fog_start_angle = 0.36;

uniform float u_render_distance = 850.0;
uniform float u_horizon_fade_start = 0.56;
uniform float u_approach_fog = 0.0;
uniform float u_fog_wall_near = 850.0;
uniform float u_fog_wall_far = 850.0;
uniform vec3 u_sky_top_color : source_color = vec3(0.345, 0.576, 0.820);
uniform float u_sky_curve = 0.16;
uniform float u_mist_band_y = 256.0;
uniform vec3 u_mist_lit_color : source_color = vec3(0.86, 0.91, 0.96);
uniform float u_night_mix = 0.0;

varying float v_fog_factor;
varying float v_horizon_fog;
varying vec3 v_raw_world_pos;

void vertex() {
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_raw_world_pos = world_pos;

	float cam_dist = length(world_pos - u_cam_pos);
	float fog_raw = 1.0 - exp(-u_fog_density * u_fog_density * cam_dist * cam_dist);
	float approach_w = clamp(u_approach_fog, 0.0, 1.0);
	float fog_start_frac = mix(u_horizon_fade_start, 0.46, clamp(approach_w * 1.10, 0.0, 0.80));
	float ramp_raw = smoothstep(u_render_distance * fog_start_frac, u_render_distance * 0.94, cam_dist);
	float horizon_f = pow(ramp_raw, 1.35);
	v_horizon_fog = horizon_f;
	v_fog_factor = clamp(max(fog_raw * 0.65, horizon_f), 0.0, 1.0);
}

void fragment() {
	vec3 view_dir = normalize(v_raw_world_pos - u_cam_pos);
	float sky_t = 0.0;
	if (view_dir.y > 0.0) {
		float v_ang = acos(clamp(view_dir.y, 0.0, 1.0));
		sky_t = clamp(1.0 - pow(v_ang / 1.5707963, 1.0 / max(0.02, u_sky_curve)), 0.0, 1.0);
	}
	vec3 sky_match_col = mix(u_fog_color, u_sky_top_color, sky_t);
	vec3 horizon_haze_col = mix(u_fog_color, sky_match_col, smoothstep(0.0, 0.34, view_dir.y) * 0.42 + 0.14);
	horizon_haze_col = mix(horizon_haze_col, sky_match_col, smoothstep(0.35, 0.85, u_night_mix));
	vec3 dst_col = mix(u_fog_color, horizon_haze_col, v_horizon_fog);
	ALBEDO = mix(COLOR.rgb, dst_col, v_fog_factor);
}
