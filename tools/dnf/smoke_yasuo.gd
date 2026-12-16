extends SceneTree
## 独立风剑机制回放。--play 进入手动练习，不写当前角色、不修改城镇。
const Player := preload("res://main/player/Yasuo/Yasuo.gd")
const SCENE := preload("res://main/player/Yasuo/Yasuo.tscn")
const DUMMY := preload("res://main/enemy/TrainingDummy/TrainingDummy.tscn")
var actor: Player
var stage: Node2D
var hits := 0
var fail := 0
var sounds: Dictionary = {}
var cues: Array[String] = []


func _audio_assets() -> void:
	var path := Player.Audio.ROOT
	var entries: Dictionary = ConfigStore.read_dict(path+"audio.json").clips
	var valid := entries.size() == 113
	var voices := 0
	var active := 0
	for id: String in entries:
		var wav: AudioStreamWAV = Player.Audio._clips.get(id)
		if id.begins_with("vo_"):
			voices += 1
			valid = valid and entries[id].language == "zh_CN" and not str(entries[id].text).is_empty()
			if entries[id].group in ["riven","yi","ninja"]:
				wav = AudioStreamWAV.load_from_file(path+id+".wav")
			else:
				active += 1
				valid = valid and Player.Audio._captions.get(id) == entries[id].text
		valid = valid and wav != null and wav.mix_rate == 44100 and wav.get_length() > 0
		valid = valid and FileAccess.get_sha256(path+id+".wav") == entries[id].sha256
	_check(valid and voices==84 and active==70,"113 段音频的哈希与采样率，84 段中文配音中 70 段绑定字幕")
	var flute: AudioStreamWAV = Player.Audio._clips.get("flute")
	_check(flute != null and flute.loop_mode == AudioStreamWAV.LOOP_FORWARD and flute.loop_end == 387417,"笛声整句循环")



func _record_sound(stream: AudioStream, _volume: float, _pan: float) -> void:
	if stream is AudioStreamWAV and stream.get_length() > 0:
		sounds[stream.get_instance_id()] = true


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		fail += 1
		push_error("FAIL " + label)
	else:
		print("OK ",label)


func _ticks(n: int) -> void:
	for i in n:
		await physics_frame


func _dummy(x: float, y: float) -> BaseEnemy:
	var d := DUMMY.instantiate() as BaseEnemy
	d.position = Vector2(x,y)
	stage.add_child(d)
	d.hurt_box.damage_received.connect(func(_amount: float, _push: Vector2) -> void: hits += 1)
	return d


func _press(action: String) -> void:
	Input.action_press(action)
	await _ticks(1)
	Input.action_release(action)
	await _ticks(1)


## 通过沙袋实收的伤害与暴击标记验证被动。测试副本只改自身的初始暴击率。
func _passive_damage(a: BaseEnemy, b: BaseEnemy, hud: Node) -> void:
	actor = SCENE.instantiate()
	actor.position = Vector2(240,385)
	stage.add_child(actor)
	hud.ensure_bound(actor)
	actor._chr_attributes = actor._chr_attributes.duplicate(true)
	var attrs: Dictionary = actor._chr_attributes.initial_value
	var base := float(actor.stats.attack)
	a.position = Vector2(325,385)
	b.position = Vector2(825,490)
	var damage: Array[float] = []
	var crit: Array[bool] = []
	var record := func(amount: float, _push: Vector2) -> void:
		damage.append(amount)
		crit.append(a.hurt_box.current_hit_feedback.get("critical",false))
	a.hurt_box.damage_received.connect(record)
	await _ticks(4)
	attrs["physical critical hit"] = 0
	await _press("skill_z")
	await _ticks(99)
	_check(damage.size() == 1 and not crit[0] and is_equal_approx(damage[0],20+base*1.05),"斩钢闪未暴击时的固定和攻击力伤害")
	attrs["physical critical hit"] = 50
	await _press("skill_z")
	await _ticks(99)
	_check(damage.size() == 2 and crit[1] and is_equal_approx(damage[1],20+base*1.05*1.9),"双倍暴击率到达上限，固定伤害不参与暴击")
	attrs["physical critical hit"] = 75
	var power := base+25
	await _press("skill_z")
	await _ticks(18)
	_check(damage.size() == 3 and crit[2] and is_equal_approx(damage[2],20+power*1.05*1.9) and actor.stats.attack == base,"旋风计入溢出暴击转攻且不污染基础值")
	actor.try_cast_skill_key("crown")
	await _ticks(65)
	_check(damage.size() == 6 and not crit[3] and not crit[4] and not crit[5],"追击三斩不继承斩钢闪的暴击回调")
	actor._receive(0,Vector2.ZERO)
	_check(actor.stats.mp == actor.stats.mp_max and actor.shield == 0,"零伤害不会消耗满风势")
	await _press("attack")
	await _ticks(24)
	_check(damage.size() == 7 and crit[6] and is_equal_approx(damage[6],power*2.15),"追击后强化暴击实伤")
	actor.try_cast_skill_key("pass")
	actor.try_cast_skill_key("pierce")
	await _ticks(26)
	_check(damage.size() == 9 and not crit[7] and crit[8] and is_equal_approx(damage[8],20+power*1.05*2.15),"踏前斩不暴击，环斩只强化攻击力部分")
	await _ticks(850)
	_check(actor.edge_time == 0 and actor.animated_sprite.animation == &"idle","追击强化结束且收刀完成")
	a.position = actor.position+Vector2(-80,0)
	actor.playable.facing_right = false
	await _ticks(3)
	await _press("attack")
	await _ticks(20)
	_check(damage.size() == 10 and crit[9] and is_equal_approx(damage[9],power*1.9),"强化到期后普攻恢复基础暴击倍率")
	a.hurt_box.damage_received.disconnect(record)
	actor.queue_free()
	await _ticks(2)


