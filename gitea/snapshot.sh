#!/bin/sh
set -eu

sh /app/check-storage.sh
source_dir=/var/lib/gitea/git/repositories/miklyx
backup_root=/var/lib/gitea/github-snapshots
backup_dir="$backup_root/$(date -u +%Y-%m-%d)"
mkdir -p "$backup_dir"

count=0
for repo in "$source_dir"/*.git; do
    [ -d "$repo" ] || continue
    git --git-dir="$repo" rev-parse --git-dir >/dev/null
    if ! git --git-dir="$repo" show-ref --quiet; then
        echo "Skipping empty repository: $(basename "$repo")"
        continue
    fi
    name=$(basename "$repo" .git)
    temp="$backup_dir/.$name.bundle.tmp"
    git --git-dir="$repo" bundle create "$temp" --all
    git --git-dir="$repo" bundle verify "$temp"
    mv -f "$temp" "$backup_dir/$name.bundle"
    count=$((count + 1))
done

if [ "$count" -eq 0 ]; then
    echo "No non-empty repositories were backed up" >&2
    exit 1
fi

find "$backup_root" -type f -name '*.bundle' -mtime +14 -delete
find "$backup_root" -mindepth 1 -type d -empty -delete
echo "Backed up $count repositories"
