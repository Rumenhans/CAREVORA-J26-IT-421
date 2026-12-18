import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Priority level for a caregiver recommendation derived from elder reasons.
enum RecommendationPriority {
  urgent,
  high,
  moderate,
  supportive,
}

/// Actionable caregiver & elder recommendation generated from an elder's marked reasons.
class CaregiverReasonRecommendation {
  final String id;
  final RecommendationPriority priority;
  final String iconKey;
  final String categorySi;
  final String categoryEn;
  final String titleSi;
  final String titleEn;
  final String actionSi;
  final String actionEn;
  final String elderTitleSi;
  final String elderTitleEn;
  final String elderActionSi;
  final String elderActionEn;
  final String? elderActionRoute;
  final String? elderActionLabelSi;
  final String? elderActionLabelEn;
  final List<String> matchedReasons;
  final List<int> questionIds;

  const CaregiverReasonRecommendation({
    required this.id,
    required this.priority,
    required this.iconKey,
    required this.categorySi,
    required this.categoryEn,
    required this.titleSi,
    required this.titleEn,
    required this.actionSi,
    required this.actionEn,
    required this.elderTitleSi,
    required this.elderTitleEn,
    required this.elderActionSi,
    required this.elderActionEn,
    this.elderActionRoute,
    this.elderActionLabelSi,
    this.elderActionLabelEn,
    required this.matchedReasons,
    required this.questionIds,
  });

  int get priorityRank {
    switch (priority) {
      case RecommendationPriority.urgent:
        return 0;
      case RecommendationPriority.high:
        return 1;
      case RecommendationPriority.moderate:
        return 2;
      case RecommendationPriority.supportive:
        return 3;
    }
  }

  String priorityLabel(bool isSinhala) {
    switch (priority) {
      case RecommendationPriority.urgent:
        return isSinhala ? 'හදිසි අවධානය' : 'Urgent';
      case RecommendationPriority.high:
        return isSinhala ? 'ඉහළ ප්‍රමුඛතාව' : 'High Priority';
      case RecommendationPriority.moderate:
        return isSinhala ? 'මධ්‍යම ප්‍රමුඛතාව' : 'Moderate';
      case RecommendationPriority.supportive:
        return isSinhala ? 'සහයෝගී සත්කාරය' : 'Supportive';
    }
  }

  Color get accentColor {
    switch (priority) {
      case RecommendationPriority.urgent:
        return const Color(0xFFDC2626);
      case RecommendationPriority.high:
        return const Color(0xFFEA580C);
      case RecommendationPriority.moderate:
        return const Color(0xFF2563EB);
      case RecommendationPriority.supportive:
        return const Color(0xFF0D9488);
    }
  }

  Color get softBackground {
    switch (priority) {
      case RecommendationPriority.urgent:
        return const Color(0xFFFEF2F2);
      case RecommendationPriority.high:
        return const Color(0xFFFFF7ED);
      case RecommendationPriority.moderate:
        return const Color(0xFFEFF6FF);
      case RecommendationPriority.supportive:
        return const Color(0xFFF0FDFA);
    }
  }
}

class _ReasonMappingRule {
  final String id;
  final RecommendationPriority priority;
  final String iconKey;
  final String categorySi;
  final String categoryEn;
  final String titleSi;
  final String titleEn;
  final String actionSi;
  final String actionEn;
  final String elderTitleSi;
  final String elderTitleEn;
  final String elderActionSi;
  final String elderActionEn;
  final String? elderActionRoute;
  final String? elderActionLabelSi;
  final String? elderActionLabelEn;
  final List<String> keywords;

  const _ReasonMappingRule({
    required this.id,
    required this.priority,
    required this.iconKey,
    required this.categorySi,
    required this.categoryEn,
    required this.titleSi,
    required this.titleEn,
    required this.actionSi,
    required this.actionEn,
    required this.elderTitleSi,
    required this.elderTitleEn,
    required this.elderActionSi,
    required this.elderActionEn,
    this.elderActionRoute,
    this.elderActionLabelSi,
    this.elderActionLabelEn,
    required this.keywords,
  });
}

/// Per-activity start and finish timestamps recorded when an elder performs
/// a recommended activity one-by-one.
class RecommendationActivityLog {
  final DateTime? startedAt;
  final DateTime? completedAt;
  final bool isCompletedFlag;

  const RecommendationActivityLog({
    this.startedAt,
    this.completedAt,
    this.isCompletedFlag = false,
  });

  bool get isStarted => startedAt != null;
  bool get isCompleted => completedAt != null || isCompletedFlag;
  bool get isInProgress => isStarted && !isCompleted;

  Map<String, dynamic> toJson() => {
        if (startedAt != null) 'startedAt': startedAt!.toIso8601String(),
        if (completedAt != null) 'completedAt': completedAt!.toIso8601String(),
        'isCompleted': isCompleted,
      };

  factory RecommendationActivityLog.fromJson(Map<String, dynamic> json) {
    final sRaw = json['startedAt']?.toString();
    final cRaw = json['completedAt']?.toString();
    return RecommendationActivityLog(
      startedAt: sRaw != null ? DateTime.tryParse(sRaw)?.toLocal() : null,
      completedAt: cRaw != null ? DateTime.tryParse(cRaw)?.toLocal() : null,
      isCompletedFlag: json['isCompleted'] == true,
    );
  }
}

/// Maps elder marked negative-response reasons (chips, text, or voice notes)
/// into prioritized, practical recommendations for the Caregiver Dashboard.
class ElderReasonRecommendationService {
  static const String _completedPrefsKey =
      'carevora_caregiver_completed_reason_recs_v1';
  static const String _activityLogsPrefsKey =
      'carevora_recommendation_activity_logs_v1';

  static final ValueNotifier<Map<String, RecommendationActivityLog>>
      activityLogsNotifier =
      ValueNotifier<Map<String, RecommendationActivityLog>>(
    <String, RecommendationActivityLog>{},
  );

