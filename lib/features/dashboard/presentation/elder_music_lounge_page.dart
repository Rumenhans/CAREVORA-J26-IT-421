import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/services/elder_music_player_service.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../assessment/application/social_audit_service.dart';
import '../../auth/application/auth_controller.dart';

enum _ArtistCategory {
  nandaMalini,
  amaradeva,
  victorRatnayake,
  moreClassics,
  peacefulSounds,
}

class _ElderSong {
  final String id;
  final _ArtistCategory artistCategory;
  final String titleSi;
  final String titleEn;
  final String artistSi;
  final String artistEn;
  final String moodSi;
  final String moodEn;
  final String durationLabel;
  final String memoryNoteSi;
  final String memoryNoteEn;
  final String audioUrl;
  final String fallbackAssetPath;

  const _ElderSong({
    required this.id,
    required this.artistCategory,
    required this.titleSi,
    required this.titleEn,
    required this.artistSi,
    required this.artistEn,
    required this.moodSi,
    required this.moodEn,
    required this.durationLabel,
    required this.memoryNoteSi,
    required this.memoryNoteEn,
    required this.audioUrl,
    required this.fallbackAssetPath,
  });
}

class ElderMusicLoungePage extends ConsumerStatefulWidget {
  const ElderMusicLoungePage({super.key});

  @override
  ConsumerState<ElderMusicLoungePage> createState() =>
      _ElderMusicLoungePageState();
}

