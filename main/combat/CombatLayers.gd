class_name CombatLayers
extends RefCounted
## 战斗碰撞层约定（位值，Godot 层序号从 1 起：位值 = 1 << (层号-1)）
##
## ⚠️ .tscn 里无法引用脚本常量，场景中的 collision_layer/mask 仍是字面数字——
##    改动层约定时需同步：本文件 + 各 .tscn（玩家攻击盒/受击盒、敌人 HitBox/HurtBox/DetectionArea）。
##
## 现行链路：
##   玩家攻击盒(layer 4) ──► 敌人受击盒(layer 64, mask 4)   # 命中由受击盒 area_entered 触发
##   敌人攻击盒(layer 8) ──► 玩家受击盒(layer 32, mask 8)
##   玩家物理体(layer 1) ◄── 敌人 DetectionArea(mask 1)      # AI 索敌 / 副本门 Trigger

const PLAYER_BODY := 1      # 第1层：玩家物理体（CharacterBody2D）
const ENEMY_BODY := 2       # 第2层：敌人物理体
const PLAYER_ATTACK := 4    # 第3层：玩家攻击盒（AttackHitBox / Bullet / HitBox）
const ENEMY_ATTACK := 8     # 第4层：敌人攻击盒（HitBox / GoblinStone）
const PLAYER_HURT := 32     # 第6层：玩家受击盒（HurtBox）
const ENEMY_HURT := 64      # 第7层：敌人受击盒（HurtBox）
