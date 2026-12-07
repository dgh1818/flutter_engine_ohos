/*
* Copyright (c) 2023 Hunan OpenValley Digital Industry Development Co., Ltd. All rights reserved.
* Use of this source code is governed by a BSD-style license that can be
* found in the LICENSE_KHZG file.
*/

// ignore_for_file: avoid_dynamic_calls

import 'dart:convert';
import 'dart:io';

import 'package:json5/json5.dart';
import 'package:process/process.dart';

import '../artifacts.dart';
import '../base/common.dart';
import '../base/file_system.dart';
import '../base/logger.dart';
import '../base/os.dart';
import '../base/process.dart';
import '../base/terminal.dart';
import '../base/utils.dart';
import '../build_info.dart';
import '../globals.dart' as globals;
import '../project.dart';
import 'application_package.dart';
import 'hvigor_utils.dart';
import 'ohos_builder.dart';

const String FLUTTER_ASSETS_PATH = 'flutter_assets';

const String APP_SO_ORIGIN = 'app.so';

const String APP_SO = 'libapp.so';

const String HAR_FILE_NAME = 'flutter.har';

const String BUILD_INFO_JSON_PATH = 'src/main/resources/base/profile/buildinfo.json5';
const String BUILD_INFO_JSON_DES_PATH = 'src/main/resources/rawfile/buildinfo.json5';

const String FRAMES_CFG_JSON_PATH = 'src/main/resources/base/profile/framesconfig.json';
const String FRAMES_CFG_JSON_DES_PATH = 'src/main/resources/rawfile/framesconfig.json';

final bool isWindows = globals.platform.isWindows;

String getHvigorwFile() => isWindows ? 'hvigorw.bat' : 'hvigorw';

void checkPlatformEnvironment(String environment, Logger? logger) {
  final String? environmentConfig = Platform.environment[environment];
  if (environmentConfig == null) {
    throwToolExit('error:current platform environment $environment have not set');
  } else {
    logger?.printStatus('current platform environment $environment = $environmentConfig');
  }
}

/// Sets the [name] entry's value in the module's buildinfo.json5.
///
/// When the entry is absent and [appendIfMissing] is false the file is left
/// unchanged; with [appendIfMissing] true the entry is appended (for newer
/// switches that existing project templates don't pre-declare).
Future<void> _setBuildInfoFlag(
  OhosProject ohosProject,
  String name,
  String? value, {
  bool appendIfMissing = false,
}) async {
  final String buildinfoFilePath = globals.fs.path.join(
    ohosProject.flutterModuleDirectory.path,
    BUILD_INFO_JSON_DES_PATH,
  );

  final File file = globals.localFileSystem.file(buildinfoFilePath);

  if (!file.existsSync()) {
    throw Exception('Failed to find buildinfo.json5 file: $buildinfoFilePath');
  }

  final String content = await file.readAsString();

  final json = jsonDecode(content) as Map<String, dynamic>;

  final stringList = json['string'] as List<dynamic>;
  final flagItem =
      stringList.firstWhere(
            (dynamic item) => (item as Map<String, dynamic>)['name'] == name,
            orElse: () => null,
          )
          as Map<String, dynamic>?;

  if (flagItem != null) {
    flagItem['value'] = value;
  } else if (appendIfMissing) {
    stringList.add(<String, dynamic>{'name': name, 'value': value});
  }

  final String updatedContent = const JsonEncoder.withIndent('  ').convert(json);

  // save setting
  await file.writeAsString(updatedContent);
}

Future<void> setImpellerEnableFlag(OhosProject ohosProject, OhosBuildInfo ohosBuildInfo) async {
  await _setBuildInfoFlag(
    ohosProject,
    'enable_impeller',
    ohosBuildInfo.enableImpellerFlag?.toString(),
  );
}

Future<void> setHcppEnableFlag(OhosProject ohosProject, OhosBuildInfo ohosBuildInfo) async {
  // appendIfMissing: HCPP is a newer switch than impeller; existing projects
  // may not have pre-declared this entry in buildinfo.json5. Append it so
  // --enable-hcpp takes effect without requiring a template refresh.
  await _setBuildInfoFlag(
    ohosProject,
    'enable_ohos_hybrid_composition',
    ohosBuildInfo.enableHcppFlag?.toString(),
    appendIfMissing: true,
  );
}

