class_name Arson extends BaseEnemy

## Arson 閺佸奔姹?- 娴ｈ法鏁?2 鐢冩嚑閸氱濮╅悽?## stats: hp=80, attack=15, move_speed=120, attack_range=80, detection_range=300

@export var attack_range: float = 80.0

@onready var audio_player: AudioStreamPlayer = $AudioStreamPlayer


func _ready() -> void:
	# 閸掓稑缂撻獮鍫曞帳缂冾喖鐫橀幀褏鍋ｉ敍鍫濇躬 super._ready() 閸撳秷顔曠純顕嗙礉绾喕绻氶悩鑸碘偓浣规簚閸欘垵顔栭梻顕嗙礆
	stats = BaseStats.new()
	stats.hp = 80
	stats.hp_max = 80
	stats.attack = 15
	stats.move_speed = 120

	super._ready()

	# 鐠佸墽鐤?HurtBox 閹枫儲婀侀懓鍛潣閹嶇礄閻劋绨?HitBox 鐠侊紕鐣婚惄顔界垼閹躲倗鏁抽敍?	hurt_box.owner_stats = stats

	# 绾扮増鎸掔仦鍌︾窗閺佸奔姹夐張顑跨秼
	collision_layer = 2

	# 閸掓稑缂?SpriteFrames閿涙氨鏁?2 瀵?PNG 閸嬫艾鎳犻崥绋跨础閸斻劎鏁鹃敍?.5s/鐢?= 2fps閿?	_setup_breathing_animation()

	# 濞夈劌鍞?7 娑?AI 閻樿埖鈧緤绱欓幐?StateType 閺嬫矮濡囨い鍝勭碍閿?	ai_state_machine.add_state(AIStateMachine.StateType.IDLE, State_Idle.new())
	ai_state_machine.add_state(AIStateMachine.StateType.PATROL, State_Patrol.new())
	ai_state_machine.add_state(AIStateMachine.StateType.CHASE, State_Chase.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ATTACK, State_Attack.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DAMAGE, State_Damage.new())
	ai_state_machine.add_state(AIStateMachine.StateType.DEATH, State_Death.new())
	ai_state_machine.add_state(AIStateMachine.StateType.ALERT, State_Alert.new())

	# 閸掑洦宕查崚鏉跨窡閺堣櫣濮搁幀?	ai_state_machine.switch_state(AIStateMachine.StateType.IDLE)


func _setup_breathing_animation() -> void:
	## 閻?2 瀵?PNG 閸掓稑缂?SpriteFrames
	## 閹碘偓閺堝濮╅悽璇叉綆娑?2fps閿涘牊鐦＄敮?0.5s閿涘绱濊ぐ銏″灇閸涚厧鎯涢弫鍫熺亯
	var tex1: Texture2D = preload("res://main/enemy/Arson/frame_1.png")
	var tex2: Texture2D = preload("res://main/enemy/Arson/frame_2.png")

	var sf := SpriteFrames.new()
	var anim_names := ["idle", "walk", "run", "attack", "damage", "death", "alert"]
	var looping_anims := ["idle", "walk", "run", "alert"]

	for anim_name in anim_names:
		sf.add_animation(anim_name)
		sf.add_frame(anim_name, tex1, 0.5)
		sf.add_frame(anim_name, tex2, 0.5)
		sf.set_animation_loop(anim_name, anim_name in looping_anims)

	animated_sprite.sprite_frames = sf
	animated_sprite.play("idle")


func die() -> void:
	super.die()
	# 播放死亡音效
	if audio_player and audio_player.stream:
		audio_player.play()
	# 延迟移除敌人（等待死亡音效播放完毕）
	await get_tree().create_timer(1.5).timeout
	queue_free()


