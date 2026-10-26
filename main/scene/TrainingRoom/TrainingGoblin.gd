extends Goblin
## 道场专用耐打哥布林；保留原AI、真实HurtBox和死亡，不影响洛兰数值。
@export var training_hp: float = 2000.0

func _ready() -> void:
	ground_min_y = 280.0
	ground_max_y = 480.0
	super._ready()
	stats.hp_max = training_hp
	stats.hp = training_hp

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	position = position.clamp(Vector2(40, 280), Vector2(1528, 480))
