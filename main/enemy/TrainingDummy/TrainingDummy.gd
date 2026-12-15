extends BaseEnemy
## 原生56923沙包，仅无敌训练目标，不启动怪物AI、不累计统计。
var _clips: Dictionary = {}
var _data: Dictionary = {}

func _ready() -> void:
	stats = BaseStats.new()
	super._ready()
	add_to_group("training_targets")
	_data = ConfigStore.read_dict("res://main/scene/HendonMyre/training_room.json")
	stats.hp = 1.0
	stats.hp_max = 1.0
	hurt_box.owner_stats = stats
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	for anim: String in ["idle", "damage"]:
		var source: Array = _data.tracks[_data.dummy[anim]]
		_clips[anim] = source
		frames.add_animation(anim)
		frames.set_animation_speed(anim, 1000.0)
		frames.set_animation_loop(anim, anim == "idle")
		for frame: Dictionary in source:
			var tex: Texture2D = DnfRuntimeAssets.img_frame_texture(frame.img, int(frame.param), "TrainingRoom")
			# 末尾无DELAY的同图控制帧保留最小推进，源数据仍为null。
			frames.add_frame(anim, tex, maxf(1.0,float(frame.delay) if frame.delay != null else 1.0))
	animated_sprite.centered = false
	animated_sprite.sprite_frames = frames
	animated_sprite.frame_changed.connect(_sync_frame)
	animated_sprite.animation_finished.connect(_finish_damage)
	animated_sprite.play("idle")
	_sync_frame()

func _sync_frame() -> void:
	var list: Array = _clips.get(str(animated_sprite.animation), [])
	if list.is_empty(): return
	var frame: Dictionary = list[animated_sprite.frame]
	var decoded: Array = DnfRuntimeAssets.img_frames_by_path(frame.img, "TrainingRoom")
	var entry: Dictionary = decoded[int(frame.param)]
	animated_sprite.offset = Vector2(float(frame.x)+float(entry.x),float(frame.y)+float(entry.y))
	# 身体/受击形状由场景静态保存，播放、受击和换角色均不能覆盖用户微调。

func _on_hurtbox_damage_received(damage: float, _knockback: Vector2) -> void:
	take_damage(damage)

## 持续伤害也遵守训练沙包无限生命，不重播物理受击。
func _apply_health_damage(_amount: float, _source: Node) -> void:
	pass

func take_damage(_amount: float, _source = null) -> void:
	var incoming: Dictionary = hurt_box.current_hit_feedback
	apply_hitstop(HitFeedback.stop_ms(incoming, true, HITSTOP_VICTIM_MS))
	# 独立弹体可声明已接管命中音，其余按敌人共用规则处理。
	if not bool(incoming.get("native", false)) and not bool(incoming.get("has_impact_sfx", false)):
		_play_hit_sfx()
	_flash_hurt()
	animated_sprite.play("damage")
	_sync_frame()

func _finish_damage() -> void:
	if animated_sprite.animation == &"damage":
		animated_sprite.play("idle")
		_sync_frame()
