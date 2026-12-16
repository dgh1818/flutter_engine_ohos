# GitHub 托管的 OHOS ARM64 release 构建

在 Actions 的 OHOS ARM64 release 页面选择 Run workflow。选择 cloud 编译当前触发 SHA，check 仅检查固定的 HDR 回归基线和产物验证器。仅带 [ohos-ci] 标记且变更本流程文件的指定分支推送会自动试跑。普通代码推送不会启动编译。

使用 GitHub CLI 时，从仓库根目录运行以下命令。

```bash
bash .github/ohos-ci/ohos cloud
bash .github/ohos-ci/ohos check
bash .github/ohos-ci/ohos list
bash .github/ohos-ci/ohos logs RUN_ID
bash .github/ohos-ci/ohos download RUN_ID
```

可选补丁由触发者在运行时提供。仅接受 ci/patches.sha256 中的公开校验值。不要传私密内容，工作流事件、日志或构建产物可能公开。最末参数是放置 ohos-hdr.patch 和 ai-source.patch 的目录。

```bash
bash .github/ohos-ci/ohos cloud hdr 3 /path/to/patches
bash .github/ohos-ci/ohos cloud both 3 /path/to/patches
```

check 使用 e3723005 对应的原始文件和 SHA256，原版 PASS 表示复现历史问题。补丁测试只在提供对应输入时运行。实际引擎编译使用触发提交，若要叠加补丁则相关源文件必须与基线完全一致。

构建机是 GitHub 托管的 Ubuntu 24.04 x64。通过 zhongdaiqi/command-line-tools-for-hmos 的 GitHub Release 获取 Linux CLI 26.0.0.851，校验分片及完整 ZIP 的 SHA256。这是第三方镜像。使用 DEPS_ohos 同步第三方源码，关闭 Fuchsia 依赖及开发者 hooks，通过 ./ohos -t release 和 ./ohos -n har -t release 生成引擎及 HAR。构建需要访问 GitCode、Google、华为软件仓和 GitHub。标准机磁盘、内存与执行时长可能限制完整构建。

只在验证通过后上传引擎，保留 5 天。包含 flutter.har、libflutter.so、Linux 宿主工具子集（含 ARM64 目标 gen_snapshot、patched SDK 和 sky_engine）、manifest.json 与 SHA256SUMS。没有签名或发布应用，也没有做设备运行验证。
