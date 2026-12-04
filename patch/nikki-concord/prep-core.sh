#!/bin/sh
set -eu
dir=${1:-}
[ -d "$dir" ] || { echo "目录不存在：$dir" >&2; exit 1; }
[ -f "$dir/concord.gz" ] || exit 0
gzip -dc "$dir/concord.gz" > "$dir/concord.tmp"
chmod 755 "$dir/concord.tmp"
if printf '%s  %s\n' "$(cat "$dir/core-revision")" "$dir/concord.tmp" | sha256sum -c - >/dev/null 2>&1; then
    mv -f "$dir/concord.tmp" "$dir/concord"
    rm -f "$dir/concord.gz"
    echo "  Nikki Concord 已预解压：$(wc -c < "$dir/concord") 字节，sha256 校验通过"
else
    rm -f "$dir/concord.tmp"
    echo "  concord.gz 与 core-revision 不一致，终止" >&2
    exit 1
fi