class _ElderMusicLoungePageState extends ConsumerState<ElderMusicLoungePage>
    with SingleTickerProviderStateMixin {
  static const List<_ElderSong> _songsCatalog = [
    // =========================================================================
    // 1. VISHARADA NANDA MALINI (විශාරද නන්දා මාලිනී) - 14 FULL SONGS
    // =========================================================================
    _ElderSong(
      id: 'nm_obai_ramya',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'ඔබයි රම්‍ය සඳ කිරණ',
      titleEn: 'Obai Ramya Sada Kirana',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'සඳ එළිය මෙන් සන්සුන්',
      moodEn: 'Moonlit Serenity',
      durationLabel: '04:51',
      memoryNoteSi:
          'සඳ එළියෙන් නැහැවුණු සන්ධ්‍යාවක මෙන් හදවතට ගැඹුරු සැනසීමක් ගෙන එන විශාරද නන්දා මාලිනී මහත්මියගේ අමරණීය ගීතයකි.',
      memoryNoteEn:
          'A deeply soothing classic by Visharada Nanda Malini that brings gentle moonlit peace to the heart.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/Obai%20Ramya%20Sada%20Kirana-Nanda%20Malini.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_ran_kenden',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'රන් කෙන්දෙන් බැඳි අතැඟිලි',
      titleEn: 'Ran Kenden Benda Athengili',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'සෙනෙහස හා බැඳීම',
      moodEn: 'Loving Memories',
      durationLabel: '03:25',
      memoryNoteSi:
          'ජීවිතයේ ආදරණීය බැඳීම් හා සුන්දර අතීත මතකයන් සිහිපත් කරවන මිහිරිම ගීතයකි.',
      memoryNoteEn:
          'A tender timeless melody celebrating lifelong devotion and cherished memories.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/Ran%20Kenden%20Benda%20Athengili%20Ekkala-Nanda%20Malini.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_ammawarune',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'අම්මාවරුනේ සම්බුදු මහිමේ',
      titleEn: 'Ammawarune Sambudu Mahime',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'මව් ගුණ භක්තිය',
      moodEn: 'Maternal Grace',
      durationLabel: '04:37',
      memoryNoteSi:
          'මව් සෙනෙහසේ උතුම් ගුණය හා කරුණාව දෑසට සතුටු කඳුළක් ගෙනෙන සේ ගැයෙන සදාතනික ගීතයකි.',
      memoryNoteEn:
          'A heartfelt tribute to maternal compassion and selfless love cherished across generations.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Ammawarune.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_tharuda_nidana',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'තරූද නිදන මහ රෑ',
      titleEn: 'Tharuda Nidana Maha Raa',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'රාත්‍රී ශාන්තිය',
      moodEn: 'Quiet Night Calm',
      durationLabel: '03:45',
      memoryNoteSi:
          'නිහඬ රාත්‍රියේ සිත සැහැල්ලු කර සුවදායක විවේකයක් ලබා දෙන සන්සුන් ස්වර මාලාවකි.',
      memoryNoteEn:
          'Soothing twilight harmonies perfect for winding down peacefully.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/Tharuda%20Nidana%20Maha%20Raa-Nanda%20Malini.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_poojasanaye',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'පූජාසනයේ ඔබ හිඳුවා',
      titleEn: 'Poojasanaye Oba Hinduwa',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'ගෞරවනීය සෙනෙහස',
      moodEn: 'Reverent Warmth',
      durationLabel: '04:15',
      memoryNoteSi:
          'ගැඹුරු ගෞරවය හා පිරිසිදු භක්තිය කැටි වූ මිහිරි නාද රටාවකි.',
      memoryNoteEn:
          'Expressive vocals rich in warmth, devotion, and poetic grace.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/Poojasanaye%20Oba%20Hinduwa-Nanda%20Malini.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_pipunu_male',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'පිපුණු මලේ රුව',
      titleEn: 'Pipunu Male Ruwa',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'ප්‍රබෝධමත් ගැමි මිහිර',
      moodEn: 'Morning Blossom',
      durationLabel: '03:50',
      memoryNoteSi:
          'උදෑසන මල් වත්තක සුවඳ මෙන් සිතට ප්‍රීතිය හා නැවුම් බව ගෙන එන ජනප්‍රිය ගීතයකි.',
      memoryNoteEn:
          'Bright and uplifting verses reminiscent of fresh morning blossoms.',
      audioUrl:
          'https://archive.org/download/pipunu-male-ruwa/Pipunu_Male_Ruwa.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_raththaran_duwe',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'රත්තරන් දුවේ',
      titleEn: 'Raththaran Duwe',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'දරු සෙනෙහස',
      moodEn: 'Family Blessing',
      durationLabel: '03:49',
      memoryNoteSi:
          'දරු මුණුබුරන් කෙරෙහි ඇති මහා ආදරය හා ආශිර්වාදය සිහිපත් කරවන හදවතට සමීප ගීතයකි.',
      memoryNoteEn:
          'A tender song brimming with parental love and heartfelt blessings.',
      audioUrl:
          'https://archive.org/download/raththaran-duwe/Raththaran%20Duwe.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_poojaneeya_wu',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'පූජනීය වූ ප්‍රේම ප්‍රසාදේ',
      titleEn: 'Poojaneeya Wu Prema Prasade',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'සංයමය හා සාමය',
      moodEn: 'Graceful Calm',
      durationLabel: '03:48',
      memoryNoteSi:
          'සන්සුන් වාදන රටා මැද ගැයෙන සිත නිවන සම්භාව්‍ය නිර්මාණයකි.',
      memoryNoteEn:
          'Elegant melody paired with serene orchestration.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/Poojaneeya%20Wu%20Prema%20Prasade-Nanda%20Malini.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_udagu_liyan',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'උඩඟු ලියන් ගොතා බඳින',
      titleEn: 'Udagu Liyan Gotha Bandina',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'ගැඹුරු සාහිත්‍ය රසය',
      moodEn: 'Classic Poetic Beauty',
      durationLabel: '05:00',
      memoryNoteSi:
          'සරල ජීවිතයේ සුන්දරත්වය හා අහිංසක මල් සුවඳ ගැන කියැවෙන විශිෂ්ට ගීතයකි.',
      memoryNoteEn:
          'Poetic reflections celebrating humble beauty over pride.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/nanda_malani_udagu_liyan.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_lowe_sonduru',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'ලොවේ සොඳුරු',
      titleEn: 'Lowe Sonduru',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'සොඳුරු සිතුවිලි',
      moodEn: 'Gentle Joy',
      durationLabel: '03:03',
      memoryNoteSi:
          'ලෝකයේ සුන්දරත්වය දෙස සාමකාමීව බැලීමට උගන්වන මිහිරි ගීතයකි.',
      memoryNoteEn:
          'Warm lyrics inviting calm appreciation of life’s quiet wonders.',
      audioUrl:
          'https://archive.org/download/lowe-sonduru/Lowe%20Sonduru.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_mage_sanda_oba',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'මගේ සඳ ඔබ',
      titleEn: 'Mage Sanda Oba',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'සිත සනසන තනුව',
      moodEn: 'Soft Melodic Peace',
      durationLabel: '03:02',
      memoryNoteSi:
          'මෘදු සංගීතය හා ලයාන්විත ගායනය සිතේ විඩාව නිවාලයි.',
      memoryNoteEn:
          'Soft acoustic tones and tender singing that gently ease fatigue.',
      audioUrl:
          'https://archive.org/download/magesandaoba/Mage%20Sanda%20Oba.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_sadaa_kaluwara',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'සඳ කළුවර ගලා හැලෙන',
      titleEn: 'Sadaa Kaluwara',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'සන්ධ්‍යා මතකය',
      moodEn: 'Evening Nostalgia',
      durationLabel: '03:37',
      memoryNoteSi:
          'පැරණි ගුවන්විදුලි ගීත යුගයේ සුන්දරත්වය සිහිපත් කරවන සම්භාව්‍ය ගීතයකි.',
      memoryNoteEn:
          'Nostalgic Radio Ceylon era warmth crafted with exquisite emotion.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/nanda_malani_sadaa_kaluwara.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_premaya_nam',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'ප්‍රේමය නම්',
      titleEn: 'Premaya Nam',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'හදවතට දැනෙන',
      moodEn: 'Heartfelt Poetry',
      durationLabel: '03:39',
      memoryNoteSi:
          'පද රචනයේත් සංගීතයේත් අපූරු සුසංයෝගයක් පෙන්වන හදවතට සමීප ගීතයකි.',
      memoryNoteEn:
          'Timeless lyrical beauty celebrating pure affection.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/nanda_malani_premaya_nam.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),
    _ElderSong(
      id: 'nm_oba_nathi_mey',
      artistCategory: _ArtistCategory.nandaMalini,
      titleSi: 'ඔබ නැති මේ රැය',
      titleEn: 'Oba Nathi Mey Raya',
      artistSi: 'විශාරද නන්දා මාලිනී',
      artistEn: 'Visharada Nanda Malini',
      moodSi: 'මනස සන්සුන් කරන',
      moodEn: 'Reflective Calm',
      durationLabel: '03:31',
      memoryNoteSi:
          'නිහඬව සවන් දී සිත සැහැල්ලු කරගැනීමට ඉතා සුදුසු මිහිරි ගායනයකි.',
      memoryNoteEn:
          'Calm, contemplative vocals ideal for quiet listening.',
      audioUrl:
          'https://archive.org/download/ObaiRamyaSadaKiranaNandaMalini_20150509/nanda_malani_oba_nathi_mey.mp3',
      fallbackAssetPath: 'audio/nanda_malini.mp3',
    ),

    // =========================================================================
    // 2. PANDIT W. D. AMARADEVA (පණ්ඩිත් ඩබ්. ඩී. අමරදේව) - 12 FULL SONGS
    // =========================================================================
    _ElderSong(
      id: 'am_aradhana',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'ආරාධනා',
      titleEn: 'Aradhana',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'ශ්‍රේෂ්ඨ සම්භාව්‍ය',
      moodEn: 'Masterpiece Calm',
      durationLabel: '04:02',
      memoryNoteSi:
          'හෙළ ගී කෙතේ මහා ගාන්ධර්ව අමරදේවයන්ගේ හදවත නිවන සදාතනික ආරාධනා ගීතයයි.',
      memoryNoteEn:
          'Maestro Amaradeva’s iconic masterpiece carrying timeless grace and spiritual depth.',
      audioUrl:
          'https://archive.org/download/WDAmaradewaAradhana/WD_Amaradewa_Aradhana.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_sasara_wasana',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'සසර වසන තුරු',
      titleEn: 'Sasara Wasana Thuru',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'ආධ්‍යාත්මික ප්‍රාර්ථනා',
      moodEn: 'Spiritual Peace',
      durationLabel: '03:20',
      memoryNoteSi:
          'සසර ගමනේ නිවන් සුව ප්‍රාර්ථනා කරමින් ගැයෙන ශ්‍රී ලාංකිකයන්ගේ ප්‍රියතම ගීතයකි.',
      memoryNoteEn:
          'A deeply cherished spiritual classic expressing serene hope across lifetimes.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/sasara%20wasana%20thuru.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_rathna_deepa',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'රත්නදීප ජන්ම භූමි',
      titleEn: 'Rathna Deepa Janma Bumi',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'දේශාභිමානී සෙනෙහස',
      moodEn: 'Homeland Pride',
      durationLabel: '02:50',
      memoryNoteSi:
          'මහගමසේකරයන්ගේ පදවැලෙන් හා අමරදේවයන්ගේ හඬින් අපේ මව්බිම ගැන අභිමානය දල්වන ගීතයයි.',
      memoryNoteEn:
          'Celebrated poetic tribute to the pearl of the Indian Ocean by Mahagama Sekera & Amaradeva.',
      audioUrl:
          'https://archive.org/download/WDAmaradewaRathnaDeepaJanmaBumi/WD_Amaradewa_Rathna_Deepa_Janma_Bumi.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_sannaliyane',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'සන්නාලියනේ',
      titleEn: 'Sannaliyane',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'සංවේදී හා ගැඹුරු',
      moodEn: 'Soulful Reflection',
      durationLabel: '05:01',
      memoryNoteSi:
          'මිනිස් ජීවිතයේ සෑම අවස්ථාවක්ම හදවතට දැනෙන සේ ගැයෙන සම්භාව්‍ය නිර්මාණයකි.',
      memoryNoteEn:
          'An unforgettable narrative song reflecting on the seasons of human life.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Sannaliyane.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_kumariyaka',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'කුමාරියක පා සළඹ සැලුණා',
      titleEn: 'Kumariyaka Pa Salamba',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'රසවත් මිහිරියාව',
      moodEn: 'Lyrical Elegance',
      durationLabel: '03:34',
      memoryNoteSi:
          'මෘදු තාලය හා සුමධුර හඬ නිසා කොපමණ ඇසුවත් එපා නොවන මිහිරි ගීතයකි.',
      memoryNoteEn:
          'Effortless classical grace celebrating poetic imagery and melody.',
      audioUrl:
          'https://archive.org/download/kumariyaka-pa-salamba/Kumariyaka%20pa%20salamba.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_kolom_thota',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'කොළොම්තොට නැත මහළු වී',
      titleEn: 'Kolom Thota Netha Mahalu Wee',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'සොඳුරු අතීත මතක',
      moodEn: 'Golden Memories',
      durationLabel: '02:59',
      memoryNoteSi:
          'අතීතයේ සුන්දර දසුන් හා යෞවන මතකයන් සිනහවෙන් සිහිගන්වන ප්‍රියජනක ගීතයකි.',
      memoryNoteEn:
          'Warm nostalgia recalling youth, changing seasons, and joyful days.',
      audioUrl:
          'https://archive.org/download/KolomThotaNethaMahaluWee/Kolom%20Thota%20Netha%20Mahalu%20Wee.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_siri_buddhagaya',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'සිරි බුද්ධගයා විහාරේ',
      titleEn: 'Siri Buddhagaya Wihare',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'බොදු බැති ගී',
      moodEn: 'Sacred Devotion',
      durationLabel: '03:48',
      memoryNoteSi:
          'පොහෝ දින උදෑසනක මෙන් සිත පිරිසිදු ශ්‍රද්ධාවෙන් පුරවාලන උතුම් බැති ගීතයකි.',
      memoryNoteEn:
          'Serene devotional classic filling the room with temple calm.',
      audioUrl:
          'https://archive.org/download/SiriBuddhagayaWihare/Siri%20Buddhagaya%20Wihare.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_sudu_neluma',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'සුදු නෙළුම කෝ සොරබොර වැවේ',
      titleEn: 'Sudu Neluma Ko',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'ගැමි වැව් සුවඳ',
      moodEn: 'Village Breeze',
      durationLabel: '02:44',
      memoryNoteSi:
          'සොරබොර වැවේ සුදු නෙළුම් මල් හා ගැමි පරිසරයේ සුන්දරත්වය මවා පාන මිහිරි ගීතයකි.',
      memoryNoteEn:
          'A gentle ballad evoking lotus ponds and cool Sri Lankan countryside breezes.',
      audioUrl:
          'https://archive.org/download/SuduNelumaKo/Sudu%20Neluma%20Ko.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_suwa_dena_sitha',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'සුව දෙන සිත',
      titleEn: 'Suwa Dena Sitha',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'සිතට සහනය',
      moodEn: 'Peace of Mind',
      durationLabel: '03:00',
      memoryNoteSi:
          'මනසේ නොසන්සුන් බව නිවා සැනසිල්ල ළඟා කර දෙන මෘදු සංගීත නිර්මාණයකි.',
      memoryNoteEn:
          'Soft, meditative melody crafted to comfort a weary mind.',
      audioUrl:
          'https://archive.org/download/SuwaDenaSitha/Suwa%20Dena%20Sitha.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_wasanthaye_mal',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'වසන්තයේ මල්',
      titleEn: 'Wasanthaye Mal',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'වසන්ත ප්‍රබෝධය',
      moodEn: 'Spring Cheer',
      durationLabel: '02:37',
      memoryNoteSi:
          'මල් පිපෙන වසන්ත සමයක සතුට සිතට ගෙන එන ප්‍රසන්න තනුවකි.',
      memoryNoteEn:
          'Gentle springtime warmth in classic Amaradeva style.',
      audioUrl:
          'https://archive.org/download/WasanthayeMal/Wasanthaye%20Mal.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_pera_da_maha',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'පෙරදා මහ රෑ',
      titleEn: 'Pera Da Maha Rae',
      artistSi: 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව',
      artistEn: 'Pandit W. D. Amaradeva',
      moodSi: 'සන්සුන් රාත්‍රී රාවය',
      moodEn: 'Tranquil Harmony',
      durationLabel: '03:22',
      memoryNoteSi:
          'රාත්‍රී සිසිලසේ සවන් දීමට ඉතාම ප්‍රියජනක සම්භාව්‍ය ගීතයකි.',
      memoryNoteEn:
          'Classic reflective melody filled with evening calm.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Pera%20da%20Maha.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'am_patu_adahas',
      artistCategory: _ArtistCategory.amaradeva,
      titleSi: 'පටු අදහස් නම් පවුරින්',
      titleEn: 'Patu Adahas Nam Pawurin',
      artistSi: 'පණ්ඩිත් අමරදේව හා සුනිල් එදිරිසිංහ',
      artistEn: 'Amaradeva & Sunil Edirisinghe',
      moodSi: 'විශ්ව මෛත්‍රිය',
      moodEn: 'Noble Harmony',
      durationLabel: '03:19',
      memoryNoteSi:
          'රබීන්ද්‍රනාත් තාගෝර්තුමන්ගේ උතුම් අදහස් ඇසුරින් ගැයෙන සිත පුබුදුවාලන ගීතයකි.',
      memoryNoteEn:
          'Inspiring duet calling for an open-hearted, fearless, peaceful world.',
      audioUrl:
          'https://archive.org/download/WDAmaradewaSunilEdirisinghePatuAdahas/WD_Amaradewa_Sunil_Edirisinghe_Patu_Adahas.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),

    // =========================================================================
    // 3. DR. VICTOR RATNAYAKE (ආචාර්ය වික්ටර් රත්නායක) - 9 FULL SONGS
    // =========================================================================
    _ElderSong(
      id: 'vr_aadaraye_ulpatha',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'ආදරයේ උල්පත වූ අම්මා',
      titleEn: 'Aadaraye Ulpatha Wu Amma',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'සෙනෙහසේ උල්පත',
      moodEn: 'Heartwarming Love',
      durationLabel: '03:00',
      memoryNoteSi:
          'ආචාර්ය වික්ටර් රත්නායකයන්ගේ “ස” ප්‍රසංගයේදීත් සෑම නිවසකමත් ආදරයෙන් ගැයෙන උතුම්ම මව් ගුණ ගීතයයි.',
      memoryNoteEn:
          'One of Sri Lanka’s most beloved songs honoring a mother’s boundless affection.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Aadaraye%20Ulpatha.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),
    _ElderSong(
      id: 'vr_kurullanta_gee',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'කුරුල්ලන්ට ගී ගයන්න',
      titleEn: 'Kurullanata Gee Gayanna',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'සොබාදහම් සතුට',
      moodEn: 'Cheerful Nature',
      durationLabel: '03:03',
      memoryNoteSi:
          'මිදුලේ කුරුළු ගීත මෙන් සිත සතුටින් පුරවාලන මිහිරිම තනුවකි.',
      memoryNoteEn:
          'Bright, uplifting melody celebrating birdsong and cheerful mornings.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Kurulanta%20geegayanna.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),
    _ElderSong(
      id: 'vr_thotupala_aiyne',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'තොටුපළ අයිනේ',
      titleEn: 'Thotupala Aiyne',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'ගං ඉවුරේ සිසිල',
      moodEn: 'Riverside Peace',
      durationLabel: '04:53',
      memoryNoteSi:
          'ගලා යන ගංගාවක සිසිල මෙන් සිත නිවන ආචාර්ය වික්ටර් රත්නායකයන්ගේ සම්භාව්‍ය ගීතයකි.',
      memoryNoteEn:
          'Classic riverside romance filled with gentle nostalgia and rich orchestration.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Thotupala%20Aiyne.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),
    _ElderSong(
      id: 'vr_seetha_arane',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'සීත අරණේ සුපුල් නාමල',
      titleEn: 'Seetha Arane Supul Namala',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'වන අරණේ සාමය',
      moodEn: 'Forest Calm',
      durationLabel: '04:35',
      memoryNoteSi:
          'වන මල් සුවඳ මෙන් සිත පිනවන ලයාන්විත ස්වර සංයෝජනයකි.',
      memoryNoteEn:
          'Melodic storytelling wrapped in cool forest imagery.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Seetha%20Arane.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),
    _ElderSong(
      id: 'vr_hitha_mithuru',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'හිත මිතුරු සුළඟ ළඟ එන',
      titleEn: 'Hitha Mithuru Sulanga',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'සිසිල් සුළං රැල්ල',
      moodEn: 'Gentle Breeze',
      durationLabel: '03:26',
      memoryNoteSi:
          'වැහි වළාකුළු සමඟ එන සිසිල් සුළඟ මෙන් හදවත සනසන මිහිරි ගීතයකි.',
      memoryNoteEn:
          'A comforting classic carried on warm tropical breezes.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/hitha%20mithuru.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),
    _ElderSong(
      id: 'vr_soya_pilisaranak',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'සොයා පිළිසරණක්',
      titleEn: 'Soya Pilisaranak',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'සැනසිලිදායක',
      moodEn: 'Comforting Melody',
      durationLabel: '03:20',
      memoryNoteSi:
          'ජීවිතයේ අපහසු මොහොතක සිතට මහත් සැනසීමක් ගෙන දෙන ගායනයකි.',
      memoryNoteEn:
          'Soothing vocal depth offering warmth and quiet reassurance.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Soya%20Pilisaranak.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),
    _ElderSong(
      id: 'vr_api_athata',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'අපි ඈතට ඈතට පිය මැනලා',
      titleEn: 'Api Athata Athata',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'සාමකාමී ගමන',
      moodEn: 'Peaceful Journey',
      durationLabel: '03:16',
      memoryNoteSi:
          'නිදහසේ සිනහවෙන් කාලය ගත කරන සුන්දර හැඟීමක් සිතේ ඇති කරයි.',
      memoryNoteEn:
          'Light, affectionate melody recalling quiet walks together.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Api%20athata%20athata.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),
    _ElderSong(
      id: 'vr_kohe_sita_oba',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'කොහේ සිට ඔබ පැමිණියේදෝ',
      titleEn: 'Kohe Sita Oba',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'පැරණි මතකය',
      moodEn: 'Golden Oldie',
      durationLabel: '02:42',
      memoryNoteSi:
          'සවන් දෙන සෑම විටම මුවට මඳ සිනහවක් නංවන සුන්දර ගීතයකි.',
      memoryNoteEn:
          'An evergreen favorite cherished by classic Sinhala music lovers.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Kohe%20Sita%20Oba.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),
    _ElderSong(
      id: 'vr_mal_mal_waram',
      artistCategory: _ArtistCategory.victorRatnayake,
      titleSi: 'මල් මල් වරම්',
      titleEn: 'Mal Mal Waram',
      artistSi: 'ආචාර්ය වික්ටර් රත්නායක',
      artistEn: 'Dr. Victor Ratnayake',
      moodSi: 'මිහිරි ප්‍රබෝධය',
      moodEn: 'Sweet Harmony',
      durationLabel: '04:17',
      memoryNoteSi:
          'ලස්සන වාදන කණ්ඩායමක් සමඟ ගැයෙන සිත සනසන මිහිරි ගීතයකි.',
      memoryNoteEn:
          'Lush classic instrumentation paired with Victor Ratnayake’s warm voice.',
      audioUrl:
          'https://archive.org/download/AradhanaAmaradeva/Mal%20Mal%20Waram.mp3',
      fallbackAssetPath: 'audio/victor_ratnayake.mp3',
    ),

    // =========================================================================
    // 4. MORE CLASSIC MAESTROS (සුනිල් / සනත් / අමරසිරි / ආදී) - 5 FULL SONGS
    // =========================================================================
    _ElderSong(
      id: 'mc_malata_suwanda',
      artistCategory: _ArtistCategory.moreClassics,
      titleSi: 'මලට සුවඳ සේ',
      titleEn: 'Malata Suwanda Se',
      artistSi: 'විශාරද සුනිල් එදිරිසිංහ',
      artistEn: 'Visharada Sunil Edirisinghe',
      moodSi: 'සුවඳවත් සෙනෙහස',
      moodEn: 'Gentle Fragrance',
      durationLabel: '03:32',
      memoryNoteSi:
          'මලට සුවඳ එන්නාක් මෙන් හදවතට ආදරය ළඟා කරන සුනිල් එදිරිසිංහයන්ගේ අතිශය මිහිරි ගීතයයි.',
      memoryNoteEn:
          'Sunil Edirisinghe’s velvet-smooth voice celebrating quiet devotion.',
      audioUrl:
          'https://archive.org/download/malata-suwanda-se-sunil-edirisinghe/Malata%20Suwanda%20Se%20-%20Sunil%20Edirisinghe.mp3',
      fallbackAssetPath: 'audio/sunil_edirisinghe.mp3',
    ),
    _ElderSong(
      id: 'mc_mayaa_miringuwa',
      artistCategory: _ArtistCategory.moreClassics,
      titleSi: 'මායා මිරිඟුව',
      titleEn: 'Mayaa Miringuwa',
      artistSi: 'විශාරද සුනිල් එදිරිසිංහ',
      artistEn: 'Visharada Sunil Edirisinghe',
      moodSi: 'ජීවන දර්ශනය',
      moodEn: 'Philosophical Calm',
      durationLabel: '03:56',
      memoryNoteSi:
          'ජීවිතයේ සැබෑ අරුත සිහිපත් කරවන සන්සුන් භාවනාමය ගීතයකි.',
      memoryNoteEn:
          'Contemplative melody encouraging peace and wisdom.',
      audioUrl:
          'https://archive.org/download/SunilEdirisingheMayaaMiringuwa_201504/Sunil%20Edirisinghe%20~%20Mayaa%20Miringuwa.mp3',
      fallbackAssetPath: 'audio/sunil_edirisinghe.mp3',
    ),
    _ElderSong(
      id: 'mc_dedunnen_ena',
      artistCategory: _ArtistCategory.moreClassics,
      titleSi: 'දේදුන්නෙන් එන සමනළුනේ',
      titleEn: 'Dedunnen Ena Samanalune',
      artistSi: 'සනත් නන්දසිරි හා ලතා වල්පොල',
      artistEn: 'Sanath Nandasiri & Latha Walpola',
      moodSi: 'ප්‍රීතිමත් යුග ගීය',
      moodEn: 'Joyful Duet',
      durationLabel: '03:58',
      memoryNoteSi:
          'සමනලුන් මෙන් සැහැල්ලුවෙන් සතුටු වීමට සිතෙන අමරණීය යුග ගීතයකි.',
      memoryNoteEn:
          'Bright, joyful classic duet filled with color and cheer.',
      audioUrl:
          'https://archive.org/download/DedunnenEnaSamanaluneSanathNandasiriLathaWalpolaFreeAudio/Dedunnen%20Ena%20Samanalune%20-%20Sanath%20Nandasiri%20-%20Latha%20Walpola%20Free%20Audio.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'mc_kalawewa_hindenawa',
      artistCategory: _ArtistCategory.moreClassics,
      titleSi: 'කලා වැවෙන් ගත් දිය දෝතයි',
      titleEn: 'Kalawewa Hindenawa',
      artistSi: 'විශාරද අමරසිරි පීරිස්',
      artistEn: 'Visharada Amarasiri Peiris',
      moodSi: 'රජරට සුවඳ',
      moodEn: 'Heartland Soul',
      durationLabel: '04:00',
      memoryNoteSi:
          'රජරට වැව් බැම්මේ සුළඟ මෙන් හදවතට දැනෙන ගැඹුරු හඬකි.',
      memoryNoteEn:
          'Deep, resonant storytelling rooted in Sri Lanka’s tank-village heritage.',
      audioUrl:
          'https://archive.org/download/KalawewaHindenawa/Kalawewa%20Hindenawa.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),
    _ElderSong(
      id: 'mc_hanthane_kandu',
      artistCategory: _ArtistCategory.moreClassics,
      titleSi: 'හන්තානේ කඳු මුදුන සිසාරා',
      titleEn: 'Hanthane Kandu Muduna',
      artistSi: 'විශාරද අමරසිරි පීරිස්',
      artistEn: 'Visharada Amarasiri Peiris',
      moodSi: 'මීදුම් සිසිලස',
      moodEn: 'Misty Highlands',
      durationLabel: '04:11',
      memoryNoteSi:
          'හන්තාන කඳුකරයේ සුන්දර සිසිලස සිතට ගෙන එන ජනප්‍රිය සම්භාව්‍ය ගීතයකි.',
      memoryNoteEn:
          'Soulful highland melody adored across generations.',
      audioUrl:
          'https://archive.org/download/HadawathaDewram_201706/Hanthane%20Kandu.mp3',
      fallbackAssetPath: 'audio/amaradeva.mp3',
    ),

    // =========================================================================
    // 5. PEACEFUL SOUNDS & PIRITH (සන්සුන් නාද සහ පිරිත්) - OFFLINE READY
    // =========================================================================
    _ElderSong(
      id: 'ps_seth_pirith',
      artistCategory: _ArtistCategory.peacefulSounds,
      titleSi: 'සෙත් පිරිත් සජ්ඣායනාව',
      titleEn: 'Soothing Seth Pirith Chanting',
      artistSi: 'මහා සංඝරත්නය',
      artistEn: 'Sacred Temple Chants',
      moodSi: 'ආශිර්වාද හා සැනසුම',
      moodEn: 'Sacred Blessing',
      durationLabel: 'සන්සුන්',
      memoryNoteSi:
          'සිතේ සියලු බිය හා කනස්සල්ල දුරු කර ආරක්ෂාව හා සැනසීම ගෙන දෙන උතුම් සෙත් පිරිත් ශ්‍රවණයයි.',
      memoryNoteEn:
          'Peaceful Buddhist protective chanting that brings deep spiritual serenity.',
      audioUrl: 'audio/pirith.mp3',
      fallbackAssetPath: 'audio/pirith.mp3',
    ),
    _ElderSong(
      id: 'ps_bamboo_flute',
      artistCategory: _ArtistCategory.peacefulSounds,
      titleSi: 'මනස නිවන බටනළා නාදය',
      titleEn: 'Calming Bamboo Flute',
      artistSi: 'ස්වභාවික වාදන',
      artistEn: 'Instrumental Meditation',
      moodSi: 'භාවනා සුවය',
      moodEn: 'Deep Relaxation',
      durationLabel: 'සන්සුන්',
      memoryNoteSi:
          'ගැඹුරු හුස්ම ගනිමින් විවේක ගැනීමට හා සුව නින්දට පෙර සවන් දීමට ඉතා සුදුසු මෘදු බටනළා තනුවකි.',
      memoryNoteEn:
          'Soft acoustic bamboo flute notes ideal for breathing exercises and quiet rest.',
      audioUrl: 'audio/bamboo_flute.mp3',
      fallbackAssetPath: 'audio/bamboo_flute.mp3',
    ),
    _ElderSong(
      id: 'ps_nature_stream',
      artistCategory: _ArtistCategory.peacefulSounds,
      titleSi: 'දිය දහරාව සහ උදෑසන කුරුළු නාදය',
      titleEn: 'Nature Stream & Morning Birds',
      artistSi: 'සොබාදහම් සංගීතය',
      artistEn: 'Nature Soundscape',
      moodSi: 'වන සිසිලස',
      moodEn: 'Natural Calm',
      durationLabel: 'සන්සුන්',
      memoryNoteSi:
          'ගලා යන සිසිල් දිය පහරක් අසල හිඳ කුරුළු ගීත අසන්නාක් මෙන් මනසට ප්‍රබෝධය ලබා දේ.',
      memoryNoteEn:
          'Crystal stream water paired with cheerful morning birdsong.',
      audioUrl: 'audio/nature_stream.mp3',
      fallbackAssetPath: 'audio/nature_stream.mp3',
    ),
  ];

  final ElderMusicPlayerService _player = ElderMusicPlayerService.instance;
  final TextEditingController _searchController = TextEditingController();

  late AnimationController _discController;
  _ArtistCategory? _selectedFilter; // null = All Artists
  bool _onlyFavorites = false;
  String _searchQuery = '';

  _ElderSong? _currentSong;
  bool _isPlaying = false;
  bool _isPaused = false;
  bool _isBuffering = false;
  bool _autoPlayNext = true;
  bool _repeatCurrent = false;
  bool _usingOfflineFallback = false;
  double _volume = 0.85;
  double _positionSeconds = 0.0;
  double _durationSeconds = 0.0;
  String? _statusNotice;

  Set<String>? _favoriteSongIds;
  Set<String> get _safeFavorites => _favoriteSongIds ?? const <String>{};
  Timer? _telemetryTimer;

  @override
  void initState() {
    super.initState();
    _discController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    _loadPrefs();
    ElderActivityTelemetryService.loadFromStorage();
    _telemetryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_isPlaying || _isPaused || _isBuffering) return;
      final auth = ref.read(authProvider).state;
      if (auth.isElder) {
        ElderActivityTelemetryService.recordEngagedSeconds(
          residentId: auth.residentId,
          residentName: auth.userName,
          activity: ElderActivityType.music,
          token: auth.token,
        );
      }
    });
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final favs = prefs.getStringList('carevora_favorite_songs_v1') ?? [];
      if (mounted) {
        setState(() => _favoriteSongIds = favs.toSet());
      }
    } catch (_) {}
  }

  Future<void> _toggleFavorite(String songId) async {
    final next = Set<String>.from(_safeFavorites);
    if (next.contains(songId)) {
      next.remove(songId);
    } else {
      next.add(songId);
    }
    setState(() => _favoriteSongIds = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('carevora_favorite_songs_v1', next.toList());
    } catch (_) {}
  }

  @override
  void dispose() {
    _telemetryTimer?.cancel();
    ElderActivityTelemetryService.flushToStorage();
    _player.stop();
    TtsService.instance.stop();
    _discController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<_ElderSong> _filteredSongs() {
    final q = _searchQuery.trim().toLowerCase();
    return _songsCatalog.where((song) {
      if (_onlyFavorites && !_safeFavorites.contains(song.id)) {
        return false;
      }
      if (_selectedFilter != null && song.artistCategory != _selectedFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final match =
            song.titleSi.toLowerCase().contains(q) ||
            song.titleEn.toLowerCase().contains(q) ||
            song.artistSi.toLowerCase().contains(q) ||
            song.artistEn.toLowerCase().contains(q) ||
            song.moodSi.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  void _playSong(_ElderSong song, bool isSinhala) {
    TtsService.instance.stop();

    setState(() {
      _currentSong = song;
      _isPlaying = true;
      _isPaused = false;
      _isBuffering = true;
      _usingOfflineFallback = false;
      _positionSeconds = 0.0;
      _durationSeconds = 0.0;
      _statusNotice = null;
    });
    _discController.repeat();

    _player.playSong(
      song.audioUrl,
      fallbackAssetPath: song.fallbackAssetPath,
      loop: _repeatCurrent,
      volume: _volume,
      onBufferingChanged: (buffering) {
        if (!mounted || _currentSong?.id != song.id) return;
        setState(() => _isBuffering = buffering);
      },
      onStarted: () {
        if (!mounted || _currentSong?.id != song.id) return;
        setState(() {
          _isPlaying = true;
          _isPaused = false;
          _isBuffering = false;
        });
        if (!_discController.isAnimating) {
          _discController.repeat();
        }
      },
      onProgress: (pos, dur) {
        if (!mounted || _currentSong?.id != song.id) return;
        setState(() {
          _isBuffering = false;
          _positionSeconds = pos;
          _durationSeconds = dur;
        });
      },
      onFallbackUsed: () {
        if (!mounted || _currentSong?.id != song.id) return;
        setState(() {
          _usingOfflineFallback = true;
          _statusNotice = isSinhala
              ? 'අන්තර්ජාල සබඳතාව මන්දගාමී බැවින් උපාංගයේ සුරැකි ගීත තනුව වාදනය වේ.'
              : 'Online stream unreachable — playing bundled soothing track.';
        });
      },
      onEnded: () {
        if (!mounted || _currentSong?.id != song.id) return;
        if (_autoPlayNext && !_repeatCurrent) {
          _playNextSong(isSinhala);
        } else {
          _discController.stop();
          setState(() {
            _isPlaying = false;
            _isPaused = false;
            _isBuffering = false;
          });
        }
      },
      onError: (_) {
        if (!mounted || _currentSong?.id != song.id) return;
        _discController.stop();
        setState(() {
          _isPlaying = false;
          _isPaused = false;
          _isBuffering = false;
          _statusNotice = isSinhala
              ? 'මෙම ගීතය වාදනය කිරීමේදී තාවකාලික දෝෂයක් ඇති විය. කරුණාකර වෙනත් ගීතයක් තෝරන්න.'
              : 'Could not play this track right now. Please select another song.';
        });
      },
    );
  }

  void _togglePlayPause(bool isSinhala) {
    final song = _currentSong;
    if (song == null) {
      final list = _filteredSongs();
      if (list.isNotEmpty) {
        _playSong(list.first, isSinhala);
      }
      return;
    }

    if (_isPlaying) {
      _player.pause();
      ElderActivityTelemetryService.flushToStorage();
      _discController.stop();
      setState(() {
        _isPlaying = false;
        _isPaused = true;
        _isBuffering = false;
      });
    } else if (_isPaused) {
      _player.resume();
      _discController.repeat();
      setState(() {
        _isPlaying = true;
        _isPaused = false;
      });
    } else {
      _playSong(song, isSinhala);
    }
  }

  void _stopPlayback(bool isSinhala) {
    _player.stop();
    ElderActivityTelemetryService.flushToStorage();
    _discController.stop();
    _discController.reset();
    setState(() {
      _isPlaying = false;
      _isPaused = false;
      _isBuffering = false;
      _positionSeconds = 0.0;
      _durationSeconds = 0.0;
      _statusNotice = isSinhala
          ? 'ගීතය නවත්වන ලදී. කැමති වෙනත් ගීතයක් තෝරාගෙන අසන්න.'
          : 'Playback stopped. Pick any song whenever you wish.';
    });
  }

  void _playNextSong(bool isSinhala) {
    final list = _filteredSongs();
    final pool = list.isNotEmpty ? list : _songsCatalog;
    if (_currentSong == null) {
      _playSong(pool.first, isSinhala);
      return;
    }
    final idx = pool.indexWhere((s) => s.id == _currentSong!.id);
    final nextIdx = idx < 0 ? 0 : (idx + 1) % pool.length;
    _playSong(pool[nextIdx], isSinhala);
  }

  void _playPreviousSong(bool isSinhala) {
    final list = _filteredSongs();
    final pool = list.isNotEmpty ? list : _songsCatalog;
    if (_currentSong == null) {
      _playSong(pool.first, isSinhala);
      return;
    }
    final idx = pool.indexWhere((s) => s.id == _currentSong!.id);
    final prevIdx = idx <= 0 ? pool.length - 1 : idx - 1;
    _playSong(pool[prevIdx], isSinhala);
  }

  String _formatClock(double seconds) {
    if (!seconds.isFinite || seconds <= 0) return '00:00';
    final total = seconds.floor();
    final mins = (total ~/ 60).toString().padLeft(2, '0');
    final secs = (total % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  List<Color> _artistGradient(_ArtistCategory cat) {
    switch (cat) {
      case _ArtistCategory.nandaMalini:
        return const [Color(0xFFBE185D), Color(0xFF7C3AED)];
      case _ArtistCategory.amaradeva:
        return const [Color(0xFFB45309), Color(0xFF92400E)];
      case _ArtistCategory.victorRatnayake:
        return const [Color(0xFF0369A1), Color(0xFF0F766E)];
      case _ArtistCategory.moreClassics:
        return const [Color(0xFF4338CA), Color(0xFF0D9488)];
      case _ArtistCategory.peacefulSounds:
        return const [Color(0xFF047857), Color(0xFF15803D)];
    }
  }

  String _artistEmoji(_ArtistCategory cat) {
    switch (cat) {
      case _ArtistCategory.nandaMalini:
        return '🌸';
      case _ArtistCategory.amaradeva:
        return '🎼';
      case _ArtistCategory.victorRatnayake:
        return '🎸';
      case _ArtistCategory.moreClassics:
        return '🎶';
      case _ArtistCategory.peacefulSounds:
        return '🌿';
    }
  }

  String _artistSectionTitle(_ArtistCategory cat, bool isSinhala) {
    switch (cat) {
      case _ArtistCategory.nandaMalini:
        return isSinhala
            ? 'විශාරද නන්දා මාලිනී ගීත එකතුව'
            : 'Visharada Nanda Malini Collection';
      case _ArtistCategory.amaradeva:
        return isSinhala
            ? 'පණ්ඩිත් ඩබ්. ඩී. අමරදේව ගීත එකතුව'
            : 'Pandit W. D. Amaradeva Collection';
      case _ArtistCategory.victorRatnayake:
        return isSinhala
            ? 'ආචාර්ය වික්ටර් රත්නායක ගීත එකතුව'
            : 'Dr. Victor Ratnayake Collection';
      case _ArtistCategory.moreClassics:
        return isSinhala
            ? 'සුනිල්, සනත් සහ අමරසිරි සම්භාව්‍ය ගීත'
            : 'Sunil, Sanath & Amarasiri Classics';
      case _ArtistCategory.peacefulSounds:
        return isSinhala
            ? 'සෙත් පිරිත් සහ සන්සුන් ස්වභාවික නාද'
            : 'Seth Pirith & Calming Soundscapes';
    }
  }

  String _artistSectionSubtitle(_ArtistCategory cat, bool isSinhala) {
    switch (cat) {
      case _ArtistCategory.nandaMalini:
        return isSinhala
            ? 'හෙළ ගීත කෝකිලාවියගේ හදවත නිවන සම්පූර්ණ ගීත 14ක්'
            : '14 full-length classic songs of grace, love & serenity';
      case _ArtistCategory.amaradeva:
        return isSinhala
            ? 'මහා ගාන්ධර්ව අමරදේවයන්ගේ සදාතනික සම්පූර්ණ ගීත 12ක්'
            : '12 timeless songs by the maestro of Sinhala music';
      case _ArtistCategory.victorRatnayake:
        return isSinhala
            ? '“ස” ප්‍රසංගයේ මිහිර සිහිගන්වන සම්පූර්ණ ගීත 9ක්'
            : '9 beloved classics full of warmth and nostalgia';
      case _ArtistCategory.moreClassics:
        return isSinhala
            ? 'විශාරද සුනිල් එදිරිසිංහ, සනත් නන්දසිරි හා අමරසිරි පීරිස් ගීත'
            : 'Cherished favorites across Sri Lanka’s golden era';
      case _ArtistCategory.peacefulSounds:
        return isSinhala
            ? 'සිත සැහැල්ලු කරන පිරිත් සජ්ඣායනා සහ බටනළා තනු'
            : 'Protective temple chants and restful acoustic soundscapes';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSinhala = ref.watch(languageProvider).isSinhala;
    final filtered = _filteredSongs();

    return Scaffold(
      backgroundColor: AppColors.page,
      bottomNavigationBar: _currentSong == null
          ? null
          : _buildStickyBottomBar(_currentSong!, isSinhala),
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
                _buildNowPlayingStudioCard(isSinhala),
                const SizedBox(height: 20),
                _buildFilterAndSearchBar(isSinhala),
                const SizedBox(height: 22),
                _buildSongsContent(filtered, isSinhala),
                const SizedBox(height: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // HERO HEADER
  // ===========================================================================
  Widget _buildHeroHeader(BuildContext context, bool isSinhala) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF1E1B4B),
            Color(0xFF5B21B6),
            Color(0xFF9D174D),
            Color(0xFF0F766E),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4C1D95).withValues(alpha: 0.25),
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
                    _player.stop();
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
              Flexible(
                fit: FlexFit.loose,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSinhala
                          ? '🎵 සන්සුන් සිංහල ගීත මැදිරිය'
                          : '🎵 Classic Sinhala Music Lounge',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isSinhala
                          ? 'නන්දා මාලිනී • අමරදේව • වික්ටර් රත්නායක — කැමති සම්පූර්ණ ගීත අසන්න, ඕනෑම විටෙක නවත්වන්න'
                          : 'Nanda Malini • Amaradeva • Victor Ratnayake — Play full classics or stop anytime',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: Colors.white.withValues(alpha: 0.90),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.disc3,
                      color: Color(0xFFFDE68A),
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isSinhala
                          ? 'සම්පූර්ණ ගීත ${_songsCatalog.length}ක්'
                          : '${_songsCatalog.length} Full Tracks',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Material(
                color: _onlyFavorites
                    ? const Color(0xFFF43F5E)
                    : Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  onTap: () => setState(() => _onlyFavorites = !_onlyFavorites),
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _onlyFavorites
                              ? Icons.favorite
                              : Icons.favorite_border,
                          color: Colors.white,
                          size: 16,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          isSinhala
                              ? 'ප්‍රියතම (${_safeFavorites.length})'
                              : 'Favorites (${_safeFavorites.length})',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // NOW PLAYING STUDIO CONSOLE CARD
  // ===========================================================================
  Widget _buildNowPlayingStudioCard(bool isSinhala) {
    final activeSong = _currentSong;
    final gradient = activeSong != null
        ? _artistGradient(activeSong.artistCategory)
        : const [Color(0xFF0F172A), Color(0xFF312E81)];

    final maxDuration = _durationSeconds > 1.0 ? _durationSeconds : 1.0;
    final sliderValue = _positionSeconds.clamp(0.0, maxDuration);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color.lerp(gradient[0], const Color(0xFF0F172A), 0.42)!,
            Color.lerp(gradient[1], const Color(0xFF1E1B4B), 0.35)!,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: gradient[0].withValues(alpha: 0.24),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: activeSong == null
          ? _buildIdleWelcomeBanner(isSinhala)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 700;
                    final discWidget = AnimatedBuilder(
                      animation: _discController,
                      builder: (context, child) {
                        return Transform.rotate(
                          angle: _discController.value * 2 * math.pi,
                          child: child,
                        );
                      },
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              const Color(0xFFFDE68A),
                              gradient[0],
                              const Color(0xFF0F172A),
                            ],
                            stops: const [0.16, 0.42, 0.96],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                            width: 3,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 16,
                            ),
                          ],
                        ),
                        child: Center(
                          child: Text(
                            _artistEmoji(activeSong.artistCategory),
                            style: const TextStyle(fontSize: 30),
                          ),
                        ),
                      ),
                    );

                    final infoWidget = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: _isBuffering
                                    ? const Color(0xFFF59E0B)
                                    : (_isPlaying
                                          ? const Color(0xFF10B981)
                                          : (_isPaused
                                                ? const Color(0xFF3B82F6)
                                                : Colors.white24)),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isBuffering
                                        ? LucideIcons.loader
                                        : (_isPlaying
                                              ? LucideIcons.volume2
                                              : (_isPaused
                                                    ? LucideIcons.pauseCircle
                                                    : LucideIcons.square)),
                                    color: Colors.white,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _isBuffering
                                        ? (isSinhala
                                              ? 'ගීතය පූරණය වෙමින්...'
                                              : 'Loading Song...')
                                        : (_isPlaying
                                              ? (isSinhala
                                                    ? 'දැන් වාදනය වේ'
                                                    : 'Now Playing')
                                              : (_isPaused
                                                    ? (isSinhala
                                                          ? 'තාවකාලිකව නතර කර ඇත'
                                                          : 'Paused')
                                                    : (isSinhala
                                                          ? 'නවත්වා ඇත'
                                                          : 'Stopped'))),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                '${isSinhala ? activeSong.moodSi : activeSong.moodEn} • ${activeSong.durationLabel}',
                                style: const TextStyle(
                                  color: Color(0xFFE0E7FF),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (_usingOfflineFallback)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  isSinhala
                                      ? 'සුරැකි ගීත තනුව'
                                      : 'Offline Track',
                                  style: const TextStyle(
                                    color: Color(0xFFFEF3C7),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          isSinhala ? activeSong.titleSi : activeSong.titleEn,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isSinhala ? activeSong.artistSi : activeSong.artistEn,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFFDE68A),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isSinhala
                              ? activeSong.memoryNoteSi
                              : activeSong.memoryNoteEn,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            color: Colors.white.withValues(alpha: 0.88),
                          ),
                        ),
                      ],
                    );

                    if (wide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          discWidget,
                          const SizedBox(width: 22),
                          Expanded(child: infoWidget),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            discWidget,
                            const SizedBox(width: 16),
                            Expanded(
                              child: Text(
                                isSinhala
                                    ? activeSong.titleSi
                                    : activeSong.titleEn,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        infoWidget,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 18),
                // Seek Progress Bar
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      SliderTheme(
                        data: SliderThemeData(
                          activeTrackColor: const Color(0xFFFDE68A),
                          inactiveTrackColor: Colors.white.withValues(
                            alpha: 0.25,
                          ),
                          thumbColor: Colors.white,
                          overlayColor: Colors.white.withValues(alpha: 0.18),
                          trackHeight: 6,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 9,
                          ),
                        ),
                        child: Slider(
                          value: sliderValue,
                          min: 0.0,
                          max: maxDuration,
                          onChanged: _durationSeconds > 1.0
                              ? (val) => _player.seekTo(val)
                              : null,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _formatClock(_positionSeconds),
                              style: const TextStyle(
                                color: Color(0xFFFDE68A),
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                            Text(
                              _durationSeconds > 1.0
                                  ? _formatClock(_durationSeconds)
                                  : activeSong.durationLabel,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                // Primary Large Elder-Friendly Playback Controls
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildConsoleIconButton(
                          icon: LucideIcons.skipBack,
                          label: isSinhala ? 'පෙර ගීතය' : 'Prev',
                          onTap: () => _playPreviousSong(isSinhala),
                        ),
                        // Big Play / Pause Button
                        Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(28),
                          child: InkWell(
                            onTap: () => _togglePlayPause(isSinhala),
                            borderRadius: BorderRadius.circular(28),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 14,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isPlaying
                                        ? LucideIcons.pause
                                        : LucideIcons.play,
                                    color: const Color(0xFF4C1D95),
                                    size: 22,
                                  ),
                                  const SizedBox(width: 9),
                                  Text(
                                    _isPlaying
                                        ? (isSinhala ? 'විරාමය' : 'Pause')
                                        : (_isPaused
                                              ? (isSinhala
                                                    ? 'නැවත අහන්න'
                                                    : 'Resume')
                                              : (isSinhala
                                                    ? 'සම්පූර්ණ ගීතය අහන්න'
                                                    : 'Play Song')),
                                    style: const TextStyle(
                                      color: Color(0xFF312E81),
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Prominent STOP Button ("mgadi akamathinm nawaththanna")
                        Material(
                          color: const Color(0xFFEF4444),
                          borderRadius: BorderRadius.circular(28),
                          child: InkWell(
                            onTap: () => _stopPlayback(isSinhala),
                            borderRadius: BorderRadius.circular(28),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 14,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.stop_rounded,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    isSinhala ? 'නවත්වන්න' : 'Stop',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        _buildConsoleIconButton(
                          icon: LucideIcons.skipForward,
                          label: isSinhala ? 'ඊළඟ ගීතය' : 'Next',
                          onTap: () => _playNextSong(isSinhala),
                        ),
                      ],
                    ),
                    // Secondary Options: Auto-Next + Repeat + Volume
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _buildTogglePill(
                          active: _autoPlayNext,
                          icon: LucideIcons.listMusic,
                          label: isSinhala
                              ? 'ඉබේම ඊළඟ ගීතය'
                              : 'Auto-Next',
                          onTap: () {
                            setState(() {
                              _autoPlayNext = !_autoPlayNext;
                              if (_autoPlayNext) {
                                _repeatCurrent = false;
                                _player.setLoop(false);
                              }
                            });
                          },
                        ),
                        _buildTogglePill(
                          active: _repeatCurrent,
                          icon: LucideIcons.repeat,
                          label: isSinhala ? 'නැවත වාදනය' : 'Repeat',
                          onTap: () {
                            setState(() {
                              _repeatCurrent = !_repeatCurrent;
                              if (_repeatCurrent) _autoPlayNext = false;
                              _player.setLoop(_repeatCurrent);
                            });
                          },
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.volume2,
                                color: Colors.white,
                                size: 18,
                              ),
                              SizedBox(
                                width: 100,
                                child: SliderTheme(
                                  data: SliderThemeData(
                                    activeTrackColor: Colors.white,
                                    inactiveTrackColor: Colors.white30,
                                    thumbColor: const Color(0xFFFDE68A),
                                    trackHeight: 4,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 7,
                                    ),
                                  ),
                                  child: Slider(
                                    value: _volume,
                                    min: 0.0,
                                    max: 1.0,
                                    onChanged: (v) {
                                      setState(() => _volume = v);
                                      _player.setVolume(v);
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (_statusNotice != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _statusNotice!,
                      style: const TextStyle(
                        color: Color(0xFFFEF3C7),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildIdleWelcomeBanner(bool isSinhala) {
    final badge = Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
      ),
      child: const Center(
        child: Text('🎧', style: TextStyle(fontSize: 34)),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isSinhala
              ? 'ඔබ කැමති සිංහල සම්භාව්‍ය ගීතයක් තෝරන්න'
              : 'Choose Any Classic Song Below to Begin',
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          isSinhala
              ? 'පහතින් නන්දා මාලිනී, අමරදේව, වික්ටර් රත්නායක හෝ සුනිල් එදිරිසිංහ ගීතයක් මත ඔබන්න. සම්පූර්ණ ගීතයම වාදනය වේ — මඟදී අකමැති නම් ඕනෑම මොහොතක "නවත්වන්න" ඔබන්න.'
              : 'Tap any song by Nanda Malini, Amaradeva, or Victor Ratnayake to hear the complete track, and pause or stop anytime.',
          style: TextStyle(
            fontSize: 14.5,
            height: 1.45,
            color: Colors.white.withValues(alpha: 0.90),
          ),
        ),
      ],
    );
    final cta = Material(
      color: const Color(0xFFFDE68A),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: () => _playSong(_songsCatalog.first, isSinhala),
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.play,
                color: Color(0xFF312E81),
                size: 20,
              ),
              const SizedBox(width: 8),
              Flexible(
                fit: FlexFit.loose,
                child: Text(
                  isSinhala ? 'පළමු ගීතය අහන්න' : 'Play First Song',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF312E81),
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  badge,
                  const SizedBox(width: 14),
                  Expanded(child: info),
                ],
              ),
              const SizedBox(height: 14),
              cta,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            badge,
            const SizedBox(width: 18),
            Expanded(child: info),
            const SizedBox(width: 14),
            cta,
          ],
        );
      },
    );
  }

  Widget _buildConsoleIconButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 19),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTogglePill({
    required bool active,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: active
          ? const Color(0xFF10B981)
          : Colors.white.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 16),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // ARTIST FILTER CHIPS + SEARCH
  // ===========================================================================
  Widget _buildFilterAndSearchBar(bool isSinhala) {
    final filters = <(_ArtistCategory?, String, String, Color)>[
      (
        null,
        isSinhala ? '✨ සියලු ගායකයින්' : '✨ All Artists',
        '(${_songsCatalog.length})',
        const Color(0xFF4F46E5),
      ),
      (
        _ArtistCategory.nandaMalini,
        isSinhala ? '🌸 නන්දා මාලිනී' : '🌸 Nanda Malini',
        '(14)',
        const Color(0xFFBE185D),
      ),
      (
        _ArtistCategory.amaradeva,
        isSinhala ? '🎼 පණ්ඩිත් අමරදේව' : '🎼 Amaradeva',
        '(12)',
        const Color(0xFFB45309),
      ),
      (
        _ArtistCategory.victorRatnayake,
        isSinhala ? '🎸 වික්ටර් රත්නායක' : '🎸 Victor Ratnayake',
        '(9)',
        const Color(0xFF0369A1),
      ),
      (
        _ArtistCategory.moreClassics,
        isSinhala ? '🎶 සුනිල් / සනත් / අමරසිරි' : '🎶 More Classics',
        '(5)',
        const Color(0xFF4338CA),
      ),
      (
        _ArtistCategory.peacefulSounds,
        isSinhala ? '🌿 පිරිත් සහ සන්සුන් නාද' : '🌿 Pirith & Nature',
        '(3)',
        const Color(0xFF047857),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.navy,
                  ),
                  decoration: InputDecoration(
                    hintText: isSinhala
                        ? 'ගීතයක නමක් හෝ ගායකයෙක් සොයන්න... (උදා: නන්දා මාලිනී, ආරාධනා, අම්මා)'
                        : 'Search song title or artist (e.g. Nanda Malini, Aradhana)...',
                    hintStyle: const TextStyle(
                      fontSize: 14.5,
                      color: Color(0xFF64748B),
                    ),
                    prefixIcon: const Icon(
                      LucideIcons.search,
                      color: Color(0xFF6D28D9),
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                            icon: const Icon(LucideIcons.x),
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Color(0xFF7C3AED),
                        width: 1.6,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: filters.map((item) {
              final (cat, title, count, color) = item;
              final selected = _selectedFilter == cat && !_onlyFavorites;
              return Material(
                color: selected ? color : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(22),
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _selectedFilter = cat;
                      _onlyFavorites = false;
                    });
                  },
                  borderRadius: BorderRadius.circular(22),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: selected ? color : const Color(0xFFE2E8F0),
                        width: 1.4,
                      ),
                    ),
                    child: Text(
                      '$title $count',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: selected ? Colors.white : AppColors.navy,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // SONG SHELVES BY ARTIST
  // ===========================================================================
  Widget _buildSongsContent(List<_ElderSong> filtered, bool isSinhala) {
    if (filtered.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(36),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          children: [
            const Text('🎵', style: TextStyle(fontSize: 40)),
            const SizedBox(height: 10),
            Text(
              _onlyFavorites
                  ? (isSinhala
                        ? 'තවම ප්‍රියතම ගීත තෝරා නැත — ගීත කාඩ්පතේ ඇති ❤️ ඔබා එකතු කරන්න.'
                        : 'No favorite songs yet — tap the heart icon on any song card.')
                  : (isSinhala
                        ? 'ඔබ සෙවූ ගීතය හමු නොවීය.'
                        : 'No songs match your search.'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _searchQuery = '';
                  _selectedFilter = null;
                  _onlyFavorites = false;
                });
              },
              icon: const Icon(LucideIcons.rotateCcw, size: 17),
              label: Text(isSinhala ? 'සියලු ගීත පෙන්වන්න' : 'Show All Songs'),
            ),
          ],
        ),
      );
    }

    final orderedCategories = _selectedFilter != null
        ? [_selectedFilter!]
        : _ArtistCategory.values;

    final sections = <Widget>[];
    for (final cat in orderedCategories) {
      final catSongs = filtered.where((s) => s.artistCategory == cat).toList();
      if (catSongs.isEmpty) continue;
      sections.add(_buildArtistSection(cat, catSongs, isSinhala));
      sections.add(const SizedBox(height: 26));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections,
    );
  }

  Widget _buildArtistSection(
    _ArtistCategory category,
    List<_ElderSong> songs,
    bool isSinhala,
  ) {
    final grad = _artistGradient(category);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Artist Banner Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                grad[0].withValues(alpha: 0.12),
                grad[1].withValues(alpha: 0.06),
              ],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: grad[0].withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: grad),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Text(
                    _artistEmoji(category),
                    style: const TextStyle(fontSize: 26),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _artistSectionTitle(category, isSinhala),
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: grad[0],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _artistSectionSubtitle(category, isSinhala),
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFF475569),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Material(
                color: grad[0],
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  onTap: () => _playSong(songs.first, isSinhala),
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.play,
                          color: Colors.white,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isSinhala ? 'මෙතැනින් අහන්න' : 'Play All',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final cols = width >= 980 ? 3 : (width >= 620 ? 2 : 1);
            final spacing = 14.0;
            final cardWidth = (width - (cols - 1) * spacing) / cols;

            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: songs
                  .map(
                    (song) => SizedBox(
                      width: cardWidth,
                      child: _buildSongCard(song, grad, isSinhala),
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSongCard(
    _ElderSong song,
    List<Color> grad,
    bool isSinhala,
  ) {
    final isSelected = _currentSong?.id == song.id;
    final isSongPlaying = isSelected && _isPlaying;
    final isSongPaused = isSelected && _isPaused;
    final isFav = _safeFavorites.contains(song.id);

    return Material(
      color: isSelected ? grad[0].withValues(alpha: 0.06) : Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: () {
          if (isSelected) {
            _togglePlayPause(isSinhala);
          } else {
            _playSong(song, isSinhala);
          }
        },
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? grad[0] : const Color(0xFFE2E8F0),
              width: isSelected ? 2.0 : 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: (isSelected ? grad[0] : const Color(0xFF0F172A))
                    .withValues(alpha: isSelected ? 0.14 : 0.04),
                blurRadius: isSelected ? 16 : 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: grad),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: Icon(
                        isSongPlaying
                            ? LucideIcons.pause
                            : (isSongPaused
                                  ? LucideIcons.play
                                  : LucideIcons.music),
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSinhala ? song.titleSi : song.titleEn,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isSinhala ? song.artistSi : song.artistEn,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: grad[0],
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: isSinhala ? 'ප්‍රියතම' : 'Favorite',
                    onPressed: () => _toggleFavorite(song.id),
                    icon: Icon(
                      isFav ? Icons.favorite : Icons.favorite_border,
                      color: isFav
                          ? const Color(0xFFF43F5E)
                          : Color(0xFF94A3B8),
                      size: 22,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                isSinhala ? song.memoryNoteSi : song.memoryNoteEn,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF475569),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: grad[0].withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '⏱ ${song.durationLabel} • ${isSinhala ? song.moodSi : song.moodEn}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: grad[0],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (isSongPlaying || isSongPaused)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Material(
                          color: const Color(0xFFEF4444),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            onTap: () => _stopPlayback(isSinhala),
                            borderRadius: BorderRadius.circular(14),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.stop_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isSinhala ? 'නවත්වන්න' : 'Stop',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: grad),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.play,
                            color: Colors.white,
                            size: 14,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isSinhala ? 'අහන්න' : 'Listen',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // STICKY BOTTOM MINI PLAYER BAR (ALWAYS ACCESSIBLE WHILE BROWSING)
  // ===========================================================================
  Widget _buildStickyBottomBar(_ElderSong song, bool isSinhala) {
    final grad = _artistGradient(song.artistCategory);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: grad[0].withValues(alpha: 0.25))),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.10),
            blurRadius: 18,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: grad),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Text(
                        _artistEmoji(song.artistCategory),
                        style: const TextStyle(fontSize: 22),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isSinhala ? song.titleSi : song.titleEn,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      Text(
                        '${isSinhala ? song.artistSi : song.artistEn} • ${_formatClock(_positionSeconds)} / ${_durationSeconds > 1 ? _formatClock(_durationSeconds) : song.durationLabel}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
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
                  OutlinedButton.icon(
                    onPressed: () => _playPreviousSong(isSinhala),
                    icon: const Icon(LucideIcons.skipBack, size: 17),
                    label: Text(isSinhala ? 'පෙර' : 'Prev'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.navy,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => _togglePlayPause(isSinhala),
                    icon: Icon(
                      _isPlaying ? LucideIcons.pause : LucideIcons.play,
                      size: 18,
                    ),
                    label: Text(
                      _isPlaying
                          ? (isSinhala ? 'විරාමය' : 'Pause')
                          : (isSinhala ? 'අහන්න' : 'Play'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: grad[0],
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => _stopPlayback(isSinhala),
                    icon: const Icon(Icons.stop_rounded, size: 20),
                    label: Text(
                      isSinhala ? 'නවත්වන්න' : 'Stop',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _playNextSong(isSinhala),
                    icon: const Icon(LucideIcons.skipForward, size: 17),
                    label: Text(isSinhala ? 'ඊළඟ' : 'Next'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.navy,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