func _transitions(a: BaseEnemy, b: BaseEnemy, hud: Node) -> void:
	actor = SCENE.instantiate()
	actor.position = Vector2(240,385)
	stage.add_child(actor)
	hud.ensure_bound(actor)
	a.position = Vector2(322,385)
	b.position = Vector2(735,385)
	await _ticks(3)
	var before := hits
	actor.try_cast_skill_key("pass")
	actor.try_cast_skill_key("pierce")
	await _ticks(16)
	_check(actor.motion == "spin" and hits == before+2 and actor.wind == 1,"EQ 落点第一帧完成环斩")
	await _ticks(20)
	await _press("attack")
	_check(actor.motion == "idle","环斩半秒内不启动普攻")
	await _ticks(10)
	await _press("attack")
	_check(actor.motion == "cut","环斩半秒后可普攻")
	await _ticks(24)
	Input.action_press("right")
	await _ticks(4)
	_check(actor.animated_sprite.animation == &"walk_drawn","战斗后持刀移动")
	Input.action_release("right")
	await _ticks(245)
	_check(actor.animated_sprite.animation == &"sheathe","持刀待机自然接回收刀")
	actor.try_cast_skill_key("screen")
	await _ticks(2)
	var wall_origin := actor.position
	Input.action_press("left")
	await _ticks(6)
	Input.action_release("left")
	var first := actor.field.wall_x
	_check(actor.position.x < wall_origin.x and first > wall_origin.x and actor.motion == "wall","收刀可打断，逆向移动不改变风墙方向")
	actor.try_cast_skill_key("pierce")
	await _ticks(2)
	_check(actor.motion == "thrust_b" and actor.field.wall_time > 0,"风墙出手后可提前接第二刺")
	await _ticks(33)
	var second := actor.field.wall_x
	await _ticks(42)
	_check(second > first and actor.field.wall_x > second and actor.field.wall_x-second < 5,"风墙前推后继续慢漂")
	# 转入追击末段才飞起的第二目标也应被收尾斩命中。
	a.position = actor.position+Vector2(100,0)
	b.position = a.position+Vector2(68,0)
	await _ticks(2)
	actor.field.lift(a)
	actor.try_cast_skill_key("crown")
	await _ticks(53)
	actor.field.lift(b)
	await _ticks(2)
	_check(actor.field.lifts.get(b,{}).get("held",false),"追击末段追加捕获")
	before = hits
	await _ticks(10)
	_check(hits == before+2 and b.airborne_height == 0,"收尾斩结算晚到目标")
	actor.queue_free()
	await _ticks(2)


