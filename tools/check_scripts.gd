extends SceneTree

## 强校验脚本：**强制 load 关键脚本与场景**并枚举 @tool 调试节点的导出属性。
##
## 为什么需要它：`Godot --headless --path . --quit` **不会解析未被加载的脚本/场景**，
## 所以它对 `main/player/*.gd` 这类"只有打开场景才会用到的脚本"报不出错误。
## 实测漏网案例（2026-09-13）：`HitboxDebug.gd` 的 `@export_enum("C1:四角(s0,s1)-…")` 标签里
## 含逗号 → 编辑器里 Parser Error、脚本整个加载不了、Inspector 里看不到任何导出属性，
## 而 `--quit` 那一遍一直是 "compile clean"。
##
## 用法（cwd=项目根）：
##   Godot --headless --path . --script tools/check_scripts.gd
##
## 判据：全部 OK 且 `DONE fail=0`（退出码 0）；任何 FAIL / ⚠ / Parser Error / SCRIPT ERROR 都要处理。

const SCRIPTS := [
	"res://common/DnfImgDecoder.gd",
	"res://tools/dnf/smoke_runtime_assets.gd",
	"res://tools/dnf/smoke_male_job_assets.gd",
	"res://tools/dnf/smoke_skill_object.gd",
	"res://main/player/GhostKnight_male/MaleNativeAttackObject.gd",
	"res://main/player/SkillWarmup.gd",
	"res://main/player/GhostKnight_male/FrenzyNormalAttack.gd",
	"res://tools/dnf/smoke_frenzy_normal.gd",
	"res://tools/dnf/smoke_combat_impact.gd",
	"res://main/combat/CombatImpact.gd",
	"res://main/combat/CombatCamera.gd",
	"res://tools/dnf/smoke_hit_feedback.gd",
	"res://main/combat/HitFeedback.gd",
	"res://main/player/Gunner_female/GunnerAirAttack.gd",
	"res://tools/dnf/smoke_normal_attack_rebuild.gd",
	"res://tools/dnf/smoke_explanations.gd",
	"res://main/ui/dnf/ExplanationData.gd",
	"res://main/ui/dnf/ExplanationTooltip.gd",
	"res://tools/dnf/smoke_goblin_ai.gd",
	"res://main/enemy/Goblin/GoblinStoneDebris.gd",
	"res://tools/dnf/smoke_buff_cast_ui.gd",
	"res://tools/dnf/smoke_skill_followups.gd",
	"res://main/player/Gunner_female/GunnerRobot.gd",
	"res://main/enemy/EnemyHealthBar.gd",
	"res://main/player/BuffCastIndicator.gd",
	"res://main/scene/TrainingRoom/TrainingGoblin.gd",
	"res://tools/dnf/smoke_combat_feedback.gd",
	"res://tools/dnf/smoke_training_goblins.gd",
	"res://tools/dnf/smoke_male_object_collisions.gd",
	"res://main/player/GhostKnight_male/MaleSkillObject.gd",
	"res://tools/dnf/smoke_basic_collisions.gd",
	"res://main/player/Gunner_female/GunnerProjectile.gd",
	"res://main/player/Gunner_female/GunnerShotVisual.gd",
	"res://main/player/Gunner_female/GunnerNormalAttack.gd",
	"res://main/player/FemaleBasicSkills.gd",
	"res://tools/dnf/smoke_female_basic_skills.gd",
	"res://tools/dnf/smoke_female_job_skills.gd",
	"res://tools/dnf/smoke_gunner_job_skills.gd",
	"res://tools/dnf/smoke_awakening_cutins.gd",
	"res://tools/dnf/smoke_gunner_normal_attack.gd",
	"res://tools/dnf/smoke_normal_attack_cancel.gd",
	"res://main/scene/TrainingRoom/TrainingExitMenu.gd",
	"res://tools/dnf/smoke_training_room.gd",
	"res://main/scene/TrainingRoom/TrainingRoom.gd",
	"res://main/scene/TrainingRoom/TrainingVisual.gd",
	"res://main/enemy/TrainingDummy/TrainingDummy.gd",
	"res://main/npc/NpcInteraction.gd",
	"res://tools/dnf/smoke_npc_interactions.gd",
	"res://main/player/NormalAttackAfterimage.gd",
	"res://main/player/GhostKnight_male/MaleBasicSkills.gd",
	"res://main/player/SkillControllerBase.gd",
	"res://main/player/SkillGrab.gd",
	"res://main/player/SkillBuffs.gd",
	"res://main/player/SkillObject.gd",
	"res://main/ui/GameHUD/BuffBar.gd",
	"res://tools/dnf/smoke_buff_bar.gd",
	"res://main/player/GhostKnight_male/SwordSoulSkills.gd",
	"res://main/player/GhostKnight_male/BerserkerSkills.gd",
	"res://main/player/GhostKnight_male/BloodMarble.gd",
	"res://main/player/GhostKnight_male/SoulBenderSkills.gd",
	"res://main/player/GhostKnight_male/AsuraSkills.gd",
	"res://tools/dnf/smoke_male_basic_skills.gd",
	"res://tools/dnf/smoke_male_skill_warmup.gd",
	"res://tools/dnf/smoke_swordsoul_control.gd",
	"res://tools/dnf/smoke_berserker_control.gd",
	"res://tools/dnf/smoke_soulbender_control.gd",
	"res://tools/dnf/smoke_asura_control.gd",
	"res://tools/dnf/smoke_kyo97_preview.gd",
	"res://tools/dnf/Kof97Smoke.gd",
	"res://tools/dnf/smoke_kof97_control.gd",
	"res://tools/dnf/smoke_kof97_combat.gd",
	"res://tools/dnf/smoke_kof97_skills.gd",
	"res://tools/dnf/smoke_kof97_world.gd",
	"res://tools/dnf/smoke_kof97_iori.gd",
	"res://tools/dnf/smoke_kof97_roster.gd",
	"res://tools/dnf/preview_kyo97.gd",
	"res://main/player/Kof97/Kof97Assets.gd",
	"res://main/player/Kof97/Kof97Animation.gd",
	"res://main/player/Kof97/Kof97Preview.gd",
	"res://main/player/Kof97/Kof97Character.gd",
	"res://main/player/Kof97/Kof97Player.gd",
	"res://main/player/Kof97/Kof97Power.gd",
	"res://main/player/Kof97/Kof97HitBox.gd",
	"res://main/player/Kof97/Kof97Grab.gd",
	"res://main/player/Kof97/Kof97Combat.gd",
	"res://main/player/Kof97/Kof97Skills.gd",
	"res://main/player/Kof97/Kof97Effect.gd",
	"res://main/player/Kof97/Kof97Trial.gd",
	"res://tools/dnf/export_skillshop_ui.gd",
	"res://tools/dnf/smoke_skill_catalog.gd",
	"res://main/player/DnfSkillLoadout.gd",
	"res://main/ui/dnf/SkillIcon.gd",
	"res://main/ui/GameHUD/SkillHotbarSlot.gd",
	"res://main/ui/dnf/SkillShopWindow.gd",
	"res://common/DnfSpeed.gd",
	"res://common/DnfAnimationClock.gd",
	"res://tools/dnf/smoke_attack_jump.gd",
	"res://tools/dnf/smoke_backstep.gd",
	"res://tools/dnf/smoke_character_speeds.gd",
	"res://tools/dnf/smoke_skill_effects.gd",
	"res://main/player/NativeSkillEffects.gd",
	"res://tools/dnf/smoke_weapon_switch.gd",
	"res://tools/dnf/smoke_userinfo.gd",
	"res://main/ui/dnf/UserInfoWindow.gd",
	"res://tools/dnf/smoke_inventory.gd",
	"res://tools/dnf/smoke_character_selection.gd",
	"res://tools/dnf/smoke_upper_stage.gd",
	"res://main/ui/dnf/DnfInventoryWindow.gd",
	"res://main/ui/dnf/EquipmentPreview.gd",
	"res://main/ui/dnf/InventorySlot.gd",
	"res://main/ui/TownMap.gd",
	"res://common/TownScenes.gd",
	"res://main/manager/SaveManager.gd",
	"res://tools/dnf/smoke_character_towns.gd",
	"res://main/scene/TownEntering.gd",
	"res://tools/dnf/smoke_town_arrival.gd",
	"res://common/SceneManager.gd",
	"res://common/TownArrival.gd",
	"res://tools/dnf/smoke_combat_foundation.gd",
	"res://main/scene/NativeTown.gd",
	"res://main/scene/TownNpcTravel.gd",
	"res://main/scene/Slough/Slough.gd",
	"res://main/scene/GuildAgit/GuildAgit.gd",
	"res://main/scene/TimeGate/TimeGate.gd",
	"res://main/scene/TimeGateRequiem/TimeGateRequiem.gd",
	"res://main/scene/Shonan/Shonan.gd",
	"res://main/scene/LuftHafen/LuftHafen.gd",
	"res://main/scene/Ghent/Ghent.gd",
	"res://main/scene/SeriasRoom/SharedSeriasRoom.gd",
	"res://main/player/BasePlayerCharacter.gd",
	"res://main/player/TheSon/TheSon.gd",
	"res://main/player/Yasuo/Yasuo.gd",
	"res://main/player/Yasuo/YasuoArt.gd",
	"res://main/player/Yasuo/YasuoAudio.gd",
	"res://main/player/Yasuo/YasuoEffects.gd",
	"res://main/player/Yasuo/YasuoField.gd",
	"res://main/player/Yasuo/YasuoHit.gd",
	"res://main/player/Yasuo/YasuoStance.gd",
	"res://tools/dnf/smoke_yasuo.gd",
	"res://tools/dnf/smoke_yasuo_world.gd",
	"res://main/player/DnfJobCharacter.gd",
	"res://main/player/JobAppearance.gd",
	"res://main/player/GhostKnight_male/GhostKnight_male.gd",
	"res://main/player/GhostKnight_female/GhostKnight_female.gd",
	"res://main/player/GhostKnight_female/FemaleJobSkills.gd",
	"res://main/player/GhostKnight_female/VegabondSkills.gd",
	"res://main/player/GhostKnight_female/DarkTemplerSkills.gd",
	"res://main/player/AwakeningCutin.gd",
	"res://main/player/GhostKnight_female/DevilSlash.gd",
	"res://main/player/GhostKnight_female/JackCatch.gd",
	"res://main/player/GhostKnight_female/BladeMovement.gd",
	"res://main/player/GhostKnight_female/ThunderSlash.gd",
	"res://main/player/GhostKnight_female/MagicSword.gd",
	"res://main/player/Gunner_female/Gunner_female.gd",
	"res://main/player/HitboxDebug.gd",
	"res://main/player/BoxPainter.gd",
	"res://main/player/BoxGroup.gd",
	"res://main/player/CharacterDebug.gd",
	"res://main/enemy/BaseEnemy.gd",
	"res://main/enemy/EnemyHitboxDebug.gd",
	"res://main/combat/HitBox.gd",
	"res://main/combat/HurtBox.gd",
	"res://main/scene/WestCoast/WestCoast.gd",
	"res://main/scene/StormPass/StormPass.gd",
	"res://main/scene/Alfhlyra/Alfhlyra.gd",
	"res://main/scene/Elvengard/Elvengard.gd",
	"res://main/scene/HendonMyre/HendonMyre.gd",
]

