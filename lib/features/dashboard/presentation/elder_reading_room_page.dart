import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../assessment/application/social_audit_service.dart';
import '../../auth/application/auth_controller.dart';

enum _ReadingLoungeTab { books, newspaper }

enum _BookGenre {
  religious,
  literature,
  politicsHistory,
  wellnessNature,
}

class _ElderBook {
  final String id;
  final _BookGenre genre;
  final String categorySi;
  final String categoryEn;
  final String titleSi;
  final String titleEn;
  final String authorSi;
  final String authorEn;
  final String readTimeSi;
  final String readTimeEn;
  final String summarySi;
  final String summaryEn;
  final String emoji;
  final List<Color> coverGradient;
  final List<String> pagesSi;
  final List<String> pagesEn;

  const _ElderBook({
    required this.id,
    required this.genre,
    required this.categorySi,
    required this.categoryEn,
    required this.titleSi,
    required this.titleEn,
    required this.authorSi,
    required this.authorEn,
    required this.readTimeSi,
    required this.readTimeEn,
    required this.summarySi,
    required this.summaryEn,
    required this.emoji,
    required this.coverGradient,
    required this.pagesSi,
    required this.pagesEn,
  });
}

class _NewspaperArticle {
  final String id;
  final String sectionSi;
  final String sectionEn;
  final String headlineSi;
  final String headlineEn;
  final String bodySi;
  final String bodyEn;
  final IconData icon;
  final Color accent;
  final Color bgTint;

  const _NewspaperArticle({
    required this.id,
    required this.sectionSi,
    required this.sectionEn,
    required this.headlineSi,
    required this.headlineEn,
    required this.bodySi,
    required this.bodyEn,
    required this.icon,
    required this.accent,
    required this.bgTint,
  });
}

class ElderReadingRoomPage extends ConsumerStatefulWidget {
  const ElderReadingRoomPage({super.key});

  @override
  ConsumerState<ElderReadingRoomPage> createState() =>
      _ElderReadingRoomPageState();
}

class _ElderReadingRoomPageState extends ConsumerState<ElderReadingRoomPage> {
  _ReadingLoungeTab _activeTab = _ReadingLoungeTab.books;
  String _selectedCategoryKey = 'all';
  _ElderBook? _openBook;
  int _openPageIndex = 0;
  double _readerFontSize = 18.0;
  Set<String> _bookmarkedIds = <String>{};
  Timer? _telemetryTimer;

  // Nullable fields for safe Flutter Web Hot Reload across active State instances.
  Set<String>? _completedBookIds;
  List<_ElderBook>? _discoveredBooks;
  List<_NewspaperArticle>? _liveNewsArticles;
  TextEditingController? _discoverSearchController;
  bool? _isLoadingFreshBooks;
  bool? _isLoadingFreshNews;
  Map<String, List<String>>? _extraPagesSiByBookId;
  Map<String, List<String>>? _extraPagesEnByBookId;
  bool? _isLoadingMoreBookPages;
  String? _discoverStatusNote;
  bool _isSpeaking = false;
  bool _showRiddleAnswer = false;
  String? _readingArticleId;

  Set<String> get _safeCompletedIds => _completedBookIds ?? const <String>{};
  List<_ElderBook> get _safeDiscoveredBooks =>
      _discoveredBooks ?? const <_ElderBook>[];
  List<_NewspaperArticle> get _safeLiveNews =>
      _liveNewsArticles ?? const <_NewspaperArticle>[];
  bool get _safeLoadingBooks => _isLoadingFreshBooks ?? false;
  bool get _safeLoadingNews => _isLoadingFreshNews ?? false;
  bool get _safeLoadingMorePages => _isLoadingMoreBookPages ?? false;
  Map<String, List<String>> get _safeExtraPagesSi =>
      _extraPagesSiByBookId ?? const <String, List<String>>{};
  Map<String, List<String>> get _safeExtraPagesEn =>
      _extraPagesEnByBookId ?? const <String, List<String>>{};
  TextEditingController get _safeSearchController =>
      _discoverSearchController ??= TextEditingController();

