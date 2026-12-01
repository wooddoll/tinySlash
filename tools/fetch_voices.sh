#!/bin/sh
# 맞을 때 신음 소리 (OpenGameArt, CC0)를 받아 assets/oga/ 에 둡니다 (저장소에는 넣지 않음).
#   sh tools/fetch_voices.sh
# - 사람: "Hurt Sound Effects" by EZduzziteh (CC0) https://opengameart.org/content/hurt-sound-effects
# - 몬스터: "Monster Sound Effects Pack" by Ogrebane (CC0) https://opengameart.org/content/monster-sound-effects-pack
# 받은 뒤 Godot 편집기를 한 번 열거나 --import 로 가져오기를 해야 게임에서 들립니다.
set -e
cd "$(dirname "$0")/.."
BASE=https://opengameart.org/sites/default/files
mkdir -p assets/oga/hurt assets/oga/monster assets/oga/_zip
for f in hurt_01_0 hurt_02 hurt_03 hurt_04 hurt_05 hurt_06; do
	curl -fsSL -o "assets/oga/hurt/$f.mp3" "$BASE/$f.mp3"
done
curl -fsSL -o assets/oga/_zip/monster_sfx_pack.zip "$BASE/monster_sfx_pack.zip"
unzip -o -q assets/oga/_zip/monster_sfx_pack.zip -d assets/oga/_zip/monster
# 소리 파일만 한 폴더로 (하위 폴더 이름은 팩마다 다름)
# macOS 압축의 ._ 쓰레기 파일은 뺌
find assets/oga/_zip/monster -type f -not -path '*__MACOSX*' -not -name '._*' \( -iname '*.wav' -o -iname '*.ogg' -o -iname '*.mp3' \) -exec cp {} assets/oga/monster/ \;
rm -rf assets/oga/_zip
ls assets/oga/hurt assets/oga/monster
