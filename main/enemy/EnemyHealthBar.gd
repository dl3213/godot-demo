extends Node2D
## 共享原生血条；只订阅HP信号，不改变敌人血量或受击规则。
@export var infinite_health := false
var _subject: Node2D
var _sprite: AnimatedSprite2D
var _texture_top := 0.0

func _ready() -> void:
	_bind.call_deferred() # 敌人父节点ready之后，读取最终HP与已加载的待机图。

func _bind() -> void:
	_subject = get_parent() as Node2D
	_sprite = _subject.get_node("AnimatedSprite2D")
	var cfg := ConfigStore.read_dict("res://config/enemy_health_ui.json")
	$Bar.texture_under = DnfRuntimeAssets.packed_img_frame_texture(cfg.npk, cfg.img, int(cfg.under_frame), "CastingUI")
	$Bar.texture_progress = DnfRuntimeAssets.packed_img_frame_texture(cfg.npk, cfg.img, int(cfg.progress_frame), "CastingUI")
	_subject.hp_changed.connect(_hp_changed)
	_subject.died.connect(hide)
	var tex := _sprite.sprite_frames.get_frame_texture("idle", 0)
	_texture_top = float(tex.get_image().get_used_rect().position.y) - (tex.get_height() * 0.5 if _sprite.centered else 0.0)
	_hp_changed(0, _subject.stats.hp, _subject.stats.hp_max)
	_update_position()

func _hp_changed(_old: float, current: float, maximum: float) -> void:
	$Bar.max_value = maxf(maximum, 1.0)
	$Bar.value = maximum if infinite_health else clampf(current, 0, maximum)
	$Value.text = "∞" if infinite_health else "%d / %d" % [ceili(current), ceili(maximum)]
	visible = infinite_health or current > 0

func _process(_delta: float) -> void:
	if is_instance_valid(_sprite): _update_position()

func _update_position() -> void:
	position = Vector2(0, _sprite.position.y + _sprite.offset.y + _texture_top - 10)
