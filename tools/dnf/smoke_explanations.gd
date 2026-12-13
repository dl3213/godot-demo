extends SceneTree
const Data := preload("res://main/ui/dnf/ExplanationData.gd")
const Tips := preload("res://main/ui/dnf/ExplanationTooltip.gd")
var fails := 0
var hud: Node
var tooltip: Node
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok: fails += 1; print("FAIL ",message)
func frames(count: int = 3) -> void:
	for i in count: await process_frame
func hover(control: Control) -> void:
	var event := InputEventMouseMotion.new()
	event.position = control.get_global_rect().get_center()
	event.global_position = event.position
	root.push_input(event,true)
	await frames(16)
func capture(name: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.tmp/tooltips/"+name+".png")
func male_resource_values(player: BasePlayerCharacter) -> void:
	# 当前神迹PVF副本/公共首级原值；流心三式的CD来自cooltime level info指定列。
	# 原始耗蓝用于校验导入，技能说明显示实际生效的消耗。
	var references: Dictionary = {
		"chargecrash": [70, 10.0], "hundredsword": [980, 145.0],
		"standalonewave": [140, 20.0], "tombstonerain": [165, 20.0],
		"flowmind": [20, 0.1], "flowmindone": [30, 5.0],
		"flowmindtwo": [30, 6.5], "flowmindthree": [50, 10.0],
		"weaponcombo": [6, 0.0], "sacrifice": [0, 3.0],
	}
	for slug: String in references:
		var key: String = "skill/swordman/" + slug + ".skl"
		var skill: SkillData = player._build_skill_data(key)
		check(skill != null, "native resource skill exists " + slug)
		if skill == null: continue
		check(int(player._get_skills_json()[key].mp_cost) == int(references[slug][0]), "native first-level MP " + slug)
		check(skill.mp_cost == 0 and Data.skill(player, key).body.contains("MP：0"), "effective zero MP in skill and tooltip " + slug)
		check(is_equal_approx(float(player._get_skills_json()[key].cooldown), float(references[slug][1])), "native dungeon/common cooldown " + slug)
		check(is_zero_approx(skill.cooldown) and Data.skill(player, key).body.contains("冷却时间：0秒"), "effective zero cooldown " + slug)
func command_enabled(player: BasePlayerCharacter, role: String) -> void:
	check(player.is_skill_command_enabled(),"commands enabled globally "+role)
	var before_mp := player.stats.mp
	for key: String in player._get_skills_json():
		check(player.is_skill_command_enabled(key),"every skill command enabled")
		var info := Data.skill(player,key)
		check(not info.body.contains("<null>") and not info.body.contains("<int>") and not info.body.contains("<float"),"all descriptions are safe to render "+key)
	player._change_state(player.State.Stay)
	player.skill_playing = false
	player.current_skill_data = null
	player._skill_roster_loaded = false
	player._build_skill_command_table()
	check(not player._try_cast_by_command("Q"),"command dispatcher ignores unmapped ending key")
	var z_key := str(player._skill_command_table.get("Z",""))
	if z_key.is_empty():
		check(not player._try_cast_by_command("Z"),"role has no pure-Z command "+role)
	else:
		Input.action_press("skill_z")
		player._handle_input()
		check(player.current_skill_data != null and str(player.current_skill_data.skill_id) == z_key,"default Z hand casts "+z_key)
		Input.action_release("skill_z")
		await frames()
		player.skill_playing = false
		player.current_skill_data = null
		player._change_state(player.State.Stay)
		await frames()
	Input.action_press("down")
	Input.action_press("jump")
	player._handle_input()
	check(player.is_backstepping,"down+C hand casts backstep "+role)
	Input.action_release("down")
	Input.action_release("jump")
	player.is_jumping = false
	player.jump_z = 0.0
	player.is_backstepping = false
	player._change_state(player.State.Stay)
	await frames()
	Input.action_press("attack")
	player._handle_input()
	check(player.current_state in player._get_attack_states(),"X still starts normal attack")
	Input.action_release("attack")
	player._change_state(player.State.Stay)
	await frames()
	var bar: Node = hud.get_node("SkillBar")
	var backstep := player._backstep_skill_key()
	check(player.assign_hotbar_skill("skill_q",backstep),"shared active skill can still bind "+role)
	bar.trigger_slot("skill_q")
	check(player.is_backstepping,"hotbar cast remains enabled "+role)
	check(player.stats.mp <= before_mp,"hand cast does not grant extra resources")
func run() -> void:
	root.size = Vector2i(1119,600)
	hud = root.get_node("GameHUD")
	tooltip = hud.get_node("ExplanationTooltip")
	var db := Data.database()
	check(db.items.size() == 199 and db.skills.size() == 733,"current three-role native metadata imported")
	var world := Node2D.new()
	root.add_child(world)
	current_scene = world
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.21,0.28,0.24)
	backdrop.size = Vector2(1119,600)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world.add_child(backdrop)
	for role: String in ["GhostKnight_male","GhostKnight_female","Gunner_female"]:
		var player: BasePlayerCharacter = load("res://main/player/"+role+"/"+role+".tscn").instantiate()
		world.add_child(player)
		await frames(50)
		player.set_process(false)
		hud.bind_player(player)
		var hp := player.stats.hp
		var mp := player.stats.mp
		var inventory: DnfInventoryWindow = player.find_child("DnfInventory",true,false)
		check(inventory != null,"inventory exists "+role)
		if inventory == null: continue
		inventory.show()
		inventory.position = Vector2(80,30)
		inventory._switch_weapon(0)
		await frames()
		var slot: Control = inventory.get_node("BagGrid").get_child(0)
		check(not slot.get("item").is_empty(),"weapon row populated "+role)
		await hover(slot)
		check(tooltip.panel.visible,"actual inventory hover opens rich explanation "+role)
		check(tooltip.panel.get_global_rect().end.x <= 1119 and tooltip.panel.get_global_rect().end.y <= 600,"tooltip clamps to viewport "+role)
		check(not str(tooltip.get("_payload").get("body", "")).is_empty(),"native item body shown "+role)
		await capture(role+"_item")
		var worn: Control = inventory.get_node("Equipment/Weapon")
		await hover(worn)
		check(tooltip.panel.visible,"equipped weapon has same rich explanation")
		inventory.hide()
		await frames()
		check(not tooltip.panel.visible,"closing inventory clears explanation")
		var profile: UserInfoWindow = player.get_node("EquipmentUI/UserInfo")
		profile.show()
		profile.position = Vector2(650,20)
		await frames()
		await hover(profile.get_node("Character/Weapon"))
		check(tooltip.panel.visible,"personal info equipped weapon shares explanation")
		profile.hide()
		var skills: Dictionary = player._get_skills_json()
		var key: String = "skill/swordman/gorecross.skl" if role == "GhostKnight_male" else "skill/atswordman/gorecross.skl" if role == "GhostKnight_female" else "skill/atgunner/flamethrower.skl"
		var info := Data.skill(player,key)
		check(info.title.contains("Lv1"),"explicit reference level")
		check(not info.body.contains("<int>") and not info.body.contains("<float"),"no unexpanded placeholders")
		check(info.body.contains("操作指令") and info.body.contains("冷却时间：0秒"),"skill source command and effective cooldown")
		check(not info.body.contains("已锁定"),"description no longer marks native command locked")
		if role == "GhostKnight_male":
			male_resource_values(player)
			check(info.body.contains("90%") and info.body.contains("149% + 35"),"dungeon first level row chosen, not PvP table")
		var button: Button = load("res://main/ui/dnf/SkillIcon.tscn").instantiate()
		button.position = Vector2(1060,540)
		button.configure(player,key,null,false,"test")
		hud.get_node("SkillBar").add_child(button)
		# Root位置固定到右下角，验证灰色技能和边缘回摆。
		button.global_position = Vector2(1060,540)
		await frames()
		await hover(button)
		check(tooltip.panel.visible and button.disabled,"disabled skill still shows full hover explanation")
		check(tooltip.panel.position.x < button.global_position.x,"right edge moves tooltip to left")
		await capture(role+"_skill")
		var scroll: ScrollContainer = tooltip.get_node("Panel/Content/BodyScroll")
		var wheel := InputEventMouseButton.new()
		wheel.position = button.get_global_rect().get_center()
		wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
		wheel.pressed = true
		root.push_input(wheel,true)
		await frames()
		check(scroll.scroll_vertical > 0 or scroll.get_v_scroll_bar().max_value <= scroll.size.y,"long text remains scrollable")
		if role == "GhostKnight_male":
			var previous_scale_size := root.content_scale_size
			root.content_scale_size = Vector2i(400,300)
			root.size = Vector2i(400,300)
			button.global_position = Vector2(350,245)
			await frames()
			await hover(button)
			var bounds: Rect2 = tooltip.panel.get_global_rect()
			check(bounds.position.x >= 0 and bounds.position.y >= 0 and bounds.end.x <= 400 and bounds.end.y <= 300,"small viewport clamps full panel")
			check(tooltip.get_node("Panel/Content/More").visible,"overflow advertises wheel scrolling")
			wheel.position = button.get_global_rect().get_center()
			root.push_input(wheel,true)
			await frames()
			check(scroll.scroll_vertical > 0,"overflow body actually scrolls")
			root.size = Vector2i(1119,600)
			root.content_scale_size = previous_scale_size
			await frames()
		button.hide()
		await frames()
		check(not tooltip.panel.visible,"hidden source dismisses explanation")
		button.queue_free()
		check(player.stats.hp == hp and player.stats.mp == mp,"description never consumes resources")
		await command_enabled(player,role)
		hud.clear_player()
		player.queue_free()
		await frames()
		check(tooltip.source_control() == null and not tooltip.panel.visible,"character exit clears weak source")
	check(Data.escape("[color=red]X[/color]").begins_with("[lb]color"),"PVF text cannot inject BBCode")
	var unknown := Data.item(null,{"name":"旧物品","equ_path":"missing.equ"})
	check(unknown.body.contains("未提供") and not unknown.body.contains("普通"),"missing source never invents item stats or rarity")
	world.queue_free()
	await frames()
	print("EXPLANATIONS DONE fail=",fails)
	quit(0 if fails == 0 else 1)
