# Flutter OHOS 3.47.9 HDR

[简体中文](README.md) | **English**

This branch is a Flutter SDK and Engine fork for OpenHarmony / HarmonyOS apps, based on the [CPF-Flutter OpenHarmony adaptation](https://gitcode.com/CPF-Flutter/flutter_flutter). It is used by applications such as [Immich OHOS](https://github.com/dgh1818/immich_ohos) and includes changes for HDR images and local pixel color handling.

This is a personally maintained fork. Select `oh-3.47.9-dev-hdr` explicitly; `oh-3.47.9-hdr-upstream-align` is a separate experimental branch. Engine artifacts from different branches or Flutter versions are not interchangeable.

## Get the source

```bash
git clone --branch oh-3.47.9-dev-hdr https://github.com/dgh1818/flutter_engine_ohos.git
cd flutter_engine_ohos

git rev-parse HEAD
```

The repository contains source code, not a complete prebuilt SDK and engine for this branch. The upstream downloads retained below are upstream releases for their respective versions; they do not necessarily include this branch's HDR changes. The string shown by `flutter --version` depends on Git tags and SDK state, so record the source commit and artifact hashes when reproducing a build.

## Prepare the build environment

Prepare Linux or WSL, Git, Python 3, `depot_tools` / `gclient`, and a working OpenHarmony / HarmonyOS SDK with Node.js, ohpm, and hvigor. Add `depot_tools` and the SDK tools to `PATH`, and set `DEVECO_SDK_HOME` for your installation. See the [Engine build guide](engine/README.md) and the upstream development links below for environment and dependency details.

From the repository root, prepare the gclient configuration and sync Engine dependencies:

```bash
cp engine/scripts/ohos.gclient .gclient
# Edit .gclient: set url to this GitHub repository and keep deps_file: DEPS_ohos.
gclient sync
```

Third-party sources and revisions are selected by `DEPS_ohos` and gclient; individual forks are not required to use this branch. The first sync downloads substantial dependencies and requires access to their configured hosts. After completing the remaining steps in the [Engine build guide](engine/README.md), check that you are using Flutter from this repository:

```bash
export FLUTTER_OHOS_ROOT="$(pwd)"
export PATH="$FLUTTER_OHOS_ROOT/bin:$PATH"
flutter --version
flutter doctor -v
```

## Build the OHOS ARM64 release engine

Run these commands from the repository's `engine` directory. Adjust parallelism for available memory; if `FLUTTER_OHOS_BUILD_JOBS` is unset, the build tool uses its default.

```bash
cd "$FLUTTER_OHOS_ROOT/engine"
export FLUTTER_OHOS_BUILD_JOBS=3
./ohos -t release
```

After a successful build, target artifacts are in `engine/src/out/ohos_release_arm64/` and host tools are in `engine/src/out/host_release/`. To generate the HAR separately after compiling the target and configuring the SDK, ohpm, and hvigor, run:

```bash
./ohos -n har -t release
```

Check `ohos_release_arm64/flutter.har`, `libflutter.so`, `flutter_patched_sdk/`, `gen/dart-pkg/sky_engine/`, and the `gen_snapshot` tool for the correct host and target. Run `./ohos --help` for supported build types and architectures. Treat the build as complete only after the command succeeds and its artifacts have been checked.

## Build an app with the local engine

The Flutter framework, Dart / `sky_engine`, patched SDK, host tools, and target tools must match the engine. Replacing only `flutter.har`, or merely naming an FVM directory 3.47.9, does not establish that match. Use the SDK source from this branch and artifacts from the same build. A plain `flutter build hap` may use cached or downloaded artifacts that do not contain this branch's changes.

On the same Linux / WSL host, after setting up the OHOS app build environment, select the local engine as follows:

```bash
cd /path/to/your_flutter_app
flutter build hap --release --target-platform ohos-arm64 \
  --local-engine-src-path="$FLUTTER_OHOS_ROOT/engine/src" \
  --local-engine=ohos_release_arm64 \
  --local-engine-host=host_release
```

Make sure `flutter` resolves to the SDK from this branch. The platform that runs a build tool and the app's target architecture are different concerns: a Windows app build needs a Windows-hosted tool that generates matching OHOS ARM64 AOT output; a Linux `gen_snapshot` cannot be used directly on Windows. See the [Engine build guide](engine/README.md) for build environments and signing.

From the app directory, compare the HAR used by the project with the locally built HAR:

```bash
sha256sum "$FLUTTER_OHOS_ROOT/engine/src/out/ohos_release_arm64/flutter.har" \
  ohos/har/flutter.har
```

To check the engine in the final HAP, compare the SHA-256 of `package/libs/arm64-v8a/libflutter.so` inside the HAR with `libs/arm64-v8a/libflutter.so` inside the HAP. The HAP filename and output path depend on the build and signing configuration.

## HDR APIs and validation

This branch provides `SetHdr.enableHdr`, image dynamic-range policies, and the `ohosColorSpace` parameter for `ImageDescriptor.raw` in `dart:ui`. See [set_hdr.dart](engine/src/flutter/lib/ui/set_hdr.dart) and [painting.dart](engine/src/flutter/lib/ui/painting.dart) for the signatures. For example, in an OHOS app using this SDK:

```dart
import 'dart:ui' as ui;

void setImageHdrEnabled(bool enabled) {
  ui.SetHdr.enableHdr(enable_hdr: enabled);
}
```

The app must also pass the actual decoded pixel format, color space, and dynamic-range policy. Availability depends on the device, OS, image format, and app configuration. Source code or a successful build alone does not establish that all HDR modes, formats, or visual results have been validated on devices.

## Licenses

See [LICENSE](LICENSE) for the Flutter source license and [PATENT_GRANT](PATENT_GRANT) for Google's additional patent grant. OpenHarmony adaptations and third-party components may have their own license files, such as [LICENSE_KHZG](LICENSE_KHZG). Follow the applicable files and third-party notices when using or distributing the software.

---

## Upstream documentation

The following content is retained from upstream; its download links, version plans, and repository information refer to the upstream projects.

## Description

This repository is the **OpenHarmony** adaptation of the **[Flutter SDK](https://github.com/flutter/flutter)** and **[Flutter Engine](https://github.com/flutter/flutter/tree/master/engine)**. The current version branch is based on the official Flutter community [![Flutter Version](https://img.shields.io/badge/Flutter-3.47.9-blue?logo=flutter)](https://github.com/flutter/flutter/commit/c197ca5199e9ee5661e865596c9c07294dfab51c), maintained by the OpenHarmony-Flutter team. Developers can use the familiar Flutter technology stack to develop OpenHarmony applications, and can also build the Flutter Engine with OpenHarmony support from the source code in this repository.

> For information on version planning and branch strategy, see: [Flutter OH Version Planning and Branch Strategy](https://gitcode.com/CPF-Flutter/flutter_flutter/wiki/Flutter-OH%E7%89%88%E6%9C%AC%E6%BC%94%E8%BF%9B%E8%A7%84%E5%88%92%E5%92%8C%E5%88%86%E6%94%AF%E7%AD%96%E7%95%A5.md)

## Repository Structure

In Flutter version 3.47.9, the Engine source code has been merged into the `engine/` directory of this repository. There is no need to clone the Engine repository separately.

```json
flutter_flutter/                 # Root Directory
├── packages/                    # Flutter SDK framework
│   ├── flutter/                 # Flutter framework
│   ├── flutter_tools/           # Flutter CLI tools
│   └── ...
├── engine/                      # Flutter Engine
└── ...
```

## Guides

### Application Development

- [Flutter OH Development Documentation](https://gitcode.com/openharmony-tpc/flutter_samples/blob/master/README.en.md)
- [Flutter OH Environment Setup Guide](https://gitcode.com/openharmony-tpc/flutter_samples/blob/master/ohos/docs/03_environment/OpenHarmony-flutter-environment-setup.md)
- [Flutter OH Application Build Guide](https://gitcode.com/openharmony-tpc/flutter_samples/blob/master/ohos/docs/04_development/OpenHarmony-flutter%E5%BA%94%E7%94%A8%E6%9E%84%E5%BB%BA%E6%8C%87%E5%AF%BC.md)
- [Flutter OH Third-party Library Adaptation List](https://gitcode.com/OpenHarmony-Flutter/docs/blob/main/ThirdpartyLibrarites.en.md)
- [Flutter Official Development Guide and API Documentation](https://docs.flutter.dev/)

### Building the Engine

- [Flutter OH Engine Build Guide](https://gitcode.com/openharmony-tpc/flutter_samples/blob/master/ohos/docs/03_environment/Flutter-OH-engine%E6%9E%84%E5%BB%BA%E6%8C%87%E5%AF%BC.md)

#### Artifact Downloads by Platform

**Windows**

| Flutter Version | Architecture | Ref | Release Date | Dart Version |
| :--- | :--- | :--- | :--- | :--- |
| [3.41.9+ohos-1.0.2](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/windows/flutter_windows_3.41.9+ohos-1.0.2.zip) | x64 | 62357a93 | 2026/9/30 | 3.11.5 |
| [3.35.7+ohos-1.0.5](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/windows/flutter_windows_3.35.7+ohos-1.0.5.zip) | x64 | 04d2008b | 2026/9/30 | 3.9.2 |
| [3.27.4+ohos-1.0.9](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/windows/flutter_windows_3.27.4+ohos-1.0.9.zip) | x64 | cdb95e38 | 2026/9/30 | 3.6.2 |
| [3.22.3+ohos-1.1.6](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/windows/flutter_windows_3.22.3+ohos-1.1.6.zip) | x64 | 7f8c5fa7 | 2026/9/30 | 3.4.4 |
| [3.7.12-ohos-1.1.7](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/windows/flutter_windows_3.7.12-ohos-1.1.7.zip) | x64 | 5deae4b9 | 2025/11/6 | 2.19.6 |

**MacOS**

| Flutter Version | Architecture | Ref | Release Date | Dart Version |
| :--- | :--- | :--- | :--- | :--- |
| [3.41.9+ohos-1.0.2](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_3.41.9+ohos-1.0.2.zip) | x64 | 62357a93 | 2026/9/30 | 3.11.5 |
| [3.41.9+ohos-1.0.2](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_arm64_3.41.9+ohos-1.0.2.zip) | arm64 | 62357a93 | 2026/9/30 | 3.11.5 |
| [3.35.7+ohos-1.0.5](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_3.35.7+ohos-1.0.5.zip) | x64 | 04d2008b | 2026/9/30 | 3.9.2 |
| [3.35.7+ohos-1.0.5](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_arm64_3.35.7+ohos-1.0.5.zip) | arm64 | 04d2008b | 2026/9/30 | 3.9.2 |
| [3.27.4+ohos-1.0.9](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_3.27.4+ohos-1.0.9.zip) | x64 | cdb95e38 | 2026/9/30 | 3.6.2 |
| [3.27.4+ohos-1.0.9](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_arm64_3.27.4+ohos-1.0.9.zip) | arm64 | cdb95e38 | 2026/9/30 | 3.6.2 |
| [3.22.3+ohos-1.1.6](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_3.22.3+ohos-1.1.6.zip) | x64 | 7f8c5fa7 | 2026/9/30 | 3.4.4 |
| [3.22.3+ohos-1.1.6](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_arm64_3.22.3+ohos-1.1.6.zip) | arm64 | 7f8c5fa7 | 2026/9/30 | 3.4.4 |
| [3.7.12-ohos-1.1.7](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_3.7.12-ohos-1.1.7.zip) | x64 | 5deae4b9 | 2025/11/6 | 2.19.6 |
| [3.7.12-ohos-1.1.7](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/macos/flutter_macos_arm64_3.7.12-ohos-1.1.7.zip) | arm64 | 5deae4b9 | 2025/11/6 | 2.19.6 |

**Linux**

| Flutter Version | Architecture | Ref | Release Date | Dart Version |
| :--- | :--- | :--- | :--- | :--- |
| [3.41.9+ohos-1.0.2](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/linux/flutter_linux_3.41.9+ohos-1.0.2.tar.xz) | x64 | 62357a93 | 2026/9/30 | 3.11.5 |
| [3.35.7+ohos-1.0.5](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/linux/flutter_linux_3.35.7+ohos-1.0.5.tar.xz) | x64 | 04d2008b | 2026/9/30 | 3.9.2 |
| [3.27.4+ohos-1.0.9](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/linux/flutter_linux_3.27.4+ohos-1.0.9.tar.xz) | x64 | cdb95e38 | 2026/9/30 | 3.6.2 |
| [3.22.3+ohos-1.1.6](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/linux/flutter_linux_3.22.3+ohos-1.1.6.tar.xz) | x64 | 7f8c5fa7 | 2026/9/30 | 3.4.4 |
| [3.7.12-ohos-1.1.7](https://repo.huaweicloud.com/flutter-ohos/flutter_infra_release/flutter/releases/stable/linux/flutter_linux_3.7.12-ohos-1.1.7.tar.xz) | x64 | 5deae4b9 | 2025/11/6 | 2.19.6 |

## Upgrade Guide

see: [Flutter OH Version Upgrade Guide](https://gitcode.com/openharmony-tpc/flutter_samples/blob/master/ohos/docs/10_appendix/Flutter-OH%E7%89%88%E6%9C%AC%E5%8D%87%E7%BA%A7%E6%8C%87%E5%AF%BC.md)

## Supported Commands

List of commands adapted for OpenHarmony development:

| Command Name | Command Description              | Usage Instructions                                           |
| ------------ | -------------------------------- | ------------------------------------------------------------ |
| doctor       | environment detection            | `flutter doctor`                                             |
| config       | environment configuration        | `flutter config --<key> <value>`                             |
| create       | Create a new project             | `flutter create --platforms [ohos,android,ios] --org <org> <appName>` |
| create       | Create module template           | `flutter create -t module <module_name>`                     |
| create       | Create plugin template           | `flutter create -t plugin --platforms [ohos,android,ios] <plugin_name>` |
| create       | Create plugin_ffi template       | `flutter create -t plugin_ffi --platforms [ohos,android,ios] <plugin_name>` |
| devices      | Connected device discovery       | `flutter devices`                                            |
| install      | application installation         | `flutter install -t <deviceId> <hap_file_path>`              |
| assemble     | resource packaging               | `flutter assemble`                                           |
| build        | Test application build           | `flutter build hap --debug [--target-platform ohos-arm64] [--local-engine=<ohos-compatible debug engine path>]` |
| build        | Formal application build         | `flutter build hap --release [--target-platform ohos-arm64] [--local-engine=<ohos-compatible release engine path>]` |
| run          | application run                  | `flutter run [--local-engine=<ohos-compatible engine path>]` |
| attach       | debug mode                       | `flutter attach`                                             |
| screenshot   | screenshot                       | `flutter screenshot`                                         |
| pub          | Obtains the dependencies.        | `flutter pub get`                                            |
| clean        | Clears the project dependencies. | `flutter clean`                                              |
| cache        | Clears global cache data.        | `flutter pub cache clean`                                    |
| upgrade    | Upgrades the SDK version.        | `flutter upgrade`                                            |

## FAQ

1. After switching to FLUTTER_STORAGE_BASE_URL, you need to delete the \<flutter\>/bin/cache directory and execute Flutter clean in the project before running it again.

2. If you encounter the error: `The SDK license agreement is not accepted`, please execute the following command and compile again:

   ```shell
   ./ohsdkmgr install ets:9 js:9 native:9 previewer:9 toolchains:9 --sdk-directory='/home/xc/code/sdk/ohos-sdk/' --accept-license
   ```

3. If you are using the Beta version of DevEco Studio and encounter the error "must have required property 'compatibleSdkVersion', location: demo/ohos/build-profile.json5:17:11" when building the project, please refer to the [DevEco Studio Configuration File](vscode-file://vscode-app/e:/Microsoft VS Code/resources/app/out/vs/code/electron-browser/workbench/workbench.html) documentation, specifically the section [Project-level build-profile.json5 File → products](vscode-file://vscode-app/e:/Microsoft VS Code/resources/app/out/vs/code/electron-browser/workbench/workbench.html), to configure the `compatibleSdkVersion` property.

4. If you are prompted with an installation error: `fail to verify pkcs7 file`, please execute the command

   ```shell
   hdc shell param set persist.bms.ohCert.verify true
   ```

5. Linux virtual machine cannot directly discover OpenHarmony devices through hdc

   Solution: In the Windows host, open the hdc server.The specific instructions are as follows:

   ```shell
   hdc kill
   hdc -s serverIP:8710 -m
   ```

   Configure environment variables in Linux:

   ```shell
   HDC_SERVER=<serverIP>
   HDC_SERVER_PORT=8710
   ```

   After the configuration is completed, the flutter sdk can complete the device connection through the hdc server. You can also refer to [official guidance](https://docs.openharmony.cn/pages/v5.0/zh-cn/device-dev/subsystems/subsys-toolchain -hdc-guide.md/#hdc-client%E5%A6%82%E4%BD%95%E8%BF%9C%E7%A8%8B%E8%AE%BF%E9%97%AEhdc-server) .

6. An error occurred when building the Hap task: Error: The hvigor depends on the npmrc file. Configure the npmrc file first.

   Please create a file `.npmrc` in the user home directory `~`. This configuration can also refer to [DevEco Studio Official Documentation](https://developer.harmonyos.com/cn/docs/documentation/doc-guides-V3/environment_config-0000001052902427-V3). Edit the content as follows:

   ```json
   registry=https://repo.huaweicloud.com/repository/npm/
   @ohos:registry=https://repo.harmonyos.com/npm/
   ```

7. Symptom Logs are lost during log query.
   Solution：Disable global logs and enable only logs in your domain

   ```shell
   # Step 1: Disable log printing for all domains (some special logs cannot be disabled)
   hdc shell hilog -b X
   # Step 2: Only enable logs for your own domain
   hdc shell hilog <level> -D <domain>
   # Where <level> is the log print level: D/I/W/E/F, <domain> is the number before Tag
   # Example:
   # To print logs for A00000/XComFlutterOHOS_Native, set: hdc shell hilog -b D -D A00000
   # Note: The above settings will be lost after machine restart. If you want to continue using them, you need to set them again.
   ```

8. If the debug signature application cannot be started on API 11BETA1, it can be resolved by changing the signature to an official signature or opening the developer mode on the mobile terminal (steps: Settings -> General -> Developer mode).

9. If `Invalid CEN header (invalid zip64 extra data field size)` is abnormal, please replace the JDK version, see [JDK-8313765](https://bugs.openjdk.org/browse/JDK-8313765).

10. An error occurs when running a debug version of the Flutter application on a HarmonyOS device (release and profile versions are normal)

    1. Error message: `Error while initializing the Dart VM: Wrong full snapshot version, expected '8af474944053df1f0a3be6e6165fa7cf' found 'adb4292f3ec25074ca70abcd2d5c7251'`
    2. Solution: Perform the following actions in sequence
       1. Set environment variables `export FLUTTER_STORAGE_BASE_URL=https://flutter-ohos.obs.cn-south-1.myhuaweicloud.com`
       2. Delete the cache in the<Flutter>/bin/cache directory
       3. Execute `fluent clean` to clear the project compilation cache
       4. Execute `flutter run -d $DEVICE --debug`
    3. Additional information: If a similar error occurs while running Android or iOS, you can also try restoring the environment variable FLUTTER_STORAGE_BASE_URL , clearing the cache, and then running again.

11. After the ROM update of Beta 2 version, it no longer supports requesting anonymous memory with execution permission, resulting in debug crashing.

    1. Solution: Update flutter_flutter to a version after a44b8a6d (2024-07-25).

    2. Key logs:

       ```json
           #20 at attachToNative (oh_modules/.ohpm/@ohos+flutter_ohos@g8zhdaqwu8gotysbmqcstpfpcpy=/oh_modules/@ohos/flutter_ohos/src/main/ets/embedding/engine/FlutterNapi.ets:78:32)
           #21 at attachToNapi (oh_modules/.ohpm/@ohos+flutter_ohos@g8zhdaqwu8gotysbmqcstpfpcpy=/oh_modules/@ohos/flutter_ohos/src/main/ets/embedding/engine/FlutterEngine.ets:144:5)
           #22 at init (oh_modules/.ohpm/@ohos+flutter_ohos@g8zhdaqwu8gotysbmqcstpfpcpy=/oh_modules/@ohos/flutter_ohos/src/main/ets/embedding/engine/FlutterEngine.ets:133:7)
       ```

12. Build Hap command directly execute `flutter build hap`, no longer need `--local-engine` parameter, directly from the cloud to obtain the compilation product

13. After the environment is configured, the system crashes when the flutter command is executed.

    1. Solution：Add git environment variable configuration in windows environment.

       ```shell
       export PATH=<git path>/cmd:$PATH
       ```

14. If `flutter pub cache clean` is executed normally, `flutter clean` will report an error. If update command is executed according to the error message, it has no effect.

    1. Solution：To avoid this problem, comment out the configuration in the build.json5 file.

    2. Error message:

       ```json
        #Parse ohos module. json5 error: Exception: Can not found module.json5 at
        #D:\pub_cache\git\flutter_packages-b00939bb44d018f0710d1b080d91dcf4c34ed06\packages\video_player\video_player_ohos\ohossrc\main\module.json5.
        #You need to update the Flutter plugin project structure.
        #See
        #https://gitcode.com/openharmony-tpc/flutter_samples/blob/master/ohos/docs/09_specifications/update-flutter-plugin-structure.md
       ```

15. An error message indicating path verification occurs when `flutter build hap` is executed.

    1. Solution:

       - Open the ohos-project-build-profile-schema.json file in deveco installation path D:\DevEco Studio\tools\hvigor\hvigor-ohos-plugin\res\schemas.
       - Find the line containing: "pattern": "^(\\./|\\.\\./)[\\s\\S]+$" in the file and delete it.

    2. Error message:

       ```json
        #hvigor  ERROR: Schema validate failed.
        #        Detail: Please check the following fields.
        #instancePath: 'modules[1].scrPath',
        #keyword: 'pattern'
        #params: { pattern:'^(\\./|\\.\\./)[\\s\\S]+$' },
        #message: 'must match pattern "^(\\./|\\.\\./)[\\s\\S]+$"',
        #location: 'D:/work/videoplayerdemo/video_cannot_stop_at_background/ohos/build-profile.json:42:146'
       ```

16. Execute `flutter build hap` report an error.

    1. Solution: Open the core-module-model-impl.js file in the DevEco installation path D:\DevEco Studio\tools\hvigor\hvigor-ohos-plugin\src\model\module, and modify the findBelongProjectPath method (requires administrator privileges, you can save as and replace):

       ```
        findBelongProjectPath(e) {
          if (e === path_1.default.dirname(e)) {
             return this.parentProject.getProjectDir()
          }
        }
       ```

    2. Error message:

       ```json
       # hvigor  ERROR: Cannot find belonging project path for module at D:\.
       # hvigor  ERROR:  BUILD FAILED in 2s 556ms.
       #Running Hvigor task assembleHap...
       #Oops; flutter has exited unexpectedly: "ProcessException: The command failed
       #  <Command: hvigorw --mode module -p module=video_player_ohos@default -p product=default assmbleHar --no-daemon"
       #A crash report has been written to D:\work\videoplayerdemo\video_cannot_stop_at_background\flutter_03.log.
       ```

17. DevEco-Studio(5.0.3.600 Beta3), Windows version compilation error for Flutter app

    1. Solution: Update flutter_flutter to version after c6fbac2b (2024-08-09).

    2. Key logs:

       ```json
       hvigor ERROR: Schema validate failed.
       	Detail: Please check the following fields.
       	{
       		instancePath: 'modules[2].srcPath',
       		keyword: 'pattern',
       		params: { pattern: '^(\\./|\\.\\./)[\\s\\S]+$' },
       		message: 'must match pattern "^(\\./|\\.\\./)[\\s\\S]+$"',
       }
       ```

18. Executing `flutter clean` in .ohos's project reported an error, and then executing `flutter pub get` also reported an error.

    1. Solution：Delete the .ohos folder and execute `flutter pub get` again

    2. Error message：

       ```json
          Oops; flutter has exited unexpectedly: "PathNotFoundException: Cannot open file, path = 'D:\code\.ohos\build-profile.json5' (OS Error: The system cannot find the file specified., error = 2)".
          A crash report has been written to D:\code\flutter_01.log.
       ```

19. White screen, crashes, or similar issues occur when running the emulator.

    1. The emulator supports debugging on macOS (ARM64) and Windows (x64), but not macOS (x86).
    2. Since the emulator does not currently support Vulkan, please try following the steps in section 2.1. Disable Impeller and try again.

20. Compilation or runtime failure in Flutter profile mode

    1. Please add the buildModeSet field in the ohos project build_profile.json5. You can refer to [complex_layout](./dev/benchmarks/complex_layout/ohos/build-profile.json5).

    2. Error message:

       ```json
       hvigor ERROR: Build mode 'profile' used in command line is not declared in buildModeSet in /xxx/example/ohos/build-profile.json5.
       ```

> [More FAQs](https://gitcode.com/openharmony-tpc/flutter_samples/blob/master/ohos/docs/08_FAQ/README.md)

## Contributing

If you would like to contribute code to Flutter-OH, please refer to the [Flutter-OH Contributor PR Guide](https://gitcode.com/openharmony-tpc/flutter_flutter/wiki/Flutter_OH%E4%BB%93%E5%BA%93%E4%BB%A3%E7%A0%81%E5%90%88%E5%85%A5%E6%B5%81%E7%A8%8B.md) for detailed contribution steps and guidelines.

## Communication

- **Issue Feedback:** Submit issues to the [Flutter Framework Repository](https://gitcode.com/openharmony-tpc/flutter_flutter/issues) or related third-party libraries.
