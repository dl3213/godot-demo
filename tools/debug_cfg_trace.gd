extends SceneTree

var pc = null

func _init() -> void:
	pc = GhostKnight_male.new()
	pc.name = "TestPC"
	root.add_child(pc)
	pc.switch_equip_part("weapon", "beamswd_1000light")
	print("S1 cfg=", (pc._equipment_config["weapon"] as Dictionary).get("id"), " dict=", pc._equip_layer_sprites.get("weapon", {}).keys())
	pc.switch_equip_part("weapon", "kat_27748")
	print("S2 cfg=", (pc._equipment_config["weapon"] as Dictionary).get("id"), " dict=", pc._equip_layer_sprites.get("weapon", {}).keys())
	await process_frame
	print("S3 cfg=", (pc._equipment_config["weapon"] as Dictionary).get("id"), " dict=", pc._equip_layer_sprites.get("weapon", {}).keys())
	quit()