String getHvigorwPath(String ohosRootPath, {bool checkMod = false}) {
  final String hvigorwPath = globals.fs.path.join(ohosRootPath, getHvigorwFile());
  if (globals.fs.file(hvigorwPath).existsSync()) {
    if (checkMod) {
      final OperatingSystemUtils operatingSystemUtils = globals.os;
      final File file = globals.localFileSystem.file(hvigorwPath);
      operatingSystemUtils.chmod(file, '755');
    }
    return hvigorwPath;
  } else {
    return 'hvigorw';
  }
}

String getAbsolutePath(FlutterProject flutterProject, String path) {
  if (globals.fs.path.isRelative(path)) {
    return globals.fs.path.join(flutterProject.directory.path, path);
  }
  return path;
}

/// ohpm should init first
Future<void> ohpmInstall({
  required ProcessUtils processUtils,
  required String workingDirectory,
  Logger? logger,
}) async {
  final installCmd = <String>['ohpm', 'install', '--all'];
  processUtils.runSync(installCmd, workingDirectory: workingDirectory, throwOnError: true);
}

///hvigorw任务
Future<int> hvigorwTask(
  List<String> taskCommand, {
  required ProcessUtils processUtils,
  required String workPath,
  required String hvigorwPath,
  Logger? logger,
}) async {
  final RunResult result = processUtils.runSync(
    taskCommand,
    workingDirectory: workPath,
    throwOnError: true,
  );
  return result.exitCode;
}

Future<int> assembleHap({
  required ProcessUtils processUtils,
  required String ohosRootPath,
  required String hvigorwPath,
  required String flavor,
  required OhosBuildInfo ohosBuildInfo,
  required String target,
  Logger? logger,
}) async {
  final command = <String>[
    hvigorwPath,
    // 'clean',
    'assembleHap',
    '-p',
    'product=$flavor',
    '-p',
    'buildMode=${ohosBuildInfo.buildInfo.modeName}',
    '--no-daemon',
  ];
  _appendCommands(command, ohosBuildInfo, target: target, logger: logger);
  return hvigorwTask(
    command,
    processUtils: processUtils,
    workPath: ohosRootPath,
    hvigorwPath: hvigorwPath,
    logger: logger,
  );
}

Future<int> assembleApp({
  required ProcessUtils processUtils,
  required String ohosRootPath,
  required String hvigorwPath,
  required String flavor,
  required OhosBuildInfo ohosBuildInfo,
  required String target,
  Logger? logger,
}) async {
  final command = <String>[
    hvigorwPath,
    // 'clean',
    'assembleApp',
    '-p',
    'product=$flavor',
    '-p',
    'buildMode=${ohosBuildInfo.buildInfo.modeName}',
    '--no-daemon',
  ];
  _appendCommands(command, ohosBuildInfo, target: target, logger: logger);
  return hvigorwTask(
    command,
    processUtils: processUtils,
    workPath: ohosRootPath,
    hvigorwPath: hvigorwPath,
    logger: logger,
  );
}

Future<int> assembleHar({
  required ProcessUtils processUtils,
  required String workPath,
  required String hvigorwPath,
  required String moduleName,
  required OhosBuildInfo ohosBuildInfo,
  required String target,
  String product = 'default',
  Logger? logger,
}) async {
  final command = <String>[
    hvigorwPath,
    // 'clean',
    '--mode',
    'module',
    '-p',
    'module=$moduleName',
    '-p',
    'product=$product',
    '-p',
    'buildMode=${ohosBuildInfo.buildInfo.modeName}',
    'assembleHar',
    '--no-daemon',
  ];
  _appendCommands(command, ohosBuildInfo, target: target, logger: logger);
  return hvigorwTask(
    command,
    processUtils: processUtils,
    workPath: workPath,
    hvigorwPath: hvigorwPath,
    logger: logger,
  );
}