  // =========================================================================
  // 12 COMPLETE MULTI-CHAPTER BOOKS ORGANIZED BY 4 DISTINCT GENRE SHELVES
  // =========================================================================
  static const List<_ElderBook> _libraryBooks = [
    // -----------------------------------------------------------------------
    // GENRE 1: ආගමික හා ධර්ම පොත් (RELIGIOUS & DHARMA BOOKS)
    // -----------------------------------------------------------------------
    _ElderBook(
      id: 'wannupatha_jataka',
      genre: _BookGenre.religious,
      categorySi: 'ආගමික හා ධර්ම පොත්',
      categoryEn: 'Religious & Dharma',
      titleSi: 'වණ්ණුපථ ජාතකය (සම්පූර්ණ කතාව)',
      titleEn: 'The Desert Caravan (Full Jataka Tale)',
      authorSi: 'පන්සිය පනස් ජාතක පොත',
      authorEn: 'Classic Jataka Collection',
      readTimeSi: 'පිටු 6 • විනාඩි 6',
      readTimeEn: '6 pages • 6 min read',
      summarySi:
          'ඉවසීම, වීර්යය සහ ධෛර්යය තුළින් ජීවිතයේ අභියෝග ජයගන්නා ආකාරය කියාදෙන සම්පූර්ණ ජාතක කතා වස්තුව.',
      summaryEn:
          'A complete multi-chapter Jataka tale of courage, steady perseverance, and teamwork across the desert.',
      emoji: '🪷',
      coverGradient: [Color(0xFFB45309), Color(0xFFD97706)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — සැවැත් නුවරින් ඇරඹි මහා වෙළඳ ගමන\n\nපෙර කල සැවැත් නුවර කඩිසර වූත්, දුර දක්නා නුවණින් යුක්ත වූත් සාත්තු නායකයෙක් විසුවේය. ඔහු දිනක් විවිධ වටිනා භාණ්ඩ රැගෙන ඈත දේශයකට වෙළඳාමේ යාමට සූදානම් විය. ගැල් පන්සියයක් පුරවා බඩු පටවාගත් ඔහු, ඒ සමඟම විශ්වාසවන්ත අතවැසියන් හා මඟ පෙන්වන නියාමකයෙකු ද පිරිසට එක් කරගත්තේය.\n\nඔවුන්ට තරණය කිරීමට සිදු වූයේ ජලය හා ගස්වැල් නොමැති දිගු වැලි කතරකි. දහවල් කාලයේ හිරු රැස් පතිත වූ විට වැලි තලාව කම්මලක රත් වූ යකඩ කබලක් මෙන් ගිනියම් වන බව සාත්තු නායකයා දැන සිටියේය. එබැවින් දවල් කාලයේ ගැල් නවතා සෙවණ සාදා විවේක ගැනීමටත්, රාත්‍රී සිසිලසේ තරු එළියෙන් ගමන් කිරීමටත් ඔහු පිරිසට උපදෙස් දුන්නේය.\n\nගමන පිටත් වීමට පෙර ගොනුන්ට ප්‍රමාණවත් තණ හා පිරිසට දර, ජලය, සහල් සහ පරිප්පු ආදිය ගැල්වල සුරක්ෂිතව අසුරා ගත්හ. සියල්ලෝම සමගියෙන් හා ප්‍රීතියෙන් ගමන ආරම්භ කළහ.',
        'දෙවන පරිච්ඡේදය — තරු එළියෙන් මඟ සොයා ගිය රාත්‍රී ගමන\n\nසෑම දිනකම හිරු අවරට යද්දී පිරිස රාත්‍රී ආහාර පිස අනුභව කර, ගැල් රෝදවලට තෙල් දමා සූදානම් වෙති. අහසේ තරු මෝදු වන විට නියාමකයා ඉදිරි ගැලේ වාඩි වී උතුරු තරුව හා නැකැත් තරු බලා නිවැරදි දිශාව කියයි.\n\n“දකුණු පසට ටිකක් හැරෙමු, වැලි කන්ද මඟ හැර යමු!” යැයි නියාමකයා හඬ නගන විට පිටුපසින් එන ගැල් පන්සියයම එක පෙළට සෙමින් හැරෙයි. සීතල කතර සුළඟ මැද ගොනුන්ගේ ගෙජ්ජි හඬ රාත්‍රී නිහඬතාව අතරින් මිහිරි සංගීතයක් සේ ඇසුණි.\n\nඋදෑසන අරුණලු නැඟෙන විට ගැල් සියල්ල වෘත්තාකාරව නවතා, මැද කූඩාරම් ගසා, ගොනුන්ට තණ හා වතුර දී සවස් වන තුරු විවේක ගත්හ. මේ ආකාරයෙන් සති ගණනාවක් තිස්සේ ඔවුහු කතරේ වැඩි කොටසක් සාර්ථකව තරණය කළහ.',
        'තෙවන පරිච්ඡේදය — මඟ වැරදී උදෑසන ඇති වූ මහා කලබලය\n\nකතරෙන් එගොඩ වීමට ඉතිරිව තිබුණේ තවත් එක් රාත්‍රියක් පමණි. “අද රෑ ගමන් කළොත් හෙට උදෑසන අපිට ගම්මානය පෙනේවි” යැයි සියලු දෙනා සතුටින් සිටියහ. එබැවින් ඉතිරිව තිබූ දර හා ජලයෙන් වැඩි කොටසක් එදා රාත්‍රී ආහාරය සඳහා පාවිච්චි කළහ.\n\nඑදා රාත්‍රියේ නියාමකයා ඉතා වෙහෙසට පත්ව සිටි බැවින් ගැල පදවන අතරතුර ඔහුට නොදැනීම නින්ද ගියේය. රෑ මැදියමේදී මඟ පෙන්වීමක් නොමැති ගොන්නු පුරුද්දට මෙන් වටයක් කැරකී ආපසු පෙර ආ මඟ දිගේම පැමිණියහ.\n\nපසුදා උදෑසන හිරු නැඟී එන විට අවදි වූ පිරිස වටපිට බැලූහ. ඔවුන්ගේ දෑස් අදහාගත නොහැකි විය! “අනේ අපි ඊයේ දවල් නැවතී සිටි තැනටම ආපසු ඇවිත් නේද!” කියා ඔවුහු කෑගැසූහ. දැන් ඔවුන් ළඟ බීමට වතුර බිඳක්වත් ඉතිරිව නොතිබුණි.',
        'සිව්වන පරිච්ඡේදය — බලාපොරොත්තුව දැල්වූ කුස තණ පඳුර\n\nසියලු දෙනා අධෛර්යමත්ව ගැල් ලිහා දමා, “දැන් අපි කතරේම මිය යනු ඇත” කියමින් සෙවණ යට වැතිර ගත්හ. කුඩා දරුවන් හා සතුන් පිපාසයෙන් කෙඳිරි ගාන්නට විය. එහෙත් සාත්තු නායකයා කිසිසේත්ම බලාපොරොත්තු අත් නොහැරියේය.\n\n“මාත් මොවුන් මෙන් වැතිර සිටියොත් සියලු දෙනාම විනාශ වෙයි” යැයි සිතූ ඔහු, උදෑසන වැලි රත් වීමට පෙර කඳවුර වටා ඇවිද පරීක්ෂා කළේය. ඈතින් වැලි ගොඩැල්ලක් අසල තිබූ කුඩා කොළ පැහැති කුස තණ පඳුරක් ඔහුගේ ඇස ගැටුණි.\n\nඔහු වහාම තරුණ අතවැසියන් කැඳවා, “මේ වියළි වැලි කතරේ තණ පඳුරක් මෙතරම් සරුවට වැඩෙන්නට නම්, මෙතැන පොළොව යට අනිවාර්යයෙන්ම ජල උල්පතක් තිබිය යුතුය! වහාම උදලු ගෙන එන්න” යැයි ධෛර්යය දුන්නේය.',
        'පස්වන පරිච්ඡේදය — ගල් තලාවට එරෙහි අසමසම වීර්යය\n\nතරුණයෝ මහත් බලාපොරොත්තුවෙන් වැලි හා මැටි තට්ටු හාරන්නට පටන් ගත්හ. රියන් හැටක් පමණ ගැඹුරට කැණීමේදී එකවරම ටං ටං හඬින් උදලු තල දැඩි ගල් තලාවක වැදුණි. පිරිසගේ බලාපොරොත්තු සුන් වී උදලු බිම දමා ඉවතට ගියහ.\n\nඑහෙත් සාත්තු නායකයා කලබල නොවී වළට බැස, තම කන ඒ දැඩි ගල මත තබා සාවධානව ඇහුම්කන් දුන්නේය. ගලට යටින් සියුම්ව ගලා යන සිසිල් දිය පහරක හඬ ඔහුට පැහැදිලිව ඇසුණි! ඔහු තම ප්‍රධාන තරුණ අතවැසියා අමතා මෙසේ කීය:\n\n“පුතේ, මේ ගල යට මහා ජල දහරක් තිබේ. ඔබත් අන් අය මෙන් පසුබැස්සොත් අපි සියල්ලෝම නැසෙමු. ධෛර්යය ගෙන මේ කුළු ගෙඩියෙන් ගල මැදට පහර දෙන්න!” ඒ වදන් ඇසූ තරුණයා සියලු ශක්තිය එක්කර එක දිගට ගලට පහර දෙන්නට විය.',
        'හයවන පරිච්ඡේදය — සිසිල් දිය දහර හා උතුම් ධර්ම පණිවිඩය\n\nතරුණයාගේ නොපසුබට වීර්යය ඉදිරියේ අවසානයේදී මහ හඬක් නගමින් ගල් තලාව දෙබෑ වී ගියේය! කැණීම් වළ පතුලෙන් තල් කඳක් තරම් මහත් පිරිසිදු සිසිල් ජල කඳක් උඩට විහිදී ආවේය. වළ ඉක්මනින්ම පිරිසිදු ජලයෙන් පිරී ඉතිරී ගියේය.\n\nමිනිසුන් හා ගොනුන් ඇති තරම් දිය පානය කර, ස්නානය කර, ඉතිරි වූ ගැල් ලෑලි කැබලි වලින් ගිනි මොළවා රසවත් බතක් පිස ආහාර ගත්හ. ඉන්පසු කොඩියක් ඔසවා ජල උල්පත අසල සලකුණක් තබා, තම ගමනාන්තය කරා ගොස් වෙළඳාමෙන් මහත් ලාභ ලබා සතුටින් ආපසු සැවැත් නුවරට පැමිණියහ.\n\nධර්ම පණිවිඩය: ජීවිතයේ කොතරම් දුෂ්කර අවස්ථාවක් පැමිණියත්, ඉවසීමෙන් විමසා බලා නොපසුබට වීර්යයෙන් කටයුතු කරන තැනැත්තාට ජයග්‍රහණය හා සැනසීම නියතවම හිමිවේ.',
      ],
      pagesEn: [
        'Chapter 1 — The Desert Journey Begins\n\nIn ancient Savatthi lived a wise and compassionate caravan leader who set out with five hundred carts across a vast desert to trade peacefully.',
        'Chapter 2 — Guided by the Stars\n\nBecause daytime sand grew scorching hot, the travelers rested in shaded camps by day and followed bright stars by night.',
        'Chapter 3 — Lost Before Dawn\n\nExhausted on the final night, the navigator dozed off while the oxen circled quietly back to the previous camp. Food and water seemed nearly gone.',
        'Chapter 4 — A Tuft of Hope\n\nWhile others lost heart, the leader inspected the sands calmly and spotted a tuft of fresh green grass — a sure sign of deep water beneath.',
        'Chapter 5 — Breaking Through the Stone\n\nSixty cubits down lay solid rock. Listening closely, one determined youth heard water flowing underneath and struck steadily with patient resolve.',
        'Chapter 6 — Cool Springs & Wisdom\n\nAt last the stone split open, sending cool crystal water bubbling upward. Refreshed and grateful, the caravan completed its journey safely.\n\nWisdom: Steady patience and hopeful effort unlock help even in the hardest moment.',
      ],
    ),
    _ElderBook(
      id: 'saddharmaratnavaliya',
      genre: _BookGenre.religious,
      categorySi: 'ආගමික හා ධර්ම පොත්',
      categoryEn: 'Religious & Dharma',
      titleSi: 'සද්ධර්මරත්නාවලියෙන් සැදැහැ කතා',
      titleEn: 'Tales of Compassion from Saddharmaratnavaliya',
      authorSi: 'ධර්මසේන හිමි (සරල සංස්කරණය)',
      authorEn: 'Ven. Dharmasena Thera (Adapted)',
      readTimeSi: 'පිටු 6 • විනාඩි 5',
      readTimeEn: '6 pages • 5 min read',
      summarySi:
          'මෛත්‍රිය, දානය හා කරුණාව පිළිබඳ හදවත නිවන සිංහල සම්භාව්‍ය බෞද්ධ කතා මාලාව.',
      summaryEn:
          'Classical Sinhala Buddhist stories highlighting kindness, generosity, and peaceful awareness.',
      emoji: '🙏',
      coverGradient: [Color(0xFF9333EA), Color(0xFF7C3AED)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — සරල බසින් ගැඹුරු දහම (සද්ධර්මරත්නාවලියේ ඇරඹුම)\n\nදඹදෙණි යුගයේ වැඩ විසූ ධර්මසේන මහා තෙරුන් වහන්සේ විසින් රචිත සද්ධර්මරත්නාවලිය සිංහල සාහිත්‍යයේ මිණි පහනක් වැනි කෘතියකි. පාලි ධම්මපදට්ඨකථාවේ එන ගැඹුරු බණ කතා ගමේ පන්සලේ බණ මඩුවේදී අපේ ආච්චිලා සීයලාට හිතට කාවදින ලෙස සරල ගැමි උපමා යොදා උන්වහන්සේ රචනා කළ සේක.\n\n“රුවන් මැලියක් සේ සැදැහැවතුන්ගේ සිත් පහදවන්නෙමි” යන අරමුණින් ලියැවුණු මෙහි, කෙනෙකුගේ ජීවිතය යහමඟට හරවන ආදර්ශමත් චරිත සිය ගණනක් හමුවේ. ඉන් වඩාත්ම හදවතට දැනෙන කතා පෙළක් මේ පරිච්ඡේදවල දිගහැරේ.\n\nමෙහි එන සෑම කතාවකම මූලික හරය නම්, කෙනෙකු උපන් කුලයෙන් හෝ ධනයෙන් නොව, ඔහු තුළ ඇති මෛත්‍රිය, කරුණාව සහ ඉවසීම මගින්ම උතුම් බවට පත්වන බවයි.',
        'දෙවන පරිච්ඡේදය — මට්ටකුණ්ඩලී කුමරුගේ සිත පැහැදීම\n\nසැවැත් නුවර විසූ අදින්නපුබ්බක නම් බමුණා මහා ධනවතෙකු වුවත් ඉතා දැඩි මසුරෙකි. ඔහු කිසිදාක කිසිවෙකුට දන් දුන්නේ නැත. තම එකම පුතු වූ මට්ටකුණ්ඩලීට කනට පැළඳීමට රන් ආභරණයක් තනා දීමට පවා ඔහු ලෝභ වී, රන්කරුවෙකුට කුලී නොදී තමන් විසින්ම මට්ට කළ රන් කුණ්ඩලාභරණ දෙකක් තනා දුන්නේය.\n\nපසුව පුතු දැඩි පාණ්ඩු රෝගයෙන් ගිලන් වූ විට පියා වෛද්‍යවරුන්ට මුදල් වැය කිරීමට මැළි වී බෙහෙත් නොදී තැබීය. රෝගය උත්සන්න වූ විට ගෙදර ඇති ධනය රෝගී පුතු දකීවි යැයි සිතා පුතුව පිටත ආලින්දයේ ඇඳක තැබීය. එදා උදෑසන මහා කරුණාවෙන් ලොව දෙස බැලූ බුදුරජාණන් වහන්සේ මේ අසරණ දරුවා දැක ආලින්දය අසලට වැඩම කර රන්වන් බුදු රැස් විහිදුවා සිටි සේක.\n\nඇඳේ හැරෙන්නටවත් පණ නැතිව සිටි මට්ටකුණ්ඩලී බුදුරජාණන් වහන්සේ දැක අතිශයින් සතුටට පත්ව මෛත්‍රී සිතින් බුදුරුව දෙස බලා සිට මිය ගොස් දෙව්ලොව උපන්නේය. එක් මොහොතක පිරිසිදු ශ්‍රද්ධා සිතුවිල්ලක් පවා කෙතරම් සැනසිල්ලක් ගෙන දෙන්නේද යන්න මේ කතාවෙන් ලොවටම පෙන්වා දුන්නේය.',
        'තෙවන පරිච්ඡේදය — දිළිඳු උපාසිකාවගේ පුංචි මැටි පහන\n\nපෙර සැවැත් නුවර කොසොල් මහ රජතුමා බුදුරජාණන් වහන්සේ ප්‍රමුඛ මහා සංඝරත්නයට මහත් ශ්‍රද්ධාවෙන් රාත්‍රී පහන් පූජාවක් පැවැත්වීය. මුළු නුවරම රන් පහන්, රිදී පහන් හා සුවඳ තෙල් වලින් ආලෝකමත් වී තිබුණි. මිනිස්සු “අපේ රජතුමාගේ පූජාව තරම් උතුම් පූජාවක් කාටවත් කළ නොහැක” යැයි කතා වූහ.\n\nඑදිනම රාජ මාලිගය අසල කුලී වැඩ කරමින් ජීවත් වූ දිළිඳු මැහැල්ලක්ද බුදුන් වහන්සේට පහනක් දැල්වීමට මහත් ආසාවක් ඇති කරගත්තාය. ඇයට එදා ලැබුණු සුළු කාසියෙන් හදිසියේ සොයාගත් පුංචි මැටි පහනකට තෙල් ස්වල්පයක් දමා, තම ඇඳිවතේ නූල් කැබැල්ලකින් තිරයක් අඹරා, බුදු කුටිය ඉදිරිපිට කොනක පහන දල්වා වැඳ නමස්කාර කළාය.\n\nපසුදා උදෑසන සියලු රාජකීය රන් පහන් නිවී ගියද, ඒ දිළිඳු උපාසිකාවගේ පුංචි මැටි පහන පමණක් තවමත් නොසැලී දැල්වෙමින් තිබුණි! ආනන්ද තෙරුන් එය නිවන්නට තැත් කළ විට අතින්වත්, වටාපතින්වත් නිවන්නට බැරි විය. එවිට බුදුරජාණන් වහන්සේ “ආනන්ද, පිරිසිදු සිතකින් පිදූ ඒ උතුම් පහන කිසිවෙකුට නිවිය නොහැකිය” යැයි වදාළ සේක.',
        'සිව්වන පරිච්ඡේදය — සුළු ක්‍රියාවක සැඟවුණු මහා ආනිශංස\n\nබොහෝ දෙනා සිතන්නේ පින් රැස් කිරීමට විශාල මුදල් හෝ අලංකාර උත්සව අවශ්‍ය බවයි. එහෙත් ධර්මසේන හිමියන් සද්ධර්මරත්නාවලියේදී සුන්දර උපමාවකින් පැහැදිලි කරන්නේ, මහ මුහුද හැදෙන්නේ කුඩා දිය බිඳු එකතු වීමෙන් මිස එකවර මහ වැස්සකින් නොවන බවයි.\n\nඅසරණ මඟියෙකුට පිපාසය නිවා ගැනීමට සිසිල් පැන් වීදුරුවක් දීම, වැඩිහිටියෙකුගේ හිත සැනසෙන සේ ආදරයෙන් කතා කිරීම, පාරේ ඇති කටුවක් ඉවත් කිරීම සහ සතෙකුට බත් පිඬක් දීම වැනි පුංචි ක්‍රියා සැබෑම දානයන්ය.\n\n“තණ්හාව අඩු කරගෙන, සිතේ තරහ නැතිව දෙන එක අබ ඇටයක් තරම් දෙයක් වුවත් මහ පොළොව තරම් බර පින් කන්දක් වන්නේය” යන සද්ධර්මරත්නාවලියේ අවවාදය අද අපේ ජීවිතයටද ඉතාම වටිනා පාඩමකි.',
        'පස්වන පරිච්ඡේදය — සීලානුස්සතිය හා වයෝවෘද්ධ සැනසීම\n\nවිශාඛා මහා උපාසිකාව, අනේපිඬු සිටුතුමා වැනි චරිත හරහා සද්ධර්මරත්නාවලිය පෙන්වා දෙන්නේ ජීවිතයේ පසුකාලීන අවධිය කෙතරම් ගෞරවනීය හා ප්‍රීතිමත් විය යුතුද යන්නයි. තමන් අතීතයේ දරුවන් වෙනුවෙන්, පවුල වෙනුවෙන් සහ ගමේ පන්සල වෙනුවෙන් කළ යහපත් ක්‍රියා සිහිපත් කිරීම මහත් සිතේ සතුටකි.\n\nධර්මයෙහි මෙය “චාගානුස්සති” (තමන් කළ දන්දීම් සිහි කිරීම) සහ “සීලානුස්සති” (තමන් රැකි ගුණදහම් සිහි කිරීම) ලෙස උතුම් භාවනා දෙකක් සේ හඳුන්වා ඇත. සිත කලබල වන ඕනෑම මොහොතක තමන් කළ හොඳ වැඩක් මතක් කරගැනීමෙන් සිතට මහත් ආලෝකයක් දැනේ.\n\nදහවල් කාලයේ විවේකීව සිටින විට පැරණි බණ කතාවක් සිහි කරමින් දරුවන්ටත් ඒ ගුණධර්ම කියා දීම පවුලේ සැමට ආශිර්වාදයකි.',
        'හයවන පරිච්ඡේදය — නිතිපතා සිතට ගත යුතු මෛත්‍රී පාඩම\n\nසද්ධර්මරත්නාවලිය අවසානයේ අපට තබා යන සුවඳවත්ම මල් දම නම් මෛත්‍රිය හා අවෛරයයි. අපේ හිත්වල යම් කෙනෙකු කෙරෙහි කුඩා හෝ අමනාපයක් ඇත්නම්, එය දිගින් දිගටම තබාගැනීම හරියට අපිම අපේ අතේ රත් වූ ගිනි අඟුරක් තබාගෙන සිටිනවා වැනිය.\n\nසෑම උදෑසනකම ඇඳෙන් නැඟිටින විටත්, රාත්‍රී නින්දට යාමට පෙරත්, “මම සුවපත් වෙම්වා! මගේ පවුලේ අය සුවපත් වෙත්වා! අසල්වැසියන් හා සියලු සත්ත්වයෝ නිදුක් නිරෝගී වෙත්වා!” යැයි මිනිත්තුවක් මෛත්‍රිය වැඩීම සිතට අපමණ සැනසීම ගෙන දෙයි.\n\nපිරිසිදු සිතක් ඇති තැනැත්තාට වයසට යාම දුකක් නොව, සැහැල්ලු සන්ධ්‍යාවක් මෙන් සුන්දර අත්දැකීමක් බව ධර්මසේන හිමියන්ගේ බසින් අපි නිතර සිහිපත් කරමු.',
      ],
      pagesEn: [
        'Chapter 1 — Timeless Wisdom in Everyday Language\n\nWritten centuries ago in Sri Lanka, the Saddharmaratnavaliya shares deep Buddhist ethics through warm village metaphors.',
        'Chapter 2 — The Healing Power of a Peaceful Thought\n\nEven a single moment of calm trust and gentle goodwill brings immense inner peace during difficult illness.',
        'Chapter 3 — The Humble Clay Lamp\n\nWhile wealthy citizens lit grand lamps, a modest elder offered one tiny clay lamp lit with pure devotion — glowing brightest of all.',
        'Chapter 4 — Kindness Needs No Wealth\n\nOffering water to a neighbor, sharing a gentle smile, and letting go of anger are treasures accessible to everyone.',
        'Chapter 5 — Joyful Reflection in Later Years\n\nRemembering past acts of generosity nurtures contentment and gratitude.',
        'Chapter 6 — Daily Blessing\n\nBegin each morning with a quiet wish for all beings to be safe, calm, and happy.',
      ],
    ),
    _ElderBook(
      id: 'dhammapada_peace',
      genre: _BookGenre.religious,
      categorySi: 'ආගමික හා ධර්ම පොත්',
      categoryEn: 'Religious & Dharma',
      titleSi: 'ධම්මපද ගාථා හා ජීවිත ආලෝකය',
      titleEn: 'Dhammapada Verses for Inner Peace',
      authorSi: 'සරල ධර්ම විවරණය',
      authorEn: 'Mindful Dharma Reader',
      readTimeSi: 'පිටු 6 • විනාඩි 5',
      readTimeEn: '6 pages • 5 min read',
      summarySi:
          'මනෝ පුබ්බංගමා ධම්මා ඇතුළු සිත සන්සුන් කරන ධම්මපද උපදෙස් 6ක් සරල අර්ථ සහිතව.',
      summaryEn:
          'Six soothing chapters exploring classic Dhammapada teachings for calm, forgiving daily living.',
      emoji: '🕯️',
      coverGradient: [Color(0xFF7E22CE), Color(0xFF4F46E5)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — සිත සියල්ලට මුල් වේ (චක්ඛුපාල තෙරුන්ගේ කතාව)\n\n“මනෝ පුබ්බංගමා ධම්මා, මනෝ සෙට්ඨා මනෝමයා — සියලු දේට සිත පෙරටු වේ, සිත ප්‍රධාන වේ.”\n\nධම්මපදයේ පළමු ගාථාව හා බැඳුණු චක්ඛුපාල තෙරුන්ගේ කතාව අපට කියා දෙන්නේ කෙනෙකුගේ බාහිර පෙනුමට වඩා ඔහුගේ අභ්‍යන්තර චේතනාව කෙතරම් උතුම්ද යන්නයි. තම දෙනෙත් අන්ධ වුවද භාවනාව අත් නොහළ චක්ඛුපාල හිමියෝ පිරිසිදු සිතින් සක්මන් කරද්දී කිසිදු නපුරු චේතනාවක් නොමැතිව පෑගුණු කුහුඹුවන් නිසා පවක් සිදු නොවූ බව බුදුරජාණන් වහන්සේ පෙන්වා දුන් සේක.\n\nඑමෙන්ම, “නිතිපතා හොඳ සිතින් කතා කරන හා ක්‍රියා කරන පුද්ගලයා පසුපස සැපය නොවෙනස් සෙවණැල්ල මෙන් එයි” යන ගාථාව අපට සැමවිටම කරුණාවන්ත සිතුවිලි පවත්වා ගැනීමට මඟ පෙන්වයි.',
        'දෙවන පරිච්ඡේදය — වෛරයෙන් වෛරය නොසන්සිඳේ (කාල යක්ෂණියගේ කතාව)\n\n“නහි වේරේන වේරානි සම්මන්තීධ කුදාචනං — අවේරේන ච සම්මන්ති ඒස ධම්මෝ සනන්තනෝ.”\n\nජාති ගණනාවක් තිස්සේ එකිනෙකා කෙරෙහි තරහව හා පළිගැනීමේ චේතනාව තබාගෙන සිටි කාන්තාවන් දෙදෙනෙකු අවසානයේ බුදුරජාණන් වහන්සේ හමුවට පැමිණි කතාව හදවත කම්පා කරවයි. එක් අයෙකුගේ දරුවා බේරා ගැනීමට අනෙකා ඉදිරිපත් වී සමාව ඉල්ලූ විට, ශතවර්ෂ ගණනාවක් පැවති වෛරය එක් කඳුළු බිඳුවකින් සදහටම නිවී ගියේය.\n\nඅපේ ගෙදර දොරේ හෝ ගමේ පවුල් අතර පවා පුංචි අමනාපයක් ඇති වූ විට, “මම පළමුව සමාව දෙමි, කරුණාවෙන් කතා කරමි” කියා පියවරක් ඉදිරියට තබන්නට හැකි නම් එය තරම් මහා විජයග්‍රහණයක් තවත් නැත.',
        'තෙවන පරිච්ඡේදය — සන්තුට්ඨි පරමං ධනං (කෝසිය සිටුතුමා සහ සරල සතුට)\n\n“ආරෝග්‍යා පරමා ලාභා — සන්තුට්ඨි පරමං ධනං — විස්සාසා පරමා ඤාති — නිබ්බාණං පරමං සුඛං.”\n\nදිනක් මසුරු සිටුවරයෙකු කැවුම් පිස කන්නට සිතා දොරවල් වසා තබාගත් නමුත් සිතේ සැනසීමක් නොලැබුණේය. නමුත් මුගලන් මහරහතන් වහන්සේගේ කරුණාවන්ත උපදෙසින් අන් අය සමඟ බෙදා හදාගෙන දන් දුන් විට ඔහුගේ මුහුණේ මල් පිපුණාක් මෙන් සතුටක් ඇති විය.\n\nජීවිතයේ සැබෑ ධනවත්කම මැනෙන්නේ බැංකු පොතේ ඇති මුදල් ප්‍රමාණයෙන් නොව, ලද දෙයින් සතුටු වීමේ ගුණයෙනි. අපේ කෑම වේල, ඉන්නා නිවස, සහ ආදරණීය දරුවන් දෙස කෘතඥතාවයෙන් බලන විට අපි ලොව ධනවත්ම මිනිසුන් බවට පත්වෙමු.',
        'සිව්වන පරිච්ඡේදය — අප්‍රමාදය හා නිරෝගී සම්පත (රෝහිණී කුමරියගේ කතාව)\n\nදිනක් අනුරුද්ධ මහරහතන් වහන්සේගේ සොහොයුරිය වූ රෝහිණී කුමරිය සමේ රෝගයක් නිසා ලැජ්ජාවෙන් නිවසේ සැඟවී සිටියාය. උන්වහන්සේ ඇයට උපදෙස් දුන්නේ තමන්ගේ රන් ආභරණ විකුණා භික්ෂූන් වහන්සේලා උදෙසා දෙමහල් දාන ශාලාවක් කරවා දිනපතා මෛත්‍රී සිතින් උවටැන් කරන ලෙසයි.\n\nඇය කිසිදු කම්මැලිකමක් නොමැතිව, සිනාමුසු මුහුණින් දාන ශාලාව අතුපතු ගා, පැන් කළ තබා, දන් පිළියෙළ කළාය. ඇගේ සිතේ පිරිසිදු සතුටත් ව්‍යායාමයත් නිසා ක්‍රමයෙන් රෝගය සම්පූර්ණයෙන්ම සුව වී ගියේය!\n\nනිරෝගීකම උතුම්ම ලාභය වන්නේ එය සිතේ ප්‍රීතිය සහ කය වෙහෙසා කරන යහපත් ක්‍රියා සමඟ බැඳී ඇති බැවිනි.',
        'පස්වන පරිච්ඡේදය — කළ්‍යාණ මිත්‍ර ඇසුරේ සුවඳ (සඳුන් කොළය හා කුස තණ)\n\nධම්මපදයේ බාල වග්ගයේ හා පණ්ඩිත වග්ගයේ අපූරු උපමාවක් දැක්වේ. කුණු මාළු එතූ කුස තණ කොළය පවා කුණු ගඳ ගසන්නාක් මෙන් අසත්පුරුෂ ඇසුරෙන් සිත නරක් වේ. නමුත් සුවඳ සඳුන් හෝ සමන් මල් එතූ කොළය පවා සුවඳ හමන්නාක් මෙන් ගුණවත් කළ්‍යාණ මිතුරන් ඇසුරු කරන විට අපේ මුළු ජීවිතයම සුවඳවත් වේ.\n\nවිශ්‍රාමික සමයේ හෝ වැඩිහිටි වියේදී පන්සලේ, පුස්තකාලයේ හෝ ගමේ සුහද මිතුරන් සමඟ එකතු වී පැරණි රසකතා බෙදාගැනීම, එකිනෙකාගේ සුවදුක් විමසීම මහත් මානසික ඖෂධයකි.\n\nනිවැරදි මිතුරෙකු යනු හදිසියේ අප වැටෙන්නට යන විට අත දී අල්ලා ගන්නා පහන් කණුවක් බඳුය.',
        'හයවන පරිච්ඡේදය — මේ මොහොතේ සිහියෙන් ජීවත් වීම\n\n“අතීතං නාන්වාගමෙය්‍ය — නප්පටිකංඛේ අනාගතං.”\n\n“ගෙවී ගිය අතීතයේ සිදු වූ දුක් කරදර ගැන නිතර පසුතැවෙන්න එපා. තවමත් නොපැමිණි අනාගතය ගැන අනවශ්‍ය බියක් ඇති කරගන්නත් එපා. මේ මොහොතේ ඔබ ළඟ ඇති සැනසීම විඳින්න!” යන්න බුදුරජාණන් වහන්සේගේ ප්‍රායෝගික අවවාදයයි.\n\nඋදෑසන සෙමින් ගන්නා හුස්ම රැල්ල ගැන සිහියෙන් සිටීමත්, තේ කෝප්පයේ රසය විඳීමත්, ගෙවත්තේ පිපෙන මල දෙස ප්‍රීතියෙන් බැලීමත් යනු සැබෑම සතිපට්ඨාන ජීවිතයකි. සිත සන්සුන් නම් මුළු ලෝකයම සුන්දර උයනකි.',
      ],
      pagesEn: [
        'Chapter 1 — Mind Leads All Experiences\n\nWhen thoughts remain kind and clear, joy follows naturally like a gentle shadow that never departs.',
        'Chapter 2 — Peace Ends Every Conflict\n\nHatred never ceases through anger; patience and compassion dissolve conflict like cool rain.',
        'Chapter 3 — Contentment is True Wealth\n\nAppreciating what is already present fills the heart with lasting ease.',
        'Chapter 4 — Health & Trust\n\nGood health is the greatest gift, trustworthy friends the warmest kin, and inner peace the deepest joy.',
        'Chapter 5 — Uplifting Companions\n\nSpending time with gentle, sincere friends refreshes the spirit.',
        'Chapter 6 — Living in This Calm Moment\n\nLetting go of past regrets allows today to shine peacefully.',
      ],
    ),

    // -----------------------------------------------------------------------
    // GENRE 2: සිංහල සාහිත්‍යය (KUMARATUNGA MUNIDASA & SINHALA LITERATURE)
    // -----------------------------------------------------------------------
    _ElderBook(
      id: 'hath_pana',
      genre: _BookGenre.literature,
      categorySi: 'සිංහල සාහිත්‍යය',
      categoryEn: 'Sinhala Literature',
      titleSi: 'හත් පණ — කුමාරතුංග මුනිදාස',
      titleEn: 'Hath Pana — Kumaratunga Munidasa',
      authorSi: 'කුමාරතුංග මුනිදාස (සම්පූර්ණ රසකතාව)',
      authorEn: 'Kumaratunga Munidasa (Classic Retelling)',
      readTimeSi: 'පිටු 7 • විනාඩි 6',
      readTimeEn: '7 pages • 6 min read',
      summarySi:
          'කුමාරතුංග මුනිදාස ශූරීන්ගේ රසවත්ම ගද්‍ය නිර්මාණය වන කිරිහාමිගේ හාස්‍ය හා උපදේශනාත්මක කතා පුවත.',
      summaryEn:
          'Kumaratunga Munidasa\'s beloved Sri Lankan classic following Kirihami\'s hilarious adventures and wisdom.',
      emoji: '📚',
      coverGradient: [Color(0xFF6D28D9), Color(0xFF9333EA)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — කිරිහාමි හා යහළුවන් හත් දෙනා ගමනට සැරසීම\n\nඑක්තරා පිටිසර ගමක කිරිහාමි නම් අහිංසක, එහෙත් හැම දෙයක් ගැනම ඕනෑවට වඩා කලබල වන ගැමියෙක් විසුවේය. දිනක් ඔහු තම අසල්වැසි යහළුවන් හය දෙනෙකු සමඟ එක්ව අල්ලපු ගමේ පැවැත්වෙන මහ පෙරහැරක් බැලීමට යන්නට කතා කරගත්තේය.\n\nපසුදා උදෑසන කුකුළා හඬලද්දීම සියලු දෙනා සුදු සරොම් හා බැනියම් ඇඳගෙන, මඟදී කෑමට හකුරු හා කැවුම් පාර්සල් ද බැඳගෙන කිරිහාමිගේ මිදුලට රැස් වූහ. “දැන් අපි සියලු දෙනා හත් දෙනෙක් ඉන්නවා නේද? මඟදී එකිනෙකා අත් නොහැර යමු” කියා කිරිහාමි පිරිසට මතක් කළේය.\n\nඔවුන් ගමෙන් පිටත් වී කුඹුරු නියර දිගේත්, කුඩා ඇළ පාරවල් හරහාත් කතාබහ කරමින් සිනාසෙමින් ඉදිරියට ගමන් කළහ.',
        'දෙවන පරිච්ඡේදය — ඇළෙන් එගොඩ වීම සහ අමුතු ගණන් කිරීම\n\nමද දුරක් ගිය පසු ඔවුන්ට පළල් ඇළක් හමු විය. වතුර දණහිස තරම් උස වූ බැවින් සරොම් කැසපට ගසාගෙන සියලු දෙනා එගොඩ වූහ. අනෙක් ඉවුරට ගොඩ වූ සැණින් කිරිහාමිගේ හිතට සැකයක් ඇති විය.\n\n“හිටින්න! කවුරු හරි වතුරට ගහගෙන ගියාද දන්නේ නැහැ. මම ගණන් කරලා බලන්නම්!” කියා ඔහු පිරිස දෙසට ඇඟිල්ල දිගු කර ගණන් කළේය: “එකයි, දෙකයි, තුනයි, හතරයි, පහයි, හයයි... අනේ දෙවියනේ! අපි ආවේ හත් දෙනයි, දැන් ඉන්නේ හය දෙනයි!”\n\nතමන්ව ගණන් කිරීමට අමතක වූ බව නොදත් කිරිහාමි ඔළුවේ අත ගසාගෙන කෑගැසුවේය. අනෙක් මිතුරන්ද කලබල වී තම තමන් ගණන් කළත්, හැමෝටම තමන් අමතක වී “හයයි” කියාම කියැවුණි!',
        'තෙවන පරිච්ඡේදය — නුවණැති මගියා පෑ අපූරු උපාය\n\nහත් දෙනාම ඇළ අසල බිම ඉඳගෙන “අනේ අපේ එක්කෙනෙක් ඇළේ ගිලිලා!” කියමින් දුක් වෙන විට, ඒ මඟින් ගිය නුවණැති මගියෙක් එතැනට පැමිණියේය. “මොකද මේ උදේ පාන්දර හත් දෙනෙක් ඉඳගෙන අඬන්නේ?” කියා ඔහු ඇසුවේය.\n\n“අපි හත් දෙනයි ආවේ, ඇළෙන් එගොඩ වුණාම හය දෙනයි ඉන්නේ!” යැයි කිරිහාමි කීය. මගියා සිනහව තද කරගෙන තමන්ගේ කෝටුව අතට ගෙන, “හොඳයි, මම නැති වුණු කෙනා සොයා දෙන්නම්! සියලු දෙනා පේළියට සිටගෙන තමන්ගේ තොප්පිය හෝ ලේන්සුව බිමින් තියන්න” කීය.\n\nලේන්සු ගණන් කළ විට හතක් තිබුණු බව දැක, මගියා සෙමින් කෝටුවෙන් එකිනෙකාගේ උරහිසට තට්ටු කරමින් “එකයි... හතයි! හත්වැනියා ඔබම තමයි!” කියා පෙන්වූ විට සියලු දෙනා මහ හඬින් සිනාසෙන්නට වූහ.',
        'සිව්වන පරිච්ඡේදය — කිරිහාමි සහ පස්සෙන් ආ හොරා (සෙවණැල්ල)\n\nඑදා සවස පෙරහැර බලා ආපසු එන විට කිරිහාමි මිතුරන්ගෙන් වෙන් වී පාරේ තනිවම ගෙදර එමින් සිටියේය. ඔහුගේ අතේ රසවත් කැවුම් හා අතිරස මල්ලක් තිබුණි. බටහිර අහසේ හිරු බැස යද්දී දිගු කළු සෙවණැල්ලක් ඔහුට පිටුපසින් වැටුණි.\n\nපිටුපස හැරී බැලූ කිරිහාමි තමන්ගේම සෙවණැල්ල දැක බිය විය! “මේ කළු මිනිසා මගේ කැවුම් මල්ල කොල්ල කන්න පස්සෙන් එනවා වගේ!” යැයි සිතා ඔහු වේගයෙන් දිව්වේය. ඔහු දුවන විට සෙවණැල්ලද දිව්වේය! ඔහු නැවතුණු විට එයද නැවතුණි.\n\n“හොඳයි, උඹට කැවුම් ඕනෑ නම් මේක ගනින්!” කියා කිරිහාමි කැවුමක් ගලවා පිටුපසට විසි කළේය. ටික දුරක් යන විට අත් දෙකම සෙවණැල්ලත් සමඟ සෙලවෙනු දැක මල්ලම විසිකර ගෙට දිව ගොස් දොර වසා ගත්තේය.',
        'පස්වන පරිච්ඡේදය — බිරිඳගේ සිනහව සහ සත්‍යය වැටහීම\n\nහති දමමින් ගෙට වැදුණු කිරිහාමි දුටු බිරිඳ “මොකද අනේ මේ මහ දවාලෙත් හොල්මන් දැකලා වගේ?” යැයි ඇසුවාය. “කියන්න එපා! කළු මිනිහෙක් මගදි මාව ලුහුබැඳගෙන ආවා, මම කැවුම් මල්ලත් දීලා යන්තම් බේරුණා” යැයි කිරිහාමි කීය.\n\nබිරිඳ ලන්තෑරුමත් රැගෙන කිරිහාමිව මිදුලට කැඳවා බිත්තිය දෙසට ආලෝකය ඇල්ලුවාය. බිත්තියේ ඇඳුණු කිරිහාමිගේ විශාල සෙවණැල්ල දැක ඔහු ලැජ්ජාවෙන් හා සිනහවෙන් හිස කසන්නට විය.\n\n“ආලෝකය ඉදිරියෙන් එන විට අපේම සෙවණැල්ල පිටුපසින් දිගට වැටෙනවා. බය වෙන්න කලින් ටිකක් හැරී බැලුවා නම් කැවුම් මල්ලත් බේරගන්න තිබුණා!” කියා බිරිඳ සිනාසෙමින් කීවාය.',
        'හයවන පරිච්ඡේදය — ලුණු ගෙන ආ අපූරු ක්‍රමය\n\nතවත් සතියකින් කිරිහාමි පොළට ගොස් ගෙදරට අවශ්‍ය ලුණු කැට සේරු දෙකක් මිලදී ගත්තේය. පාරේ එන විට ඔහුට දිය නාන්නට සිතක් ඇති විය. “ලුණු මල්ල ඉවුරේ තිබ්බොත් කවුරු හරි ගනීවි” කියා සිතූ ඔහු, ලුණු මල්ලත් කරේ තබාගෙනම ගැඹුරු දියට බැස්සේය!\n\nනා අවසන් වී ගොඩට ආ විට ලුණු මල්ල සම්පූර්ණයෙන්ම හිස් වී තිබුණි. “අපොයි මේ වතුරේ හිටපු මාළු මගේ ලුණු ටික කාලා!” කියා කිරිහාමි කෑගැසුවේය. ලුණු වතුරේ දිය වන බව පසුව මිතුරන් පැහැදිලි කළ විට ඔහු හොඳ පාඩමක් ඉගෙන ගත්තේය.',
        'හත්වන පරිච්ඡේදය — කතාවේ සමාප්තිය සහ ජීවිත පාඩම\n\nකාලයත් සමඟ මේ සියලු විහිළු අත්දැකීම් වලින් කිරිහාමි බොහෝ දේ ඉගෙන ගත්තේය. “හදිසි කලබලයට වඩා ටිකක් සිතා බලා වැඩ කිරීම කොතරම් හොඳද!” කියා ඔහු තම දරුවන්ටත් කියා දුන්නේය.\n\nකුමාරතුංග මුනිදාස ශූරීන්ගේ මෙම අමරණීය කතාව පරම්පරා ගණනාවක් පුරා වැඩිහිටියන්ටත් දරුවන්ටත් නිර්මල සිනහව, පිරිසිදු සිංහල භාෂාවේ රසය සහ නුවණින් සිතීමේ වටිනාකම කියා දෙන අපූරු සාහිත්‍ය නිධානයකි.',
      ],
      pagesEn: [
        'Chapter 1 — The Charm of Hath Pana\n\nWritten by renowned Sri Lankan scholar Kumaratunga Munidasa, Hath Pana remains one of Sinhala literature\'s most joyful classics.',
        'Chapter 2 — Kirihami Counts His Companions\n\nTraveling with six friends, Kirihami counted everyone carefully — yet kept forgetting to count himself, insisting one person had vanished!',
        'Chapter 3 — Finding the Missing Seventh\n\nA clever passerby lined them up one by one, solving the mystery amidst joyful laughter.',
        'Chapter 4 — Shadows & Sweets\n\nWalking home with festival cakes, Kirihami mistook his own evening shadow for a curious stranger.',
        'Chapter 5 — Everyday Humor with Wisdom\n\nBehind every playful misunderstanding lies a gentle lesson: pause, reflect calmly, and think things through.',
        'Chapter 6 — Crisp Musical Sinhala Prose\n\nMunidasa\'s short, rhythmic sentences paint vivid village scenes effortlessly.',
        'Chapter 7 — Laughter as Medicine\n\nWarm humor restores youthful energy and stirs fond childhood memories.',
      ],
    ),
    _ElderBook(
      id: 'magul_kema',
      genre: _BookGenre.literature,
      categorySi: 'සිංහල සාහිත්‍යය',
      categoryEn: 'Sinhala Literature',
      titleSi: 'මඟුල් කෑම — කුමාරතුංග මුනිදාස',
      titleEn: 'Magul Kema — Kumaratunga Munidasa',
      authorSi: 'කුමාරතුංග මුනිදාස (සම්පූර්ණ කතා සාරය)',
      authorEn: 'Kumaratunga Munidasa',
      readTimeSi: 'පිටු 6 • විනාඩි 5',
      readTimeEn: '6 pages • 5 min read',
      summarySi:
          'කුමාරතුංග මුනිදාසයන්ගේ අතිශය ජනප්‍රිය "මඟුල් කෑම" පොතේ රසවත් සිදුවීම් සහ භාෂා අලංකාරය.',
      summaryEn:
          'Humorous episodes and classic Sri Lankan village charm from Kumaratunga Munidasa\'s Magul Kema.',
      emoji: '🎊',
      coverGradient: [Color(0xFF7C3AED), Color(0xFFDB2777)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — මංගල ආරාධනාව හා මහත් උජාරුව\n\nඈත පිටිසර ගමක විසූ ගැමි පවුලකට නගරයේ ධනවත් නෑදෑයෙකුගේ ගෙදර පැවැත්වෙන මහ මඟුල් ගෙදරකට ආරාධනා පත්‍රයක් ලැබුණි. ගෙදර ප්‍රධානියා වූ බණ්ඩා මාමාට එදා සිට ඉස්පාසුවක් නැති විය.\n\n“අපි නගරයේ මහත්වරු ඉස්සරහා කිසිම අඩුපාඩුවක් නැතිව පිළිවෙළට ඉන්න ඕනෑ!” කියා ඔහු තම බිරිඳට හා පුතාට උදේ සිට රෑ වන තුරු නාගරික සිරිත් විරිත් ගැන දේශනා කළේය. ගමේ සරල පුරුදු සියල්ල වෙනස් කර අලුත් පන්නයට හැඩගැසීමට ඔවුහු ලොකු උත්සාහයක් ගත්හ.',
        'දෙවන පරිච්ඡේදය — අලුත් ඇඳුම් හා සෙරෙප්පු අකරතැබ්බය\n\nමඟුල් ගෙදර යාම සඳහා අලුත්ම සිල්ක් සරොම්, තද පාට කමිස සහ කිසිදා පැළඳ නොතිබූ තද හම් සෙරෙප්පු ජෝඩු මිලදී ගන්නා ලදී. කකුල් වලට සෙරෙප්පු හුරු නැති නිසා බණ්ඩා මාමා ගෙදර සාලයේම හමුදා සෙබළෙකු මෙන් ඇවිද පුරුදු විය.\n\nගමන පිටත් වන දිනයේ බස් රථයට නගිද්දී අලුත් සෙරෙප්පුව ලිස්සා ගොස් පාරේ අගලකට වැටුණු අතර, මුළු පවුලම කලබල වී මඩ සෝදාගෙන යන්තම් මඟුල් ගෙදරට ළඟා වූහ. ඔවුන්ගේ උජාරු සැලැස්ම මුලදීම සිනහවට ලක් විය.',
        'තෙවන පරිච්ඡේදය — මංගල මේසයේ හැන්දයි ගෑරුප්පුවයි\n\nමඟුල් ගෙදර විශාල ශාලාවේ සුදු රෙදි එලූ මේස මත රසවත් කෑම බීම තබා තිබුණි. එහෙත් සෑම පිඟානක් ළඟම තිබුණේ අතෙන් කෑමට නොව රිදී පැහැති හැඳි සහ ගෑරුප්පුය!\n\n“අත දාන්න එපා, නගරේ මිනිස්සු හිනා වේවි!” කියා බණ්ඩා මාමා හිමින් පුතාට කෙඳිරුවේය. ගෑරුප්පුවෙන් මස් කැබැල්ලකට ඇන කටට ගන්නට යද්දී එය ටොක් හඬින් ලිස්සා එහා පැත්තේ වාඩි වී සිටි නැන්දාගේ මල් බඳුන ඇතුළට වැටුණේය! මේසයේ සිටි සියල්ලෝම හිනාව නවතා ගත නොහැකිව බඩ අල්ලාගෙන සිනාසුණහ.',
        'සිව්වන පරිච්ඡේදය — අයිස්ක්‍රීම් හා උණුසුම් සුප් කෝප්පය\n\nඊළඟට පැමිණි සුප් කෝප්පය උණු බව නොදැන “ඉක්මනින් බොන්න ඕනෑ” කියා කටට ගත් පුතාගේ දිව පිච්චී ඇස් වලින් කඳුළු ගලා ගියේය. “ඇයි දරුවෝ අඬන්නේ?” කියා අල්ලපු අසුනේ සිටි මහත්මයා ඇසූ විට “අනේ අපේ සීයා මතක් වුණා!” කියා බණ්ඩා මාමා බොරුවක් ගොතා ජාමේ බේරා ගත්තේය.\n\nඑහෙත් ඊළඟට ගෙන ආ සීතල අයිස්ක්‍රීම් පිඟාන උණු ඇතැයි සිතා බණ්ඩා මාමා විනාඩි පහක් පුරා කටින් “හූ... හූ...” ගා පිඹින්නට වූ විට මුළු ශාලාවම එකම සිනා සාගරයක් බවට පත් විය!',
        'පස්වන පරිච්ඡේදය — සැබෑ ආචාරශීලී බව පිළිබඳ පාඩම\n\nමඟුල් ගෙදර මහත්මයා සුහද සිනහවකින් බණ්ඩා මාමා ළඟට පැමිණ, “මහත්තයා, කිසිම බරක් නැතිව ඔබට පහසු විදිහට අතෙන්ම බත් ටික අනුභව කරන්න! අපේ ගෙදරදී ඔබ සියල්ලෝම ගෞරවනීය අමුත්තන්” කියා කරුණාවෙන් පැවසුවේය.\n\nඑවිටම බණ්ඩා මාමාට විශාල සැනසීමක් දැනුණි. ඔහු ආදරයෙන් තමන්ට හුරු පුරුදු ආකාරයට බත්, මාළු ඇඹුල් තියල් සහ කිරිබත් රසවිඳිමින් සතුටු විය.',
        'හයවන පරිච්ඡේදය — සරල බවේ සුන්දරත්වය\n\nආපසු ගමට එන ගමනේදී බණ්ඩා මාමා මෙසේ කීවේය: “අපි නොදන්නා දේ බොරුවට රඟපාන්න යනවාට වඩා, අපේ අවංක සරල බව ඇතිව ඉන්න එක කොතරම් ලස්සනද!”\n\nකුමාරතුංග මුනිදාස ශූරීන්ගේ මෙම අපූරු කතාව සිනහවෙන් හදවත පුරවන අතරම, නිහතමානීකම හා අවංකභාවය ජීවිතයට කොතරම් ආලෝකයක් ගෙන දෙන්නේදැයි අපට පෙන්වා දෙයි.',
      ],
      pagesEn: [
        'Chapter 1 — The Wedding Invitation\n\nMagul Kema by Kumaratunga Munidasa captures the warmth, preparation, and comedic innocence of a traditional village feast.',
        'Chapter 2 — Dressing Up with Pride\n\nCarefully ironed shirts and shiny new sandals lead to playful mishaps on the walk over.',
        'Chapter 3 — Etiquette at the Banquet Table\n\nTrying too hard to mimic unfamiliar formal manners creates hilarious moments at the feast.',
        'Chapter 4 — Aromas of Traditional Sweets\n\nMilk rice, kevum, kokis, and ripe bananas fill the celebration hall with festive cheer.',
        'Chapter 5 — Sincerity Over Pretense\n\nTrue dignity rests in honest kindness rather than stiff formality.',
        'Chapter 6 — A Beloved Treasure\n\nGenerations later, Magul Kema still brings instant warmth and laughter.',
      ],
    ),
    _ElderBook(
      id: 'heen_seraya_folktales',
      genre: _BookGenre.literature,
      categorySi: 'සිංහල සාහිත්‍යය',
      categoryEn: 'Sinhala Literature',
      titleSi: 'හීන් සැරය හා ගැමි කතා රසය',
      titleEn: 'Heen Seraya & Village Folktales',
      authorSi: 'හෙළ සාහිත්‍ය එකතුව',
      authorEn: 'Classic Sinhala Anthology',
      readTimeSi: 'පිටු 6 • විනාඩි 5',
      readTimeEn: '6 pages • 5 min read',
      summarySi:
          'කුමාරතුංග මුනිදාසයන්ගේ හීන් සැරය සහ සුන්දර ශ්‍රී ලාංකික ජන සාහිත්‍ය කතා සරලව එක් කළ කෘතියකි.',
      summaryEn:
          'Gentle stories from Heen Seraya and traditional Sinhala folk storytelling full of wit and heart.',
      emoji: '📖',
      coverGradient: [Color(0xFF4338CA), Color(0xFF6D28D9)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — ගඟ අයිනේ සිවලා හා අලියාගේ හමුවීම\n\nවිශාල වනාන්තරයක කෙළවර ගලා බසින නිසල ගංගාවක් අසල මහ හිස උස්සාගත් අලියෙක් හා කුඩා නුවණැති සිවලෙක් ජීවත් වූහ. අලියා තමාගේ ශරීර ශක්තිය ගැන මහත් ආඩම්බරයෙන් පසු වූ අතර කුඩා සතුන්ව සුළු කොට තැකුවේය.\n\nදිනක් අලියා ගස් අතු කඩා දමමින් පාර අවහිර කර සිටියදී, එතැනින් යාමට ආ කුඩා සිවලා “අනේ මිතුර, මට යන්නට පොඩි ඉඩක් දෙන්න” යැයි බැගෑපත්ව ඉල්ලා සිටියේය.\n\nඑහෙත් අලියා කන් පොළවමින් සිනාසී, “උඹ වගේ පුංචි සතෙකුට මගේ පාරෙන් යන්න ඉඩ නැත!” කියා ඔහුව එළවා දැමීය. සිවලා කිසිත් නොකියා සන්සුන්ව ඉවතට ගොස් “ශක්තියට වඩා නුවණ බලවත් බව මම දිනක පෙන්වන්නම්” යැයි සිතා ගත්තේය.',
        'දෙවන පරිච්ඡේදය — මඩ වගුරේ උපාය\n\nපසුදා උදෑසන සිවලා කැලෑව මැද පිහිටි ගැඹුරු මඩ වගුරක් අසලට ගොස් අලියා එන තුරු බලා සිටියේය. අලියා එන හඬ ඇසුණු සැණින් සිවලා බොරුවට ඔටුන්නක් මෙන් කොළ අත්තක් හිසේ ගසාගෙන ප්‍රීතියෙන් නටන්නට විය.\n\n“මොකද අද මේ කුඩා සතා මෙච්චර උජාරුවෙන්?” කියා අලියා ඇසුවේය. “අනේ දේවයන් වහන්ස, මේ මඩ වගුරේ පතුලේ රසවත්ම නෙළුම් අල පිරී තිබෙනවා! මම නම් දැන් ඇති තරම් කෑවා” යැයි සිවලා උපායශීලීව කීය.\n\nලෝභ සිතැති අලියා ඒ බව සැබෑ යැයි සිතා වහාම මඩ වගුර මැදට බැස්සේය. මොහොතකින් ඔහුගේ බරට විශාල කකුල් හතරම ගැඹුරු මඩේ එරී ගිය අතර සෙලවීමටවත් නොහැකි විය!',
        'තෙවන පරිච්ඡේදය — සියුම් පාඩම සහ මිතුදම\n\nමඩේ එරුණු අලියා “මිතුර, මට උදව් කරන්න! මගේ ශක්තියෙන් වැඩක් නැති වුණා” කියා කෑගැසුවේය. එවිට සිවලා ළඟට පැමිණ, “ශරීරයෙන් කුඩා වුණත් නුවණින් සිතා කටයුතු කරන සතුන්ව කිසිදා පහත් කොට නොසලකන්න” යැයි මෘදුව කීය.\n\nඉන්පසු කරුණාවන්ත සිවලා වනයේ සිටි අනෙක් අලි රංචුවට ගොස් පුවත දන්වා, වැල් කඹ ආධාරයෙන් අලියාව මඩෙන් ගොඩ ගැනීමට උපකාර කළේය. එදා සිට අලියා තම ආඩම්බරය අත්හැර සියලු සතුන්ට ආදරයෙන් සැලකීමට පටන් ගත්තේය.',
        'සිව්වන පරිච්ඡේදය — ගමේ කමතේදී ඇසුණු අන්දරේගේ කතාව\n\nසන්ධ්‍යා කාලයේ කමතේ වී මඩින ගොවීහු විඩාව නිවා ගැනීමට රසවත් ජනකතා කියති. එදින රාත්‍රියේ ගමරාළ අන්දරේගේ තවත් ප්‍රසිද්ධ කතාවක් ආරම්භ කළේය.\n\nරජ මැදුරේදී දිනක් රජතුමා “අන්දරේ, නුඹට හැකි නම් මේ මහා ගල් කුළුණ ඔසවා පෙන්වන්න” කියා අභියෝග කළේය. සිනහවෙන් හිස නැමූ අන්දරේ “එසේය දේවයන් වහන්ස, මම එය ඔසවන්නම් — හැබැයි රජතුමනි ඔබතුමාගේ ඇමතිවරු ටික මගේ කරට එය තබා දෙනවා නම් පමණයි!” කියා කීවේය.\n\nඑය ඇසූ රජතුමා ඇතුළු මුළු සභාවම අන්දරේගේ සියුම් බුද්ධියට ප්‍රශංසා කරමින් මහ හඬින් සිනාසුණහ.',
        'පස්වන පරිච්ඡේදය — අන්දරේ සහ සීනි කෑම\n\nතවත් දිනක රජ මැදුරේ මිදුලේ සුදු වැලි සේ පෙනෙන රසවත් සීනි ගොඩක් වේළීමට දමා තිබුණි. රජුගෙන් අවසර නැතිව සීනි කෑමට නොහැකි නිසා අන්දරේ තම කුඩා පුතාවත් කැඳවාගෙන ආවේය.\n\nරජතුමා ඉදිරියේදී “අනේ පුතේ අපේ අම්මා මැරිලා දුකට මම මේ සුදු වැලි කනවා!” කියා හඬමින් අන්දරේ සීනි මිටක් කටේ දමා ගත්තේය. පුතාත් එසේම කරමින් සීනි කෑවේය. ටික වේලාවකින් ඇත්ත දැනගත් රජතුමා අන්දරේගේ උපායට කෝප නොවී හොඳ හැටි සිනාසුණේය.',
        'හයවන පරිච්ඡේදය — සියුම් නුවණින් පිරි ජීවිතය\n\n“හීන් සැරය” වැනි පැරණි හෙළ සාහිත්‍ය කතා අපට උගන්වන්නේ බලහත්කාරයට වඩා මෘදු වචනයත්, සියුම් නුවණත්, හාස්‍යයත් ජීවිතයේ අපහසුම අවස්ථා පවා සතුටින් විසඳන බවයි.\n\nදවස අවසානයේ මෙවැනි රසකතා සිහිපත් කිරීම මනසට සැහැල්ලුවක් මෙන්ම ප්‍රීතිමත් සිනහවක් ගෙන එයි.',
      ],
      pagesEn: [
        'Chapter 1 — Quiet Wit Over Loud Force\n\nHeen Seraya teaches how gentle intelligence achieves far more than noisy haste.',
        'Chapter 2 — Thoughtfulness Prevails\n\nCalm planning overcomes stubborn pride in playful, unforgettable scenes.',
        'Chapter 3 — Songs of the Village Harvest\n\nTraditional folk verses shared around evening campfires kept generations united.',
        'Chapter 4 — Andare\'s Clever Humor\n\nSpeaking gentle truths through laughter brought wisdom right into royal courts.',
        'Chapter 5 — Rhythm of Classic Words\n\nReading rich prose aloud sounds almost like calm music.',
        'Chapter 6 — Keeping the Mind Bright\n\nA few minutes of daily literature keeps vocabulary and memory joyful and strong.',
      ],
    ),

    // -----------------------------------------------------------------------
    // GENRE 3: දේශපාලන, රාජ්‍ය පාලන හා ඉතිහාස පොත් (POLITICS & HISTORY)
    // -----------------------------------------------------------------------
    _ElderBook(
      id: 'politics_democracy',
      genre: _BookGenre.politicsHistory,
      categorySi: 'දේශපාලන හා ඉතිහාස පොත්',
      categoryEn: 'Politics & History',
      titleSi: 'ප්‍රජාතන්ත්‍රවාදය, පාලනය හා පුරවැසි යුතුකම්',
      titleEn: 'Democracy, Governance & Civic Wisdom',
      authorSi: 'දේශපාලන විද්‍යා පාඨමාලාව',
      authorEn: 'Civic & Political Reader',
      readTimeSi: 'පිටු 6 • විනාඩි 6',
      readTimeEn: '6 pages • 6 min read',
      summarySi:
          'රාජ්‍ය පාලනය, සර්වජන ඡන්ද බලය, සමාජ සාධාරණත්වය සහ යහපාලන මූලධර්ම පැහැදිලි කරන සම්පූර්ණ දේශපාලන ග්‍රන්ථය.',
      summaryEn:
          'A clear, balanced guide to democratic institutions, universal suffrage, civic rights, and fair governance.',
      emoji: '🏛️',
      coverGradient: [Color(0xFF1D4ED8), Color(0xFF1E3A8A)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — රාජ්‍ය පාලනයේ මූලික අරමුණ හා භාරකාරත්වය\n\nඈත අතීතයේ මිනිසුන් ගෝත්‍ර වශයෙන් ජීවත් වූ යුගයේ සිටම සාමය, යුක්තිය සහ සාමූහික ආරක්ෂාව රැකගැනීම සඳහා පාලන ක්‍රමයක් අවශ්‍ය විය. දේශපාලන විද්‍යාවට අනුව රාජ්‍යයක ප්‍රධානම අරමුණ වන්නේ සෑම පුරවැසියෙකුගේම මූලික අයිතිවාසිකම්, ආරක්ෂාව, සෞඛ්‍යය සහ ගෞරවනීය ජීවන තත්ත්වය තහවුරු කිරීමයි.\n\nලෝකයේ සාර්ථක ප්‍රජාතන්ත්‍රවාදී රටවල මූලික සිද්ධාන්තය නම්, රජයක් සහ පාලකයන් යනු ජනතාවගේ භාරකරුවන් (Trustees) මිස ස්වාමිවරුන් නොවන බවයි. මහා සම්මත රජුගේ සිට නූතන පාර්ලිමේන්තුව දක්වා පිළිගෙන ඇත්තේ, පාලන බලයේ සැබෑ හිමිකරුවන් වන්නේ රටේ සාමාන්‍ය ජනතාව බවයි.\n\nනිදහස් සමාජයක පුරවැසියන්ට රජයේ තීරණ පිළිබඳව ප්‍රශ්න කිරීමටත්, සාමකාමීව අදහස් දැක්වීමටත්, තමන් කැමති නියෝජිතයන් පත් කරගැනීමටත් ඇති අයිතිය යහපාලනයේ මූලික අඩිතාලම වේ.',
        'දෙවන පරිච්ඡේදය — ප්‍රජාතන්ත්‍රවාදයේ හදවත හා කුළුණු තුන\n\nඇමරිකානු ජනාධිපති ඒබ්‍රහම් ලින්කන් විසින් ප්‍රකාශ කළ පරිදි “ජනතාවගේ, ජනතාව විසින්, ජනතාව වෙනුවෙන් කරන පාලනය” ප්‍රජාතන්ත්‍රවාදයයි. නමුත් හුදු ඡන්ද විමසීමක් පැවැත්වීම පමණක් ප්‍රජාතන්ත්‍රවාදය සම්පූර්ණ වීමට ප්‍රමාණවත් නොවේ.\n\nප්‍රජාතන්ත්‍රවාදයක් ශක්තිමත්ව පවතින්නේ එහි කුළුණු තුන නිවැරදිව ක්‍රියාත්මක වන විටය: පළමුවැන්න නියමිත කාලයට පවත්වන නිදහස් හා සාධාරණ මැතිවරණයි. දෙවැන්න පුවත්පත්, ගුවන්විදුලිය හා පුරවැසියන්ට බියකින් තොරව සත්‍යය කතා කිරීමට ඇති අදහස් ප්‍රකාශ කිරීමේ නිදහසයි.\n\nතෙවැන්න නීතියේ ආධිපත්‍යයයි (Rule of Law) — එනම් රටේ ප්‍රධානියාට මෙන්ම සාමාන්‍ය ගැමියාටද එකම නීතිය සමානව ක්‍රියාත්මක වීමයි. බලය ඇති අයට වෙනස් නීතියකුත් දුප්පත් අයට වෙනස් නීතියකුත් නොතිබිය යුතුය.',
        'තෙවන පරිච්ඡේදය — ශ්‍රී ලංකාවේ 1931 සර්වජන ඡන්ද බලය\n\nමුළු ආසියානු මහාද්වීපයේම පුරවැසියන්ට පූර්ණ ඡන්ද බලය හිමි වූ පළමු රටවල් අතරට ශ්‍රී ලංකාව එක්වීම අප සැමට මහත් ආඩම්බරයකි. 1931 වසරේදී ක්‍රියාත්මක වූ ඩොනමෝර් ආණ්ඩුක්‍රම ප්‍රතිසංස්කරණ මගින් ශ්‍රී ලංකාවට සර්වජන ඡන්ද බලය ලැබුණි.\n\nඊට පෙර පැවති ක්‍රමය අනුව ඡන්දය ප්‍රකාශ කිරීමට අවසර තිබුණේ විශාල ඉඩකඩම්, ධනය හා ඉංග්‍රීසි අධ්‍යාපනය ඇති සීමිත පිරිසකට පමණි. එහෙත් 1931 න් පසු ධනවත් දුප්පත්, උගත් නූගත්, කාන්තා පිරිමි කිසිදු භේදයකින් තොරව වයස අවුරුදු 21 සම්පූර්ණ වූ සෑම ශ්‍රී ලාංකිකයෙකුටම ඡන්ද බලය හිමි විය.\n\nඒ වන විට යුරෝපයේ ඇතැම් දියුණු රටවල පවා කාන්තාවන්ට ඡන්ද බලය ලැබී නොතිබුණි! අද අපි භුක්ති විඳින ජනතා පරමාධිපත්‍යයේ අත්තිවාරම දැමුණේ එදාය.',
        'සිව්වන පරිච්ඡේදය — විධායකය, ව්‍යවස්ථාදායකය හා අධිකරණය\n\nඕනෑම පාලකයෙකු අතේ සියලුම බලතල එකට තැබුවහොත් එය අත්තනෝමතික පාලනයකට මඟ පෑදිය හැකි බව ප්‍රංශ දාර්ශනික මොන්ටෙස්ක්යු පෙන්වා දුන්නේය. එබැවින් ප්‍රජාතන්ත්‍රවාදී රාජ්‍යයක බලය ආයතන තුනක් අතර බෙදා තබනු ලැබේ.\n\nව්‍යවස්ථාදායකය (පාර්ලිමේන්තුව) ජනතා නියෝජිතයන්ගෙන් සමන්විත වී රටට අවශ්‍ය නීති රීති හා අයවැය සම්මත කරයි. විධායකය (ජනාධිපති හා කැබිනට් අමාත්‍ය මණ්ඩලය) එම නීති ක්‍රියාත්මක කරමින් රටේ දෛනික පරිපාලනය සිදු කරයි.\n\nඅධිකරණය මේ දෙපාර්ශ්වයෙන්ම ස්වාධීනව සිටිමින් ආණ්ඩුක්‍රම ව්‍යවස්ථාව ආරක්ෂා කරයි. රජයක් පුරවැසියෙකුගේ අයිතිවාසිකම් කඩ කළහොත් පවා පුරවැසියාට ශ්‍රේෂ්ඨාධිකරණය ඉදිරියට ගොස් සාධාරණය ඉල්ලා සිටීමට ඉඩ ලැබෙන්නේ මෙම ස්වාධීන අධිකරණ පද්ධතිය නිසාය.',
        'පස්වන පරිච්ඡේදය — සුභසාධන රාජ්‍යය හා නිදහස් අධ්‍යාපන උරුමය\n\nශ්‍රී ලංකාවේ දේශපාලන ඉතිහාසය දෙස ආපසු හැරී බලන විට අපට දැකිය හැකි විශිෂ්ටතම සමාජ ජයග්‍රහණය නම් සුභසාධන රාජ්‍ය සංකල්පයයි. ආචාර්ය සී. ඩබ්. ඩබ්. කන්නන්ගර මැතිතුමා විසින් 1945 දී හඳුන්වා දුන් නිදහස් අධ්‍යාපන පනත රටේ සමාජ ව්‍යුහයම වෙනස් කළේය.\n\nඒ තුළින් ඈත ගම්මානවල දුප්පත් ගොවි පවුල්වල දරුවන්ට පවා විශ්වවිද්‍යාල අධ්‍යාපනය ලබා වෛද්‍යවරුන්, ඉංජිනේරුවන්, ගුරුවරුන් හා රාජ්‍ය නිලධාරීන් වීමට මඟ පෑදුණි. ඊට සමගාමීව රට පුරා ග්‍රාමීය රෝහල්, මාතෘ සායන සහ නිදහස් සෞඛ්‍ය සේවාවන් ව්‍යාප්ත වීම නිසා මෙරට ජනතාවගේ ආයු අපේක්ෂාව කලාපයේ ඉහළම මට්ටමට ළඟා විය.\n\nරජයක සාර්ථකත්වය මනිනු ලබන්නේ කොන්ක්‍රීට් ගොඩනැගිලි වලින් නොව, දරුවන්ගේ අධ්‍යාපනයෙන් හා වැඩිහිටියන්ගේ රැකවරණයෙනි.',
        'හයවන පරිච්ඡේදය — ජ්‍යෙෂ්ඨ පුරවැසියාගේ ප්‍රඥාව හා වගකීම\n\nජ්‍යෙෂ්ඨ පුරවැසියන් යනු දශක ගණනාවක් තිස්සේ රටේ ආර්ථික, සමාජ හා දේශපාලන පරිවර්තනයන් සියැසින් දුටු ජීවමාන පුස්තකාලයක් වැනි පිරිසකි. විවිධ ආණ්ඩු, ප්‍රතිපත්ති සහ සමාජ ගැටලු දෙස ඔබට සන්සුන්ව හා මධ්‍යස්ථව බැලීමේ අපූරු අත්දැකීම් සම්භාරයක් ඇත.\n\nතරුණ පරපුර ඉක්මන් වී තීරණ ගැනීමට යන අවස්ථාවලදී ඉතිහාසයේ පාඩම් සිහිපත් කර දී, සාමකාමී සංවාදයේ වටිනාකම කියා දීම වැඩිහිටියන් වන ඔබෙන් සමාජයට ඉටුවන මහඟු සේවයකි.\n\nනිවැරදි තොරතුරු විමසා බලා තීරණ ගන්නා බුද්ධිමත් පුරවැසියන් සිටින තාක් කල් රටක ප්‍රජාතන්ත්‍රවාදය සදා සුරක්ෂිතව පවතිනු ඇත.',
      ],
      pagesEn: [
        'Chapter 1 — The Purpose of Governance\n\nEvery fair state exists to safeguard citizen dignity, public health, security, and equal opportunity — serving as a trustee of the people.',
        'Chapter 2 — Three Pillars of Democracy\n\nFree elections, open civic dialogue, and equal rule of law form the bedrock of democratic society.',
        'Chapter 3 — Universal Suffrage Milestone (1931)\n\nSri Lanka proudly achieved universal adult franchise in 1931, empowering every adult citizen equally regardless of gender or wealth.',
        'Chapter 4 — Separation of Powers\n\nLawmaking, executive administration, and independent courts remain distinct so power stays balanced and accountable.',
        'Chapter 5 — Social Welfare Traditions\n\nPublic healthcare and free education transformed lives across villages and cities alike.',
        'Chapter 6 — Wisdom of Senior Citizens\n\nElders carry living civic memory that guides calm dialogue and thoughtful leadership.',
      ],
    ),
    _ElderBook(
      id: 'sl_independence_history',
      genre: _BookGenre.politicsHistory,
      categorySi: 'දේශපාලන හා ඉතිහාස පොත්',
      categoryEn: 'Politics & History',
      titleSi: 'නිදහස් අරගලය හා ලංකා පාර්ලිමේන්තු ඉතිහාසය',
      titleEn: 'Sri Lanka\'s Road to Independence & Parliament',
      authorSi: 'ජාතික ඉතිහාස සටහන්',
      authorEn: 'Modern History Series',
      readTimeSi: 'පිටු 6 • විනාඩි 6',
      readTimeEn: '6 pages • 6 min read',
      summarySi:
          'විදේශ පාලනයෙන් නිදහස ලැබීම, 1948 නිදහස් උළෙල සහ ජාතික නායකයන්ගේ දේශපාලන දැක්ම.',
      summaryEn:
          'Tracing constitutional reforms, the peaceful movement to 1948 independence, and national unity.',
      emoji: '🇱🇰',
      coverGradient: [Color(0xFF0F172A), Color(0xFF334155)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — ජාතික ප්‍රබෝධයේ ආරම්භය (19 වන සියවස අග)\n\nවසර සිය ගණනක් තිස්සේ පෘතුගීසි, ලන්දේසි සහ ඉංග්‍රීසි යටත්විජිත පාලනය යටතේ පැවති ශ්‍රී ලංකාවේ ජාතික අනන්‍යතාව සහ ස්වදේශික සංස්කෘතිය යළි පණ ගැන්වීමට 19 වන සියවස අග භාගයේදී මහා පුනරුදයක් ඇති විය.\n\nවැලිවිට සරණංකර සංඝරාජ හිමියන්ගේ අධ්‍යාපන සේවයෙන් පසු හික්කඩුවේ ශ්‍රී සුමංගල හිමි, මිගෙට්ටුවත්තේ ගුණානන්ද හිමි, අනගාරික ධර්මපාලතුමා, සර් පොන්නම්බලම් රාමනාදන්, ආරුමුග නාවලර් සහ සිද්ධි ලෙබ්බේ වැනි සිංහල, දෙමළ හා මුස්ලිම් විද්වත්හු පාසල් සහ පුවත්පත් ආරම්භ කරමින් ජනතාව අවදි කළහ.\n\n“අපේ රටේ භාෂාව, ශිෂ්ටාචාරය සහ ස්වාධීනත්වය අප විසින්ම රැකගත යුතුය” යන ආත්ම විශ්වාසය ජන හදවත් තුළ රෝපණය වීම නිදහස් සටනේ පළමු ජයග්‍රහණය විය.',
        'දෙවන පරිච්ඡේදය — ලංකා ජාතික සංගමය හා සාමකාමී එකමුතුව (1919)\n\nවිවිධ ජාතීන්ට හා ආගම්වලට අයත් ශ්‍රී ලාංකික නායකයන් එකම වේදිකාවකට පැමිණි ඓතිහාසික සන්ධිස්ථානය ලෙස 1919 දෙසැම්බර් මාසයේ පිහිටුවන ලද “ලංකා ජාතික සංගමය” (Ceylon National Congress) හැඳින්විය හැකිය.\n\nඑහි ප්‍රථම සභාපතිවරයා ලෙස පත්වූයේ කීර්තිමත් දෙමළ නායක සර් පොන්නම්බලම් අරුණාචලම් මැතිතුමාය. ඊ. ඩබ්ලිව්. පෙරේරා, ජේම්ස් පීරිස්, ඩී. බී. ජයතිලක සහ ඩී. එස්. සේනානායක වැනි නායකයෝ එතුමා සමඟ අත්වැල් බැඳගත්හ.\n\nලේ වැගිරීමකින් තොරව, නීතිමය හා ආණ්ඩුක්‍රම ප්‍රතිසංස්කරණ යෝජනා ඉදිරිපත් කරමින් බ්‍රිතාන්‍ය පාලනයෙන් පියවරෙන් පියවර ස්වයං පාලන බලය ලබා ගැනීම මෙම සංගමයේ ප්‍රධාන උපායමාර්ගය විය.',
        'තෙවන පරිච්ඡේදය — රාජ්‍ය මන්ත්‍රණ සභා යුගය හා ජාතික නායකත්වය (1931–1947)\n\n1931 දී පිහිටුවන ලද රාජ්‍ය මන්ත්‍රණ සභාව ශ්‍රී ලංකාවේ නූතන පාලන ක්‍රමයේ පෙරහුරු පාසල වැනි විය. අමාත්‍ය කාරක සභා ක්‍රමය යටතේ ස්වදේශික නායකයන්ට රටේ අධ්‍යාපනය, කෘෂිකර්මාන්තය, සෞඛ්‍යය හා පළාත් පාලනය භාරව කටයුතු කිරීමට අවස්ථාව ලැබුණි.\n\nමෙම කාලයේදී ඩී. එස්. සේනානායක මැතිතුමා කෘෂිකර්ම අමාත්‍යවරයා ලෙස රටේ ආහාර සුරක්ෂිතතාව ඇති කිරීමට මහා කැපවීමක් කළේය. මැලේරියා වසංගතය පැතිරුණු දුෂ්කර සමයේ වෛද්‍ය සේවාවන් ගමට ගෙන යාමටද ජන නායකයන් හා වාමාංශික ව්‍යාපාරයේ සූරියමල් ව්‍යාපාරය මහත් කාර්යභාරයක් ඉටු කළේය.\n\n1947 පැවැත්වූ ප්‍රථම පාර්ලිමේන්තු මැතිවරණයෙන් පසු ඩී. එස්. සේනානායක මැතිතුමා ලංකාවේ ප්‍රථම අග්‍රාමාත්‍යවරයා ලෙස දිවුරුම් දුන්නේය.',
        'සිව්වන පරිච්ඡේදය — ගොවි ජනපද ව්‍යාපාරය හා මධ්‍ය මහා විද්‍යාල\n\nනිදහසට ආසන්න වසර කිහිපය තුළ ශ්‍රී ලංකාවේ ග්‍රාමීය ජනතාවගේ ජීවන තත්ත්වය නංවාලීමට ඓතිහාසික ව්‍යාපෘති දෙකක් ක්‍රියාත්මක විය. පළමුවැන්න වියළි කලාපයේ පැරණි වැව් ප්‍රතිසංස්කරණය කර මින්නේරිය, පරාක්‍රම සමුද්‍රය හා ගල්ඔය වැනි ගොවි ජනපද පිහිටුවීමයි.\n\nඉඩම් නොමැති දහස් ගණන් පවුල් වියළි කලාපයේ පදිංචි කරවමින් අලුත් ගම්මාන බිහි කළ අතර, අද රටටම බත් සපයන පොළොන්නරුව හා අම්පාර දිස්ත්‍රික්ක ගොඩනැඟුණේ එහි ප්‍රතිඵලයක් වශයෙනි.\n\nදෙවැන්න ආචාර්ය කන්නන්ගර මැතිතුමා ගමින් ගමට ඇති කළ මධ්‍ය මහා විද්‍යාල ජාලයයි. මතුගම, වීරකැටිය, අනුරාධපුර, යාපනය හා මහනුවර පුරා ඉංග්‍රීසි හා මව්බස උගන්වන උසස් පාසල් බිහි වීමෙන් සමස්ත රටේම දැනුම ඉහළ ගියේය.',
        'පස්වන පරිච්ඡේදය — 1948 පෙබරවාරි 04 නිදහස් අරුණෝදය\n\nවසර 133 ක බ්‍රිතාන්‍ය පාලනය සහ සියවස් හතරක විදේශ ආධිපත්‍යය නිමා කරමින් 1948 පෙබරවාරි 4 වන දින ශ්‍රී ලංකාව නිදහස් ස්වෛරී රාජ්‍යයක් බවට පත් විය. එදා කොළඹ ටොරින්ටන් චතුරස්‍රයේදී (වර්තමාන නිදහස් චතුරස්‍රය) මංගල බෙර හඬ හා පිරිත් සජ්ඣායනා මැද ජාතික ධජය ඔසවන ලදී.\n\nපෙබරවාරි 10 වන දින නිදහස් ලංකාවේ පළමු පාර්ලිමේන්තු සැසිවාරය උත්සවාකාරයෙන් විවෘත කෙරුණි. අපේ නිදහස ලැබුණේ සාමකාමී බුද්ධිමය සංවාදයක් හා සියලු ජාතීන්ගේ එක්සත් ඉල්ලීමක් හරහා වීම ලෝක ඉතිහාසයේ සුවිශේෂී ආදර්ශයකි.\n\nවැඩිහිටි පරපුරේ බොහෝ දෙනෙකු තම ළමා කාලයේ ඒ නිදහස් සැමරුම් දිනවල පාසල් උත්සව හා ප්‍රීතිඝෝෂා තවමත් සුන්දර මතකයන් ලෙස සිතේ රඳවාගෙන සිටිති.',
        'හයවන පරිච්ඡේදය — සමගිය හා අනාගතයට පණිවිඩය\n\nනිදහස් අරගලයේ ඉතිහාසය අපට උගන්වන වැදගත්ම පාඩම වන්නේ ජාති, ආගම් හා පක්ෂ භේදවලින් තොරව පොදු යහපත උදෙසා එක් වූ සෑම අවස්ථාවකම ශ්‍රී ලංකාව ජයග්‍රහණය ලැබූ බවයි.\n\nනිදහස යනු හුදු කොඩියක් එසවීම පමණක් නොව, සෑම පුරවැසියෙකුටම බියෙන් සැකෙන් තොරව ගෞරවයෙන් ජීවත් විය හැකි සාධාරණ සමාජයක් ගොඩනැඟීම බව ඩී. එස්. සේනානායක හා එස්. ඩබ්ලිව්. ආර්. ඩී. බණ්ඩාරනායක වැනි නායකයෝ අවධාරණය කළහ.\n\nඅපේ අතීත නායකයන් හා මුතුන් මිත්තන් රැකදුන් මේ සුන්දර මව්බිම මතු පරපුරටත් ආදරයෙන් හා සාමයෙන් භාර දීම අප සැමගේ උතුම් ප්‍රාර්ථනාවයි.',
      ],
      pagesEn: [
        'Chapter 1 — Awakening National Pride\n\nReformers in the late 19th and early 20th centuries revived cultural pride, education, and civic confidence across communities.',
        'Chapter 2 — The Ceylon National Congress (1919)\n\nLeaders from diverse backgrounds joined peacefully to advocate for representative self-governance.',
        'Chapter 3 — State Council Milestones\n\nBetween 1931 and 1947, visionary leaders laid foundations in agriculture, health, and public schooling.',
        'Chapter 4 — Farming Colonies & Central Schools\n\nIrrigation settlements and free Central Colleges transformed rural opportunity.',
        'Chapter 5 — Independence Day, 1948\n\nOn February 4, 1948, Sri Lanka attained independence through peaceful constitutional dialogue.',
        'Chapter 6 — Unity & Progress\n\nCooperation across every community remains the cornerstone of national peace.',
      ],
    ),
    _ElderBook(
      id: 'anuradhapura_tanks',
      genre: _BookGenre.politicsHistory,
      categorySi: 'දේශපාලන හා ඉතිහාස පොත්',
      categoryEn: 'Politics & History',
      titleSi: 'අනුරාධපුර රාජධානිය හා වැව් ශිෂ්ටාචාරය',
      titleEn: 'Anuradhapura Kingdom & Ancient Hydraulics',
      authorSi: 'ශ්‍රී ලංකා ඉතිහාස අංශය',
      authorEn: 'Ancient Sri Lanka History',
      readTimeSi: 'පිටු 6 • විනාඩි 5',
      readTimeEn: '6 pages • 5 min read',
      summarySi:
          'පැරණි රජවරුන්ගේ රාජ්‍ය පාලන ඥානය, මහා වැව් තැනීම සහ දාගැබ් නිර්මාණයේ ආශ්චර්යය.',
      summaryEn:
          'Royal statecraft, colossal reservoirs, and the timeless engineering brilliance of ancient Anuradhapura.',
      emoji: '🌊',
      coverGradient: [Color(0xFF0369A1), Color(0xFF0F766E)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — වසර 1400ක අභිමානවත් අනුරාධපුර රාජධානිය\n\nක්‍රිස්තු පූර්ව 4 වන සියවසේදී පණ්ඩුකාභය රජතුමා විසින් අභය වැව (බසවක්කුලම වැව) තනවා, වීථි, පූජා භූමි, උද්‍යාන හා රෝහල් සහිතව විධිමත් නගරයක් ලෙස සැලසුම් කළ අනුරාධපුරය වසර 1400කට අධික කාලයක් ශ්‍රී ලංකාවේ අගනුවර ලෙස බැබළුණි.\n\nලෝකයේ බොහෝ පැරණි නගර යුද්ධ හා සාගත නිසා විනාශ වී යද්දී, අනුරාධපුරය සියවස් ගණනාවක් පුරා සමෘද්ධිමත්ව පැවතීමට ප්‍රධාන හේතුව වූයේ රජවරුන් විසින් ගොඩනැඟූ විශිෂ්ට වාරිමාර්ග පද්ධතිය සහ කෘෂිකාර්මික ස්වයංපෝෂිතභාවයයි.\n\nමහාවංශයේ සඳහන් වන පරිදි නගරය පිරිසිදුව තබාගැනීමට පවා වෙනම නිලධාරීන් පත් කර තිබූ අතර, රාජ්‍ය පාලනයත් පරිසර සංරක්ෂණයත් එකට බැඳී පැවතුණි.',
        'දෙවන පරිච්ඡේදය — මිහිඳු හිමි වැඩමවීම හා ධාර්මික රාජ්‍ය පාලනය\n\nදේවානම්පියතිස්ස රජතුමාගේ කාලයේ පොසොන් පුර පසළොස්වක පොහෝ දින මිහින්තලයට වැඩම කළ අනුබුදු මිහිඳු මහරහතන් වහන්සේ රජතුමාට කළ ප්‍රථම අනුශාසනාව අදටත් ලෝකයේ පැරණිතම පරිසර හා රාජ්‍ය ප්‍රතිපත්ති ප්‍රකාශය ලෙස සැලකේ.\n\n“මහරජ, ඔබ මේ භූමියේ හිමිකරුවා නොව භාරකරුවා පමණි. අහසේ පියාසර කරන කුරුල්ලන්ටත්, වනයේ සැරිසරන සතුන්ටත් ඔබට මෙන්ම මේ පොළොවේ ජීවත් වීමේ අයිතිය ඇත.” යන ඒ උතුම් උපදේශය අනුරාධපුර රාජ්‍ය පාලනයේ පදනම විය.\n\nඑතැන් පටන් බුදු දහම, කලාව, සාහිත්‍යය, ශිලා ලේඛන සහ වෙහෙර විහාර සංස්කෘතිය මුළු ලංකාද්වීපය පුරාම පැතිර ගියේය.',
        'තෙවන පරිච්ඡේදය — මහා වැව් හා එල්ලංගා පද්ධතිය\n\nවියළි කලාපයට වර්ෂාව ලැබෙන්නේ වසරේ මාස කිහිපයකට පමණි. එබැවින් ඊසානදිග මෝසම් වැසි ජලය එක දිය බිඳක්වත් අපතේ නොයවා ගබඩා කරගැනීමට මහසෙන්, ධාතුසේන, වසභ වැනි මහා රජවරු තිසා වැව, නුවර වැව, කලා වැව, මින්නේරිය සහ කවුඩුල්ල වැනි මහා සාගර බඳු වැව් ඉදිකළහ.\n\nමේ වැව් තනිව පැවතුණේ නැත. ගමක ඉහළින් ඇති කුඩා වැව පිරුණු පසු එහි පිටාර ජලය ඊළඟ ගමේ වැවට ගලා යන අයුරින් “එල්ලංගා වැව් පද්ධති” නිර්මාණය කර තිබුණි. මධ්‍යම කඳුකරයේ සිට ගලා ආ මහවැලි හා කලා ඔය ජලය කිලෝමීටර් 87ක් දිග යෝධ ඇළ (ජය ගඟ) මගින් ඉතා සියුම් බෑවුමකින් කලා වැවේ සිට තිසා වැව දක්වා රැගෙන ආවේ නූතන ලේසර් උපකරණවත් නොමැති යුගයකය!',
        'සිව්වන පරිච්ඡේදය — බිසෝකොටුවේ ලෝක විශ්මය\n\nමහා වැවක ජල කඳ කෙතරම් බරින් යුක්තද කිවහොත්, සාමාන්‍ය විදියට වැව් බැම්ම හරහා පයිප්පයක් දමා වතුර මුදා හැරියහොත් එම ජල පීඩනයට මුළු වැව් බැම්මම පුපුරා කැඩී යා හැකිය.\n\nමේ මහා තාක්ෂණික ගැටලුව විසඳීමට මීට වසර දෙදහසකට පෙර අපේ හෙළ වාරි ඉංජිනේරුවන් විසින් ලොවටම හඳුන්වා දුන් අසමසම නිර්මාණය “බිසෝකොටුව” නම් වේ. වැව් බැම්ම ඇතුළත ගලින් නිමවූ හතරැස් ළිඳක් බඳු කුටියක් තුළට ජලය ගෙන එහි වේගය හා පීඩනය සම්පූර්ණයෙන්ම පාලනය කර, කුඹුරු යායවල් වෙත සෙමින් ජලය මුදා හැරීම මෙමගින් සිදු විය.\n\nයුරෝපයේ නූතන ඉංජිනේරුවන් 19 වන සියවසේදී වාරිමාර්ග කැනීමේදී පවා අපේ පැරණි බිසෝකොටු තාක්ෂණය දැක මවිතයට පත් වී එයම අනුගමනය කළ බව ඉතිහාසයේ සඳහන් වේ.',
        'පස්වන පරිච්ඡේදය — සුවිසල් දාගැබ්, ලෝවාමහාපාය හා පැරණි වෙදහල්\n\nදුටුගැමුණු මහ රජතුමා විසින් කරවන ලද රුවන්වැලි මහා සෑය, ථූපාරාමය, අභයගිරිය හා ජේතවනාරාමය අදටත් ලෝකයේ විශාලතම ගඩොල් නිර්මාණ අතර ඉහළින්ම වැජඹේ. එහි අඩිතාලම පොළොවට බැස්සවූ ආකාරය සියවස් 20කට පසුවත් භූ කම්පනවලට පවා ඔරොත්තු දීම විශ්මයජනකය.\n\nඑපමණක් නොව, මිහින්තලයේ හා අනුරාධපුරයේ නටබුන් අතර පැරණි රෝහල් පද්ධති, බෙහෙත් ඔරු (Medicinal Boats), සහ ශල්‍ය උපකරණ හමු වී ඇත. රෝගීන්ට මෙන්ම සතුන්ටද ප්‍රතිකාර කිරීමට රජවරුන් වෙනම වෙදහල් ඉදි කළ අතර, උණුසුම් ඖෂධ තෙල් වල ගිල්වා ප්‍රතිකාර කරන බෙහෙත් ඔරු අදත් මිහින්තලයේදී දැකගත හැකිය.',
        'හයවන පරිච්ඡේදය — වැවයි දාගැබයි ගමයි පන්සලයි\n\nඅනුරාධපුර ශිෂ්ටාචාරය අපට දායාද කළ සුන්දරම දර්ශනය නම් “වැවයි දාගැබයි — ගමයි පන්සලයි” යන සංකල්පයයි. ගමේ වැවෙන් මිනිසුන්ගේ කුසගින්න නිවී ශරීරය පෝෂණය වූ අතර, පන්සලෙන් හා දාගැබෙන් ඔවුන්ගේ සිත පෝෂණය වී මෛත්‍රිය හා සමගිය රැකුණි.\n\nකන්න කාලයේදී අත්තමට ගොයම් කපා අලුත් සහල් මංගල්‍යය පවත්වා, පළමු අස්වැන්න රුවන්වැලි සෑයට හා ගමේ පන්සලට පූජා කිරීමේ සුන්දර චාරිත්‍රය අපේ සංස්කෘතියේ කොඳු නාරටිය විය.\n\nඅද අනුරාධපුරයට වන්දනාවේ ගොස් තිසා වැව් කණ්ඩියේ සුළං රැල්ල මැදින් සුදු පැහැති රුවන්වැලි මහා සෑය දකින සෑම මොහොතකම ඒ අභිමානවත් උරුමය අපේ හදවත් තුළ යළි යළිත් ජීවමාන වේ.',
      ],
      pagesEn: [
        'Chapter 1 — Fourteen Centuries of Splendor\n\nPlanned carefully by King Pandukabhaya, Anuradhapura stood among Asia\'s longest-lasting royal capitals.',
        'Chapter 2 — Moral Governance\n\nGuided by compassion, royal statecraft paired civic administration with art, hospitals, and learning.',
        'Chapter 3 — Every Drop Cherished\n\nAncient rulers engineered cascading tank networks ensuring harvests flourished even in dry seasons.',
        'Chapter 4 — The Bisokotuwa Sluice Gate\n\nAn extraordinary valve-pit invention regulating tremendous water pressure safely across massive reservoirs.',
        'Chapter 5 — Monastic Architecture & Healing\n\nMonumental stupas and organized medical clinics stood side by side.',
        'Chapter 6 — Living Pride\n\nThe harmony of reservoir, village, and sanctuary still inspires Sri Lankan life today.',
      ],
    ),

    // -----------------------------------------------------------------------
    // GENRE 4: සුවබර දිවිය හා සොබාදහම (WELLNESS, NATURE & LIFESTYLE)
    // -----------------------------------------------------------------------
    _ElderBook(
      id: 'garden_morning',
      genre: _BookGenre.wellnessNature,
      categorySi: 'සුවබර දිවිය හා සොබාදහම',
      categoryEn: 'Wellness & Nature',
      titleSi: 'මල් වත්තේ උදෑසන හා සොබාදහම් සුවය',
      titleEn: 'Morning in the Garden & Nature Calm',
      authorSi: 'සොබාදහම් සටහන්',
      authorEn: 'Serene Nature Notes',
      readTimeSi: 'පිටු 6 • විනාඩි 5',
      readTimeEn: '6 pages • 5 min read',
      summarySi:
          'උදෑසන පින්නෙන් නැහැවුණු මල් පෙති, කුරුළු හඬ සහ සොබාදහම සමඟ සිත සන්සුන් කරගන්නා ආකාරය.',
      summaryEn:
          'Peaceful chapters celebrating morning flowers, gentle garden care, songbirds, and restorative calm.',
      emoji: '🌸',
      coverGradient: [Color(0xFF059669), Color(0xFF0D9488)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — පින්නෙන් නැහැවුණු උදෑසන සිරියාව\n\nඅරුණෝදයේ රන්වන් හිරු රැස් පළමුව වැටෙන්නේ ගෙවත්තේ පිපී ඇති සමන්පිච්ච, ඉද්ද සහ සේපාලිකා මල් පෙති මතය. රාත්‍රී සිසිල් පින්නෙන් දිලිසෙන ඒ මල් පෙති මත රැඳුණු පිනි බිඳු මුතු කැට මෙන් බැබළෙන දසුන දකින විට සිතේ ඇති සියලු කලබලකාරී සිතුවිලි මොහොතින් අතුරුදහන් වේ.\n\nඋදෑසන ගෙමිදුලට බැස සෙමින් පාවෙන නැවුම් සුළඟ ආඝ්‍රාණය කරමින් මල් පඳුරු දෙස බලා සිටීම සිතට මහත් භාවනාවක් වැනිය. සේපාලිකා ගස යට සුදු හා තැඹිලි නටු සහිත මල් පලසක් සේ වැටී ඇති ආකාරය දකින විට පැරණි ගමේ ගෙදර මිදුල සිහිපත් වේ.\n\n“හොඳ දවසක් ආරම්භ වන්නේ කලබලයෙන් නොව, සොබාදහමේ මේ සන්සුන් සිනහවට සවන් දීමෙනි” යැයි සිතමින් දවස අරඹන විට මුළු දවසම සැහැල්ලුවෙන් ගෙවී යයි.',
        'දෙවන පරිච්ඡේදය — කුරුළු ගීතයේ මිහිර හා තේ කෝප්පයේ උණුසුම\n\nහිරු උදාවත් සමඟම අඹ ගසේ අත්තක වසා ගයන පොල්කිච්චාගේ මිහිරි නාදයත්, වත්ත කෙළවර උණ පඳුරේ කෑගසන සැළලිහිණියාගේ හඬත් උදෑසන සංගීත සංදර්ශනයක් වැන්න. මිදුලේ හාන්සි පුටුවක හිඳ උණුසුම් තේ කෝප්පයක් තොලගාමින් මේ සොබාදහම් ගීතයට සවන් දීම අපූරු සුවයකි.\n\nසමහර දිනවල කුඩා මල් සූටික්කෙක් වද මල් පැණි උරා බොන්නට අත්තෙන් අත්තට පියාඹන අයුරුත්, ලේනෙකු තම වලිගය සොලවමින් පුවක් ගස දිගේ උඩට දිව යන අයුරුත් බලා සිටින විට ළමා කාලයේ නිදහස් සතුට නැවත හදවතට පිවිසෙයි.\n\nකිසිදු මුදලක් වැය නොවන මේ සොබාදහම් ප්‍රසංගය සෑම උදෑසනකම අප වෙනුවෙන්ම විවෘතව පවතින බව මතක තබා ගනිමු.',
        'තෙවන පරිච්ඡේදය — මල් පැළයකට සාත්තු කිරීමේ ආනන්දය\n\nතමන් අතින් සිටවූ කුඩා රෝස පැළයක හෝ අතුරැලිය පැළයක අලුත් රතු පැහැති දළු කැබැල්ලක් මතුවනු දකින විට ඇතිවන සතුට වචනයෙන් විස්තර කළ නොහැකිය. පැළයකට වතුර බිඳක් දමා, වියළි කොළ කැබලි ඉවත් කර, මුලට පස් ටිකක් එකතු කිරීම හරියට අපේම දරුවෙකුට ආදරයෙන් සලකනවා වැනිය.\n\nවිද්‍යාත්මකවද පර්යේෂණ වලින් තහවුරු වී ඇත්තේ, පස් ස්පර්ශ කරමින් පැළෑටි සමඟ කාලය ගත කිරීම මිනිස් මොළයේ සතුට ඇති කරන හෝමෝන ක්‍රියාකාරීත්වය වැඩි කර, මානසික ආතතිය හා තනිකම අඩු කරන බවයි.\n\nපැළෑටි කතා නොකළත්, අප දෙන ආදරයට ප්‍රතිචාර ලෙස අලංකාර මල් හා නැවුම් පලතුරු වලින් අපේ මුහුණේ සිනහවක් ඇති කරයි.',
        'සිව්වන පරිච්ඡේදය — සවස් කාලයේ තුරු සෙවණ හා සිසිල් සුළඟ\n\nදහවල් උණුසුම නිවී සවස 4 පමණ වන විට ගෙවත්තේ කොහොඹ ගස හෝ කොස් ගස යට සිසිල් සෙවණක් විහිදේ. බටහිර අහසේ වලාකුළු රන්වන් හා රෝස පැහැයට හැරෙමින් සිටින වේලාවේ ගෙවත්තේ ටික වේලාවක් සෙමින් ඇවිදීම ඉතාම හිතකර පුරුද්දකි.\n\nවැට අද්දර වැවී ඇති පිච්ච වැලේ සුවඳත්, ඈතින් හමා එන වෙල් යායේ සුළං රැල්ලත් ශරීරයේ වෙහෙස නිවාලයි. සමහර සවස්වලදී පවුලේ මුණුබුරු මිනිබිරියන් සමඟ එක්ව මිදුලේ සමනලුන් ගණන් කිරීම හෝ පැරණි ගස්වල නම් කියා දීම දෙපරපුර අතර ආදරය තවත් ශක්තිමත් කරයි.\n\nසන්ධ්‍යා සමය යනු ගෙදර ඇතුළතට වී නොසිට, සොබාදහමේ සිසිල් අතගෑම විඳිය යුතු සුන්දරම හෝරාවයි.',
        'පස්වන පරිච්ඡේදය — කොළ හා මල් වර්ණවල සුව කිරීමේ බලය\n\nසොබාදහම අපේ ඇස් හා මනස සුවපත් කිරීම සඳහා විශ්මිත වර්ණ සංයෝජනයක් මවා ඇත. කොළ පැහැති තුරු ලතා දෙස මිනිත්තු කිහිපයක් බලා සිටීමෙන් පවා වෙහෙසට පත් වූ දෙනෙත් සිසිල් වී පෙනීමට මහත් සැනසිල්ලක් ලැබෙන බව වෛද්‍යවරු පවසති.\n\nඑසේම කහ පැහැති ඇහැළ මල්, දම් පැහැති කටරොළු මල්, සහ සුදු පැහැති අරලිය මල් දකින විට සිතේ ඇති උදාසීන බව පහවී නැවුම් ප්‍රබෝධයක් ඇති වේ.\n\nගෙදර ජනේලය අසල කුඩා මල් බඳුනක නැවුම් මලක් තබා ගැනීමෙන් මුළු කාමරයටම උද්‍යානයක සිරියාව හා ජීව ගුණය රැගෙන ආ හැකිය.',
        'හයවන පරිච්ඡේදය — දිනපතා සොබාදහම් සටහන හා සතුට\n\nසෑම දිනකම රාත්‍රී නින්දට පෙර අද දින ඔබ ගෙවත්තේ හෝ පරිසරයේ දුටු ලස්සනම දේ සිහිපත් කර බලන්න. සමහරවිට එය අලුතින් පිපුණු නෙළුම් පොහොට්ටුවක්, අහසේ පියාසර කළ කොක් රෑනක්, හෝ සවස පෑයූ දේදුන්නක් විය හැකිය.\n\nමහා ලෝකයේ විශාල ගැටලු ගැන සිතමින් සිත වෙහෙසවා ගැනීම වෙනුවට, අප අවට ඇති පුංචි පුංචි සුන්දර දේවල් අගය කිරීමට පුරුදු වූ විට ජීවිතය ඉතා රසවත් හා සාමකාමී වේ.\n\nසොබාදහම අපට සෑම දිනකම නොමිලේ ලබා දෙන මේ ආදරණීය තිළිණය සතුටින් භාර ගනිමු!',
      ],
      pagesEn: [
        'Chapter 1 — Petals in Morning Dew\n\nFirst sunlight sparkles softly over jasmine and temple flowers, quieting every hurried thought.',
        'Chapter 2 — Morning Birdsong\n\nListening to garden songbirds with a warm cup of tea fills the heart with gentle cheer.',
        'Chapter 3 — Nurturing New Leaves\n\nWatering a blooming plant brings quiet joy and hope each morning.',
        'Chapter 4 — Cool Shade Breezes\n\nSitting beneath leafy shade gently melts afternoon fatigue.',
        'Chapter 5 — Healing Natural Colors\n\nSoft greens and pastel blooms naturally soothe the eyes and mind.',
        'Chapter 6 — Today\'s Little Wonder\n\nNotice one lovely flower or bird song today and smile.',
      ],
    ),
    _ElderBook(
      id: 'healthy_living_secrets',
      genre: _BookGenre.wellnessNature,
      categorySi: 'සුවබර දිවිය හා සොබාදහම',
      categoryEn: 'Wellness & Nature',
      titleSi: 'සුවබර වැඩිහිටි දිවියක දෛනික රහස්',
      titleEn: 'Daily Habits for Senior Vitality',
      authorSi: 'වෛද්‍ය හා පෝෂණ උපදෙස්',
      authorEn: 'Carevora Wellness Desk',
      readTimeSi: 'පිටු 6 • විනාඩි 5',
      readTimeEn: '6 pages • 5 min read',
      summarySi:
          'වැඩිහිටි සෞඛ්‍යය, ජල පානය, සමබර ආහාර, සැහැල්ලු ව්‍යායාම සහ සුව නින්ද සඳහා සම්පූර්ණ මාර්ගෝපදේශය.',
      summaryEn:
          'Six practical, comforting chapters covering hydration, gentle movement, nutrition, and restful sleep.',
      emoji: '🌿',
      coverGradient: [Color(0xFF0284C7), Color(0xFF0D9488)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — උදෑසන ජල පානයේ මහා වැදගත්කම\n\nඅපගේ ශරීරයෙන් 60% කට වඩා වැඩි ප්‍රමාණයක් සෑදී ඇත්තේ ජලයෙනි. රාත්‍රී නින්ද අතරතුර හුස්ම ගැනීම හා දහදිය මගින් ශරීරයෙන් සැලකිය යුතු ජල ප්‍රමාණයක් ඉවත් වන බැවින්, උදෑසන අවදි වූ විගස මඳ උණුසුම් ජල වීදුරුවක් හිස් බඩට පානය කිරීම සෞඛ්‍යයට ඉතාම වටිනා පුරුද්දකි.\n\nවැඩිහිටි වියේදී බොහෝ විට පිපාසය දැනීම ස්වභාවිකවම තරමක් අඩු විය හැකිය. එබැවින් පිපාසය එනතුරු බලා නොසිට දවස පුරාම කුඩා වේලාවන්හිදී පිරිසිදු ජලය උගුරු කිහිපය බැගින් පානය කිරීම ඉතා වැදගත් වේ.\n\nප්‍රමාණවත් ජලය පානය කිරීමෙන් මලබද්ධය වැළැක්වෙන අතර, වකුගඩු නිරෝගීව තබාගැනීමටත්, දහවල් කාලයේ දැනෙන හිසරදය හා කම්මැලි ගතිය දුරු කිරීමටත් එය මහත් උපකාරයක් වේ.',
        'දෙවන පරිච්ඡේදය — සමබර දේශීය ආහාර වේල හා පෝෂණය\n\nඅපේ පැරණි දේශීය ආහාර රටාව තරම් වැඩිහිටි ශරීරයට හිතකර ආහාර වේලක් තවත් නැත. කුරුට්ට සහිත රතු හාල් බත් ටිකක් සමඟ ගොටුකොළ, මුකුණුවැන්න, කතුරුමුරුංගා හෝ සාරණ වැනි නැවුම් පලා මැල්ලුමක් ආහාරයට එක් කරගැනීමෙන් ශරීරයට අවශ්‍ය යකඩ, කැල්සියම් සහ තන්තු නොඅඩුව ලැබේ.\n\nමාංශපේශී ශක්තිය රැකගැනීම සඳහා පරිප්පු, මුං ඇට, කඩල, බිත්තර හෝ මාළු වැනි ප්‍රෝටීන් බහුල ආහාර දෛනිකව ලබාගැනීම වැදගත්ය. ඊට අමතරව ගස්ලබු, කෙසෙල්, පේර සහ කොමඩු වැනි අලුත් පලතුරු ආහාර වේලට පසු ගැනීම ජීර්ණය පහසු කරයි.\n\nලුණු, සීනි සහ අධික තෙල් සහිත කෑම සීමා කරමින් ඉඟුරු, කහ, සුදුළූණු සහ කරපිංචා වැනි ස්වභාවික කුළුබඩු ආහාරවලට එක් කරගැනීම රුධිර නාල හා හෘදය නිරෝගීව තබා ගනී.',
        'තෙවන පරිච්ඡේදය — සන්ධි හා මාංශපේශී සුවය රකින සැහැල්ලු ව්‍යායාම\n\n“ගලා යන දිය පහර පිරිසිදුය; නිසල ජලය එක තැන පල් වෙයි” යන්න ශරීරයටත් එසේමය. වයස කීය වුවත් සිරුරට ඔරොත්තු දෙන සැහැල්ලු චලනයන් දිනපතා සිදු කිරීමෙන් දණහිස් හා කොන්දේ වේදනා බොහෝ දුරට අඩු කරගත හැකිය.\n\nඋදෑසන හිරු රැස් මෘදු වේලාවේ ගෙවත්තේ හෝ ආරක්ෂිත පාරක මිනිත්තු 15–20ක් සෙමින් ඇවිදීම හෘදයට හා රුධිර සංසරණයට ඉතාම හොඳය. ඇවිදීම අපහසු නම් පුටුවක වාඩි වී උරහිස්, අත් මැණික් කටුව සහ වළලුකර සෙමින් වෘත්තාකාරව කරකැවීමෙන් සන්ධි තදවීම වළක්වා ගත හැකිය.\n\nව්‍යායාම කරන සෑම විටම ශරීරයට වේදනාවක් නොදැනෙන මට්ටමින් සෙමින් හා ප්‍රීතියෙන් කිරීම වඩාත් සුදුසුය.',
        'සිව්වන පරිච්ඡේදය — සිත හා හෘදය සනසන ගැඹුරු හුස්ම අභ්‍යාස\n\nඅප කලබල වූ විට හෝ බියක් දැනුණු විට හුස්ම ගැනීම ඉක්මන් හා කෙටි වේ. එවිට රුධිර පීඩනය හා හෘද ස්පන්දනය ඉහළ යයි. මෙය පාලනය කිරීමට ඇති සරලම හා බලවත්ම ඖෂධය අපේ හුස්ම රැල්ල තුළම තිබේ.\n\nපහසු පුටුවක කොන්ද සෘජුව තබාගෙන හිඳ, දෙනෙත් මෘදුව පියාගෙන තත්පර 4ක් නාසයෙන් සෙමින් හුස්ම ඇතුළට ගන්න. මොහොතක් සන්සුන්ව රඳවා තබා, තත්පර 6ක් පමණ සෙමින් හුස්ම පිට කරන්න. මෙලෙස වාර 5ක් හෝ 6ක් කිරීමෙන් මුළු ස්නායු පද්ධතියම සන්සුන් වේ.\n\nවෛද්‍යවරුන් පවසන පරිදි දිනකට දෙවරක් මෙම සරල හුස්ම ගැනීමේ අභ්‍යාසය කිරීමෙන් රුධිර පීඩනය සමතුලිත වී, හදවතට හා මනසට ගැඹුරු විවේකයක් ලැබේ.',
        'පස්වන පරිච්ඡේදය — මිත්‍රශීලී කතාබහ හා මොළයේ ක්‍රියාකාරීත්වය\n\nශරීරයට ආහාර හා ව්‍යායාම අවශ්‍ය වන්නා සේම, අපේ මොළයටත් ප්‍රීතිමත් සමාජ සබඳතා සහ මානසික ව්‍යායාම අත්‍යවශ්‍ය වේ. තනියම කල්පනා කරමින් සිටින විට මනස විඩාවට පත් වන නමුත්, හිතවතුන් සමඟ සිනහවෙන් කතාබහ කරන විට මොළයේ නව සම්බන්ධතා ගොඩනැඟේ.\n\nපොතක් පතක් කියවීම, පුවත්පතේ ලිපියක් ගැන අදහස් බෙදාගැනීම, කවියක් මතකයෙන් කීම, පැරණි ගීතයක් මිමිනීම හෝ මතක ක්‍රීඩාවක යෙදීම යනු මොළය තරුණව තබාගන්නා අපූරු පුරුදුය.\n\nනිතර සිනහවෙන් සිටින පුද්ගලයෙකුගේ ප්‍රතිශක්තිකරණ පද්ධතියද වඩාත් ශක්තිමත් බව නූතන වෛද්‍ය විද්‍යාව තහවුරු කර ඇත.',
        'හයවන පරිච්ඡේදය — සුවබර රාත්‍රී නින්දක රහස්\n\nවැඩිහිටි ජීවිතයේ හොඳ සෞඛ්‍යය රඳා පවතින්නේ රාත්‍රී සුවදායක නින්ද මතය. නින්දට පැය දෙකකට පමණ පෙර සැහැල්ලු රාත්‍රී ආහාරයක් ගැනීමෙන් බඩ පුරවා දැමීම හා රාත්‍රී අපහසුතා වළක්වා ගත හැකිය.\n\nසවස 5 න් පසු තේ හෝ කෝපි වැනි කැෆේන් අඩංගු පාන වර්ග අඩු කර, රාත්‍රී කාලයේ නිදන කාමරය සිසිල් හා නිහඬව තබා ගැනීම ඉතා වැදගත්ය. නින්දට පෙර දුරකථන තිර දෙස බලා සිටීම වෙනුවට, මිහිරි පිරිත් සජ්ඣායනාවකට හෝ සන්සුන් කතාවකට සවන් දීමෙන් ඇස් පියවෙන නින්දක් ඉක්මනින් ලැබේ.\n\nහෙට දිනය ගැන කිසිදු බරක් හිතේ නොතබා, සතුටින් හා ආරක්ෂිත හැඟීමෙන් නින්දට පිවිසෙමු.',
      ],
      pagesEn: [
        'Chapter 1 — Morning Hydration\n\nBeginning the day with warm water wakes digestion and prevents afternoon tiredness.',
        'Chapter 2 — Balanced Wholesome Meals\n\nFresh greens, whole grains, lentils, and seasonal fruit provide steady daily energy.',
        'Chapter 3 — Gentle Movement\n\nTen minutes of unhurried walking keeps joints comfortable and flexible.',
        'Chapter 4 — Calm Breathing\n\nSlow, unhurried breaths soothe heart rate and ease tension.',
        'Chapter 5 — Social Joy & Reading\n\nWarm conversations and enjoyable reading keep memory sparkling.',
        'Chapter 6 — Peaceful Sleep\n\nLight evening meals and calm music prepare the mind for restorative rest.',
      ],
    ),
    _ElderBook(
      id: 'siripa_gratitude',
      genre: _BookGenre.wellnessNature,
      categorySi: 'සුවබර දිවිය හා සොබාදහම',
      categoryEn: 'Wellness & Nature',
      titleSi: 'සිරිපා හිමිදිරිය හා කෘතඥතා සටහන්',
      titleEn: 'Highland Sunrise & Gratitude Notes',
      authorSi: 'සංචාරක හා මනෝ සුවතා එකතුව',
      authorEn: 'Travel & Gratitude Series',
      readTimeSi: 'පිටු 6 • විනාඩි 5',
      readTimeEn: '6 pages • 5 min read',
      summarySi:
          'මීදුම අතරින් සමනල අඩවියේ හිරු උදාව නැරඹූ සුන්දර මතකයන් සහ සිත සතුටු කරන කෘතඥතා පුරුදු.',
      summaryEn:
          'Nostalgic highland sunrise reflections paired with calming daily gratitude practices.',
      emoji: '🌄',
      coverGradient: [Color(0xFF0F766E), Color(0xFF16A34A)],
      pagesSi: [
        'පළමු පරිච්ඡේදය — සමනල කඳුකරයේ සීතල හා සිත් නිවන නිහඬතාව\n\nශ්‍රී පාද වන්දනාවේ ගමන අපේ බොහෝ දෙනෙකුගේ ජීවිතයේ අමතක නොවන සුන්දරම අත්දැකීම් අතරින් එකකි. නල්ලතන්නියෙන් හෝ රත්නපුර පාරෙන් ඉහළට නඟින විට වළාකුළු පාවෙන කඳු මුදුන් දෙස බලා සිටියදී, ලෝකයේ විශාලත්වය හමුවේ අපේ සිතේ තිබුණු පුංචි කනස්සලු සියල්ල මීදුමේ දිය වී යයි.\n\nදෙපසින් ඇසෙන සීතල දිය ඇලිවල හඬත්, කඳුකරයේ තුරු ලතා අතරින් හමා එන පිරිසිදු සුළඟත් සිතට අපූරු ශක්තියක් ගෙන එයි. පියගැට පෙළ නඟින තරුණ පිරිස් වයස්ගත මව්පියන්ගේ අතින් අල්ලාගෙන “කරුණාවයි, කරුණාවයි!” කියා ධෛර්යය දෙන අයුරු දකින විට දෑසට සතුටු කඳුළක් නැඟෙයි.\n\nඒ ගමන අපට කියා දෙන්නේ කන්ද කොතරම් උස වුවත්, කරුණාවත් සමගියත් ඇති විට ඕනෑම මුදුනකට ළඟා විය හැකි බවයි.',
        'දෙවන පරිච්ඡේදය — අම්බලමේ උණුසුම් තේ කෝප්පය හා සුහද කතා\n\nසීතල රාත්‍රියේ ගමන් විඩාව නිවාගැනීමට ගඟුලතැන්න හෝ සීත ගඟුල අසල අම්බලමක නැවතී, දුම් දමන උණුසුම් ඉඟුරු තේ කෝප්පයක් පානය කළ මොහොත තවමත් දිවට හා හදවතට දැනේ. කිසිදාක හඳුනන්නේ නැති අය පවා නෑදෑයන් මෙන් සිනාසෙමින් තමන් ගෙන ආ කැවිලි, අග්ගලා සහ වතුර බෝතල් බෙදාගන්නා අයුරු හදවත උණුසුම් කරයි.\n\nවයසින් වැඩි අය තම තරුණ කාලයේ කෝඩුකාරයන් ලෙස සිරිපා කරුණා කළ හැටිත්, සමනල වැව හා කැලෑ මංපෙත් ගැනත් රසවත් කතා කියද්දී කාලය ගෙවී යනවා නොදැනේ.\n\nජීවිතයේ වටිනාම සම්පත වන්නේ අප එකතු කළ භාණ්ඩ නොව, මේ ආකාරයෙන් අන් අය සමඟ බෙදාගත් කරුණාවන්ත මොහොතවල් බව එදා රාත්‍රිය අපට සනාථ කරයි.',
        'තෙවන පරිච්ඡේදය — මළුවේ රන්වන් ඉර සේවය\n\nඅලුයම සීතල මැද උඩ මළුවේදී ශ්‍රී පාද පද්මය වැඳ පුදාගෙන, නැගෙනහිර ක්ෂිතිජය දෙස බලා සිටින විට සිදුවන ආශ්චර්යය වචනයෙන් කියා නිම කළ නොහැකිය. පළමුව අඳුරු අහසේ ලා රෝස පැහැති රේඛාවක් මතු වී, ටිකෙන් ටික රන්වන් හා තැඹිලි වර්ණ වලාකුළු අතර පැතිර යයි.\n\nහදිසියේම රන් පාට බෝලයක් මෙන් හිරු මුදුන් වන විට මුළු මළුවෙන්ම “සාධු! සාධු!” නාදය රැව් පිළිරැව් දෙයි. පහළින් පාවෙන සුදු පැහැති වළාකුළු මුහුද මත සමනල කන්දේ ත්‍රිකෝණාකාර සෙවණැල්ල බටහිර අහසේ ඇඳී යන දසුන ලෝකයේ විශ්මයජනකම ස්වභාවික දර්ශනයකි.\n\nරාත්‍රිය කොතරම් අඳුරු හා සීතල වුවත්, ඉවසීමෙන් බලා සිටින විට උදෑසන හිරු ආලෝකය නියතවම පායන බව “ඉර සේවය” අපට සදාකාලිකව පසක් කරයි.',
        'සිව්වන පරිච්ඡේදය — ආපසු හැරී බලන සතුටු මතක ගොන්න\n\nසිරිපා කඳු මුදුනේ සිට පහළින් පෙනෙන කෙත්වතු, වැව් සහ ගම්මාන දෙස බලන විට අපගේම දිගු ජීවිත ගමන දෙස ආපසු හැරී බැලීමට සිතක් පහළ වේ. අපි කුඩා කාලයේ පාසල් ගිය හැටි, වගකීම් ඉටු කළ හැටි, දරුවන් උස්මහත් කළ හැටි සහ අභියෝග ජයගත් හැටි මහත් අභිමානයෙන් සිහිපත් කළ හැකිය.\n\nමඟ වැටුණු ගල් කැට වගේ ජීවිතයේ දුෂ්කර අවස්ථා තිබුණත්, ඒ සියල්ල මැදින් අප අද මේ සන්සුන් ස්ථානයට පැමිණ ඇත. අප ලැබූ ආදරය, මිතුරුකම්, සහ අපෙන් අන් අයට සිදු වූ යහපත මහා සම්පතකි.\n\nඅපේ ජීවිත කතාවේ සෑම පරිච්ඡේදයක් ගැනම ආදරයෙන් හා ස්තුතිවන්තව සිතා බැලීමට මොහොතක් වෙන් කරමු.',
        'පස්වන පරිච්ඡේදය — සිත සුවපත් කරන කෘතඥතා දිනපොත\n\nමනෝ විද්‍යාඥයින් පවසන පරිදි මිනිස් සිතේ කනස්සල්ල දුරු කර ප්‍රීතිය වැඩි කරන සරලම පුරුද්ද “කෘතඥතාව” (Gratitude) පුරුදු කිරීමයි. අප සතුව නැති දේවල් ගැන සිතනවාට වඩා, අපට දැනටමත් ලැබී ඇති ආශිර්වාද ගණන් කිරීමට පුරුදු වෙමු.\n\nසෑම දිනකම රාත්‍රී නින්දට පෙර හිතෙන් හෝ කුඩා පොතක “අද දින මට සතුට ගෙන දුන් කුඩා දේවල් 3ක්” සටහන් කර බලන්න: උදෑසන රසවත් තේ කෝප්පය, දරුවෙකුගෙන් ලැබුණු දුරකථන ඇමතුම, නැතහොත් මිදුලේ පිපුණු මලක්!\n\nසති කිහිපයක් මෙය කරන විට අපේ මනස සැමවිටම ජීවිතයේ හොඳ පැත්ත දැකීමට හුරු වන අතර මුහුණේ නොමැකෙන සිනහවක් රැඳෙනු ඇත.',
        'හයවන පරිච්ඡේදය — සෑම හිමිදිරියකම නව බලාපොරොත්තුව\n\nසිරිපා කන්ද බැස පහළට එද්දී දැනෙන සැහැල්ලුව මෙන්, ජීවිතයේ සෑම දවසක්ම නැවුම් බලාපොරොත්තුවකින් පිළිගැනීමට අපට හැකියාව ඇත. වයස යනු හුදු ඉලක්කමක් පමණි; සිතේ තරුණ බව රඳා පවතින්නේ අලුත් දේ ඉගෙනීමටත්, ආදරය බෙදාගැනීමටත් ඇති කැමැත්ත මතය.\n\n“හෙට උදෑසනත් තවත් සුන්දර ඉර සේවයක් අප වෙනුවෙන් පායා එනු ඇත!” යන සුබවාදී සිතුවිල්ලෙන් අද දවස සතුටින් අවසන් කරමු.\n\nඔබ සැමට නිදුක් නිරෝගී, සැහැල්ලු හා ප්‍රීතිමත් දිවියක් ප්‍රාර්ථනා කරමු!',
      ],
      pagesEn: [
        'Chapter 1 — Above the Clouds\n\nHighland mist drifting silently across peaks puts everyday worries gently into perspective.',
        'Chapter 2 — Warm Tea & Kind Company\n\nShared cups of tea among friends turn chilly nights into glowing memories.',
        'Chapter 3 — Golden Sunrise\n\nRose and amber ribbons across the eastern sky promise fresh hope every morning.',
        'Chapter 4 — Treasures of Experience\n\nA rich life full of family, friendships, and stories deserves warm celebration.',
        'Chapter 5 — Three Daily Blessings\n\nRemembering three good moments each evening keeps the heart calm and grateful.',
        'Chapter 6 — Tomorrow\'s Light\n\nEvery dawn brings gentle new beauty waiting to be enjoyed.',
      ],
    ),
  ];