  static const List<_ReasonMappingRule> _rules = [
    _ReasonMappingRule(
      id: 'physical_discomfort',
      priority: RecommendationPriority.urgent,
      iconKey: 'medical',
      categorySi: 'ශාරීරික සෞඛ්‍ය අවධානය',
      categoryEn: 'Physical Health & Comfort',
      titleSi: 'ශාරීරික අපහසුතා පරීක්ෂාව හා වෛද්‍ය සහය',
      titleEn: 'Immediate Physical Comfort & Nurse Check-In',
      actionSi:
          'වැඩිහිටියාට වේදනාවක්, ඇඟට වෙහෙසක් හෝ අසනීප ගතියක් ඇත්දැයි වහාම පරීක්ෂා කරන්න (රුධිර පීඩනය, උණ, ජල පානය හා ඖෂධ වේලාවන්). අවශ්‍ය නම් හෙද/වෛද්‍ය අංශයට දැනුම් දී සුවපහසු ඉරියව්වකට සහය වන්න.',
      actionEn:
          'Check promptly for pain, fatigue, hydration, vital signs, or missed medication. Notify the nurse/physician if discomfort persists and assist with comfortable seating or mobility.',
      elderTitleSi: 'ඔබේ ඇඟේ අපහසුව ගැන හෙද/භාරකරුට දන්වා විවේක ගන්න',
      elderTitleEn: 'Rest Comfortably & Let Your Caregiver Check on You',
      elderActionSi:
          'වතුර වීදුරුවක් පානය කර පහසු ලෙස වාඩි වී හෝ ඇඳේ විවේක ගන්න. ඇඟේ අමාරුව ගැන ඔබේ භාරකරුට වහාම දැනුම් දෙන්න.',
      elderActionEn:
          'Drink a glass of water, rest comfortably, and tap below if you would like your caregiver or nurse right away.',
      elderActionRoute: '/dashboard/station-help',
      elderActionLabelSi: 'සහය ඉල්ලන්න',
      elderActionLabelEn: 'Ask for Care Help',
      keywords: [
        'physical discomfort',
        'physical difficulty',
        'mobility difficulty',
        'too tired',
        'unwell',
        'tired in groups',
        'hard to join in morning',
        'walking difficulty',
        'pain',
        'sick',
        'ඇඟට අමාරු',
        'ඇඟට වෙහෙස',
        'අසනීප',
        'වේදනා',
        'ඇවිදීම',
        'ශාරීරික අපහසුතා',
        'නැගිට සූදානම්',
      ],
    ),
    _ReasonMappingRule(
      id: 'miss_family',
      priority: RecommendationPriority.high,
      iconKey: 'family_call',
      categorySi: 'පවුලේ සබඳතා',
      categoryEn: 'Family Connection',
      titleSi: 'දරුවන් හා පවුලේ අය සමඟ ඇමතුමක් සූදානම් කරන්න',
      titleEn: 'Arrange Family Video or Phone Call',
      actionSi:
          'වැඩිහිටියාට දරුවන් හෝ පවුලේ සමීපතමයෙකු සමඟ මිනිත්තු 10–15ක වීඩියෝ හෝ දුරකථන ඇමතුමක් ලබා ගැනීමට උදව් කරන්න. පවුලේ ඡායාරූප බැලීමට හා ප්‍රියජනක මතක බෙදාගැනීමට කාලය වෙන් කරන්න.',
      actionEn:
          'Assist the elder in making a 10–15 minute video or voice call with their children or relatives. Spend a few calm minutes looking through family photos and reminiscing together.',
      elderTitleSi: 'දරුවන්ට හෝ පවුලේ අයට ඇමතුමක් ගෙන කතා කරන්න',
      elderTitleEn: 'Enjoy a Warm Call with Your Family Today',
      elderActionSi:
          'ඔබේ දරුවන් හෝ පවුලේ ආදරණීයයන් සමඟ කෙටි වීඩියෝ හෝ දුරකථන ඇමතුමකින් කතා කරන්න. භාරකරු ඔබට ඇමතුම සම්බන්ධ කර දීමට සූදානම්.',
      elderActionEn:
          'Take a joyful 10–15 minute voice or video call with your children or loved ones. Use Station Help & Calls anytime.',
      elderActionRoute: '/dashboard/station-help',
      elderActionLabelSi: 'ඇමතුමක් ගන්න',
      elderActionLabelEn: 'Open Family Calls',
      keywords: [
        'miss family',
        'missing my children',
        'missing family',
        'family too busy',
        'family lives far away',
        'no calls recently',
        'no recent visitors',
        'hard to make calls',
        'make a phone call',
        'දරුවන් සහ පවුල',
        'පවුලේ අය',
        'දුරකථන ඇමතුමක්',
        'බැලීමට කවුරුත්',
        'පැරණි හිතවතුන්',
        'විදේශගතව',
      ],
    ),
    _ReasonMappingRule(
      id: 'feel_lonely',
      priority: RecommendationPriority.high,
      iconKey: 'companion',
      categorySi: 'සමාජීය හා මිතුරු සහය',
      categoryEn: 'Companionship & Social Care',
      titleSi: '1-on-1 සුහද කතාබහ හා මිතුරු හමුවක් සලසන්න',
      titleEn: '1-on-1 Warm Conversation & Small Peer Pairing',
      actionSi:
          'භාරකරුවෙකු විනාඩි 15–20ක් වැඩිහිටියා ළඟින් හිඳ ආදරයෙන් සවන් දෙන්න. සමාන අදහස් ඇති තවත් නේවාසිකයින් 1–2 දෙනෙකු සමඟ කුඩා සුහද කතාබහකට සම්බන්ධ කර තනිකම අඩු කරන්න.',
      actionEn:
          'Hold a warm 15–20 minute unhurried 1-on-1 conversation where the elder feels genuinely heard. Gently pair them with 1–2 compatible peers to build a close friendship.',
      elderTitleSi: 'භාරකරු හෝ මිතුරෙකු සමඟ සුහද කතාබහක යෙදෙන්න',
      elderTitleEn: 'Have a Warm Chat with Your Caregiver or a Friend',
      elderActionSi:
          'තනිවම නොසිට, සවස තේ වේලාවේ හෝ දැන්ම ඔබේ භාරකරු හෝ හිතවත් මිතුරෙකු සමඟ සතුටින් කතාබහ කරන්න.',
      elderActionEn:
          'Spend 15 cozy minutes chatting with a caregiver or a friendly neighbor today so you feel accompanied and heard.',
      elderActionRoute: '/dashboard/station-help',
      elderActionLabelSi: 'සහය හා කතාබහ',
      elderActionLabelEn: 'Connect Now',
      keywords: [
        'feel lonely',
        'lonely',
        'isolated',
        'feel left out',
        'feel unheard',
        'no one close',
        'close friend',
        'keep my thoughts',
        'others seem busy',
        'hesitant without friends',
        'තනිකම',
        'පාළුව',
        'කතාබහට එක් කර නොගන්නා',
        'අවධානය නොලැබෙන',
        'මිතුරෙක්',
        'සවන් දීමට කෙනෙක්',
        'සමීපව කතාබහ',
      ],
    ),
    _ReasonMappingRule(
      id: 'feeling_sad',
      priority: RecommendationPriority.high,
      iconKey: 'music',
      categorySi: 'මානසික සුවතාව හා සංගීතය',
      categoryEn: 'Mood Uplift & Music Therapy',
      titleSi: 'සන්සුන් සංගීත චිකිත්සාව හා සිත සනසන සහය',
      titleEn: 'Soothing Music Therapy & Encouraging Check-In',
      actionSi:
          'වැඩිහිටියා ප්‍රිය කරන සන්සුන් ගීත (උදා: අමරදේව / නන්දා මාලිනී / බටනලා වාදන) Music Lounge හරහා සවන් දීමට සලස්වන්න. ආදරණීය වචනයෙන් සිත ශක්තිමත් කර උනන්දු කරන්න.',
      actionEn:
          'Play comforting, culturally familiar music (Amaradeva, Nanda Malini, or Bamboo Flute) from the Music Lounge, offer empathetic reassurance, and validate their feelings.',
      elderTitleSi: 'සිත සනසන මිහිරි සංගීතයට සවන් දෙන්න',
      elderTitleEn: 'Listen to Soothing Favorite Music Today',
      elderActionSi:
          'ඔබ කැමති අමරදේව, නන්දා මාලිනී හෝ බටනලා වාදනයකට සවන් දී සිත සැහැල්ලු කර ගන්න.',
      elderActionEn:
          'Relax for 10–15 minutes with comforting melodies in the Music Lounge to lift your mood gently.',
      elderActionRoute: '/dashboard/elder-music',
      elderActionLabelSi: 'සංගීතයට සවන් දෙන්න',
      elderActionLabelEn: 'Open Music Lounge',
      keywords: [
        'feeling sad',
        'heavy-hearted',
        'want to feel joy',
        'need strength',
        'need fresh hope',
        'need caring support',
        'sad',
        'දුකක්',
        'බරක්',
        'දුකයි',
        'හිනාවෙලා',
        'බලාපොරොත්තුව',
        'ශක්තිමත්',
        'ආදරණීය සහයෝගය',
      ],
    ),
    _ReasonMappingRule(
      id: 'anxious',
      priority: RecommendationPriority.high,
      iconKey: 'calm',
      categorySi: 'සිත සන්සුන් කිරීම',
      categoryEn: 'Anxiety & Stress Relief',
      titleSi: 'පිරිත් / ස්වභාවික ශබ්ද ශ්‍රවණය හා හුස්ම ව්‍යායාම',
      titleEn: 'Calming Pirith / Nature Audio & Guided Breathing',
      actionSi:
          'නිහඬ ස්ථානයක හිඳ සෙමින් ගැඹුරු හුස්ම ගැනීමේ ව්‍යායාම සඳහා මඟ පෙන්වන්න. පිරිත් හෝ ස්වභාවික දිය ඇලි ශබ්ද (Nature Stream) ශ්‍රවණයට සලස්වා සිතේ බිය සහ චකිතය අඩු කරන්න.',
      actionEn:
          'Guide gentle slow-breathing exercises in a quiet spot, play Pirith chanting or Nature Stream audio, and provide calm, predictable reassurance about upcoming routines.',
      elderTitleSi: 'පිරිත් / ස්වභාවික ශබ්ද අසා සෙමින් හුස්ම ගන්න',
      elderTitleEn: 'Relax with Pirith or Nature Sounds & Slow Breathing',
      elderActionSi:
          'නිහඬව වාඩි වී ගැඹුරින් සෙමින් හුස්ම ගෙන, පිරිත් හෝ ස්වභාවික දිය ඇලි හඬට සවන් දී සිත සන්සුන් කර ගන්න.',
      elderActionEn:
          'Sit comfortably, take 5 slow deep breaths, and listen to calming Pirith or Nature Stream audio in the Music Lounge.',
      elderActionRoute: '/dashboard/elder-music',
      elderActionLabelSi: 'සන්සුන් හඬ අසන්න',
      elderActionLabelEn: 'Listen to Calm Audio',
      keywords: [
        'anxious',
        'worried',
        'uncertain future',
        'feeling aimless',
        'relieve room stress',
        'heaviness',
        'fear',
        'බයක්',
        'චකිතයක්',
        'අවිනිශ්චිත',
        'පීඩනය',
        'බයයි',
        'කලබල',
        'කරන්න දෙයක් නෑ',
      ],
    ),
    _ReasonMappingRule(
      id: 'hearing_support',
      priority: RecommendationPriority.moderate,
      iconKey: 'hearing',
      categorySi: 'සන්නිවේදන පහසුව',
      categoryEn: 'Hearing & Communication Support',
      titleSi: 'ශ්‍රවණ පහසුව හා පැහැදිලි මුහුණට-මුහුණ සංවාදය',
      titleEn: 'Hearing Check & Clear Face-to-Face Interaction',
      actionSi:
          'කතා කිරීමේදී වැඩිහිටියාට මුහුණලා, සෙමින් හා පැහැදිලිව කතා කරන්න. ශ්‍රවණාධාර (Hearing Aid) භාවිත කරන්නේ නම් බැටරි හා පිරිසිදුකම පරීක්ෂා කර නිහඬ තැනක කතා කරන්න.',
      actionEn:
          'Speak slowly face-to-face in a low-noise space, check hearing aids if applicable, and seat the elder near speakers during shared activities.',
      elderTitleSi: 'ශ්‍රවණ පහසුව ගැන භාරකරුට පවසන්න',
      elderTitleEn: 'Let Your Caregiver Check Hearing Comfort',
      elderActionSi:
          'ශබ්දය පැහැදිලිව නොඇසෙන බව භාරකරුට පවසා නිහඬ ස්ථානයක මුහුණට මුහුණ කතා කිරීමට ඉල්ලන්න.',
      elderActionEn:
          'Ask your caregiver to speak face-to-face in a quiet corner or check your hearing aid comfort.',
      elderActionRoute: '/dashboard/station-help',
      elderActionLabelSi: 'භාරකරුට දන්වන්න',
      elderActionLabelEn: 'Notify Caregiver',
      keywords: [
        'hard to hear',
        'hear clearly',
        'නොඇසෙන',
        'ඇසෙන්නේ',
      ],
    ),
    _ReasonMappingRule(
      id: 'need_peace_quiet',
      priority: RecommendationPriority.supportive,
      iconKey: 'peace',
      categorySi: 'නිහඬ විවේකය හා කියවීම',
      categoryEn: 'Calm Rest & Quiet Hobbies',
      titleSi: 'නිහඬ කියවීම, භාවනා හා සාමකාමී විවේක කාලය',
      titleEn: 'Quiet Reading Room & Low-Noise Rest Space',
      actionSi:
          'ඝෝෂාව වැඩි තැන්වලින් ඈත්ව නිහඬ කියවීම් කාමරයට (Reading Room) හෝ සාමකාමී ස්ථානයකට යොමු කර රසවත් පොතක්/පුවත්පතක්, භාවනාවක් හෝ නිදහස් විවේකයක් ලබා දෙන්න.',
      actionEn:
          'Protect quiet rest away from noisy crowds, set up large-print books or newspapers in the Reading Room, or facilitate a peaceful meditation break.',
      elderTitleSi: 'නිහඬ කියවීම හෝ සන්සුන් විවේක කාලයක් ගත කරන්න',
      elderTitleEn: 'Enjoy Peaceful Reading or Quiet Rest Time',
      elderActionSi:
          'නිහඬ පරිසරයක විවේක ගනිමින් රසවත් කතාවක් හෝ පුවත්පතක් කියවීමට කියවීම් කාමරයට පිවිසෙන්න.',
      elderActionEn:
          'Spend some peaceful minutes reading a gentle story or resting in a calm, quiet space.',
      elderActionRoute: '/dashboard/elder-reading',
      elderActionLabelSi: 'කියවීම් කාමරයට යන්න',
      elderActionLabelEn: 'Open Reading Room',
      keywords: [
        'need peace',
        'peace of mind',
        'prefer quiet',
        'prefer resting',
        'over crowds',
        'book/magazine',
        'book or magazine',
        'reading or meditation',
        'සැනසීමක්',
        'නිහඬ',
        'පොතක්',
        'පත්තරයක්',
        'භාවනා',
        'විවේක',
        'ශබ්දය සහ සෙනඟ',
      ],
    ),
    _ReasonMappingRule(
      id: 'bored_garden_tea',
      priority: RecommendationPriority.moderate,
      iconKey: 'garden',
      categorySi: 'ප්‍රබෝධමත් ක්‍රියාකාරකම්',
      categoryEn: 'Refreshing Daily Engagement',
      titleSi: 'ගෙවතු සක්මන, සවස තේ හමුව හා විනෝද ක්‍රීඩා',
      titleEn: 'Garden Fresh-Air Walk, Afternoon Tea & Creative Play',
      actionSi:
          'වැඩිහිටියා සුළු වේලාවක් උද්‍යානයේ නැවුම් වාතය විඳීමට කැඳවාගෙන යන්න. සවස තේ බොන වෙලාවේ සුහද කතාබහට හෝ Creative Studio / සරල මතක ක්‍රීඩා සඳහා ආරාධනා කරන්න.',
      actionEn:
          'Accompany the elder for a gentle garden walk in fresh air, include them in the Afternoon Tea Circle, or invite them to a fun Creative Studio or Memory Game session.',
      elderTitleSi: 'ගෙවතු සක්මනක්, සවස තේ හමුවක් හෝ නිර්මාණ ක්‍රීඩාවක් කරන්න',
      elderTitleEn: 'Enjoy Fresh Air, Afternoon Tea, or a Creative Activity',
      elderActionSi:
          'කාමරයෙන් පිටතට ගොස් නැවුම් වාතය විඳ, සවස තේ වේලාවේ මිතුරන් හමුවන්න — නැතිනම් Creative Studio හි විනෝද වන්න.',
      elderActionEn:
          'Step out for fresh air or afternoon tea, or enjoy a cheerful activity in the Creative Studio.',
      elderActionRoute: '/dashboard/elder-creative',
      elderActionLabelSi: 'නිර්මාණ කාමරයට යන්න',
      elderActionLabelEn: 'Open Creative Studio',
      keywords: [
        'feeling bored',
        'sluggish',
        'garden stroll',
        'fresh air',
        'tea circle',
        'afternoon tea',
        'hobbies/games',
        'fun game',
        'කම්මැලියි',
        'අලස',
        'ගෙවත්ත',
        'නැවුම් වාතය',
        'තේ බොන',
        'විනෝදාංශ',
        'ක්‍රීඩාවක්',
      ],
    ),
    _ReasonMappingRule(
      id: 'gentle_pace',
      priority: RecommendationPriority.supportive,
      iconKey: 'support',
      categorySi: 'මෘදු සහභාගීත්වය',
      categoryEn: 'Gentle Pacing',
      titleSi: 'පීඩනයකින් තොරව ක්‍රමයෙන් එක් කරගන්න',
      titleEn: 'Low-Pressure Observation & Gradual Participation',
      actionSi:
          'කණ්ඩායම් ක්‍රියාකාරකම් සඳහා බල නොකර, වැඩිහිටියා කැමති වේලාවක විශ්වාසවන්ත භාරකරුවෙකු සමඟ නිරීක්ෂකයෙකු ලෙස හෝ සෙමින් සම්බන්ධ වීමට ආරාධනා කරන්න.',
      actionEn:
          'Respect their personal pace without forcing group participation; allow them to observe comfortably alongside a familiar caregiver until ready.',
      elderTitleSi: 'ඔබට පහසු වේගයෙන් කෙටි විනෝදාත්මක ක්‍රියාකාරකමකට එක්වන්න',
      elderTitleEn: 'Take a Gentle, Comfortable Activity at Your Pace',
      elderActionSi:
          'කිසිදු හදිසියක් නැත — ඔබට පහසු වේලාවක මෘදු සංගීතයට සවන් දීමෙන් හෝ භාරකරු සමඟ කෙටි කතාබහකින් දවස සතුටින් ගත කරන්න.',
      elderActionEn:
          'Go at your own comfortable pace — enjoy calm music or a relaxed chat whenever you feel ready.',
      elderActionRoute: '/dashboard/elder-music',
      elderActionLabelSi: 'සංගීත කාමරයට යන්න',
      elderActionLabelEn: 'Visit Music Lounge',
      keywords: [
        'hesitant to join',
        'hesitant to open up',
        'not interested now',
        'not very interested',
        'activities enough',
        'පැකිලීම',
        'ලැජ්ජාව',
        'උනන්දුවක් නැහැ',
        'ප්‍රමාණවත් තරම්',
      ],
    ),
  ];