Future<int> assembleHsp({
  required ProcessUtils processUtils,
  required String workPath,
  required String hvigorwPath,
  required String moduleName,
  required String flavor,
  required OhosBuildInfo ohosBuildInfo,
  required String target,
  Logger? logger,
}) async {
  final command = <String>[
    hvigorwPath,
    // 'clean',
    '--mode',
    'module',
    '-p',
    'module=$moduleName',
    '-p',
    'product=$flavor',
    '-p',
    'buildMode=${ohosBuildInfo.buildInfo.modeName}',
    'assembleHsp',
    '--no-daemon',
  ];
  _appendCommands(command, ohosBuildInfo, target: target, logger: logger);
  return hvigorwTask(
    command,
    processUtils: processUtils,
    workPath: workPath,
    hvigorwPath: hvigorwPath,
    logger: logger,
  );
}

void copyFlutterRuntime(
  OhosProject ohosProject,
  OhosBuildInfo ohosBuildInfo,
  Logger? logger,
  OhosBuildData ohosBuildData,
) {
  logger?.printTrace('copy flutter runtime to project start');
  final BuildMode buildMode = ohosBuildInfo.buildInfo.mode;
  final String desHarDir = globals.fs.path.join(
    ohosProject.parent.buildDirectory.path,
    'ohos',
    'har',
    buildMode.name,
  );

  final targetArchs = List<OhosArch>.of(ohosBuildInfo.targetArchs);
  for (var i = 0; i < targetArchs.length; i++) {
    final OhosArch arch = targetArchs[i];
    final String flutterHarPath = globals.artifacts!.getArtifactPath(
      Artifact.flutterEngineHar,
      platform: getTargetPlatformForName(getPlatformNameForOhosArch(arch)),
      mode: buildMode,
    );
    final String originHarDir = globals.fs.file(flutterHarPath).parent.path;
    if (i == 0) {
      // Copy flutter_embedding_${buildMode.name}.har file
      final embeddingHarName = 'flutter_embedding_${buildMode.name}.har';
      _copyFile(originHarDir, desHarDir, embeddingHarName);
    }

    // Copy ${arch}_${buildMode.name}.har file
    final harName = '${arch.name}_${buildMode.name}.har';
    _copyFile(originHarDir, desHarDir, harName);
  }
  logger?.printTrace('copy flutter runtime to project end');
}

void _copyFile(String srcPath, String desPath, String fileName) {
  final File srcFile = globals.fs.directory(srcPath).childFile(fileName);
  final String desFilePath = globals.fs.path.join(desPath, fileName);
  final Logger logger = globals.logger;
  if (srcFile.existsSync()) {
    ensureParentExists(desFilePath);
    srcFile.copySync(desFilePath);
    logger.printTrace('Copy from "$srcPath" to "$desPath"');
  } else {
    throwToolExit('Failed to find har file: $fileName in "$srcPath"');
  }
}

void ensureParentExists(String path) {
  final Directory directory = globals.localFileSystem.file(path).parent;
  if (!directory.existsSync()) {
    directory.createSync(recursive: true);
  }
}

String moduleNameWithFlavor(List<OhosModule> modules, String? flavor) {
  return modules
      .map(
        (OhosModule module) => OhosModule.fromModulePath(
          modulePath: module.srcPath,
          flavor: getFlavor(
            globals.fs.file(globals.fs.path.join(module.srcPath, 'build-profile.json5')),
            flavor,
          ),
        ),
      )
      .map((OhosModule module) => '${module.name}@${module.flavor}')
      .join(',');
}

void checkOhosSignedInfo(OhosProject ohosProject) {
  final File buildProfile = ohosProject.getBuildProfileFile();
  final String buildProfileConfig = buildProfile.readAsStringSync();
  final dynamic obj = JSON5.parse(buildProfileConfig);
  final dynamic signingConfigs = obj['app']?['signingConfigs'];

  if (signingConfigs is List && signingConfigs.isNotEmpty) {
    return;
  }

  final File signConfigFile = globals.fs.file(
    globals.fs.path.join(ohosProject.ohosRoot.path, '.sign', 'sign-config.json5'),
  );

  if (signConfigFile.existsSync()) {
    final String signConfigContent = signConfigFile.readAsStringSync();
    final dynamic signObj = JSON5.parse(signConfigContent);
    final dynamic signConfigs = signObj['signingConfigs'];
    if (signConfigs is List && signConfigs.isNotEmpty) {
      return;
    }
  }

  throwToolExit(
    '请通过DevEco Studio打开ohos工程后配置调试签名(File -> Project Structure -> Signing Configs 勾选Automatically generate signature)',
  );
}

