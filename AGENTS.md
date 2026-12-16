# AGENTS.md

Arch Linux 私有仓库：Cloudflare Worker (`index.js`) 代理 R2；GitHub Actions 从 AUR/Git 构建、签名、发布包并自动检查更新。文档与提交信息使用中文。

## 常用命令

```bash
npm test                  # test:js + test:py，提交前必跑
npm run test:js           # node --test test/test_worker.mjs
npm run test:py           # python3 -m unittest discover -s test -p 'test_*.py' -v
python3 -m unittest discover -s test -p 'test_version.py' -v   # 跑单个测试文件
npm run dev               # wrangler dev --remote（连真实远端 R2，非本地 mock）
```

Python 测试依赖 `requirements.txt`（PyYAML、boto3、requests）。测试不启动 Worker 或真实网络。

## 代码结构

- `index.js`：Worker 入口，`env.ARCH_REPO` 绑定 R2；无 Range 时直接 `get`，有 Range 先 `head` 取大小再 `get(range)`。包产物支持原始 key 回退 `packages/<key>`（兼容历史布局）。上传脚本把 `.pkg.tar.zst(.sig)` 按 basename 放 `packages/`，其余（`devcxl.db*`、`.gpg`）放根路径。
- `lib/version.py`：包版本比较与文件名解析的唯一实现，必须保持 pacman `vercmp` 语义；`check-aur-updates`、`clean-old-packages`、`download-r2` 都 import 它，改动需跑 `test_version.py`。
- `.github/packages.yml`：受监控包清单。条目支持 `allowed-source-patterns`（PKGBUILD source URL 白名单，审计脚本按包名读取）和可选 `patches`（相对仓库根的补丁，在 `build-aur-action` 中 `makepkg` 前 `git apply`）。未配置白名单仅产生 WARNING；配置后 source URL 不匹配白名单为 ERROR 阻断构建。
- `.github/<name>-action/`、`.github/generator_database/`：自研 composite/docker Action；每个目录配 `action.yml` + 脚本，路径在 workflow 中用 `./.github/...` 引用。
- `docs/adr/`、`docs/dev/specs/`：安全扫描流水线设计与规格；`docs/dev/tasks/` 是历史任务单，不保证与现状一致。

## 流水线与约束

- 更新链路：`check-aur-updates.yml` 定时检测 → 触发 `security-scan.yml`（quick-gate / ai-review / dependency-scan 三层并行）→ 全通过后 `gh workflow run build.yml`。手动 `build.yml` 可用 `skip-audit=true` 跳过 PKGBUILD 审计。
- `build.yml` 与 `remove-package.yml` 共享 `concurrency: group: repo-db-build`，因为流程是「下载 R2 快照 → 重建并签名数据库 → 上传 → 清理」，并发会破坏一致性；不要拆掉或并行化。
- `remove-package.yml` 只删除已从 `packages.yml` 移除的包（否则校验直接失败），并在上传前确认数据库不含该包；`generator_database` 会拒绝空仓库并强制校验签名与短名 `.db/.files` 符号链接。
- workflow 输入 `package-name`/`source-url` 有正则和 https host 白名单校验（`aur.archlinux.org`、`github.com`、`gitlab.com`），新增 clone 逻辑应复用 `.github/clone-source-with-retry.sh` / `build-aur-action` 的校验与重试模式。
- 第三方 action 一律固定到 commit SHA 并保留 `# vX.Y.Z` 注释（Dependabot 维护，见 `.github/dependabot.yml`）；不要改成浮动 tag。
- 部署 workflow 仅在 push 到 `master` 且改动 `index.js`（或 `v*` tag）时触发；只改 `wrangler.toml` 需手动 `workflow_dispatch`。

## 添加包规则

- 当用户要求添加包时，如果必须在本仓库内创建 patch 才能完成添加（如修复上游 PKGBUILD 的审计、构建或安全审查问题），说明该包本身存在缺陷：必须停止添加，并明确通知用户该包存在什么缺陷，不得擅自创建补丁绕过。

## 测试注意

- `test/test_security_scan_workflow.py`、`test/test_build_aur_action.py` 等直接解析 workflow YAML / shell 脚本并断言关键字符串（如 `timeout 60 git clone`、retry helper 路径、`pi --model "opencode-go/$AI_MODEL"`、`.gitignore` 含 `aur-source/`）。修改 workflow 或脚本时同步更新对应测试，而不是只改文档。
- `package-lock.json` 被 `.gitignore` 忽略且未纳入版本控制；不要强行提交。`aur-source/`、`.wrangler/`、`__pycache__/` 也在忽略列表。
