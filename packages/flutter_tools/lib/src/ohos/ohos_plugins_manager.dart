// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:convert';

import 'package:json5/json5.dart';

import '../base/common.dart';
import '../base/file_system.dart';
import '../base/utils.dart';
import '../flutter_plugins.dart';
import '../globals.dart' as globals;
import '../platform_plugins.dart';
import '../plugins.dart';
import '../project.dart';

const String kUseAbsolutePathOfHar = 'useAbsolutePathOfHar';

/// 检查 ohos plugin 依赖
Future<void> checkOhosPluginsDependencies(
  FlutterProject flutterProject, {
  bool releaseMode = false,
}) async {
  final List<Plugin> plugins = (await findPlugins(
    flutterProject,
  )).where((Plugin p) => p.platforms.containsKey(OhosPlugin.kConfigKey)).toList();
  final File packageFile = flutterProject.ohos.flutterModuleDirectory.childFile('oh-package.json5');
  if (!packageFile.existsSync()) {
    globals.logger.printTrace('check if oh-package.json5 file:($packageFile) exist ?');
    return;
  }

  final SettingsFile settings = flutterProject.ohos.settings;
  final useAbsolutePathOfHar = settings.values[kUseAbsolutePathOfHar] == 'true';

  final String packageConfig = packageFile.readAsStringSync();
  final config = JSON5.parse(packageConfig) as Map<String, dynamic>;
  final dependencies = config['dependencies'] as Map<String, dynamic>;
  dependencies['@ohos/flutter_ohos'] = 'har/flutter.har';
  if (releaseMode) {
    for (final Plugin plugin in plugins.where((Plugin p) => p.isDevDependency)) {
      dependencies.remove(plugin.name);
    }
  }
  final removeList = <String>[];
  for (final Plugin plugin in plugins.where((Plugin p) => !releaseMode || !p.isDevDependency)) {
    for (final String key in dependencies.keys) {
      if (key.startsWith('@ohos') && key.contains(plugin.name)) {
        removeList.add(key);
      }
    }
    final String absolutePath = globals.fs.path.join(
      flutterProject.ohos.ohosRoot.path,
      'har/${plugin.name}.har',
    );
    if (useAbsolutePathOfHar && flutterProject.isModule) {
      dependencies[plugin.name] = 'file:$absolutePath';
    } else {
      final String relativePath = _relative(
        absolutePath,
        globals.fs.path.dirname(packageFile.path),
      );
      dependencies[plugin.name] = 'file:$relativePath';
    }
  }
  for (final key in removeList) {
    globals.printStatus(
      'OhosDependenciesManager: deprecated plugin dependencies "$key" has been removed.',
    );
    dependencies.remove(key);
  }
  final String configNew = const JsonEncoder.withIndent('  ').convert(config);
  packageFile.writeAsStringSync(configNew, flush: true);
}

/// 添加到工程级 build-profile.json5 的 modules 中
Future<void> addPluginsModules(FlutterProject flutterProject, {bool releaseMode = false}) async {
  final List<Plugin> plugins = (await findPlugins(
    flutterProject,
  )).where((Plugin p) => p.platforms.containsKey(OhosPlugin.kConfigKey)).toList();
  if (plugins.isEmpty) {
    return;
  }
  final File buildProfileFile = flutterProject.ohos.getBuildProfileFile();
  if (!buildProfileFile.existsSync()) {
    throwToolExit('check if build-profile.json5 file:($buildProfileFile) exist ?');
  }
  final String packageConfig = buildProfileFile.readAsStringSync();
  final buildProfile = JSON5.parse(packageConfig) as Map<String, dynamic>;
  final List<Map<dynamic, dynamic>> modules = (buildProfile['modules'] as List<dynamic>).cast();
  if (releaseMode) {
    final Set<String> devNames = plugins
        .where((Plugin p) => p.isDevDependency)
        .map((Plugin p) => p.name)
        .toSet();
    modules.removeWhere((module) => devNames.contains(module['name']));
  }
  final modulesMap = Map<String, dynamic>.fromEntries(
    modules.map((e) => MapEntry(e['name'] as String, e)),
  );
  for (final Plugin plugin in plugins.where((Plugin p) => !releaseMode || !p.isDevDependency)) {
    if (modulesMap.containsKey(plugin.name)) {
      continue;
    }
    modules.add(<String, dynamic>{
      'name': plugin.name,
      'srcPath': _relative(
        globals.fs.path.join(plugin.path, OhosPlugin.kConfigKey),
        flutterProject.ohos.ohosRoot.path,
      ),
      'targets': <Map<String, dynamic>>[
        <String, dynamic>{
          'name': 'default',
          'applyToProducts': <dynamic>['default'],
        },
      ],
    });
  }
  final String buildProfileNew = const JsonEncoder.withIndent('  ').convert(buildProfile);
  buildProfileFile.writeAsStringSync(buildProfileNew, flush: true);
}