const SCENES := [
	"res://main/scene/CharacterSelectScene/CharacterSelectScene.tscn",
	"res://main/player/Kof97/Kof97Preview.tscn",
	"res://main/player/Kof97/Kof97Character.tscn",
	"res://main/player/Kof97/Kof97Player.tscn",
	"res://main/player/Kof97/Kof97Power.tscn",
	"res://main/player/Kof97/Kof97Selection.tscn",
	"res://main/player/Kof97/Kof97Trial.tscn",
	"res://main/player/Gunner_female/GunnerRobot.tscn",
	"res://main/enemy/EnemyHealthBar.tscn",
	"res://main/player/BuffCastIndicator.tscn",
	"res://main/scene/TrainingRoom/TrainingRoom.tscn",
	"res://main/enemy/TrainingDummy/TrainingDummy.tscn",
	"res://main/ui/dnf/UserInfoWindow.tscn",
	"res://main/ui/dnf/DnfInventoryWindow.tscn",
	"res://main/ui/dnf/InventorySlot.tscn",
	"res://main/ui/TownMap.tscn",
	"res://main/scene/TownEntering.tscn",
	"res://main/scene/Slough/Slough.tscn",
	"res://main/scene/Slough/Slough_area1.tscn",
	"res://main/scene/Slough/Slough_area2.tscn",
	"res://main/scene/GuildAgit/GuildAgit.tscn",
	"res://main/scene/GuildAgit/GuildAgit_area1.tscn",
	"res://main/scene/GuildAgit/GuildAgit_area2.tscn",
	"res://main/scene/GuildAgit/GuildAgit_area3.tscn",
	"res://main/scene/TimeGate/TimeGate.tscn",
	"res://main/scene/TimeGateRequiem/TimeGateRequiem.tscn",
	"res://main/scene/Shonan/Shonan.tscn",
	"res://main/scene/Shonan/Shonan_area1.tscn",
	"res://main/scene/Shonan/Shonan_area2.tscn",
	"res://main/scene/LuftHafen/LuftHafen.tscn",
	"res://main/scene/LuftHafen/LuftHafen_area1.tscn",
	"res://main/scene/LuftHafen/LuftHafen_area3.tscn",
	"res://main/scene/Ghent/Ghent.tscn",
	"res://main/scene/Ghent/Ghent_area1.tscn",
	"res://main/scene/Ghent/Ghent_area2.tscn",
	"res://main/scene/Ghent/Ghent_area3.tscn",
	"res://main/scene/Ghent/Ghent_area5.tscn",
	"res://main/scene/SeriasRoom/SharedSeriasRoom.tscn",
	"res://main/player/GhostKnight_male/GhostKnight_male.tscn",
	"res://main/player/GhostKnight_female/GhostKnight_female.tscn",
	"res://main/player/GhostKnight_female/MagicSwordChoice.tscn",
	"res://main/player/Gunner_female/Gunner_female.tscn",
	"res://main/player/TheSon/TheSon.tscn",
	"res://main/player/Yasuo/Yasuo.tscn",
	"res://main/player/Yasuo/YasuoAudio.tscn",
	"res://main/scene/Lorien/Lorien.tscn",
	"res://main/enemy/Goblin/Goblin.tscn",
	"res://main/enemy/Goblin/GoblinThrower.tscn",
	"res://main/scene/WestCoast/WestCoast.tscn",
	"res://main/scene/WestCoast/WestCoast_area1.tscn",
	"res://main/scene/WestCoast/WestCoast_area3.tscn",
	"res://main/scene/WestCoast/WestCoast_area4.tscn",
	"res://main/scene/WestCoast/WestCoast_area5.tscn",
	"res://main/scene/WestCoast/WestCoast_area6.tscn",
	"res://main/scene/WestCoast/WestCoast_area7.tscn",
	"res://main/scene/WestCoast/WestCoast_area8.tscn",
	"res://main/scene/WestCoast/WestCoast_area9.tscn",
	"res://main/scene/WestCoast/WestCoast_area10.tscn",
	"res://main/scene/StormPass/StormPass.tscn",
	"res://main/scene/StormPass/StormPass_area2.tscn",
	"res://main/scene/StormPass/StormPass_area3.tscn",
	"res://main/scene/Alfhlyra/Alfhlyra.tscn",
	"res://main/scene/Alfhlyra/Alfhlyra_area2.tscn",
	"res://main/scene/Alfhlyra/Alfhlyra_area3.tscn",
	"res://main/scene/Alfhlyra/Alfhlyra_area4.tscn",
	"res://main/scene/Alfhlyra/Alfhlyra_area5.tscn",
	"res://main/scene/Elvengard/Elvengard.tscn",
	"res://main/scene/Elvengard/Elvengard_area2.tscn",
	"res://main/scene/HendonMyre/HendonMyre.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area1.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area2.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area3.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area4.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area6.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area7.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area8.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area9.tscn",
	"res://main/scene/HendonMyre/HendonMyre_area10.tscn",
]

