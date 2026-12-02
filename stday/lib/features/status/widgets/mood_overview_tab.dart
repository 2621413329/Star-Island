import 'package:flutter/material.dart';

import '../../../core/models/user_companion.dart';
import '../../../core/theme/mood_theme.dart';
import '../../../data/models/profile_models.dart';
import '../../../design_system/island_pagination_bar.dart';
import '../../today/moment_detail_page.dart';
import '../../today/today_story_card.dart';

/// 心情概览 Tab：按当前周期 + 大标签筛选展示日常列表。
class MoodOverviewTab extends StatelessWidget {
  const MoodOverviewTab({
    super.key,
    required this.palette,
    required this.moments,
    required this.companion,
    required this.total,
    required this.page,
    required this.totalPages,
    required this.isPaginated,
    required this.onPageSelected,
  });

  final MoodPalette palette;
  final List<DailyMomentModel> moments;
  final UserCompanion companion;
  final int total;
  final int page;
  final int totalPages;
  final bool isPaginated;
  final ValueChanged<int> onPageSelected;

  @override
  Widget build(BuildContext context) {
    final sorted = List<DailyMomentModel>.from(moments)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    if (sorted.isEmpty) {
      return const Text(
        '这里还没有心情日常',
        style: TextStyle(
          fontSize: 13,
          color: Color(0xFF8C7B6B),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...sorted.map(
          (m) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TodayStoryCard(
              moment: m,
              companion: companion,
              palette: palette,
              readOnly: true,
              onViewDetail: () => openMomentDetailPage(context, moment: m),
              onPlay: () {},
            ),
          ),
        ),
        if (isPaginated)
          IslandPaginationBar(
            palette: palette,
            page: page,
            totalPages: totalPages,
            totalItems: total,
            onPageSelected: onPageSelected,
          ),
      ],
    );
  }
}