/// 在工程级的的oh-package.json5里添加flutter_module以及plugins的配置
Future<void> addFlutterModuleAndPluginsSrcOverrides(
  FlutterProject flutterProject, {
  bool releaseMode = false,
}) async {
  final List<Plugin> plugins = (await findPlugins(
    flutterProject,
  )).where((Plugin p) => p.platforms.containsKey(OhosPlugin.kConfigKey)).toList();
  if (plugins.isEmpty) {
    return;
  }
  final File packageFile = flutterProject.ohos.ohosRoot.childFile('oh-package.json5');
  if (!packageFile.existsSync()) {
    globals.logger.printTrace('check if oh-package.json5 file:($packageFile) exist ?');
    return;
  }
  final String packageConfig = packageFile.readAsStringSync();
  final config = JSON5.parse(packageConfig) as Map<String, dynamic>;
  final Map<String, dynamic> overrides =
      config['overrides'] as Map<String, dynamic>? ?? <String, dynamic>{};
  if (releaseMode) {
    for (final Plugin plugin in plugins.where((Plugin p) => p.isDevDependency)) {
      overrides.remove(plugin.name);
    }
  }
  for (final Plugin plugin in plugins.where((Plugin p) => !releaseMode || !p.isDevDependency)) {
    overrides[plugin.name] = _relative(
      globals.fs.path.join(plugin.path, OhosPlugin.kConfigKey),
      flutterProject.ohos.ohosRoot.path,
    );
  }
  final String relativePath = _relative(
    flutterProject.ohos.flutterModuleDirectory.path,
    flutterProject.ohos.ohosRoot.path,
  );
  overrides['@ohos/flutter_module'] = 'file:./$relativePath';
  overrides['@ohos/flutter_ohos'] = 'file:./har/flutter.har';
  config['overrides'] = overrides;
  final String configNew = const JsonEncoder.withIndent('  ').convert(config);
  packageFile.writeAsStringSync(configNew, flush: true);
}

/// 添加到工程级 build-profile.json5 的 modules 中
Future<void> removePluginsModules(FlutterProject flutterProject) async {
  final List<Plugin> plugins = (await findPlugins(
    flutterProject,
  )).where((Plugin p) => p.platforms.containsKey(OhosPlugin.kConfigKey)).toList();
  if (plugins.isEmpty) {
    return;
  }
  final pluginsMap = Map<String, Plugin>.fromEntries(
    plugins.map((Plugin e) => MapEntry<String, Plugin>(e.name, e)),
  );
  final File buildProfileFile = flutterProject.ohos.getBuildProfileFile();
  if (!buildProfileFile.existsSync()) {
    globals.logger.printTrace('check if build-profile.json5 file:($buildProfileFile) exist ?');
    return;
  }
  final String packageConfig = buildProfileFile.readAsStringSync();
  final buildProfile = JSON5.parse(packageConfig) as Map<String, dynamic>;
  final List<Map<dynamic, dynamic>> modules = (buildProfile['modules'] as List<dynamic>).cast();
  final newModules = <Map<dynamic, dynamic>>[];

  for (final module in modules) {
    if (pluginsMap.containsKey(module['name'])) {
      continue;
    } else {
      newModules.add(module);
    }
  }
  buildProfile['modules'] = newModules;
  final String buildProfileNew = const JsonEncoder.withIndent('  ').convert(buildProfile);
  buildProfileFile.writeAsStringSync(buildProfileNew, flush: true);
}

/// 把flutter_module跟plugins的依赖写入工程级oh-package.json5里的overrides
Future<void> addFlutterModuleAndPluginsOverrides(
  FlutterProject flutterProject, {
  bool releaseMode = false,
}) async {
  final List<Plugin> plugins = (await findPlugins(
    flutterProject,
  )).where((Plugin p) => p.platforms.containsKey(OhosPlugin.kConfigKey)).toList();
  if (plugins.isEmpty) {
    return;
  }
  final File packageFile = flutterProject.ohos.ohosRoot.childFile('oh-package.json5');
  if (!packageFile.existsSync()) {
    globals.logger.printTrace('check if oh-package.json5 file:($packageFile) exist ?');
    return;
  }
  final String packageConfig = packageFile.readAsStringSync();
  final config = JSON5.parse(packageConfig) as Map<String, dynamic>;
  final Map<String, dynamic> overrides =
      config['overrides'] as Map<String, dynamic>? ?? <String, dynamic>{};
  if (releaseMode) {
    for (final Plugin plugin in plugins.where((Plugin p) => p.isDevDependency)) {
      overrides.remove(plugin.name);
    }
  }
  final SettingsFile settings = flutterProject.ohos.settings;
  final useAbsolutePathOfHar = settings.values[kUseAbsolutePathOfHar] == 'true';

  for (final Plugin plugin in plugins.where((Plugin p) => !releaseMode || !p.isDevDependency)) {
    final String absolutePath = globals.fs.path.join(
      flutterProject.ohos.ohosRoot.path,
      'har/${plugin.name}.har',
    );
    if (useAbsolutePathOfHar && flutterProject.isModule) {
      overrides[plugin.name] = 'file:$absolutePath';
    } else {
      overrides[plugin.name] = 'file:./har/${plugin.name}.har';
    }
  }
  final String configNew = const JsonEncoder.withIndent('  ').convert(config);
  packageFile.writeAsStringSync(configNew, flush: true);
}

String _relative(String path, String from) {
  final String realPath = path.endsWith('.har')
      ? path
      : globals.fs.file(path).resolveSymbolicLinksSync();
  final String realFrom = globals.fs.file(from).resolveSymbolicLinksSync();
  final String result = globals.fs.path.relative(realPath, from: realFrom).replaceAll(r'\', '/');
  return result;
}
