extends Node
## Saves a screenshot of any place and time. For art reviews and bug reports:
##   godot res://tests/capture.tscn -- --mile=635 --hour=18.5 --out=shot.png
## Options: --weather=storm  --yaw=30  --pitch=-5  --distance=11  --foot
##          --look=chimney_rock  (a landmark id, or world metres as x,y)
##          --ui=title or --ui=store


func _ready() -> void:
	var opt := {"mile": "1", "hour": "17.5", "out": "user://capture.png", "weather": "clear", "yaw": "0", "pitch": "-6", "distance": "11"}
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=")
		opt[kv[0]] = kv[1] if kv.size() > 1 else "yes"
	var main: Main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.hud.close_panel()
	Game.days = float(opt.hour) / 24.0 + 40.0
	Game.weather = opt.weather
	main.go_to(float(opt.mile) * Trail.MILE)
	if opt.has("foot"):
		main._step_down()
	main.camera.yaw += deg_to_rad(float(opt.yaw))
	if opt.has("look"):
		var x := 0.0
		var y := 0.0
		if "," in opt.look:
			x = float(opt.look.get_slice(",", 0))
			y = float(opt.look.get_slice(",", 1))
		for m: Dictionary in Trail.landmarks:
			if m.id == opt.look:
				x = m.x
				y = m.y
		var to := Trail.to_local(x, y, 0.0) - main.wagon.global_position
		main.camera.yaw = atan2(-to.x, -to.z) - main.wagon.global_rotation.y
		print("looking %.1f km away, ground there %.0f m, here %.0f m" % [
			Vector2(to.x, to.z).length() / 1000.0, Trail.dem(x, y), main.wagon.global_position.y])
	main.camera.pitch = deg_to_rad(float(opt.pitch))
	main.camera.distance = float(opt.distance) if not opt.has("foot") else 5.0
	match opt.get("ui", ""):
		"title": main.hud.show_title()
		"store": main.hud.show_store("Independence Outfitters", 1.0)
	while not main.world.is_ready():
		await get_tree().process_frame
	await get_tree().create_timer(2.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(opt.out)
	print("saved ", opt.out, "  fps ", Engine.get_frames_per_second())
	get_tree().quit()
