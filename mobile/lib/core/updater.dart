import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Version shown in the app and compared with the latest GitHub release.
/// Keep this in sync with `pubspec.yaml` and `Info.plist` on each release.
const String kLyricScreenVersion = '1.1.32';

const String _repoOwner = 'johansimn';
const String _repoName = 'LyricScreen';
const String _repoSlug = '$_repoOwner/$_repoName';
const String _releasePageUrl = 'https://github.com/$_repoSlug/releases/latest';
const String _apiBase = 'https://api.github.com/repos/$_repoSlug';

enum UpdatePhase { idle, checking, available, upToDate, downloading, installing, done, error }

class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;

  @override
  String toString() => message;
}

class UpdateAsset {
  const UpdateAsset({required this.name, required this.url, this.size = 0});

  final String name;
  final String url;
  final int size;
}

class UpdateRelease {
  const UpdateRelease({
    required this.tag,
    required this.version,
    required this.notes,
    required this.pageUrl,
    required this.assets,
    this.isSourceUpdate = false,
  });

  final String tag;
  final String version;
  final String notes;
  final String pageUrl;
  final List<UpdateAsset> assets;

  /// True when this is a fallback offer to pull newer commits on GitHub `main`
  /// because the release has no installer asset for this desktop platform.
  final bool isSourceUpdate;
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.updateAvailable,
    required this.release,
    required this.message,
    required this.failed,
  });

  final bool updateAvailable;
  final UpdateRelease? release;
  final String message;
  final bool failed;
}

class UpdateInstallResult {
  const UpdateInstallResult({
    required this.ok,
    required this.message,
    required this.relaunching,
  });

  final bool ok;
  final String message;
  final bool relaunching;
}

/// Compare dotted numeric versions. Leading `v` and `-`/`+` suffixes are ignored.
int compareVersions(String lhs, String rhs) {
  List<int> parts(String value) {
    var clean = value.trim();
    if (clean.startsWith('v') || clean.startsWith('V')) clean = clean.substring(1);
    final core = clean.split(RegExp(r'[-+]')).first;
    return core.split('.').map((segment) {
      final match = RegExp(r'^\d+').firstMatch(segment);
      if (match == null) return 0;
      return int.tryParse(match.group(0)!) ?? 0;
    }).toList();
  }

  final a = parts(lhs);
  final b = parts(rhs);
  final count = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < count; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y ? 1 : -1;
  }
  return 0;
}

String _normalizedVersion(String raw) {
  var value = raw.trim();
  if (value.startsWith('v') || value.startsWith('V')) value = value.substring(1);
  return value;
}

/// Checks GitHub Releases and installs updates where the platform allows it.
///
/// - Android downloads the attached APK.
/// - Windows and Linux install an attached desktop archive when a release has one.
/// - When no desktop asset is attached, a git checkout of the repo pulls `main` from GitHub.
/// - Other platforms open the GitHub release page.
class UpdateService extends ChangeNotifier {
  UpdateService({this.directoryProvider});

  static final UpdateService instance = UpdateService();

  final Future<Directory> Function()? directoryProvider;

  UpdatePhase _phase = UpdatePhase.idle;
  UpdateRelease? _latest;
  String _message = '';
  double _downloadProgress = 0;
  bool _checking = false;
  bool _installing = false;
  bool _autoCheckEnabled = true;
  bool _autoInstallEnabled = true;
  DateTime? _lastCheckAt;
  String? _lastNotifiedTag;

  bool _loaded = false;
  Future<void>? _loadFuture;
  File? _configFile;

  UpdatePhase get phase => _phase;
  UpdateRelease? get latest => _latest;
  String get message => _message;
  double get downloadProgress => _downloadProgress;
  bool get autoCheckEnabled => _autoCheckEnabled;

  /// Install a release found by an automatic check without asking (where the platform allows it).
  bool get autoInstallEnabled => _autoInstallEnabled;
  DateTime? get lastCheckAt => _lastCheckAt;
  String? get lastNotifiedTag => _lastNotifiedTag;
  bool get isChecking => _checking;
  bool get isInstalling => _installing;
  bool get isBusy => _checking || _installing || _phase == UpdatePhase.downloading || _phase == UpdatePhase.installing;

