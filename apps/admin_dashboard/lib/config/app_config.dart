// app_config.dart
// Where the app reads its Supabase connection settings.
//
// The values are NOT written in the code (never commit real keys).
// They are passed in when the app is run/built:
//
//   flutter run \
//     --dart-define=SUPABASE_URL=https://YOUR-PROJECT.supabase.co \
//     --dart-define=SUPABASE_ANON_KEY=YOUR-ANON-KEY
//
// The anon key is safe to ship inside the app: it only identifies the
// project, and Row Level Security in the database decides what each
// signed-in user may see or do. (The service-role key is a different
// key — that one must NEVER be in the app.)
//
// If the values are missing (e.g. a plain `flutter run` with no
// --dart-define), the app runs in UI demo mode: all screens work with
// the Phase 3 mock data, but no real account is created or checked.

class AppConfig {
  /// Supabase project URL, e.g. https://abcdefgh.supabase.co
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Supabase "anon public" key for this project.
  static const String supabaseAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY');

  /// True only when BOTH values were provided at build/run time.
  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
