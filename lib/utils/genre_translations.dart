import 'package:flutter/widgets.dart';

/// Arabic display names for TMDB genres (movie and TV lists).
const Map<String, String> _genreAr = {
  'Animation': 'رسوم متحركة',
  'Action': 'أكشن',
  'Adventure': 'مغامرات',
  'Action & Adventure': 'أكشن ومغامرات',
  'Comedy': 'كوميديا',
  'Drama': 'دراما',
  'Fantasy': 'خيال',
  'Sci-Fi & Fantasy': 'خيال علمي وفانتازيا',
  'Family': 'عائلي',
  'Kids': 'أطفال',
  'Mystery': 'غموض',
  'Romance': 'رومانسية',
  'Science Fiction': 'خيال علمي',
  'Thriller': 'إثارة',
  'Horror': 'رعب',
  'Crime': 'جريمة',
  'Documentary': 'وثائقي',
  'Music': 'موسيقى',
  'War': 'حرب',
  'War & Politics': 'حرب وسياسة',
  'Western': 'غرب أمريكي',
  'History': 'تاريخ',
  'Sport': 'رياضة',
  'TV Movie': 'فيلم تلفزيوني',
  'Reality': 'واقعي',
  'Soap': 'مسلسل درامي',
};

/// A genre name in the UI language. The app's text direction follows the
/// language (Arabic is RTL), so the context decides. TMDB names are English;
/// source-specific categories (already Arabic) pass through unchanged.
String translateGenre(BuildContext context, String genre) =>
    Directionality.of(context) == TextDirection.rtl
        ? (_genreAr[genre] ?? genre)
        : genre;