  static const List<_NewspaperArticle> _newspaperArticles = [
    _NewspaperArticle(
      id: 'positive_community',
      sectionSi: 'රටේ යහපත් පුවත්',
      sectionEn: 'POSITIVE COMMUNITY',
      headlineSi: 'වැඩිහිටි ප්‍රජා උද්‍යාන හා සුහද හමු ව්‍යාප්ත වෙයි',
      headlineEn: 'Senior Garden Clubs & Morning Tea Gatherings Flourish',
      bodySi:
          'ප්‍රදේශ කිහිපයකම වැඩිහිටි සුහද සමාජ මගින් උදෑසන මල් වගා හා කතාබහ වැඩසටහන් සාර්ථකව පවත්වා ඇත. එමගින් මානසික සතුට හා මිත්‍රශීලී බව ඉහළ ගොස් ඇති බව වාර්තා වේ.',
      bodyEn:
          'Neighborhood senior clubs report wonderful smiles and stronger friendships thanks to morning garden walks and storytelling tea circles.',
      icon: LucideIcons.sprout,
      accent: Color(0xFF059669),
      bgTint: Color(0xFFECFDF5),
    ),
    _NewspaperArticle(
      id: 'health_column',
      sectionSi: 'සෞඛ්‍ය හා පෝෂණ තීරුව',
      sectionEn: 'HEALTH & NUTRITION',
      headlineSi: 'උදෑසන කොළ කැඳ සහ සමබර ජල පානයේ ගුණ',
      headlineEn: 'Herbal Porridge & Steady Hydration Boost Morning Energy',
      bodySi:
          'කරපිංචා, හාතාවාරිය හෝ ගොටුකොළ කැඳ කෝප්පයක් උදෑසන ආහාරයට එක් කරගැනීම ප්‍රතිශක්තිය හා ජීර්ණ සුවය සඳහා ඉතා හිතකර බව පෝෂණවේදීන් පෙන්වා දෙයි.',
      bodyEn:
          'Nutritionists highlight that traditional leafy herbal porridge and regular glasses of water support steady digestion and alertness.',
      icon: LucideIcons.heartPulse,
      accent: Color(0xFF0284C7),
      bgTint: Color(0xFFF0F9FF),
    ),
    _NewspaperArticle(
      id: 'nature_weather',
      sectionSi: 'කාලගුණය හා පරිසරය',
      sectionEn: 'NATURE WATCH',
      headlineSi: 'සෞම්‍ය හිරු එළිය හා ප්‍රසන්න සුළං ප්‍රවාහයක්',
      headlineEn: 'Mild Morning Sunshine & Gentle Breezes Expected',
      bodySi:
          'අද දිනය පුරා ප්‍රසන්න උදෑසන කාලගුණයක් පවතින අතර උදේ වරුවේ මද වේලාවක් එළිමහනේ සිටීම විටමින් D ලබා ගැනීමට ඉතා සුදුසු බව සඳහන් වේ.',
      bodyEn:
          'Calm morning sunshine makes today ideal for a few peaceful minutes near a window or garden bench.',
      icon: LucideIcons.sun,
      accent: Color(0xFFD97706),
      bgTint: Color(0xFFFFFBEB),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadBookmarks();
    ElderActivityTelemetryService.loadFromStorage();
    _telemetryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final auth = ref.read(authProvider).state;
      if (auth.isElder) {
        ElderActivityTelemetryService.recordEngagedSeconds(
          residentId: auth.residentId,
          residentName: auth.userName,
          activity: ElderActivityType.reading,
          token: auth.token,
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final isSinhala = ref.read(languageProvider).isSinhala;
      _speak(
        isSinhala
            ? 'සිත සනසන කියවීම් මැදිරියට සාදරයෙන් පිළිගන්නවා. ආගමික, සාහිත්‍ය, දේශපාලන හෝ සුවතා පොත් වෙන වෙනම තෝරාගෙන සම්පූර්ණයෙන් කියවන්න.'
            : 'Welcome to the reading lounge. Browse separate shelves for religious, literature, politics & history, and wellness books.',
        isSinhala: isSinhala,
      );
    });
  }

  @override
  void dispose() {
    _telemetryTimer?.cancel();
    ElderActivityTelemetryService.flushToStorage();
    _discoverSearchController?.dispose();
    TtsService.instance.stop();
    super.dispose();
  }

  List<_ElderBook> get _allAvailableBooks => [
        ..._safeDiscoveredBooks,
        ..._libraryBooks,
      ];

  _BookGenre _genreFromName(String name) {
    for (final g in _BookGenre.values) {
      if (g.name == name) return g;
    }
    return _BookGenre.wellnessNature;
  }

  Future<void> _loadBookmarks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList('carevora_bookmarked_books') ?? [];
      final completed = prefs.getStringList('carevora_completed_books') ?? [];
      final discoveredJson = prefs.getString('carevora_discovered_books_v2');
      final loadedDiscovered = <_ElderBook>[];
      if (discoveredJson != null && discoveredJson.isNotEmpty) {
        final list = jsonDecode(discoveredJson) as List<dynamic>;
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            loadedDiscovered.add(_bookFromJson(item));
          }
        }
      }
      final extraSiRaw = prefs.getString('carevora_extra_pages_si_v3');
      final extraEnRaw = prefs.getString('carevora_extra_pages_en_v3');
      final loadedExtraSi = <String, List<String>>{};
      final loadedExtraEn = <String, List<String>>{};
      if (extraSiRaw != null && extraSiRaw.isNotEmpty) {
        final map = jsonDecode(extraSiRaw) as Map<String, dynamic>;
        map.forEach((k, v) {
          loadedExtraSi[k] =
              (v as List<dynamic>? ?? []).map((e) => e.toString()).toList();
        });
      }
      if (extraEnRaw != null && extraEnRaw.isNotEmpty) {
        final map = jsonDecode(extraEnRaw) as Map<String, dynamic>;
        map.forEach((k, v) {
          loadedExtraEn[k] =
              (v as List<dynamic>? ?? []).map((e) => e.toString()).toList();
        });
      }
      if (mounted) {
        setState(() {
          _bookmarkedIds = saved.toSet();
          _completedBookIds = completed.toSet();
          _discoveredBooks = loadedDiscovered;
          _extraPagesSiByBookId = loadedExtraSi;
          _extraPagesEnByBookId = loadedExtraEn;
        });
      }
    } catch (_) {}
  }

  Map<String, dynamic> _bookToJson(_ElderBook book) => {
        'id': book.id,
        'genre': book.genre.name,
        'categorySi': book.categorySi,
        'categoryEn': book.categoryEn,
        'titleSi': book.titleSi,
        'titleEn': book.titleEn,
        'authorSi': book.authorSi,
        'authorEn': book.authorEn,
        'readTimeSi': book.readTimeSi,
        'readTimeEn': book.readTimeEn,
        'summarySi': book.summarySi,
        'summaryEn': book.summaryEn,
        'emoji': book.emoji,
        'pagesSi': book.pagesSi,
        'pagesEn': book.pagesEn,
      };

  _ElderBook _bookFromJson(Map<String, dynamic> m) {
    final g = _genreFromName((m['genre'] ?? '').toString());
    return _ElderBook(
      id: (m['id'] ?? '').toString(),
      genre: g,
      categorySi: (m['categorySi'] ?? _genreTitle(g, true)).toString(),
      categoryEn: (m['categoryEn'] ?? _genreTitle(g, false)).toString(),
      titleSi: (m['titleSi'] ?? '').toString(),
      titleEn: (m['titleEn'] ?? '').toString(),
      authorSi: (m['authorSi'] ?? 'විශ්ව දැනුම් එකතුව').toString(),
      authorEn: (m['authorEn'] ?? 'Online Library').toString(),
      readTimeSi: (m['readTimeSi'] ?? 'විනාඩි 5 කියවීම').toString(),
      readTimeEn: (m['readTimeEn'] ?? '5 min read').toString(),
      summarySi: (m['summarySi'] ?? '').toString(),
      summaryEn: (m['summaryEn'] ?? '').toString(),
      emoji: (m['emoji'] ?? _genreEmoji(g)).toString(),
      coverGradient: _genreGradient(g),
      pagesSi: (m['pagesSi'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      pagesEn: (m['pagesEn'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  String _genreTitle(_BookGenre genre, bool isSinhala) {
    switch (genre) {
      case _BookGenre.religious:
        return isSinhala ? 'ආගමික හා ධර්ම පොත්' : 'Religious & Dharma';
      case _BookGenre.literature:
        return isSinhala
            ? 'සිංහල සාහිත්‍යය (කුමාරතුංග මුනිදාස ආදී)'
            : 'Literature & Classics';
      case _BookGenre.politicsHistory:
        return isSinhala
            ? 'දේශපාලන හා ඉතිහාස පොත්'
            : 'Politics & History';
      case _BookGenre.wellnessNature:
        return isSinhala
            ? 'සුවබර දිවිය හා සොබාදහම'
            : 'Wellness & Nature';
    }
  }

  String _genreEmoji(_BookGenre genre) {
    switch (genre) {
      case _BookGenre.religious:
        return '🪷';
      case _BookGenre.literature:
        return '📚';
      case _BookGenre.politicsHistory:
        return '🏛️';
      case _BookGenre.wellnessNature:
        return '🌿';
    }
  }

  List<Color> _genreGradient(_BookGenre genre) {
    switch (genre) {
      case _BookGenre.religious:
        return const [Color(0xFFB45309), Color(0xFFD97706)];
      case _BookGenre.literature:
        return const [Color(0xFF6D28D9), Color(0xFF9333EA)];
      case _BookGenre.politicsHistory:
        return const [Color(0xFF1D4ED8), Color(0xFF1E3A8A)];
      case _BookGenre.wellnessNature:
        return const [Color(0xFF059669), Color(0xFF0D9488)];
    }
  }

  IconData _genreIcon(_BookGenre genre) {
    switch (genre) {
      case _BookGenre.religious:
        return LucideIcons.sparkles;
      case _BookGenre.literature:
        return LucideIcons.bookOpenCheck;
      case _BookGenre.politicsHistory:
        return LucideIcons.landmark;
      case _BookGenre.wellnessNature:
        return LucideIcons.leaf;
    }
  }

  Future<void> _saveDiscoveredBooks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(
        _safeDiscoveredBooks.take(16).map(_bookToJson).toList(),
      );
      await prefs.setString('carevora_discovered_books_v2', encoded);
    } catch (_) {}
  }

  Future<void> _markBookCompleted(String id) async {
    final current = _safeCompletedIds;
    if (current.contains(id)) return;
    final updated = {...current, id};
    setState(() => _completedBookIds = updated);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'carevora_completed_books',
        updated.toList(),
      );
    } catch (_) {}
  }

  List<String> _splitTextIntoPages(String rawText) {
    final clean = rawText
        .replaceAll(RegExp(r'\s+\n'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    if (clean.isEmpty) return [''];
    if (clean.length <= 580) return [clean];

    final pages = <String>[];
    final paragraphs = clean.split(RegExp(r'\n+'));
    final buffer = StringBuffer();
    for (final para in paragraphs) {
      final p = para.trim();
      if (p.isEmpty) continue;
      if (buffer.isNotEmpty && buffer.length + p.length > 580) {
        pages.add(buffer.toString().trim());
        buffer.clear();
      }
      if (buffer.isNotEmpty) buffer.write('\n\n');
      buffer.write(p);
    }
    if (buffer.isNotEmpty) {
      pages.add(buffer.toString().trim());
    }
    return pages.isEmpty ? [clean] : pages;
  }

  Future<void> _fetchFreshBooks({
    required String query,
    required bool isSinhala,
    _BookGenre genre = _BookGenre.literature,
  }) async {
    if (_safeLoadingBooks) return;
    setState(() {
      _isLoadingFreshBooks = true;
      _discoverStatusNote = null;
    });

    final added = <_ElderBook>[];
    final langCode = isSinhala ? 'si' : 'en';
    final existingIds = _allAvailableBooks.map((b) => b.id).toSet();

    try {
      final searchUri = Uri.parse(
        'https://$langCode.wikipedia.org/w/api.php'
        '?action=query&generator=search&gsrsearch=${Uri.encodeQueryComponent(query)}'
        '&gsrlimit=4&prop=extracts&explaintext=1&exchars=7500'
        '&format=json&origin=*',
      );
      final res = await http.get(searchUri).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
        final pagesMap =
            (jsonMap['query'] as Map<String, dynamic>?)?['pages']
                as Map<String, dynamic>?;
        if (pagesMap != null) {
          for (final entry in pagesMap.values) {
            final page = entry as Map<String, dynamic>;
            final title = (page['title'] ?? '').toString().trim();
            final extract = (page['extract'] ?? '').toString().trim();
            final id = 'wiki_${langCode}_${page['pageid'] ?? title.hashCode}';
            if (title.isNotEmpty &&
                extract.length > 120 &&
                !existingIds.contains(id)) {
              existingIds.add(id);
              final splitPages = _splitTextIntoPages(extract);
              added.add(
                _ElderBook(
                  id: id,
                  genre: genre,
                  categorySi: _genreTitle(genre, true),
                  categoryEn: _genreTitle(genre, false),
                  titleSi: title,
                  titleEn: title,
                  authorSi: 'විකිපීඩියා සම්පූර්ණ ලිපිය',
                  authorEn: 'Complete Online Reader',
                  readTimeSi:
                      'පිටු ${splitPages.length} • විනාඩි ${splitPages.length + 1}',
                  readTimeEn:
                      '${splitPages.length} pages • ${splitPages.length + 1} min',
                  summarySi: extract.length > 140
                      ? '${extract.substring(0, 140)}...'
                      : extract,
                  summaryEn: extract.length > 140
                      ? '${extract.substring(0, 140)}...'
                      : extract,
                  emoji: _genreEmoji(genre),
                  coverGradient: _genreGradient(genre),
                  pagesSi: splitPages,
                  pagesEn: splitPages,
                ),
              );
            }
          }
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _isLoadingFreshBooks = false;
        if (added.isNotEmpty) {
          _discoveredBooks = [...added, ..._safeDiscoveredBooks];
          _selectedCategoryKey = genre.name;
          _discoverStatusNote = isSinhala
              ? '✨ "${_genreTitle(genre, true)}" අංශයට සම්පූර්ණ පොත්/ලිපි ${added.length} ක් එකතු කළා!'
              : '✨ Added ${added.length} complete reads to ${_genreTitle(genre, false)}!';
        } else {
          _discoverStatusNote = isSinhala
              ? 'අන්තර්ජාලයෙන් අමතර ලිපි ලැබුණේ නැත — පහළ වර්ගීකරණය කළ සම්පූර්ණ පොත් කියවන්න.'
              : 'Could not reach online feed — enjoy our categorized multi-page books below.';
        }
      });
      if (added.isNotEmpty) {
        _saveDiscoveredBooks();
        _speak(
          isSinhala
              ? '${_genreTitle(genre, true)} අංශයට අලුත් පොත් ${added.length} ක් එකතු කළා.'
              : 'Added ${added.length} new books.',
          isSinhala: isSinhala,
        );
      }
    }
  }

  Future<void> _fetchLiveNewspaperStories(bool isSinhala) async {
    if (_safeLoadingNews) return;
    setState(() => _isLoadingFreshNews = true);

    final fetched = <_NewspaperArticle>[];
    try {
      final now = DateTime.now().toUtc();
      final y = now.year.toString().padLeft(4, '0');
      final m = now.month.toString().padLeft(2, '0');
      final d = now.day.toString().padLeft(2, '0');
      final uri = Uri.parse(
        'https://en.wikipedia.org/api/rest_v1/feed/featured/$y/$m/$d',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 9));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final tfa = data['tfa'] as Map<String, dynamic>?;
        if (tfa != null) {
          final title = (tfa['normalizedtitle'] ?? tfa['title'] ?? '')
              .toString()
              .trim();
          final extract = (tfa['extract'] ?? '').toString().trim();
          if (title.isNotEmpty && extract.isNotEmpty) {
            fetched.add(
              _NewspaperArticle(
                id: 'live_tfa',
                sectionSi: 'ලෝක විශේෂාංගය (අද)',
                sectionEn: 'FEATURED TODAY',
                headlineSi: title,
                headlineEn: title,
                bodySi: extract,
                bodyEn: extract,
                icon: LucideIcons.globe,
                accent: const Color(0xFF7C3AED),
                bgTint: const Color(0xFFFAF5FF),
              ),
            );
          }
        }
        final onThisDay = data['onthisday'] as List<dynamic>?;
        if (onThisDay != null && onThisDay.isNotEmpty) {
          final firstEvent = onThisDay.first as Map<String, dynamic>;
          final year = (firstEvent['year'] ?? '').toString();
          final eventText = (firstEvent['text'] ?? '').toString().trim();
          if (eventText.isNotEmpty) {
            fetched.add(
              _NewspaperArticle(
                id: 'live_onthisday',
                sectionSi: 'ඉතිහාසයේ අද දවස',
                sectionEn: 'ON THIS DAY IN HISTORY',
                headlineSi: year.isNotEmpty
                    ? '$year වසරේ අද වැනි දිනක'
                    : 'Today in History',
                headlineEn:
                    year.isNotEmpty ? 'In $year On This Day' : 'On This Day',
                bodySi: eventText,
                bodyEn: eventText,
                icon: LucideIcons.landmark,
                accent: const Color(0xFF0D9488),
                bgTint: const Color(0xFFF0FDFA),
              ),
            );
          }
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _isLoadingFreshNews = false;
        if (fetched.isNotEmpty) {
          _liveNewsArticles = fetched;
        }
      });
      if (fetched.isNotEmpty) {
        _speak(
          isSinhala
              ? 'අද දවසේ නවතම විශේෂාංග පුවත් එකතු කළා.'
              : 'Today\'s live featured stories updated.',
          isSinhala: isSinhala,
        );
      }
    }
  }

  Future<void> _toggleBookmark(String id) async {
    setState(() {
      if (_bookmarkedIds.contains(id)) {
        _bookmarkedIds.remove(id);
      } else {
        _bookmarkedIds.add(id);
      }
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'carevora_bookmarked_books',
        _bookmarkedIds.toList(),
      );
    } catch (_) {}
  }

  Future<void> _speak(String text, {bool? isSinhala, String? articleId}) async {
    final si = isSinhala ?? ref.read(languageProvider).isSinhala;
    if (mounted) {
      setState(() {
        _isSpeaking = true;
        _readingArticleId = articleId;
      });
    }
    await TtsService.instance.speak(text, isSinhala: si);
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _readingArticleId = null;
      });
    }
  }

  void _stopVoice() {
    TtsService.instance.stop();
    if (mounted) {
      setState(() {
        _isSpeaking = false;
        _readingArticleId = null;
      });
    }
  }

  String _formatTodayDate(bool isSinhala) {
    final now = DateTime.now();
    if (isSinhala) {
      const months = [
        'ජනවාරි',
        'පෙබරවාරි',
        'මාර්තු',
        'අප්‍රේල්',
        'මැයි',
        'ජූනි',
        'ජූලි',
        'අගෝස්තු',
        'සැප්තැම්බර්',
        'ඔක්තෝබර්',
        'නොවැම්බර්',
        'දෙසැම්බර්',
      ];
      return '${now.year} ${months[now.month - 1]} ${now.day}';
    }
    const monthsEn = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${monthsEn[now.month - 1]} ${now.day}, ${now.year}';
  }

  @override
  Widget build(BuildContext context) {
    final isSinhala = ref.watch(languageProvider).isSinhala;

    return Scaffold(
      backgroundColor: AppColors.page,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1160),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeroHeader(context, isSinhala),
                const SizedBox(height: 18),
                if (_openBook != null)
                  _buildBookReaderView(_openBook!, isSinhala)
                else ...[
                  _buildModeSwitcher(isSinhala),
                  const SizedBox(height: 20),
                  if (_activeTab == _ReadingLoungeTab.books)
                    _buildBooksLibraryView(isSinhala)
                  else
                    _buildNewspaperView(isSinhala),
                ],
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // HERO HEADER
  // =========================================================================
  Widget _buildHeroHeader(BuildContext context, bool isSinhala) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF2E1065),
            Color(0xFF5B21B6),
            Color(0xFF7C3AED),
            Color(0xFF0F766E),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4C1D95).withValues(alpha: 0.24),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 14,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Material(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: () {
                    _stopVoice();
                    if (_openBook != null) {
                      setState(() => _openBook = null);
                    } else {
                      context.go('/dashboard/elder-home');
                    }
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.arrowLeft,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          _openBook != null
                              ? (isSinhala ? 'පොත් වෙත' : 'Library')
                              : (isSinhala ? 'මුල් පිටුවට' : 'Home'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isSinhala
                        ? '📖 සිත සනසන කියවීම් මැදිරිය'
                        : '📖 Calm Reading & Morning Paper',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isSinhala
                        ? 'ආගමික, සාහිත්‍ය, දේශපාලන හා සුවතා පොත් වෙනම රාක්ක වලින් සම්පූර්ණයෙන් කියවන්න'
                        : 'Browse organized shelves: Religious, Literature, Politics & History, and Wellness',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.90),
                    ),
                  ),
                ],
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.30),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _fontSizeChip('A-', 16.0),
                    _fontSizeChip('A', 18.0),
                    _fontSizeChip('A+', 22.0),
                  ],
                ),
              ),
              if (_isSpeaking) ...[
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: _stopVoice,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  icon: const Icon(LucideIcons.volumeX, size: 16),
                  label: Text(
                    isSinhala ? 'නවතන්න' : 'Stop',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _fontSizeChip(String label, double size) {
    final active = _readerFontSize == size;
    return InkWell(
      onTap: () => setState(() => _readerFontSize = size),
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: active ? AppColors.primaryDeep : Colors.white,
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // MODE SWITCHER
  // =========================================================================
  Widget _buildModeSwitcher(bool isSinhala) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildModeTabButton(
              selected: _activeTab == _ReadingLoungeTab.books,
              icon: LucideIcons.bookOpen,
              label: isSinhala
                  ? '📚 වර්ගීකරණය කළ පොත් රාක්ක'
                  : '📚 Categorized Book Shelves',
              onTap: () {
                _stopVoice();
                setState(() => _activeTab = _ReadingLoungeTab.books);
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildModeTabButton(
              selected: _activeTab == _ReadingLoungeTab.newspaper,
              icon: LucideIcons.newspaper,
              label: isSinhala
                  ? '📰 දවසේ පත්තරේ (Daily Paper)'
                  : "📰 Today's Morning Newspaper",
              onTap: () {
                _stopVoice();
                setState(() => _activeTab = _ReadingLoungeTab.newspaper);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeTabButton({
    required bool selected,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          gradient: selected ? AppColors.primaryGradient : null,
          color: selected ? null : Colors.transparent,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? Colors.white : AppColors.body,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : AppColors.navy,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 1: SEPARATED GENRE SHELVES + RECOMMENDED + FULL BOOK DISCOVERY
  // =========================================================================
  Widget _buildBooksLibraryView(bool isSinhala) {
    final allBooks = _allAvailableBooks;
    final completedIds = _safeCompletedIds;
    final unreadBooks =
        allBooks.where((b) => !completedIds.contains(b.id)).toList();

    // Pick 1 unread suggestion across distinct genres so recommendations stay balanced!
    final recommended = <_ElderBook>[];
    for (final g in _BookGenre.values) {
      final candidate = (unreadBooks.isNotEmpty ? unreadBooks : allBooks)
          .where((b) => b.genre == g)
          .cast<_ElderBook?>()
          .firstWhere((_) => true, orElse: () => null);
      if (candidate != null && recommended.length < 3) {
        recommended.add(candidate);
      }
    }

    final categories = <String, String>{
      'all': isSinhala
          ? 'සියලුම අංශ (${allBooks.length})'
          : 'All Shelves (${allBooks.length})',
      _BookGenre.religious.name:
          isSinhala ? '🪷 ආගමික පොත්' : '🪷 Religious & Dharma',
      _BookGenre.literature.name: isSinhala
          ? '📚 සාහිත්‍ය (කුමාරතුංග මුනිදාස)'
          : '📚 Literature & Classics',
      _BookGenre.politicsHistory.name: isSinhala
          ? '🏛️ දේශපාලන හා ඉතිහාසය'
          : '🏛️ Politics & History',
      _BookGenre.wellnessNature.name:
          isSinhala ? '🌿 සුවතාව හා සොබාදහම' : '🌿 Wellness & Nature',
      'saved': isSinhala
          ? '❤️ සුරැකි (${_bookmarkedIds.length})'
          : '❤️ Saved (${_bookmarkedIds.length})',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Balanced Unread Suggestions Strip
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFFAF5FF), Color(0xFFF0FDF4)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.lilac, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      LucideIcons.sparkles,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSinhala
                              ? '✨ අද ඔබට විශේෂයෙන් යෝජිත සම්පූර්ණ පොත්'
                              : '✨ Suggested Complete Books for Today',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isSinhala
                              ? 'සෑම පොතක්ම පරිච්ඡේද 6–7 කින් යුක්තව සම්පූර්ණයෙන් කියවිය හැක'
                              : 'Each book includes full 6–7 page chapters from start to finish',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.body,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 860) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: recommended
                          .map(
                            (b) => Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: b == recommended.last ? 0 : 14,
                                ),
                                child: _buildFeaturedBookTile(b, isSinhala),
                              ),
                            ),
                          )
                          .toList(),
                    );
                  }
                  return Column(
                    children: recommended
                        .map(
                          (b) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _buildFeaturedBookTile(b, isSinhala),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 2. Genre-Separated Online Book Discovery Bar
        _buildDiscoverFreshBooksCard(isSinhala),
        const SizedBox(height: 20),

        // 3. Genre Filter Pills (No Mixing!)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: categories.entries.map((entry) {
            final selected = _selectedCategoryKey == entry.key;
            return InkWell(
              onTap: () => setState(() => _selectedCategoryKey = entry.key),
              borderRadius: BorderRadius.circular(99),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
                decoration: BoxDecoration(
                  color: selected ? AppColors.primary : Colors.white,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: selected ? AppColors.primary : AppColors.border,
                    width: 1.4,
                  ),
                ),
                child: Text(
                  entry.value,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.navy,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 22),

        // 4. Separate Genre Shelves (Never mixed together!)
        if (_selectedCategoryKey == 'saved') ...[
          _buildSingleBookGrid(
            allBooks.where((b) => _bookmarkedIds.contains(b.id)).toList(),
            isSinhala,
            emptyText: isSinhala
                ? 'තවම පොත් කිසිවක් සුරැකි ලැයිස්තුවට එකතු කර නැත. කැමති පොතක ❤️ ඔබන්න.'
                : 'No saved books yet. Tap the heart icon on any book you enjoy.',
          ),
        ] else if (_selectedCategoryKey == 'all') ...[
          for (final genre in _BookGenre.values) ...[
            _buildGenreShelfSection(
              genre: genre,
              books: allBooks.where((b) => b.genre == genre).toList(),
              isSinhala: isSinhala,
            ),
            const SizedBox(height: 24),
          ],
        ] else ...[
          for (final genre in _BookGenre.values)
            if (genre.name == _selectedCategoryKey)
              _buildGenreShelfSection(
                genre: genre,
                books: allBooks.where((b) => b.genre == genre).toList(),
                isSinhala: isSinhala,
              ),
        ],
      ],
    );
  }

  Widget _buildGenreShelfSection({
    required _BookGenre genre,
    required List<_ElderBook> books,
    required bool isSinhala,
  }) {
    final gradient = _genreGradient(genre);
    final accent = gradient.first;
    final title = _genreTitle(genre, isSinhala);
    final emoji = _genreEmoji(genre);
    final icon = _genreIcon(genre);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: accent.withValues(alpha: 0.28),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.06),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: gradient),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '$emoji $title',
                  style: const TextStyle(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w900,
                    color: AppColors.navy,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  isSinhala ? 'පොත් ${books.length}' : '${books.length} books',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _buildSingleBookGrid(
          books,
          isSinhala,
          emptyText: isSinhala
              ? 'මෙම අංශයට පොත් එකතු කරන්න.'
              : 'Add books to this shelf.',
        ),
      ],
    );
  }

  Widget _buildSingleBookGrid(
    List<_ElderBook> books,
    bool isSinhala, {
    required String emptyText,
  }) {
    if (books.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
        ),
        alignment: Alignment.center,
        child: Text(
          emptyText,
          style: const TextStyle(fontSize: 14.5, color: AppColors.body),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 940
            ? 3
            : (constraints.maxWidth >= 600 ? 2 : 1);
        const spacing = 16.0;
        final tileWidth = (constraints.maxWidth - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: books
              .map(
                (book) => SizedBox(
                  width: tileWidth,
                  child: _buildLibraryBookCard(book, isSinhala),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildDiscoverFreshBooksCard(bool isSinhala) {
    final genreButtons = [
      (
        _BookGenre.religious,
        isSinhala ? 'බුදු දහම හා ජාතක කතා' : 'Buddhism & Jataka Tales',
        isSinhala ? '🪷 ආගමික පොත් ගෙන්වන්න' : '🪷 More Religious',
      ),
      (
        _BookGenre.literature,
        isSinhala
            ? 'කුමාරතුංග මුනිදාස සිංහල සාහිත්‍යය'
            : 'Kumaratunga Munidasa Literature',
        isSinhala ? '📚 සාහිත්‍ය පොත් ගෙන්වන්න' : '📚 More Literature',
      ),
      (
        _BookGenre.politicsHistory,
        isSinhala
            ? 'ශ්‍රී ලංකාවේ දේශපාලනය හා ඉතිහාසය'
            : 'Sri Lanka Politics & History',
        isSinhala ? '🏛️ දේශපාලන පොත් ගෙන්වන්න' : '🏛️ More Politics',
      ),
      (
        _BookGenre.wellnessNature,
        isSinhala ? 'සොබාදහම හා සෞඛ්‍යය' : 'Nature & Wellness',
        isSinhala ? '🌿 සුවතා පොත් ගෙන්වන්න' : '🌿 More Wellness',
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0D9488).withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFCCFBF1),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(
                  LucideIcons.globe,
                  size: 19,
                  color: Color(0xFF0F766E),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSinhala
                          ? 'තවත් සම්පූර්ණ පොත් හා ලිපි ගෙන්වාගන්න (අංශය අනුව)'
                          : 'Discover More Complete Reads by Shelf',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    Text(
                      isSinhala
                          ? 'ඔබ කැමති අංශයේ බොත්තම ඔබන්න — නැතිනම් නමක් ලියා සොයන්න'
                          : 'Tap a shelf button below or search any topic for full multi-page reads',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (_safeLoadingBooks)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _safeSearchController,
                  decoration: InputDecoration(
                    hintText: isSinhala
                        ? 'මාතෘකාවක් ලියන්න (උදා: කුමාරතුංග මුනිදාස, සීගිරිය, ප්‍රජාතන්ත්‍රවාදය)...'
                        : 'Search any topic (e.g. Munidasa, Democracy, Sigiriya)...',
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    filled: true,
                    fillColor: AppColors.page,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                  ),
                  onSubmitted: (val) {
                    if (val.trim().isNotEmpty) {
                      _fetchFreshBooks(
                        query: val.trim(),
                        isSinhala: isSinhala,
                        genre: _BookGenre.literature,
                      );
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: _safeLoadingBooks
                    ? null
                    : () {
                        final q = _safeSearchController.text.trim();
                        _fetchFreshBooks(
                          query: q.isEmpty
                              ? (isSinhala ? 'කුමාරතුංග මුනිදාස' : 'Sri Lanka')
                              : q,
                          isSinhala: isSinhala,
                          genre: _BookGenre.literature,
                        );
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  isSinhala ? 'සොයන්න' : 'Search',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: genreButtons.map((item) {
              return ActionChip(
                backgroundColor: _genreGradient(item.$1).first.withValues(
                  alpha: 0.09,
                ),
                side: BorderSide(
                  color: _genreGradient(item.$1).first.withValues(alpha: 0.30),
                ),
                label: Text(
                  item.$3,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: _genreGradient(item.$1).first,
                  ),
                ),
                onPressed: _safeLoadingBooks
                    ? null
                    : () => _fetchFreshBooks(
                          query: item.$2,
                          isSinhala: isSinhala,
                          genre: item.$1,
                        ),
              );
            }).toList(),
          ),
          if (_discoverStatusNote != null) ...[
            const SizedBox(height: 10),
            Text(
              _discoverStatusNote!,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F766E),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFeaturedBookTile(_ElderBook book, bool isSinhala) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: book.coverGradient.first.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _openBookForReading(book, isSinhala),
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 58,
                  height: 74,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: book.coverGradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Text(book.emoji, style: const TextStyle(fontSize: 28)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isSinhala ? book.categorySi : book.categoryEn,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: book.coverGradient.first,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isSinhala ? book.titleSi : book.titleEn,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        isSinhala ? book.readTimeSi : book.readTimeEn,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLibraryBookCard(_ElderBook book, bool isSinhala) {
    final isSaved = _bookmarkedIds.contains(book.id);
    final isCompleted = _safeCompletedIds.contains(book.id);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: book.coverGradient.first.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: book.coverGradient,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(21)),
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Text(book.emoji, style: const TextStyle(fontSize: 28)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isSinhala ? book.categorySi : book.categoryEn,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: 0.90),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isSinhala ? book.titleSi : book.titleEn,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => _toggleBookmark(book.id),
                  icon: Icon(
                    isSaved ? Icons.favorite : Icons.favorite_border,
                    color: isSaved ? const Color(0xFFFECDD3) : Colors.white,
                  ),
                  tooltip: isSinhala ? 'සුරකින්න' : 'Save book',
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      LucideIcons.clock,
                      size: 13,
                      color: AppColors.muted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isSinhala ? book.readTimeSi : book.readTimeEn,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                    ),
                    const Spacer(),
                    if (isCompleted)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          isSinhala ? 'කියවා අවසන් ✓' : 'Read ✓',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF15803D),
                          ),
                        ),
                      )
                    else
                      Text(
                        isSinhala ? book.authorSi : book.authorEn,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.muted,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  isSinhala ? book.summarySi : book.summaryEn,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppColors.body,
                    height: 1.45,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => _openBookForReading(book, isSinhala),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: book.coverGradient.first,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(LucideIcons.bookOpen, size: 16),
                    label: Text(
                      isSinhala ? 'සම්පූර්ණ පොත කියවන්න' : 'Read Full Book',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openBookForReading(_ElderBook book, bool isSinhala) {
    _stopVoice();
    setState(() {
      _openBook = book;
      _openPageIndex = 0;
    });
    final title = isSinhala ? book.titleSi : book.titleEn;
    _speak(
      isSinhala ? '$title පොත විවෘත කළා.' : 'Opened $title.',
      isSinhala: isSinhala,
    );
  }

  List<String> _getPagesForBook(_ElderBook book, bool isSinhala) {
    final base = isSinhala ? book.pagesSi : book.pagesEn;
    final extra = isSinhala
        ? (_safeExtraPagesSi[book.id] ?? const <String>[])
        : (_safeExtraPagesEn[book.id] ?? const <String>[]);
    return [...base, ...extra];
  }

  (List<String>, List<String>) _builtInSequelPagesForBook(_ElderBook book) {
    switch (book.id) {
      case 'wannupatha_jataka':
        return (
          [
            'හත්වන පරිච්ඡේදය — නිධාන කතාව හා බුදුරජාණන් වහන්සේගේ අනුශාසනාව\n\nමෙම වණ්ණුපථ ජාතක කතාව බුදුරජාණන් වහන්සේ විසින් දේශනා කරන ලද්දේ සැවැත් නුවර ජේතවනාරාමයේදී වීර්යය අඩු වී පසුබෑ එක් භික්ෂූන් වහන්සේ නමක් අරභයාය. කමටහන් ගෙන වනගත වූ නමුත් සිත දමනය කරගැනීමට අපහසු වූ එම භික්ෂුව නැවත පැමිණි පසු, උන්වහන්සේගේ සිතට නව පණක් දීම සඳහා බුදුරජාණන් වහන්සේ මෙම අතීත කතාව ගෙනහැර දැක්වූ සේක.\n\n“මහණෙනි, පෙර ආත්මයේදී ඔබ ගැඹුරු වැලි කතරේදී ශක්තිමත් ගල් තලාව පවා දෙබෑ කරමින් පන්සියයක් දෙනාගේ ජීවිත බේරා ගත්තේ නොපසුබට වීර්යය නිසාය. එබැවින් නිවන් මඟ වැනි උතුම් ඉලක්කයකදී කෙසේ නම් පසුබසින්නේද?” යැයි බුදුන් වහන්සේ කාරුණිකව ඇසූ සේක.\n\nඒ දේශනාව ශ්‍රවණය කළ භික්ෂූන් වහන්සේගේ සිතේ මහා ධෛර්යයක් ඉපිද, නැවත විදර්ශනා වඩා උතුම් අරහත් ඵලයට පත් වූ සේක.',
            'අටවන පරිච්ඡේදය — සාත්තු නායකයාගේ නායකත්ව ගුණාංග හා සමගිය\n\nමුළු කතාව පුරාම කැපී පෙනෙන සුවිශේෂීම චරිත ලක්ෂණය නම් සාත්තු නායකයාගේ සන්සුන් බවයි. මඟ වැරදී වතුර අවසන් වූ මොහොතේ අනෙක් සියල්ලෝම හඬමින් වැලපෙද්දී, නායකයා කිසිවෙකුට දොස් නොකියා, තනිවම නැඟිට කළ හැකි දේ සෙව්වේය.\n\nඑපමණක් නොව, කුස තණ පඳුර දුටු විට තනිවම හාරන්නේ නැතිව තරුණ අතවැසියන්ට ආදරයෙන් කතා කර කණ්ඩායමක් ලෙස එක්ව ක්‍රියා කළේය. ගල් තලාව හමු වූ පසු ද කන තබා අසා බලා අතවැසියාට විශ්වාසය ලබා දුන්නේය.\n\nපවුලේ හෝ සමාජයේ ඕනෑම අභියෝගයකදී කලබල නොවී, එකිනෙකාට දොස් නොපවරා සන්සුන්ව පිළියම් සෙවීම සාර්ථකත්වයේ රන් යතුර බව මෙයින් තහවුරු වේ.',
            'නවවන පරිච්ඡේදය — එදා සහ අද ජීවිත පාඩම\n\nවැඩිහිටි ජීවිතයේදී අපටත් සමහර දිනවල සෞඛ්‍ය අපහසුතා, හිතේ දුක් හෝ තනිකම නිසා වැලි කතරක අතරමං වූවාක් මෙන් දැනෙන්නට පුළුවන. එවැනි අවස්ථාවලදී හදවතට දිරිය දෙන පහනක් මෙන් වණ්ණුපථ ජාතකය සිහිපත් කළ හැකිය.\n\nඅප වටා ඇති ජීවිතයේ කුඩා බලාපොරොත්තු — හිතවත් මිතුරෙකුගේ ඇමතුමක්, හොඳ පොතක පරිච්ඡේදයක්, හෝ උදෑසන සිනහවක් — යනු අර කතරේ වැඩුණු පුංචි කුස තණ පඳුර මෙනි!\n\n“තව එක් පියවරක් ඉදිරියට තබමු, ඉවසීමෙන් කටයුතු කරමු” යන සිතුවිල්ල ඇති විට සෑම ගල් තලාවක් යටින්ම සිසිල් දිය උල්පතක් මතු වනු නියතය.',
          ],
          [
            'Chapter 7 — Background of the Teaching\n\nThis Jataka discourse was originally shared at Jetavana monastery to encourage steady effort whenever perseverance felt difficult.',
            'Chapter 8 — Calm Leadership & Unity\n\nBecause the caravan leader remained serene without blaming others, a tiny green grass tuft led to life-saving water for five hundred travelers.',
            'Chapter 9 — Living Wisdom Today\n\nTaking one patient step forward even when tired turns hard moments into steady renewal.',
          ],
        );
      case 'hath_pana':
        return (
          [
            'අටවන පරිච්ඡේදය — කිරිහාමි සහ ගමේ පොළේ අලි විකිණීම\n\nඊළඟ සතියේ ගමේ සති පොළට ගිය කිරිහාමිට අපූරු සිදුවීමකට මුහුණ දෙන්නට සිදු විය. ඔහු තම ගෙදර ඇති කළ වසු පැටියා විකුණා මුදල් ගෙන ඒමට පොළට රැගෙන ගියේය.\n\nවෙළෙන්දෙක් පැමිණ “මේ වසු පැටියා කීයද?” කියා ඇසූ විට “රුපියල් පනහයි, හැබැයි වල්ගය නැතිව!” කියා කිරිහාමි විහිළුවට කීය. වෙළෙන්දා පුදුමයෙන් බලා සිටියදී, අන්තිමේදී කිරිහාමි සිනාසෙමින් සාධාරණ මිලකට වසු පැටියාව විකුණා ගෙදරට අවශ්‍ය හාල්, කරවල සහ මිණි පහනක් රැගෙන සතුටින් ආපසු පැමිණියේය.',
            'නවවන පරිච්ඡේදය — කුඹුරේ පඹයාට කතා කළ හැටි\n\nඑක්තරා සන්ධ්‍යාවක ගෙදර එන අතරතුර ඈත වෙල් යායේ කුරුල්ලන් එළවීමට ගසා තිබූ පඹයෙකු දැක කිරිහාමි ඔහුව ගමේ යහළුවෙකු යැයි රැවටුණේය. “ආ මාමේ, මොකද මේ රෑ වෙලාත් කුඹුරේ තනියම?” කියා ඔහු හඬ නගා ඇසීය.\n\nපඹයාගෙන් පිළිතුරක් නැති නිසා “අනේ මාමා අද මාත් එක්ක තරහ වෙලා වගේ!” කියමින් ළඟට ගොස් උරහිසට තට්ටු කළ විට පිදුරු මිටිය කඩා වැටී කිරිහාමි බිම ඉඳගෙනම සිනාසෙන්නට විය.',
            'දසවන පරිච්ඡේදය — කිරිහාමි ගමේ නුවණැත්තා වීම\n\nමෙසේ විහිළු සිදුවීම් ගණනාවකට මුහුණ දුන් පසු කිරිහාමි ටිකෙන් ටික සිහි නුවණින් වැඩ කිරීමට පුරුදු විය. දවසක් ගමේ අනෙක් අය කළබල වී මඟ වැරදී සිටි විට “මුලින්ම හිමින් ගණන් කරලා බලමු!” කියා ඔවුන්ට නිවැරදි මඟ පෙන්වා දුන්නේද අපේ කිරිහාමිමය.\n\nකුමාරතුංග මුනිදාස ශූරීන්ගේ “හත් පණ” අවසන් වන්නේ සිනහවත් සමඟම පිරිසිදු සිංහල ජීවිතයේ අවංක සතුට හදවතේ රඳවමිනි.',
          ],
          [
            'Chapter 8 — Kirihami at the Village Market\n\nAt the weekly fair, Kirihami bargained playfully and carried rice, spices, and a bright lantern home with cheerful pride.',
            'Chapter 9 — Talking to the Scarecrow\n\nMistaking a straw scarecrow at dusk for a quiet neighbor, Kirihami tapped its shoulder — bursting into laughter when the straw hat tumbled down.',
            'Chapter 10 — Becoming the Village Wise Friend\n\nHaving learned from every funny adventure, Kirihami cheerfully reminded neighbors to pause, count calmly, and enjoy life\'s bright humor.',
          ],
        );
      case 'magul_kema':
        return (
          [
            'හත්වන පරිච්ඡේදය — පෙරළා ගෙදර ආ පසු ඇති වූ සුහද සිනහව\n\nසන්ධ්‍යාවේ අලංකාර මඟුල් සාදය නිමා වී නැවත ගෙදර පැමිණි පසු මැද සාලයේ පැදුර එළා වාඩි වූ කපුරුහාමි හා කුඩා දරුවෝ එදා දවසේ සිදු වූ සෑම හාස්‍යජනක සිදුවීමක්ම රඟපාමින් කියන්නට පටන් ගත්හ.\n\n“අර වීදුරුවෙන් බිව්ව හැටි දැක්කම මට තවමත් හිනා යනවා!” කියමින් දරුවන් සිනාසෙද්දී, නැන්දා තේ කෝප්ප සමඟ කැවුම් කොකිස් පිඟානක් ගෙනැවිත් තැබුවාය. අන්තිමේදී මඟුල් ගෙදර විච්චූරණ කෑම වලට වඩා ගෙදර සාමූහිකව පැදුරේ ඉඳගෙන කෑ උණුසුම් රොටිත් සීනි සම්බෝලයත් රසවත් බව සියල්ලෝම පිළිගත්හ.\n\nගෙදර අය අතර ඇති ඒ අවංක හිතවත්කම මඟුල් කෑම කෘතියේ ලස්සනම සිත්තමකි.',
            'අටවන පරිච්ඡේදය — සැබෑ සිංහල ආගන්තුක සත්කාරයේ අගය\n\nකුමාරතුංග මුනිදාස ශූරීන් මේ කෘතියෙන් අපට සියුම්ව පහදා දෙන්නේ කෘත්‍රිම නාගරික චාරිත්‍ර පසුපස හඹා යාමෙන් සැබෑ ආගන්තුක සත්කාරය නැති නොකළ යුතු බවයි. පිටරටින් ආ හැඳි ගෑරුප්පු හරියට අල්ලන්නට නොදැන අමුත්තන් අපහසුතාවයට පත් කරනවාට වඩා, අමුත්තාගේ සිත සැනසෙන සේ සිනහවෙන් කතා කර කැමති විදියට කෑම බීම ගන්නට සැලැස්වීම උතුම් සත්කාරයකි.\n\nඅපේ ගම්වල ගෙදරට කෙනෙකු ආ විගස පුටුවක් දී “වතුර ටිකක් බොමුද?” කියා අසා, තියෙන දෙයක් ආදරයෙන් බෙදා දීම ලෝකයේ කොහේවත් නැති තරම් උණුසුම් සංස්කෘතියකි.\n\nපැරණි හෙළ සිරිත් විරිත්වල ඇති ඒ සරල බව අදටත් අපේ හදවත් බැඳ තබයි.',
            'නවවන පරිච්ඡේදය — සරල ජීවිතයේ නොමැකෙන ප්‍රීතිය\n\nමඟුල් කෑම අවසානයේ පාඨකයාගේ සිතේ ඉතිරි වන්නේ හාස්‍යය පමණක් නොව, “අපේකම” පිළිබඳ ගැඹුරු ආදරයකි. ලොකු ලොකු හෝටල් වල හෝ මිල අධික ආභරණ වල සතුට සැඟවී නැති බවත්, අවංක හදවත් එකතු වන ඕනෑම නිවසක් රජ මැදුරක් වන බවත් එය කියා දෙයි.\n\nමුණුබුරු මිනිබිරියන් වට කරගෙන මඟුල් කෑම පොතේ රසවත් කොටස් කියවමින් සිනාසෙන විට පැරණි කාලයේ සුන්දර මතකයන් යළිත් අවදි වේ.\n\nසිනහව, ආදරය සහ සරල බව ඇති තැන ජීවිතය සැමදාම මඟුල් ගෙයක් මෙන් ප්‍රීතිමත් වේ!',
          ],
          [
            'Chapter 7 — Sharing Stories Back Home\n\nReturning home, the family spreads mats in the veranda and laughs warmly while recounting every playful moment from the celebration.',
            'Chapter 8 — Sri Lankan Hospitality\n\nTrue hospitality welcomes guests with ease, warmth, and open hearts rather than rigid showy etiquette.',
            'Chapter 9 — Joy in Simplicity\n\nHappiness shines brightest in loving family companionship and honest laughter.',
          ],
        );
      case 'heen_seraya_folktales':
        return (
          [
            'හත්වන පරිච්ඡේදය — සිවලාගේ උපාය පරාජය වූ අපූරු හැටි\n\nකැලෑවේ පුංචි හාවාගේ බුද්ධිය නිසා සිංහයාත් කොටියාත් බිය වූ පසු, තමන් ගැන මහා උඩඟුකමක් සිතේ තබාගෙන සිටි කපටි සිවලා “මම ඔය පුංචි හාවාව අල්ලා ගන්නෙමි” කියා පාරම් බෑවේය.\n\nඑහෙත් හීන් සැරයා කිසිසේත්ම කලබල නොවී, වනයේ අලි දෙදෙනෙකුටත් සිවලාටත් එකිනෙකා ගැන සැක සිතෙන සේ සියුම් උපක්‍රමයක් යෙදුවේය. කටින් හඬ නගා සටන් කරනවාට වඩා, නුවණින් කල්පනා කර උපාය යෙදූ නිසා සිවලා ලැජ්ජාවෙන් කැලෑ වැදුණේය.\n\nකුඩා හාවාගේ ඒ සන්සුන් ඥානය අසන කාගේත් මුවට ප්‍රීතිමත් සිනහවක් නංවයි.',
            'අටවන පරිච්ඡේදය — රජවාසලේ සන්සුන් සාමය සහ ගුණධර්ම\n\nහීන් සැරය පොතේ අවසාන කොටස්වලදී කුමාරතුංග මුනිදාස ශූරීන් පෙන්වා දෙන්නේ වනයේ සියලු සතුන් අතර අවසානයේ සාමය හා ගෞරවය ඇති වූ ආකාරයයි. බලවත්ම සතුන් පවා ප්‍රඥාවන්ත හීන් සැරයාගේ උපදෙස් අසා කලහ නොකර සිටීමට ඉගෙන ගත්හ.\n\n“හයිය තියෙන කෙනා නොවෙයි, ඉවසීම හා නුවණ තියෙන කෙනා තමයි සැබෑ නායකයා” යන වැදගත් පාඩම කුඩා දරුවන්ට මෙන්ම වැඩිහිටියන්ටත් ඉතා රසවත්ව කියා දෙනු ලැබේ.\n\nහෙළ බසේ මිහිරි වචන ගැළපුම නිසා මේ පරිච්ඡේද ශබ්ද නගා කියවීම ඉතාම ප්‍රියජනකය.',
            'නවවන පරිච්ඡේදය — හීන් සැරයෙන් ලැබෙන ජීවිත පාඩම\n\nසමහර අවස්ථාවලදී ජීවිතයේ විශාල ගැටලු ඉදිරියේ අපේ ශක්තිය මදි යැයි සිතෙන්නට පුළුවන. එහෙත් පුංචි හීන් සැරයා මෙන් සිත කලබල කරගන්නේ නැතිව මොහොතක් සිතා බැලුවහොත්, ඕනෑම අසීරු තත්ත්වයකට සරල විසඳුමක් සොයාගත හැකිය.\n\nකුමාරතුංග මුනිදාසයන්ගේ ත්‍රිත්ව ළමා නවකතා වන හත් පණ, මඟුල් කෑම සහ හීන් සැරය සිංහල සාහිත්‍යයේ නොමැකෙන රන් පහන් තුනකි.\n\nඒ රසවත් කතා අපේ හදවත් තුළ සදාකාලිකව තාරුණ්‍යය හා ප්‍රීතිය රඳවා තබයි.',
          ],
          [
            'Chapter 7 — Outsmarting the Sly Jackal\n\nEven when the boastful jackal tried every trick, calm Heen Seraya stayed patient and turned overconfidence against itself.',
            'Chapter 8 — Harmony in the Forest\n\nSoon even the fiercest forest dwellers learned that thoughtful wisdom outshines brute force.',
            'Chapter 9 — Timeless Lesson of Heen Seraya\n\nCalm observation and wit turn the smallest voice into the wisest guide.',
          ],
        );
      case 'saddharmaratnavaliya':
        return (
          [
            'හත්වන පරිච්ඡේදය — කුණ්ඩලකේසී හා සත්‍ය සොයා ගිය ගමන\n\nසද්ධර්මරත්නාවලියේ එන කුණ්ඩලකේසී තෙරණියගේ කතාව අපට කියා දෙන්නේ කෙනෙකු අතීතයේ කුමන වරදක් හෝ රැවටීමක් නිසා දුකට පත් වුවද, නුවණැති තීරණයකින් මුළු ජීවිතයම ආලෝකමත් කරගත හැකි බවයි. මාරාන්තික අනතුරකින් තම උපායශීලී නුවණින් බේරුණු ඇය අවසානයේ උතුම් ධර්මය සොයා සැනසීම ලබාගත්තාය.\n\nජීවිතයේ අඳුරු දවස් පැමිණි විට “මගේ කතාව මෙතැනින් ඉවරයි” කියා නොසිතා, ධෛර්යයෙන් නැඟී සිටීමට මේ චරිතය අපට මහත් ආදර්ශයකි.',
            'අටවන පරිච්ඡේදය — නන්දිය උපාසකයාගේ පුණ්‍ය විමානය\n\nඅනුන්ට රැකවරණය පිණිස විශ්‍රාම ශාලා, ළිං පොකුණු සහ රෝහල් තනවා දුන් නන්දිය උපාසකතුමාගේ කතාවෙන් පැහැදිලි වන්නේ පොදු යහපත උදෙසා කරන ක්‍රියාවල උතුම්කමයි. තම පවුල පමණක් නොව මුළු ගමේම යහපත ගැන සිතූ ඔහුට සෑම දෙනාගේම ආශිර්වාදය හිමි විය.\n\nඅපට විශාල ගොඩනැගිලි සෑදීමට නොහැකි වුවත්, ගමේ පාරේ පැළයක් සිටුවීම හෝ අසරණයෙකුට වචනයකින් උපකාර කිරීම පවා ඒ සමාන උතුම් පින්කමකි.',
            'නවවන පරිච්ඡේදය — පැරණි බණ කතාවල සදාකාලික මිහිර\n\nඅපේ මව්පියන් සහ ආච්චි සීයලා අතීතයේ සෑම පෝය දිනකම පන්සලේදීත් නිවසේ පිළේදීත් රසවිඳි සද්ධර්මරත්නාවලිය අදත් එදා මෙන්ම හදවත නිවාලයි. ධර්මසේන හිමියන්ගේ ඒ කරුණාබර බස අපට කියා දෙන්නේ පිරිසිදු සිතක් ඇති විට මරණයට පවා බිය වීමට හේතුවක් නැති බවයි.\n\nඅද රාත්‍රියේ නින්දට පෙර සිත සන්සුන් කරගෙන මෛත්‍රී සිතින් සියල්ලන්ට සුබ පතමු.',
          ],
          [
            'Chapter 7 — Resilience & New Beginnings\n\nEven after steep setbacks, calm presence of mind opens a brighter path forward.',
            'Chapter 8 — Serving the Community\n\nSmall acts that ease a neighbor\'s burden bring lasting joy to both giver and receiver.',
            'Chapter 9 — Timeless Comfort\n\nGentle Sinhala classics still quiet anxious hearts with timeless warmth.',
          ],
        );
      case 'dhammapada_peace':
        return (
          [
            'හත්වන පරිච්ඡේදය — සැබෑ ජයග්‍රහණය තමා ජය ගැනීමයි\n\n“සහස්සමපි චේ වාචා — අනත්ථපදසංහිතා” සහ “අත්තා හවේ ජිතං සෙය්‍යෝ” යන ධම්මපද ගාථාවලින් පෙන්වා දෙන්නේ යුද පිටියේදී ලක්ෂ ගණනක් පරදවනවාට වඩා, තමන්ගේම සිතේ ඇති වන කෝපය හා නොඉවසීම ජය ගන්නා තැනැත්තා ලොව උතුම්ම ජයග්‍රාහකයා බවයි.\n\nසමහර දිනවල පුංචි දෙයකට හිත රිදෙන විට ගැඹුරු හුස්මක් ගෙන නිහඬව ඉවසීමට හැකි නම්, එය මහා වීර ක්‍රියාවකි.',
            'අටවන පරිච්ඡේදය — මව්පිය උපස්ථානයේ හා ආදරයේ ආශිර්වාදය\n\nවැඩිහිටියන්ට ගරු කිරීම සහ දෙමාපියන් රැකබලා ගැනීම පිළිබඳව ධම්මපදයේ බොහෝ තැන්වල ඉතා ගෞරවයෙන් සඳහන් වේ. “අභිවාදනසීලිස්ස නිච්චං වුද්ධාපචායිනෝ” ගාථාවෙන් ආයුෂ, වර්ණ, සැප, බල යන සතර සම්පත් වැඩෙන බව පැහැදිලි කෙරේ.\n\nපවුලේ වැඩිහිටියන් හා බාල පරපුර එකිනෙකාට ආදරයෙන් හා ගෞරවයෙන් සලකන නිවසක් දෙව්ලොවක් බඳුය.',
            'නවවන පරිච්ඡේදය — දෛනික ධම්මපද මෙනෙහි කිරීම\n\nසෑම දිනකම උදෑසන එක ධම්මපද ගාථාවක අර්ථය හිතට ගෙන ඒ අනුව කතාබහ කිරීමෙන් අපගේ දවස ඉතා පිරිසිදු හා සාමකාමී වේ. සිත නිවුණු විට මුහුණේ තේජස හා කරුණාව ඉබේම බබළයි.',
          ],
          [
            'Chapter 7 — Mastering One\'s Own Heart\n\nGentle self-restraint in moments of frustration is praised above any outward victory.',
            'Chapter 8 — Blessings of Respect & Warmth\n\nKindness between elders and younger generations fills a home with serenity.',
            'Chapter 9 — Carrying One Verse Through the Day\n\nKeeping one calming verse in mind brightens speech and eases worry.',
          ],
        );
      default:
        return (
          [
            'හත්වන පරිච්ඡේදය — “${book.titleSi}” ගැඹුරු විමසුම හා අත්දැකීම්\n\nමෙම කෘතියේ මුල් පරිච්ඡේද හය තුළින් අප සාකච්ඡා කළ මූලික කරුණු හුදු වචන පමණක් නොව, එදිනෙදා ජීවිතයේදී ප්‍රායෝගිකව අත්විඳිය හැකි වටිනා සත්‍යයන්ය. උදෑසන සන්සුන්ව අවදි වීමේ සිට රාත්‍රී නින්දට යන තෙක් අප කරන සෑම කුඩා ක්‍රියාවකම ගුණාත්මක බව මේ අදහස් තුළින් ඉහළ යයි.\n\nවිශේෂයෙන්ම පවුලේ සාමාජිකයන් සහ අසල්වැසියන් සමඟ විවේකී සන්ධ්‍යාවක තේ කෝප්පයක් බොමින් මෙවැනි හරවත් මාතෘකා කතාබහ කිරීමෙන් මනසට අපමණ ප්‍රබෝධයක් ලැබේ.\n\nකියවීම යනු හුදෙක් ඇස්වලින් අකුරු බැලීමක් නොව, හදවතින් ලෝකය දෙස ආදරයෙන් බැලීමට ඉගෙන ගන්නා අපූරු කලාවකි.',
            'අටවන පරිච්ඡේදය — ජීවන අත්දැකීම් සමඟ බෙදාගන්නා ප්‍රඥාව\n\nඅප සතුව ඇති අත්දැකීම් සම්භාරය අන් අය සමඟ බෙදාගැනීමට “${book.titleSi}” වැනි ග්‍රන්ථ හොඳ පාලමක් තනා දෙයි. පරම්පරා ගණනාවක් පුරා රැකගෙන ආ මෙම දැනුම හා සිරිත් විරිත් අපේ හදවත් තුළ ජීවමානව තබාගැනීම ඉතා වැදගත්ය.\n\nඅද දින ඔබ මේ පොතින් උගත් හෝ සිහිපත් කළ එක් සුන්දර අදහසක් හෝ හිතවතෙකුට කියා දෙන්න. සතුට බෙදාගන්නා තරමට එය දෙගුණ තෙගුණ වී අප වෙතටම ආපසු පැමිණේ.\n\nවිවේකීව, කලබලයකින් තොරව අකුරෙන් අකුර රසවිඳීම සැබෑ පාඨකයාගේ ලක්ෂණයක් වේ.',
            'නවවන පරිච්ඡේදය — සිතට සැනසුම ගෙනෙන අවසන් සටහන\n\n“${book.titleSi}” පොතේ මෙතෙක් කියවූ සෑම පරිච්ඡේදයක්ම ඔබේ සිතට සැහැල්ලුවක් හා අලුත් ප්‍රබෝධයක් එක් කළ බව අපගේ විශ්වාසයයි. සෑම පිටුවක්ම අවසන් වන්නේ තවත් අලුත් දෙයක් ඉගෙන ගැනීමට හා හිනැහීමට අවස්ථාවක් උදා කරමිනි.\n\nඔබට මෙම මාතෘකාව ගැන තවදුරටත් කියවීමට අවශ්‍ය නම්, පහළ බොත්තම ඔබා ඊළඟ විශේෂ පිටුද මෙම පොතටම එකතු කරගත හැකිය.\n\nසැමදා සතුටින්, නිරෝගීව හා කියවීමේ රසය විඳිමින් සිටින්න!',
          ],
          [
            'Chapter 7 — Deeper Reflections on "${book.titleEn}"\n\nEvery idea explored in the opening chapters gently invites calm awareness into everyday life — turning ordinary routines into peaceful, rewarding moments.',
            'Chapter 8 — Sharing Wisdom Across Generations\n\nTalking about a meaningful page with loved ones keeps memories vivid and strengthens warm bonds across the family.',
            'Chapter 9 — Continuing Your Reading Journey\n\nThank you for reading with joy and patience. Whenever you wish, tap below to load even more deeper pages right inside this same book.',
          ],
        );
    }
  }

  String _wikiSearchTopicForBook(_ElderBook book, bool isSinhala) {
    if (isSinhala) {
      switch (book.id) {
        case 'wannupatha_jataka':
          return 'ජාතක කතා';
        case 'saddharmaratnavaliya':
          return 'සද්ධර්මරත්නාවලිය';
        case 'dhammapada_peace':
          return 'ධම්මපදය';
        case 'hath_pana':
        case 'magul_kema':
        case 'heen_seraya_folktales':
          return 'කුමාරතුංග මුනිදාස';
        case 'politics_democracy':
          return 'ප්‍රජාතන්ත්‍රවාදය';
        case 'sl_independence_history':
          return 'ශ්‍රී ලංකාවේ ඉතිහාසය';
        case 'anuradhapura_tanks':
          return 'අනුරාධපුර රාජධානිය';
        case 'garden_morning':
          return 'ශ්‍රී ලංකාවේ මල්';
        case 'healthy_living_secrets':
          return 'ආයුර්වේද';
        case 'siripa_gratitude':
          return 'ශ්‍රී පාදය';
        default:
          return book.titleSi;
      }
    }
    switch (book.id) {
      case 'wannupatha_jataka':
        return 'Jataka tales';
      case 'saddharmaratnavaliya':
        return 'Buddhism in Sri Lanka';
      case 'dhammapada_peace':
        return 'Dhammapada';
      case 'hath_pana':
      case 'magul_kema':
      case 'heen_seraya_folktales':
        return 'Kumaratunga Munidasa';
      case 'politics_democracy':
        return 'Parliament of Sri Lanka';
      case 'sl_independence_history':
        return 'Independence of Sri Lanka';
      case 'anuradhapura_tanks':
        return 'Anuradhapura Kingdom';
      default:
        return book.titleEn;
    }
  }

  Future<void> _saveExtraPagesPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'carevora_extra_pages_si_v3',
        jsonEncode(_safeExtraPagesSi),
      );
      await prefs.setString(
        'carevora_extra_pages_en_v3',
        jsonEncode(_safeExtraPagesEn),
      );
    } catch (_) {}
  }

  Future<void> _loadContinuationPagesForBook(
    _ElderBook book,
    bool isSinhala,
  ) async {
    if (_safeLoadingMorePages) return;
    _stopVoice();
    final currentPages = _getPagesForBook(book, isSinhala);
    final oldLen = currentPages.length;
    final alreadyHasBuiltInExtra = isSinhala
        ? _safeExtraPagesSi.containsKey(book.id)
        : _safeExtraPagesEn.containsKey(book.id);

    // Phase 1: Immediately unlock the curated sequel/deeper chapters of THIS EXACT book.
    if (!alreadyHasBuiltInExtra) {
      final (seqSi, seqEn) = _builtInSequelPagesForBook(book);
      final mapSi = Map<String, List<String>>.from(_safeExtraPagesSi);
      final mapEn = Map<String, List<String>>.from(_safeExtraPagesEn);
      mapSi[book.id] = [...(mapSi[book.id] ?? []), ...seqSi];
      mapEn[book.id] = [...(mapEn[book.id] ?? []), ...seqEn];
      setState(() {
        _extraPagesSiByBookId = mapSi;
        _extraPagesEnByBookId = mapEn;
        _openPageIndex = oldLen;
      });
      _saveExtraPagesPrefs();
      _speak(
        isSinhala
            ? 'මෙම පොතේම ඊළඟ පිටු විවෘත කළා — පිටුව ${oldLen + 1}.'
            : 'Opened next pages of this book — Page ${oldLen + 1}.',
        isSinhala: isSinhala,
      );
      return;
    }

    // Phase 2+: Fetch deeper encyclopedic/literary sections on THIS SAME book's topic online.
    setState(() => _isLoadingMoreBookPages = true);
    final langCode = isSinhala ? 'si' : 'en';
    final topic = _wikiSearchTopicForBook(book, isSinhala);
    final offset = (oldLen ~/ 3).clamp(0, 12);
    final newPages = <String>[];

    try {
      final uri = Uri.parse(
        'https://$langCode.wikipedia.org/w/api.php'
        '?action=query&generator=search&gsrsearch=${Uri.encodeQueryComponent(topic)}'
        '&gsroffset=$offset&gsrlimit=2&prop=extracts&explaintext=1&exchars=4500'
        '&format=json&origin=*',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
        final pagesMap =
            (jsonMap['query'] as Map<String, dynamic>?)?['pages']
                as Map<String, dynamic>?;
        if (pagesMap != null) {
          for (final entry in pagesMap.values) {
            final page = entry as Map<String, dynamic>;
            final title = (page['title'] ?? '').toString().trim();
            final extract = (page['extract'] ?? '').toString().trim();
            if (extract.length > 100) {
              final split = _splitTextIntoPages(
                title.isNotEmpty ? '$title\n\n$extract' : extract,
              );
              for (final p in split) {
                if (!currentPages.contains(p) && !newPages.contains(p)) {
                  newPages.add(p);
                }
              }
            }
          }
        }
      }
    } catch (_) {}

    if (newPages.isEmpty) {
      final partNum = (oldLen ~/ 3) + 1;
      newPages.add(
        isSinhala
            ? 'අතිරේක කියවීම් සටහන ($partNum කොටස) — ${book.titleSi}\n\nමෙම කෘතියෙන් උගත් සුන්දර කරුණු නැවත සිහිපත් කරමින් විවේකීව සිටින්න. කැමති නම් පෙර පරිච්ඡේද නැවත කියවීමට ඉහළ පිටු අංක ඔබන්න.'
            : 'Extended Reflection (Part $partNum) — ${book.titleEn}\n\nTake a gentle pause to reflect on the wisdom shared across these chapters, or revisit any page above.',
      );
    }

    if (mounted) {
      if (isSinhala) {
        final mapSi = Map<String, List<String>>.from(_safeExtraPagesSi);
        mapSi[book.id] = [...(mapSi[book.id] ?? []), ...newPages];
        setState(() {
          _extraPagesSiByBookId = mapSi;
          _isLoadingMoreBookPages = false;
          _openPageIndex = oldLen;
        });
      } else {
        final mapEn = Map<String, List<String>>.from(_safeExtraPagesEn);
        mapEn[book.id] = [...(mapEn[book.id] ?? []), ...newPages];
        setState(() {
          _extraPagesEnByBookId = mapEn;
          _isLoadingMoreBookPages = false;
          _openPageIndex = oldLen;
        });
      }
      _saveExtraPagesPrefs();
      _speak(
        isSinhala
            ? 'මෙම පොතේම අලුත් පිටු ${newPages.length} ක් එකතු කළා.'
            : 'Added ${newPages.length} more pages to this book.',
        isSinhala: isSinhala,
      );
    }
  }

  // =========================================================================
  // INTERACTIVE IVORY PAPER FULL BOOK READER (WITH CHAPTER / PAGE JUMP BAR)
  // =========================================================================
  Widget _buildBookReaderView(_ElderBook book, bool isSinhala) {
    final pages = _getPagesForBook(book, isSinhala);
    final clampedIndex = _openPageIndex.clamp(0, pages.length - 1);
    final currentText = pages[clampedIndex];
    final isSaved = _bookmarkedIds.contains(book.id);

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF7),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFFE7DEC8), width: 1.8),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(book.emoji, style: const TextStyle(fontSize: 32)),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSinhala ? book.titleSi : book.titleEn,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: AppColors.navy,
                          ),
                        ),
                        Text(
                          isSinhala
                              ? '${book.authorSi} • පිටුව ${clampedIndex + 1} / ${pages.length}'
                              : '${book.authorEn} • Page ${clampedIndex + 1} of ${pages.length}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () =>
                          _speak(currentText, isSinhala: isSinhala),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      icon: const Icon(LucideIcons.volume2, size: 17),
                      label: Text(
                        isSinhala ? 'හඬින් අසන්න' : 'Read Aloud',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () => _toggleBookmark(book.id),
                      icon: Icon(
                        isSaved ? Icons.favorite : Icons.favorite_border,
                        color: isSaved
                            ? const Color(0xFFE11D48)
                            : AppColors.muted,
                        size: 26,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Quick Page / Chapter Jump Strip
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: List.generate(pages.length, (idx) {
                  final active = idx == clampedIndex;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      onTap: () {
                        _stopVoice();
                        setState(() => _openPageIndex = idx);
                      },
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? book.coverGradient.first
                              : const Color(0xFFF3EFE4),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          isSinhala
                              ? 'පිටුව ${idx + 1}'
                              : 'Page ${idx + 1}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: active ? Colors.white : AppColors.navy,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),

            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Divider(color: Color(0xFFE7DEC8)),
            ),

            AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              child: Container(
                key: ValueKey('${book.id}_$clampedIndex'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: Text(
                  currentText,
                  style: TextStyle(
                    fontSize: _readerFontSize,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF1E293B),
                    height: 1.75,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 24),

            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                OutlinedButton.icon(
                  onPressed: clampedIndex > 0
                      ? () {
                          _stopVoice();
                          setState(() => _openPageIndex--);
                        }
                      : null,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(LucideIcons.arrowLeft, size: 17),
                  label: Text(
                    isSinhala ? 'පෙර පිටුව' : 'Previous',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (clampedIndex < pages.length - 1)
                  ElevatedButton.icon(
                    onPressed: () {
                      _stopVoice();
                      setState(() => _openPageIndex++);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: book.coverGradient.first,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(LucideIcons.arrowRight, size: 17),
                    label: Text(
                      isSinhala ? 'ඊළඟ පිටුව' : 'Next Page',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  )
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          _stopVoice();
                          _markBookCompleted(book.id);
                          setState(() => _openBook = null);
                          _speak(
                            isSinhala
                                ? 'ඉතා විශිෂ්ටයි! ඔබ මෙම පොත කියවා අවසන් කළා.'
                                : 'Wonderful! You finished reading this book.',
                            isSinhala: isSinhala,
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF15803D),
                          side: const BorderSide(
                            color: Color(0xFF16A34A),
                            width: 1.5,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(LucideIcons.checkCircle2, size: 17),
                        label: Text(
                          isSinhala ? 'පොත් රාක්කයට' : 'Back to Shelves',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _safeLoadingMorePages
                            ? null
                            : () => _loadContinuationPagesForBook(
                                  book,
                                  isSinhala,
                                ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: book.coverGradient.first,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: _safeLoadingMorePages
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(LucideIcons.bookPlus, size: 17),
                        label: Text(
                          isSinhala
                              ? 'මෙම පොතේම ඊළඟ පිටු කියවන්න (පිටුව ${pages.length + 1}...) →'
                              : 'Read Next Pages of This Book (Page ${pages.length + 1}...) →',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 2: TODAY'S MORNING NEWSPAPER (දවසේ පත්තරේ)
  // =========================================================================
  Widget _buildNewspaperView(bool isSinhala) {
    final dateText = _formatTodayDate(isSinhala);
    const leadHeadlineSi =
        'සතුටින් හා නිරෝගීව දවස ගත කරන වැඩිහිටියන්ගෙන් ප්‍රජාවට ආදර්ශයක්';
    const leadHeadlineEn =
        'Active Seniors Inspire Joy & Connection Across Community Care Homes';
    const leadBodySi =
        'උදෑසන සැහැල්ලු ව්‍යායාම, මිහිරි සංගීතය, සහ හිතවතුන් සමඟ කරන සුහද කතාබහ මගින් වැඩිහිටියන්ගේ මානසික සුවය ඉතා ඉහළ මට්ටමක පවතින බව නවතම සුවතා සමීක්ෂණ වලින් තහවුරු වී ඇත.\n\nදවසට මිනිත්තු කිහිපයක් පොත් කියවීම හා ප්‍රවෘත්ති බැලීම මතක ශක්තිය ප්‍රබෝධමත්ව තබා ගැනීමට මහත් පිටුවහලක් වේ.';
    const leadBodyEn =
        'Recent elder-care studies highlight that gentle morning chats, reading uplifting stories, and light music significantly boost emotional peace and daily clarity.\n\nSpending ten calm minutes reading each morning keeps memory pathways lively and bright.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFCF5),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFD6CBB5), width: 1.6),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '📅 $dateText',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.body,
                    ),
                  ),
                  Text(
                    isSinhala
                        ? '🌤️ ප්‍රසන්න උදෑසනක් • 27°C'
                        : '🌤️ Pleasant Morning • 27°C',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFD97706),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: _safeLoadingNews
                    ? null
                    : () => _fetchLiveNewspaperStories(isSinhala),
                icon: _safeLoadingNews
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(LucideIcons.refreshCw, size: 15),
                label: Text(
                  isSinhala
                      ? '🔄 අද නවතම විශේෂාංග පුවත් ගෙන්වන්න'
                      : '🔄 Refresh Today\'s Live Edition',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 8),
              const Divider(color: Color(0xFF1E1B4B), thickness: 2),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  isSinhala
                      ? 'සුවබර දවස • දිනපතා පුවත්පත'
                      : 'CAREVORA DAILY • MORNING GAZETTE',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: AppColors.navy,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const Divider(color: Color(0xFFD6CBB5), thickness: 1.2),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE7DEC8)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            isSinhala ? 'ප්‍රධාන පුවත' : 'LEAD STORY',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryDeep,
                            ),
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => _speak(
                            isSinhala
                                ? '$leadHeadlineSi. $leadBodySi'
                                : '$leadHeadlineEn. $leadBodyEn',
                            isSinhala: isSinhala,
                            articleId: 'lead',
                          ),
                          icon: Icon(
                            _readingArticleId == 'lead'
                                ? LucideIcons.volumeX
                                : LucideIcons.volume2,
                            size: 16,
                          ),
                          label: Text(
                            isSinhala ? 'පුවත අසන්න' : 'Listen',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isSinhala ? leadHeadlineSi : leadHeadlineEn,
                      style: TextStyle(
                        fontSize: _readerFontSize + 3,
                        fontWeight: FontWeight.w900,
                        color: AppColors.navy,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      isSinhala ? leadBodySi : leadBodyEn,
                      style: TextStyle(
                        fontSize: _readerFontSize - 2,
                        color: const Color(0xFF334155),
                        height: 1.65,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900 ? 3 : 1;
            const spacing = 16.0;
            final cardWidth =
                (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [..._safeLiveNews, ..._newspaperArticles]
                  .map(
                    (article) => SizedBox(
                      width: cardWidth,
                      child: _buildNewspaperColumnCard(article, isSinhala),
                    ),
                  )
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFFAF5FF), Color(0xFFECFDF5)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.lilac, width: 1.5),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  LucideIcons.lightbulb,
                  color: Color(0xFFD97706),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSinhala
                          ? '🧩 අද දවසේ පත්තරේ තේරවිල්ල'
                          : '🧩 Morning Paper Riddle',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isSinhala
                          ? '“පාද නැතත් ඇවිදියි, කට නැතත් කතා කරයි — ඔබට ලෝකයේ විස්තර කියා දෙයි. මම කවුද?”'
                          : '"I have pages instead of wings, yet carry stories across the world. What am I?"',
                      style: TextStyle(
                        fontSize: _readerFontSize - 3,
                        color: AppColors.body,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (_showRiddleAnswer) ...[
                      const SizedBox(height: 6),
                      Text(
                        isSinhala
                            ? 'පිළිතුර: පුවත්පත / පොත 📖'
                            : 'Answer: A Book or Newspaper 📖',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF15803D),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: () {
                  setState(() => _showRiddleAnswer = !_showRiddleAnswer);
                  if (_showRiddleAnswer) {
                    _speak(
                      isSinhala
                          ? 'නිවැරදි පිළිතුර පුවත්පත හෝ පොතයි!'
                          : 'The answer is a book or newspaper!',
                      isSinhala: isSinhala,
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _showRiddleAnswer
                      ? (isSinhala ? 'සඟවන්න' : 'Hide')
                      : (isSinhala ? 'පිළිතුර බලන්න' : 'Show Answer'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNewspaperColumnCard(
    _NewspaperArticle article,
    bool isSinhala,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: article.accent.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: article.bgTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(article.icon, size: 18, color: article.accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isSinhala ? article.sectionSi : article.sectionEn,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: article.accent,
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  final text = isSinhala
                      ? '${article.headlineSi}. ${article.bodySi}'
                      : '${article.headlineEn}. ${article.bodyEn}';
                  _speak(text, isSinhala: isSinhala, articleId: article.id);
                },
                icon: Icon(
                  _readingArticleId == article.id
                      ? LucideIcons.volumeX
                      : LucideIcons.volume2,
                  size: 18,
                  color: article.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isSinhala ? article.headlineSi : article.headlineEn,
            style: TextStyle(
              fontSize: _readerFontSize - 1,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isSinhala ? article.bodySi : article.bodyEn,
            style: TextStyle(
              fontSize: _readerFontSize - 3,
              color: AppColors.body,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}
