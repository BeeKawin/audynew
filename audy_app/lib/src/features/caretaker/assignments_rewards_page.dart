import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/audy_ui.dart';
import '../../data/repositories/caretaker_repository.dart';
import '../../services/auth_service.dart';
import '../../state/audy_controller.dart';
import '../../state/caretaker_controller.dart';
import '../../widgets/add_reward_dialog.dart';
import '../parent/child_profile_selector.dart';
import 'caretaker_ui.dart';

class CaretakerAssignmentsRewardsPage extends StatefulWidget {
  const CaretakerAssignmentsRewardsPage({super.key, this.repository});
  final CaretakerRepository? repository;

  @override
  State<CaretakerAssignmentsRewardsPage> createState() =>
      _CaretakerAssignmentsRewardsPageState();
}

class _CaretakerAssignmentsRewardsPageState
    extends State<CaretakerAssignmentsRewardsPage> {
  late final CaretakerController _caretaker;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    final user = AudyScope.of(context).currentUser!;
    _caretaker = CaretakerController(
      user.id,
      widget.repository ?? CaretakerRepository(Supabase.instance.client),
    )..load();
    _initialized = true;
  }

  @override
  void dispose() {
    _caretaker.dispose();
    super.dispose();
  }

  Future<void> _addReward(AudyAdaptive adaptive, UserProfile child) async {
    final requests = <(String, RewardCondition, int), String>{};
    final result = await showDialog<RewardDraft>(
      context: context,
      barrierDismissible: false,
      builder: (context) => CaretakerAccountGuard(
        child: AddRewardDialog(
          adaptive: adaptive,
          recipientName: child.name,
          onCreate: (draft) => _saveReward(
            child,
            draft,
            requests.putIfAbsent(
              (draft.prize, draft.condition, draft.targetCount),
              () {
                final random = Random.secure();
                return List.generate(
                  16,
                  (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
                ).join();
              },
            ),
          ),
        ),
      ),
    );
    if (!mounted || result == null || !_sameAccount) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ct(
            context,
            'Reward added for ${child.name}.',
            'เพิ่มรางวัลให้ ${child.name} แล้ว',
          ),
        ),
      ),
    );
  }

  bool get _sameAccount {
    final user = AudyScope.of(context).currentUser;
    return user?.id == _caretaker.accountId && user?.mode == AppMode.caretaker;
  }

  Future<String?> _saveReward(
    UserProfile child,
    RewardDraft draft,
    String requestId,
  ) async {
    final noAccess = ct(
      context,
      'This child is no longer in your care list.',
      'เด็กคนนี้ไม่ได้อยู่ในรายชื่อเด็กในความดูแลแล้ว',
    );
    if (!_sameAccount ||
        !_caretaker.children.any((entry) => entry.id == child.id)) {
      return noAccess;
    }
    final saveFailed = ct(
      context,
      'Could not save the reward. Please try again.',
      'บันทึกรางวัลไม่สำเร็จ โปรดลองอีกครั้ง',
    );
    final limit = ct(
      context,
      'This child already has 3 active rewards.',
      'เด็กคนนี้มีรางวัลที่กำลังทำอยู่ 3 รายการแล้ว',
    );
    try {
      await _caretaker.repository.createStudentReward(
        requestId: requestId,
        childId: child.id,
        prize: draft.prize,
        condition: draft.condition.name,
        target: draft.targetCount,
      );
      return null;
    } on PostgrestException catch (error) {
      if (error.code == '42501') return noAccess;
      if (error.code == 'P0001' && error.message == 'active_reward_limit') {
        return limit;
      }
      return saveFailed;
    } catch (_) {
      return saveFailed;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(ct(context, 'Assignments & Rewards', 'งานและรางวัล')),
    ),
    body: ListenableBuilder(
      listenable: _caretaker,
      builder: (context, _) => AudyResponsivePage(
        builder: (context, adaptive) =>
            AudyPanel(adaptive: adaptive, child: _content(context, adaptive)),
      ),
    ),
  );

  Widget _content(BuildContext context, AudyAdaptive adaptive) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        ct(context, 'Assignments · TBD', 'งานที่มอบหมาย · TBD'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      Text(
        ct(
          context,
          'Assignments will be connected in a future update.',
          'จะเชื่อมต่อการมอบหมายงานในการอัปเดตภายหลัง',
        ),
      ),
      const Divider(height: 48),
      Text(
        AudyScope.of(context).tr('rewards'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      ChildProfileSelector(
        children: _caretaker.children,
        selectedChildId: _caretaker.selectedId,
        onSelected: _caretaker.select,
        label: ct(context, 'Reward for', 'ให้รางวัลแก่'),
        emptyMessage: ct(
          context,
          'Add a child to your care list first.',
          'เพิ่มเด็กในรายชื่อเด็กในความดูแลก่อน',
        ),
        isLoading: _caretaker.loading,
        errorMessage: _caretaker.error == null
            ? null
            : ct(
                context,
                'Could not load your care list.',
                'โหลดรายชื่อเด็กในความดูแลไม่สำเร็จ',
              ),
        onRetry: _caretaker.load,
      ),
      const SizedBox(height: 24),
      _addButton(adaptive),
    ],
  );

  Widget _addButton(AudyAdaptive adaptive) {
    final child = _caretaker.selected;
    return ElevatedButton.icon(
      onPressed: child == null || _caretaker.loading || _caretaker.error != null
          ? null
          : () => _addReward(adaptive, child),
      style: ElevatedButton.styleFrom(minimumSize: const Size(48, 48)),
      icon: const Icon(Icons.add_rounded),
      label: Text(AudyScope.of(context).tr('add_rewards')),
    );
  }
}
