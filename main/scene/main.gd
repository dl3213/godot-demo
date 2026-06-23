extends Node


var title = "godot demo";
var startScene : String = "res://main/npc/Nancy Lee/Nancy Lee.tscn"

func _ready() -> void:

	log.info("game = {}", self)
	log.info("OS Name = {}", OS.get_name())
	var screen_size = r.windowSize()
	log.info("Screen Resolution: {} x {}", screen_size.x, screen_size.y)

	Global._initialize(self)
	Global.instance.bgmPlay(preload("res://assets/static/hotlineMiami/The Green Kingdom - Untitled.mp3"))
	UI._initialize()
	UI.instance.loadMenu(self)
	GameWindow._initialize()
	GameWindow.instance.size(1920, 1080)
	log.info("config = {}", Global.instance.config)
	Global.instance.configSave({
		"debug": true,
		"statime": r.now(), 
	})
	
	var f = func ():
		print('test')
		pass 
	f.call()
	
	var arr = [1,2,3,4]
	print(arr.filter(func(e: int): return e >= 2))
	
	pass

func _process(delta: float) -> void:
	
	pass
	
func _physics_process(delta: float) -> void:
	pass

 