/// flutter_ohos 编译，有hvigor插件，在插件中调用flutter编译命令
/// flutter鸿蒙化插件，直接依赖源码
class OhosHvigorBuilder implements OhosBuilder {
  OhosHvigorBuilder({
    required Logger logger,
    required ProcessManager processManager,
    required FileSystem fileSystem,
  }) : _logger = logger,
       _fileSystem = fileSystem,
       _processUtils = ProcessUtils(logger: logger, processManager: processManager),
       _ohosDartBuilder = OhosDartBuilder(
         logger: logger,
         processManager: processManager,
         fileSystem: fileSystem,
       );

  final Logger _logger;
  final ProcessUtils _processUtils;
  final FileSystem _fileSystem;

  late OhosProject ohosProject;
  late String ohosRootPath;
  late OhosBuildData ohosBuildData;

  final OhosDartBuilder _ohosDartBuilder;

  void parseData(FlutterProject flutterProject, Logger? logger, {bool releaseMode = false}) {
    ohosProject = flutterProject.ohos;
    ohosRootPath = ohosProject.ohosRoot.path;
    ohosBuildData = OhosBuildData.parseOhosBuildData(ohosProject, logger, releaseMode: releaseMode);
  }

  /// build hap
  @override
  Future<void> buildHap({
    required FlutterProject project,
    required OhosBuildInfo ohosBuildInfo,
    required String target,
  }) async {
    if (useHvigorDartBuilder(project.ohos)) {
      return _ohosDartBuilder.buildHap(
        project: project,
        ohosBuildInfo: ohosBuildInfo,
        target: target,
      );
    }
    installHvigorPlugin(project.ohos);
    _logger.printStatus('start hap build...');

    if (!project.ohos.ohosBuildData.moduleInfo.hasEntryModule) {
      throwToolExit("this ohos project don't have a entry module, can't build to a hap file.");
    }
    final Status status = _logger.startProgress('Running Hvigor task assembleHap...');
    updateLocalProperties(project: project, buildInfo: ohosBuildInfo.buildInfo);

    parseData(project, _logger, releaseMode: ohosBuildInfo.buildInfo.mode.isRelease);

    if (ohosBuildInfo.enableImpellerFlag != null) {
      await setImpellerEnableFlag(ohosProject, ohosBuildInfo);
    }
    if (ohosBuildInfo.enableHcppFlag != null) {
      await setHcppEnableFlag(ohosProject, ohosBuildInfo);
    }

    await assembleHsps(_processUtils, project, ohosBuildInfo, _logger, target);
    final String hvigorwPath = getHvigorwPath(ohosRootPath, checkMod: true);

    /// invoke hvigow task generate hap file.
    final int errorCode = await assembleHap(
      processUtils: _processUtils,
      ohosRootPath: ohosRootPath,
      hvigorwPath: hvigorwPath,
      flavor: getFlavor(ohosProject.getBuildProfileFile(), ohosBuildInfo.buildInfo.flavor),
      ohosBuildInfo: ohosBuildInfo,
      target: target,
      logger: _logger,
    );
    status.stop();
    if (errorCode != 0) {
      throwToolExit('assembleHap error! please check log.');
    }

    if (ohosBuildInfo.shouldCodesign!) {
      checkOhosSignedInfo(ohosProject);
    }

    final BuildInfo buildInfo = ohosBuildInfo.buildInfo;
    File bundleFile = OhosProject.getSignedFile(
      modulePath: ohosProject.mainModuleDirectory.path,
      moduleName: ohosProject.mainModuleName,
      flavor: getFlavor(ohosProject.getBuildProfileFile(), buildInfo.flavor),
      throwOnMissing: true,
      shouldCodesign: ohosBuildInfo.shouldCodesign!,
    );
    if (bundleFile.existsSync()) {
      final String outputPath = globals.fs.path.join(
        ohosProject.parent.buildDirectory.path,
        'ohos',
        'hap',
        bundleFile.basename,
      );
      bundleFile = bundleFile.copySync(outputPath);
    }
    final appSize = (buildInfo.mode == BuildMode.debug)
        ? '' // Don't display the size when building a debug variant.
        : ' (${getSizeAsPlatformMB(bundleFile.lengthSync())})';
    _logger.printStatus(
      '${_logger.terminal.successMark} Built ${_fileSystem.path.relative(bundleFile.path)}$appSize.',
      color: TerminalColor.green,
    );
  }

