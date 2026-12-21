#!/bin/sh
# Prepare the independent user programs shared by rCore chapters 2–8.
set -eu
cd "$(dirname "$0")/../../rCore"

if [ ! -e .git ]; then
    echo '请先在外层仓库执行 git submodule update --init -- rCore' >&2
    exit 1
fi

# The chapter branches carry the patch. main only contains the shared tools.
patch=$(mktemp)
trap 'rm -f "$patch"' EXIT
if [ -f scripts/user-nightly.patch ]; then
    cat scripts/user-nightly.patch > "$patch"
elif ! git show ch2-rattle:scripts/user-nightly.patch > "$patch" 2>/dev/null &&
     ! git show origin/ch2-rattle:scripts/user-nightly.patch > "$patch" 2>/dev/null; then
    echo '找不到 scripts/user-nightly.patch，请先获取 rCore 的 ch2-rattle 分支。' >&2
    exit 1
fi

if [ ! -e user ] && [ ! -L user ]; then
    git clone https://github.com/LearningOS/rCore-Tutorial-Test.git user
elif [ -L user ] || [ ! -e user/.git ]; then
    echo 'rCore/user 已存在，但不是独立的本地 Git 工作区。已保留原路径。' >&2
    exit 1
fi

if git -C user apply --reverse --check < "$patch" 2>/dev/null; then
    echo 'rCore/user 已应用 nightly 补丁，跳过。'
elif git -C user apply < "$patch"; then
    echo '已为 rCore/user 应用 nightly 补丁。'
else
    echo '补丁无法完整应用。请检查 rCore/user 的源码与本地改动，脚本没有覆盖或重置文件。' >&2
    exit 1
fi
