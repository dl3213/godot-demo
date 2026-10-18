extends SceneTree
## 真实三角色全部武器切换、贴图对拍、卸下重穿与异步抢占；不写角色装备档。
var fails: int = 0
var total: int = 0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, label: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", label)

func verify_weapon(player: Node2D, char_name: String, id: String) -> void:
	var cfg: Dictionary = player.get("_equipment_config").get("weapon", {})
	var layers: Dictionary = cfg.get("layers", {})
	var coords: Dictionary = player.get("_equip_layer_coords").get("weapon", {})
	var textures: Dictionary = player.get("_equip_layer_textures").get("weapon", {})
	var sprites: Dictionary = player.get("_equip_layer_sprites").get("weapon", {})
	var label: String = char_name + "/" + id
	check(str(cfg.get("id")) == id, label + " selected item")
	check(not layers.is_empty(), label + " has layers")
	check(coords.size() == layers.size() and textures.size() == layers.size() and sprites.size() == layers.size(), label + " no stale layers")
	for layer: String in layers:
		var frames: Array = DnfRuntimeAssets.img_frames_by_path(str(layers[layer].get("img", "")), char_name, false)
		var loaded: Dictionary = textures.get(layer, {})
		check(not frames.is_empty() and coords.get(layer, []).size() == frames.size(), label + "/" + layer + " decoded")
		var expected_count: int = 0
		var needed: Dictionary = player.get("_frames_to_load")
		for i in frames.size():
			if int(frames[i].get("width", 0)) > 1 and int(frames[i].get("height", 0)) > 1 and (needed.is_empty() or needed.has(i)) and frames[i].get("image") is Image:
				expected_count += 1
		check(loaded.size() == expected_count, label + "/" + layer + " all drawable frames loaded")
		if frames.is_empty() or loaded.is_empty():
			continue
		var index: int = int(loaded.keys()[0])
		var image: Image = frames[index].get("image")
		var texture: Texture2D = loaded[index]
		check(image != null and image.get_data() == texture.get_image().get_data(), label + "/" + layer + " pixels match current IMG")
	var animator: AnimatedSprite2D = player.get("animated_sprite")
	# 女枪原生Stay空手，武器在攻击动作才显示；不能把原生占位帧误判成缺图。
	var animation: String = "Attack1" if char_name == "Gunner_female" else "Stay"
	animator.play(animation)
	animator.pause()
	var visible_frames: int = 0
	for frame in animator.sprite_frames.get_frame_count(animation):
		animator.frame = frame
		player.call("_on_animated_frame_changed")
		for sprite: Sprite2D in sprites.values():
			if sprite.visible and sprite.texture != null:
				visible_frames += 1
	check(visible_frames > 0, label + " visible in " + animation)
	for path: String in ["EquipmentUI/DnfInventory/Equipment/Preview", "EquipmentUI/UserInfo/Character/Preview"]:
		var preview: Node = player.get_node_or_null(path)
		if preview != null:
			check(preview.get("player") == player, label + " shared preview binding")
	print("WEAPON ", label, " layers=", layers.size(), " ", animation, "-visible=", visible_frames)

func run() -> void:
	var holder: Node2D = Node2D.new()
	root.add_child(holder)
	current_scene = holder
	for char_name: String in ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]:
		var json_path: String = "res://main/player/%s/%s.json" % [char_name, char_name]
		var before: String = ConfigStore.read_text(json_path).sha256_text()
		var player: Node2D = (load("res://main/player/%s/%s.tscn" % [char_name, char_name]) as PackedScene).instantiate()
		holder.add_child(player)
		# 故意在启动的分帧装备加载中切换，再启动新任务；旧任务不能取消/覆盖新任务。
		await process_frame
		var weapons: Dictionary = player.call("_get_equip_db").get("weapon", {})
		var ids: Array = weapons.keys()
		player.call("switch_equip_part", "weapon", str(ids.back()))
		player.call("_start_equip_async_load")
		for frame in 100:
			await process_frame
		check(not player.get("_equip_loading"), char_name + " async load settles")
		verify_weapon(player, char_name, str(ids.back()))
		player.set_process(false)
		player.set_physics_process(false)
		for id: String in ids:
			player.call("switch_equip_part", "weapon", id)
			verify_weapon(player, char_name, id)
			total += 1
			await process_frame
		# 同帧卸下/重穿会重建容器，不能复用待删除节点或残留旧预览纹理。
		player.call("switch_equip_part", "weapon", "")
		check(not player.get("_equip_layer_coords").has("weapon") and not player.has_node("Equipment/Weapon"), char_name + " unequip clears cache/node")
		player.call("switch_equip_part", "weapon", str(ids[0]))
		verify_weapon(player, char_name, str(ids[0]))
		var cfg: Dictionary = player.get("_equipment_config").weapon
		var layer: String = str(cfg.layers.keys()[0])
		# 可预期的单条缺图警告：验证失败路径必须清掉上一件已加载的层。
		var loaded: bool = player.call("_load_equip_layer_runtime", "weapon", layer, cfg, "sprite/missing_weapon_smoke.img")
		check(not loaded, char_name + " missing IMG rejects load")
		check(not player.get("_equip_layer_coords").weapon.has(layer) and not player.get("_equip_layer_textures").weapon.has(layer), char_name + " failure clears preview cache")
		var sprite: Sprite2D = player.get("_equip_layer_sprites").weapon[layer]
		check(sprite.texture == null and not sprite.visible, char_name + " failure clears world sprite")
		player.call("switch_equip_part", "weapon", str(ids[0]))
		verify_weapon(player, char_name, str(ids[0]))
		check(ConfigStore.read_text(json_path).sha256_text() == before, char_name + " does not write player JSON")
		player.queue_free()
		await process_frame
	holder.queue_free()
	await process_frame
	check(total == 103, "all 103 weapon entries covered")
	print("WEAPON SWITCH DONE items=", total, " fail=", fails)
	quit(fails)
