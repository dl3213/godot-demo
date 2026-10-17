extends SceneTree
## 原生个人信息底板与属性图标；公共窗框复用物品窗的已导出资源。
const SOURCE := "C:/Workspace/game/70宽屏燃梦/70宽屏燃梦/ImagePacks2/sprite_interface2_profile.NPK"
const OUTPUT := "res://assets/dnf/ui/userinfo/"
func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var reader := DnfNpkReader.open(SOURCE)
	if reader == null:
		quit(1)
		return
	var fail := 0
	for spec: Array in [["profile", [0,5,14,16,27,28]], ["profile_icon", range(32)]]:
		var decoded := DnfImgDecoder.decode(reader.read_bytes("sprite/interface2/profile/%s.img" % spec[0]))
		var frames: Array = decoded.get("frames", [])
		for index: int in spec[1]:
			if index >= frames.size() or not (frames[index].get("image") is Image):
				push_error("个人信息原生素材缺失：%s #%d" % [spec[0], index])
				fail += 1
				continue
			var img: Image = frames[index].image
			if img.save_png(OUTPUT + "%s_%04d.png" % [spec[0], index]) != OK: fail += 1
	reader.close()
	print("USERINFO EXPORT DONE fail=",fail)
	quit(fail)