## 按**脚本文件名**认节点（不按节点名；敌人场景里节点也叫 HitboxDebug 但脚本是 EnemyHitboxDebug.gd）
## 值 = 该脚本应当导出的属性（能全部枚举到，说明脚本真的加载成功了）
const EXPECT := {
	"HitboxDebug.gd": ["attack_box_semantics", "show_attack_boxes", "show_weapon_boxes", "compare_all_semantics",
		"scrub_anim", "scrub_frame"],
	"BoxPainter.gd": ["character_json", "weapon_attack_boxes_json", "anim", "frame", "follow_sprite", "live",
		"show_damage_boxes", "show_attack_boxes", "show_weapon_boxes", "enabled",
		"attack_box_semantics", "compare_all_semantics", "weapon_dirs"],
	"EnemyHitboxDebug.gd": ["enabled", "hurt_color", "hit_color", "detect_color", "outline_width"],
	"BoxGroup.gd": ["items"],
}


func _initialize() -> void:
	var fail := 0
	for p in SCRIPTS:
		var s: Script = load(p)
		if s == null or not s.can_instantiate():
			print("FAIL script ", p)
			fail += 1
		else:
			print("OK   script ", p)
	for p in SCENES:
		var ps: PackedScene = load(p)
		if ps == null:
			print("FAIL scene ", p)
			fail += 1
			continue
		var n: Node = ps.instantiate()
		if n == null:
			print("FAIL instantiate ", p)
			fail += 1
			continue
		print("OK   scene ", p)
		fail += _check_node(n, p)
		n.free()
	print("DONE fail=%d" % fail)
	quit(0 if fail == 0 else 1)


## 递归检查节点：脚本属于 EXPECT 表 → 核对其导出属性是否齐全（缺 = 脚本没加载成功）
func _check_node(node: Node, scene_path: String) -> int:
	var fails := 0
	var scr := node.get_script() as Script
	if scr != null:
		var fname := scr.resource_path.get_file()
		if EXPECT.has(fname):
			var want: Array = EXPECT[fname]
			var got: Array[String] = []
			for d: Dictionary in node.get_property_list():
				var nm := String(d.get("name", ""))
				if want.has(nm):
					got.append(nm)
			if got.size() == want.size():
				print("     %-16s %-18s 导出项 %d/%d OK" % [node.name, fname, got.size(), want.size()])
			else:
				print("     ⚠ %s 的 %s(%s) 导出项 %d/%d：%s（期望 %s）——脚本可能未加载或属性改名"
					% [scene_path, node.name, fname, got.size(), want.size(), str(got), str(want)])
				fails += 1
	for c in node.get_children():
		fails += _check_node(c, scene_path)
	return fails
