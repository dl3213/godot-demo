extends SceneTree

## 烘焙玩家角色 SpriteFrames → .tres（编辑器动画帧列表/原生播放的数据源）。
##
## 为什么需要：运行期 `_build_sprite_frames()` 用 `SpriteFrames.new()` 现建帧表，是"资源对象"
## 而非资源文件——Godot 编辑器的动画底部面板/帧列表只认真实资源文件，内联 SubResource 每次
## 保存场景都只会写进"当次已加载的那几个动画"（其余为空），表现就是"点别的动画一片空白"。
## 因此把完整帧表烘焙成独立 .tres，由角色 tscn 的 AnimatedSprite2D.sprite_frames 外链引用；
## BasePlayerCharacter 在编辑器下不再覆盖它（运行期照旧重建，二者互不干扰）。
##
## 用法（cwd=项目根）：
##   Godot --headless --path . --script tools/dnf/bake_player_frames.gd
##
## ⚠️ 必须补 `_resolve_equipment_ids()`：`_preload_body_textures_packed()` 依赖已解析的
##    equip/skin.layers.body.frames_dir，否则 body atlas 加载失败 → 所有动画帧为空。
## ⚠️ 素材（body_atlas.png / body_atlas.json）属 assets 体系，不在版本控制内；换机或重解包后
##    必须重跑本脚本，否则 .tres 里的图集路径/区域会指向旧数据。

const CHARS := ["GhostKnight_male", "GhostKnight_female", "Gunner_female"]


func _initialize() -> void:
	var fail := 0
	for char_name in CHARS:
		var scene_path := "res://main/player/%s/%s.tscn" % [char_name, char_name]
		var packed := load(scene_path) as PackedScene
		if packed == null:
			print("FAIL %s: 场景加载失败" % char_name)
			fail += 1
			continue
		var n: Node = packed.instantiate()
		n._apply_config()
		n._resolve_equipment_ids()
		n._build_nodes()
		n._build_sprite_frames()
		var sf: SpriteFrames = n.animated_sprite.sprite_frames if n.animated_sprite else null
		if sf == null:
			print("FAIL %s: sprite_frames 未构建" % char_name)
			n.free()
			fail += 1
			continue
		var names := sf.get_animation_names()
		var total := 0
		var empty := 0
		for a in names:
			var fc: int = sf.get_frame_count(a)
			total += fc
			if fc == 0:
				empty += 1
		var out_path := "res://main/player/%s/%s_frames.tres" % [char_name, char_name]
		var err := ResourceSaver.save(sf, out_path)
		print("%s: 动画 %d 个, 总帧 %d, 空动画 %d, 保存=%d(0=OK) -> %s" % [char_name, names.size(), total, empty, err, out_path])
		if total == 0:
			fail += 1
		n.free()
	print("DONE fail=%d" % fail)
	quit(0 if fail == 0 else 1)
