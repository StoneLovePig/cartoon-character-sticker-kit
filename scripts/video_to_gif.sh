#!/usr/bin/env bash
# 视频 → 透明底动态表情包 GIF
# 用法: video_to_gif.sh <视频URL或本地路径> <输出名> [尺寸=250] [帧率=8] [颜色数=32] [输出目录=.]
# 依赖: ffmpeg, magick (ImageMagick 7), mediakit-cli, curl, python3
set -euo pipefail

SRC="$1"; NAME="$2"; SIZE="${3:-250}"; FPS="${4:-8}"; COLORS="${5:-32}"; OUTDIR="${6:-.}"
mkdir -p "$OUTDIR"
OUT="$OUTDIR/${NAME}.gif"

WORK="$(mktemp -d /tmp/sticker.XXXXXX)"
FR="$WORK/fr"; CUT="$WORK/cut"; FT="$WORK/ft"
mkdir -p "$FR" "$CUT" "$FT"
MAGICK="$(command -v magick || command -v convert)"

# 1. 取源
IN="$SRC"
if [[ "$SRC" =~ ^https?:// ]]; then
  IN="$WORK/src.mp4"
  curl -sL -o "$IN" "$SRC"
fi

# 2. 抽帧（帧率直接决定 GIF 流畅度与体积）
ffmpeg -y -loglevel error -i "$IN" -vf "fps=$FPS" "$FR/f_%03d.png"
TOTAL=$(ls "$FR" | wc -l | tr -d ' ')
echo "抽帧 $TOTAL 张"

# 3. 逐帧抠图（必须串行，并发会返回空结果；URL 必须 -L 下载）
i=0
for f in "$FR"/f_*.png; do
  i=$((i+1)); b=$(basename "$f"); url=""
  for try in 1 2 3; do
    out=$(mediakit-cli image remove-image-background --image-url "$f" --scene general 2>/dev/null || true)
    url=$(printf '%s' "$out" | python3 -c 'import sys,json,re
t=sys.stdin.read()
try:
    d=json.loads(t)
    d=d.get("data",d) or {}
    print(d.get("image_url","") or "")
except Exception:
    m=re.search(r"https?://[^\s\"}]+",t); print(m.group(0) if m else "")' 2>/dev/null || true)
    [[ -n "$url" ]] && break
    sleep 1
  done
  [[ -z "$url" ]] && { echo "抠图失败: $b" >&2; exit 1; }
  curl -sL -o "$CUT/$b" "$url"
  [[ -s "$CUT/$b" ]] || { echo "下载失败: $b" >&2; exit 1; }
  [[ $((i % 8)) -eq 0 ]] && echo "  抠图 $i/$TOTAL"
done

# 4. 全部帧的并集包围盒（保证每帧位置一致，不抖）
read -r UX UY UW UH < <(python3 - "$CUT" "$MAGICK" <<'PY'
import subprocess, sys, glob, os
cut, magick = sys.argv[1], sys.argv[2]
x1=y1=10**9; x2=y2=-1
for p in sorted(glob.glob(os.path.join(cut,"*.png"))):
    out=subprocess.run([magick,p,"-alpha","extract","-threshold","30%","-format","%@","info:"],
                       capture_output=True,text=True).stdout.strip()
    if not out or "x" not in out: continue
    wh,off=out.split("+",1)
    if "+" in off: ox,oy=off.split("+")
    else: ox,oy=off.split("-"); ox,oy="-"+ox,"-"+oy
    w,h=wh.split("x"); ox,oy,w,h=int(ox),int(oy),int(w),int(h)
    if w<=0 or h<=0: continue
    x1=min(x1,ox); y1=min(y1,oy); x2=max(x2,ox+w); y2=max(y2,oy+h)
if x2<0: print("0 0 1 1"); sys.exit()
print(x1,y1,x2-x1,y2-y1)
PY
)
echo "并集包围盒: ${UW}x${UH}+${UX}+${UY}"

# 5. 统一裁切 → 等比缩放到 88% 画布 → 居中留白
BOX=$(( SIZE * 88 / 100 ))
i=0
for f in "$CUT"/f_*.png; do
  i=$((i+1)); b=$(basename "$f")
  "$MAGICK" "$f" -crop "${UW}x${UH}+${UX}+${UY}" +repage \
    -resize "${BOX}x${BOX}" -background none -gravity center -extent "${SIZE}x${SIZE}" \
    "$FT/$b"
done

# 6. 合成 GIF（1-bit alpha 去半透明毛边；色数自己定，越低体积越小）
DELAY=$(( 100 / FPS ))
"$MAGICK" -delay "$DELAY" -loop 0 -dispose background "$FT"/f_*.png \
  -channel A -threshold 50% +channel \
  -colors "$COLORS" -layers OptimizeTransparency \
  "$OUT"

echo "完成: $OUT"
"$MAGICK" identify -format "尺寸 %wx%h | 帧数 %n | 体积 %b\n" "$OUT"
