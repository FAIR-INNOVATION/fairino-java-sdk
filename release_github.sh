#!/bin/bash
set -euo pipefail

# ========== 出错时打印当前步骤 ==========
CURRENT_STEP="初始化"
on_error() {
    local exit_code=$?
    echo ""
    echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
    echo "发布失败！"
    echo "失败步骤: $CURRENT_STEP"
    echo "退出码: $exit_code"
    echo "仓库可能处于中间状态，请手动检查（如 git merge --abort / git status）"
    echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
    exit "$exit_code"
}
trap on_error ERR

# ========== 参数检查 ==========
if [ $# -ne 2 ]; then
    echo "用法: $0 <版本号> <分支名>"
    echo "示例: $0 1.1.7 3.9.7"
    exit 1
fi

VERSION="$1"
BRANCH="$2"
TAG="v${VERSION}_robot${BRANCH}"
MAIN_BRANCH="main"

echo "========== 开始发布流程 =========="
echo "分支: $BRANCH"
echo "标签: $TAG"

# ========== 同步远程分支信息 ==========
CURRENT_STEP="同步远程分支信息"
git fetch --all --prune --tags

# ========== 0. 检查 tag 是否已存在 ==========
TAG_EXISTS=0
if git rev-parse "$TAG" >/dev/null 2>&1; then
    TAG_EXISTS=1
    echo "标签 $TAG 已存在，进入更新模式"
fi

# ========== 1. 切换到发布分支（不存在则新建） ==========
CURRENT_STEP="切换到发布分支（必要时新建）"

if git show-ref --verify --quiet "refs/heads/$BRANCH"; then
    echo "本地已存在分支 $BRANCH，切换并拉取"
    git checkout "$BRANCH"
    if git ls-remote --exit-code --heads origin "$BRANCH" >/dev/null 2>&1; then
        git pull origin "$BRANCH"
    else
        echo "远程无分支 $BRANCH，跳过拉取"
    fi
elif git show-ref --verify --quiet "refs/remotes/origin/$BRANCH"; then
    echo "远程存在分支 $BRANCH，本地新建并跟踪"
    git checkout -b "$BRANCH" "origin/$BRANCH"
else
    echo "本地和远程都不存在分支 $BRANCH，基于 $MAIN_BRANCH 新建"
    git checkout "$MAIN_BRANCH"
    git pull origin "$MAIN_BRANCH"
    git checkout -b "$BRANCH"
    git push -u origin "$BRANCH"
fi

# ========== 2. 提交到发布分支 ==========
CURRENT_STEP="提交并推送发布分支"
git add .
if git diff --staged --quiet; then
    echo "没有需要提交的更改，跳过 commit"
else
    git commit -m "chore: release $TAG"
fi
git push origin "$BRANCH"

# ========== 3. 处理标签 ==========
if [ "$TAG_EXISTS" -eq 1 ]; then
    CURRENT_STEP="更新已存在的标签 $TAG"

    # 检查发布分支与现有标签之间是否有差异
    if git diff --quiet "$TAG" "$BRANCH" -- . 2>/dev/null; then
        echo "标签 $TAG 与分支 $BRANCH 无变化，无需更新标签"
    else
        echo "检测到变化，更新标签 $TAG 指向分支 $BRANCH 的最新提交"

        # 将标签移动到分支当前提交（annotated tag 需使用 -f）
        git tag -f -a "$TAG" "$BRANCH" -m "release version $TAG"

        # 强制推送更新后的标签到远程
        git push origin "refs/tags/$TAG" --force
        echo "标签 $TAG 已更新并强制推送到远程"
    fi
else
    CURRENT_STEP="打标签并推送"
    git tag -a "$TAG" -m "release version $TAG"
    git push origin "$TAG"
    echo "标签 $TAG 已创建并推送到远程仓库"
fi

# ========== 4. 合并到 main ==========
CURRENT_STEP="切换到 $MAIN_BRANCH 并合并"
git checkout "$MAIN_BRANCH"
git pull origin "$MAIN_BRANCH"
# 仅当分支有未合并内容时才 merge
if ! git merge-base --is-ancestor "$BRANCH" "$MAIN_BRANCH" 2>/dev/null; then
    git merge --no-ff "$BRANCH" -m "Merge branch '$BRANCH'"
    git push origin "$MAIN_BRANCH"
else
    echo "分支 $BRANCH 已合并到 $MAIN_BRANCH，跳过 merge"
fi

CURRENT_STEP="完成"
echo "========== 发布完成 =========="
echo "标签 $TAG 已同步到远程仓库"