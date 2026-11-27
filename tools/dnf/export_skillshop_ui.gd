extends SceneTree
## 86技能窗：显式使用客户端补丁包的798×486底板，不误用规范包1067×600旧底板。
const ROOT := "C:/Workspace/game/神迹新生/客户端20260316/DNF/ImagePacks2/"
const OUTPUT := "res://assets/dnf/ui/skillshop86/"
func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var patch: String = ""
	for file: String in DirAccess.open(ROOT).get_files():
		if file.begins_with("!") and file.ends_with("sprite_interface2_ui_skillshop.NPK"):
			if not patch.is_empty():
				push_error("多个技能窗补丁包，须明确源")
				quit(1)
				return
			patch = file
	if patch.is_empty():
		push_error("86技能窗补丁包缺失")
		quit(1)
		return
	var fails: int = 0
	var sources: Array = []
	for spec: Array in [
		[patch, "sprite/interface2/ui/skillshop/skillshop.img", "skill", [6,7,8,10,11,12,14,20,21,55,68,69,70,71,72,75,82]],
		["sprite_interface.NPK", "sprite/interface/windowcommon.img", "common", [0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,34,38,42,43,44,86,87,88]],
	]:
		var reader := DnfNpkReader.open(ROOT + str(spec[0]))
		if reader == null:
			fails += 1
			continue
		var decoded: Dictionary = DnfImgDecoder.decode(reader.read_bytes(str(spec[1])))
		for index: int in spec[3]:
			var frame: Dictionary = decoded.frames[index]
			var image: Image = frame.get("image")
			if image == null:
				fails += 1
				continue
			if spec[2] == "skill" and index == 14 and image.get_size() != Vector2i(798,486):
				push_error("技能窗底板尺寸改变，须重新核定")
				fails += 1
			if image.save_png(OUTPUT + "%s_%04d.png" % [spec[2],index]) != OK:
				fails += 1
			sources.append({"npk":str(spec[0]),"img":str(spec[1]),"frame":index,"size":[image.get_width(),image.get_height()]})
		reader.close()
	ConfigStore.write_json(OUTPUT + "source_manifest.json", {"client_root":ROOT,"frames":sources})
	print("SKILLSHOP UI EXPORT DONE fail=",fails)
	quit(fails)
