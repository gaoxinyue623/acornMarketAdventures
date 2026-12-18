# 《橡果集市奇遇记》音频素材目录约定

`AudioManager`（Autoload: `res://core/audio_manager.gd`）已内置缺失文件容错降级机制：在以下文件尚未放入前，游戏仍可正常运行并仅打印单次提示警告。

## 推荐存放路径

- `res://assets/audio/bgm/`：循环背景音乐（建议 `.ogg` 或 `.mp3`）
  - `market_daytime.ogg`：橡果集市日间温馨绘本风主题曲
  - `main_menu_theme.ogg`：主菜单轻柔木吉他/长笛曲
- `res://assets/audio/sfx/`：短音效（建议 `.wav`，低延迟）
  - `coin_clink.wav`：普通橡果 / 金橡果增减清脆碰撞声（已自动绑定 `EventBus.acorns_changed` / `gold_acorns_changed`）
  - `day_chime.wav`：推进到新一天的晨钟/鸟鸣声（已自动绑定 `EventBus.day_advanced`）
  - `insight_sparkle.wav`：获得思维洞察标签微光音效（已自动绑定 `EventBus.insight_tag_earned`）
  - `puzzle_win.wav`：小游戏挑战成功欢快音效（已自动绑定 `EventBus.minigame_finished`）
  - `ui_click.wav`：温润木质按钮点击音效（可配合 `AudioManager.play_sfx("res://assets/audio/sfx/ui_click.wav")` 使用）
  - `ui_hover.wav`：轻柔木质焦点/悬停提示音
  - `panel_open.wav`：羊皮纸账本/弹窗打开（翻页 + 轻柔竖琴）
  - `panel_close.wav`：面板关闭轻快木音
  - `shop_buy.wav`：商店购买成交音效（钱袋落桌 + 金币清脆声）
  - `error_bonk.wav`：温和的绘本风操作受阻/错误提示音
  - `dialogue_blip.wav`：NPC 对话打字机轻快音节（建议搭配 `pitch_variation` 使用）
