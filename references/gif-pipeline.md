# 抠图 → 透明 GIF：完整命令与踩坑

`scripts/video_to_gif.sh` 已封装下面全部步骤，正常情况直接跑脚本。需要精细控制（加字、改帧率、单帧修图）时按本文手工执行。

## 手工流程

```bash
W=/tmp/sticker; mkdir -p $W/fr $W/cut $W/ft

# 1 抽帧：8fps × 4 秒 = 32 帧，这是体积和流畅度的平衡点
ffmpeg -y -i clip.mp4 -vf fps=8 $W/fr/f_%03d.png

# 2 逐帧抠图（串行！并发会返回空 JSON）
for f in $W/fr/*.png; do
  url=$(mediakit-cli image remove-image-background --image-url "$f" --scene general \
        | python3 -c 'import sys,json;print(json.load(sys.stdin).get("image_url",""))')
  curl -sL -o "$W/cut/$(basename $f)" "$url"
done

# 3 并集包围盒：所有帧取同一个裁切框，画面才不会抖
for f in $W/cut/*.png; do magick "$f" -alpha extract -threshold 30% -format "%@\n" info:; done
# 手工取所有结果的 x/y/w/h 并集

# 4 统一裁切 → 缩放 → 居中
magick $W/cut/f_001.png -crop 434x645+159+30 +repage \
  -resize 220x220 -background none -gravity center -extent 250x250 $W/ft/f_001.png

# 5 合成
magick -delay 12 -loop 0 -dispose background $W/ft/f_*.png \
  -channel A -threshold 50% +channel -colors 32 -layers OptimizeTransparency out.gif
```

`scene` 用 `general`。`human` 会把机器人和道具判成背景裁掉，这个题材里常常不适用。

## 加字（闪动版）

字体用 `.PingFang-SC-Semibold`，**4 倍尺寸渲染再缩回**，边缘才圆润（中文字库没有真圆体，这是最省事的近似）。

```bash
# a. 文本 mask（4 倍大）
magick -background none -font PingFang-SC-Semibold -pointsize 104 \
  -fill black -stroke none label:"点赞" -trim +repage /tmp/t_mask.png

# b. 白色粗描边层：把 mask 的 alpha 膨胀
magick /tmp/t_mask.png -channel A -morphology Dilate Disk:9 +channel \
  -fill "#FFFFFF" -colorize 100 /tmp/t_stroke.png

# c. 填充层
magick /tmp/t_mask.png -fill "#FF2B2B" -colorize 100 /tmp/t_fill.png

# d. 叠合并缩到最终尺寸（约 1/4）
magick /tmp/t_stroke.png /tmp/t_fill.png -gravity center -composite \
  -resize 25% /tmp/t_label.png

# e. 贴到每一帧右上角（留 12px 边）
magick $W/ft/f_001.png /tmp/t_label.png -gravity northeast -geometry +12+12 -composite out.png
```

- **描边必须分两遍**：一次 `-annotate` 同时带 `stroke` 和 `fill`，粗描边会把笔画之间的空隙填死。
- **闪动**：每 4 帧把其中一帧换成"奶白填充 `#FFF3D6` + 红描边 + 放大 1.05 倍"重新合成；频率更高会晃眼。
- **位置**：中上或两侧，贴近人物头顶，不要平铺居中。

## 踩坑清单

| 现象 | 原因 | 处理 |
|---|---|---|
| GIF 边缘一圈白毛 | 抠图残留半透明像素 | 合成时 `-channel A -threshold 50% +channel` 转 1-bit alpha |
| 帧与帧之间人物乱跳 | 每帧各自裁切 | 先算所有帧的并集包围盒，统一裁切 |
| 播放时帧被吃掉、节奏变快 | 用了 `-layers Optimize` | 用 `-layers OptimizeTransparency` |
| 帧间出现残影 | 没设 dispose | `-dispose background` |
| GIF 体积超 500KB | 色数/尺寸过高 | `-colors 32`，尺寸 250；仍超标就降到 24 色或 24 帧 |
| 抠图返回空 JSON | 并发调用 | 串行 + 失败重试 3 次 |
| 下载到的文件只有几个字节 | 漏了 `-L` | `curl -sL` |
| 动作没做完就循环 | 视频尾帧不是首帧姿势 | 回到阶段 2，首帧=尾帧重做 |
