# 拼接成片：换底、对齐、音画同步、标题、封面

素材是"浅灰底的角色视频"，成片是"纯白台面上的人物秀"。三段处理：抠像上白台 → 主体归一化 → 整段重编。

## 1. 逐段换白台

先取每段四角底色（每段不同，不能共用一个 key 值）：

```bash
KEY=$(magick "seg.mp4[0]" -crop 30x30+0+0 +repage -resize 1x1 -format "%[hex:p{0,0}]" info:)
```

再用 colorkey 抠掉、叠到白画布：

```bash
ffmpeg -y -f lavfi -i color=c=white:s=960x720:r=24:d=4 -i seg.mp4 -filter_complex \
"[1:v]colorkey=0x${KEY}:0.10:0.02,format=rgba[fg];[0:v][fg]overlay=0:0:format=auto,format=yuv420p[v]" \
-map "[v]" -map 1:a -c:v libx264 -crf 18 -c:a aac -b:a 192k -shortest seg_out.mp4
```

**不要用 `colorlevels` 提亮代替**：浅灰底压不平，会在白底上显出灰色方块；而 colorkey 能保住蒸汽、金币这类半透明边缘。

## 2. 主体归一化

各段角色大小不一致，直接拼会忽大忽小。取每段一帧量出角色包围盒：

```bash
ffmpeg -y -ss 1 -i seg_out.mp4 -vframes 1 -vf "format=rgba" /tmp/f.png
magick /tmp/f.png -alpha extract -threshold 30% -format "%@\n" info:   # → WxH+X+Y
```

按 `scale = 目标高度 / H` 等比缩放，再让包围盒中心落在画布中心：

```bash
# 例：目标角色高度 560，画布 960x720
ffmpeg -y -i seg_out.mp4 -vf "scale=iw*560/620:-1,crop=...:...,pad=960:720:(ow-iw)/2:(oh-ih)/2:white" seg_norm.mp4
```

金币铺满全画面的段落（如"谢谢老板"）包围盒等于整幅，属正常，按整幅处理即可。

## 3. 音量校准（每段都要做）

```bash
ffmpeg -i seg.mp4 -af volumedetect -f null - 2>&1 | grep -E "mean_volume|max_volume"
```

目标均值 −20 dB：`gain = -20 - mean`，限制在 ±8 dB；再取 `min(gain, -1 - max)` 保证峰值不削波。应用：

```bash
ffmpeg -y -i in.mp4 -af "volume=${GAIN}dB" -c:v copy out.mp4
```

## 4. 拼接保音画同步（最关键）

**禁止** `-c:v copy` + concat 分离器。每段音频长度与视频不严格相等，误差会累积，十几段后音频晚好几秒。

用 concat **滤镜**一次重编，并把每段统一成同一采样率、声道、SAR：

```bash
N=15
inputs=""; filt=""
for i in $(seq 0 $((N-1))); do
  inputs="$inputs -i seg_$i.mp4"
  filt="${filt}[$i:v]setsar=1,fps=24,format=yuv420p[v$i];[$i:a]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo[a$i];"
done
cat=""; for i in $(seq 0 $((N-1))); do cat="${cat}[v$i][a$i]"; done
filt="${filt}${cat}concat=n=$N:v=1:a=1[v][a]"

ffmpeg -y $inputs -filter_complex "$filt" -map "[v]" -map "[a]" \
  -c:v libx264 -crf 19 -preset medium -pix_fmt yuv420p \
  -c:a aac -b:a 192k -movflags +faststart final.mp4
```

验收：

```bash
ffprobe -v error -show_entries format=duration -of csv=p=0 final.mp4        # 总时长
ffprobe -v error -select_streams a:0 -show_entries stream=duration -of csv=p=0 final.mp4
```

两者差应 < 0.05 秒。素材本身有音轨的就保留原声，不要替换成静音。

## 5. 开场标题做成贴纸

四层合成，一层都不能省：

1. **文字 mask**：4 倍尺寸渲染 `AI 表情包`，`-font PingFang-SC-Semibold`，`-trim` 收紧。
2. **描边层**：mask 的 alpha 膨胀（`-channel A -morphology Dilate Disk:6`），填白色 → 粗白边。
3. **填充层**：mask 填黄橙渐变（`gradient:#FFD24A-#FF8A1E` + `-alpha set` 用 mask 做 alpha）。
4. **投影层**：填充层复制，`-blur 0x8`，填深蓝黑，向左下偏移 4px。

叠合后轻微倾斜 `-rotate -3`，输出 RGBA PNG。贴到开场段：

```bash
ffmpeg -y -i opening.mp4 -i title.png -filter_complex \
"[1:v]format=rgba[t];[0:v][t]overlay=(W-w)/2:160:enable='between(t,0.28,1.30)'" \
-c:v libx264 -crf 18 -c:a copy opening_titled.mp4
```

- 标题必须落在背景板的空白区域内，不能压人物脸。
- 想让它多停一会儿，把开场整段放慢：`setpts=PTS/0.8` + `atempo=0.8`（音频视频同步放慢）。

## 6. 片尾定格

```bash
ffmpeg -y -sseof -0.05 -i final.mp4 -vframes 1 /tmp/end.png
ffmpeg -y -loop 1 -i /tmp/end.png -t 2.4 -r 24 -vf "fade=in:st=0:d=0.35,format=yuv420p" -an /tmp/end.mp4
```

定格不要加文字，也不要硬切——用 0.3–0.4 秒白色淡入衔接。

## 7. 封面（横竖两版）

用同一套角色基准图生成两张无字底图：16:9（1920×1080）与 9:16（1080×1920），提示词只描述站位和留白，不写标题文字。

- 横版：把角色压到右侧，左侧留出标题区；空间不够就把整幅画面右移约 220px，左边缘用 1px 宽度拉伸补齐（避免露黑边）。
- 竖版：标题在上三分之一，人物与机器人在下。
- 标题用第 5 步同一张贴纸 PNG，两版共用，保证风格统一。
