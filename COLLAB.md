# 双会话协同开发规程（CarRemote）

> 目标：两个账号 / 两个会话同时推进 CarRemote，进度可见、冲突可控、不互相打断构建。
> 适用：只维护苹果端 `CarRemote`（安卓 / CAKOCHE 非主包）。

---

## 0. 唯一事实来源

| 项目 | 值 |
|---|---|
| 仓库 | `https://github.com/shilei756/CarRemote` |
| 基线分支 | `main`（**所有改动最终都要回到 main**） |
| 进度文件 | 仓库根 `PROGRESS.md`（**两边都读、都写**） |
| 看板 | GitHub Issues（标题带 `协作` 前缀） |
| 构建 | GitHub Actions `Build IPA`（workflow_dispatch + push 触发） |
| 云端车模页 | `https://a7b99f27f9c8c3661.app.workbuddy.host/?sharecode=65NAQRQKFS`（静态站点，与 App 内置 `Resources/Cloud3D` 同源） |

---

## 1. 每次开工前的固定三步

```bash
cd /workspace/CarRemote
./scripts/sync.sh          # = git pull --rebase origin main + 打印 PROGRESS.md 最新进展
```

1. **先 pull 再动手**（`git pull --rebase origin main`）——否则会基于旧基线改，合并时炸。
2. **读 `PROGRESS.md` 顶部「当前状态」**——知道对方做到哪、正在做什么。
3. **在 `PROGRESS.md` 末尾追加一行「我开始做什么」**——让对方一眼看到分工。

## 2. 分工与冲突规避

- **尽量不并行改同一个文件**：Swift 侧（`CarRemote/Views/**`、`CarWidget/**`）与 3D 引擎侧（`CarRemote/Resources/Cloud3D/**` + `/workspace/CarCloud3D/**`）天然可分开。
- 必须改同一文件时：各自开分支 `feat/<会话名>-<主题>`，推上去后用 PR 合并到 `main`，**不要直接同时推 main**。
- 提交粒度：一个提交只做一件事；message 用 `feat/fix/docs/perf:` 前缀 + 一句话说明。

```bash
git checkout -b feat/sessionB-xxx
git add -A && git commit -m "feat: xxx"
git push -u origin feat/sessionB-xxx
```

## 3. 进度同步怎么落

两边都在 `PROGRESS.md` 追加（追加，不要覆盖别人的记录）：

```markdown
### 2026-12-25 19:30 · 会话B
- 改了什么：xxx
- 提交：<短 SHA>
- 下一步：xxx
```

同时在 GitHub Issue（看板）上勾掉对应条目，两边都能看到。

## 4. 构建纪律（**最容易互相踩坑的一条**）

`build-ipa.yml` 里有：

```yaml
concurrency:
  group: build-ipa-${{ github.ref }}
  cancel-in-progress: true
```

- 后果：**两个会话同时触发构建，后一个会把前一个排队中的任务直接取消掉**。
- 规矩：**同一时刻只有一个会话负责触发构建**，另一个会话需要包时，先查有没有排队/运行中的任务：

```bash
gh run list --limit 3 --json databaseId,status,displayTitle
```

- macOS 公共 runner **排队满 15 分钟会被 GitHub 自动取消**（不是失败，steps=0）。抢不到就重新 `gh workflow run build-ipa.yml --ref main`，重复几次通常几十秒内就能接单。
- 产物名带版本 + 短 SHA（`CarRemote-1.26.2-b282-...ipa`），**谁构建谁下载**，下载用直链 + 24 段并行（API 直连只有 ~150KB/s）。
- 下载完把 IPA 放到 `/workspace` 并交付给用户，不要让用户自己去 Actions 页面找。

## 5. 凭证（另一个账号怎么接进来）

```bash
# 另一个账号用自己的 PAT（需要 repo scope；改 .github/workflows/** 还需要 workflow scope）
git remote set-url origin https://oauth2:<你的PAT>@github.com/shilei756/CarRemote.git
git ls-remote origin   # 验证能读
```

> 注意：当前仓库里那个 PAT **只有 `repo` scope**，所以
> 「切换 `runs-on` 构建机标签」「去掉 concurrency」这类**改 workflow 文件**的操作，本账号做不了，
> 需要有 workflow scope 的账号在网页端改，或临时把 PAT 换成带 workflow scope 的。

## 6. 沙箱现实约束

- 本地**没有 macOS/Xcode**，iOS 包只能靠 GitHub Actions 出；不能本地 `xcodebuild`。
- 沙箱 Chromium 无 WebGL，**3D 效果无法在沙箱截图验证**，只能靠代码审查 + 用户真机反馈。
- 云端静态站点用 `发布为应用` skill 发布（`node .../sites/scripts/publish.js --dir /workspace/CarCloud3D --language static`），
  **发布前需当轮得到用户明确同意**（覆盖线上内容）。
- App 内置的 `CarRemote/Resources/Cloud3D/` 与云端 `/workspace/CarCloud3D/` 必须同源：
  改完 `viewer.js` → 重建 `bundle.min.js` → 复制进 App 资源目录 → 重新出包。

## 7. 一句话版本

**Git 提交 = 事实，`PROGRESS.md` = 进度，Issue = 看板，一个会话出包。**
