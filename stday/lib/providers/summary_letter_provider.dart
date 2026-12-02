import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/storage/summary_letter_store.dart';

final summaryLetterBoxProvider =
    AsyncNotifierProvider<SummaryLetterBox, Map<String, SavedSummaryLetter>>(
  SummaryLetterBox.new,
);

class SummaryLetterBox extends AsyncNotifier<Map<String, SavedSummaryLetter>> {
  @override
  Future<Map<String, SavedSummaryLetter>> build() {
    return SummaryLetterStore.loadAll();
  }

  Future<void> remember(SavedSummaryLetter letter) async {
    if (letter.userId.isEmpty || letter.summary.trim().isEmpty) return;
    final loaded = Map<String, SavedSummaryLetter>.from(await future);
    final previous = loaded[letter.slot];
    if (previous != null &&
        previous.summary == letter.summary &&
        previous.diaryDaysAtWrite == letter.diaryDaysAtWrite &&
        previous.canRetry == letter.canRetry &&
        previous.totalMoments == letter.totalMoments) {
      return;
    }
    loaded[letter.slot] = letter;
    state = AsyncData(loaded);
    try {
      await SummaryLetterStore.saveAll(loaded);
    } catch (_) {}
  }
}
