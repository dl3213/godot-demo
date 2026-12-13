extends SceneTree
## 独立对象与原生播放器的变换合同：镜像、缩放锚点、旋转、循环和定点朝向。

const ObjectScript := preload("res://main/player/SkillObject.gd")
const Effects := preload("res://main/player/NativeSkillEffects.gd")
var fails: int = 0

class Owner extends Node2D:
	var animated_sprite := AnimatedSprite2D.new()
	var _equip_layer_sprites: Dictionary = {}
	var _anim_speed_normal: float = 1.0
	var _fx_dnf_k := Vector2.ZERO
	var _char_name: String = "GhostKnight_male"
	var current_skill_data: SkillData
	var _native_effect_player: Node2D
	var sounds: Array[String] = []
	func _emit_skill_audio_id(id: String) -> void:
		sounds.append(id)
	func _hitstop_scale() -> float:
		return 1.0

func _initialize() -> void:
	call_deferred("run")

func check(value: bool, message: String) -> void:
	if not value:
		fails += 1
		print("FAIL ", message)

func run() -> void:
	var owner := Owner.new()
	root.add_child(owner)
	var equipment := Node2D.new()
	equipment.name = "Equipment"
	owner.add_child(equipment)
	owner.add_child(owner.animated_sprite)
	owner._native_effect_player = Effects.new()
	owner.add_child(owner._native_effect_player)
	var texture := ImageTexture.create_from_image(Image.create(4, 6, false, Image.FORMAT_RGBA8))
	owner._native_effect_player.set("_cache", {"test|0|2": {"texture": texture, "crop": Vector2(2, 3)}})
	var frame := {"img": "test", "index": 0, "delay": 100, "pos": [10, 20],
		"rate": [-0.5, 2.0], "flip": 3, "rotation": 0.5, "blend": 2,
		"rgba": [255, 128, 64, 255], "sounds": ["WORLD_CAST"]}
	var definition := {"ani": "test.ani", "frames": [frame], "offset": [3, 4],
		"start_ms": 100, "loop": true, "lifetime_ms": 300, "layer": 9999}
	var object := ObjectScript.new()
	owner.add_child(object)
	object.setup(owner, [definition], Vector2(100, 200), -1.0)
	object.set_process(false)
	object.update_at(150)
	var rendered: Array = object.renderer.get("tracks")
	var sprite: Sprite2D = rendered[0].sprite
	check(sprite.visible, "延迟后显示")
	check(sprite.position.is_equal_approx(Vector2(4, 56)), "负缩放同时变换锚点，朝向只镜像一次")
	check(sprite.scale.is_equal_approx(Vector2(0.5, 2)), "保留非等比缩放")
	check(sprite.flip_h and sprite.flip_v, "源 flip 与负缩放、出生朝向组合")
	check(is_equal_approx(sprite.rotation, -0.5), "朝左时反向旋转")
	check(sprite.material != null and sprite.material.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "保留加法材质")
	check(owner.sounds == ["WORLD_CAST"], "世界对象帧音按对象时钟播放一次")
	owner.animated_sprite.flip_h = false
	owner.position += Vector2(500, 0)
	object.update_at(350)
	check(sprite.visible, "有 lifetime 的单帧轨道循环到期前保持显示")
	check(object.global_position.is_equal_approx(Vector2(100, 200)), "世界对象不跟随角色移动")
	check(sprite.position.is_equal_approx(Vector2(4, 56)), "角色转身不改变出生朝向")
	object.update_at(400)
	check(object.is_queued_for_deletion(), "start_ms 加 lifetime 到期销毁")
	check(not sprite.visible and sprite.is_queued_for_deletion(), "对象到期同步隐藏挂在装备树的后层")
	owner.sounds.clear()
	var renderer: Node2D = owner._native_effect_player
	renderer.set("follow_owner_clock", false)
	renderer.call("play_tracks", owner, [
		{"ani": "late", "start_ms": 180, "frames": [{"sounds": ["LATE"]}]},
		{"ani": "split", "start_ms": 100, "frames": [{"sounds": ["MOVED"]}]},
		{"ani": "short", "start_ms": 50, "lifetime_ms": 30,
			"frames": [{"delay": 30, "sounds": ["EARLY"]}, {"sounds": ["EXPIRED"]}]},
	], false, [{"id": "BODY", "time_ms": 120}])
	var detached_paths: Array[String] = ["split"]
	renderer.call("remove_animation_tracks", detached_paths)
	renderer.call("update_at", 200.0)
	renderer.call("update_at", 200.0)
	check(owner.sounds == ["EARLY", "BODY", "LATE"], "跨帧按时间派发一次，取消已移走或过期的轨道帧音")
	owner.queue_free()
	await process_frame
	print("SKILL OBJECT DONE fail=", fails)
	quit(0 if fails == 0 else 1)
