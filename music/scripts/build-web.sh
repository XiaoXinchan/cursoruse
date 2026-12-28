#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WEB="$ROOT/web"
IOS_WWW="$ROOT/ios/MoeKoeMusic/www"

cd "$WEB"
if [[ ! -d node_modules ]]; then
  pnpm install --frozen-lockfile
fi

export VITE_APP_API_URL="${VITE_APP_API_URL:-http://www.chanbaihai.cn:18766/api}"
pnpm run build

rm -rf "$IOS_WWW"
mkdir -p "$IOS_WWW"
cp -R "$WEB/dist/." "$IOS_WWW/"
echo "Frontend copied to $IOS_WWW"
