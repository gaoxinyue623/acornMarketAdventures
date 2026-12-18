# 《橡果集市奇遇记》美术资源存放路径约定 (`assets/art/`)

本项目采用 **“公共共享美术集中归档 (`assets/art/`) + 模块私有资产就近放置 (Co-location)”** 的双轨规范。后续批量导入 AI 生成的吉卜力/绘本水彩风美术图时，统一按以下子目录归档：

```text
assets/art/
├── backgrounds/      # 全屏场景背景与秘境俯视底图（16:9，无角色、无 UI，如 village_panorama.jpg）
├── characters/       # 主角与通用 NPC 透明背景立绘 / 骨骼拆件 / 序列帧（纯白底抠图后的 .png）
├── ui/               # 九宫格羊皮纸木框底板、按钮底图、对话框装饰贴图（中心留白无字的 .png）
└── icons/            # 货币（橡果/金橡果）、通用状态图标、商品与奇遇道具图标（左上角光源统一 .png）
```

## 当前已实装在工程中的第一批美术资产索引

| 资产类别 | 当前工程路径 (`res://`) | 用途说明 |
| :--- | :--- | :--- |
| **背景全景图** | `res://scenes/acorn_market/acorn_market_panorama.jpg` | 主菜单背景 + 橡果集市 `1280×720` 俯视地图 |
| **主角精灵** | `res://entities/player/player_explorer.png` | `player.tscn` 主角 `Sprite2D`（含转身与行走微颠） |
| **NPC 立绘** | `res://entities/npcs/npc_squirrel_banker.png` 等 4 张 | 松鼠行长、红狐掌柜、獾大叔、猫头鹰婆婆 |
| **UI 九宫格底板** | `res://ui/theme/textures/ui_parchment_frame.png` | 主菜单、金库、手账、小游戏弹窗共用九宫格木框 |
| **货币与商品图标** | `res://data/items/icons/icon_acorn_coin.png` 等 4 张 | HUD 橡果图标及 3 种核心贸易商品贴图 |

> **导入提示**：在 Godot 编辑器中移动已引用的图片时，请务必在左下角 **文件系统（FileSystem）** 面板内右键 `移动至...`，Godot 会自动同步更新所有 `.tscn` / `.tres` 中的 UID 与路径引用，不会丢图。
