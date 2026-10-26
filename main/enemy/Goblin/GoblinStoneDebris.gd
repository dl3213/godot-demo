extends Node2D
## 原PTL的碎屑图/数量/重力/寿命；散开方向为二维表现适配。
var frames: Array = []
var source: Dictionary = {}
var particles: Array[Dictionary] = []
var age := 0.0

func _ready() -> void:
	var count := int(source["maximum create number"][0])
	for i in count:
		var sprite := Sprite2D.new()
		var frame: Dictionary = frames[randi()%frames.size()]
		sprite.texture = frame.texture
		sprite.position = Vector2(randf_range(-5,5),randf_range(-5,5))
		add_child(sprite)
		particles.append({"sprite":sprite,"velocity":Vector2(randf_range(-47,47),-float(source["move variable 1"][0]))})

func _process(delta: float) -> void:
	age += delta
	var life := float(source["life time"][0])/1000.0
	for particle: Dictionary in particles:
		particle.velocity.y += float(source.gravity[0])*delta
		particle.sprite.position += particle.velocity*delta
		particle.sprite.modulate.a = maxf(0.0,1.0-age/life)
	if age >= life: queue_free()
