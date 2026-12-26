extends Node3D

var settings: AscentSettings
var atmosphere: MountainAtmosphere
var world: MountainWorld
var gear: ClimbingGear
var audio: AscentAudio
var player: AscentPlayer
var hud: AscentHud
var texture_swapper: TextureSwapperPanel


func _ready() -> void:
	if not Engine.is_embedded_in_editor():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)

	AscentPlayer.ensure_input_map()
	settings = AscentSettings.load_from_disk()
	AscentSettings.apply_master_volume(settings.master_volume)
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if settings.vsync_enabled else DisplayServer.VSYNC_DISABLED
	)

	atmosphere = get_node_or_null("Atmosphere") as MountainAtmosphere
	if atmosphere == null:
		atmosphere = MountainAtmosphere.new()
		atmosphere.name = "Atmosphere"
		add_child(atmosphere)
	atmosphere.setup(settings)

	world = get_node_or_null("MountainWorld") as MountainWorld
	if world == null:
		world = MountainWorld.new()
		world.name = "MountainWorld"
		add_child(world)
	world.setup(settings)

	gear = get_node_or_null("ClimbingGear") as ClimbingGear
	if gear == null:
		gear = ClimbingGear.new()
		gear.name = "ClimbingGear"
		add_child(gear)

	audio = get_node_or_null("AudioEngine") as AscentAudio
	if audio == null:
		audio = AscentAudio.new()
		audio.name = "AudioEngine"
		add_child(audio)

	player = get_node_or_null("Player") as AscentPlayer
	if player == null:
		player = AscentPlayer.new()
		player.name = "Player"
		add_child(player)
	player.setup(settings, world, atmosphere, gear, audio)

	hud = get_node_or_null("HUD") as AscentHud
	if hud == null:
		hud = AscentHud.new()
		hud.name = "HUD"
		add_child(hud)
	hud.setup(settings)

	texture_swapper = TextureSwapperPanel.new()
	texture_swapper.name = "TextureSwapper"
	add_child(texture_swapper)
	texture_swapper.setup(world, player)
	player.texture_swapper_toggled.connect(texture_swapper.toggle_panel)
	player.terrain_lab_toggled.connect(func() -> void:
		if player.terrain_lab_open:
			hud.close_terrain_studio()
		else:
			hud.open_terrain_studio()
	)
	texture_swapper.visibility_changed_custom.connect(func(is_open: bool) -> void: player.set_texture_swapper_open(is_open))

	player.hud_updated.connect(hud.on_hud_updated)
	player.stage_changed.connect(hud.on_stage_changed)
	player.badge_triggered.connect(hud.on_badge_triggered)
	player.impact_flashed.connect(hud.on_impact_flashed)
	player.help_toggled.connect(hud.toggle_help)

	hud.settings_changed.connect(player.update_settings)
	hud.start_requested.connect(player.start_game)
	hud.settings_open_requested.connect(player.set_settings_open)
	hud.storm_toggle_requested.connect(player.toggle_test_storm)
	hud.chunk_debug_toggle_requested.connect(player.toggle_chunk_debug)
	hud.stage_fog_toggle_requested.connect(player.cycle_current_stage_fog)
	hud.car_toggle_requested.connect(player.toggle_car.bind(true))
	hud.vehicle_model_cycle_requested.connect(player.cycle_vehicle_model)
	hud.rover_texture_toggle_requested.connect(player.toggle_rover_texture)
	hud.terrain_lab_open_requested.connect(player.set_terrain_lab_open)
	hud.stage_warp_requested.connect(func(stage_num: int) -> void: player.warp_to_stage(stage_num, true))
	player.terrain_lab_escape.connect(hud.close_terrain_studio)

	player.call_deferred("_emit_hud_immediate")