  /// Splits stored reason text into trimmed non-empty lines/chips.
  static List<String> parseReasonLines(String raw) {
    return raw
        .split(RegExp(r'[\n|•]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  static const Map<int, ({String si, String en})> _adverseQuestionFallbacks = {
    1: (
      si: 'අද සිතට සතුටක් හා සැනසීමක් අඩුයි (Feeling sad / need peace of mind)',
      en: 'Feeling low spirits today (Feeling sad / need peace of mind)',
    ),
    2: (
      si: 'ඉදිරි දින පිළිබඳ බලාපොරොත්තුව අඩුයි (Need fresh hope / uncertain future)',
      en: 'Less hopeful about days ahead (Need fresh hope / uncertain future)',
    ),
    3: (
      si: 'සමීපව කතාබහ කිරීමට කෙනෙකු අඩුයි (No one close / feel lonely)',
      en: 'No one close to talk with (No one close / feel lonely)',
    ),
    4: (
      si: 'අන් අය අතර තනිකම හා කොන් වූ බවක් දැනෙනවා (Feel lonely / feel left out)',
      en: 'Feeling left out or lonely in groups (Feel lonely / feel left out)',
    ),
    5: (
      si: 'දවසෙන් වැඩි කාලයක් කාමරයේ තනිවම ගත කරනවා (Isolated / feeling bored / garden stroll)',
      en: 'Spending most of the day alone in room (Isolated / feeling bored / garden stroll)',
    ),
    6: (
      si: 'පවුලේ අය හෝ හිතවතුන්ගෙන් ඇමතුම්/පැමිණීම් අඩුයි (Missing family / no calls recently)',
      en: 'Low family or friend visits/calls (Missing family / no calls recently)',
    ),
    7: (
      si: 'කණ්ඩායම් ක්‍රියාකාරකම්වලට එක්වීමට පැකිලීමක් ඇත (Hesitant to join / physical discomfort)',
      en: 'Reluctant to join morning tea or group activities (Hesitant to join / physical discomfort)',
    ),
    8: (
      si: 'නිහඬ විවේකයට හෝ මෘදු සහභාගීත්වයට කැමතියි (Prefer quiet / hesitant to join)',
      en: 'Prefer quiet rest or gentle pacing (Prefer quiet / hesitant to join)',
    ),
    9: (
      si: 'භාරකරුවන් සමඟ ගැටලු බෙදාගැනීමට පැකිලීමක් ඇත (Hesitant to open up / feel unheard)',
      en: 'Hesitant to share concerns with caregivers (Hesitant to open up / feel unheard)',
    ),
    10: (
      si: 'සිත සන්සුන් කරගැනීමට නිහඬ විවේකය හා සහය අවශ්‍යයි (Need peace / anxious)',
      en: 'Needs calm quiet support when troubled (Need peace / anxious)',
    ),
  };

  /// Returns marked `negativeReasons` verbatim when present. Only when a legacy
  /// backend record lacks stored `negativeReasons` text yet contains recorded
  /// `adverseQuestionIds` from the questionnaire, derives per-question adverse
  /// reason entries so caregiver recommendations are still shown accurately.
  static Map<String, dynamic> extractEffectiveReasons(
    Map<String, dynamic> summary, {
    bool isSinhala = true,
  }) {
    final Map<String, dynamic> marked = <String, dynamic>{};
    if (summary['negativeReasons'] is Map) {
      (summary['negativeReasons'] as Map).forEach((k, v) {
        final key = k.toString().trim();
        final val = v?.toString().trim() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          marked[key] = val;
        }
      });
    }
    if (marked.isNotEmpty) return marked;

    final rawAdverse = summary['adverseQuestionIds'];
    if (rawAdverse is List && rawAdverse.isNotEmpty) {
      final Map<String, dynamic> derived = <String, dynamic>{};
      for (final item in rawAdverse) {
        final qId = (item as num?)?.toInt() ?? int.tryParse(item.toString());
        if (qId == null) continue;
        final fb = _adverseQuestionFallbacks[qId];
        if (fb != null) {
          derived[qId.toString()] = isSinhala ? fb.si : fb.en;
        }
      }
      return derived;
    }
    return marked;
  }

  /// Generates deduplicated, prioritized caregiver recommendations from the
  /// elder's `negativeReasons` map (and optional mood/risk summary fields).
  static List<CaregiverReasonRecommendation> generateFromSummary(
    Map<String, dynamic> summary,
  ) {
    final Map<String, dynamic> rawReasons = extractEffectiveReasons(summary);

    final Map<String, _MutableRecBuilder> builders = {};

    final sortedEntries = rawReasons.entries.toList()
      ..sort((a, b) {
        final qA = int.tryParse(a.key.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999;
        final qB = int.tryParse(b.key.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999;
        return qA.compareTo(qB);
      });

    for (final entry in sortedEntries) {
      final qId =
          int.tryParse(entry.key.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      final parts = parseReasonLines(entry.value.toString());
      for (final part in parts) {
        final lower = part.toLowerCase();
        bool matchedAny = false;

        for (final rule in _rules) {
          if (rule.keywords.any((kw) => lower.contains(kw))) {
            matchedAny = true;
            builders.putIfAbsent(
              rule.id,
              () => _MutableRecBuilder(
                id: rule.id,
                priority: rule.priority,
                iconKey: rule.iconKey,
                categorySi: rule.categorySi,
                categoryEn: rule.categoryEn,
                titleSi: rule.titleSi,
                titleEn: rule.titleEn,
                actionSi: rule.actionSi,
                actionEn: rule.actionEn,
                elderTitleSi: rule.elderTitleSi,
                elderTitleEn: rule.elderTitleEn,
                elderActionSi: rule.elderActionSi,
                elderActionEn: rule.elderActionEn,
                elderActionRoute: rule.elderActionRoute,
                elderActionLabelSi: rule.elderActionLabelSi,
                elderActionLabelEn: rule.elderActionLabelEn,
              ),
            );
            builders[rule.id]!.addEvidence(part, qId);
          }
        }

        if (!matchedAny) {
          final customId = 'custom_${part.hashCode.abs()}';
          builders.putIfAbsent(
            customId,
            () => _MutableRecBuilder(
              id: customId,
              priority: RecommendationPriority.moderate,
              iconKey: 'support',
              categorySi: 'වැඩිහිටියාගේ විශේෂ සටහන',
              categoryEn: "Elder's Specific Note",
              titleSi: 'සටහන් කළ හේතුව පිළිබඳ පෞද්ගලික සොයාබැලීම',
              titleEn: 'Follow Up on Specific Elder Note',
              actionSi:
                  'වැඩිහිටියා සඳහන් කළ "$part" පිළිබඳව ආදරයෙන් විමසා බලා අවශ්‍ය පහසුකම් හා මානසික සහය ලබා දෙන්න.',
              actionEn:
                  'Check in warmly regarding the elder’s specific note ("$part") and tailor today’s support accordingly.',
              elderTitleSi: 'ඔබ සඳහන් කළ කාරණය ගැන භාරකරු සමඟ කතා කරන්න',
              elderTitleEn: 'Talk With Your Caregiver About What You Shared',
              elderActionSi:
                  'ඔබ පැවසූ "$part" ගැන භාරකරු සමඟ සුහදව කතා කර ඔබට අවශ්‍ය සහය ලබා ගන්න.',
              elderActionEn:
                  'Share "$part" gently with your caregiver so they can support you warmly today.',
              elderActionRoute: '/dashboard/station-help',
              elderActionLabelSi: 'සහය ලබා ගන්න',
              elderActionLabelEn: 'Ask Caregiver',
            ),
          );
          builders[customId]!.addEvidence(part, qId);
        }
      }
    }

    // Add multimodal emotion cue recommendation when facial/voice affect signals distress
    // and no reason-based rule already covers it.
    final String faceEmo =
        (summary['dominantFaceEmotion']?.toString() ?? '').toLowerCase();
    final String voiceEmo =
        (summary['voiceEmotion']?.toString() ?? '').toLowerCase();
    final double lonelinessRisk =
        (summary['lonelinessRisk'] as num?)?.toDouble() ?? 0.0;

    if ((faceEmo.contains('sad') || voiceEmo.contains('sad')) &&
        !builders.containsKey('feeling_sad')) {
      builders['feeling_sad'] = _MutableRecBuilder(
        id: 'feeling_sad',
        priority: RecommendationPriority.high,
        iconKey: 'music',
        categorySi: 'මුහුණේ / හඬේ හැඟීම් නිරීක්ෂණය',
        categoryEn: 'Detected Sad Affect',
        titleSi: 'සන්සුන් සංගීතය හා සිත සනසන කතාබහ',
        titleEn: 'Comforting Music & Warm Emotional Check-In',
        actionSi:
            'මුහුණේ හෝ හඬේ දුක්බර බවක් හඳුනාගෙන ඇති බැවින් ආදරයෙන් කතාබහ කර සන්සුන් ගීත ශ්‍රවණයට යොමු කරන්න.',
        actionEn:
            'Facial or voice cues indicated sadness; offer a warm personal check-in and soothing familiar music.',
        elderTitleSi: 'සිත සනසන මිහිරි සංගීතයට සවන් දෙන්න',
        elderTitleEn: 'Relax With Comforting Music Today',
        elderActionSi:
            'ඔබ කැමති මිහිරි සිංහල ගීතයකට හෝ බටනලා වාදනයකට සවන් දී සිත සැහැල්ලු කර ගන්න.',
        elderActionEn:
            'Listen to calming favorite melodies in the Music Lounge to gently lift your spirits.',
        elderActionRoute: '/dashboard/elder-music',
        elderActionLabelSi: 'සංගීතයට සවන් දෙන්න',
        elderActionLabelEn: 'Open Music Lounge',
      );
    }

    if ((faceEmo.contains('fear') ||
            faceEmo.contains('anxious') ||
            voiceEmo.contains('fear') ||
            voiceEmo.contains('anxious')) &&
        !builders.containsKey('anxious')) {
      builders['anxious'] = _MutableRecBuilder(
        id: 'anxious',
        priority: RecommendationPriority.high,
        iconKey: 'calm',
        categorySi: 'මුහුණේ / හඬේ බිය හෝ කලබල ගතිය',
        categoryEn: 'Detected Anxious / Fear Affect',
        titleSi: 'සිත සන්සුන් කිරීමේ මඟපෙන්වීම හා පිරිත් ශ්‍රවණය',
        titleEn: 'Calming Reassurance & Soothing Audio',
        actionSi:
            'මුහුණේ හෝ හඬේ කලබල ගතියක් හඳුනාගත් බැවින් නිහඬ පරිසරයක සෙමින් කතා කරමින් සිත සන්සුන් කරන්න.',
        actionEn:
            'Anxious facial or vocal cues were observed; provide calm verbal reassurance in a quiet setting.',
        elderTitleSi: 'පිරිත් / ස්වභාවික ශබ්ද අසා සිත සන්සුන් කරගන්න',
        elderTitleEn: 'Enjoy Calm Breathing & Soothing Pirith Audio',
        elderActionSi:
            'නිහඬව හිඳ ගැඹුරින් සෙමින් හුස්ම ගෙන පිරිත් හෝ ස්වභාවික ශබ්ද ශ්‍රවණය කරන්න.',
        elderActionEn:
            'Take slow deep breaths and relax with calming Pirith or Nature Stream audio.',
        elderActionRoute: '/dashboard/elder-music',
        elderActionLabelSi: 'සන්සුන් හඬ අසන්න',
        elderActionLabelEn: 'Listen Now',
      );
    }

    if (builders.isEmpty && lonelinessRisk >= 65.0) {
      builders['high_risk_checkin'] = _MutableRecBuilder(
        id: 'high_risk_checkin',
        priority: RecommendationPriority.high,
        iconKey: 'companion',
        categorySi: 'ඉහළ අවදානම් අවධානය',
        categoryEn: 'High Loneliness Risk Check-In',
        titleSi: 'පෞද්ගලික භාරකරු හමුව හා පවුලේ ඇමතුම',
        titleEn: 'Priority Caregiver Check-In & Family Contact',
        actionSi:
            'අවදානම් මට්ටම ඉහළ බැවින් අදම 1-on-1 කතාබහක් පවත්වා පවුලේ අය සමඟ සම්බන්ධ කරන්න.',
        actionEn:
            'Elevated risk score detected; conduct a 1-on-1 check-in today and connect with family.',
        elderTitleSi: 'පවුලේ අයට හෝ භාරකරුට කතා කරන්න',
        elderTitleEn: 'Connect With Your Caregiver or Family Today',
        elderActionSi:
            'ඔබේ භාරකරු සමඟ හෝ දරුවන් සමඟ කෙටි සුහද කතාබහක යෙදෙන්න.',
        elderActionEn:
            'Have a friendly 10-minute chat with your caregiver or call your loved ones today.',
        elderActionRoute: '/dashboard/station-help',
        elderActionLabelSi: 'ඇමතුම් හා සහය',
        elderActionLabelEn: 'Open Help & Calls',
      );
    }

    final recs = builders.values.map((b) => b.build()).toList()
      ..sort((a, b) => a.priorityRank.compareTo(b.priorityRank));
    return recs;
  }

  /// Loads completed `(summaryKey::recId)` keys saved by caregivers.
  static Future<Set<String>> loadCompletedKeys() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_completedPrefsKey);
      if (raw == null || raw.isEmpty) return <String>{};
      final list = jsonDecode(raw) as List?;
      if (list == null) return <String>{};
      return list.map((e) => e.toString()).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  /// Loads per-activity start/finish logs and merges any legacy completed keys.
  static Future<Map<String, RecommendationActivityLog>> loadActivityLogs() async {
    final Map<String, RecommendationActivityLog> result = {};
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawLogs = prefs.getString(_activityLogsPrefsKey);
      if (rawLogs != null && rawLogs.isNotEmpty) {
        final decoded = jsonDecode(rawLogs);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              result[k.toString()] = RecommendationActivityLog.fromJson(
                Map<String, dynamic>.from(v),
              );
            }
          });
        }
      }
      final legacyDone = await loadCompletedKeys();
      for (final key in legacyDone) {
        final existing = result[key];
        if (existing == null) {
          result[key] = const RecommendationActivityLog(isCompletedFlag: true);
        } else if (!existing.isCompleted) {
          result[key] = RecommendationActivityLog(
            startedAt: existing.startedAt,
            completedAt: existing.completedAt,
            isCompletedFlag: true,
          );
        }
      }
    } catch (_) {}
    activityLogsNotifier.value = Map<String, RecommendationActivityLog>.unmodifiable(result);
    return result;
  }

  static Future<void> _saveActivityLogs(
    Map<String, RecommendationActivityLog> logs,
  ) async {
    activityLogsNotifier.value =
        Map<String, RecommendationActivityLog>.unmodifiable(logs);
    try {
      final prefs = await SharedPreferences.getInstance();
      final encodedMap = logs.map((k, v) => MapEntry(k, v.toJson()));
      await prefs.setString(_activityLogsPrefsKey, jsonEncode(encodedMap));
      final doneKeys = logs.entries
          .where((e) => e.value.isCompleted)
          .map((e) => e.key)
          .toList();
      await prefs.setString(_completedPrefsKey, jsonEncode(doneKeys));
    } catch (_) {}
  }

  /// Records the start time when the elder begins a recommended activity.
  static Future<Map<String, RecommendationActivityLog>> startActivity(
    String compositeKey, {
    DateTime? at,
  }) async {
    final logs = Map<String, RecommendationActivityLog>.from(
      await loadActivityLogs(),
    );
    final now = at ?? DateTime.now();
    final existing = logs[compositeKey];
    logs[compositeKey] = RecommendationActivityLog(
      startedAt: existing?.startedAt ?? now,
      completedAt: null,
      isCompletedFlag: false,
    );
    await _saveActivityLogs(logs);
    return logs;
  }

  /// Records the completion time when the elder finishes an activity.
  static Future<Map<String, RecommendationActivityLog>> finishActivity(
    String compositeKey, {
    DateTime? at,
  }) async {
    final logs = Map<String, RecommendationActivityLog>.from(
      await loadActivityLogs(),
    );
    final now = at ?? DateTime.now();
    final existing = logs[compositeKey];
    logs[compositeKey] = RecommendationActivityLog(
      startedAt: existing?.startedAt ?? now,
      completedAt: now,
      isCompletedFlag: true,
    );
    await _saveActivityLogs(logs);
    return logs;
  }

  /// Toggles and persists completion of a recommendation item while keeping
  /// any recorded start/finish timestamps intact when marked complete.
  static Future<Set<String>> toggleCompletedKey(String compositeKey) async {
    final logs = Map<String, RecommendationActivityLog>.from(
      await loadActivityLogs(),
    );
    final existing = logs[compositeKey];
    if (existing != null && existing.isCompleted) {
      if (existing.startedAt != null) {
        logs[compositeKey] = RecommendationActivityLog(
          startedAt: existing.startedAt,
          completedAt: null,
          isCompletedFlag: false,
        );
      } else {
        logs.remove(compositeKey);
      }
    } else {
      final now = DateTime.now();
      logs[compositeKey] = RecommendationActivityLog(
        startedAt: existing?.startedAt ?? now,
        completedAt: existing?.completedAt ?? now,
        isCompletedFlag: true,
      );
    }
    await _saveActivityLogs(logs);
    return logs.entries
        .where((e) => e.value.isCompleted)
        .map((e) => e.key)
        .toSet();
  }

  /// Formats a logged timestamp as `'පෙ.ව. 10:35'` / `'10:35 AM'`.
  static String formatActivityTime(DateTime dt, bool isSinhala) {
    final int h24 = dt.hour;
    final int h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    final String mm = dt.minute.toString().padLeft(2, '0');
    if (isSinhala) {
      final String period = h24 >= 12 ? 'ප.ව.' : 'පෙ.ව.';
      return '$period $h12:$mm';
    }
    final String ampm = h24 >= 12 ? 'PM' : 'AM';
    return '$h12:$mm $ampm';
  }

  /// Formats the elapsed duration between start and finish times.
  static String formatActivityDuration(
    DateTime start,
    DateTime end,
    bool isSinhala,
  ) {
    final diff = end.difference(start);
    final mins = diff.inMinutes;
    if (mins < 1) {
      final secs = diff.inSeconds < 1 ? 1 : diff.inSeconds;
      return isSinhala ? 'තත්පර $secs' : '${secs}s';
    }
    if (mins < 60) {
      return isSinhala ? 'විනාඩි $mins' : '$mins min';
    }
    final hrs = mins ~/ 60;
    final rem = mins % 60;
    if (rem == 0) {
      return isSinhala ? 'පැය $hrs' : '${hrs}h';
    }
    return isSinhala ? 'පැය $hrs විනාඩි $rem' : '${hrs}h ${rem}m';
  }

  /// Computes today's recommended "complete before" deadline for a
  /// recommendation, anchored to [assessmentTime] (or today's clock) and
  /// staggered by [slotIndex] so the elder gets a calm, realistic schedule.
  static DateTime computeTodayDeadline(
    CaregiverReasonRecommendation rec,
    DateTime assessmentTime, {
    int slotIndex = 0,
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();
    final bool sameDay = assessmentTime.year == now.year &&
        assessmentTime.month == now.month &&
        assessmentTime.day == now.day;
    final DateTime anchor = sameDay
        ? assessmentTime
        : DateTime(now.year, now.month, now.day, 8, 30);

    final int delayMinutes;
    switch (rec.priority) {
      case RecommendationPriority.urgent:
        delayMinutes = 30 + (slotIndex * 15);
        break;
      case RecommendationPriority.high:
        delayMinutes = 60 + (slotIndex * 30);
        break;
      case RecommendationPriority.moderate:
        delayMinutes = 120 + (slotIndex * 30);
        break;
      case RecommendationPriority.supportive:
        delayMinutes = 180 + (slotIndex * 30);
        break;
    }

    DateTime raw = anchor.add(Duration(minutes: delayMinutes));
    // Round up cleanly to nearest 15 minutes for elder readability.
    final int rem = raw.minute % 15;
    if (rem != 0) {
      raw = raw.add(Duration(minutes: 15 - rem));
    }
    raw = DateTime(raw.year, raw.month, raw.day, raw.hour, raw.minute);

    // Keep today's activity deadlines within waking hours (by 9:00 PM).
    final DateTime bedtimeCap = DateTime(now.year, now.month, now.day, 21, 0);
    if (raw.isAfter(bedtimeCap)) {
      return bedtimeCap;
    }
    return raw;
  }

  /// Formats a deadline like `'අද පෙ.ව. 9:45 ට පෙර'` or `'Before 9:45 AM today'`.
  static String formatTodayDeadline(DateTime deadline, bool isSinhala) {
    final int h24 = deadline.hour;
    final int h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    final String mm = deadline.minute.toString().padLeft(2, '0');
    if (isSinhala) {
      final String period = h24 >= 12 ? 'ප.ව.' : 'පෙ.ව.';
      return 'අද $period $h12:$mm ට පෙර';
    }
    final String ampm = h24 >= 12 ? 'PM' : 'AM';
    return 'Before $h12:$mm $ampm today';
  }

  /// Returns friendly remaining-time or overdue cue for today's schedule.
  static String deadlineStatusCue(
    DateTime deadline,
    bool isSinhala, {
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? DateTime.now();
    final diff = deadline.difference(now);
    if (diff.isNegative) {
      return isSinhala ? 'හැකි ඉක්මනින් අදම කරන්න' : 'Do as soon as possible today';
    }
    final int mins = diff.inMinutes;
    if (mins < 60) {
      final displayMins = mins < 1 ? 1 : mins;
      return isSinhala
          ? 'තව විනාඩි $displayMins ක් ඇත'
          : '$displayMins mins remaining';
    }
    final int hrs = mins ~/ 60;
    final int remMins = mins % 60;
    if (remMins == 0) {
      return isSinhala ? 'තව පැය $hrs ක් ඇත' : '$hrs hr remaining';
    }
    return isSinhala
        ? 'තව පැය $hrs විනාඩි $remMins ක් ඇත'
        : '${hrs}h ${remMins}m remaining';
  }
}

class _MutableRecBuilder {
  final String id;
  final RecommendationPriority priority;
  final String iconKey;
  final String categorySi;
  final String categoryEn;
  final String titleSi;
  final String titleEn;
  final String actionSi;
  final String actionEn;
  final String elderTitleSi;
  final String elderTitleEn;
  final String elderActionSi;
  final String elderActionEn;
  final String? elderActionRoute;
  final String? elderActionLabelSi;
  final String? elderActionLabelEn;
  final List<String> _reasons = [];
  final Set<int> _qIds = {};

  _MutableRecBuilder({
    required this.id,
    required this.priority,
    required this.iconKey,
    required this.categorySi,
    required this.categoryEn,
    required this.titleSi,
    required this.titleEn,
    required this.actionSi,
    required this.actionEn,
    required this.elderTitleSi,
    required this.elderTitleEn,
    required this.elderActionSi,
    required this.elderActionEn,
    this.elderActionRoute,
    this.elderActionLabelSi,
    this.elderActionLabelEn,
  });

  void addEvidence(String reason, int qId) {
    if (!_reasons.contains(reason)) {
      _reasons.add(reason);
    }
    if (qId > 0) {
      _qIds.add(qId);
    }
  }

  CaregiverReasonRecommendation build() {
    final sortedQs = _qIds.toList()..sort();
    return CaregiverReasonRecommendation(
      id: id,
      priority: priority,
      iconKey: iconKey,
      categorySi: categorySi,
      categoryEn: categoryEn,
      titleSi: titleSi,
      titleEn: titleEn,
      actionSi: actionSi,
      actionEn: actionEn,
      elderTitleSi: elderTitleSi,
      elderTitleEn: elderTitleEn,
      elderActionSi: elderActionSi,
      elderActionEn: elderActionEn,
      elderActionRoute: elderActionRoute,
      elderActionLabelSi: elderActionLabelSi,
      elderActionLabelEn: elderActionLabelEn,
      matchedReasons: List.unmodifiable(_reasons),
      questionIds: List.unmodifiable(sortedQs),
    );
  }
}
