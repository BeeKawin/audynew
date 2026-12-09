import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/audy_theme.dart';
import '../../core/audy_ui.dart';
import '../../services/realtime_control_service.dart';
import '../../services/sound_service.dart';
import '../../state/audy_controller.dart';

class RemoteControlPage extends StatefulWidget {
  const RemoteControlPage({
    super.key,
    this.sendControl,
    this.greetThree,
    this.playTap,
    this.translate,
  });

  final Future<void> Function(RemoteControlAction action)? sendControl;
  final Future<List<String>> Function(List<String> targets)? greetThree;
  final VoidCallback? playTap;
  final String Function(String key, Map<String, String>? params)? translate;

  @override
  State<RemoteControlPage> createState() => _RemoteControlPageState();
}

class _RemoteControlPageState extends State<RemoteControlPage> {
  RemoteControlAction? _sendingAction;
  RemoteControlAction? _lastSentAction;
  bool _sendFailed = false;
  String _target = '';
  final _greetingCodes = List.filled(3, '');
  List<String>? _unconfirmed;
  String? _deviceCode = '…';
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    if (widget.sendControl == null) {
      _refreshCode();
      _refresh = Timer.periodic(
        const Duration(minutes: 1),
        (_) => _refreshCode(),
      );
    }
  }

  Future<void> _refreshCode() async {
    try {
      final code = await RealtimeControlService.instance.deviceCode();
      if (mounted && code != _deviceCode) setState(() => _deviceCode = code);
    } catch (_) {
      if (mounted && _deviceCode != null) setState(() => _deviceCode = null);
    }
  }

  bool get _canSend =>
      widget.sendControl != null ||
      (RealtimeControlService.validCode(_target) && _target != _deviceCode);

  @override
  void dispose() {
    _refresh?.cancel();
    if (widget.sendControl == null) {
      unawaited(RealtimeControlService.instance.unpair());
    }
    super.dispose();
  }

  Future<void> _send(RemoteControlAction action) async {
    if (_sendingAction != null || !_canSend) return;

    (widget.playTap ?? SoundService.instance.playTap)();
    setState(() {
      _sendingAction = action;
      _sendFailed = false;
    });

    try {
      final send = widget.sendControl;
      if (send != null) {
        await send(action);
      } else {
        await RealtimeControlService.instance.send(action, target: _target);
      }
      if (!mounted) return;
      setState(() {
        _lastSentAction = action;
        _sendFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _sendFailed = true);
    } finally {
      if (mounted) setState(() => _sendingAction = null);
    }
  }

  String _tr(BuildContext context, String key, {Map<String, String>? params}) {
    final translate = widget.translate;
    if (translate != null) return translate(key, params);
    return AudyScope.of(context).tr(key, params: params);
  }

  String _labelFor(BuildContext context, RemoteControlAction action) {
    return _tr(context, switch (action) {
      RemoteControlAction.greeting => 'control_greet_three',
      RemoteControlAction.leftEar => 'control_left_ear',
      RemoteControlAction.rightEar => 'control_right_ear',
      RemoteControlAction.nose => 'control_nose',
      RemoteControlAction.leftArm => 'control_left_arm',
      RemoteControlAction.rightArm => 'control_right_arm',
      RemoteControlAction.tummy => 'control_tummy',
      RemoteControlAction.correctMimic => 'control_correct_mimic',
      RemoteControlAction.incorrectMimic => 'control_incorrect_mimic',
      _ => action.expression!.toLowerCase(),
    });
  }

  Future<void> _greetThree() async {
    if (_sendingAction != null || !_validGreetingCodes) return;
    final codes = List<String>.of(_greetingCodes);
    (widget.playTap ?? SoundService.instance.playTap)();
    setState(() {
      _sendingAction = RemoteControlAction.greeting;
      _unconfirmed = null;
    });
    try {
      final send =
          widget.greetThree ?? RealtimeControlService.instance.greetThree;
      final missing = await send(codes);
      if (mounted) setState(() => _unconfirmed = missing);
    } catch (_) {
      if (mounted) setState(() => _unconfirmed = codes);
    } finally {
      if (mounted) setState(() => _sendingAction = null);
    }
  }

  bool get _validGreetingCodes =>
      _greetingCodes.every(RealtimeControlService.validCode) &&
      _greetingCodes.toSet().length == 3 &&
      !_greetingCodes.contains(_deviceCode);

  Widget _buildGroupGreeting(BuildContext context) {
    final missing = _unconfirmed;
    final sending = _sendingAction == RemoteControlAction.greeting;
    return ExpansionTile(
      title: Text(_tr(context, 'control_greeting_section')),
      leading: const Icon(Icons.waving_hand_outlined),
      childrenPadding: const EdgeInsets.all(12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_tr(context, 'control_greeting_instruction')),
        for (var i = 0; i < _greetingCodes.length; i++)
          TextFormField(
            initialValue: _greetingCodes[i],
            enabled: !sending,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            decoration: InputDecoration(
              labelText: _tr(
                context,
                'control_bear_code',
                params: {'bear': '${i + 1}'},
              ),
            ),
            onChanged: (value) => setState(() {
              _greetingCodes[i] = value;
              _unconfirmed = null;
            }),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: _validGreetingCodes && _sendingAction == null
              ? _greetThree
              : null,
          icon: const Icon(Icons.waving_hand_outlined),
          label: Text(
            _tr(context, sending ? 'control_sending' : 'control_greet_three'),
          ),
        ),
        if (missing != null)
          Semantics(
            liveRegion: true,
            child: Text(
              missing.isEmpty
                  ? _tr(context, 'control_greeting_confirmed')
                  : _tr(
                      context,
                      'control_greeting_missing',
                      params: {'codes': missing.join(', ')},
                    ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AudyResponsivePage(
      builder: (context, adaptive) {
        final robotActions = [
          _ControlOption(
            action: RemoteControlAction.leftEar,
            icon: Icons.hearing_rounded,
            color: AudyColors.softLavender,
          ),
          _ControlOption(
            action: RemoteControlAction.rightEar,
            icon: Icons.hearing_rounded,
            color: AudyColors.softLavender,
          ),
          _ControlOption(
            action: RemoteControlAction.nose,
            icon: Icons.radio_button_checked_rounded,
            color: AudyColors.skyBlue,
          ),
          _ControlOption(
            action: RemoteControlAction.leftArm,
            icon: Icons.back_hand_rounded,
            color: AudyColors.activityRewards,
          ),
          _ControlOption(
            action: RemoteControlAction.rightArm,
            icon: Icons.back_hand_rounded,
            color: AudyColors.activityRewards,
          ),
          _ControlOption(
            action: RemoteControlAction.tummy,
            icon: Icons.favorite_rounded,
            color: AudyColors.mintGreen,
          ),
        ];
        final mimicActions = [
          for (final (action, icon) in const [
            (
              RemoteControlAction.mimicHappy,
              Icons.sentiment_very_satisfied_rounded,
            ),
            (
              RemoteControlAction.mimicSad,
              Icons.sentiment_dissatisfied_rounded,
            ),
            (
              RemoteControlAction.mimicAngry,
              Icons.sentiment_very_dissatisfied_rounded,
            ),
            (RemoteControlAction.mimicScared, Icons.sentiment_neutral_rounded),
          ])
            _ControlOption(
              action: action,
              icon: icon,
              color: AudyColors.success,
            ),
          _ControlOption(
            action: RemoteControlAction.incorrectMimic,
            icon: Icons.sentiment_dissatisfied_rounded,
            color: AudyColors.error,
          ),
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AudySpacing.touchTargetMin,
              ),
              child: AudyBackButton(
                label: _tr(context, 'back'),
                onPressed: () {
                  (widget.playTap ?? SoundService.instance.playTap)();
                  Navigator.pop(context);
                },
              ),
            ),
            SizedBox(height: adaptive.space(18)),
            Text(
              _tr(context, 'control_page_title'),
              style: AudyTypography.headingLarge,
            ),
            SizedBox(height: adaptive.space(8)),
            Text(
              _tr(context, 'control_page_instruction'),
              style: AudyTypography.bodyMedium,
            ),
            if (widget.sendControl == null) ...[
              SelectableText(
                _tr(
                  context,
                  'control_device_code',
                  params: {
                    'code':
                        _deviceCode ?? _tr(context, 'control_code_unavailable'),
                  },
                ),
              ),
              TextField(
                enabled: _sendingAction == null,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4),
                ],
                decoration: InputDecoration(
                  labelText: _tr(context, 'control_target_code'),
                ),
                onChanged: (value) => setState(() {
                  _target = RealtimeControlService.normalize(value);
                  _lastSentAction = null;
                  _sendFailed = false;
                }),
              ),
            ],
            SizedBox(height: adaptive.space(24)),
            _ControlSection(
              adaptive: adaptive,
              title: _tr(context, 'control_robot_section'),
              options: robotActions,
              sendingAction: _sendingAction,
              labelFor: (action) => _labelFor(context, action),
              onPressed: _canSend ? _send : null,
            ),
            SizedBox(height: adaptive.space(24)),
            _ControlSection(
              adaptive: adaptive,
              title: _tr(context, 'control_mimic_section'),
              options: mimicActions,
              sendingAction: _sendingAction,
              labelFor: (action) => _labelFor(context, action),
              onPressed: _canSend ? _send : null,
            ),
            SizedBox(height: adaptive.space(20)),
            Semantics(
              liveRegion: true,
              child: _ControlStatus(
                message: _statusMessage(context),
                isError: _sendFailed,
                isSending: _sendingAction != null,
              ),
            ),
            const SizedBox(height: 16),
            _buildGroupGreeting(context),
          ],
        );
      },
    );
  }

  String _statusMessage(BuildContext context) {
    final sendingAction = _sendingAction;
    if (sendingAction != null) {
      return _tr(context, 'control_sending');
    }
    if (_sendFailed) {
      return _tr(context, 'control_send_failed');
    }
    final lastSentAction = _lastSentAction;
    if (lastSentAction != null) {
      return _tr(
        context,
        'control_sent',
        params: {'action': _labelFor(context, lastSentAction)},
      );
    }
    return _tr(context, 'control_ready');
  }
}

