import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/admin/admin_home_screen.dart';
import 'package:geo_ad/auth/blocked_screen.dart';
import 'package:geo_ad/auth/complete_profile_screen.dart';
import 'package:geo_ad/auth/welcome_screen.dart';
import 'package:geo_ad/home_screen.dart';
import 'package:geo_ad/auth/sign_in_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    publishableKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
  );

  runApp(const GeoAdApp());
}

class GeoAdApp extends StatelessWidget {
  const GeoAdApp({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = Supabase.instance.client.auth;

    return MaterialApp(
      title: 'GeoAd',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color.fromARGB(255, 150, 0, 142),
        fontFamily: 'IBMPlexSansArabic', // declared in pubspec.yaml
      ),
      // Arabic only: this alone makes every screen right-to-left and
      // translates Flutter's built-in texts (tooltips, "Cancel", ...).
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Rebuilds on every sign in / sign out, so this one widget decides
      // which screen you see. No router needed.
      home: StreamBuilder<AuthState>(
        stream: auth.onAuthStateChange,
        builder: (context, _) {
          final session = auth.currentSession;
          if (session == null) {
            return const SignInScreen();
          }
          return _ProfileGate(key: ValueKey(session.user.id));
        },
      ),
    );
  }
}

// Decides which screen this account opens: the admin area, the blocked
// screen, the onboarding form or the home screen. Keyed by user id, so signing in
// with another account checks again.
class _ProfileGate extends StatefulWidget {
  const _ProfileGate({super.key});

  @override
  State<_ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<_ProfileGate> {
  late Future<String> _screen = _check();
  bool _completed = false;
  String _name = ''; // the person's name, for the welcome page
  bool _welcomed = false; // true once the welcome page has gone

  // Returns 'admin', 'blocked', 'profile' (the onboarding form) or 'home'.
  Future<String> _check() async {
    final db = Supabase.instance.client;
    final user = db.auth.currentUser;
    if (user == null) return 'profile';

    // The admin first: is my id in admins? (I can read only my own row.)
    final admin = await db
        .from('admins')
        .select('user_id')
        .eq('user_id', user.id)
        .maybeSingle();
    if (admin != null) return 'admin';

    // A blocked account sees only the blocked screen.
    final blocked = await db
        .from('blocked_users')
        .select('user_id')
        .eq('user_id', user.id)
        .maybeSingle();
    if (blocked != null) return 'blocked';

    // A normal user with no name yet fills the onboarding form.
    final row = await db
        .from('profiles')
        .select('name')
        .eq('id', user.id)
        .maybeSingle();
    Object? name = row?['name'];
    // A number that a store put on a branch skips the form: the database
    // names the account after the branch (see claim_branch_account).
    if (name is! String || name.trim().isEmpty) {
      name = await db.rpc('claim_branch_account');
    }
    if (name is! String || name.trim().isEmpty) return 'profile';
    _name = name.trim();
    return 'home';
  }

  void _retry() {
    setState(() => _screen = _check());
  }

  void _onSaved() {
    setState(() => _completed = true);
  }

  // A normal account opens on "مرحباً name" (after signing in or when
  // the app reopens), which fades into the home screen after 2 seconds
  // or on a tap.
  Widget _welcomeThenHome() {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      child: _welcomed
          ? const HomeScreen()
          : WelcomeScreen(
              name: _name,
              onDone: () => setState(() => _welcomed = true),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_completed) {
      return const HomeScreen();
    }

    return FutureBuilder<String>(
      future: _screen,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('حدث خطأ أثناء تحميل بيانات حسابك'),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _retry,
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.data == 'admin') {
          return const AdminHomeScreen();
        }
        if (snapshot.data == 'blocked') {
          return const BlockedScreen();
        }
        if (snapshot.data == 'profile') {
          return CompleteProfileScreen(onSaved: _onSaved);
        }
        return _welcomeThenHome();
      },
    );
  }
}
