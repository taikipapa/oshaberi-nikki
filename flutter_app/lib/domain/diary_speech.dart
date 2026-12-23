import 'home_speech.dart';
import 'models.dart';

/// The day offered on the home button. Until 9:00 it is still yesterday; an
/// unwritten yesterday stays available until 15:00, except for someone whose
/// first diary is today. A yesterday [justWritten] in this visit stays readable
/// until then instead of turning into today's button at once.
String homeDate(
  DateTime now,
  Map<String, DiaryEntry> entries, {
  String? justWritten,
}) {
  final local = now.toLocal();
  final today = dateKey(local);
  // Subtract a calendar day, not 24 hours.
  final yesterday = dateKey(DateTime(local.year, local.month, local.day - 1));
  if (local.hour < 9) return yesterday;
  return local.hour < 15 &&
          entries.keys.any((date) => date.compareTo(today) < 0) &&
          (justWritten == yesterday || !entries.containsKey(yesterday))
      ? yesterday
      : today;
}

enum DiaryMoment {
  greeting,
  home,
  score,
  choice,
  input,
  saved,
  reading,
  returning,
}

enum DiaryRecord { missing, scoreOnly, withBody }

/// Body presence is the only text property used for choosing a pool.
/// All recorded-day reactions are valid for either kind of saved entry.
class DiarySpeech {
  DiarySpeech(this.character, this.now, this.date, this.record, this.score);

  factory DiarySpeech.forDay(
    String character,
    DateTime now,
    DiaryEntry? entry,
  ) => DiarySpeech(
    character,
    now,
    entry?.date ?? targetDate(now),
    entry == null
        ? DiaryRecord.missing
        : entry.content.isEmpty
        ? DiaryRecord.scoreOnly
        : DiaryRecord.withBody,
    entry?.score,
  );

  final String character;
  final DateTime now;
  final String date;
  final DiaryRecord record;
  final int? score;
  bool get today => date == targetDate(now);

  // A null home category means use the saved score, never an invitation.
  HomeLine? homeKind(DiaryMoment moment, Map<String, DiaryEntry> entries) {
    if (moment == DiaryMoment.greeting) return homeGreeting(now);
    final night = homeGreeting(now) == HomeLine.night;
    // Mornings keep the follow-up that already reflects yesterday's score.
    if (record != DiaryRecord.missing &&
        (today || night && date == homeDate(now, entries))) {
      // The evening comfort pool contains character-specific imagery, including
      // Yura's ribbon. A retained result takes priority before this branch.
      return night ? HomeLine.comfort : null;
    }
    return homeFollowUp(now, entries);
  }

  String promptPool(DiaryMoment moment) => switch (moment) {
    DiaryMoment.score => today ? 'askTodayScore' : 'askYesterdayScore',
    DiaryMoment.choice => 'askDiaryContentChoice',
    DiaryMoment.input => 'askContent',
    _ => throw ArgumentError.value(moment),
  };

  String response(
    CharacterCatalog catalog,
    DiaryMoment moment, {
    String? retained,
  }) {
    if (record == DiaryRecord.missing || score == null) {
      throw StateError('A recorded score is required');
    }
    return switch (moment) {
      DiaryMoment.returning when retained != null => retained,
      DiaryMoment.home ||
      DiaryMoment.saved ||
      DiaryMoment.reading ||
      DiaryMoment.returning => catalog.reaction(character, score!),
      _ => throw ArgumentError.value(moment),
    };
  }
}