class _ControlOption {
  const _ControlOption({
    required this.action,
    required this.icon,
    required this.color,
  });

  final RemoteControlAction action;
  final IconData icon;
  final Color color;
}

class _ControlSection extends StatelessWidget {
  const _ControlSection({
    required this.adaptive,
    required this.title,
    required this.options,
    required this.sendingAction,
    required this.labelFor,
    required this.onPressed,
  });

  final AudyAdaptive adaptive;
  final String title;
  final List<_ControlOption> options;
  final RemoteControlAction? sendingAction;
  final String Function(RemoteControlAction action) labelFor;
  final ValueChanged<RemoteControlAction>? onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AudyTypography.headingSmall),
        SizedBox(height: adaptive.space(14)),
        AudyAdaptiveGrid(
          adaptive: adaptive,
          phoneColumns: 2,
          tabletColumns: 3,
          desktopColumns: 3,
          items: options
              .map(
                (option) => _ControlButton(
                  adaptive: adaptive,
                  label: labelFor(option.action),
                  icon: option.icon,
                  color: option.color,
                  isSending: sendingAction == option.action,
                  onPressed: sendingAction == null && onPressed != null
                      ? () => onPressed!(option.action)
                      : null,
                ),
              )
              .toList(growable: false),
        ),
      ],
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.adaptive,
    required this.label,
    required this.icon,
    required this.color,
    required this.isSending,
    required this.onPressed,
  });

  final AudyAdaptive adaptive;
  final String label;
  final IconData icon;
  final Color color;
  final bool isSending;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: adaptive.space(116)),
      child: Material(
        color: color.withValues(alpha: onPressed == null ? 0.08 : 0.18),
        borderRadius: BorderRadius.circular(AudySpacing.radiusSmall),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(AudySpacing.radiusSmall),
          child: Ink(
            padding: EdgeInsets.all(adaptive.space(12)),
            decoration: BoxDecoration(
              border: Border.all(
                color: color.withValues(alpha: onPressed == null ? 0.35 : 0.9),
                width: 2,
              ),
              borderRadius: BorderRadius.circular(AudySpacing.radiusSmall),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isSending)
                  SizedBox(
                    width: adaptive.space(34),
                    height: adaptive.space(34),
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: AudyColors.textPrimary,
                    ),
                  )
                else
                  Icon(
                    icon,
                    size: adaptive.space(38),
                    color: AudyColors.textPrimary,
                  ),
                SizedBox(height: adaptive.space(8)),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AudyTypography.labelMedium.copyWith(
                    fontSize: adaptive.space(15),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ControlStatus extends StatelessWidget {
  const _ControlStatus({
    required this.message,
    required this.isError,
    required this.isSending,
  });

  final String message;
  final bool isError;
  final bool isSending;

  @override
  Widget build(BuildContext context) {
    final color = isError ? AudyColors.error : AudyColors.skyBlue;
    final icon = isError
        ? Icons.error_outline_rounded
        : isSending
        ? Icons.sync_rounded
        : Icons.check_circle_outline_rounded;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: AudySpacing.touchTargetMin),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AudySpacing.radiusSmall),
      ),
      child: Row(
        children: [
          Icon(icon, color: AudyColors.textPrimary, size: 28),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: AudyTypography.labelMedium)),
        ],
      ),
    );
  }
}
