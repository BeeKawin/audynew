import 'package:flutter/material.dart';

import '../../core/audy_theme.dart';
import '../../core/audy_ui.dart';
import '../../state/app_settings.dart';
import '../../state/audy_controller.dart';
import '../caretaker/caretaker_ui.dart';

class AppSettingsPage extends StatelessWidget {
  const AppSettingsPage({super.key, this.legacyTools});

  final Widget? legacyTools;

  @override
  Widget build(BuildContext context) {
    return AudyControls(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            AudyScope.of(context).tr('app_settings'),
            style: AudyTypography.bodyLarge.copyWith(
              fontWeight: FontWeight.w800,
              color: AudyColors.textPrimary,
            ),
          ),
        ),
        body: AudyResponsivePage(
          builder: (context, adaptive) => AudyPanel(
            adaptive: adaptive,
            child: AppSettingsControls(
              adaptive: adaptive,
              legacyTools: legacyTools,
            ),
          ),
        ),
      ),
    );
  }
}

class AppSettingsControls extends StatefulWidget {
  const AppSettingsControls({
    super.key,
    required this.adaptive,
    this.legacyTools,
  });

  final AudyAdaptive adaptive;
  final Widget? legacyTools;

  @override
  State<AppSettingsControls> createState() => _AppSettingsControlsState();
}

class _AppSettingsControlsState extends State<AppSettingsControls> {
  bool _saving = false;
  bool? _saveSucceeded;

  Future<void> _save(AppSettings value) async {
    if (_saving) return;
    final controller = AudyScope.of(context);
    setState(() {
      _saving = true;
      _saveSucceeded = null;
    });
    try {
      await controller.saveAppSettings(value);
      _saveSucceeded = true;
    } catch (_) {
      _saveSucceeded = false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AudyScope.of(context);
    final settings = controller.appSettings;
    final adaptive = widget.adaptive;
    final controlLabel = AudyTypography.labelMedium.copyWith(
      fontSize: adaptive.space(16),
      fontWeight: FontWeight.w700,
    );
    final helperText = AudyTypography.bodySmall.copyWith(
      fontSize: adaptive.space(14),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(controller.tr('device_settings_scope'), style: helperText),
        SizedBox(height: adaptive.space(16)),
        DropdownButtonFormField<String>(
          key: ValueKey(settings.language),
          initialValue: settings.language,
          decoration: InputDecoration(
            labelText: ct(context, 'Language', 'ภาษา'),
            labelStyle: controlLabel,
          ),
          style: controlLabel,
          isExpanded: true,
          items: const [
            DropdownMenuItem(value: 'en', child: Text('English')),
            DropdownMenuItem(value: 'th', child: Text('ไทย')),
          ],
          onChanged: _saving
              ? null
              : (value) => _save(settings.copyWith(language: value)),
        ),
        SizedBox(height: adaptive.space(8)),
        _settingSwitch(
          title: ct(context, 'Larger text', 'ตัวอักษรขนาดใหญ่'),
          subtitle: ct(
            context,
            'Respects your device text size.',
            'ปรับเพิ่มจากขนาดตัวอักษรของอุปกรณ์',
          ),
          value: settings.largerText,
          onChanged: (value) => _save(settings.copyWith(largerText: value)),
          titleStyle: controlLabel,
          subtitleStyle: helperText,
        ),
        const Divider(height: 1),
        _settingSwitch(
          title: ct(context, 'App sound effects', 'เสียงเอฟเฟกต์แอป'),
          subtitle: ct(
            context,
            'Game narration and speech have separate controls.',
            'เสียงอ่านและเสียงพูดในเกมมีการตั้งค่าแยกกัน',
          ),
          value: settings.soundEffects,
          onChanged: (value) => _save(settings.copyWith(soundEffects: value)),
          titleStyle: controlLabel,
          subtitleStyle: helperText,
        ),
        const Divider(height: 1),
        _settingSwitch(
          title: ct(context, 'Plain background', 'พื้นหลังเรียบ'),
          subtitle: ct(
            context,
            'Hide the decorative app background.',
            'ซ่อนภาพพื้นหลังของแอป',
          ),
          value: settings.plainBackground,
          onChanged: (value) =>
              _save(settings.copyWith(plainBackground: value)),
          titleStyle: controlLabel,
          subtitleStyle: helperText,
        ),
        if (_saving) const LinearProgressIndicator(),
        if (_saveSucceeded case final bool saved)
          Semantics(
            liveRegion: true,
            child: Text(
              controller.tr(
                saved ? 'device_settings_saved' : 'settings_save_failed',
              ),
              style: saved
                  ? helperText
                  : helperText.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
            ),
          ),
        if (widget.legacyTools != null) ...[
          const Divider(height: 32),
          widget.legacyTools!,
        ],
      ],
    );
  }

  Widget _settingSwitch({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    required TextStyle titleStyle,
    required TextStyle subtitleStyle,
  }) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: titleStyle),
      subtitle: Text(subtitle, style: subtitleStyle),
      value: value,
      onChanged: _saving ? null : onChanged,
      activeThumbColor: AudyColors.textPrimary,
      activeTrackColor: AudyColors.borderLight,
    );
  }
}
