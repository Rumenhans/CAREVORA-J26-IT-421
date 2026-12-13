import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../assessment/application/social_audit_service.dart';
import '../../auth/application/auth_controller.dart';

enum _CreativeTab { painting, garden, lanternCraft, greetingCard }

class _StrokePath {
  final Color color;
  final double strokeWidth;
  final List<Offset> points;

  const _StrokePath({
    required this.color,
    required this.strokeWidth,
    required this.points,
  });
}

class _GardenPot {
  final String flowerId;
  final int stage; // 0: empty, 1: seed, 2: sprout, 3: bud, 4: blooming

  const _GardenPot({required this.flowerId, required this.stage});

  Map<String, dynamic> toJson() => {'flowerId': flowerId, 'stage': stage};

  factory _GardenPot.fromJson(Map<String, dynamic> json) => _GardenPot(
        flowerId: (json['flowerId'] ?? 'lotus').toString(),
        stage: (json['stage'] as num?)?.toInt() ?? 0,
      );
}

class _SavedCardItem {
  final String title;
  final String message;
  final String sticker;
  final int themeIndex;

  const _SavedCardItem({
    required this.title,
    required this.message,
    required this.sticker,
    required this.themeIndex,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'message': message,
        'sticker': sticker,
        'themeIndex': themeIndex,
      };

  factory _SavedCardItem.fromJson(Map<String, dynamic> json) => _SavedCardItem(
        title: (json['title'] ?? '').toString(),
        message: (json['message'] ?? '').toString(),
        sticker: (json['sticker'] ?? '🌸').toString(),
        themeIndex: (json['themeIndex'] as num?)?.toInt() ?? 0,
      );
}

class ElderCreativeStudioPage extends ConsumerStatefulWidget {
  const ElderCreativeStudioPage({super.key});

