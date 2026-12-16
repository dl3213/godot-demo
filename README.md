# godot-demo

Godot 4.8 横版动作项目的源码与开发历史。仓库包含游戏逻辑、场景节点结构、着色器、开发工具和测试脚本。

**运行限制**　仓库没有随附图片、模型、音频、动画、游戏数据、资源包或插件二进制。代码中保留了对外部资源的引用，场景中的素材已移除。直接打开项目会出现缺失依赖提示，无法完整运行游戏。

| 目录 | 内容 |
| --- | --- |
| [common](common) | 配置读写、输入、事件与场景管理 |
| [main](main) | 角色、交互、场景、UI 和状态管理 |
| [tools](tools) | 数据处理、脚本检查和自动化测试 |
| [addons](addons) | 第三方插件的源码和接口定义 |

## 历史与版本

主开发分支为 `master`。分支 `wip/raw-boxes` 保留实验改动，标签 `archive/baseline` 对应独立的工具检查点。所有版本都经过资源清理。仅修改素材的提交仍保留原来的位置和说明，因此部分提交没有文件差异。

## Source archive

This repository preserves the project's development history and source code. Art, audio, models, animation data, game data and compiled dependencies are excluded from every revision. The project requires external dependencies to run. Some scripts use local paths that must be configured for your environment.

## License

The [MIT license](LICENSE) applies to the author's original code. Third-party code retains its own terms, including the [Lua GDExtension license](addons/lua-gdextension/LICENSE). No rights to third-party game content or trademarks are granted.