  Future<void> ensureLoaded() {
    _loadFuture ??= _load();
    return _loadFuture!;
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final dir = await (directoryProvider?.call() ?? getApplicationSupportDirectory());
      _configFile = File('${dir.path}${Platform.pathSeparator}updates.json');
      if (_configFile!.existsSync()) {
        final data = jsonDecode(_configFile!.readAsStringSync());
        if (data is Map<String, dynamic>) {
          _autoCheckEnabled = data['autoCheckUpdates'] as bool? ?? _autoCheckEnabled;
          _autoInstallEnabled = data['autoInstallUpdates'] as bool? ?? _autoInstallEnabled;
          final last = data['lastCheckAt'];
          if (last is String) _lastCheckAt = DateTime.tryParse(last);
          _lastNotifiedTag = data['lastNotifiedTag'] as String?;
        }
      }
    } catch (_) {
      // Update checks still work if saved state cannot be read.
    }
    notifyListeners();
  }

  Future<void> _saveConfig() async {
    final file = _configFile;
    if (file == null) return;
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'autoCheckUpdates': _autoCheckEnabled,
          'autoInstallUpdates': _autoInstallEnabled,
          'lastCheckAt': _lastCheckAt?.toIso8601String(),
          'lastNotifiedTag': _lastNotifiedTag,
        }),
        flush: true,
      );
    } catch (_) {
      // Failing to save updater preferences must never break playback.
    }
  }

  void setAutoCheckEnabled(bool value) {
    if (_autoCheckEnabled == value) return;
    _autoCheckEnabled = value;
    notifyListeners();
    unawaited(_saveConfig());
  }

  void setAutoInstallEnabled(bool value) {
    if (_autoInstallEnabled == value) return;
    _autoInstallEnabled = value;
    notifyListeners();
    unawaited(_saveConfig());
  }

  /// How often a running app looks for a new release.
  static const Duration checkInterval = Duration(hours: 6);

  Future<void> markNotified(String tag) async {
    _lastNotifiedTag = tag;
    await _saveConfig();
  }

  // MARK: - Checking GitHub

  Future<UpdateCheckResult> check({bool automatic = false}) async {
    await ensureLoaded();
    if (_checking) {
      return UpdateCheckResult(
        updateAvailable: _phase == UpdatePhase.available,
        release: _latest,
        message: _message,
        failed: false,
      );
    }
    if (_installing) {
      return UpdateCheckResult(
        updateAvailable: _phase == UpdatePhase.available,
        release: _latest,
        message: 'An update is already in progress.',
        failed: false,
      );
    }

    _checking = true;
    _phase = UpdatePhase.checking;
    _message = 'Checking GitHub for updates…';
    _lastCheckAt = DateTime.now();
    notifyListeners();
    unawaited(_saveConfig());

    UpdateCheckResult result;
    try {
      final release = await _fetchLatestRelease();
      _latest = release;
      if (compareVersions(release.version, kLyricScreenVersion) > 0) {
        _phase = UpdatePhase.available;
        _message = 'LyricScreen ${release.version} is available.';
        result = UpdateCheckResult(
          updateAvailable: true,
          release: release,
          message: _message,
          failed: false,
        );
      } else if (await _canUseDesktopSourceFallback(release)) {
        final source = await _checkMainSourceUpdate(release);
        if (source != null) {
          _latest = source;
          _phase = UpdatePhase.available;
          _message = 'New changes on GitHub main are available.';
          result = UpdateCheckResult(
            updateAvailable: true,
            release: source,
            message: _message,
            failed: false,
          );
        } else {
          _phase = UpdatePhase.upToDate;
          _message = 'LyricScreen $kLyricScreenVersion is up to date.';
          result = UpdateCheckResult(
            updateAvailable: false,
            release: release,
            message: _message,
            failed: false,
          );
        }
      } else {
        _phase = UpdatePhase.upToDate;
        _message = 'LyricScreen $kLyricScreenVersion is up to date.';
        result = UpdateCheckResult(
          updateAvailable: false,
          release: release,
          message: _message,
          failed: false,
        );
      }
    } on UpdateException catch (error) {
      _phase = UpdatePhase.error;
      _message = automatic ? 'Update check failed.' : 'Update check failed: ${error.message}';
      result = UpdateCheckResult(
        updateAvailable: false,
        release: null,
        message: _message,
        failed: true,
      );
    } catch (error) {
      _phase = UpdatePhase.error;
      final reason = _friendlyError(error);
      _message = automatic ? 'Update check failed.' : 'Update check failed: $reason';
      result = UpdateCheckResult(
        updateAvailable: false,
        release: null,
        message: _message,
        failed: true,
      );
    } finally {
      _checking = false;
      notifyListeners();
    }
    return result;
  }

  Future<bool> _canUseDesktopSourceFallback(UpdateRelease release) async {
    if (kIsWeb) return false;
    if (!Platform.isWindows && !Platform.isLinux) return false;
    if (_assetForCurrentPlatform(release) != null) return false;
    return _findGitCheckoutRoot() != null;
  }

  Future<UpdateRelease> _fetchLatestRelease() async {
    final payload = await _getJson(Uri.parse('$_apiBase/releases/latest'));
    final tag = (payload['tag_name'] as String?)?.trim() ?? '';
    final version = _normalizedVersion(tag);
    if (version.isEmpty) throw const UpdateException('The latest GitHub release has no version tag.');

    final assets = <UpdateAsset>[];
    final rawAssets = payload['assets'];
    if (rawAssets is List) {
      for (final raw in rawAssets) {
        if (raw is! Map) continue;
        final name = raw['name'] as String?;
        final url = raw['browser_download_url'] as String?;
        if (name == null || name.isEmpty || url == null || url.isEmpty) continue;
        final size = (raw['size'] as num?)?.toInt() ?? 0;
        assets.add(UpdateAsset(name: name, url: url, size: size));
      }
    }
    return UpdateRelease(
      tag: tag,
      version: version,
      notes: (payload['body'] as String?) ?? '',
      pageUrl: (payload['html_url'] as String?) ?? _releasePageUrl,
      assets: assets,
    );
  }

  Future<UpdateRelease?> _checkMainSourceUpdate(UpdateRelease release) async {
    final root = _findGitCheckoutRoot();
    if (root == null) return null;
    try {
      final local = await Process.run('git', ['-C', root.path, 'rev-parse', 'HEAD']);
      if (local.exitCode != 0) return null;
      final localSha = (local.stdout as String).trim();
      final payload = await _getJson(Uri.parse('$_apiBase/commits/main'));
      final sha = (payload['sha'] as String?)?.trim() ?? '';
      if (sha.isEmpty || sha == localSha) return null;
      final commit = payload['commit'];
      var message = '';
      if (commit is Map) {
        message = (commit['message'] as String?) ?? '';
      }
      final htmlUrl = (payload['html_url'] as String?) ?? release.pageUrl;
      return UpdateRelease(
        tag: 'main-${sha.substring(0, sha.length < 7 ? sha.length : 7)}',
        version: release.version,
        notes: 'New commits on GitHub main are ready to pull:\n\n$message',
        pageUrl: htmlUrl,
        assets: const [],
        isSourceUpdate: true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Run a silent check when automatic updates are on and the last one is over [checkInterval] old
  /// (on launch, and again every few hours while the app runs). With automatic installs on, a new
  /// release that this platform can install is downloaded and installed right away: Windows and
  /// Linux swap in the new build and relaunch, Android opens the system installer. Otherwise the
  /// update is offered once per release.
  Future<void> autoCheckIfDue(BuildContext context, {bool force = false}) async {
    if (kIsWeb) return;
    if (Platform.environment['FLUTTER_TEST'] == 'true') return;
    await ensureLoaded();
    if (!_autoCheckEnabled || isBusy) return;
    final last = _lastCheckAt;
    if (!force && last != null && DateTime.now().difference(last) < checkInterval - const Duration(minutes: 5)) return;
    final result = await check(automatic: true);
    if (!context.mounted || result.failed || !result.updateAvailable) return;
    final release = result.release;
    if (release == null) return;
    final installable = !release.isSourceUpdate && _assetForCurrentPlatform(release) != null;
    if (_autoInstallEnabled && installable) {
      await markNotified(release.tag);
      if (!context.mounted) return;
      await installUpdate(context, release, service: this);
      return;
    }
    if (_lastNotifiedTag == release.tag) return;
    await markNotified(release.tag);
    if (!context.mounted) return;
    await _showUpdateDialog(context, this, release);
  }

  // MARK: - Installing

  bool canInstall(UpdateRelease release) {
    if (kIsWeb) return false;
    if (release.isSourceUpdate) return _findGitCheckoutRoot() != null;
    if (Platform.isAndroid) return _assetForCurrentPlatform(release) != null;
    if (Platform.isWindows || Platform.isLinux) {
      return _assetForCurrentPlatform(release) != null || _findGitCheckoutRoot() != null;
    }
    return false;
  }

  String installActionLabel(UpdateRelease release) {
    if (release.isSourceUpdate) return 'Pull Latest Source';
    if (_assetForCurrentPlatform(release) != null) {
      return Platform.isAndroid ? 'Download APK' : 'Install Update';
    }
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux) && _findGitCheckoutRoot() != null) {
      return 'Pull Latest Source';
    }
    return 'Open Release Page';
  }

  Future<UpdateInstallResult> install(UpdateRelease release) async {
    await ensureLoaded();
    if (_installing) {
      return const UpdateInstallResult(
        ok: false,
        message: 'An update is already in progress.',
        relaunching: false,
      );
    }
    _installing = true;
    _downloadProgress = 0;
    notifyListeners();

    try {
      if (kIsWeb) {
        final opened = await openReleasePage(release);
        return _complete(
          ok: opened,
          message: opened
              ? 'Opened the GitHub release page.'
              : 'Open ${release.pageUrl} to download the update.',
        );
      }

      if (release.isSourceUpdate) {
        final pulled = await _pullSourceUpdate();
        if (pulled.ok) return _complete(ok: true, message: pulled.message);
        final opened = await openReleasePage(release);
        return _complete(
          ok: opened,
          message: opened
              ? '${pulled.message} Opened the GitHub release page.'
              : '${pulled.message} Open ${release.pageUrl} to download the latest build.',
        );
      }

      if (Platform.isAndroid) {
        final asset = _assetForCurrentPlatform(release);
        if (asset == null) {
          final opened = await openReleasePage(release);
          return _complete(
            ok: opened,
            message: opened
                ? 'No APK asset is attached yet. Opened the GitHub release page.'
                : 'No APK asset is attached yet. Open ${release.pageUrl} to download the update.',
          );
        }
        _phase = UpdatePhase.downloading;
        _message = 'Downloading ${asset.name}…';
        _downloadProgress = 0;
        notifyListeners();
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}${Platform.pathSeparator}LyricScreen-${release.version}.apk');
        await _download(asset.url, file, asset.size);
        _phase = UpdatePhase.installing;
        _message = 'Update downloaded.';
        notifyListeners();
        final opened = await _tryOpenAndroidPackage(file);
        final text = opened
            ? 'Opened the installer for LyricScreen ${release.version}.'
            : 'Update downloaded to ${file.path}. Open it to install LyricScreen ${release.version}.';
        _phase = UpdatePhase.done;
        _message = text;
        notifyListeners();
        return UpdateInstallResult(ok: true, message: text, relaunching: false);
      }

      if (Platform.isWindows || Platform.isLinux) {
        final asset = _assetForCurrentPlatform(release);
        if (asset == null) {
          final pulled = await _pullSourceUpdate();
          if (pulled.ok) return _complete(ok: true, message: pulled.message);
          final opened = await openReleasePage(release);
          final platformName = Platform.isWindows ? 'Windows' : 'Linux';
          final text = opened
              ? 'No $platformName asset is attached to this release yet. Open the GitHub release page to download the latest build.'
              : 'No $platformName asset is attached to this release yet. Open ${release.pageUrl} to download the latest build.';
          return _complete(ok: opened, message: text);
        }
        return await _installDesktop(release, asset);
      }

      final opened = await openReleasePage(release);
      return _complete(
        ok: opened,
        message: opened ? 'Opened the GitHub release page.' : 'Open ${release.pageUrl} to download the update.',
      );
    } catch (error) {
      final text = 'Update failed: ${_friendlyError(error)}';
      _phase = UpdatePhase.error;
      _message = text;
      notifyListeners();
      return UpdateInstallResult(ok: false, message: text, relaunching: false);
    } finally {
      _installing = false;
      notifyListeners();
    }
  }

  UpdateInstallResult _complete({required bool ok, required String message}) {
    _phase = ok ? UpdatePhase.done : UpdatePhase.error;
    _message = message;
    notifyListeners();
    return UpdateInstallResult(ok: ok, message: message, relaunching: false);
  }

  Future<UpdateInstallResult> _pullSourceUpdate() async {
    final root = _findGitCheckoutRoot();
    if (root == null) {
      return const UpdateInstallResult(
        ok: false,
        message: 'This copy of LyricScreen is not running from a git checkout, so it cannot pull source updates.',
        relaunching: false,
      );
    }
    try {
      final result = await Process.run('git', ['-C', root.path, 'pull', '--ff-only', 'origin', 'main']);
      if (result.exitCode != 0) {
        return UpdateInstallResult(
          ok: false,
          message: 'git pull failed: ${_processError(result)}',
          relaunching: false,
        );
      }
      return UpdateInstallResult(
        ok: true,
        message: 'Pulled the latest LyricScreen source from GitHub into ${root.path}. Rebuild and restart the app to apply it.',
        relaunching: false,
      );
    } catch (error) {
      return UpdateInstallResult(
        ok: false,
        message: 'Could not run git: ${_friendlyError(error)}',
        relaunching: false,
      );
    }
  }

  Future<UpdateInstallResult> _installDesktop(UpdateRelease release, UpdateAsset asset) async {
    final temp = await Directory.systemTemp.createTemp('lyricscreen_update_');
    var launched = false;
    try {
      final archive = File('${temp.path}${Platform.pathSeparator}${_safeFileName(asset.name)}');
      _phase = UpdatePhase.downloading;
      _message = 'Downloading ${asset.name}…';
      _downloadProgress = 0;
      notifyListeners();
      await _download(asset.url, archive, asset.size);

      _phase = UpdatePhase.installing;
      _message = 'Preparing update…';
      notifyListeners();
      final extractDir = Directory('${temp.path}${Platform.pathSeparator}extracted')..createSync(recursive: true);
      await _extractArchive(archive, extractDir);

      final exePath = Platform.resolvedExecutable;
      final exeName = _baseName(exePath);
      final found = _findExecutableDir(extractDir, exeName);
      if (found == null) {
        throw UpdateException('The downloaded update did not contain $exeName.');
      }

      final destDir = File(exePath).parent;
      final parent = destDir.parent;
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final sep = Platform.pathSeparator;
      final staging = Directory('${parent.path}$sep.lyricscreen_update_$stamp');
      final backup = Directory('${parent.path}$sep.lyricscreen_backup_$stamp');
      if (staging.existsSync()) staging.deleteSync(recursive: true);
      await _copyDirectory(found, staging);
      final stagedExe = File('${staging.path}$sep$exeName');
      if (!stagedExe.existsSync()) {
        throw const UpdateException('Could not prepare the new app files.');
      }

      if (Platform.isWindows) {
        final finalExe = '${destDir.path}$sep$exeName';
        final psScript = File('${temp.path}$sep${'install-update.ps1'}');
        final scriptText = '''
\$ErrorActionPreference = 'SilentlyContinue'
\$targetPid = $pid
\$p = Get-Process -Id \$targetPid -ErrorAction SilentlyContinue
if (\$p) { [void]\$p.WaitForExit(20000) }
Start-Sleep -Milliseconds 500
robocopy ${_psQuote(staging.path)} ${_psQuote(destDir.path)} /E /R:3 /W:1 /NFL /NDL /NJH /NJS /NC /NS | Out-Null
Start-Process -FilePath ${_psQuote(finalExe)} -WorkingDirectory ${_psQuote(destDir.path)}
Start-Sleep -Seconds 2
Remove-Item -LiteralPath ${_psQuote(temp.path)} -Recurse -Force -ErrorAction SilentlyContinue
''';
        await psScript.writeAsString('\ufeff$scriptText', flush: true);
        await Process.start(
          'powershell',
          ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', psScript.path],
          mode: ProcessStartMode.detached,
          runInShell: false,
        );
      } else {
        try {
          await Process.run('chmod', ['-R', 'u+rwx', staging.path]);
        } catch (_) {
          // The copied files already keep their executable bits; chmod is a safety net.
        }
        final script = File('${temp.path}$sep${'install-update.sh'}');
        final scriptText = '''#!/bin/sh
TARGET_PID=$pid
DEST=${_shQuote(destDir.path)}
STAGING=${_shQuote(staging.path)}
BACKUP=${_shQuote(backup.path)}
TEMP=${_shQuote(temp.path)}
i=0
while kill -0 "\$TARGET_PID" 2>/dev/null && [ "\$i" -lt 200 ]; do
  sleep 0.1
  i=\$((i + 1))
done
rm -rf "\$BACKUP"
if mv "\$DEST" "\$BACKUP" 2>/dev/null; then
  if mv "\$STAGING" "\$DEST" 2>/dev/null; then
    rm -rf "\$BACKUP"
    rm -rf "\$TEMP"
    cd "\$DEST" && nohup "./$exeName" >/dev/null 2>&1 &
    exit 0
  fi
  mv "\$BACKUP" "\$DEST" 2>/dev/null || true
fi
rm -rf "\$TEMP"
exit 1
''';
        await script.writeAsString(scriptText, flush: true);
        await Process.run('chmod', ['755', script.path]);
        await Process.start(
          '/bin/sh',
          [script.path],
          mode: ProcessStartMode.detached,
          workingDirectory: temp.path,
        );
      }

      launched = true;
      _phase = UpdatePhase.installing;
      _message = 'Restarting LyricScreen to finish the update…';
      notifyListeners();
      // Exit soon so the helper script can replace the app files and reopen the new version.
      Timer(const Duration(milliseconds: 900), () => exit(0));
      return UpdateInstallResult(ok: true, message: _message, relaunching: true);
    } finally {
      if (!launched) {
        try {
          await temp.delete(recursive: true);
        } catch (_) {
          // Best-effort temp cleanup.
        }
      }
    }
  }

  UpdateAsset? _assetForCurrentPlatform(UpdateRelease release) {
    if (release.isSourceUpdate) return null;
    for (final asset in release.assets) {
      final name = asset.name.toLowerCase();
      if (name.contains('source') || name.contains('screenshot') || name.contains('4k')) continue;
      if (Platform.isAndroid) {
        if (name.endsWith('.apk')) return asset;
      } else if (Platform.isWindows) {
        if (name.contains('windows') && name.endsWith('.zip')) return asset;
      } else if (Platform.isLinux) {
        if (name.contains('linux') && (name.endsWith('.zip') || name.endsWith('.tar.gz') || name.endsWith('.tgz'))) {
          return asset;
        }
      }
    }
    return null;
  }

  Future<void> _extractArchive(File archive, Directory destination) async {
    final lower = archive.path.toLowerCase();
    if (lower.endsWith('.zip')) {
      if (Platform.isWindows) {
        final command = "Expand-Archive -LiteralPath ${_psQuote(archive.path)} -DestinationPath ${_psQuote(destination.path)} -Force";
        final result = await Process.run('powershell', [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          command,
        ]);
        if (result.exitCode != 0) {
          throw UpdateException('Could not unzip the update: ${_processError(result)}');
        }
      } else {
        var result = await Process.run('unzip', ['-o', '-q', archive.path, '-d', destination.path]);
        if (result.exitCode != 0) {
          result = await Process.run('python3', ['-m', 'zipfile', '-e', archive.path, destination.path]);
        }
        if (result.exitCode != 0) {
          throw UpdateException('Could not unzip the update: ${_processError(result)}');
        }
      }
      return;
    }
    if (lower.endsWith('.tar.gz') || lower.endsWith('.tgz')) {
      final result = await Process.run('tar', ['-xzf', archive.path, '-C', destination.path]);
      if (result.exitCode != 0) {
        throw UpdateException('Could not extract the update: ${_processError(result)}');
      }
      return;
    }
    throw UpdateException('Unsupported update archive: ${_baseName(archive.path)}');
  }

  Future<void> _copyDirectory(Directory source, Directory destination) async {
    if (!destination.existsSync()) destination.createSync(recursive: true);
    if (Platform.isWindows) {
      final result = await Process.run('robocopy', [
        source.path,
        destination.path,
        '/E',
        '/R:2',
        '/W:1',
        '/NFL',
        '/NDL',
        '/NJH',
        '/NJS',
        '/NC',
        '/NS',
      ]);
      if (result.exitCode >= 8) {
        throw UpdateException('Could not copy the update files: ${_processError(result)}');
      }
      return;
    }
    final sourceDot = '${source.path}${Platform.pathSeparator}.';
    final result = await Process.run('cp', ['-a', sourceDot, destination.path]);
    if (result.exitCode != 0) {
      throw UpdateException('Could not copy the update files: ${_processError(result)}');
    }
  }

  Directory? _findExecutableDir(Directory root, String exeName) {
    Directory? search(Directory dir, int depth) {
      if (depth > 6) return null;
      List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } catch (_) {
        return null;
      }
      for (final entity in entries) {
        if (entity is File || entity is Link) {
          final name = _baseName(entity.path);
          final matches = Platform.isWindows ? name.toLowerCase() == exeName.toLowerCase() : name == exeName;
          if (matches) return dir;
        }
      }
      for (final entity in entries) {
        if (entity is Directory) {
          final found = search(entity, depth + 1);
          if (found != null) return found;
        }
      }
      return null;
    }

    return search(root, 0);
  }

  Future<void> _download(String url, File destination, int expectedSize) async {
    final uri = Uri.tryParse(url);
    if (uri == null) throw const UpdateException('The update download link is not valid.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    IOSink? sink;
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, 'LyricScreen/$kLyricScreenVersion');
      request.followRedirects = true;
      final response = await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw UpdateException('Download failed (status ${response.statusCode}).');
      }
      final total = response.contentLength > 0 ? response.contentLength : expectedSize;
      destination.parent.createSync(recursive: true);
      sink = destination.openWrite();
      var received = 0;
      var lastStep = 0.0;
      await for (final chunk in response.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final progress = (received / total).clamp(0.0, 1.0).toDouble();
          if (progress - lastStep >= 0.02 || progress >= 1) {
            lastStep = progress;
            _downloadProgress = progress;
            notifyListeners();
          }
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (total > 0 && received != total) {
        throw const UpdateException('The download was incomplete. Try again.');
      }
      _downloadProgress = 1;
      notifyListeners();
    } on UpdateException {
      rethrow;
    } on SocketException {
      throw const UpdateException('No internet connection while downloading the update.');
    } on TimeoutException {
      throw const UpdateException('The update download timed out. Try again.');
    } on HandshakeException {
      throw const UpdateException('Could not make a secure connection to GitHub.');
    } catch (error) {
      throw UpdateException(_friendlyError(error));
    } finally {
      final openSink = sink;
      if (openSink != null) {
        try {
          await openSink.close();
        } catch (_) {}
      }
      client.close(force: true);
    }
  }

  Future<bool> _tryOpenAndroidPackage(File apk) async {
    try {
      final result = await Process.run('am', [
        'start',
        '-a',
        'android.intent.action.VIEW',
        '-d',
        Uri.file(apk.path).toString(),
        '-t',
        'application/vnd.android.package-archive',
      ]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openReleasePage(UpdateRelease release) async {
    final url = release.pageUrl.isNotEmpty ? release.pageUrl : _releasePageUrl;
    if (kIsWeb) return false;
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', url], mode: ProcessStartMode.detached, runInShell: false);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [url], mode: ProcessStartMode.detached);
        return true;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  Directory? _findGitCheckoutRoot() {
    if (kIsWeb) return null;
    final starts = <String>[Directory.current.path];
    try {
      starts.add(File(Platform.resolvedExecutable).parent.path);
    } catch (_) {}
    for (final start in starts) {
      var dir = Directory(start).absolute;
      for (var depth = 0; depth < 9; depth++) {
        final sep = Platform.pathSeparator;
        if (Directory('${dir.path}$sep.git').existsSync() &&
            File('${dir.path}${sep}mobile${sep}pubspec.yaml').existsSync()) {
          return dir;
        }
        final parent = dir.parent;
        if (parent.path == dir.path) break;
        dir = parent;
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      request.headers.set(HttpHeaders.userAgentHeader, 'LyricScreen/$kLyricScreenVersion');
      request.headers.set('X-GitHub-Api-Version', '2022-11-28');
      final response = await request.close().timeout(const Duration(seconds: 20));
      final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 20));
      if (response.statusCode == 404) {
        throw const UpdateException('No LyricScreen release was found on GitHub.');
      }
      if (response.statusCode == 403 || response.statusCode == 429) {
        throw const UpdateException('GitHub rate-limited the update check. Try again later.');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw UpdateException('GitHub returned status ${response.statusCode}.');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const UpdateException('GitHub sent details that could not be read.');
      }
      return decoded;
    } on UpdateException {
      rethrow;
    } on SocketException {
      throw const UpdateException('No internet connection. Check your network and try again.');
    } on TimeoutException {
      throw const UpdateException('GitHub took too long to respond. Try again in a moment.');
    } on HandshakeException {
      throw const UpdateException('Could not make a secure connection to GitHub.');
    } on FormatException {
      throw const UpdateException('GitHub sent release details that could not be read.');
    } catch (error) {
      throw UpdateException(_friendlyError(error));
    } finally {
      client.close(force: true);
    }
  }
}

// MARK: - UI-facing update flow

/// Check GitHub, then show a dialog with the result and install/release actions.
Future<void> checkForUpdates(BuildContext context, {UpdateService? service, bool automatic = false}) async {
  final updater = service ?? UpdateService.instance;
  await updater.ensureLoaded();
  final result = await updater.check(automatic: automatic);
  if (!context.mounted) return;

  if (result.failed) {
    if (!automatic) {
      await _showMessageDialog(
        context,
        title: 'Could not check for updates',
        message: result.message,
      );
    }
    return;
  }

  final release = result.release;
  if (result.updateAvailable && release != null) {
    if (automatic && updater.lastNotifiedTag == release.tag) return;
    if (automatic) await updater.markNotified(release.tag);
    if (!context.mounted) return;
    await _showUpdateDialog(context, updater, release);
    return;
  }

  if (!automatic) {
    await _showMessageDialog(
      context,
      title: 'LyricScreen is up to date',
      message: 'You have LyricScreen $kLyricScreenVersion. You are running the latest version from GitHub.',
    );
  }
}

/// Show update details and let the user install, open GitHub, or wait.
Future<void> _showUpdateDialog(BuildContext context, UpdateService updater, UpdateRelease release) async {
  final isSource = release.isSourceUpdate;
  final canInstall = updater.canInstall(release);
  final actionLabel = updater.installActionLabel(release);
  final notes = release.notes.trim();

  final choice = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(isSource ? 'Source update on GitHub main' : 'LyricScreen ${release.version} is available'),
        content: SizedBox(
          width: 430,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSource
                      ? 'New commits on johansimn/LyricScreen main are ready to pull.'
                      : 'You have LyricScreen $kLyricScreenVersion. The latest GitHub release is ${release.version}.',
                  style: const TextStyle(fontSize: 13),
                ),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(notes, style: const TextStyle(fontSize: 12.5, height: 1.35)),
                ],
                if (!canInstall) ...[
                  const SizedBox(height: 12),
                  Text(
                    'No installer asset is attached for this platform yet. Open the GitHub release page to download the latest build.',
                    style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.6)),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('later'),
            child: const Text('Later'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('github'),
            child: const Text('View on GitHub'),
          ),
          if (canInstall)
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop('install'),
              child: Text(actionLabel),
            ),
        ],
      );
    },
  );

  if (!context.mounted) return;
  if (choice == 'github') {
    final opened = await updater.openReleasePage(release);
    if (!opened && context.mounted) {
      await _showMessageDialog(
        context,
        title: 'Open on GitHub',
        message: 'Open ${release.pageUrl} in your browser to view the release.',
      );
    }
  } else if (choice == 'install') {
    await installUpdate(context, release, service: updater);
  }
}