  @override
  Future<void> buildHar({
    required FlutterProject project,
    required OhosBuildInfo ohosBuildInfo,
    required String target,
  }) async {
    if (useHvigorDartBuilder(project.ohos)) {
      return _ohosDartBuilder.buildHar(
        project: project,
        ohosBuildInfo: ohosBuildInfo,
        target: target,
      );
    }
    installHvigorPlugin(project.ohos);
    if (!project.isModule || !project.ohos.flutterModuleDirectory.existsSync()) {
      throwToolExit('current project is not module or has not pub get');
    }

    final Status status = _logger.startProgress('Running Hvigor task assembleHar...');

    updateLocalProperties(project: project, buildInfo: ohosBuildInfo.buildInfo);

    parseData(project, _logger, releaseMode: ohosBuildInfo.buildInfo.mode.isRelease);

    if (ohosBuildInfo.enableImpellerFlag != null) {
      await setImpellerEnableFlag(ohosProject, ohosBuildInfo);
    }
    if (ohosBuildInfo.enableHcppFlag != null) {
      await setHcppEnableFlag(ohosProject, ohosBuildInfo);
    }

    // 删除 build/ohos/har 目录
    final String harOutput = globals.fs.path.join(
      ohosProject.parent.buildDirectory.path,
      'ohos',
      'har',
      ohosBuildInfo.buildInfo.mode.name,
    );
    if (globals.fs.directory(harOutput).existsSync()) {
      globals.fs.directory(harOutput).deleteSync(recursive: true);
    }

    // 复制 flutter.har
    copyFlutterRuntime(ohosProject, ohosBuildInfo, _logger, ohosBuildData);

    // 生成 module 和所有 plugin 的 har
    await assembleHars(_processUtils, project, ohosBuildInfo, _logger, target);
    await assembleHsps(_processUtils, project, ohosBuildInfo, _logger, target);

    status.stop();
    _logger.printStatus(
      '${_logger.terminal.successMark} '
      'Built ${_fileSystem.path.relative(harOutput)}',
      color: TerminalColor.green,
    );
    printHowToConsumeHar(logger: _logger, mode: ohosBuildInfo.buildInfo.mode);
  }

  /// Prints how to consume the har from a host app.
  void printHowToConsumeHar({Logger? logger, BuildMode mode = BuildMode.release}) {
    logger?.printStatus('\nConsuming the Module', emphasis: true);
    logger?.printStatus('''
    1. Open ${globals.fs.path.join('<host project>', 'oh-package.json5')}
    2. Override flutter, flutter_module and plugins dependencies:

      "overrides" {
        "@ohos/flutter_ohos": "file:path/to/flutter_embedding_${mode.name}.har",
        "flutter_native_arm64_v8a": "file:path/to/arm64_v8a_${mode.name}.har",
        // Optional, only if you need x86_64 support.
        "flutter_native_x86_64": "file:path/to/x86_64_${mode.name}.har",
        "@ohos/flutter_module": "file:path/to/flutter_module.har",
        "plugin_x": "file:path/to/plugin_x.har",
        ...
      }

    3. Open ${globals.fs.path.join('<host project>', 'entry', 'oh-package.json5')}
    4. Add flutter and flutter_module to the dependencies list:

      "dependencies": {
        "@ohos/flutter_ohos": "",
        "flutter_native_arm64_v8a": "",
        // Optional, only if you need x86_64 support.
        "flutter_native_x86_64": "",
        "@ohos/flutter_module": "",
      }
  ''');
  }

