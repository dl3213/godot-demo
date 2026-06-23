extends Node2D

func _ready() -> void:
	print("=== 剑魂 Demo 已启动 ===")
	print("操作说明 (DNF原生按键):")
	print("  WASD  - 移动(方向键)")
	print("  Z     - 攻击(连击: ZZZ)")
	print("  C     - 跳跃")
	print("  X     - 拔刀斩")
	print("  V     - 暴风式")
	print("  Space - 冲刺")
	print("  H     - 受击(调试)")
	print("=========================")

func _process(_delta: float) -> void:
	pass