/// Download and install an update, showing progress and the result.
Future<void> installUpdate(BuildContext context, UpdateRelease release, {UpdateService? service}) async {
  final updater = service ?? UpdateService.instance;
  final navigator = Navigator.of(context, rootNavigator: true);
  var dialogOpen = true;

  unawaited(showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(release.isSourceUpdate ? 'Updating Source' : 'Updating LyricScreen'),
        content: AnimatedBuilder(
          animation: updater,
          builder: (context, _) {
            final progress = updater.downloadProgress;
            final showBar = updater.phase == UpdatePhase.downloading || updater.phase == UpdatePhase.installing;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showBar) ...[
                  LinearProgressIndicator(value: updater.phase == UpdatePhase.downloading ? progress : null),
                  const SizedBox(height: 14),
                ],
                Text(updater.message.isEmpty ? 'Preparing update…' : updater.message),
              ],
            );
          },
        ),
      );
    },
  ).whenComplete(() => dialogOpen = false));

  final result = await updater.install(release);
  if (dialogOpen && navigator.canPop()) navigator.pop();
  if (!context.mounted) return;
  if (!result.ok) {
    await _showMessageDialog(context, title: 'Could not install the update', message: result.message);
    return;
  }
  if (result.relaunching) return;
  if (result.message.isNotEmpty) {
    await _showMessageDialog(
      context,
      title: release.isSourceUpdate ? 'Source updated' : 'Update',
      message: result.message,
    );
  }
}