  @override
  Future<void> buildHsp({
    required FlutterProject project,
    required OhosBuildInfo ohosBuildInfo,
    required String target,
  }) {
    // TODO(ohos): implement buildHsp
    throw UnimplementedError();
  }

  @override
  Future<void> buildApp({
    required FlutterProject project,
    required OhosBuildInfo ohosBuildInfo,
    required String target,
  }) async {
    if (useHvigorDartBuilder(project.ohos)) {
      return _ohosDartBuilder.buildApp(
        project: project,
        ohosBuildInfo: ohosBuildInfo,
        target: target,
      );
    }
    installHvigorPlugin(project.ohos);
    final Status status = _logger.startProgress('Running Hvigor task assembleApp...');
    updateLocalProperties(project: project, buildInfo: ohosBuildInfo.buildInfo);

    parseData(project, _logger, releaseMode: ohosBuildInfo.buildInfo.mode.isRelease);

    if (ohosBuildInfo.enableImpellerFlag != null) {
      await setImpellerEnableFlag(ohosProject, ohosBuildInfo);
    }
    if (ohosBuildInfo.enableHcppFlag != null) {
      await setHcppEnableFlag(ohosProject, ohosBuildInfo);
    }

    await assembleHsps(_processUtils, project, ohosBuildInfo, _logger, target);
    final String hvigorwPath = getHvigorwPath(ohosRootPath, checkMod: true);

    /// invoke hvigow task generate hap file.
    final int errorCode1 = await assembleApp(
      processUtils: _processUtils,
      ohosRootPath: ohosRootPath,
      flavor: getFlavor(ohosProject.getBuildProfileFile(), ohosBuildInfo.buildInfo.flavor),
      hvigorwPath: hvigorwPath,
      ohosBuildInfo: ohosBuildInfo,
      target: target,
      logger: _logger,
    );
    status.stop();
    if (errorCode1 != 0) {
      throwToolExit('assembleHap error! please check log.');
    }

    if (ohosBuildInfo.shouldCodesign!) {
      checkOhosSignedInfo(ohosProject);
    }

    final BuildInfo buildInfo = ohosBuildInfo.buildInfo;
    File bundleFile = OhosProject.getSignedFile(
      modulePath: ohosProject.mainModuleDirectory.path,
      moduleName: ohosProject.mainModuleName,
      flavor: getFlavor(ohosProject.getBuildProfileFile(), buildInfo.flavor),
      type: OhosFileType.app,
      throwOnMissing: true,
      shouldCodesign: ohosBuildInfo.shouldCodesign!,
    );
    if (bundleFile.existsSync()) {
      final String outputPath = globals.fs.path.join(
        ohosProject.parent.buildDirectory.path,
        'ohos',
        'app',
        bundleFile.basename,
      );
      bundleFile = bundleFile.copySync(outputPath);
    }
    final appSize = (buildInfo.mode == BuildMode.debug)
        ? '' // Don't display the size when building a debug variant.
        : ' (${getSizeAsPlatformMB(bundleFile.lengthSync())})';
    _logger.printStatus(
      '${_logger.terminal.successMark} Built ${_fileSystem.path.relative(bundleFile.path)}$appSize.',
      color: TerminalColor.green,
    );
  }

