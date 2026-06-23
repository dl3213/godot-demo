
extends CharacterBody2D


@export var SPEED = 300.0
@export var JUMP_VELOCITY = -400.0
const MOVE_SPEED = 3.0

func _ready() -> void:
	log.info("Nancy Lee is ready") 
	pass

func _process(delta: float) -> void:
	get_input()
	update_amimation()
	
	var collision = get_last_slide_collision() #最后一次碰撞体积
	if(collision):
		pass
		
	move_and_slide()
	pass

func get_input() -> void:
	var move_vector: Vector2 = Input.get_vector("ui_left","ui_right","ui_up","ui_down")
	velocity = move_vector * SPEED
	pass
	
func update_amimation() -> void:
	if(velocity.x) > 0 : 
		$NancyLee.set_flip_h(false)
		$AnimationPlayer.play("move_right", MOVE_SPEED)
	if(velocity.x) < 0 :
		$NancyLee.set_flip_h(true)
		$AnimationPlayer.play("move_left", MOVE_SPEED) 
	if(velocity == Vector2(0, 0)):
		$AnimationPlayer.play("idle")
	pass
