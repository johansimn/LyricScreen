import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/updater.dart';

/// Settings card for GitHub updates: version, check button, auto-check toggle and install action.
///
/// Drop `UpdateSection()` into the Settings list. It uses the singleton [UpdateService]
/// unless a service is injected (useful for tests).
class UpdateSection extends StatefulWidget {
  const UpdateSection({super.key, this.service});

  final UpdateService? service;

  @override
  State<UpdateSection> createState() => _UpdateSectionState();
}

class _UpdateSectionState extends State<UpdateSection> {
  UpdateService get _service => widget.service ?? UpdateService.instance;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onServiceChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _service.ensureLoaded();
      if (!mounted) return;
      setState(() {});
      await _service.autoCheckIfDue(context);
    });
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  String _formatLastCheck(DateTime? time) {
    if (time == null) return 'Never checked';
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    final release = service.latest;
    final busy = service.isBusy;
    final available = service.phase == UpdatePhase.available && release != null;
    final notes = release?.notes.trim() ?? '';

    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Updates', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
              Text(
                'Version $kLyricScreenVersion',
                style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.55)),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Pull the latest release from GitHub.',
            style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.55), height: 1.3),
          ),
          const SizedBox(height: 10),
          if (available) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    release.isSourceUpdate
                        ? 'New source commits on GitHub main'
                        : 'LyricScreen ${release.version} is available',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      notes,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: Colors.white.withValues(alpha: 0.6), height: 1.35),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (service.canInstall(release))
                        FilledButton.icon(
                          key: const Key('settings-install-update'),
                          onPressed: busy ? null : () => installUpdate(context, release, service: service),
                          icon: const Icon(Icons.system_update_alt_rounded, size: 16),
                          label: Text(service.installActionLabel(release)),
                        ),
                      TextButton.icon(
                        key: const Key('settings-view-release'),
                        onPressed: () async {
                          final opened = await service.openReleasePage(release);
                          if (!opened && context.mounted) {
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              SnackBar(content: Text('Open ${release.pageUrl} in your browser.')),
                            );
                          }
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 15),
                        label: const Text('View Release'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (busy) ...[
            LinearProgressIndicator(
              value: service.phase == UpdatePhase.downloading ? service.downloadProgress : null,
            ),
            const SizedBox(height: 8),
          ],
          if (service.message.isNotEmpty) ...[
            Text(
              service.message,
              key: const Key('settings-update-message'),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: service.phase == UpdatePhase.error
                    ? const Color(0xFFFF9F9F)
                    : Colors.white.withValues(alpha: 0.68),
              ),
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('settings-check-updates'),
              onPressed: busy ? null : () => checkForUpdates(context, service: service),
              icon: service.isChecking
                  ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh_rounded, size: 17),
              label: Text(service.isChecking ? 'Checking…' : 'Check for Updates'),
            ),
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            key: const Key('settings-auto-updates'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'Automatically check for updates',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Look for a new GitHub release on launch and every 6 hours.',
              style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.5)),
            ),
            value: service.autoCheckEnabled,
            onChanged: busy ? null : service.setAutoCheckEnabled,
          ),
          SwitchListTile(
            key: const Key('settings-auto-install'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'Install updates automatically',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              Platform.isAndroid
                  ? 'Download the new APK and open the installer.'
                  : (Platform.isIOS ? 'Not possible on iPhone: opens the release page.' : 'Download, install and relaunch on its own.'),
              style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.5)),
            ),
            value: service.autoInstallEnabled,
            onChanged: busy || !service.autoCheckEnabled ? null : service.setAutoInstallEnabled,
          ),
          Text(
            'Last checked: ${_formatLastCheck(service.lastCheckAt)}',
            style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.45)),
          ),
        ],
      ),
    );
  }
}