  /// 生成所有 plugin 的 har
  Future<void> assembleHars(
    ProcessUtils processUtils,
    FlutterProject project,
    OhosBuildInfo ohosBuildInfo,
    Logger? logger,
    String target,
  ) async {
    final String ohosProjectPath = project.ohos.ohosRoot.path;
    final List<OhosModule> modules = ohosBuildData.harModules;
    if (modules.isEmpty) {
      return;
    }

    // compile hars. parallel compilation.
    final String hvigorwPath = getHvigorwPath(ohosProjectPath, checkMod: true);
    final String moduleName = moduleNameWithFlavor(modules, ohosBuildInfo.buildInfo.flavor);
    final int errorCode = await assembleHar(
      processUtils: processUtils,
      workPath: ohosProjectPath,
      moduleName: moduleName,
      hvigorwPath: hvigorwPath,
      ohosBuildInfo: ohosBuildInfo,
      target: target,
      logger: logger,
    );
    if (errorCode != 0) {
      throwToolExit('Oops! assembleHars failed! please check log.');
    }

    // copy hars
    for (final module in modules) {
      final File originHar = globals.fs.file(
        globals.fs.path.join(
          module.srcPath,
          'build',
          'default',
          'outputs',
          module.flavor,
          '${module.name}.har',
        ),
      );
      if (!originHar.existsSync()) {
        throwToolExit('Oops! Failed to find: ${originHar.path}');
      }
      final String desPath = globals.fs.path.join(
        ohosProject.parent.buildDirectory.path,
        'ohos',
        'har',
        ohosBuildInfo.buildInfo.mode.name,
        '${module.name}.har',
      );
      ensureParentExists(desPath);
      originHar.copySync(desPath);
    }
  }

  Future<void> assembleHsps(
    ProcessUtils processUtils,
    FlutterProject project,
    OhosBuildInfo ohosBuildInfo,
    Logger? logger,
    String target,
  ) async {
    final String ohosProjectPath = project.ohos.ohosRoot.path;
    final List<OhosModule> modules = ohosBuildData.hspModules;
    if (modules.isEmpty) {
      return;
    }
    final String hvigorwPath = getHvigorwPath(ohosProjectPath, checkMod: true);
    final String moduleName = moduleNameWithFlavor(modules, ohosBuildInfo.buildInfo.flavor);
    final int errorCode = await assembleHsp(
      processUtils: processUtils,
      workPath: ohosProjectPath,
      moduleName: moduleName,
      hvigorwPath: hvigorwPath,
      flavor: getFlavor(project.ohos.getBuildProfileFile(), ohosBuildInfo.buildInfo.flavor),
      ohosBuildInfo: ohosBuildInfo,
      target: target,
      logger: logger,
    );
    if (errorCode != 0) {
      throwToolExit('Oops! assembleHsps failed! please check log.');
    }
  }
}

void _appendCommands(
  List<String> command,
  OhosBuildInfo ohosBuildInfo, {
  required String target,
  Logger? logger,
}) {
  command.addAll(<String>['-p', 'FLUTTER_TARGET=$target']);
  if (logger != null && logger.isVerbose) {
    command.addAll(<String>['-p', 'VERBOSE_SCRIPT_LOGGING=true']);
  }
  final LocalEngineInfo? localEngineInfo = globals.artifacts?.localEngineInfo;
  if (localEngineInfo != null) {
    command.addAll(<String>[
      '-p',
      'FLUTTER_ENGINE=${globals.fs.path.dirname(globals.fs.path.dirname(localEngineInfo.targetOutPath))}',
    ]);
    command.addAll(<String>['-p', 'LOCAL_ENGINE=${localEngineInfo.localTargetName}']);
    command.addAll(<String>['-p', 'LOCAL_ENGINE_HOST=${localEngineInfo.localHostName}']);
    command.addAll(<String>[
      '-p',
      'TARGET_PLATFORM=${_getTargetPlatformByLocalEnginePath(localEngineInfo.targetOutPath)}',
    ]);
  } else if (ohosBuildInfo.targetArchs.isNotEmpty) {
    final Iterable<String> targetArchs = ohosBuildInfo.targetArchs.map(
      (OhosArch arch) => getPlatformNameForOhosArch(arch),
    );
    command.addAll(<String>['-p', 'TARGET_PLATFORM=${targetArchs.join(',')}']);
  }
  final Map<String, String> envConfig = ohosBuildInfo.buildInfo.toEnvironmentConfig();
  for (final MapEntry<String, String> config in envConfig.entries) {
    command.addAll(<String>['-p', '${config.key}=${config.value}']);
  }
}

String _getTargetPlatformByLocalEnginePath(String engineOutPath) {
  var result = 'ohos-arm';
  if (engineOutPath.contains('x64')) {
    result = 'ohos-x64';
  } else if (engineOutPath.contains('arm64')) {
    result = 'ohos-arm64';
  }
  return result;
}