## 远处旋风击飞，借近处另一排目标穿行，再把预存环斩带到追击落点。
## 只通过输入触发，保留真实冷却、飞行时间和滞空时长。
func _chase(a: BaseEnemy, b: BaseEnemy, hud: Node) -> void:
	actor = SCENE.instantiate()
	actor.position = Vector2(340,385)
	stage.add_child(actor)
	hud.ensure_bound(actor)
	var bar: Node = hud.get("_skill_bar")
	a.position = Vector2(435,385)
	b.position = Vector2(460,385)
	await _ticks(4)
	for i in 2:
		bar.trigger_slot("skill_q")
		await _ticks(100)
	_check(actor.wind == 2,"追击准备两次命中")
	a.position = Vector2(460,430)
	b.position = Vector2(875,385)
	var before := hits
	bar.trigger_slot("skill_q")
	await _ticks(68)
	_check(b.airborne_height > 0 and a.airborne_height == 0 and hits == before+1,"远端击飞不波及借位目标")
	_check(not actor.is_skill_hotbar_enabled("pierce"),"穿行前仍有突刺冷却")
	bar.trigger_slot("skill_e")
	await _ticks(11)
	_check(actor.motion == "dash" and actor.field.marks.has(a) and hits == before+2,"穿行实际接触后标记近端目标")
	var remain := float(actor.cooldowns.pierce)
	_check(remain > 0 and remain < 0.5 and actor.is_skill_hotbar_enabled("pierce"),"仅穿行时提前开放短冷却")
	bar.trigger_slot("skill_q")
	bar.trigger_slot("skill_r")
	await _ticks(2)
	_check(actor.motion == "finish" and actor.position.x > b.position.x,"同帧环斩追击移至远端身后")
	_check(actor.wind == 1 and hits == before+3,"环斩落点单次命中且追击后留一层风")
	_check(is_equal_approx(actor.cooldowns.pierce,1.6+remain-2.0/Engine.physics_ticks_per_second),"环斩保留提前施放的剩余冷却")
	await _ticks(64)
	_check(hits == before+6 and actor.wind == 1 and b.airborne_height == 0,"三斩结束释放目标且保留新蓄风")
	b.position = Vector2(820,385)
	await _ticks(3)
	bar.trigger_slot("skill_e")
	await _ticks(22)
	_check(actor.motion == "idle" and hits == before+7 and actor.dash_stacks == 2,"反向再穿无残留环斩且连续穿行增层")
	actor.queue_free()
	await _ticks(2)


func _missed_chase(a: BaseEnemy, b: BaseEnemy, hud: Node) -> void:
	actor = SCENE.instantiate()
	actor.position = Vector2(680,385)
	stage.add_child(actor)
	hud.ensure_bound(actor)
	a.position = Vector2(566,385)
	b.position = Vector2(268,385)
	await _ticks(3)
	var before := hits
	Input.action_press("left")
	await _press("skill_z")
	Input.action_release("left")
	_check(actor.motion == "dash" and not actor.facing_right,"左方向接 Z 向左穿行")
	await _ticks(5)
	# 将追击请求精确放在最后一个浮空步，下一次物理步先落地再消费指令。
	actor.field.lift(b,false,0.5/Engine.physics_ticks_per_second)
	_check(actor.try_cast_skill_key("pierce") and actor.try_cast_skill_key("crown"),"落地前一帧接收追击请求")
	await _ticks(34)
	_check(not actor.cooldowns.has("crown") and b.airborne_height == 0 and actor.position.x > 480,"已落地不传送且不扣追击冷却")
	_check(hits == before+2 and actor.wind == 1 and actor.motion == "idle","追击取消后在原穿行落点正常环斩")
	_check(not actor.is_skill_hotbar_enabled("pierce"),"穿行结束未错误清空突刺冷却")
	Input.action_press("down")
	await _press("skill_space")
	Input.action_release("down")
	_check(actor.field.wall_time > 0 and actor.field.wall_sign < 0,"下接空格向左立障")
	await _ticks(20)
	var hp := actor.stats.hp
	var strike := HitBox.new()
	strike.damage = 40
	stage.add_child(strike)
	actor._hurt_box_node().receive_hit(strike,true)
	await _ticks(2)
	_check(actor.stats.hp == hp-40 and actor.motion == "hurt","风障不免疫近身命中")
	await _ticks(35)
	Input.action_press("down")
	await _press("jump")
	Input.action_release("down")
	_check(actor.is_backstepping and actor.jump_z > 0,"下接 C 进入通用后跳")
	var takeoff := actor.position
	await _ticks(ceili(actor.BACKSTEP_DURATION*Engine.physics_ticks_per_second)+1)
	_check(actor.position.x > takeoff.x and actor.position.y == takeoff.y and not actor.is_jumping,"向左时反向后跳，起跳到落地纵深不变")
	actor.queue_free()
	await _ticks(2)


