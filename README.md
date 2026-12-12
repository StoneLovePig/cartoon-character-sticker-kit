# cartoon-character-sticker-kit

把真人照片/参考图做成二头身 Q 版卡通形象，并据此产出动态表情包 GIF、角色展示短片和封面图的可复用工作流。

## 内容

| 文件 | 用途 |
|---|---|
| `SKILL.md` | 四阶段流水线总览：定妆 → 动作视频 → 透明 GIF → 成片封面，含交付检查清单 |
| `references/prompts.md` | 提示词模板：真人照转二头身、双角色同框、单项返工、图生视频七段式，附"症状→补哪句话"对照表 |
| `references/gif-pipeline.md` | 抽帧到透明 GIF 的完整命令、加字闪动做法、ImageMagick 踩坑表 |
| `references/video-assembly.md` | colorkey 换白台、主体归一化、音量校准、concat 滤镜拼接、贴纸标题、片尾定格、封面 |
| `scripts/video_to_gif.sh` | 一条命令把动作视频转成 250×250 透明 GIF |

## 使用

把本仓库放进 AI Agent 的技能目录即可（例如 `~/.doubao/skills/` 或 `workspace/.user_skills/`），触发语：

> 用表情包技能，把这张照片做成 Q 版再出表情包

脚本依赖 `ffmpeg`、ImageMagick 7（`magick`）、`mediakit-cli`、`curl`、`python3`：

```bash
bash scripts/video_to_gif.sh <视频URL或本地路径> <输出名> [尺寸=250] [帧率=8] [颜色数=32]
```

## 关键经验

- 定妆提示词必须量化比例（头约占全身一半、腿不超过 22%），否则身体会被拉长
- 图生视频不要让模型生成问号、灯泡、金币等小道具，抽帧成 GIF 会闪屏
- 拼接短片必须用 `concat` 滤镜整段重编，`-c:v copy` 会让音频逐段累积漂移
