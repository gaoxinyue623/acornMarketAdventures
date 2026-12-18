# 《橡果集市奇遇记》(Acorn Market Adventures) 美术生图与核心 UI 视觉规范

> **强制执行规则**：在本项目中调用任何图像生成工具（如 `image-generator` / Nano Banana / Gemini API 生图）或编写 Godot UI 界面时，**必须严格遵守本文件的画风锚点、负面词、资产模板与 5 色固定色板**，禁止擅自发散画风或使用刺眼荧光色、纯黑文字及暗黑写实风格。

---

## 一、 全局画风锁死（每张图都必须带上的“前缀 + 负面词”）

- **核心视觉基调**：温馨的奇幻手绘水彩绘本风、圆润厚实的深棕色勾线、柔和日光、高明度低饱和的马卡龙/森林配色（避免刺眼荧光色和暗黑写实风）。

### 1. 英文风格锚点（Style Suffix —— 固定拼接在每条生图提示词末尾）
```text
whimsical children's storybook illustration style, soft watercolor and gouache texture, warm cozy daylight, clean rounded dark brown ink outlines, pastel forest color palette, charming 2D game art, high clarity, kid-friendly
```

### 2. 负面提示词（Negative Prompt —— 防止出现杂乱和吓人元素）
```text
3D render, realistic photo, dark horror, gritty, sharp scary edges, neon colors, messy sketch, text, watermark, gibberish letters, cluttered background
```

---

## 二、 四大核心资产的生图提示词模板

### 1. Q 版角色立绘 / NPC（用于对话半身像或拆件做骨骼动画）
- **用途**：主角小探险家、面包店老板、树洞银行松鼠行长、爱骗人的小狐狸。
- **模板**：
  ```text
  Full body 2D game character sprite of [角色英文描述, e.g.: a cheerful 9-year-old little explorer wearing a round straw hat, green tunic, and a leather coin pouch], friendly smiling expression, dynamic standing pose, isolated on a solid plain white background, whimsical children's storybook illustration style, soft watercolor and gouache texture, warm cozy daylight, clean rounded dark brown ink outlines, pastel forest color palette, charming 2D game art, high clarity, kid-friendly
  ```
- **实战要求**：必须保留 `isolated on a solid plain white background`（纯白底），方便一键抠图透明化导入 Godot。

### 2. 道具 / 装备 / 图标（用于背包、商店、任务奖励）
- **用途**：魔法面包、闪光金币/橡果、保命药水、炫酷披风（用来区分 `NEED` 需要 与 `WANT` 想要）。
- **模板**：
  ```text
  2D game item icon of [道具英文描述, e.g.: a freshly baked golden braided bread loaf emitting tiny warm sparkles], centered composition, top-left warm lighting, thick clean rounded outlines, chunky cute proportions, isolated on a solid plain white background, whimsical children's storybook illustration style, soft watercolor and gouache texture, warm cozy daylight, clean rounded dark brown ink outlines, pastel forest color palette, charming 2D game art, high clarity, kid-friendly
  ```
- **实战要求**：批量生图时保持统一线条粗细和光源方向（左上角打光 `top-left warm lighting`），摆在商店货架上才整齐统一。

### 3. 冒险地图与建筑（用于小镇主界面、秘境副本背景）
- **用途**：阳光小镇（家、面包店、树洞银行、集市）、迷雾森林、符文神庙。
- **模板**：
  ```text
  2D top-down 3/4 view game environment map of [场景英文描述, e.g.: a cozy fantasy village square with a giant hollow oak tree bank, a wooden bakery with a striped awning, cobblestone paths, and flowerbeds], open walkable paths, bright inviting atmosphere, no characters, no UI, whimsical children's storybook illustration style, soft watercolor and gouache texture, warm cozy daylight, clean rounded dark brown ink outlines, pastel forest color palette, charming 2D game art, high clarity, kid-friendly
  ```
- **实战要求**：地图背景必须加 `no characters, no UI`，把角色精灵和交互按钮留给 Godot 引擎叠加。

### 4. UI 边框、面板与按钮（用于对话框、账本、商店弹窗）
- **用途**：大圆角木质/羊皮纸面板、树叶装饰对话框、圆润按钮。
- **模板**：
  ```text
  2D game UI panel frame design, [形状与材质英文描述, e.g.: a rounded rectangular cream parchment board framed by smooth warm oak wood, tiny green leaf sprouts and small gold coin motifs decorating the corners], flat front-facing view, empty blank center space with no text, isolated on a solid plain white background, whimsical children's storybook illustration style, soft watercolor and gouache texture, warm cozy daylight, clean rounded dark brown ink outlines, pastel forest color palette, charming 2D game art, high clarity, kid-friendly
  ```
- **实战要求**：必须强调 `flat front-facing view, empty blank center space with no text`（正视角扁平图、中间留白无文字），导入 Godot 后通过 `NinePatchRect` / `StyleBoxTexture`（九宫格切片）拉伸适配任意尺寸弹窗。

---

## 三、 全局固定 5 色板（Godot Theme 与代码 UI 统一标准）

所有 Godot 原生 UI 字体、描边、面板底色、按钮状态与进度条统一使用以下 5 个色值（已同步定义在 `res://ui/theme/ui_palette.gd` 与全局主题 `res://ui/theme/storybook_theme.tres`）：

| 语义角色 | 色值 (Hex) | Godot Color (RGBA) | 适用场景 |
| :--- | :---: | :--- | :--- |
| **深棕描边 / 正文文字** | `#4A3728` | `Color(0.2902, 0.2157, 0.1569, 1.0)` | 所有正文标题、圆润深棕边框勾线（替代刺眼纯黑） |
| **羊皮纸 / 面板底色** | `#FAF3E0` | `Color(0.9804, 0.9529, 0.8784, 1.0)` | 账本、金库、对话框、摊位卡片底色（护眼柔和） |
| **金币暖黄（强调/收益）** | `#F4C430` | `Color(0.9569, 0.7686, 0.1882, 1.0)` | 收益高亮、核心行动按钮、金钱与发芽光效强调 |
| **森林嫩绿（需要/安全/储蓄）** | `#6BAE6E` | `Color(0.4196, 0.6824, 0.4314, 1.0)` | `NEED` 必需品、金库储蓄增长、正确结算、安全提示 |
| **珊瑚橘红（想要/警告/风险）** | `#E87A5D` | `Color(0.9098, 0.4784, 0.3647, 1.0)` | `WANT` 享受品、风险预警、指认假货奸商、错误提示 |
