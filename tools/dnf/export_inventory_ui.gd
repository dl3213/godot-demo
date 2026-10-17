extends SceneTree
## 从唯一70客户端导出物品窗口零件；不生成/覆盖场景，不碰角色配置。
const SOURCE := "C:/Workspace/game/70宽屏燃梦/70宽屏燃梦/ImagePacks2/"
const OUTPUT := "res://assets/dnf/ui/inventory/"

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var failed := 0
	var specs := [
		["sprite_interface_newstyle_windows_inventory.NPK", "sprite/interface/newstyle/windows/inventory/inventory.img", "inventory", [0, 1, 2, 11, 12, 13, 19, 20, 21, 40, 41, 42, 44, 45, 46, 49]],
		["sprite_interface.NPK", "sprite/interface/windowcommon.img", "common", [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 34, 38, 42, 43, 44, 82, 83, 84, 86, 87, 88]],
	]
	for spec: Array in specs:
		var reader := DnfNpkReader.open(SOURCE + str(spec[0]))
		if reader == null:
			failed += 1
			continue
		var decoded := DnfImgDecoder.decode(reader.read_bytes(str(spec[1])))
		var frames: Array = decoded.get("frames", [])
		for index: int in spec[3]:
			if index >= frames.size() or not (frames[index].get("image") is Image):
				push_error("物品窗口原生帧缺失：%s #%d" % [spec[1], index])
				failed += 1
				continue
			var picture: Image = frames[index].image
			if picture.save_png(OUTPUT + "%s_%04d.png" % [spec[2], index]) != OK:
				failed += 1
		reader.close()
	print("INVENTORY EXPORT DONE fail=", failed)
	quit(failed)
