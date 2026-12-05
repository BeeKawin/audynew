import 'package:flutter/material.dart';

import '../../core/app_routes.dart';
import '../../core/audy_theme.dart';
import '../../core/audy_ui.dart';
import '../../data/models/progress_model.dart';
import '../../services/sound_service.dart';
import '../../state/audy_controller.dart';

/// Standalone preferences for the signup flow.
class PreferencesPage extends StatelessWidget {
  const PreferencesPage({super.key, this.isOnboarding = false});

  final bool isOnboarding;

  @override
  Widget build(BuildContext context) {
    final tr = AudyScope.of(context).tr;
    return AudyResponsivePage(
      builder: (context, adaptive) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isOnboarding)
            Align(
              alignment: Alignment.centerLeft,
              child: AudyBackButton(
                label: tr('back'),
                onPressed: () {
                  SoundService.instance.playTap();
                  Navigator.pop(context);
                },
              ),
            ),
          SizedBox(height: adaptive.space(16)),
          const Center(child: AudyMascot(size: 120)),
          SizedBox(height: adaptive.space(20)),
          Text(
            tr(isOnboarding ? 'lets_personalize' : 'your_preferences'),
            style: AudyTypography.displayMedium.copyWith(
              color: AudyColors.skyBlue,
              fontSize: adaptive.space(36),
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: adaptive.space(8)),
          Text(
            tr(isOnboarding ? 'personalize_help' : 'customize_experience'),
            style: TextStyle(
              fontSize: adaptive.space(16),
              color: AudyColors.textLight,
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: adaptive.space(32)),
          PreferencesForm(
            adaptive: adaptive,
            isOnboarding: isOnboarding,
            onSubmitted: () {
              if (isOnboarding) {
                Navigator.pushReplacementNamed(context, AppRoutes.dashboard);
              } else {
                Navigator.pop(context);
              }
            },
          ),
        ],
      ),
    );
  }
}

class PreferencesForm extends StatefulWidget {
  const PreferencesForm({
    super.key,
    required this.adaptive,
    this.isOnboarding = false,
    this.onSubmitted,
  });

  final AudyAdaptive adaptive;
  final bool isOnboarding;
  final VoidCallback? onSubmitted;

  @override
  State<PreferencesForm> createState() => _PreferencesFormState();
}

class _PreferencesFormState extends State<PreferencesForm> {
  int _communicationLevel = 3; // 0-3
  int _sensorySensitivity = 1; // 0-2
  int _learningPace = 1; // 0-2
  final Set<String> _selectedInterests = {};
  bool _isSaving = false;
  bool _initialized = false;
  bool? _saveSucceeded;

  String _tr(String key, {Map<String, String>? params}) {
    return AudyScope.of(context).tr(key, params: params);
  }

  final List<_PreferenceOption> _communicationOptions = const [
    _PreferenceOption(
      value: 0,
      label: 'non_verbal',
      icon: Icons.volume_off_outlined,
      color: Color(0xFFFFA07A),
    ),
    _PreferenceOption(
      value: 1,
      label: 'single_words',
      icon: Icons.chat_bubble_outline,
      color: Color(0xFF98D8C8),
    ),
    _PreferenceOption(
      value: 2,
      label: 'short_phrases',
      icon: Icons.short_text,
      color: Color(0xFFF7DC6F),
    ),
    _PreferenceOption(
      value: 3,
      label: 'full_sentences',
      icon: Icons.record_voice_over_outlined,
      color: Color(0xFFBB8FCE),
    ),
  ];

  final List<_PreferenceOption> _sensitivityOptions = const [
    _PreferenceOption(
      value: 0,
      label: 'low',
      icon: Icons.volume_down_outlined,
      color: Color(0xFF85C1E2),
    ),
    _PreferenceOption(
      value: 1,
      label: 'medium',
      icon: Icons.volume_mute_outlined,
      color: Color(0xFFF8C471),
    ),
    _PreferenceOption(
      value: 2,
      label: 'high',
      icon: Icons.hearing_outlined,
      color: Color(0xFFE74C3C),
    ),
  ];

  final List<_PreferenceOption> _paceOptions = const [
    _PreferenceOption(
      value: 0,
      label: 'slower',
      icon: Icons.snooze_outlined,
      color: Color(0xFF82E0AA),
    ),
    _PreferenceOption(
      value: 1,
      label: 'standard',
      icon: Icons.timer_outlined,
      color: Color(0xFF85C1E2),
    ),
    _PreferenceOption(
      value: 2,
      label: 'faster',
      icon: Icons.flash_on_outlined,
      color: Color(0xFFF4D03F),
    ),
  ];