func _aim_and_speech(a: BaseEnemy, b: BaseEnemy, hud: Node) -> void:
	actor = SCENE.instantiate()
	actor.position = Vector2(320,375)
	stage.add_child(actor)
	hud.ensure_bound(actor)
	a.position = actor.position+Vector2(20,45)
	b.position = Vector2(930,375)
	await _ticks(3)
	var before := hits
	actor.try_cast_skill_key("pass")
	await _ticks(22)
	_check(hits == before+1 and actor.field.marks.has(a) and actor.dash_stacks==1,"贴身错排穿行只命中一次并挂标记")
	a.position = actor.position+Vector2(158,0)
	b.position = actor.position-Vector2(56,0)
	await _ticks(2)
	actor.field.lift(a)
	actor.field.lift(b)
	_check(actor.field.nearest(actor,-1,true) == b,"向左可反向选择追击")
	actor.try_cast_skill_key("crown")
	await _ticks(5)
	_check(actor.field.lifts[a].held and not actor.field.lifts[b].held,"追击优先选择前方浮空目标")
	var audio := actor.cues
	_check(audio._bubble.visible and audio._label.text == Player.Audio._captions.vo_finish_1,"追击语音取代穿行喊声")
	await _ticks(136)
	_check(not audio._bubble.visible,"语音结束自动收起气泡")
	var heard: Array[String] = []
	audio.cue_played.connect(heard.append)
	actor.position.x = 120
	Input.action_press("right")
	await _ticks(39)
	Input.action_release("right")
	_check(heard.size()==1 and heard[0].begins_with("vo_move") and audio._bubble.visible,"持续移动触发一次中文台词")
	actor.try_cast_skill_key("pierce")
	await _ticks(4)
	_check(audio._label.text==Player.Audio._captions.vo_q_1 and audio._bubble.visible,"出招打断移动语音并更新气泡")
	actor.queue_free()
	await _ticks(2)