  @override
  ConsumerState<ElderCreativeStudioPage> createState() =>
      _ElderCreativeStudioPageState();
}

class _ElderCreativeStudioPageState
    extends ConsumerState<ElderCreativeStudioPage>
    with SingleTickerProviderStateMixin {
  _CreativeTab _activeTab = _CreativeTab.painting;

  // 1. Painting & Mandala Studio state
  bool _isFreehandMode = false;
  Color _selectedPaintColor = const Color(0xFFEC4899);
  double _brushWidth = 9.0;
  // Region colors for Tap-to-Color Lotus Mandala:
  // 0: center bud, 1: inner ring (6 petals), 2: outer ring (10 petals), 3: aura background
  List<Color> _mandalaPetalColors = [
    const Color(0xFFFEF08A), // center
    const Color(0xFFF9A8D4), // inner petals
    const Color(0xFFFBCFE8), // inner petals alt
    const Color(0xFFDDD6FE), // outer petals
    const Color(0xFFBAE6FD), // outer petals alt
    const Color(0xFFD1FAE5), // outer leaves
  ];
  final List<_StrokePath> _freehandStrokes = [];
  _StrokePath? _activeStroke;
  int _savedArtworksCount = 0;

  // 2. Virtual Flower Garden state (8 sunlit pots)
  List<_GardenPot> _gardenPots = const [
    _GardenPot(flowerId: 'lotus', stage: 4),
    _GardenPot(flowerId: 'jasmine', stage: 3),
    _GardenPot(flowerId: 'rose', stage: 4),
    _GardenPot(flowerId: 'sunflower', stage: 2),
    _GardenPot(flowerId: 'araliya', stage: 3),
    _GardenPot(flowerId: 'orchid', stage: 1),
    _GardenPot(flowerId: 'lotus', stage: 0),
    _GardenPot(flowerId: 'rose', stage: 0),
  ];
  String _selectedSeedling = 'lotus';

  // 3. Interactive Vesak Lantern & Craft Designer state
  int _lanternShapeIndex = 0; // 0: Octagon (Atapattama), 1: Lotus, 2: Star
  Color _lanternBodyColor = const Color(0xFFF43F5E);
  Color _lanternTrimColor = const Color(0xFFF59E0B);
  bool _lanternLightOn = true;
  bool _nightSkyPreview = true;
  int _tailLengthLevel = 2;

  // 4. Greeting Card & Poem Studio state
  final TextEditingController _cardTitleController = TextEditingController();
  final TextEditingController _cardMessageController = TextEditingController();
  int _cardThemeIndex = 0;
  String _cardSticker = '🪷';
  List<_SavedCardItem> _savedCards = const [];

  late AnimationController _ambientController;
  String? _toastMessage;
  Timer? _toastTimer;
  Timer? _telemetryTimer;

  static const List<Color> _paletteColors = [
    Color(0xFFEC4899), // Rose Pink
    Color(0xFF8B5CF6), // Violet
    Color(0xFF3B82F6), // Sky Blue
    Color(0xFF10B981), // Emerald
    Color(0xFFF59E0B), // Golden Amber
    Color(0xFFEF4444), // Warm Coral
    Color(0xFF06B6D4), // Ocean Teal
    Color(0xFFFB923C), // Marigold Orange
    Color(0xFF84CC16), // Leaf Green
    Color(0xFFFFFFFF), // Pure White
  ];

  static const List<(String, String, String, String, Color)> _flowerTypes = [
    ('lotus', '🪷', 'නෙළුම් මල', 'Lotus Blossom', Color(0xFFEC4899)),
    ('jasmine', '🌼', 'සමන්පිච්ච', 'Jasmine', Color(0xFF0EA5E9)),
    ('rose', '🌹', 'රෝස මල', 'Garden Rose', Color(0xFFE11D48)),
    ('sunflower', '🌻', 'සූරියකාන්ත', 'Sunflower', Color(0xFFD97706)),
    ('araliya', '🌺', 'අරලිය මල', 'Temple Flower', Color(0xFF8B5CF6)),
    ('orchid', '🌸', 'ඕකිඩ් මල', 'Orchid', Color(0xFF059669)),
  ];

  static const List<List<Color>> _cardThemes = [
    [Color(0xFFFDF2F8), Color(0xFFFCE7F3), Color(0xFFBE185D)],
    [Color(0xFFECFDF5), Color(0xFFD1FAE5), Color(0xFF047857)],
    [Color(0xFFF5F3FF), Color(0xFFEDE9FE), Color(0xFF6D28D9)],
    [Color(0xFFFFFBEB), Color(0xFFFEF3C7), Color(0xFFB45309)],
  ];

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat(reverse: true);
    _cardTitleController.text = 'ආදරණීය උදෑසන සුබ පැතුම්!';
    _cardMessageController.text =
        'මල් සුවඳ මෙන් ඔබේ දවස සතුටින්, සැනසීමෙන් සහ නිරෝගී සුවයෙන් පිරේවා!';
    _loadSavedCreativeState();
    ElderActivityTelemetryService.loadFromStorage();
    _telemetryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final auth = ref.read(authProvider).state;
      if (auth.isElder) {
        ElderActivityTelemetryService.recordEngagedSeconds(
          residentId: auth.residentId,
          residentName: auth.userName,
          activity: ElderActivityType.creative,
          token: auth.token,
        );
      }
    });
  }

  Future<void> _loadSavedCreativeState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final potsRaw = prefs.getString('carevora_creative_garden_v1');
      final artCount = prefs.getInt('carevora_creative_art_count_v1') ?? 0;
      final cardsRaw = prefs.getString('carevora_creative_cards_v1');

      if (!mounted) return;
      setState(() {
        _savedArtworksCount = artCount;
        if (potsRaw != null && potsRaw.isNotEmpty) {
          final list = jsonDecode(potsRaw) as List<dynamic>;
          if (list.length == 8) {
            _gardenPots = list
                .map((e) => _GardenPot.fromJson(e as Map<String, dynamic>))
                .toList();
          }
        }
        if (cardsRaw != null && cardsRaw.isNotEmpty) {
          final list = jsonDecode(cardsRaw) as List<dynamic>;
          _savedCards = list
              .map((e) => _SavedCardItem.fromJson(e as Map<String, dynamic>))
              .toList();
        }
      });
    } catch (_) {}
  }

  Future<void> _saveGarden() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'carevora_creative_garden_v1',
        jsonEncode(_gardenPots.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _saveArtCount(int count) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('carevora_creative_art_count_v1', count);
    } catch (_) {}
  }

  Future<void> _saveCardsList(List<_SavedCardItem> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'carevora_creative_cards_v1',
        jsonEncode(list.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _telemetryTimer?.cancel();
    ElderActivityTelemetryService.flushToStorage();
    _toastTimer?.cancel();
    _ambientController.dispose();
    _cardTitleController.dispose();
    _cardMessageController.dispose();
    TtsService.instance.stop();
    super.dispose();
  }

  void _showCheerfulToast(String message, {bool speak = false}) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = message);
    if (speak) {
      final isSi = ref.read(languageProvider).isSinhala;
      TtsService.instance.speak(message, isSinhala: isSi);
    }
    _toastTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _toastMessage = null);
    });
  }

  void _handleMandalaTap(Offset localPos, Size canvasSize, bool isSinhala) {
    final center = Offset(canvasSize.width / 2, canvasSize.height / 2);
    final dist = (localPos - center).distance;
    final maxR = math.min(canvasSize.width, canvasSize.height) * 0.44;

    int zoneIndex;
    if (dist <= maxR * 0.22) {
      zoneIndex = 0; // Center lotus heart
    } else if (dist <= maxR * 0.48) {
      final angle = math.atan2(localPos.dy - center.dy, localPos.dx - center.dx);
      final sector = (((angle + math.pi) / (2 * math.pi)) * 8).floor();
      zoneIndex = sector.isEven ? 1 : 2;
    } else if (dist <= maxR * 0.78) {
      final angle = math.atan2(localPos.dy - center.dy, localPos.dx - center.dx);
      final sector = (((angle + math.pi) / (2 * math.pi)) * 12).floor();
      zoneIndex = sector.isEven ? 3 : 4;
    } else if (dist <= maxR * 1.05) {
      zoneIndex = 5;
    } else {
      return;
    }

    setState(() {
      final updated = List<Color>.from(_mandalaPetalColors);
      updated[zoneIndex] = _selectedPaintColor;
      _mandalaPetalColors = updated;
    });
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
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeroHeader(context, isSinhala),
                const SizedBox(height: 18),
                _buildStudioTabSwitcher(isSinhala),
                if (_toastMessage != null) ...[
                  const SizedBox(height: 14),
                  _buildCheerBanner(_toastMessage!),
                ],
                const SizedBox(height: 20),
                if (_activeTab == _CreativeTab.painting)
                  _buildPaintingStudio(isSinhala)
                else if (_activeTab == _CreativeTab.garden)
                  _buildFlowerGardenStudio(isSinhala)
                else if (_activeTab == _CreativeTab.lanternCraft)
                  _buildLanternCraftStudio(isSinhala)
                else
                  _buildGreetingCardStudio(isSinhala),
                const SizedBox(height: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // HERO HEADER (SAME COHESIVE CAREVORA THEME)
  // ===========================================================================
  Widget _buildHeroHeader(BuildContext context, bool isSinhala) {
    final bloomingCount = _gardenPots.where((p) => p.stage >= 4).length;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF064E3B),
            Color(0xFF047857),
            Color(0xFF0D9488),
            Color(0xFF4F46E5),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF047857).withValues(alpha: 0.24),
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
                    TtsService.instance.stop();
                    context.go('/dashboard/elder-home');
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
                          isSinhala ? 'මුල් පිටුවට' : 'Home',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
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
                        ? '🎨 නිර්මාණාත්මක විනෝදාංශ මැදිරිය'
                        : '🎨 Creative Art & Garden Joy Studio',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isSinhala
                        ? 'චිත්‍ර පාට කරන්න • මල් වත්තේ පැළ වවන්න • වෙසක් කූඩු හදන්න • සුබ පැතුම් කාඩ් සාදන්න!'
                        : 'Paint mandalas • Grow flowers • Craft glowing lanterns • Create greeting cards right here!',
                    style: TextStyle(
                      fontSize: 13.5,
                      color: Colors.white.withValues(alpha: 0.90),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _buildHeaderBadge(
                emoji: '🎨',
                text: isSinhala
                    ? 'චිත්‍ර $_savedArtworksCount'
                    : 'Artworks $_savedArtworksCount',
              ),
              _buildHeaderBadge(
                emoji: '🌸',
                text: isSinhala
                    ? 'පිපුණු මල් $bloomingCount'
                    : 'Blooms $bloomingCount',
              ),
              _buildHeaderBadge(
                emoji: '💌',
                text: isSinhala
                    ? 'කාඩ් ${_savedCards.length}'
                    : 'Cards ${_savedCards.length}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderBadge({required String emoji, required String text}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 15)),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // STUDIO NAVIGATION PILLS
  // ===========================================================================
  Widget _buildStudioTabSwitcher(bool isSinhala) {
    final tabs = <(_CreativeTab, String, String, String, Color)>[
      (
        _CreativeTab.painting,
        '🎨',
        isSinhala ? 'චිත්‍ර හා වර්ණ ගැන්වීම' : 'Paint & Mandala',
        isSinhala ? 'තට්ටු කර පාට කරන්න' : 'Tap to color',
        const Color(0xFF059669),
      ),
      (
        _CreativeTab.garden,
        '🌸',
        isSinhala ? 'මගේ මල් වත්ත' : 'Flower Garden',
        isSinhala ? 'මල් වවා වතුර දමන්න' : 'Plant & water blooms',
        const Color(0xFFDB2777),
      ),
      (
        _CreativeTab.lanternCraft,
        '🏮',
        isSinhala ? 'වෙසක් කූඩු අත්කම්' : 'Lantern Craft',
        isSinhala ? 'දිලිසෙන කූඩුවක් හදන්න' : 'Craft glowing lanterns',
        const Color(0xFFD97706),
      ),
      (
        _CreativeTab.greetingCard,
        '💌',
        isSinhala ? 'සුබ පැතුම් කාඩ්පත' : 'Wish Cards',
        isSinhala ? 'ආදරණීය පැතුමක් ලියන්න' : 'Design heartfelt cards',
        const Color(0xFF6D28D9),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 900
            ? 4
            : (constraints.maxWidth >= 520 ? 2 : 1);
        final spacing = 12.0;
        final itemWidth = (constraints.maxWidth - (cols - 1) * spacing) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: tabs.map((t) {
            final (tab, emoji, title, sub, color) = t;
            final active = _activeTab == tab;

            return SizedBox(
              width: itemWidth,
              child: Material(
                color: active ? color : Colors.white,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  onTap: () => setState(() => _activeTab = tab),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: active ? color : AppColors.border,
                        width: active ? 2 : 1.3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (active ? color : const Color(0xFF0F172A))
                              .withValues(alpha: active ? 0.20 : 0.04),
                          blurRadius: active ? 16 : 8,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: active
                                ? Colors.white.withValues(alpha: 0.22)
                                : color.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Center(
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: active ? Colors.white : AppColors.navy,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: active
                                      ? Colors.white.withValues(alpha: 0.88)
                                      : AppColors.muted,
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
          }).toList(),
        );
      },
    );
  }

  Widget _buildCheerBanner(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFDCFCE7), Color(0xFFD1FAE5)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF34D399)),
      ),
      child: Row(
        children: [
          const Text('✨', style: TextStyle(fontSize: 20)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Color(0xFF065F46),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // STUDIO 1: INTERACTIVE PAINTING & MANDALA COLORING
  // ===========================================================================
  Widget _buildPaintingStudio(bool isSinhala) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF059669).withValues(alpha: 0.08),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isSinhala
                        ? '🪷 නෙළුම් මැන්ඩලා සහ නිදහස් චිත්‍ර පුවරුව'
                        : '🪷 Lotus Mandala Coloring & Freehand Canvas',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isFreehandMode
                        ? (isSinhala
                            ? 'ඔබ කැමති පාටක් තෝරා සුදු පුවරුව මත නිදහසේ අඳින්න.'
                            : 'Choose a bright color and paint freely on the canvas.')
                        : (isSinhala
                            ? 'පාටක් තෝරා නෙළුම් මලේ පෙති මත ඔබන්න — එසැණින් වර්ණ ගැන්වේ!'
                            : 'Pick a color below and tap any petal or ring to fill it with joy!'),
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.body,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildModeChip(
                      active: !_isFreehandMode,
                      label: isSinhala ? '🪷 පෙති වර්ණ ගැන්වීම' : '🪷 Color Mandala',
                      onTap: () => setState(() => _isFreehandMode = false),
                    ),
                    _buildModeChip(
                      active: _isFreehandMode,
                      label: isSinhala ? '🖌️ නිදහස් චිත්‍ර' : '🖌️ Freehand Brush',
                      onTap: () => setState(() => _isFreehandMode = true),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;

              final canvasBox = AspectRatio(
                aspectRatio: wide ? 1.25 : 1.05,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFCFDFD),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFFA7F3D0),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: _isFreehandMode
                        ? GestureDetector(
                            onPanStart: (details) {
                              setState(() {
                                _activeStroke = _StrokePath(
                                  color: _selectedPaintColor,
                                  strokeWidth: _brushWidth,
                                  points: [details.localPosition],
                                );
                                _freehandStrokes.add(_activeStroke!);
                              });
                            },
                            onPanUpdate: (details) {
                              if (_activeStroke == null) return;
                              setState(() {
                                _activeStroke!.points.add(
                                  details.localPosition,
                                );
                              });
                            },
                            onPanEnd: (_) => _activeStroke = null,
                            child: CustomPaint(
                              painter: _FreehandPainter(
                                strokes: _freehandStrokes,
                              ),
                              size: Size.infinite,
                            ),
                          )
                        : LayoutBuilder(
                            builder: (ctx, box) {
                              final size = Size(box.maxWidth, box.maxHeight);
                              return GestureDetector(
                                onTapDown: (details) => _handleMandalaTap(
                                  details.localPosition,
                                  size,
                                  isSinhala,
                                ),
                                child: CustomPaint(
                                  painter: _LotusMandalaPainter(
                                    zoneColors: _mandalaPetalColors,
                                  ),
                                  size: size,
                                ),
                              );
                            },
                          ),
                  ),
                ),
              );

              final paletteControls = Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isSinhala ? '🎨 වර්ණ තෝරන්න' : '🎨 Choose Your Color',
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: _paletteColors.map((c) {
                        final selected = _selectedPaintColor == c;
                        return GestureDetector(
                          onTap: () => setState(() => _selectedPaintColor = c),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? AppColors.navy
                                    : const Color(0xFFCBD5E1),
                                width: selected ? 3.5 : 1.5,
                              ),
                              boxShadow: selected
                                  ? [
                                      BoxShadow(
                                        color: c.withValues(alpha: 0.45),
                                        blurRadius: 10,
                                      ),
                                    ]
                                  : null,
                            ),
                            child: selected
                                ? Icon(
                                    LucideIcons.check,
                                    size: 20,
                                    color: c == Colors.white
                                        ? AppColors.navy
                                        : Colors.white,
                                  )
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                    if (_isFreehandMode) ...[
                      const SizedBox(height: 18),
                      Text(
                        isSinhala ? '🖌️ පින්සලේ ප්‍රමාණය' : '🖌️ Brush Size',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _buildSizeChip(5.0, isSinhala ? 'සිහින්' : 'Fine'),
                          const SizedBox(width: 8),
                          _buildSizeChip(10.0, isSinhala ? 'මධ්‍යම' : 'Medium'),
                          const SizedBox(width: 8),
                          _buildSizeChip(18.0, isSinhala ? 'මහත' : 'Bold'),
                        ],
                      ),
                    ] else ...[
                      const SizedBox(height: 18),
                      Text(
                        isSinhala
                            ? '✨ ක්ෂණික වර්ණ රටා'
                            : '✨ Instant Palette Ideas',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () => setState(() {
                              _mandalaPetalColors = const [
                                Color(0xFFF59E0B),
                                Color(0xFFEC4899),
                                Color(0xFFF472B6),
                                Color(0xFF8B5CF6),
                                Color(0xFF38BDF8),
                                Color(0xFF10B981),
                              ];
                            }),
                            child: Text(
                              isSinhala ? '🌸 නෙළුම් රටාව' : '🌸 Lotus Glow',
                            ),
                          ),
                          OutlinedButton(
                            onPressed: () => setState(() {
                              _mandalaPetalColors = const [
                                Color(0xFFEF4444),
                                Color(0xFFF59E0B),
                                Color(0xFFFEF08A),
                                Color(0xFF06B6D4),
                                Color(0xFF3B82F6),
                                Color(0xFF84CC16),
                              ];
                            }),
                            child: Text(
                              isSinhala ? '🌞 සූර්ය රටාව' : '🌞 Sunburst',
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              setState(() {
                                if (_isFreehandMode) {
                                  if (_freehandStrokes.isNotEmpty) {
                                    _freehandStrokes.removeLast();
                                  }
                                } else {
                                  _mandalaPetalColors = [
                                    const Color(0xFFFEF08A),
                                    const Color(0xFFF9A8D4),
                                    const Color(0xFFFBCFE8),
                                    const Color(0xFFDDD6FE),
                                    const Color(0xFFBAE6FD),
                                    const Color(0xFFD1FAE5),
                                  ];
                                }
                              });
                            },
                            icon: const Icon(LucideIcons.undo2, size: 17),
                            label: Text(
                              _isFreehandMode
                                  ? (isSinhala ? 'ආපසු' : 'Undo')
                                  : (isSinhala ? 'මුල සිට' : 'Reset'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              setState(() {
                                if (_isFreehandMode) {
                                  _freehandStrokes.clear();
                                } else {
                                  _mandalaPetalColors = List.filled(
                                    6,
                                    Colors.white,
                                  );
                                }
                              });
                            },
                            icon: const Icon(LucideIcons.eraser, size: 17),
                            label: Text(isSinhala ? 'මකන්න' : 'Clear'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () {
                        final nextCount = _savedArtworksCount + 1;
                        setState(() => _savedArtworksCount = nextCount);
                        _saveArtCount(nextCount);
                        _showCheerfulToast(
                          isSinhala
                              ? 'හරිම ලස්සනයි! ඔබේ චිත්‍ර නිර්මාණය #$nextCount සුරකින ලදී!'
                              : 'Wonderful work! Your artwork #$nextCount has been saved!',
                          speak: true,
                        );
                      },
                      icon: const Icon(LucideIcons.sparkles, size: 18),
                      label: Text(
                        isSinhala
                            ? 'මගේ චිත්‍රය සුරකින්න'
                            : 'Save My Artwork',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ],
                ),
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: canvasBox),
                    const SizedBox(width: 20),
                    Expanded(flex: 2, child: paletteControls),
                  ],
                );
              }
              return Column(
                children: [
                  canvasBox,
                  const SizedBox(height: 16),
                  paletteControls,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildModeChip({
    required bool active,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: active ? const Color(0xFF059669) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: active ? Colors.white : AppColors.navy,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSizeChip(double width, String label) {
    final active = (_brushWidth - width).abs() < 1.0;
    return Expanded(
      child: Material(
        color: active ? const Color(0xFF059669) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: () => setState(() => _brushWidth = width),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: active ? const Color(0xFF059669) : AppColors.border,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: active ? Colors.white : AppColors.navy,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // STUDIO 2: INTERACTIVE VIRTUAL FLOWER GARDEN
  // ===========================================================================
  Widget _buildFlowerGardenStudio(bool isSinhala) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFDB2777).withValues(alpha: 0.08),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isSinhala
                        ? '🌸 මගේ සුන්දර මල් වත්ත'
                        : '🌸 My Interactive Sunlit Flower Garden',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isSinhala
                        ? 'මල් වර්ගයක් තෝරා හිස් පෝච්චියක සිටුවන්න, ඉන්පසු වතුර දමා මල් පිපෙනු බලන්න!'
                        : 'Pick a flower seedling, tap an empty pot to plant, and water your pots to watch blooms open!',
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.body,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              FilledButton.icon(
                onPressed: () {
                  setState(() {
                    _gardenPots = _gardenPots.map((pot) {
                      if (pot.stage == 0) return pot;
                      return _GardenPot(
                        flowerId: pot.flowerId,
                        stage: (pot.stage + 1).clamp(1, 4),
                      );
                    }).toList();
                  });
                  _saveGarden();
                  _showCheerfulToast(
                    isSinhala
                        ? '💧 සියලුම මල් පැළවලට ආදරයෙන් වතුර දැමුවා! මල් සතුටින් වැඩේ!'
                        : '💧 Watered every plant! Watch your flowers grow & bloom!',
                    speak: true,
                  );
                },
                icon: const Icon(LucideIcons.droplets, size: 18),
                label: Text(
                  isSinhala
                      ? 'සියලු මල්වලට වතුර දමන්න'
                      : 'Water Entire Garden',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Seedling Tray
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFDF2F8),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFFBCFE8)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSinhala
                      ? '🌱 සිටුවීමට මල් පැළයක් තෝරන්න:'
                      : '🌱 Pick a flower to plant in any empty pot:',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF9D174D),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _flowerTypes.map((f) {
                    final (id, emoji, nameSi, nameEn, color) = f;
                    final selected = _selectedSeedling == id;
                    return Material(
                      color: selected ? color : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        onTap: () => setState(() => _selectedSeedling = id),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: selected ? color : const Color(0xFFFBCFE8),
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(emoji, style: const TextStyle(fontSize: 18)),
                              const SizedBox(width: 7),
                              Text(
                                isSinhala ? nameSi : nameEn,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: selected ? Colors.white : AppColors.navy,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          // Sunlit Garden 8-Pot Grid
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFE0F2FE),
                  Color(0xFFECFDF5),
                  Color(0xFFDCFCE7),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFA7F3D0)),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 900
                    ? 4
                    : (constraints.maxWidth >= 520 ? 2 : 1);
                final spacing = 14.0;
                final potWidth =
                    (constraints.maxWidth - (cols - 1) * spacing) / cols;

                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: List.generate(_gardenPots.length, (idx) {
                    final pot = _gardenPots[idx];
                    final flowerInfo = _flowerTypes.firstWhere(
                      (e) => e.$1 == pot.flowerId,
                      orElse: () => _flowerTypes.first,
                    );
                    final (_, flowerEmoji, nameSi, nameEn, flowerColor) =
                        flowerInfo;

                    String stageEmoji;
                    String stageLabel;
                    if (pot.stage == 0) {
                      stageEmoji = '🪴';
                      stageLabel = isSinhala ? 'හිස් පෝච්චිය' : 'Empty Pot';
                    } else if (pot.stage == 1) {
                      stageEmoji = '🫘';
                      stageLabel = isSinhala ? 'බීජය සිටෙව්වා' : 'Planted Seed';
                    } else if (pot.stage == 2) {
                      stageEmoji = '🌱';
                      stageLabel = isSinhala ? 'අලුත් පැළය' : 'Sprouting';
                    } else if (pot.stage == 3) {
                      stageEmoji = '🌷';
                      stageLabel = isSinhala ? 'මල් පොහොට්ටුව' : 'Budding';
                    } else {
                      stageEmoji = flowerEmoji;
                      stageLabel = isSinhala ? 'සම්පූර්ණ මල පිපුණා!' : 'Full Bloom!';
                    }

                    return SizedBox(
                      width: potWidth,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: pot.stage >= 4
                                ? flowerColor.withValues(alpha: 0.55)
                                : const Color(0xFFCBD5E1),
                            width: pot.stage >= 4 ? 2 : 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: flowerColor.withValues(
                                alpha: pot.stage >= 4 ? 0.14 : 0.04,
                              ),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            AnimatedBuilder(
                              animation: _ambientController,
                              builder: (context, child) {
                                final sway = pot.stage >= 3
                                    ? math.sin(
                                            _ambientController.value * math.pi * 2 +
                                                idx,
                                          ) *
                                          0.07
                                    : 0.0;
                                return Transform.rotate(
                                  angle: sway,
                                  child: child,
                                );
                              },
                              child: Container(
                                width: 68,
                                height: 68,
                                decoration: BoxDecoration(
                                  color: pot.stage == 0
                                      ? const Color(0xFFF1F5F9)
                                      : flowerColor.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  stageEmoji,
                                  style: TextStyle(
                                    fontSize: pot.stage >= 4 ? 38 : 32,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              pot.stage == 0
                                  ? (isSinhala ? 'අලුත් පැළයක්' : 'New Pot')
                                  : (isSinhala ? nameSi : nameEn),
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.navy,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              stageLabel,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: pot.stage >= 4
                                    ? flowerColor
                                    : AppColors.muted,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton(
                                    onPressed: () {
                                      setState(() {
                                        final updated = List<_GardenPot>.from(
                                          _gardenPots,
                                        );
                                        if (pot.stage == 0) {
                                          updated[idx] = _GardenPot(
                                            flowerId: _selectedSeedling,
                                            stage: 1,
                                          );
                                          _showCheerfulToast(
                                            isSinhala
                                                ? '🌱 අලුත් මල් පැළයක් සිටෙව්වා! දැන් වතුර දමන්න!'
                                                : '🌱 Planted a new seedling! Tap Water to grow it!',
                                          );
                                        } else if (pot.stage < 4) {
                                          final nextStage = pot.stage + 1;
                                          updated[idx] = _GardenPot(
                                            flowerId: pot.flowerId,
                                            stage: nextStage,
                                          );
                                          if (nextStage == 4) {
                                            _showCheerfulToast(
                                              isSinhala
                                                  ? '🌸 හරිම සුන්දරයි! $nameSi මල ලස්සනට පිපුණා!'
                                                  : '🌸 Lovely! Your $nameEn is in full bloom!',
                                              speak: true,
                                            );
                                          }
                                        } else {
                                          updated[idx] = _GardenPot(
                                            flowerId: _selectedSeedling,
                                            stage: 1,
                                          );
                                        }
                                        _gardenPots = updated;
                                      });
                                      _saveGarden();
                                    },
                                    style: FilledButton.styleFrom(
                                      backgroundColor: pot.stage == 0
                                          ? const Color(0xFF059669)
                                          : (pot.stage < 4
                                              ? const Color(0xFF0284C7)
                                              : flowerColor),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 9,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: Text(
                                      pot.stage == 0
                                          ? (isSinhala ? '🌱 සිටුවන්න' : '🌱 Plant')
                                          : (pot.stage < 4
                                              ? (isSinhala
                                                  ? '💧 වතුර දමන්න'
                                                  : '💧 Water')
                                              : (isSinhala
                                                  ? '🔄 අලුත් මලක්'
                                                  : '🔄 Replant')),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // STUDIO 3: INTERACTIVE VESAK LANTERN & CRAFT STUDIO
  // ===========================================================================
  Widget _buildLanternCraftStudio(bool isSinhala) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFD97706).withValues(alpha: 0.08),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isSinhala
                ? '🏮 දිලිසෙන වෙසක් කූඩු හා සැරසිලි නිර්මාණය'
                : '🏮 Interactive Glowing Vesak Lantern Craft',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isSinhala
                ? 'කූඩුවේ හැඩය, කඩදාසි පාට සහ රැළි දිග තෝරාගෙන පහන දල්වා බලන්න!'
                : 'Pick a traditional lantern shape, paper colors, and switch on the warm glow!',
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.body,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;

              final previewCard = AnimatedBuilder(
                animation: _ambientController,
                builder: (context, _) {
                  return Container(
                    height: 390,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: _nightSkyPreview
                            ? const [
                                Color(0xFF0F172A),
                                Color(0xFF1E1B4B),
                                Color(0xFF312E81),
                              ]
                            : const [
                                Color(0xFFFEF3C7),
                                Color(0xFFFDE68A),
                                Color(0xFFFBCFE8),
                              ],
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0xFFFCD34D)),
                    ),
                    child: CustomPaint(
                      painter: _LanternCraftPainter(
                        shapeIndex: _lanternShapeIndex,
                        bodyColor: _lanternBodyColor,
                        trimColor: _lanternTrimColor,
                        lightOn: _lanternLightOn,
                        tailLevel: _tailLengthLevel,
                        pulse: _ambientController.value,
                      ),
                      size: Size.infinite,
                    ),
                  );
                },
              );

              final controlsPanel = Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isSinhala ? '1. කූඩුවේ හැඩය' : '1. Lantern Shape',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildLanternChoiceChip(
                          0,
                          isSinhala ? '🏮 අටපට්ටම' : 'Octagon',
                        ),
                        _buildLanternChoiceChip(
                          1,
                          isSinhala ? '🪷 නෙළුම් කූඩුව' : 'Lotus Lantern',
                        ),
                        _buildLanternChoiceChip(
                          2,
                          isSinhala ? '⭐ තරු කූඩුව' : 'Star Lantern',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isSinhala ? '2. කඩදාසි පාට' : '2. Paper Color',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 9,
                      runSpacing: 9,
                      children: const [
                        Color(0xFFF43F5E),
                        Color(0xFFEC4899),
                        Color(0xFF8B5CF6),
                        Color(0xFF0EA5E9),
                        Color(0xFF10B981),
                        Color(0xFFF59E0B),
                      ].map((c) {
                        final selected = _lanternBodyColor == c;
                        return GestureDetector(
                          onTap: () => setState(() => _lanternBodyColor = c),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected ? AppColors.navy : Colors.white,
                                width: selected ? 3.5 : 2,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isSinhala ? '3. රැළි පටි පාට' : '3. Ribbon Trim Color',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 9,
                      runSpacing: 9,
                      children: const [
                        Color(0xFFF59E0B),
                        Color(0xFFFFFFFF),
                        Color(0xFF38BDF8),
                        Color(0xFFF472B6),
                        Color(0xFF34D399),
                      ].map((c) {
                        final selected = _lanternTrimColor == c;
                        return GestureDetector(
                          onTap: () => setState(() => _lanternTrimColor = c),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? AppColors.navy
                                    : const Color(0xFFCBD5E1),
                                width: selected ? 3.5 : 1.5,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: _lanternLightOn,
                            onChanged: (v) {
                              setState(() => _lanternLightOn = v);
                              if (v) {
                                _showCheerfulToast(
                                  isSinhala
                                      ? '🏮 හරිම අලංකාරයි! ඔබේ වෙසක් කූඩුව දැන් දිලිසෙනවා!'
                                      : '🏮 Beautiful! Your handcrafted lantern is glowing!',
                                  speak: true,
                                );
                              }
                            },
                            title: Text(
                              isSinhala ? '💡 පහන දල්වන්න' : '💡 Glow Light',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: _nightSkyPreview,
                            onChanged: (v) =>
                                setState(() => _nightSkyPreview = v),
                            title: Text(
                              isSinhala ? '🌙 රාත්‍රී අහස' : '🌙 Night Sky',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          isSinhala ? 'රැළි දිග:' : 'Tail Frills:',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ...[1, 2, 3].map(
                          (lvl) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text('$lvl'),
                              selected: _tailLengthLevel == lvl,
                              onSelected: (_) =>
                                  setState(() => _tailLengthLevel = lvl),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: previewCard),
                    const SizedBox(width: 20),
                    Expanded(flex: 2, child: controlsPanel),
                  ],
                );
              }
              return Column(
                children: [
                  previewCard,
                  const SizedBox(height: 16),
                  controlsPanel,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildLanternChoiceChip(int idx, String label) {
    final active = _lanternShapeIndex == idx;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: active ? Colors.white : AppColors.navy,
        ),
      ),
      selected: active,
      selectedColor: const Color(0xFFD97706),
      onSelected: (_) => setState(() => _lanternShapeIndex = idx),
    );
  }

  // ===========================================================================
  // STUDIO 4: GREETING CARD & POEM CREATOR
  // ===========================================================================
  Widget _buildGreetingCardStudio(bool isSinhala) {
    final theme = _cardThemes[_cardThemeIndex % _cardThemes.length];

    final presetWishes = isSinhala
        ? [
            (
              'ආදරණීය උදෑසන සුබ පැතුම්!',
              'මල් සුවඳ මෙන් ඔබේ දවස සතුටින්, සැනසීමෙන් සහ නිරෝගී සුවයෙන් පිරේවා!',
            ),
            (
              'මගේ දරු මුණුබුරන්ට ආශිර්වාදය',
              'ඔබ සැමගේ ජීවිත ආලෝකවත් වී, සෑම පියවරක්ම සාර්ථක හා ප්‍රීතිමත් වේවා!',
            ),
            (
              'සොඳුරු සන්ධ්‍යා සිතුවිල්ලක්',
              'සන්සුන් සුළඟ මෙන් හදවත නිවී, හෙට දවසත් සිනහවෙන් පිරි සුබ දවසක් වේවා!',
            ),
          ]
        : [
            (
              'Warm Morning Blessings!',
              'May today bring you gentle joy, bright sunshine, and peaceful moments.',
            ),
            (
              'Loving Wishes to Family',
              'Sending warm hugs, bright smiles, and endless blessings to every loved one.',
            ),
            (
              'Evening Peace & Gratitude',
              'Grateful for happy memories, kind friends, and calm restful evenings.',
            ),
          ];

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6D28D9).withValues(alpha: 0.08),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isSinhala
                ? '💌 ආදරණීය සුබ පැතුම් කාඩ්පත් නිර්මාණය'
                : '💌 Create Your Joyful Greeting Card',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isSinhala
                ? 'කාඩ්පතේ වර්ණය හා මල් සැරසිල්ල තෝරා, සුබ පැතුමක් ලියා හඬින් අසා බලන්න!'
                : 'Customize a cheerful wish card, hear it read aloud, and save it to your gallery.',
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.body,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;

              final preview = Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [theme[0], theme[1]],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: theme[2].withValues(alpha: 0.35),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: theme[2].withValues(alpha: 0.14),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(_cardSticker, style: const TextStyle(fontSize: 54)),
                    const SizedBox(height: 14),
                    Text(
                      _cardTitleController.text.trim().isEmpty
                          ? (isSinhala ? 'සුබ පැතුම්!' : 'Warm Wishes!')
                          : _cardTitleController.text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: theme[2],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _cardMessageController.text.trim().isEmpty
                          ? (isSinhala
                              ? 'සතුට හා සැනසීම පිරුණු සුබ දවසක් වේවා!'
                              : 'Wishing you a calm, joyful day!')
                          : _cardMessageController.text,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16.5,
                        height: 1.55,
                        fontWeight: FontWeight.w600,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '🌸 Carevora Creative Joy 🌸',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: theme[2],
                        ),
                      ),
                    ),
                  ],
                ),
              );

              final editor = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isSinhala
                        ? '✨ පහසු පැතුම් වාක්‍ය තෝරන්න:'
                        : '✨ Quick Inspiration Wishes:',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: presetWishes.map((w) {
                      return OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _cardTitleController.text = w.$1;
                            _cardMessageController.text = w.$2;
                          });
                        },
                        child: Text(w.$1, overflow: TextOverflow.ellipsis),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _cardTitleController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: isSinhala ? 'මාතෘකාව' : 'Card Heading',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _cardMessageController,
                    maxLines: 3,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: isSinhala ? 'ඔබේ පැතුම / කවිය' : 'Your Wish',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        isSinhala ? 'සැරසිල්ල:' : 'Sticker:',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(width: 8),
                      ...['🪷', '🌸', '🦋', '🌞', '🕊️', '💖'].map(
                        (s) => InkWell(
                          onTap: () => setState(() => _cardSticker = s),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            margin: const EdgeInsets.only(right: 4),
                            decoration: BoxDecoration(
                              color: _cardSticker == s
                                  ? theme[2].withValues(alpha: 0.16)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(s, style: const TextStyle(fontSize: 22)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        isSinhala ? 'වර්ණය:' : 'Theme:',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(width: 10),
                      ...List.generate(_cardThemes.length, (i) {
                        final t = _cardThemes[i];
                        return GestureDetector(
                          onTap: () => setState(() => _cardThemeIndex = i),
                          child: Container(
                            width: 30,
                            height: 30,
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(
                              color: t[1],
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _cardThemeIndex == i
                                    ? t[2]
                                    : Colors.grey.shade300,
                                width: _cardThemeIndex == i ? 3 : 1.2,
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            TtsService.instance.speak(
                              '${_cardTitleController.text}. ${_cardMessageController.text}',
                              isSinhala: isSinhala,
                            );
                          },
                          icon: const Icon(LucideIcons.volume2, size: 18),
                          label: Text(
                            isSinhala ? 'හඬින් අසන්න' : 'Read Aloud',
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            final item = _SavedCardItem(
                              title: _cardTitleController.text.trim(),
                              message: _cardMessageController.text.trim(),
                              sticker: _cardSticker,
                              themeIndex: _cardThemeIndex,
                            );
                            final updated = [item, ..._savedCards].take(6).toList();
                            setState(() => _savedCards = updated);
                            _saveCardsList(updated);
                            _showCheerfulToast(
                              isSinhala
                                  ? '💌 ඔබේ සුබ පැතුම් කාඩ්පත සාර්ථකව සුරකින ලදී!'
                                  : '💌 Saved your lovely greeting card!',
                              speak: true,
                            );
                          },
                          icon: const Icon(LucideIcons.bookmarkCheck, size: 18),
                          label: Text(
                            isSinhala ? 'කාඩ්පත සුරකින්න' : 'Save Card',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF6D28D9),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: preview),
                    const SizedBox(width: 22),
                    Expanded(flex: 6, child: editor),
                  ],
                );
              }
              return Column(
                children: [
                  preview,
                  const SizedBox(height: 18),
                  editor,
                ],
              );
            },
          ),
          if (_savedCards.isNotEmpty) ...[
            const SizedBox(height: 22),
            Text(
              isSinhala ? '📚 මා සෑදූ කාඩ්පත් එකතුව' : '📚 My Saved Cards',
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: _savedCards.map((c) {
                final t = _cardThemes[c.themeIndex % _cardThemes.length];
                return Container(
                  width: 260,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [t[0], t[1]]),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: t[2].withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(c.sticker, style: const TextStyle(fontSize: 22)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: t[2],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        c.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.navy,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

// =============================================================================
// CUSTOM PAINTERS FOR INTERACTIVE PAINTING & LANTERN CRAFTS
// =============================================================================

class _LotusMandalaPainter extends CustomPainter {
  final List<Color> zoneColors;

  const _LotusMandalaPainter({required this.zoneColors});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) * 0.44;
    final outlinePaint = Paint()
      ..color = const Color(0xFF334155)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    // Outer Aura Ring
    canvas.drawCircle(
      center,
      maxR * 1.02,
      Paint()..color = zoneColors[5].withValues(alpha: 0.45),
    );
    canvas.drawCircle(center, maxR * 1.02, outlinePaint);

    // 12 Outer Lotus Petals (zones 3 & 4)
    for (int i = 0; i < 12; i++) {
      final angle = (i * 2 * math.pi) / 12;
      final fillColor = i.isEven ? zoneColors[3] : zoneColors[4];
      _drawPetal(
        canvas,
        center,
        angle,
        innerR: maxR * 0.36,
        outerR: maxR * 0.96,
        widthFactor: 0.25,
        fillColor: fillColor,
        strokePaint: outlinePaint,
      );
    }

    // 8 Inner Lotus Petals (zones 1 & 2)
    for (int i = 0; i < 8; i++) {
      final angle = (i * 2 * math.pi) / 8 + math.pi / 8;
      final fillColor = i.isEven ? zoneColors[1] : zoneColors[2];
      _drawPetal(
        canvas,
        center,
        angle,
        innerR: maxR * 0.16,
        outerR: maxR * 0.56,
        widthFactor: 0.28,
        fillColor: fillColor,
        strokePaint: outlinePaint,
      );
    }

    // Center Lotus Heart (zone 0)
    canvas.drawCircle(center, maxR * 0.22, Paint()..color = zoneColors[0]);
    canvas.drawCircle(center, maxR * 0.22, outlinePaint);
    canvas.drawCircle(
      center,
      maxR * 0.08,
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  void _drawPetal(
    Canvas canvas,
    Offset center,
    double angle, {
    required double innerR,
    required double outerR,
    required double widthFactor,
    required Color fillColor,
    required Paint strokePaint,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    final path = Path()
      ..moveTo(innerR, 0)
      ..quadraticBezierTo(
        (innerR + outerR) * 0.55,
        -outerR * widthFactor,
        outerR,
        0,
      )
      ..quadraticBezierTo(
        (innerR + outerR) * 0.55,
        outerR * widthFactor,
        innerR,
        0,
      )
      ..close();

    canvas.drawPath(path, Paint()..color = fillColor);
    canvas.drawPath(path, strokePaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LotusMandalaPainter oldDelegate) => true;
}

class _FreehandPainter extends CustomPainter {
  final List<_StrokePath> strokes;

  const _FreehandPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = s.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (s.points.length == 1) {
        canvas.drawCircle(
          s.points.first,
          s.strokeWidth / 2,
          Paint()..color = s.color,
        );
        continue;
      }

      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (int i = 1; i < s.points.length; i++) {
        path.lineTo(s.points[i].dx, s.points[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FreehandPainter oldDelegate) => true;
}

class _LanternCraftPainter extends CustomPainter {
  final int shapeIndex;
  final Color bodyColor;
  final Color trimColor;
  final bool lightOn;
  final int tailLevel;
  final double pulse;

  const _LanternCraftPainter({
    required this.shapeIndex,
    required this.bodyColor,
    required this.trimColor,
    required this.lightOn,
    required this.tailLevel,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height * 0.41;
    final radius = math.min(size.width, size.height) * 0.24;

    // Hanging cord
    canvas.drawLine(
      Offset(cx, 0),
      Offset(cx, cy - radius * 0.9),
      Paint()
        ..color = trimColor
        ..strokeWidth = 3,
    );

    // Warm outer halo glow when light is on
    if (lightOn) {
      final glowR = radius * (1.75 + pulse * 0.22);
      canvas.drawCircle(
        Offset(cx, cy),
        glowR,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFEF08A).withValues(alpha: 0.65),
              bodyColor.withValues(alpha: 0.28),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: glowR)),
      );
    }

    // Swaying paper frill tails
    final tailHeight = 44.0 + tailLevel * 32.0;
    final sway = math.sin(pulse * math.pi * 2) * 8.0;
    for (int i = -1; i <= 1; i++) {
      final startX = cx + i * (radius * 0.45);
      final startY = cy + radius * 0.78;
      final tailPath = Path()
        ..moveTo(startX - 7, startY)
        ..quadraticBezierTo(
          startX + sway * 0.6,
          startY + tailHeight * 0.5,
          startX + sway,
          startY + tailHeight,
        )
        ..lineTo(startX + 7 + sway, startY + tailHeight - 10)
        ..quadraticBezierTo(
          startX + 7 + sway * 0.5,
          startY + tailHeight * 0.5,
          startX + 7,
          startY,
        )
        ..close();
      canvas.drawPath(
        tailPath,
        Paint()..color = (i == 0 ? trimColor : bodyColor).withValues(alpha: 0.9),
      );
    }

    // Lantern Body Shape
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        colors: lightOn
            ? [const Color(0xFFFFFBEB), bodyColor]
            : [bodyColor.withValues(alpha: 0.8), bodyColor],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: radius));

    final borderPaint = Paint()
      ..color = trimColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;

    final shapePath = Path();
    if (shapeIndex == 0) {
      // Traditional 8-sided Octagon (Atapattama)
      for (int i = 0; i < 8; i++) {
        final a = (i * math.pi * 2) / 8 - math.pi / 8;
        final pt = Offset(cx + math.cos(a) * radius, cy + math.sin(a) * radius);
        if (i == 0) {
          shapePath.moveTo(pt.dx, pt.dy);
        } else {
          shapePath.lineTo(pt.dx, pt.dy);
        }
      }
      shapePath.close();
    } else if (shapeIndex == 1) {
      // Lotus Layered Lantern
      for (int i = 0; i < 10; i++) {
        final a = (i * math.pi * 2) / 10;
        final r = i.isEven ? radius * 1.08 : radius * 0.78;
        final pt = Offset(cx + math.cos(a) * r, cy + math.sin(a) * r);
        if (i == 0) {
          shapePath.moveTo(pt.dx, pt.dy);
        } else {
          shapePath.lineTo(pt.dx, pt.dy);
        }
      }
      shapePath.close();
    } else {
      // Traditional Star Lantern
      for (int i = 0; i < 12; i++) {
        final a = (i * math.pi * 2) / 12 - math.pi / 2;
        final r = i.isEven ? radius * 1.15 : radius * 0.56;
        final pt = Offset(cx + math.cos(a) * r, cy + math.sin(a) * r);
        if (i == 0) {
          shapePath.moveTo(pt.dx, pt.dy);
        } else {
          shapePath.lineTo(pt.dx, pt.dy);
        }
      }
      shapePath.close();
    }

    canvas.drawPath(shapePath, bodyPaint);
    canvas.drawPath(shapePath, borderPaint);

    // Inner glowing bamboo lattice circle
    canvas.drawCircle(
      Offset(cx, cy),
      radius * 0.42,
      Paint()
        ..color = lightOn
            ? const Color(0xFFFEF08A).withValues(alpha: 0.75)
            : Colors.white.withValues(alpha: 0.25),
    );
    canvas.drawCircle(Offset(cx, cy), radius * 0.42, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _LanternCraftPainter oldDelegate) => true;
}