Future<void> _showMessageDialog(BuildContext context, {required String title, required String message}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Text(message, style: const TextStyle(fontSize: 13, height: 1.35)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      );
    },
  );
}

// MARK: - Small helpers

String _friendlyError(Object error) {
  if (error is UpdateException) return error.message;
  if (error is SocketException) return 'No internet connection. Check your network and try again.';
  if (error is TimeoutException) return 'The request timed out. Try again in a moment.';
  if (error is HandshakeException) return 'Could not make a secure connection to GitHub.';
  if (error is FormatException) return 'The downloaded data could not be read.';
  if (error is ProcessException) return 'Could not run ${error.executable}.';
  if (error is FileSystemException) return error.message.isEmpty ? 'Could not read or write a file.' : error.message;
  return error.toString();
}

String _processError(ProcessResult result) {
  final stderrText = (result.stderr as Object?)?.toString().trim() ?? '';
  if (stderrText.isNotEmpty) return _clip(stderrText);
  final stdoutText = (result.stdout as Object?)?.toString().trim() ?? '';
  if (stdoutText.isNotEmpty) return _clip(stdoutText);
  return 'exit code ${result.exitCode}';
}

String _clip(String value, [int max = 320]) {
  final single = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  return single.length <= max ? single : '${single.substring(0, max)}…';
}

String _baseName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}

String _safeFileName(String name) {
  final clean = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  return clean.isEmpty ? 'update.bin' : clean;
}

String _shQuote(String value) => "'${value.replaceAll("'", "'\\''")}'";

String _psQuote(String value) => "'${value.replaceAll("'", "''")}'";