func _run() -> void:
	stage = Node2D.new()
	root.add_child(stage)
	current_scene = stage
	actor = SCENE.instantiate()
	actor.position = Vector2(375,385)
	stage.add_child(actor)
	var hud := root.get_node("GameHUD")
	hud.ensure_bound(actor)
	var a := _dummy(463,385)
	var b := _dummy(525,385)
	if "--play" in OS.get_cmdline_user_args():
		_dummy(730,399)
		return
	# 固定帧无窗口回放比声卡时钟快，记录实际派发的音频流，避免退出时仍在播放。
	var bus := root.get_node("EventBus")
	var playback := Callable(root.get_node("AudioManager"),"_on_sfx_play_stream")
	bus.sfx_play_stream.disconnect(playback)
	bus.sfx_play_stream.connect(_record_sound)
	_audio_assets()
	actor.cues.cue_played.connect(cues.append)
	var far := _dummy(453,480)
	await _ticks(4)
	_check(actor.get_hotbar().size() == 4 and hud.get("_player") == actor,"快捷栏绑定")
	_check(not actor.try_cast_skill_key("crown"),"地面禁止追击")
	var bar: Node = hud.get("_skill_bar")
	bar.trigger_slot("skill_q")
	await _ticks(25)
	_check(hits == 2 and actor.wind == 1 and far.airborne_height == 0,"同排两目标一次积风，异排无伤")
	_check(not actor.fx._aura.visible and not actor.fx._guard.visible,"一层积风无风罩")
	_check(cues == ["thrust","vo_q_1","thrust_hit"],"同排两目标只播一次突刺命中")
	_check(not actor.try_cast_skill_key("pierce"),"斩钢闪冷却")
	await _ticks(77)
	await _press("skill_z")
	await _ticks(100)
	_check(hits == 4 and actor.wind == 2,"手搓 Z 命中蓄满")
	_check(actor.fx._aura.visible and not actor.fx._guard.visible,"二层积风只出现贴身风罩")
	_check(cues.count("charged") == 1 and actor.cues._wind >= 0 and cues.count("thrust_hit") == 1,"二刺切入独立六秒风声")
	var icon := hud.get_node("SkillBar/Slots/SlotQ/Icon").texture as CanvasTexture
	_check(icon.diffuse_texture == actor.Effects.icon("storm"),"Q 蓄满切换旋风图标")
	bar.trigger_slot("skill_q")
	await _ticks(20)
	_check(hits == 6 and a.airborne_height > 0 and b.airborne_height > 0 and actor.wind == 0,"贯穿旋风逐个击飞")
	_check(not actor.fx._aura.visible and actor.fx._cyclone.visible and actor.fx._cyclone.global_position.x == actor.vortex.lane.global_position.x,"释放后风罩散开，旋风跟随飞行物")
	_check(actor.cues._wind == -1 and not cues.has("wind_end") and cues.count("storm_hit") == 1 and cues.has("vo_storm_1"),"消耗风声、旋风多目标去重")
	_check(icon.diffuse_texture == actor.Effects.icon("pierce"),"放出旋风后还原 Q 图标")
	Input.action_press("up")
	await _press("skill_z")
	Input.action_release("up")
	_check(actor.motion == "finish","手搓上接 Z 浮空追击")
	await _ticks(32)
	_check(actor.motion == "finish" and a.airborne_height > 80 and b.airborne_height > 80,"群体滞空")
	await _ticks(30)
	_check(hits == 12 and a.airborne_height == 0 and b.airborne_height == 0 and actor.edge_time > 0,"三段群体斩和落地")
	_check(cues.count("finish") == 1 and cues.count("finish_end") == 1 and cues.has("vo_finish_1"),"群体追击切入、喊声和落地分离")
	_check(actor.stats.mp == actor.stats.mp_max,"追击补满风势")
	var hp := actor.stats.hp
	var strike := HitBox.new()
	strike.damage = 60
	stage.add_child(strike)
	actor._hurt_box_node().receive_hit(strike,true)
	await _ticks(2)
	_check(actor.fx._guard.visible and not actor.fx._cyclone.visible,"护盾出现且离手旋风已消失")
	_check(actor.stats.hp == hp and actor.shield == 120 and actor.stats.mp == 0,"护盾吸收首击")
	await _ticks(62)
	_check(actor.shield == 0 and not actor.fx._guard.visible,"盾和球面到时同时消失")
	actor.position = Vector2(375,385)
	actor.playable.facing_right = true
	await _ticks(2)
	_check(actor.try_cast_skill_key("pass") and actor.try_cast_skill_key("pierce"),"同帧穿行接刺")
	await _ticks(40)
	_check(actor.position.x > a.position.x and actor.wind == 1 and hits == 15 and actor.dash_stacks == 1,"穿敌和环斩独立判定")
	_check(cues.count("dash_hit") == 1 and cues.count("spin_hit") == 1 and not cues.has("vo_dash_1"),"预存 EQ 不叠加两次喊声")
	_check(actor.field.marks.has(a) and not actor.field.marks.has(b),"穿行逐目标锁定")
	_check(actor.try_cast_skill_key("screen"),"施放风障")
	await _ticks(20)
	var stone := GoblinStone.new()
	stone.position = actor.position + Vector2(190,-60)
	stone.velocity = Vector2(-470,0)
	stage.add_child(stone)
	await _ticks(35)
	_check(actor.fx._wall.visible and actor.fx._blocked == 1 and absf(actor.fx._wall.global_position.x-actor.field.wall_x) < 0.01,"风墙跟随拦截位置并响应挡弹")
	_check(not is_instance_valid(stone) and actor.field.blocked == 1 and actor.stats.hp == hp,"拦截哥布林投石")
	await _ticks(205)
	_check(actor.field.wall_time == 0 and not actor.fx._wall.visible and actor.wind == 1,"四秒风障结束，六秒蓄风仍在")
	await _ticks(100)
	_check(actor.wind == 0 and not actor.field.marks.has(a),"蓄风与穿行标记到期")
	actor.position = Vector2(805,385)
	_check(not actor.try_cast_skill_key("pass"),"前方无敌人不能穿行")
	bar.trigger_slot("skill_q")
	await _ticks(26)
	_check(actor.wind == 0 and hits == 15,"空挥不蓄风")
	_check(cues.has("wall") and cues.has("vo_wall_1") and cues.count("thrust_hit") == 1,"风墙、语音与空挥无命中音")
	var flow_before := actor.stats.mp
	Input.action_press("right")
	await _ticks(10)
	Input.action_release("right")
	await _ticks(2)
	_check(actor.stats.mp > flow_before,"移动按路程蓄盾")
	actor.position = Vector2(375,385)
	actor.playable.facing_right = true
	await _ticks(3)
	var before := hits
	await _press("attack")
	await _ticks(6)
	await _press("attack")
	await _ticks(16)
	await _press("attack")
	await _ticks(19)
	await _press("attack")
	await _ticks(48)
	_check(hits == before+4,"X 四连每段独立结算")
	await _press("jump")
	await _ticks(12)
	_check(actor.is_jumping and actor.animated_sprite.position.y < -100,"C 跳跃高度与纵深分离")
	await _ticks(9)
	before = hits
	await _press("attack")
	_check(actor.motion == "air","下落中 X 切换空中攻击")
	await _ticks(19)
	_check(hits == before+1,"下落攻击落地前只命中一次")
	_check(not actor.is_jumping and actor.position.y == 385,"原行落地")
	await _press("skill_z")
	await _ticks(100)
	await _press("skill_z")
	await _ticks(100)
	bar.trigger_slot("skill_e")
	await _ticks(5)
	bar.trigger_slot("skill_q")
	await _ticks(21)
	_check(a.airborne_height > 0 and b.airborne_height > 0 and actor.wind == 0,"穿行中接蓄满环斩击飞")
	_check(cues.count("spin_storm_hit") == 1 and not cues.has("vo_dash_1"),"穿行命中后接蓄满环斩，独立命中录音且不抢喊声")
	var initial := a.position
	actor.queue_free()
	await _ticks(2)
	_check(a.position == initial and a.airborne_height == 0 and b.airborne_height == 0,"角色出树释放浮空")
	await _chase(a,b,hud)
	await _missed_chase(a,b,hud)
	await _transitions(a,b,hud)
	await _passive_damage(a,b,hud)
	await _aim_and_speech(a,b,hud)
	actor = SCENE.instantiate()
	actor.position = Vector2(375,385)
	stage.add_child(actor)
	hud.ensure_bound(actor)
	await _ticks(3)
	cues.clear()
	actor.cues.cue_played.connect(cues.append)
	a.position = actor.position+Vector2(85,0)
	await _press("skill_z")
	await _ticks(100)
	await _press("skill_z")
	await _ticks(42)
	actor._flow(actor.stats.mp_max)
	actor._hurt_box_node().receive_hit(strike,true)
	await _ticks(20)
	_check(actor.fx._guard.visible and actor.fx._aura.visible and actor.wind == 2,"护盾和积风可同时存在")
	await _ticks(51)
	_check(not actor.fx._guard.visible and actor.fx._aura.visible,"护盾消散不影响积风")
	await _ticks(262)
	_check(actor.wind == 0 and cues.count("wind_end") == 1 and actor.cues._wind == -1,"蓄满后自然过期只播一次尾音")
	await _press("right")
	await _ticks(2)
	Input.action_press("right")
	await _ticks(6)
	_check(actor.motion == "run" and actor.position.x > 375,"双击方向键奔跑")
	Input.action_release("right")
	await _ticks(4)
	actor.field.lift(a)
	strike.damage = actor.stats.hp_max*2
	actor._hurt_box_node().receive_hit(strike,true)
	await _ticks(8)
	_check(actor.stats.hp == 0 and actor.motion == "down" and actor.animated_sprite.frame > 0 and a.airborne_height == 0 and not actor.try_cast_skill_key("pierce"),"死亡释放目标并停止出招")
	_check(cues.has("death") and cues[-1].begins_with("vo_death") and actor.cues._bubble.visible,"倒地物音与语音分轨")
	_check(sounds.size() >= 9,"技能和命中音频流有效")
	bus.sfx_play_stream.disconnect(_record_sound)
	bus.sfx_play_stream.connect(playback)
	stage.queue_free()
	await _ticks(3)
	# 等待声卡消费已停止的语音声部。
	var until := Time.get_ticks_msec()+160
	while Time.get_ticks_msec() < until:
		OS.delay_msec(5)
		await process_frame
	print("YASUO DONE fail=",fail)
	quit(fail)
