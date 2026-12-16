# Flutter OHOS 3.47.9 ARM64 release

解压整个 ZIP，使用 Python 3.10+。在线模式需要 gh CLI 已登录 GitHub 并有 Actions 读取权限。先关闭进行中的 Flutter 构建。

- preview.cmd 或 verify.cmd 下载并预览最近成功、未过期的双补丁 engine 包。在线核对 GitHub ZIP 摘要和运行身份。
- install.cmd 下载、验证、备份并替换。也可把可信的 engine-*.zip 拖到 preview.cmd 或 install.cmd 离线使用。离线仅校验包内 SHA256SUMS、补丁、清单、工具、ARM64 ELF 和 HAR 内库，不能证明包的来源。
- rollback.cmd 恢复最近一次匹配的备份，不需要联网。安装后文件发生其他改动时停止。保留工具目录和 backups。不要并发运行。
- 默认使用 F:\fvm\versions\custom_3.47.9 和 F:\immich_ohos\mobile。可用 python engine.py install --sdk "..." --mobile "..." 指定已有目录，回滚时传同样的参数。

替换 FVM 的 bin/cache/artifacts/engine/ohos-arm64-release/flutter.har、bin/cache/pkg/sky_engine、bin/cache/artifacts/engine/common/flutter_patched_sdk_product 和项目 ohos/har/flutter.har。公共缓存会影响同一 SDK 的其他工程。Linux 工具、两个 gen_snapshot 和独立 libflutter.so 保存到工具旁的 linux-output 专用目录，该目录会整体更新。Windows 的 exe、DLL 和 Dart SDK 保持原样。仅用于已配好对应 Windows OHOS AOT 工具的 SDK，不验证 HAP、snapshot 特性或真机效果。