  final List<_InterestOption> _interestOptions = const [
    _InterestOption(
      value: 'animals',
      label: 'animals',
      icon: Icons.pets_outlined,
      color: Color(0xFF82E0AA),
    ),
    _InterestOption(
      value: 'vehicles',
      label: 'vehicles',
      icon: Icons.directions_car_outlined,
      color: Color(0xFF85C1E2),
    ),
    _InterestOption(
      value: 'music',
      label: 'music',
      icon: Icons.music_note_outlined,
      color: Color(0xFFF8B500),
    ),
    _InterestOption(
      value: 'nature',
      label: 'nature',
      icon: Icons.eco_outlined,
      color: Color(0xFF27AE60),
    ),
    _InterestOption(
      value: 'colors',
      label: 'colors',
      icon: Icons.palette_outlined,
      color: Color(0xFFE91E63),
    ),
    _InterestOption(
      value: 'numbers',
      label: 'numbers',
      icon: Icons.calculate_outlined,
      color: Color(0xFF9B59B6),
    ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final current = AudyScope.of(context).userPreferences;
    _communicationLevel = current.communicationLevel;
    _sensorySensitivity = current.sensorySensitivity;
    _learningPace = current.learningPace;
    _selectedInterests.addAll(current.interestsList);
  }

  @override
  Widget build(BuildContext context) {
    final adaptive = widget.adaptive;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Communication Level
        _buildSectionTitle(
          adaptive,
          _tr('communication_question'),
          Icons.chat_bubble_outline,
        ),
        SizedBox(height: adaptive.space(16)),
        _buildCommunicationSelector(adaptive),
        SizedBox(height: adaptive.space(28)),

        // Sensory Sensitivity
        _buildSectionTitle(
          adaptive,
          _tr('sound_sensitivity'),
          Icons.hearing_outlined,
        ),
        SizedBox(height: adaptive.space(16)),
        _buildSensitivitySelector(adaptive),
        SizedBox(height: adaptive.space(28)),

        // Learning Pace
        _buildSectionTitle(
          adaptive,
          _tr('learning_pace'),
          Icons.timer_outlined,
        ),
        SizedBox(height: adaptive.space(16)),
        _buildPaceSelector(adaptive),
        SizedBox(height: adaptive.space(28)),

        // Favorite Interests
        _buildSectionTitle(
          adaptive,
          _tr('favorite_things'),
          Icons.favorite_outline,
        ),
        SizedBox(height: adaptive.space(16)),
        _buildInterestsSelector(adaptive),
        SizedBox(height: adaptive.space(36)),

        // Submit Button
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: _isSaving ? null : _handleSubmit,
            icon: _isSaving
                ? SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AudyColors.textOnColor,
                    ),
                  )
                : Icon(
                    widget.isOnboarding
                        ? Icons.rocket_launch_outlined
                        : Icons.save_outlined,
                    size: 28,
                  ),
            label: Text(
              _isSaving
                  ? _tr('saving')
                  : (widget.isOnboarding
                        ? _tr('start_learning')
                        : _tr('save_changes')),
              style: TextStyle(
                fontSize: adaptive.space(18),
                fontWeight: FontWeight.w800,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AudyColors.mintGreen,
              foregroundColor: AudyColors.textOnColor,
              padding: EdgeInsets.symmetric(
                horizontal: adaptive.space(32),
                vertical: adaptive.space(18),
              ),
              minimumSize: const Size(48, 64),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
              elevation: 4,
              shadowColor: AudyColors.mintGreen.withValues(alpha: 0.4),
            ),
          ),
        ),
        if (_saveSucceeded case final bool saved) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              _tr(
                saved ? 'learning_preferences_saved' : 'settings_save_failed',
              ),
              style: AudyTypography.bodySmall.copyWith(
                color: saved
                    ? AudyColors.textPrimary
                    : Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSectionTitle(
    AudyAdaptive adaptive,
    String title,
    IconData icon,
  ) {
    return Row(
      children: [
        Icon(icon, size: adaptive.space(28), color: AudyColors.textPrimary),
        SizedBox(width: adaptive.space(12)),
        Expanded(
          child: Text(
            title,
            style: AudyTypography.bodyLarge.copyWith(
              fontSize: adaptive.space(20),
              fontWeight: FontWeight.w800,
              color: AudyColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCommunicationSelector(AudyAdaptive adaptive) {
    return AudyAdaptiveGrid(
      adaptive: adaptive,
      phoneColumns: 2,
      tabletColumns: 4,
      desktopColumns: 4,
      items: _communicationOptions.map((option) {
        final isSelected = _communicationLevel == option.value;
        return _CommunicationCard(
          option: option,
          isSelected: isSelected,
          adaptive: adaptive,
          onTap: () => _edit(() => _communicationLevel = option.value),
        );
      }).toList(),
    );
  }

  Widget _buildSensitivitySelector(AudyAdaptive adaptive) {
    return Row(
      children: _sensitivityOptions.map((option) {
        final isSelected = _sensorySensitivity == option.value;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: adaptive.space(6)),
            child: _PillButton(
              option: option,
              isSelected: isSelected,
              adaptive: adaptive,
              onTap: () => _edit(() => _sensorySensitivity = option.value),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPaceSelector(AudyAdaptive adaptive) {
    return Row(
      children: _paceOptions.map((option) {
        final isSelected = _learningPace == option.value;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: adaptive.space(6)),
            child: _PillButton(
              option: option,
              isSelected: isSelected,
              adaptive: adaptive,
              onTap: () => _edit(() => _learningPace = option.value),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildInterestsSelector(AudyAdaptive adaptive) {
    return AudyAdaptiveGrid(
      adaptive: adaptive,
      phoneColumns: 3,
      tabletColumns: 6,
      desktopColumns: 6,
      items: _interestOptions.map((option) {
        final isSelected = _selectedInterests.contains(option.value);
        return _InterestCard(
          option: option,
          isSelected: isSelected,
          adaptive: adaptive,
          onTap: () => _edit(() {
            if (isSelected) {
              _selectedInterests.remove(option.value);
            } else {
              _selectedInterests.add(option.value);
            }
          }),
        );
      }).toList(),
    );
  }

  void _edit(VoidCallback update) {
    if (_isSaving) return;
    SoundService.instance.playTap();
    setState(() {
      update();
      _saveSucceeded = null;
    });
  }

  Future<void> _handleSubmit() async {
    if (_isSaving) return;
    final controller = AudyScope.of(context);
    setState(() {
      _isSaving = true;
      _saveSucceeded = null;
    });

    final saved = await controller.saveUserPreferences(
      UserPreferences(
        communicationLevel: _communicationLevel,
        sensorySensitivity: _sensorySensitivity,
        learningPace: _learningPace,
        favoriteInterests: _selectedInterests.join(','),
      ),
    );
    if (!mounted) return;
    setState(() {
      _isSaving = false;
      _saveSucceeded = saved;
    });
    widget.onSubmitted?.call();
  }
}

class _PreferenceOption {
  final int value;
  final String label;
  final IconData icon;
  final Color color;

  const _PreferenceOption({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
  });
}

class _InterestOption {
  final String value;
  final String label;
  final IconData icon;
  final Color color;

  const _InterestOption({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
  });
}

class _CommunicationCard extends StatelessWidget {
  final _PreferenceOption option;
  final bool isSelected;
  final AudyAdaptive adaptive;
  final VoidCallback onTap;

  const _CommunicationCard({
    required this.option,
    required this.isSelected,
    required this.adaptive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(adaptive.space(16)),
        decoration: BoxDecoration(
          color: isSelected ? option.color : AudyColors.backgroundCard,
          borderRadius: BorderRadius.circular(adaptive.space(20)),
          border: Border.all(
            color: isSelected ? option.color : AudyColors.borderLight,
            width: isSelected ? 3 : 2,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: option.color.withValues(alpha: 0.4),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : AudyShadows.cardShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: adaptive.space(56),
              height: adaptive.space(56),
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.3)
                    : option.color.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(
                option.icon,
                size: adaptive.space(32),
                color: isSelected ? Colors.white : option.color,
              ),
            ),
            SizedBox(height: adaptive.space(12)),
            Text(
              AudyScope.of(context).tr(option.label),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: adaptive.space(14),
                fontWeight: FontWeight.w700,
                color: isSelected ? Colors.white : AudyColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  final _PreferenceOption option;
  final bool isSelected;
  final AudyAdaptive adaptive;
  final VoidCallback onTap;

  const _PillButton({
    required this.option,
    required this.isSelected,
    required this.adaptive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          vertical: adaptive.space(16),
          horizontal: adaptive.space(8),
        ),
        decoration: BoxDecoration(
          color: isSelected ? option.color : AudyColors.backgroundCard,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isSelected ? option.color : AudyColors.borderLight,
            width: isSelected ? 3 : 2,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: option.color.withValues(alpha: 0.4),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ]
              : AudyShadows.cardShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              option.icon,
              size: adaptive.space(28),
              color: isSelected ? Colors.white : option.color,
            ),
            SizedBox(height: adaptive.space(8)),
            Text(
              AudyScope.of(context).tr(option.label),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: adaptive.space(13),
                fontWeight: FontWeight.w700,
                color: isSelected ? Colors.white : AudyColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InterestCard extends StatelessWidget {
  final _InterestOption option;
  final bool isSelected;
  final AudyAdaptive adaptive;
  final VoidCallback onTap;

  const _InterestCard({
    required this.option,
    required this.isSelected,
    required this.adaptive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(adaptive.space(12)),
        decoration: BoxDecoration(
          color: isSelected ? option.color : AudyColors.backgroundCard,
          borderRadius: BorderRadius.circular(adaptive.space(16)),
          border: Border.all(
            color: isSelected ? option.color : AudyColors.borderLight,
            width: isSelected ? 3 : 2,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: option.color.withValues(alpha: 0.4),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : AudyShadows.cardShadow,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: adaptive.space(44),
              height: adaptive.space(44),
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.3)
                    : option.color.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(
                option.icon,
                size: adaptive.space(24),
                color: isSelected ? Colors.white : option.color,
              ),
            ),
            SizedBox(height: adaptive.space(8)),
            Text(
              AudyScope.of(context).tr(option.label),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: adaptive.space(12),
                fontWeight: FontWeight.w700,
                color: isSelected ? Colors.white : AudyColors.textPrimary,
              ),
            ),
            // Checkmark when selected
            if (isSelected)
              Container(
                margin: EdgeInsets.only(top: adaptive.space(6)),
                width: adaptive.space(20),
                height: adaptive.space(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check,
                  size: adaptive.space(14),
                  color: option.color,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
