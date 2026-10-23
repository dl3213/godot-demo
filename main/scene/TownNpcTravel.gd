extends Node

## NPC区域传送菜单；配置提供目标，不改变既有NPC摆位。
var _scene: Node2D
var _spec: Dictionary
var _menu: PopupMenu


func setup(scene: Node2D,spec: Dictionary) -> void:
	_scene = scene
	_spec = spec
	for npc in scene.get_node("NpcContainer").get_children():
		if int(float(npc.get_meta("npc_id",-1))) != int(spec["npc"]): continue
		var sprite := npc.get_node("Sprite") as AnimatedSprite2D
		var texture := sprite.sprite_frames.get_frame_texture("idle",0)
		var used := texture.get_image().get_used_rect()
		var left := float(texture.get_width()-used.end.x) if sprite.flip_h else float(used.position.x)
		var hit := Control.new()
		hit.name = "TravelInteraction"
		hit.position = sprite.position+Vector2(left,float(used.position.y))
		hit.size = Vector2(used.size)
		hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		hit.mouse_filter = Control.MOUSE_FILTER_STOP
		npc.add_child(hit)
		npc.set_meta("npc_travel_action", _on_selected.bind(0))
		npc.set_meta("npc_travel_label", "区域传送："+str(_spec["label"]))
		hit.gui_input.connect(_on_input)
		return
	push_warning("TownNpcTravel: configured NPC missing: %d" % int(spec["npc"]))


func _on_input(event: InputEvent) -> void:
	if _scene.get("_transitioning") or not (event is InputEventMouseButton): return
	var click := event as InputEventMouseButton
	if not click.pressed or click.button_index != MOUSE_BUTTON_LEFT: return
	if _menu == null:
		_menu = PopupMenu.new()
		_menu.name = "RegionalTravelMenu"
		_menu.add_item("区域传送："+str(_spec["label"]),0)
		_menu.id_pressed.connect(_on_selected)
		add_child(_menu)
	_menu.position = _scene.get_window().position+Vector2i(_scene.get_viewport().get_mouse_position())
	_menu.popup()
	get_viewport().set_input_as_handled()


func _on_selected(_id: int) -> void:
	if _scene.get("_transitioning"): return
	_scene.set("_transitioning",true)
	call_deferred("_perform")


func _perform() -> void:
	var target := ConfigStore.read_dict(str(_spec["target_config"]))
	var aid := int(_spec["target_area"])
	var path: String = target["area_scenes"][str(aid)]
	var scene := load(path) as PackedScene
	if scene == null:
		_scene.set("_transitioning",false)
		push_error("TownNpcTravel: target scene missing: "+path)
		return
	var land: Array = _spec["land"]
	Global.player_spawn_override = Vector2(float(land[0]),float(land[1]))
	SceneManager.goto(scene.instantiate(),str(target["scene_package"]).to_lower()+"_area%d" % aid)
