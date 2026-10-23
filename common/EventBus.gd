extends Node

## 事件总线：音频事件（bgm/sfx/voice 三通道，AudioManager 订阅）

signal bgm_play(path: String, fade_in: float)
signal bgm_stop(fade_out: float)

## 一次性音效（枪声/上膛/转轮/弹壳/命中/paning/跳跃/落地）
signal sfx_play(path: String, volume_db: float, pan: float)
## 人物喊声（一次性，独立通道）
signal voice_play(path: String, volume_db: float, pan: float)
## 一次性音效/喊声——内存流版：运行时直读 SoundPacks NPK 解出的 AudioStream（不落 res:// 文件）
signal sfx_play_stream(stream: AudioStream, volume_db: float, pan: float)
signal voice_play_stream(stream: AudioStream, volume_db: float, pan: float)
## NPC共用voice通道的单一发声槽：招呼/告别替换场景语音，离场只停止NPC。
signal npc_voice_play_stream(stream: AudioStream, volume_db: float, pan: float)
signal npc_voice_stop()
## 循环音效（移动脚步/冲刺；AudioManager 维护单路循环槽，新循环替换旧循环）
signal sfx_loop_start(path: String, volume_db: float, pan: float)
## 循环音效——内存流版（运行时直读 SoundPacks NPK 解出的 AudioStream）
signal sfx_loop_start_stream(stream: AudioStream, volume_db: float, pan: float)
signal sfx_loop_stop()

## T3-2 环境音（城镇 amb 循环，与 BGM 并存混音；单路新替旧）
signal ambient_play(path: String, fade_in: float)
signal ambient_stop(fade_out: float)

## 三通道音量（dB）与左右声道（-1 左 ~ 1 右）调整
signal audio_bus_volume(bus: String, volume_db: float)
signal audio_bus_pan(bus: String, pan: float)
