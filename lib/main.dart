import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:math_expressions/math_expressions.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:file_selector/file_selector.dart';
import 'package:share_plus/share_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('bn');
  await Firebase.initializeApp();
  if (!kIsWeb) {
    FirebaseFirestore.instance.settings =
        const Settings(persistenceEnabled: true);
  }
  await _themeController.load();
  runApp(ExpenseProApp());
}

double _roundCurrency(double value) => (value * 100).roundToDouble() / 100;

class _SyncStatusBanner extends StatelessWidget {
  final bool hasPendingWrites;
  const _SyncStatusBanner({required this.hasPendingWrites});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7ED),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFED7AA)),
        ),
        child: Row(children: [
          const Icon(Icons.cloud_sync_outlined,
              size: 18, color: Color(0xFFC2410C)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hasPendingWrites
                  ? 'ডিভাইসে সেভ আছে—ইন্টারনেট এলে Firebase-এ sync হবে'
                  : 'ডিভাইসে থাকা saved data দেখানো হচ্ছে',
              style: const TextStyle(fontSize: 12, color: Color(0xFF9A3412)),
            ),
          ),
        ]),
      );
}

/// Firestore applies writes to its local cache immediately on mobile, then
/// completes this future only after the server acknowledges the write. Do not
/// keep save dialogs open while the device is offline; observe any eventual
/// rejection and let the Firestore listener roll the optimistic write back.
void _trackQueuedWrite<T>(
  Future<T> write,
  BuildContext context, {
  required String errorMessage,
}) {
  unawaited(write.then<void>(
    (_) {},
    onError: (Object error, StackTrace stackTrace) {
      debugPrint('$errorMessage: $error');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$errorMessage: $error')),
        );
      }
    },
  ));
}

Future<bool> _confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'মুছুন',
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ) ??
      false;
}

enum _AppPalette {
  orange,
  blue,
  green,
  violet,
  teal,
  rose,
  navy,
  gold,
  mint,
  plum,
}

const Map<_AppPalette, Color> _paletteColors = {
  _AppPalette.orange: Color(0xFFEA580C),
  _AppPalette.blue: Color(0xFF2563EB),
  _AppPalette.green: Color(0xFF16A34A),
  _AppPalette.violet: Color(0xFF7C3AED),
  _AppPalette.teal: Color(0xFF0F766E),
  _AppPalette.rose: Color(0xFFE11D48),
  _AppPalette.navy: Color(0xFF1E3A8A),
  _AppPalette.gold: Color(0xFFB7791F),
  _AppPalette.mint: Color(0xFF047857),
  _AppPalette.plum: Color(0xFF7E22CE),
};

const Map<_AppPalette, String> _paletteLabels = {
  _AppPalette.orange: 'কমলা',
  _AppPalette.blue: 'ওশান ব্লু',
  _AppPalette.green: 'এমেরাল্ড',
  _AppPalette.violet: 'রয়্যাল ভায়োলেট',
  _AppPalette.teal: 'টিল',
  _AppPalette.rose: 'রোজ',
  _AppPalette.navy: 'মিডনাইট নেভি',
  _AppPalette.gold: 'চ্যাম্পেইন গোল্ড',
  _AppPalette.mint: 'মিন্ট',
  _AppPalette.plum: 'প্লাম',
};

class _ThemeController extends ChangeNotifier {
  _AppPalette palette = _AppPalette.orange;
  ThemeMode mode = ThemeMode.light;

  Color get seedColor => _paletteColors[palette]!;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final paletteIndex = prefs.getInt('app_palette') ?? 0;
    palette = _AppPalette
        .values[paletteIndex.clamp(0, _AppPalette.values.length - 1)];
    mode = switch (prefs.getString('app_theme_mode')) {
      'system' => ThemeMode.system,
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.light,
    };
  }

  Future<void> setPalette(_AppPalette value) async {
    palette = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('app_palette', value.index);
  }

  Future<void> setMode(ThemeMode value) async {
    mode = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_theme_mode', value.name);
  }
}

final _themeController = _ThemeController();

const List<String> _expenseCategories = [
  'অন্যান্য',
  'খাবার',
  'মুদি ও বাজার',
  'যাতায়াত',
  'স্বাস্থ্য',
  'বাড়ি',
  'বিল',
  'শপিং',
];

class ExpenseProApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _themeController,
      builder: (context, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _buildAppTheme(Brightness.light),
        darkTheme: _buildAppTheme(Brightness.dark),
        themeMode: _themeController.mode,
        home: AuthWrapper(),
      ),
    );
  }
}

ThemeData _buildAppTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final seed = _themeController.seedColor;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: brightness),
    scaffoldBackgroundColor:
        dark ? const Color(0xFF151311) : const Color(0xFFF6F7F9),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? const Color(0xFF151311) : const Color(0xFFF6F7F9),
      foregroundColor: dark ? Colors.white : const Color(0xFF292524),
      centerTitle: false,
      elevation: 0,
    ),
    cardTheme: CardThemeData(
      color: dark ? const Color(0xFF24211E) : Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF24211E) : Colors.white,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
              color: dark ? Colors.white12 : const Color(0xFFE7E5E4))),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: seed, width: 1.5)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: seed,
      foregroundColor: Colors.white,
    ),
  );
}

class ThemeSettingsPage extends StatelessWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _themeController,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('থিম ও রং')),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            const Text('অ্যাপের রং',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 8),
            ..._paletteLabels.entries.map((entry) {
              final selected = _themeController.palette == entry.key;
              final color = _paletteColors[entry.key]!;
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(backgroundColor: color),
                  title: Text(entry.value),
                  trailing: selected
                      ? Icon(Icons.check_circle, color: color)
                      : const Icon(Icons.circle_outlined),
                  onTap: () => _themeController.setPalette(entry.key),
                ),
              );
            }),
            const SizedBox(height: 20),
            const Text('অ্যাপের চেহারা',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            RadioListTile<ThemeMode>(
              value: ThemeMode.system,
              groupValue: _themeController.mode,
              title: const Text('ফোনের সেটিং অনুসরণ করুন'),
              onChanged: (value) {
                if (value != null) _themeController.setMode(value);
              },
            ),
            RadioListTile<ThemeMode>(
              value: ThemeMode.light,
              groupValue: _themeController.mode,
              title: const Text('লাইট মোড'),
              onChanged: (value) {
                if (value != null) _themeController.setMode(value);
              },
            ),
            RadioListTile<ThemeMode>(
              value: ThemeMode.dark,
              groupValue: _themeController.mode,
              title: const Text('ডার্ক মোড'),
              onChanged: (value) {
                if (value != null) _themeController.setMode(value);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class AuthWrapper extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return Scaffold(
              body: Center(
                  child: Text('অ্যাকাউন্ট লোড করা যায়নি: ${snapshot.error}')));
        }
        if (snapshot.hasData) return DashboardPage();
        return LoginPage();
      },
    );
  }
}

// --- ১. লগইন এবং রেজিস্ট্রেশন ---
class LoginPage extends StatefulWidget {
  @override
  _LoginPageState createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _confirmPass = TextEditingController();
  bool isLogin = true;
  bool showPass = false;
  bool isSubmitting = false;
  bool isSendingReset = false;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _confirmPass.dispose();
    super.dispose();
  }

  void _handleAuth() async {
    if (isSubmitting) return;
    setState(() => isSubmitting = true);
    try {
      if (isLogin) {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
            email: _email.text.trim(), password: _pass.text.trim());
      } else {
        if (_pass.text != _confirmPass.text) {
          _showSnack("পাসওয়ার্ড মেলেনি");
          return;
        }
        await FirebaseAuth.instance.createUserWithEmailAndPassword(
            email: _email.text.trim(), password: _pass.text.trim());
      }
    } catch (e) {
      _showSnack("লগইন করা যায়নি। ইমেইল ও পাসওয়ার্ড যাচাই করুন।");
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }

  Future<void> _sendPasswordReset() async {
    if (isSendingReset || isSubmitting) return;
    final email = _email.text.trim();
    final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    if (!emailPattern.hasMatch(email)) {
      _showSnack('আগে সঠিক ইমেইল ঠিকানাটি লিখুন');
      return;
    }

    setState(() => isSendingReset = true);
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      _showSnack('রিসেট লিংক পাঠানো হলে ইমেইল inbox ও spam folder দেখুন');
    } on FirebaseAuthException catch (error) {
      final message = switch (error.code) {
        'invalid-email' => 'ইমেইল ঠিকানাটি সঠিক নয়',
        'user-not-found' => 'এই ইমেইলে account পাওয়া যায়নি',
        'user-disabled' => 'এই account বন্ধ আছে; support-এর সাথে যোগাযোগ করুন',
        'operation-not-allowed' => 'Firebase-এ Email/Password sign-in চালু নেই',
        'network-request-failed' =>
          'ইন্টারনেট সংযোগ পরীক্ষা করে আবার চেষ্টা করুন',
        'too-many-requests' =>
          'অনেকবার চেষ্টা হয়েছে; কিছুক্ষণ পর আবার চেষ্টা করুন',
        'channel-error' =>
          'Password reset service সংযোগ করতে পারেনি। অ্যাপ update করে online অবস্থায় আবার চেষ্টা করুন',
        _ => error.message ?? 'রিসেট ইমেইল পাঠানো যায়নি',
      };
      _showSnack(message);
    } on PlatformException catch (error) {
      _showSnack(error.code == 'channel-error'
          ? 'Password reset service সংযোগ করতে পারেনি। অ্যাপ update করে online অবস্থায় আবার চেষ্টা করুন'
          : 'রিসেট ইমেইল পাঠানো যায়নি: ${error.message ?? error.code}');
    } catch (error) {
      _showSnack('রিসেট ইমেইল পাঠানো যায়নি। Online হয়ে আবার চেষ্টা করুন');
      debugPrint('Password reset failed: $error');
    } finally {
      if (mounted) setState(() => isSendingReset = false);
    }
  }

  void _showSnack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: EdgeInsets.all(25),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              children: [
                Icon(Icons.account_balance_wallet,
                    size: 80, color: _themeController.seedColor),
                SizedBox(height: 20),
                Text(isLogin ? "লগইন করুন" : "নতুন অ্যাকাউন্ট",
                    style:
                        TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                SizedBox(height: 20),
                TextField(
                    controller: _email,
                    decoration: InputDecoration(
                        labelText: "ইমেইল", border: OutlineInputBorder())),
                SizedBox(height: 15),
                TextField(
                  controller: _pass,
                  obscureText: !showPass,
                  decoration: InputDecoration(
                    labelText: "পাসওয়ার্ড",
                    border: OutlineInputBorder(),
                    suffixIcon: IconButton(
                        icon: Icon(
                            showPass ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => showPass = !showPass)),
                  ),
                ),
                if (!isLogin) ...[
                  SizedBox(height: 15),
                  TextField(
                      controller: _confirmPass,
                      obscureText: true,
                      decoration: InputDecoration(
                          labelText: "পাসওয়ার্ড পুনরায় দিন",
                          border: OutlineInputBorder())),
                ],
                if (isLogin)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: isSendingReset || isSubmitting
                          ? null
                          : _sendPasswordReset,
                      child: isSendingReset
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text("পাসওয়ার্ড ভুলে গেছেন?"),
                    ),
                  ),
                ElevatedButton(
                    onPressed: isSubmitting ? null : _handleAuth,
                    style: ElevatedButton.styleFrom(
                        backgroundColor: _themeController.seedColor,
                        foregroundColor: Colors.white,
                        minimumSize: Size(double.infinity, 50)),
                    child: isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : Text(isLogin ? "লগইন" : "রেজিস্ট্রেশন")),
                TextButton(
                    onPressed: () => setState(() => isLogin = !isLogin),
                    child:
                        Text(isLogin ? "নতুন অ্যাকাউন্ট খুলুন" : "লগইন করুন")),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- ২. ড্যাশবোর্ড ---
class DashboardPage extends StatefulWidget {
  @override
  _DashboardPageState createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  final user = FirebaseAuth.instance.currentUser;
  final _groupSearchController = TextEditingController();
  final _groupSearchFocus = FocusNode();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _ownedGroupsStream;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _sharedGroupsStream;
  List<String> _groupOrder = [];
  bool _orderLoaded = false;

  @override
  void initState() {
    super.initState();
    final uid = user?.uid;
    _ownedGroupsStream = FirebaseFirestore.instance
        .collection('groups')
        .where('userId', isEqualTo: uid)
        .snapshots(includeMetadataChanges: true);
    _sharedGroupsStream = FirebaseFirestore.instance
        .collection('groups')
        .where('members', arrayContains: uid)
        .snapshots(includeMetadataChanges: true);
    _loadGroupOrder();
  }

  @override
  void dispose() {
    _groupSearchController.dispose();
    _groupSearchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadGroupOrder() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getStringList('group_order_${user?.uid}') ?? [];
    if (!mounted) return;
    setState(() {
      _groupOrder = saved;
      _orderLoaded = true;
    });
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _sortGroups(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> groups) {
    if (!_orderLoaded || _groupOrder.isEmpty) return groups;
    final byId = {for (final group in groups) group.id: group};
    final ordered = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    for (final id in _groupOrder) {
      final group = byId.remove(id);
      if (group != null) ordered.add(group);
    }
    ordered.addAll(byId.values);
    return ordered;
  }

  Future<void> _reorderGroups(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> groups,
      int oldIndex,
      int newIndex) async {
    final reordered =
        List<QueryDocumentSnapshot<Map<String, dynamic>>>.of(groups);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    final ids = reordered.map((group) => group.id).toList();
    setState(() => _groupOrder = ids);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList('group_order_${user?.uid}', ids);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('আমার হিসাব',
            style: TextStyle(
                fontWeight: FontWeight.w800, color: Color(0xFF292524))),
        backgroundColor: const Color(0xFFF6F7F9),
        actions: [
          IconButton(
              tooltip: 'মাসিক রিপোর্ট',
              icon: const Icon(Icons.bar_chart_rounded),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const MonthlyReportPage()))),
          IconButton(
              tooltip: 'সেটিংস',
              icon: const Icon(Icons.tune_rounded),
              onPressed: _showSettings),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _ownedGroupsStream,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return Center(
                child: Text('গ্রুপ লোড করা যায়নি: ${snapshot.error}'));
          if (!snapshot.hasData)
            return Center(child: CircularProgressIndicator());
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _sharedGroupsStream,
            builder: (context, memberSnapshot) {
              if (memberSnapshot.hasError)
                return Center(
                    child: Text(
                        'শেয়ার করা গ্রুপ লোড করা যায়নি: ${memberSnapshot.error}'));
              if (!memberSnapshot.hasData)
                return const Center(child: CircularProgressIndicator());
              final byId =
                  <String, QueryDocumentSnapshot<Map<String, dynamic>>>{
                for (final doc in snapshot.data!.docs) doc.id: doc,
                for (final doc in memberSnapshot.data!.docs) doc.id: doc,
              };
              final groups = byId.values
                  .where((doc) => doc.data()['isArchived'] != true)
                  .toList();
              final orderedGroups = _sortGroups(groups);
              final total = groups.fold<double>(0, (sum, group) {
                final value = group.data()['total'];
                return sum + (value is num ? value.toDouble() : 0);
              });
              return ListView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 100),
                children: [
                  if (snapshot.data!.metadata.isFromCache ||
                      memberSnapshot.data!.metadata.isFromCache ||
                      snapshot.data!.metadata.hasPendingWrites ||
                      memberSnapshot.data!.metadata.hasPendingWrites)
                    _SyncStatusBanner(
                        hasPendingWrites:
                            snapshot.data!.metadata.hasPendingWrites ||
                                memberSnapshot.data!.metadata.hasPendingWrites),
                  Text(DateFormat('EEEE, d MMMM', 'bn').format(DateTime.now()),
                      style: const TextStyle(
                          color: Color(0xFF78716C),
                          fontWeight: FontWeight.w500)),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        Color.lerp(
                            _themeController.seedColor, Colors.white, .18)!,
                        _themeController.seedColor,
                      ], begin: Alignment.topLeft, end: Alignment.bottomRight),
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        BoxShadow(
                            color: _themeController.seedColor
                                .withValues(alpha: .22),
                            blurRadius: 24,
                            offset: const Offset(0, 12))
                      ],
                    ),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            const Expanded(
                                child: Text('সব গ্রুপের মোট হিসাব',
                                    style: TextStyle(
                                        color: Colors.white70, fontSize: 14))),
                            Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: .18),
                                    borderRadius: BorderRadius.circular(13)),
                                child: const Icon(
                                    Icons.account_balance_wallet_rounded,
                                    color: Colors.white,
                                    size: 20)),
                          ]),
                          const SizedBox(height: 10),
                          Text(
                              '৳ ${NumberFormat('#,##0.##').format(_roundCurrency(total))}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.5)),
                          const SizedBox(height: 18),
                          Row(children: [
                            _DashboardPill(
                                icon: Icons.folder_outlined,
                                label: '${groups.length}টি সক্রিয় গ্রুপ'),
                            const SizedBox(width: 8),
                            _DashboardPill(
                                icon: Icons.people_alt_outlined,
                                label:
                                    '${groups.where((g) => g.data()['userId'] != user!.uid).length}টি শেয়ার করা'),
                          ]),
                        ]),
                  ),
                  const SizedBox(height: 25),
                  Row(children: [
                    const Expanded(
                        child: Text('দ্রুত দেখুন',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF292524)))),
                    TextButton(
                        onPressed: _showSettings, child: const Text('সব অপশন'))
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                        child: _DashboardShortcut(
                            icon: Icons.bar_chart_rounded,
                            label: 'রিপোর্ট',
                            tint: const Color(0xFF2563EB),
                            onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const MonthlyReportPage())))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _DashboardShortcut(
                            icon: Icons.account_balance_wallet_outlined,
                            label: 'বাজেট',
                            tint: _themeController.seedColor,
                            onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => const BudgetsPage())))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _DashboardShortcut(
                            icon: Icons.savings_outlined,
                            label: 'সঞ্চয়',
                            tint: const Color(0xFF16A34A),
                            onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const SavingsGoalsPage())))),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _DashboardShortcut(
                            icon: Icons.event_repeat_outlined,
                            label: 'নিয়মিত বিল',
                            tint: const Color(0xFF7C3AED),
                            onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) =>
                                        const RecurringBillsPage())))),
                  ]),
                  const SizedBox(height: 28),
                  Row(children: [
                    const Expanded(
                        child: Text('আপনার গ্রুপ',
                            style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF292524)))),
                    Text('${groups.length}টি',
                        style: const TextStyle(color: Color(0xFF78716C)))
                  ]),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _groupSearchController,
                    focusNode: _groupSearchFocus,
                    onTapOutside: (_) => _groupSearchFocus.unfocus(),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'গ্রুপ খুঁজুন',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: IconButton(
                        tooltip: 'সার্চ মুছুন',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _groupSearchController.clear();
                          _groupSearchFocus.requestFocus();
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _groupSearchController,
                    builder: (context, searchValue, _) {
                      final searchText = searchValue.text.trim().toLowerCase();
                      final visibleGroups = orderedGroups.where((group) {
                        final name = (group.data()['name'] as String? ?? '')
                            .toLowerCase();
                        return name.contains(searchText);
                      }).toList();
                      return Column(
                        children: [
                          if (groups.isEmpty)
                            Container(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 30, horizontal: 22),
                                decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(22)),
                                child: Column(children: [
                                  Container(
                                      padding: const EdgeInsets.all(15),
                                      decoration: BoxDecoration(
                                          color: const Color(0xFFFFF1E7),
                                          borderRadius:
                                              BorderRadius.circular(18)),
                                      child: Icon(Icons.receipt_long_rounded,
                                          color: _themeController.seedColor,
                                          size: 30)),
                                  const SizedBox(height: 12),
                                  const Text('এখনও কোনো গ্রুপ নেই',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16)),
                                  const SizedBox(height: 4),
                                  const Text(
                                      'নিচের + বোতাম চেপে প্রথম হিসাবের গ্রুপ তৈরি করুন',
                                      textAlign: TextAlign.center,
                                      style:
                                          TextStyle(color: Color(0xFF78716C)))
                                ]))
                          else if (visibleGroups.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 28),
                              child:
                                  Center(child: Text('এই নামে কোনো গ্রুপ নেই')),
                            )
                          else
                            ReorderableListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                buildDefaultDragHandles: false,
                                itemCount: visibleGroups.length,
                                onReorderItem: searchText.isEmpty
                                    ? (oldIndex, newIndex) => _reorderGroups(
                                        orderedGroups, oldIndex, newIndex)
                                    : (oldIndex, newIndex) {},
                                itemBuilder: (context, index) {
                                  final group = visibleGroups[index];
                                  final isOwner =
                                      group.data()['userId'] == user!.uid;
                                  final name =
                                      group.data()['name'] as String? ??
                                          'নামহীন গ্রুপ';
                                  final groupTotal = group.data()['total'];
                                  final card = Card(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    child: ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 7),
                                      leading: Container(
                                          width: 48,
                                          height: 48,
                                          decoration: BoxDecoration(
                                              color: const Color(0xFFFFF1E7),
                                              borderRadius:
                                                  BorderRadius.circular(16)),
                                          child: Icon(
                                              isOwner
                                                  ? Icons.folder_rounded
                                                  : Icons.folder_shared_rounded,
                                              color:
                                                  _themeController.seedColor)),
                                      title: Text(name,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700)),
                                      subtitle: Text(
                                          isOwner
                                              ? 'নিজের গ্রুপ'
                                              : 'শেয়ার করা গ্রুপ',
                                          style: const TextStyle(
                                              color: Color(0xFF78716C))),
                                      trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                Text(
                                                    '৳ ${NumberFormat('#,##0.##').format(groupTotal is num ? groupTotal : 0)}',
                                                    style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color:
                                                            Color(0xFF292524))),
                                                const SizedBox(height: 4),
                                                const Icon(
                                                    Icons.chevron_right_rounded,
                                                    size: 18,
                                                    color: Color(0xFF78716C)),
                                              ],
                                            ),
                                            if (isOwner)
                                              PopupMenuButton<String>(
                                                tooltip: 'গ্রুপ ম্যানেজ করুন',
                                                onSelected: (_) =>
                                                    _editDeleteDialog(
                                                        group.id, name),
                                                itemBuilder: (_) => const [
                                                  PopupMenuItem(
                                                    value: 'manage',
                                                    child: Text(
                                                        'নাম পরিবর্তন / আর্কাইভ'),
                                                  ),
                                                ],
                                              ),
                                          ]),
                                      onTap: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                              builder: (_) => GroupDetailPage(
                                                  groupId: group.id,
                                                  groupName: name))),
                                    ),
                                  );
                                  if (searchText.isEmpty) {
                                    return ReorderableDelayedDragStartListener(
                                      key: ValueKey(group.id),
                                      index: index,
                                      child: card,
                                    );
                                  }
                                  return KeyedSubtree(
                                      key: ValueKey(group.id), child: card);
                                }),
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
          backgroundColor: _themeController.seedColor,
          foregroundColor: Colors.white,
          child: Icon(Icons.add),
          onPressed: () => _addGroupDialog()),
    );
  }

  void _addGroupDialog() {
    var controller = TextEditingController();
    showDialog(
        context: context,
        builder: (c) => AlertDialog(
              title: Text("নতুন গ্রুপ তৈরি"),
              content: TextField(
                  controller: controller,
                  decoration: InputDecoration(hintText: "গ্রুপের নাম দিন")),
              actions: [
                ElevatedButton(
                    onPressed: () async {
                      final name = controller.text.trim();
                      if (name.isEmpty || user == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('গ্রুপের নাম লিখুন')));
                        return;
                      }
                      try {
                        final write = FirebaseFirestore.instance
                            .collection('groups')
                            .add({
                          'name': name,
                          'total': 0,
                          'userId': user!.uid,
                          'members': [user!.uid],
                          'memberPermissions': {
                            user!.uid: {
                              'shortName':
                                  user!.displayName?.trim().isNotEmpty == true
                                      ? user!.displayName!
                                          .trim()
                                          .split(' ')
                                          .first
                                      : 'মালিক',
                              'canAdd': true,
                              'canDelete': true,
                            }
                          }
                        });
                        _trackQueuedWrite(write, context,
                            errorMessage: 'গ্রুপ sync করা যায়নি');
                        if (context.mounted) {
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                  'গ্রুপ ডিভাইসে সেভ হয়েছে; ইন্টারনেট এলে sync হবে'),
                            ),
                          );
                        }
                      } catch (_) {
                        if (context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('গ্রুপ তৈরি করা যায়নি')));
                      }
                    },
                    child: Text("সেভ"))
              ],
            ));
  }

  void _editDeleteDialog(String id, String oldName) {
    var controller = TextEditingController(text: oldName);
    showDialog(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text("গ্রুপ ম্যানেজ করুন"),
              content: TextField(controller: controller),
              actions: [
                TextButton.icon(
                  onPressed: () => _deleteGroupPermanently(id, oldName, c),
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                  label: const Text('গ্রুপ মুছুন',
                      style: TextStyle(color: Colors.red)),
                ),
                TextButton(
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                          context: c,
                          builder: (confirmContext) => AlertDialog(
                                title: const Text('গ্রুপ আর্কাইভ করবেন?'),
                                content: const Text(
                                    'গ্রুপটি তালিকা থেকে সরবে, তবে এর হিসাব ও এন্ট্রি সংরক্ষিত থাকবে।'),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(confirmContext, false),
                                      child: const Text('বাতিল')),
                                  FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(confirmContext, true),
                                      child: const Text('আর্কাইভ'))
                                ],
                              ));
                      if (confirmed != true) return;
                      try {
                        final write = FirebaseFirestore.instance
                            .collection('groups')
                            .doc(id)
                            .update({'isArchived': true});
                        _trackQueuedWrite(write, context,
                            errorMessage: 'গ্রুপ archive sync করা যায়নি');
                        if (c.mounted) Navigator.pop(c);
                      } catch (e) {
                        if (context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('গ্রুপ আর্কাইভ করা যায়নি: $e')));
                      }
                    },
                    child: const Text("আর্কাইভ",
                        style: TextStyle(color: Colors.red))),
                ElevatedButton(
                    onPressed: () async {
                      final name = controller.text.trim();
                      if (name.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('গ্রুপের নাম লিখুন')));
                        return;
                      }
                      try {
                        final write = FirebaseFirestore.instance
                            .collection('groups')
                            .doc(id)
                            .update({'name': name});
                        _trackQueuedWrite(write, context,
                            errorMessage: 'গ্রুপের নাম sync করা যায়নি');
                        if (c.mounted) Navigator.pop(c);
                      } catch (e) {
                        if (context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('গ্রুপ আপডেট করা যায়নি: $e')));
                      }
                    },
                    child: const Text("আপডেট")),
              ],
            )).whenComplete(controller.dispose);
  }

  Future<void> _deleteGroupPermanently(
      String id, String name, BuildContext manageDialogContext) async {
    final confirmed = await showDialog<bool>(
      context: manageDialogContext,
      builder: (confirmContext) => AlertDialog(
        title: const Text('গ্রুপ ও হিসাব স্থায়ীভাবে মুছবেন?'),
        content: Text(
            '“$name” গ্রুপের সব এন্ট্রিসহ মুছে যাবে। এটি ফিরিয়ে আনা যাবে না। আগে JSON backup করে নিন।'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(confirmContext, false),
              child: const Text('বাতিল')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(confirmContext, true),
              child: const Text('স্থায়ীভাবে মুছুন')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final groupRef = FirebaseFirestore.instance.collection('groups').doc(id);
      final entries = await groupRef
          .collection('entries')
          .get(const GetOptions(source: Source.server));
      if (entries.docs.length > 499) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'এই গ্রুপে অনেক এন্ট্রি আছে। ডেটা সুরক্ষিত রাখতে এটি Archive করুন।')));
        }
        return;
      }
      final batch = FirebaseFirestore.instance.batch();
      for (final entry in entries.docs) {
        batch.delete(entry.reference);
      }
      batch.delete(groupRef);
      await batch.commit();
      if (manageDialogContext.mounted) Navigator.pop(manageDialogContext);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('গ্রুপ ও এর এন্ট্রিগুলো মুছে ফেলা হয়েছে')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'গ্রুপ মোছা যায়নি। Online হয়ে আবার চেষ্টা করুন: $error')));
      }
    }
  }

  void _showSettings() {
    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Text("ইউজার: ${user?.email}",
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16)),
                    ),
                    ListTile(
                      title: const Text('আপনার User ID'),
                      subtitle: SelectableText(user?.uid ?? ''),
                      trailing: IconButton(
                          tooltip: 'কপি করুন',
                          icon: const Icon(Icons.copy),
                          onPressed: () async {
                            if (user != null)
                              await Clipboard.setData(
                                  ClipboardData(text: user!.uid));
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('User ID কপি হয়েছে')));
                          }),
                    ),
                    Divider(),
                    ListTile(
                        leading: Icon(Icons.account_balance_wallet_outlined,
                            color: _themeController.seedColor),
                        title: const Text('মাসিক বাজেট'),
                        onTap: () {
                          Navigator.pop(c);
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const BudgetsPage()));
                        }),
                    ListTile(
                        leading: const Icon(Icons.savings_outlined,
                            color: Color(0xFF16A34A)),
                        title: const Text('সঞ্চয়ের লক্ষ্য'),
                        onTap: () {
                          Navigator.pop(c);
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const SavingsGoalsPage()));
                        }),
                    ListTile(
                        leading: const Icon(Icons.event_repeat_outlined,
                            color: Color(0xFF7C3AED)),
                        title: const Text('নিয়মিত বিল ও রিমাইন্ডার'),
                        onTap: () {
                          Navigator.pop(c);
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const RecurringBillsPage()));
                        }),
                    ListTile(
                        leading: const Icon(Icons.archive_outlined),
                        title: const Text('আর্কাইভ করা গ্রুপ'),
                        onTap: () {
                          Navigator.pop(c);
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const ArchivedGroupsPage()));
                        }),
                    ListTile(
                        leading: Icon(Icons.palette_outlined,
                            color: _themeController.seedColor),
                        title: const Text('থিম ও রং বদলান'),
                        onTap: () {
                          Navigator.pop(c);
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const ThemeSettingsPage()));
                        }),
                    ListTile(
                        leading: Icon(Icons.backup_outlined,
                            color: _themeController.seedColor),
                        title: const Text('Backup ও Restore'),
                        onTap: () {
                          Navigator.pop(c);
                          Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const BackupRestorePage()));
                        }),
                    ListTile(
                        leading: const Icon(Icons.logout, color: Colors.red),
                        title: const Text("লগআউট"),
                        onTap: () async {
                          final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                    title: const Text('লগআউট করবেন?'),
                                    content: const Text(
                                        'আপনার ডিভাইসে সংরক্ষিত হিসাব মুছবে না।'),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(
                                              dialogContext, false),
                                          child: const Text('থাকুন')),
                                      FilledButton(
                                          onPressed: () => Navigator.pop(
                                              dialogContext, true),
                                          child: const Text('লগআউট')),
                                    ],
                                  ));
                          if (confirmed == true && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('অপেক্ষমাণ হিসাব sync হচ্ছে…')),
                            );
                            try {
                              await FirebaseFirestore.instance
                                  .waitForPendingWrites()
                                  .timeout(const Duration(seconds: 15));
                              await FirebaseAuth.instance.signOut();
                              if (c.mounted) Navigator.pop(c);
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        'অফলাইনে pending হিসাব আছে। sync শেষ হলে লগআউট করুন, এতে ডেটা নিরাপদ থাকবে।'),
                                  ),
                                );
                              }
                            }
                          }
                        }),
                    SizedBox(height: 20),
                  ],
                ),
              ),
            ));
  }
}

class _DashboardPill extends StatelessWidget {
  final IconData icon;
  final String label;
  const _DashboardPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .17),
            borderRadius: BorderRadius.circular(30)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: Colors.white),
          const SizedBox(width: 5),
          Text(label,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600))
        ]),
      );
}

class _DashboardShortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color tint;
  final VoidCallback onTap;
  const _DashboardShortcut(
      {required this.icon,
      required this.label,
      required this.tint,
      required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
              child: Column(children: [
                Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: tint.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(14)),
                    child: Icon(icon, color: tint, size: 21)),
                const SizedBox(height: 7),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF44403C)))
              ])),
        ),
      );
}

// --- ৩. গ্রুপ ডিটেইল (নতুন UI সহ) ---
class ArchivedGroupsPage extends StatelessWidget {
  const ArchivedGroupsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null)
      return const Scaffold(body: Center(child: Text('লগইন প্রয়োজন')));
    return Scaffold(
      appBar: AppBar(title: const Text('আর্কাইভ করা গ্রুপ')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('groups')
            .where('userId', isEqualTo: uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return Center(
                child: Text('গ্রুপ লোড করা যায়নি: ${snapshot.error}'));
          if (!snapshot.hasData)
            return const Center(child: CircularProgressIndicator());
          final archived = snapshot.data!.docs
              .where((doc) => doc.data()['isArchived'] == true)
              .toList();
          if (archived.isEmpty)
            return const Center(child: Text('আর্কাইভে কোনো গ্রুপ নেই'));
          return ListView.builder(
            itemCount: archived.length,
            itemBuilder: (context, index) {
              final group = archived[index];
              return ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: Text(group.data()['name'] as String? ?? 'নামহীন গ্রুপ'),
                subtitle: Text('মোট হিসাব: ৳ ${group.data()['total'] ?? 0}'),
                trailing: IconButton(
                  tooltip: 'ফিরিয়ে আনুন',
                  icon: const Icon(Icons.unarchive_outlined),
                  onPressed: () async {
                    try {
                      final write =
                          group.reference.update({'isArchived': false});
                      _trackQueuedWrite(write, context,
                          errorMessage: 'গ্রুপ ফিরিয়ে আনা sync করা যায়নি');
                      if (context.mounted)
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('গ্রুপ ফিরিয়ে আনা হয়েছে')));
                    } catch (e) {
                      if (context.mounted)
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('গ্রুপ ফিরিয়ে আনা যায়নি: $e')));
                    }
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class BudgetsPage extends StatefulWidget {
  const BudgetsPage({super.key});

  @override
  State<BudgetsPage> createState() => _BudgetsPageState();
}

class _BudgetsPageState extends State<BudgetsPage> {
  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  String get _month => DateFormat('yyyy-MM').format(DateTime.now());
  CollectionReference<Map<String, dynamic>> get _budgets =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('budgets');

  Future<double> _monthlySpend(String groupId) async {
    final start = DateTime(DateTime.now().year, DateTime.now().month);
    final entries = await FirebaseFirestore.instance
        .collection('groups')
        .doc(groupId)
        .collection('entries')
        .where('timestamp', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .get();
    return entries.docs
        .where((entry) =>
            entry.data()['isDeleted'] != true &&
            entry.data()['isPayment'] != true)
        .fold<double>(
            0,
            (sum, entry) =>
                sum + ((entry.data()['amount'] as num?)?.toDouble() ?? 0));
  }

  Future<void> _addBudget() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final groupSnapshot = await FirebaseFirestore.instance
        .collection('groups')
        .where('userId', isEqualTo: uid)
        .get();
    final groups = groupSnapshot.docs
        .where((doc) => doc.data()['isArchived'] != true)
        .toList();
    if (groups.isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('বাজেট তৈরির আগে একটি গ্রুপ তৈরি করুন')));
      return;
    }
    final amountController = TextEditingController();
    var selectedGroupId = groups.first.id;
    await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setDialogState) => AlertDialog(
                  title: const Text('মাসিক বাজেট সেট করুন'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    DropdownButtonFormField<String>(
                      value: selectedGroupId,
                      decoration: const InputDecoration(labelText: 'গ্রুপ'),
                      items: groups
                          .map((group) => DropdownMenuItem(
                              value: group.id,
                              child: Text(
                                  group.data()['name'] as String? ?? 'নামহীন')))
                          .toList(),
                      onChanged: (value) {
                        if (value != null)
                          setDialogState(() => selectedGroupId = value);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                        controller: amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'মাসিক সীমা (৳)')),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('বাতিল')),
                    FilledButton(
                        onPressed: () async {
                          final limit =
                              double.tryParse(amountController.text.trim());
                          if (limit == null || !limit.isFinite || limit <= 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('সঠিক বাজেটের পরিমাণ লিখুন')));
                            return;
                          }
                          final group = groups
                              .firstWhere((item) => item.id == selectedGroupId);
                          try {
                            final write =
                                _budgets.doc('${_month}_$selectedGroupId').set({
                              'month': _month,
                              'groupId': selectedGroupId,
                              'groupName':
                                  group.data()['name'] as String? ?? 'গ্রুপ',
                              'limit': limit,
                              'updatedAt': FieldValue.serverTimestamp(),
                            });
                            _trackQueuedWrite(write, context,
                                errorMessage: 'বাজেট sync করা যায়নি');
                            if (dialogContext.mounted)
                              Navigator.pop(dialogContext);
                          } catch (e) {
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content:
                                          Text('বাজেট সেভ করা যায়নি: $e')));
                          }
                        },
                        child: const Text('সেভ')),
                  ],
                ))).whenComplete(amountController.dispose);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('মাসিক বাজেট'), actions: [
          IconButton(
              tooltip: 'বাজেট যোগ করুন',
              onPressed: _addBudget,
              icon: const Icon(Icons.add))
        ]),
        body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _budgets.where('month', isEqualTo: _month).snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return Center(
                  child: Text('বাজেট লোড করা যায়নি: ${snapshot.error}'));
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            if (snapshot.data!.docs.isEmpty)
              return const Center(
                  child: Text('এই মাসের জন্য এখনো বাজেট সেট করা হয়নি'));
            return ListView(
                padding: const EdgeInsets.all(16),
                children: snapshot.data!.docs.map((budget) {
                  final data = budget.data();
                  final limit = (data['limit'] as num?)?.toDouble() ?? 0;
                  final groupId = data['groupId'] as String? ?? '';
                  return FutureBuilder<double>(
                    future: _monthlySpend(groupId),
                    builder: (context, spendSnapshot) {
                      final spend = spendSnapshot.data ?? 0;
                      final progress = limit <= 0
                          ? 0.0
                          : (spend / limit).clamp(0.0, 1.0).toDouble();
                      return Card(
                          color: Colors.white,
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(children: [
                                      Expanded(
                                          child: Text(
                                              data['groupName'] as String? ??
                                                  'গ্রুপ',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium)),
                                      IconButton(
                                          tooltip: 'বাজেট মুছুন',
                                          onPressed: () async {
                                            final confirmed =
                                                await _confirmDelete(
                                              context,
                                              title: 'বাজেট মুছবেন?',
                                              message:
                                                  'এই বাজেটটি স্থায়ীভাবে মুছে যাবে।',
                                            );
                                            if (!confirmed || !context.mounted)
                                              return;
                                            try {
                                              final write =
                                                  budget.reference.delete();
                                              _trackQueuedWrite(write, context,
                                                  errorMessage:
                                                      'বাজেট মোছা sync করা যায়নি');
                                            } catch (error) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                      content: Text(
                                                          'বাজেট মোছা যায়নি: $error')),
                                                );
                                              }
                                            }
                                          },
                                          icon:
                                              const Icon(Icons.delete_outline))
                                    ]),
                                    const SizedBox(height: 8),
                                    LinearProgressIndicator(
                                        value: progress,
                                        color: spend > limit
                                            ? Colors.red
                                            : _themeController.seedColor,
                                        backgroundColor:
                                            const Color(0xFFFFEDD5)),
                                    const SizedBox(height: 8),
                                    Text(spendSnapshot.hasError
                                        ? 'খরচ লোড করা যায়নি'
                                        : 'খরচ ৳ ${spend.toStringAsFixed(2)} / ৳ ${limit.toStringAsFixed(2)}'),
                                    if (spend > limit)
                                      const Text('বাজেট সীমা ছাড়িয়েছে',
                                          style: TextStyle(
                                              color: Colors.red,
                                              fontWeight: FontWeight.w600)),
                                    if (spend >= limit * 0.8 && spend <= limit)
                                      const Text('বাজেটের ৮০% খরচ হয়েছে',
                                          style: TextStyle(
                                              color: Color(0xFFB45309))),
                                  ])));
                    },
                  );
                }).toList());
          },
        ),
      );
}

class SavingsGoalsPage extends StatefulWidget {
  const SavingsGoalsPage({super.key});

  @override
  State<SavingsGoalsPage> createState() => _SavingsGoalsPageState();
}

class _SavingsGoalsPageState extends State<SavingsGoalsPage> {
  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  CollectionReference<Map<String, dynamic>> get _goals =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('goals');

  Future<void> _addGoal() async {
    final nameController = TextEditingController();
    final targetController = TextEditingController();
    await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('সঞ্চয়ের লক্ষ্য তৈরি করুন'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: nameController,
                    decoration:
                        const InputDecoration(labelText: 'লক্ষ্যের নাম')),
                const SizedBox(height: 12),
                TextField(
                    controller: targetController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration:
                        const InputDecoration(labelText: 'লক্ষ্য পরিমাণ (৳)')),
              ]),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('বাতিল')),
                FilledButton(
                    onPressed: () async {
                      final name = nameController.text.trim();
                      final target =
                          double.tryParse(targetController.text.trim());
                      if (name.isEmpty ||
                          target == null ||
                          !target.isFinite ||
                          target <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content:
                                    Text('নাম ও সঠিক লক্ষ্য পরিমাণ লিখুন')));
                        return;
                      }
                      try {
                        final write = _goals.add({
                          'name': name,
                          'targetAmount': target,
                          'savedAmount': 0.0,
                          'targetDate': '',
                          'updatedAt': FieldValue.serverTimestamp()
                        });
                        _trackQueuedWrite(write, context,
                            errorMessage: 'সঞ্চয়ের লক্ষ্য sync করা যায়নি');
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      } catch (e) {
                        if (context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('লক্ষ্য সেভ করা যায়নি: $e')));
                      }
                    },
                    child: const Text('তৈরি করুন')),
              ],
            )).whenComplete(() {
      nameController.dispose();
      targetController.dispose();
    });
  }

  Future<void> _addSavings(DocumentReference<Map<String, dynamic>> ref) async {
    final controller = TextEditingController();
    await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('জমার পরিমাণ যোগ করুন'),
              content: TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'পরিমাণ (৳)')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('বাতিল')),
                FilledButton(
                    onPressed: () async {
                      final amount = double.tryParse(controller.text.trim());
                      if (amount == null || !amount.isFinite || amount <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('সঠিক জমার পরিমাণ লিখুন')));
                        return;
                      }
                      try {
                        final write = ref.update({
                          'savedAmount':
                              FieldValue.increment(_roundCurrency(amount)),
                          'updatedAt': FieldValue.serverTimestamp()
                        });
                        _trackQueuedWrite(write, context,
                            errorMessage: 'জমার তথ্য sync করা যায়নি');
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      } catch (e) {
                        if (context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('জমা যোগ করা যায়নি: $e')));
                      }
                    },
                    child: const Text('যোগ করুন')),
              ],
            )).whenComplete(controller.dispose);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('সঞ্চয়ের লক্ষ্য'), actions: [
          IconButton(
              tooltip: 'লক্ষ্য যোগ করুন',
              onPressed: _addGoal,
              icon: const Icon(Icons.add))
        ]),
        body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _goals.snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return Center(
                  child: Text('লক্ষ্য লোড করা যায়নি: ${snapshot.error}'));
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            if (snapshot.data!.docs.isEmpty)
              return const Center(child: Text('এখনো কোনো সঞ্চয়ের লক্ষ্য নেই'));
            return ListView(
                padding: const EdgeInsets.all(16),
                children: snapshot.data!.docs.map((goal) {
                  final data = goal.data();
                  final target =
                      (data['targetAmount'] as num?)?.toDouble() ?? 0;
                  final saved = (data['savedAmount'] as num?)?.toDouble() ?? 0;
                  final progress = target <= 0
                      ? 0.0
                      : (saved / target).clamp(0.0, 1.0).toDouble();
                  return Card(
                      color: Colors.white,
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    data['name'] as String? ??
                                        'সঞ্চয়ের লক্ষ্য',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                const SizedBox(height: 12),
                                LinearProgressIndicator(
                                    value: progress,
                                    color: const Color(0xFF16A34A),
                                    backgroundColor: const Color(0xFFDCFCE7)),
                                const SizedBox(height: 8),
                                Text(
                                    'জমা ৳ ${saved.toStringAsFixed(2)} / ৳ ${target.toStringAsFixed(2)}'),
                                Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      TextButton.icon(
                                          onPressed: () =>
                                              _addSavings(goal.reference),
                                          icon: const Icon(Icons.add),
                                          label: const Text('জমা যোগ করুন')),
                                      IconButton(
                                          tooltip: 'লক্ষ্য মুছুন',
                                          onPressed: () async {
                                            final confirmed =
                                                await _confirmDelete(
                                              context,
                                              title: 'সঞ্চয়ের লক্ষ্য মুছবেন?',
                                              message:
                                                  'এই লক্ষ্য ও এর সঞ্চয়ের তথ্য মুছে যাবে।',
                                            );
                                            if (!confirmed || !context.mounted)
                                              return;
                                            try {
                                              final write =
                                                  goal.reference.delete();
                                              _trackQueuedWrite(write, context,
                                                  errorMessage:
                                                      'লক্ষ্য মোছা sync করা যায়নি');
                                            } catch (error) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                      content: Text(
                                                          'লক্ষ্য মোছা যায়নি: $error')),
                                                );
                                              }
                                            }
                                          },
                                          icon:
                                              const Icon(Icons.delete_outline)),
                                    ]),
                              ])));
                }).toList());
          },
        ),
      );
}

class RecurringBillsPage extends StatefulWidget {
  const RecurringBillsPage({super.key});

  @override
  State<RecurringBillsPage> createState() => _RecurringBillsPageState();
}

class _RecurringBillsPageState extends State<RecurringBillsPage> {
  String get _uid => FirebaseAuth.instance.currentUser!.uid;
  CollectionReference<Map<String, dynamic>> get _recurring =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('recurring');
  bool isBusy = false;

  DateTime _nextDue(DateTime due, String interval) {
    if (interval == 'weekly') return due.add(const Duration(days: 7));
    final nextMonth = DateTime(due.year, due.month + 1, 1);
    final lastDay = DateTime(nextMonth.year, nextMonth.month + 1, 0).day;
    return DateTime(nextMonth.year, nextMonth.month,
        due.day.clamp(1, lastDay).toInt(), due.hour, due.minute);
  }

  Future<void> _addRecurring() async {
    final groupSnapshot = await FirebaseFirestore.instance
        .collection('groups')
        .where('userId', isEqualTo: _uid)
        .get();
    final groups = groupSnapshot.docs
        .where((doc) => doc.data()['isArchived'] != true)
        .toList();
    if (groups.isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('নিয়মিত বিল যোগ করার আগে একটি গ্রুপ তৈরি করুন')));
      return;
    }
    final titleController = TextEditingController();
    final amountController = TextEditingController();
    var groupId = groups.first.id;
    var dueDate = DateTime.now();
    var interval = 'monthly';
    var isPayment = true;
    await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setDialogState) => AlertDialog(
                  title: const Text('নিয়মিত বিল যোগ করুন'),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: titleController,
                        decoration:
                            const InputDecoration(labelText: 'বিলের নাম')),
                    const SizedBox(height: 10),
                    TextField(
                        controller: amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration:
                            const InputDecoration(labelText: 'পরিমাণ (৳)')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                        value: groupId,
                        decoration: const InputDecoration(labelText: 'গ্রুপ'),
                        items: groups
                            .map((group) => DropdownMenuItem(
                                value: group.id,
                                child: Text(group.data()['name'] as String? ??
                                    'গ্রুপ')))
                            .toList(),
                        onChanged: (value) {
                          if (value != null)
                            setDialogState(() => groupId = value);
                        }),
                    DropdownButtonFormField<bool>(
                        value: isPayment,
                        decoration: const InputDecoration(labelText: 'ধরন'),
                        items: const [
                          DropdownMenuItem(
                              value: true, child: Text('বিল পরিশোধ')),
                          DropdownMenuItem(
                              value: false, child: Text('নিয়মিত খরচ'))
                        ],
                        onChanged: (value) {
                          if (value != null)
                            setDialogState(() => isPayment = value);
                        }),
                    DropdownButtonFormField<String>(
                        value: interval,
                        decoration:
                            const InputDecoration(labelText: 'পুনরাবৃত্তি'),
                        items: const [
                          DropdownMenuItem(
                              value: 'monthly', child: Text('প্রতি মাসে')),
                          DropdownMenuItem(
                              value: 'weekly', child: Text('প্রতি সপ্তাহে'))
                        ],
                        onChanged: (value) {
                          if (value != null)
                            setDialogState(() => interval = value);
                        }),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                        onPressed: () async {
                          final date = await showDatePicker(
                              context: dialogContext,
                              initialDate: dueDate,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(2100));
                          if (date != null)
                            setDialogState(() => dueDate =
                                DateTime(date.year, date.month, date.day));
                        },
                        icon: const Icon(Icons.calendar_month),
                        label: Text(
                            'পরবর্তী তারিখ: ${DateFormat('dd MMM yyyy').format(dueDate)}')),
                  ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('বাতিল')),
                    FilledButton(
                        onPressed: () async {
                          final title = titleController.text.trim();
                          final amount =
                              double.tryParse(amountController.text.trim());
                          if (title.isEmpty ||
                              amount == null ||
                              !amount.isFinite ||
                              amount <= 0) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('বিলের নাম ও সঠিক পরিমাণ লিখুন')));
                            return;
                          }
                          final group =
                              groups.firstWhere((item) => item.id == groupId);
                          try {
                            final write = _recurring.add({
                              'title': title,
                              'amount': amount,
                              'isPayment': isPayment,
                              'groupId': groupId,
                              'groupName':
                                  group.data()['name'] as String? ?? 'গ্রুপ',
                              'dueDate': Timestamp.fromDate(dueDate),
                              'interval': interval,
                              'updatedAt': FieldValue.serverTimestamp(),
                            });
                            _trackQueuedWrite(write, context,
                                errorMessage: 'নিয়মিত বিল sync করা যায়নি');
                            if (dialogContext.mounted)
                              Navigator.pop(dialogContext);
                          } catch (e) {
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text('বিল সেভ করা যায়নি: $e')));
                          }
                        },
                        child: const Text('সেভ')),
                  ],
                ))).whenComplete(() {
      titleController.dispose();
      amountController.dispose();
    });
  }

  Future<void> _recordDueBill(
      DocumentReference<Map<String, dynamic>> ref) async {
    if (isBusy) return;
    setState(() => isBusy = true);
    try {
      final recurring = await ref.get(const GetOptions(source: Source.cache));
      if (!recurring.exists)
        throw StateError(
            'নিয়মিত বিলটি cache-এ নেই; online হয়ে আবার চেষ্টা করুন');
      final data = recurring.data()!;
      final due = (data['dueDate'] as Timestamp).toDate();
      if (due.isAfter(DateTime.now()))
        throw StateError('নির্ধারিত তারিখ এখনো আসেনি');
      final groupRef = FirebaseFirestore.instance
          .collection('groups')
          .doc(data['groupId'] as String);
      final group = await groupRef.get(const GetOptions(source: Source.cache));
      if (!group.exists || group.data()?['userId'] != _uid)
        throw StateError('এই group cache-এ নেই বা লেখার অনুমতি নেই');
      final amount = _roundCurrency((data['amount'] as num).toDouble());
      final isPayment = data['isPayment'] as bool;
      final entryRef = groupRef.collection('entries').doc();
      final batch = FirebaseFirestore.instance.batch();
      batch.set(entryRef, {
        'title': data['title'],
        'amount': amount,
        'isPayment': isPayment,
        'category': data['category'] ?? 'অন্যান্য',
        'time': DateFormat('dd-MM-yyyy hh:mm a').format(due),
        'timestamp': Timestamp.fromDate(due),
      });
      batch.update(groupRef, {
        'total': FieldValue.increment(isPayment ? -amount : amount),
      });
      batch.update(ref, {
        'dueDate':
            Timestamp.fromDate(_nextDue(due, data['interval'] as String)),
        'updatedAt': FieldValue.serverTimestamp()
      });
      final write = batch.commit();
      _trackQueuedWrite(write, context,
          errorMessage: 'নিয়মিত বিল sync করা যায়নি');
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('বিলটি হিসাবের এন্ট্রি হিসেবে যোগ হয়েছে')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('বিল যোগ করা যায়নি: $e')));
    } finally {
      if (mounted) setState(() => isBusy = false);
    }
  }

  Future<void> _deleteReminder(
      DocumentReference<Map<String, dynamic>> ref) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('রিমাইন্ডার মুছবেন?'),
              content: const Text(
                  'এটি শুধু নিয়মিত বিলের রিমাইন্ডার মুছবে; আগের expense entry থাকবে।'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('বাতিল')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('মুছুন'))
              ],
            ));
    if (confirmed != true) return;
    try {
      final write = ref.delete();
      _trackQueuedWrite(write, context,
          errorMessage: 'রিমাইন্ডার মোছা sync করা যায়নি');
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('রিমাইন্ডার মুছতে সমস্যা হয়েছে: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('নিয়মিত বিল ও রিমাইন্ডার'), actions: [
          IconButton(
              tooltip: 'বিল যোগ করুন',
              onPressed: _addRecurring,
              icon: const Icon(Icons.add))
        ]),
        body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _recurring.snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return Center(
                  child: Text('বিল লোড করা যায়নি: ${snapshot.error}'));
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            if (snapshot.data!.docs.isEmpty)
              return const Center(child: Text('এখনো কোনো নিয়মিত বিল নেই'));
            return ListView(
                padding: const EdgeInsets.all(12),
                children: snapshot.data!.docs.map((bill) {
                  final data = bill.data();
                  final due = (data['dueDate'] as Timestamp).toDate();
                  final isDue = !due.isAfter(DateTime.now());
                  return Card(
                      color: Colors.white,
                      child: ListTile(
                        leading: Icon(
                            data['isPayment'] == true
                                ? Icons.event_available
                                : Icons.event_repeat,
                            color: const Color(0xFF7C3AED)),
                        title: Text(data['title'] as String? ?? 'বিল'),
                        subtitle: Text(
                            '${data['groupName'] ?? 'গ্রুপ'} • ৳ ${(data['amount'] as num).toStringAsFixed(2)}\n${isDue ? 'এখন পরিশোধের সময়' : 'পরবর্তী তারিখ: ${DateFormat('dd MMM yyyy').format(due)}'}'),
                        isThreeLine: true,
                        trailing: PopupMenuButton<String>(
                          tooltip: 'বিলের কাজ',
                          onSelected: (action) {
                            if (action == 'record')
                              _recordDueBill(bill.reference);
                            if (action == 'delete')
                              _deleteReminder(bill.reference);
                          },
                          itemBuilder: (context) => [
                            if (isDue)
                              const PopupMenuItem(
                                  value: 'record',
                                  child: Text('হিসাবে যোগ করুন')),
                            const PopupMenuItem(
                                value: 'delete',
                                child: Text('রিমাইন্ডার মুছুন')),
                          ],
                        ),
                      ));
                }).toList());
          },
        ),
      );
}

class BackupRestorePage extends StatefulWidget {
  const BackupRestorePage({super.key});

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends State<BackupRestorePage> {
  bool isBusy = false;

  void _message(String value) {
    if (mounted)
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));
  }

  Future<Map<String, dynamic>> _collectBackup() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('লগইন প্রয়োজন');
    final groupsCollection = FirebaseFirestore.instance.collection('groups');
    final groupResults = await Future.wait([
      groupsCollection.where('userId', isEqualTo: user.uid).get(),
      groupsCollection.where('members', arrayContains: user.uid).get(),
    ]);
    final groupById = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{
      for (final doc in groupResults[0].docs) doc.id: doc,
      for (final doc in groupResults[1].docs) doc.id: doc,
    };
    final result = <Map<String, dynamic>>[];
    for (final group
        in groupById.values.where((doc) => doc.data()['isArchived'] != true)) {
      final entries = await group.reference.collection('entries').get();
      result.add({
        'group': group.data(),
        'entries': entries.docs.map((doc) {
          final data = doc.data();
          for (final key in [
            'timestamp',
            'updatedAt',
            'deletedAt',
            'receiptDate'
          ]) {
            final value = data[key];
            if (value is Timestamp)
              data[key] = value.toDate().toIso8601String();
          }
          return data;
        }).toList(),
      });
    }
    return {
      'format': 'expense_app_backup',
      'version': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'groups': result
    };
  }

  Future<void> _shareTemporaryFile(
      String contents, String fileName, String mimeType) async {
    await SharePlus.instance.share(ShareParams(
      title: fileName,
      files: [XFile.fromData(utf8.encode(contents), mimeType: mimeType)],
      fileNameOverrides: [fileName],
    ));
  }

  Future<void> _exportBackup() async {
    if (isBusy) return;
    setState(() => isBusy = true);
    try {
      final backup = await _collectBackup();
      final stamp = DateFormat('yyyyMMdd-HHmm').format(DateTime.now());
      await _shareTemporaryFile(JsonEncoder.withIndent('  ').convert(backup),
          'expense-backup-$stamp.json', 'application/json');
      _message('Backup তৈরি হয়েছে। নিরাপদ জায়গায় ফাইলটি সংরক্ষণ করুন।');
    } catch (e) {
      _message('Backup তৈরি করা যায়নি: $e');
    } finally {
      if (mounted) setState(() => isBusy = false);
    }
  }

  Future<void> _restoreBackup() async {
    if (isBusy) return;
    try {
      const jsonFiles =
          XTypeGroup(label: 'Expense App JSON backup', extensions: ['json']);
      final file = await openFile(acceptedTypeGroups: [jsonFiles]);
      if (file == null) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map ||
          decoded['format'] != 'expense_app_backup' ||
          decoded['version'] != 1 ||
          decoded['groups'] is! List) {
        throw const FormatException('এই backup ফাইলটি সঠিক নয়');
      }
      final groups = (decoded['groups'] as List).whereType<Map>().toList();
      final entryCount = groups.fold<int>(
          0,
          (total, group) =>
              total +
              ((group['entries'] is List)
                  ? (group['entries'] as List).length
                  : 0));
      if (groups.isEmpty)
        throw const FormatException('Backup-এ কোনো group নেই');
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                title: const Text('Backup Restore করবেন?'),
                content: Text(
                    '${groups.length}টি group এবং $entryCountটি entry নতুন কপি হিসেবে যোগ হবে। বর্তমান data মুছবে বা overwrite হবে না।'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('বাতিল')),
                  FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Restore'))
                ],
              ));
      if (confirmed != true) return;
      setState(() => isBusy = true);
      _writeRestoredGroups(groups);
      _message(
          'Backup ডিভাইসে restore হয়েছে; ইন্টারনেট এলে Firebase-এ sync হবে।');
    } catch (e) {
      _message('Restore করা যায়নি: $e');
    } finally {
      if (mounted) setState(() => isBusy = false);
    }
  }

  void _writeRestoredGroups(List<Map> groups) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('লগইন প্রয়োজন');
    final collection = FirebaseFirestore.instance.collection('groups');
    final preparedGroups = <Map<String, dynamic>>[];
    for (final source in groups) {
      final sourceGroup = source['group'];
      if (sourceGroup is! Map || source['entries'] is! List)
        throw const FormatException('Backup group-এর গঠন সঠিক নয়');
      final name = sourceGroup['name'];
      if (name is! String || name.trim().isEmpty)
        throw const FormatException('Backup-এ group-এর নাম নেই');
      final rawEntries = source['entries'] as List;
      if (rawEntries.any((entry) => entry is! Map))
        throw const FormatException('Backup-এ ভুল entry পাওয়া গেছে');
      var total = 0.0;
      final preparedEntries = <Map<String, dynamic>>[];
      for (final item in rawEntries.cast<Map>()) {
        final title = item['title'];
        final amount = item['amount'];
        final isPayment = item['isPayment'];
        if (title is! String ||
            amount is! num ||
            !amount.toDouble().isFinite ||
            amount <= 0 ||
            isPayment is! bool) {
          throw const FormatException('Backup-এ ভুল entry পাওয়া গেছে');
        }
        final deleted = item['isDeleted'] == true;
        if (!deleted)
          total += isPayment ? -amount.toDouble() : amount.toDouble();
        final rawTime = item['timestamp'];
        final timestamp = rawTime is String ? DateTime.tryParse(rawTime) : null;
        final rawReceiptDate = item['receiptDate'];
        final receiptDate =
            rawReceiptDate is String ? DateTime.tryParse(rawReceiptDate) : null;
        preparedEntries.add({
          'title': title,
          'amount': amount.toDouble(),
          'isPayment': isPayment,
          if (item['category'] is String) 'category': item['category'],
          if (item['merchant'] is String) 'merchant': item['merchant'],
          'time': item['time'] is String ? item['time'] : '',
          'timestamp': timestamp == null
              ? FieldValue.serverTimestamp()
              : Timestamp.fromDate(timestamp),
          if (receiptDate != null)
            'receiptDate': Timestamp.fromDate(receiptDate),
          if (deleted) 'isDeleted': true,
          if (deleted) 'deletedAt': FieldValue.serverTimestamp(),
        });
      }
      preparedGroups.add({
        'ref': collection.doc(),
        'name': name.trim(),
        'total': total,
        'entries': preparedEntries
      });
    }
    var batch = FirebaseFirestore.instance.batch();
    var writes = 0;
    void commitIfFull() {
      if (writes >= 400) {
        _trackQueuedWrite(batch.commit(), context,
            errorMessage: 'Restore sync করা যায়নি');
        batch = FirebaseFirestore.instance.batch();
        writes = 0;
      }
    }

    for (final item in preparedGroups) {
      final groupRef = item['ref'] as DocumentReference<Map<String, dynamic>>;
      batch.set(groupRef, {
        'name': item['name'],
        'total': item['total'],
        'userId': user.uid,
        'members': [user.uid],
        'memberPermissions': {
          user.uid: {
            'shortName': user.displayName?.trim().isNotEmpty == true
                ? user.displayName!.trim().split(' ').first
                : 'মালিক',
            'canAdd': true,
            'canDelete': true,
          }
        }
      });
      writes++;
      commitIfFull();
      for (final entry in item['entries'] as List<Map<String, dynamic>>) {
        batch.set(groupRef.collection('entries').doc(), entry);
        writes++;
        commitIfFull();
      }
    }
    if (writes > 0) {
      _trackQueuedWrite(batch.commit(), context,
          errorMessage: 'Restore sync করা যায়নি');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Backup ও Restore')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
                'আপনার group ও entry-র JSON কপি তৈরি করুন। Restore করলে নতুন group যোগ হবে; বর্তমান data overwrite হবে না।'),
            const SizedBox(height: 20),
            FilledButton.icon(
                onPressed: isBusy ? null : _exportBackup,
                icon: const Icon(Icons.backup),
                label: const Text('Backup তৈরি ও শেয়ার করুন')),
            const SizedBox(height: 12),
            OutlinedButton.icon(
                onPressed: isBusy ? null : _restoreBackup,
                icon: const Icon(Icons.restore),
                label: const Text('JSON Backup Restore করুন')),
            if (isBusy)
              const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator())),
          ],
        ),
      );
}

enum _ReportMode { monthly, yearly, custom }

class MonthlyReportPage extends StatefulWidget {
  const MonthlyReportPage({super.key});

  @override
  State<MonthlyReportPage> createState() => _MonthlyReportPageState();
}

class _MonthlyReportPageState extends State<MonthlyReportPage> {
  _ReportMode _mode = _ReportMode.monthly;
  DateTime _selectedDate = DateTime.now();
  DateTimeRange? _customRange;
  late Future<Map<String, dynamic>> _reportFuture;

  @override
  void initState() {
    super.initState();
    _reportFuture = _loadReport();
  }

  DateTimeRange _dateBounds() {
    if (_mode == _ReportMode.yearly) {
      return DateTimeRange(
        start: DateTime(_selectedDate.year),
        end: DateTime(_selectedDate.year + 1),
      );
    }
    if (_mode == _ReportMode.custom && _customRange != null) {
      final start = _customRange!.start;
      final lastDay = _customRange!.end;
      return DateTimeRange(
        start: DateTime(start.year, start.month, start.day),
        end: DateTime(lastDay.year, lastDay.month, lastDay.day + 1),
      );
    }
    return DateTimeRange(
      start: DateTime(_selectedDate.year, _selectedDate.month),
      end: DateTime(_selectedDate.year, _selectedDate.month + 1),
    );
  }

  String _periodLabel() {
    if (_mode == _ReportMode.yearly) return '${_selectedDate.year}';
    if (_mode == _ReportMode.custom && _customRange != null) {
      final format = DateFormat('dd MMM yyyy');
      return '${format.format(_customRange!.start)} – ${format.format(_customRange!.end)}';
    }
    return DateFormat('MMMM yyyy').format(_dateBounds().start);
  }

  void _reloadReport() {
    _reportFuture = _loadReport();
  }

  void _setMode(_ReportMode mode) {
    setState(() {
      _mode = mode;
      if (mode == _ReportMode.custom && _customRange == null) {
        final today = DateTime.now();
        _customRange = DateTimeRange(
          start: DateTime(today.year, today.month, today.day - 6),
          end: DateTime(today.year, today.month, today.day),
        );
      }
      _reloadReport();
    });
  }

  void _stepPeriod(int amount) {
    setState(() {
      _selectedDate = _mode == _ReportMode.yearly
          ? DateTime(_selectedDate.year + amount)
          : DateTime(_selectedDate.year, _selectedDate.month + amount);
      _reloadReport();
    });
  }

  void _setRecentDays(int count) {
    final today = DateTime.now();
    final end = DateTime(today.year, today.month, today.day);
    setState(() {
      _mode = _ReportMode.custom;
      _customRange = DateTimeRange(
        start: end.subtract(Duration(days: count - 1)),
        end: end,
      );
      _reloadReport();
    });
  }

  void _setThisYear() {
    setState(() {
      _mode = _ReportMode.yearly;
      _selectedDate = DateTime.now();
      _reloadReport();
    });
  }

  Future<void> _chooseDateRange() async {
    final today = DateTime.now();
    final initial = _customRange ??
        DateTimeRange(
          start: DateTime(today.year, today.month, today.day - 6),
          end: DateTime(today.year, today.month, today.day),
        );
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: initial,
      helpText: 'রিপোর্টের সময়সীমা বাছুন',
      saveText: 'প্রয়োগ করুন',
    );
    if (selected == null || !mounted) return;
    setState(() {
      _customRange = selected;
      _mode = _ReportMode.custom;
      _reloadReport();
    });
  }

  Future<void> _exportPdf(
      BuildContext context, Map<String, dynamic> data) async {
    try {
      final font = await PdfGoogleFonts.notoSansBengaliRegular();
      final boldFont = await PdfGoogleFonts.notoSansBengaliBold();
      final pdf =
          pw.Document(theme: pw.ThemeData.withFont(base: font, bold: boldFont));
      final byGroup = data['byGroup'] as Map<String, double>;
      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          pw.Text('খরচের রিপোর্ট',
              style: pw.TextStyle(font: boldFont, fontSize: 20)),
          pw.SizedBox(height: 8),
          pw.Text(data['periodLabel'] as String,
              style: pw.TextStyle(font: font, fontSize: 12)),
          pw.SizedBox(height: 18),
          pw.Text(
              'মোট খরচ: ৳ ${(data['expenses'] as double).toStringAsFixed(2)}',
              style: pw.TextStyle(font: boldFont, fontSize: 14)),
          pw.Text(
              'মোট পরিশোধ: ৳ ${(data['payments'] as double).toStringAsFixed(2)}',
              style: pw.TextStyle(font: font, fontSize: 12)),
          pw.SizedBox(height: 16),
          pw.Text('গ্রুপ অনুযায়ী খরচ',
              style: pw.TextStyle(font: boldFont, fontSize: 14)),
          pw.SizedBox(height: 8),
          ...byGroup.entries.map((entry) => pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 4),
                child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(
                          child: pw.Text(entry.key,
                              style: pw.TextStyle(font: font))),
                      pw.Text('৳ ${entry.value.toStringAsFixed(2)}',
                          style: pw.TextStyle(font: font)),
                    ]),
              )),
        ],
      ));
      await Printing.sharePdf(
          bytes: await pdf.save(),
          filename: 'expense-report-${data['fileLabel']}.pdf');
    } catch (e) {
      if (context.mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('PDF তৈরি করা যায়নি: $e')));
    }
  }

  Future<Map<String, dynamic>> _loadReport() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('লগইন প্রয়োজন');
    final bounds = _dateBounds();
    final start = bounds.start;
    final end = bounds.end;
    final groupsCollection = FirebaseFirestore.instance.collection('groups');
    final ownedGroups =
        await groupsCollection.where('userId', isEqualTo: user.uid).get();
    final sharedGroups =
        await groupsCollection.where('members', arrayContains: user.uid).get();
    final groupsById = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{
      for (final group in ownedGroups.docs) group.id: group,
      for (final group in sharedGroups.docs) group.id: group,
    };
    var expenses = 0.0;
    var payments = 0.0;
    final byGroup = <String, double>{};
    final rows = <Map<String, dynamic>>[];
    for (final group in groupsById.values) {
      final entries = await group.reference
          .collection('entries')
          .where('timestamp', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
          .where('timestamp', isLessThan: Timestamp.fromDate(end))
          .get();
      var groupExpenses = 0.0;
      for (final entry in entries.docs) {
        final data = entry.data();
        if (data['isDeleted'] == true) continue;
        final amount = (data['amount'] as num?)?.toDouble() ?? 0;
        rows.add({
          'date': data['timestamp'] is Timestamp
              ? DateFormat('yyyy-MM-dd')
                  .format((data['timestamp'] as Timestamp).toDate())
              : data['time'] ?? '',
          'group': group.data()['name'] ?? '',
          'title': data['title'] ?? '',
          'type': data['isPayment'] == true ? 'পরিশোধ' : 'খরচ',
          'amount': amount,
        });
        if (data['isPayment'] == true) {
          payments += amount;
        } else {
          expenses += amount;
          groupExpenses += amount;
        }
      }
      if (groupExpenses > 0)
        byGroup[group.data()['name'] as String? ?? 'অন্যান্য'] = groupExpenses;
    }
    return {
      'expenses': expenses,
      'payments': payments,
      'byGroup': byGroup,
      'rows': rows,
      'start': start,
      'periodLabel': _periodLabel(),
      'fileLabel': DateFormat('yyyyMMdd').format(start),
    };
  }

  Future<void> _exportCsv(
      BuildContext context, Map<String, dynamic> data) async {
    try {
      String cell(Object? value) =>
          '"${value.toString().replaceAll('"', '""')}"';
      final rows = data['rows'] as List<Map<String, dynamic>>;
      final csv = <String>[
        ['তারিখ', 'গ্রুপ', 'বিবরণ', 'ধরন', 'পরিমাণ'].map(cell).join(','),
        ...rows.map((row) => [
              row['date'],
              row['group'],
              row['title'],
              row['type'],
              row['amount']
            ].map(cell).join(',')),
      ].join('\r\n');
      final period = data['fileLabel'] as String;
      await SharePlus.instance.share(ShareParams(
        title: 'expense-report-$period.csv',
        files: [
          XFile.fromData(utf8.encode('\uFEFF$csv'), mimeType: 'text/csv')
        ],
        fileNameOverrides: ['expense-report-$period.csv'],
      ));
    } catch (e) {
      if (context.mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('CSV তৈরি করা যায়নি: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('রিপোর্ট'),
        actions: [
          IconButton(
              tooltip: 'CSV শেয়ার করুন',
              icon: const Icon(Icons.table_view),
              onPressed: () async {
                try {
                  final data = await _reportFuture;
                  if (context.mounted) await _exportCsv(context, data);
                } catch (e) {
                  if (context.mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('রিপোর্ট লোড করা যায়নি: $e')));
                }
              }),
          IconButton(
              tooltip: 'PDF শেয়ার করুন',
              icon: const Icon(Icons.picture_as_pdf),
              onPressed: () async {
                try {
                  final data = await _reportFuture;
                  if (context.mounted) await _exportPdf(context, data);
                } catch (e) {
                  if (context.mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('রিপোর্ট লোড করা যায়নি: $e')));
                }
              }),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Column(children: [
            SegmentedButton<_ReportMode>(
              segments: const [
                ButtonSegment(value: _ReportMode.monthly, label: Text('মাসিক')),
                ButtonSegment(
                    value: _ReportMode.yearly, label: Text('বার্ষিক')),
                ButtonSegment(value: _ReportMode.custom, label: Text('তারিখ')),
              ],
              selected: {_mode},
              onSelectionChanged: (selection) => _setMode(selection.first),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                ActionChip(
                    label: const Text('শেষ ৭ দিন'),
                    onPressed: () => _setRecentDays(7)),
                const SizedBox(width: 7),
                ActionChip(
                    label: const Text('শেষ ৩০ দিন'),
                    onPressed: () => _setRecentDays(30)),
                const SizedBox(width: 7),
                ActionChip(
                    label: const Text('শেষ ৯০ দিন'),
                    onPressed: () => _setRecentDays(90)),
                const SizedBox(width: 7),
                ActionChip(
                    label: const Text('এই বছর'), onPressed: _setThisYear),
                const SizedBox(width: 7),
                ActionChip(
                    label: const Text('তারিখ বাছুন'),
                    onPressed: _chooseDateRange),
              ]),
            ),
            const SizedBox(height: 8),
            if (_mode == _ReportMode.custom)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _chooseDateRange,
                  icon: const Icon(Icons.date_range_rounded),
                  label: Text(_periodLabel()),
                ),
              )
            else
              Row(children: [
                IconButton(
                  tooltip: 'আগের সময়',
                  onPressed: () => _stepPeriod(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Center(
                    child: Text(_periodLabel(),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                IconButton(
                  tooltip: 'পরের সময়',
                  onPressed: () => _stepPeriod(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ]),
          ]),
        ),
        Expanded(
            child: FutureBuilder<Map<String, dynamic>>(
          future: _reportFuture,
          builder: (context, snapshot) {
            if (snapshot.hasError)
              return Center(
                  child: Text('রিপোর্ট তৈরি করা যায়নি: ${snapshot.error}'));
            if (!snapshot.hasData)
              return const Center(child: CircularProgressIndicator());
            final data = snapshot.data!;
            final expenses = data['expenses'] as double;
            final payments = data['payments'] as double;
            final groups = data['byGroup'] as Map<String, double>;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(data['periodLabel'] as String,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                _ReportCard(
                    label: 'মোট খরচ',
                    amount: expenses,
                    color: _themeController.seedColor),
                _ReportCard(
                    label: 'মোট পরিশোধ',
                    amount: payments,
                    color: const Color(0xFF16A34A)),
                const SizedBox(height: 12),
                Text('গ্রুপ অনুযায়ী খরচ',
                    style: Theme.of(context).textTheme.titleMedium),
                if (groups.isEmpty)
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text('এই সময়ে কোনো খরচের এন্ট্রি নেই')),
                ...groups.entries.map((entry) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.key),
                      subtitle: LinearProgressIndicator(
                          value: expenses == 0
                              ? 0
                              : (entry.value / expenses)
                                  .clamp(0.0, 1.0)
                                  .toDouble(),
                          color: _themeController.seedColor,
                          backgroundColor: const Color(0xFFFFEDD5)),
                      trailing: Text('৳ ${entry.value.toStringAsFixed(2)}'),
                    )),
              ],
            );
          },
        )),
      ]),
    );
  }
}

class _ReportCard extends StatelessWidget {
  final String label;
  final double amount;
  final Color color;
  const _ReportCard(
      {required this.label, required this.amount, required this.color});

  @override
  Widget build(BuildContext context) => Card(
        color: Colors.white,
        child: ListTile(
          title: Text(label),
          trailing: Text('৳ ${amount.toStringAsFixed(2)}',
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.bold, color: color)),
        ),
      );
}

class GroupDetailPage extends StatefulWidget {
  final String groupId;
  final String groupName;
  GroupDetailPage({required this.groupId, required this.groupName});

  @override
  _GroupDetailPageState createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends State<GroupDetailPage> {
  final _title = TextEditingController();
  final _amt = TextEditingController();
  final _merchant = TextEditingController();
  stt.SpeechToText _speech = stt.SpeechToText();
  Set<String> selectedEntries = {};
  bool isSelectionMode = false;
  bool isWriting = false;
  bool isListening = false;
  bool _voiceStarting = false;
  bool _speechInitialized = false;
  bool _holdToTalk = false;
  bool _stopVoiceWhenReady = false;
  bool isScanningReceipt = false;
  String _selectedCategory = 'অন্যান্য';
  DateTime? _receiptDate;
  List<String> lastDeletedEntryIds = [];
  Timer? _deleteUndoTimer;
  bool _currentUserCanAdd = true;
  bool _currentUserCanDelete = true;
  bool _currentUserOwnsGroup = true;

  bool _isGroupOwner(Map<String, dynamic> group) =>
      group['userId'] == FirebaseAuth.instance.currentUser?.uid;

  Map<String, dynamic> _permissionsFor(Map<String, dynamic> group, String uid) {
    final raw = group['memberPermissions'];
    if (raw is Map && raw[uid] is Map) {
      return Map<String, dynamic>.from(raw[uid] as Map);
    }
    return const {};
  }

  bool _canAddToGroup(Map<String, dynamic> group) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid != null &&
        (_isGroupOwner(group) || _permissionsFor(group, uid)['canAdd'] == true);
  }

  bool _canDeleteFromGroup(Map<String, dynamic> group) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid != null &&
        (_isGroupOwner(group) ||
            _permissionsFor(group, uid)['canDelete'] == true);
  }

  String _memberShortName(Map<String, dynamic> group, String? uid) {
    if (uid == null || uid.isEmpty) return '';
    final name = _permissionsFor(group, uid)['shortName'];
    return name is String ? name.trim() : '';
  }

  @override
  void dispose() {
    _deleteUndoTimer?.cancel();
    _title.dispose();
    _amt.dispose();
    _merchant.dispose();
    _speech.stop();
    super.dispose();
  }

  String _normalizeBengaliDigits(String input) {
    var result = input;
    for (var digit = 0; digit <= 9; digit++) {
      result = result.replaceAll(String.fromCharCode(0x09E6 + digit), '$digit');
    }
    return result;
  }

  Future<void> _scanReceipt() async {
    if (isScanningReceipt) return;
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 88,
      );
      if (image == null) return;
      setState(() => isScanningReceipt = true);
      final recognizedText = await TesseractOcr.extractText(
        image.path,
        config: const OCRConfig(
          language: 'eng+ben',
          engine: OCREngine.tesseract,
          options: {TesseractConfig.preserveInterwordSpaces: '1'},
        ),
      );
      final text = _normalizeBengaliDigits(recognizedText);
      if (text.trim().isEmpty) {
        throw StateError(
            'রসিদ থেকে লেখা পড়া যায়নি; আরেকটি পরিষ্কার ছবি তুলুন');
      }
      final amount = _extractReceiptAmount(text);
      final merchant = _extractMerchant(text);
      final receiptDate = _extractReceiptDate(text);
      final category = _suggestReceiptCategory(text);
      if (!mounted) return;
      setState(() {
        _merchant.text = merchant;
        if (_title.text.trim().isEmpty) {
          _title.text = merchant.isNotEmpty ? merchant : 'রসিদ থেকে খরচ';
        }
        if (amount != null)
          _amt.text =
              amount.toStringAsFixed(2).replaceFirst(RegExp(r'\.00$'), '');
        _selectedCategory = category;
        _receiptDate = receiptDate;
      });
      final found = <String>[
        if (amount != null) 'পরিমাণ',
        if (merchant.isNotEmpty) 'দোকান',
        if (receiptDate != null) 'তারিখ',
      ];
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(found.isEmpty
            ? 'রসিদের লেখা পাওয়া গেছে—তথ্যগুলো হাতে পূরণ করুন'
            : 'রসিদ পড়া হয়েছে: ${found.join(', ')} শনাক্ত'),
      ));
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('রসিদ পড়া যায়নি: $error')));
      }
    } finally {
      if (mounted) setState(() => isScanningReceipt = false);
    }
  }

  double? _extractReceiptAmount(String text) {
    final amountPattern = RegExp(r'\d[\d,]*(?:\.\d{1,2})?');
    final totalWords = RegExp(
        r'grand\s*total|net\s*payable|amount\s*due|total|payable|সর্বমোট|মোট|দেয়',
        caseSensitive: false);
    final skipWords = RegExp(
        r'invoice|receipt\s*(?:no|number)|phone|mobile|vat|tax\s*id|date|time',
        caseSensitive: false);
    final candidates = <({double value, int rank})>[];
    for (final line in text.split(RegExp(r'[\r\n]+'))) {
      if (RegExp(r'\d{1,2}[/-]\d{1,2}[/-]\d{2,4}|\d{4}[/-]\d{1,2}[/-]\d{1,2}')
              .hasMatch(line) ||
          skipWords.hasMatch(line)) {
        continue;
      }
      final rank = totalWords.hasMatch(line)
          ? 3
          : RegExp(r'৳|\b(?:bdt|tk|taka)\b', caseSensitive: false)
                  .hasMatch(line)
              ? 2
              : 1;
      for (final match in amountPattern.allMatches(line)) {
        final value = double.tryParse(match.group(0)!.replaceAll(',', ''));
        if (value != null && value > 0 && value <= 100000000) {
          candidates.add((value: value, rank: rank));
        }
      }
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => a.rank != b.rank
        ? b.rank.compareTo(a.rank)
        : b.value.compareTo(a.value));
    return candidates.first.value;
  }

  String _extractMerchant(String text) {
    final ignored = RegExp(
        r'receipt|invoice|tax|vat|phone|mobile|date|time|cashier|customer|রসিদ|তারিখ|মোবাইল',
        caseSensitive: false);
    for (final rawLine in text.split(RegExp(r'[\r\n]+')).take(12)) {
      final line = rawLine.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (line.length < 2 || ignored.hasMatch(line)) continue;
      if (!RegExp(r'[A-Za-z\u0980-\u09FF]').hasMatch(line)) continue;
      if (RegExp(r'^\d').hasMatch(line)) continue;
      return line.length > 60 ? line.substring(0, 60) : line;
    }
    return '';
  }

  DateTime? _extractReceiptDate(String text) {
    final numeric = RegExp(r'\b(\d{4})[./-](\d{1,2})[./-](\d{1,2})\b');
    final dayFirst = RegExp(r'\b(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})\b');
    final monthNames = {
      'jan': 1,
      'january': 1,
      'feb': 2,
      'february': 2,
      'mar': 3,
      'march': 3,
      'apr': 4,
      'april': 4,
      'may': 5,
      'jun': 6,
      'june': 6,
      'jul': 7,
      'july': 7,
      'aug': 8,
      'august': 8,
      'sep': 9,
      'sept': 9,
      'september': 9,
      'oct': 10,
      'october': 10,
      'nov': 11,
      'november': 11,
      'dec': 12,
      'december': 12,
    };
    DateTime? validDate(int year, int month, int day) {
      if (year < 100) year += 2000;
      if (year < 2000 ||
          year > 2100 ||
          month < 1 ||
          month > 12 ||
          day < 1 ||
          day > 31) return null;
      final date = DateTime(year, month, day);
      return date.year == year && date.month == month && date.day == day
          ? date
          : null;
    }

    for (final line in text.split(RegExp(r'[\r\n]+'))) {
      final ymd = numeric.firstMatch(line);
      if (ymd != null) {
        final date = validDate(int.parse(ymd.group(1)!),
            int.parse(ymd.group(2)!), int.parse(ymd.group(3)!));
        if (date != null) return date;
      }
      final dmy = dayFirst.firstMatch(line);
      if (dmy != null) {
        final date = validDate(int.parse(dmy.group(3)!),
            int.parse(dmy.group(2)!), int.parse(dmy.group(1)!));
        if (date != null) return date;
      }
      final named =
          RegExp(r'\b(\d{1,2})\s+([a-zA-Z]+)\s+(\d{4})\b').firstMatch(line);
      if (named != null) {
        final month = monthNames[named.group(2)!.toLowerCase()];
        if (month != null) {
          final date = validDate(
              int.parse(named.group(3)!), month, int.parse(named.group(1)!));
          if (date != null) return date;
        }
      }
    }
    return null;
  }

  String _suggestReceiptCategory(String text) {
    final value = text.toLowerCase();
    if (RegExp(r'grocery|supermarket|মুদি|বাজার|bazar').hasMatch(value))
      return 'মুদি ও বাজার';
    if (RegExp(r'restaurant|food|cafe|খাবার|রেস্টুরেন্ট').hasMatch(value))
      return 'খাবার';
    if (RegExp(r'bus|transport|uber|taxi|fuel|petrol|রিকশা|বাস|যাতায়াত')
        .hasMatch(value)) return 'যাতায়াত';
    if (RegExp(r'pharmacy|medicine|hospital|clinic|ঔষধ|ফার্মেসি|হাসপাতাল')
        .hasMatch(value)) return 'স্বাস্থ্য';
    if (RegExp(
            r'electric|water|internet|utility|বিদ্যুৎ|পানি|ইন্টারনেট|গ্যাস বিল')
        .hasMatch(value)) return 'বিল';
    if (RegExp(r'rent|furniture|hardware|বাসা ভাড়া|বাড়ি ভাড়া')
        .hasMatch(value)) return 'বাড়ি';
    if (RegExp(r'shop|mall|clothing|fashion|shopping|পোশাক|শপিং')
        .hasMatch(value)) return 'শপিং';
    return 'অন্যান্য';
  }

  Future<void> _chooseReceiptDate() async {
    final initial = _receiptDate ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'রসিদের তারিখ বাছুন',
    );
    if (selected != null && mounted) setState(() => _receiptDate = selected);
  }

  void _addOrUpdateEntry(
      {String? entryId,
      bool? oldType,
      double? oldAmount,
      required bool isBill}) async {
    final parsedAmount = double.tryParse(_amt.text.trim().replaceAll(',', '.'));
    final title = _title.text.trim();
    if (title.isEmpty ||
        parsedAmount == null ||
        !parsedAmount.isFinite ||
        parsedAmount <= 0 ||
        isWriting) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('বিবরণ দিন এবং সঠিক ধনাত্মক পরিমাণ লিখুন')));
      return;
    }
    final amount = _roundCurrency(parsedAmount);
    if (amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('টাকার পরিমাণ অন্তত ০.০১ হতে হবে')));
      return;
    }
    setState(() => isWriting = true);
    final groupRef =
        FirebaseFirestore.instance.collection('groups').doc(widget.groupId);
    final entryRef = entryId == null
        ? groupRef.collection('entries').doc()
        : groupRef.collection('entries').doc(entryId);
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('আবার লগইন করুন');
      final groupSnapshot =
          await groupRef.get(const GetOptions(source: Source.cache));
      final group = groupSnapshot.data();
      if (!groupSnapshot.exists || group == null) {
        throw StateError('গ্রুপটি এই ফোনে নেই; online হয়ে আবার চেষ্টা করুন');
      }
      if (entryId == null && !_canAddToGroup(group)) {
        throw StateError('এই গ্রুপে এন্ট্রি যোগ করার অনুমতি নেই');
      }
      if (entryId != null && !_isGroupOwner(group)) {
        throw StateError('শুধু গ্রুপের মালিক এন্ট্রি সম্পাদনা করতে পারবেন');
      }
      final batch = FirebaseFirestore.instance.batch();
      var delta = isBill ? -amount : amount;
      if (entryId != null) {
        final previousAmount = _roundCurrency(oldAmount ?? amount);
        delta -= (oldType ?? false) ? -previousAmount : previousAmount;
        final updatedEntry = <String, dynamic>{
          'title': title,
          'amount': amount,
          'isPayment': isBill,
          'updatedAt': FieldValue.serverTimestamp(),
        };
        batch.update(entryRef, updatedEntry);
      } else {
        final entryDate = DateTime.now();
        batch.set(entryRef, {
          'title': title,
          'amount': amount,
          'isPayment': isBill,
          'category': 'অন্যান্য',
          'time': DateFormat('dd-MM-yyyy hh:mm a').format(entryDate),
          'timestamp': FieldValue.serverTimestamp(),
          'createdBy': user.uid,
          'createdByName': _memberShortName(group, user.uid).isNotEmpty
              ? _memberShortName(group, user.uid)
              : (_isGroupOwner(group) ? 'মালিক' : 'সদস্য'),
        });
      }
      batch.update(
          groupRef, {'total': FieldValue.increment(_roundCurrency(delta))});
      final write = batch.commit();
      _trackQueuedWrite(write, context,
          errorMessage: 'এন্ট্রি sync করা যায়নি');
      if (!mounted) return;
      Navigator.pop(context);
      _title.clear();
      _amt.clear();
      _merchant.clear();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('হিসাব সেভ হয়েছে; অফলাইনে থাকলে নেট এলে Firebase-এ sync হবে'),
      ));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('এন্ট্রি সেভ করা যায়নি: $e')));
    } finally {
      if (mounted) setState(() => isWriting = false);
    }
  }

  Future<void> _deleteSelectedEntries() async {
    final ids = selectedEntries.toList();
    if (ids.isEmpty || isWriting) return;
    if (ids.length > 200) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('একবারে সর্বোচ্চ ২০০টি এন্ট্রি মুছতে পারবেন')));
      return;
    }
    final groupSnapshot = await FirebaseFirestore.instance
        .collection('groups')
        .doc(widget.groupId)
        .get(const GetOptions(source: Source.cache));
    final group = groupSnapshot.data();
    if (!groupSnapshot.exists || group == null || !_canDeleteFromGroup(group)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('এই গ্রুপে এন্ট্রি মুছতে আপনার অনুমতি নেই')));
      return;
    }
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('এন্ট্রি মুছবেন?'),
              content: Text(
                  '${ids.length}টি এন্ট্রি মুছে ফেলা হবে। ৫ সেকেন্ডের মধ্যে Undo করা যাবে।'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('বাতিল')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('মুছুন')),
              ],
            ));
    if (confirmed != true) return;
    setState(() => isWriting = true);
    final groupRef =
        FirebaseFirestore.instance.collection('groups').doc(widget.groupId);
    final refs =
        ids.map((id) => groupRef.collection('entries').doc(id)).toList();
    try {
      final entries = await Future.wait(
          refs.map((ref) => ref.get(const GetOptions(source: Source.cache))));
      final batch = FirebaseFirestore.instance.batch();
      final deletedIds = <String>[];
      var delta = 0.0;
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        if (!entry.exists || entry.data()?['isDeleted'] == true) continue;
        final data = entry.data()!;
        final amount = _roundCurrency((data['amount'] as num).toDouble());
        delta -= (data['isPayment'] as bool) ? -amount : amount;
        batch.update(refs[i],
            {'isDeleted': true, 'deletedAt': FieldValue.serverTimestamp()});
        deletedIds.add(ids[i]);
      }
      if (deletedIds.isEmpty)
        throw StateError('এন্ট্রিগুলো আগে থেকেই মুছে গেছে');
      batch.update(
          groupRef, {'total': FieldValue.increment(_roundCurrency(delta))});
      final write = batch.commit();
      _trackQueuedWrite(write, context,
          errorMessage: 'মুছে ফেলা sync করা যায়নি');
      if (!mounted) return;
      lastDeletedEntryIds = deletedIds;
      setState(() {
        selectedEntries.clear();
        isSelectionMode = false;
      });
      _deleteUndoTimer?.cancel();
      final undoSnackBar = ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${deletedIds.length}টি এন্ট্রি মুছে ফেলা হয়েছে'),
        action: SnackBarAction(label: 'Undo', onPressed: _undoDelete),
        duration: const Duration(seconds: 5),
      ));
      _deleteUndoTimer = Timer(const Duration(seconds: 5), () {
        if (!mounted) return;
        undoSnackBar.close();
        lastDeletedEntryIds = [];
      });
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('মুছতে সমস্যা হয়েছে: $e')));
    } finally {
      if (mounted) setState(() => isWriting = false);
    }
  }

  Future<void> _undoDelete() async {
    _deleteUndoTimer?.cancel();
    _deleteUndoTimer = null;
    final ids = lastDeletedEntryIds;
    if (ids.isEmpty || ids.length > 200 || isWriting) return;
    lastDeletedEntryIds = [];
    final groupRef =
        FirebaseFirestore.instance.collection('groups').doc(widget.groupId);
    final refs =
        ids.map((id) => groupRef.collection('entries').doc(id)).toList();
    try {
      final entries = await Future.wait(
          refs.map((ref) => ref.get(const GetOptions(source: Source.cache))));
      final batch = FirebaseFirestore.instance.batch();
      var delta = 0.0;
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        if (!entry.exists || entry.data()?['isDeleted'] != true) continue;
        final data = entry.data()!;
        final amount = _roundCurrency((data['amount'] as num).toDouble());
        delta += (data['isPayment'] as bool) ? -amount : amount;
        batch.update(
            refs[i], {'isDeleted': false, 'deletedAt': FieldValue.delete()});
      }
      batch.update(
          groupRef, {'total': FieldValue.increment(_roundCurrency(delta))});
      final write = batch.commit();
      _trackQueuedWrite(write, context, errorMessage: 'Undo sync করা যায়নি');
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('এন্ট্রি ফিরিয়ে আনা হয়েছে')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Undo করা যায়নি: $e')));
    }
  }

  Future<void> _manageMembers() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final groupRef =
        FirebaseFirestore.instance.collection('groups').doc(widget.groupId);
    final snapshot = await groupRef.get();
    if (!snapshot.exists || snapshot.data()?['userId'] != uid) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('শুধু গ্রুপের মালিক সদস্য যোগ বা সরাতে পারবেন')));
      return;
    }
    final data = snapshot.data()!;
    var members = (data['members'] as List<dynamic>? ?? [uid])
        .whereType<String>()
        .toList();
    if (!members.contains(uid)) members.insert(0, uid);
    final rawProfiles = data['memberPermissions'];
    var profiles = <String, Map<String, dynamic>>{};
    if (rawProfiles is Map) {
      for (final item in rawProfiles.entries) {
        if (item.value is Map) {
          profiles[item.key.toString()] =
              Map<String, dynamic>.from(item.value as Map);
        }
      }
    }
    final idController = TextEditingController();
    final nameController = TextEditingController();
    var grantAdd = false;
    var grantDelete = false;

    Future<void> saveProfiles() async {
      final write = groupRef.update({'memberPermissions': profiles});
      _trackQueuedWrite(write, context,
          errorMessage: 'সদস্যের অনুমতি sync করা যায়নি');
    }

    await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setDialogState) => AlertDialog(
                  title: const Text('গ্রুপ শেয়ার ও অনুমতি'),
                  content: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        TextField(
                            controller: idController,
                            decoration: const InputDecoration(
                                labelText: 'সদস্যের User ID')),
                        TextField(
                            controller: nameController,
                            decoration: const InputDecoration(
                                labelText: 'সদস্যের সংক্ষিপ্ত নাম')),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('এন্ট্রি যোগ করতে পারবে'),
                          value: grantAdd,
                          onChanged: (value) =>
                              setDialogState(() => grantAdd = value ?? false),
                        ),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('এন্ট্রি মুছতে পারবে'),
                          value: grantDelete,
                          onChanged: (value) => setDialogState(
                              () => grantDelete = value ?? false),
                        ),
                        const Divider(),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: Text('সদস্যরা',
                                style: Theme.of(context).textTheme.titleSmall)),
                        ...members.map((member) {
                          final profile = profiles[member] ?? {};
                          final name = profile['shortName'] as String?;
                          return ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: Text(member == uid
                                ? '${(name?.isNotEmpty == true) ? name : 'মালিক'} (আপনি)'
                                : (name?.isNotEmpty == true
                                    ? name!
                                    : 'নাম সেট করা নেই')),
                            subtitle: Text(member == uid
                                ? 'মালিক • সব অনুমতি'
                                : 'যোগ: ${profile['canAdd'] == true ? 'হ্যাঁ' : 'না'} • মুছতে: ${profile['canDelete'] == true ? 'হ্যাঁ' : 'না'}'),
                            children: member == uid
                                ? []
                                : [
                                    SwitchListTile(
                                      title:
                                          const Text('এন্ট্রি যোগ করতে পারবে'),
                                      value: profile['canAdd'] == true,
                                      onChanged: (value) async {
                                        final updated =
                                            Map<String, dynamic>.from(profile);
                                        updated['canAdd'] = value;
                                        profiles[member] = updated;
                                        setDialogState(() {});
                                        try {
                                          await saveProfiles();
                                        } catch (_) {}
                                      },
                                    ),
                                    SwitchListTile(
                                      title: const Text('এন্ট্রি মুছতে পারবে'),
                                      value: profile['canDelete'] == true,
                                      onChanged: (value) async {
                                        final updated =
                                            Map<String, dynamic>.from(profile);
                                        updated['canDelete'] = value;
                                        profiles[member] = updated;
                                        setDialogState(() {});
                                        try {
                                          await saveProfiles();
                                        } catch (_) {}
                                      },
                                    ),
                                    TextButton.icon(
                                      onPressed: () async {
                                        final confirmed = await _confirmDelete(
                                          context,
                                          title: 'সদস্য সরাবেন?',
                                          message:
                                              'এই সদস্য আর গ্রুপের হিসাব দেখতে বা যোগ করতে পারবেন না।',
                                          confirmLabel: 'সরান',
                                        );
                                        if (!confirmed ||
                                            !dialogContext.mounted) return;
                                        final updatedMembers = members
                                            .where((item) => item != member)
                                            .toList();
                                        profiles.remove(member);
                                        try {
                                          final write = groupRef.update({
                                            'members': updatedMembers,
                                            'memberPermissions': profiles,
                                          });
                                          _trackQueuedWrite(write, context,
                                              errorMessage:
                                                  'সদস্য সরানো sync করা যায়নি');
                                          setDialogState(
                                              () => members = updatedMembers);
                                        } catch (e) {
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(SnackBar(
                                                    content: Text(
                                                        'সদস্য সরানো যায়নি: $e')));
                                          }
                                        }
                                      },
                                      icon: const Icon(Icons.person_remove),
                                      label: const Text('সদস্য সরান'),
                                    ),
                                  ],
                          );
                        }),
                      ]),
                    ),
                  ),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('বন্ধ করুন')),
                    FilledButton(
                        onPressed: () async {
                          final memberId = idController.text.trim();
                          final shortName = nameController.text.trim();
                          if (memberId.isEmpty ||
                              memberId.contains('/') ||
                              shortName.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'সদস্যের User ID ও সংক্ষিপ্ত নাম দিন')));
                            return;
                          }
                          if (members.contains(memberId)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content:
                                        Text('এই সদস্য আগে থেকেই যুক্ত আছেন')));
                            return;
                          }
                          final updatedMembers = [...members, memberId];
                          profiles[memberId] = {
                            'shortName': shortName,
                            'canAdd': grantAdd,
                            'canDelete': grantDelete,
                          };
                          try {
                            final write = groupRef.update({
                              'members': updatedMembers,
                              'memberPermissions': profiles,
                            });
                            _trackQueuedWrite(write, context,
                                errorMessage: 'সদস্য যোগ sync করা যায়নি');
                            setDialogState(() {
                              members = updatedMembers;
                              idController.clear();
                              nameController.clear();
                              grantAdd = false;
                              grantDelete = false;
                            });
                          } catch (e) {
                            profiles.remove(memberId);
                            if (context.mounted)
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content:
                                          Text('সদস্য যোগ করা যায়নি: $e')));
                          }
                        },
                        child: const Text('সদস্য যোগ করুন')),
                  ],
                ))).whenComplete(() {
      idController.dispose();
      nameController.dispose();
    });
  }

  Future<void> _listenVoice({bool holdToTalk = false}) async {
    if (_voiceStarting || isListening) return;
    _voiceStarting = true;
    _holdToTalk = holdToTalk;
    _stopVoiceWhenReady = false;
    try {
      final microphone = await Permission.microphone.request();
      if (!microphone.isGranted) {
        if (mounted) {
          final permanentlyDenied = microphone.isPermanentlyDenied;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(permanentlyDenied
                ? 'সেটিংস থেকে Expense Pro-এর মাইক্রোফোন অনুমতি চালু করুন'
                : 'ভয়েস ইনপুটের জন্য মাইক্রোফোন অনুমতি দিন'),
            action: permanentlyDenied
                ? SnackBarAction(label: 'সেটিংস', onPressed: openAppSettings)
                : null,
          ));
        }
        return;
      }
      var available = _speechInitialized;
      if (!available) {
        available = await _speech.initialize(
          onStatus: (status) {
            if (mounted) setState(() => isListening = status == 'listening');
          },
          onError: (error) {
            if (!mounted) return;
            setState(() => isListening = false);
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('ভয়েস ইনপুট: ${error.errorMsg}')));
          },
        );
        _speechInitialized = available;
      }
      if (!available) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'মাইক্রোফোন অনুমতি দিন এবং Speech Recognition চালু আছে কি না দেখুন')));
        return;
      }
      final locales = await _speech.locales();
      stt.LocaleName? bengaliLocale;
      for (final locale in locales) {
        if (locale.localeId
            .replaceAll('-', '_')
            .toLowerCase()
            .startsWith('bn')) {
          bengaliLocale = locale;
          break;
        }
      }
      if (bengaliLocale == null) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text(
                  'ফোনে বাংলা speech recognition চালু/ইনস্টল নেই। Google Speech Services-এর ভাষায় বাংলা যোগ করে আবার চেষ্টা করুন।')));
        return;
      }
      final localeId = bengaliLocale.localeId;
      setState(() => isListening = true);
      await _speech.listen(
          localeId: localeId,
          listenFor: const Duration(seconds: 45),
          pauseFor: const Duration(seconds: 4),
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.dictation,
          onResult: (val) {
            if (!mounted) return;
            var spokenText = val.recognizedWords;
            for (var digit = 0; digit <= 9; digit++) {
              spokenText = spokenText.replaceAll(
                  String.fromCharCode(0x09E6 + digit), '$digit');
            }
            final amountPattern = RegExp(
                r'[0-9]+(?:[.,][0-9]{1,2})?\s*(?:৳|টাকা|taka)?',
                caseSensitive: false);
            final amountMatch = amountPattern.firstMatch(spokenText);
            setState(() {
              if (amountMatch != null) {
                _amt.text = amountMatch
                    .group(0)!
                    .replaceAll(RegExp(r'[^0-9.,]'), '')
                    .replaceAll(',', '.');
                _title.text = spokenText
                    .replaceRange(amountMatch.start, amountMatch.end, '')
                    .replaceAll(RegExp(r'\s+'), ' ')
                    .trim();
              } else {
                _title.text = spokenText;
              }
            });
          });
      if (_stopVoiceWhenReady || (holdToTalk && !_holdToTalk)) {
        await _speech.stop();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => isListening = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ভয়েস ইনপুট চালু হয়নি: $error')));
    } finally {
      _voiceStarting = false;
    }
  }

  Future<void> _stopVoice() async {
    _holdToTalk = false;
    if (_voiceStarting) _stopVoiceWhenReady = true;
    if (isListening || _voiceStarting) {
      await _speech.stop();
      if (mounted) setState(() => isListening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (isSelectionMode) {
          setState(() => isSelectionMode = false);
          return false;
        }
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
              isSelectionMode
                  ? "${selectedEntries.length} সিলেক্টেড"
                  : widget.groupName,
              style: TextStyle(color: Colors.white)),
          backgroundColor: _themeController.seedColor,
          iconTheme: IconThemeData(color: Colors.white),
          actions: isSelectionMode
              ? [
                  if (_currentUserCanDelete)
                    IconButton(
                        icon: Icon(Icons.delete),
                        onPressed: _deleteSelectedEntries)
                ]
              : _currentUserOwnsGroup
                  ? [
                      IconButton(
                          tooltip: 'সদস্য ম্যানেজ করুন',
                          icon: const Icon(Icons.group_add),
                          onPressed: _manageMembers)
                    ]
                  : [],
        ),
        body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('groups')
              .doc(widget.groupId)
              .snapshots(includeMetadataChanges: true),
          builder: (context, snap) {
            if (snap.hasError)
              return Center(child: Text('গ্রুপ লোড করা যায়নি: ${snap.error}'));
            if (!snap.hasData || !snap.data!.exists)
              return const Center(child: CircularProgressIndicator());
            final group = snap.data!.data() ?? <String, dynamic>{};
            _currentUserOwnsGroup = _isGroupOwner(group);
            _currentUserCanAdd = _canAddToGroup(group);
            _currentUserCanDelete = _canDeleteFromGroup(group);
            return Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(25),
                  decoration: BoxDecoration(
                      color: _themeController.seedColor,
                      borderRadius: BorderRadius.only(
                          bottomLeft: Radius.circular(30),
                          bottomRight: Radius.circular(30))),
                  child: Center(
                      child: Text("মোট হিসাব: ৳ ${snap.data!['total']}",
                          style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                              color: Colors.white))),
                ),
                if (snap.data!.metadata.isFromCache ||
                    snap.data!.metadata.hasPendingWrites)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: _SyncStatusBanner(
                        hasPendingWrites: snap.data!.metadata.hasPendingWrites),
                  ),
                Expanded(
                  child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: FirebaseFirestore.instance
                        .collection('groups')
                        .doc(widget.groupId)
                        .collection('entries')
                        .orderBy('timestamp', descending: true)
                        .snapshots(includeMetadataChanges: true),
                    builder: (context, entrySnap) {
                      if (entrySnap.hasError)
                        return Center(
                            child: Text(
                                'এন্ট্রি লোড করা যায়নি: ${entrySnap.error}'));
                      if (!entrySnap.hasData)
                        return const Center(child: CircularProgressIndicator());
                      final visibleEntries = entrySnap.data!.docs
                          .where((e) => e.data()['isDeleted'] != true)
                          .toList();
                      if (visibleEntries.isEmpty)
                        return const Center(
                            child: Text('এই গ্রুপে এখনও কোনো এন্ট্রি নেই'));
                      return ListView(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        children: visibleEntries.map((e) {
                          bool isSelected = selectedEntries.contains(e.id);
                          bool isPay = e['isPayment'];
                          return Container(
                            margin: EdgeInsets.symmetric(
                                horizontal: 15, vertical: 6),
                            decoration: BoxDecoration(
                              color:
                                  isSelected ? Colors.orange[50] : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: isPay
                                      ? Colors.red.withOpacity(0.2)
                                      : Colors.green.withOpacity(0.2)),
                              boxShadow: [
                                BoxShadow(
                                    color: Colors.black12,
                                    blurRadius: 4,
                                    offset: Offset(0, 2))
                              ],
                            ),
                            child: ListTile(
                              onLongPress: _currentUserCanDelete
                                  ? () {
                                      setState(() {
                                        isSelectionMode = true;
                                        selectedEntries.add(e.id);
                                      });
                                    }
                                  : null,
                              onTap: () {
                                if (isSelectionMode) {
                                  setState(() {
                                    isSelected
                                        ? selectedEntries.remove(e.id)
                                        : selectedEntries.add(e.id);
                                    if (selectedEntries.isEmpty)
                                      isSelectionMode = false;
                                  });
                                } else if (_currentUserOwnsGroup) {
                                  _showEntrySheet(
                                      entryId: e.id,
                                      title: e['title'],
                                      amount: e['amount'].toString(),
                                      wasPayment: isPay,
                                      category: e.data()['category'] as String?,
                                      merchant: e.data()['merchant'] as String?,
                                      receiptDate:
                                          e.data()['receiptDate'] is Timestamp
                                              ? (e.data()['receiptDate']
                                                      as Timestamp)
                                                  .toDate()
                                              : null);
                                }
                              },
                              leading: isSelectionMode
                                  ? Icon(
                                      isSelected
                                          ? Icons.check_circle
                                          : Icons.radio_button_unchecked,
                                      color: Colors.orange)
                                  : Icon(
                                      isPay
                                          ? Icons.arrow_downward
                                          : Icons.arrow_upward,
                                      color: isPay ? Colors.red : Colors.green),
                              title: Text(e['title'],
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text(
                                  '${e['time']}${(e.data()['createdByName'] as String? ?? '').trim().isNotEmpty ? ' • ${e.data()['createdByName']}' : ''}',
                                  style: TextStyle(fontSize: 12)),
                              trailing: Text(
                                  "${isPay ? '-' : '+'} ৳ ${e['amount']}",
                                  style: TextStyle(
                                      color: isPay ? Colors.red : Colors.green,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16)),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
        floatingActionButton: isSelectionMode
            ? null
            : _currentUserCanAdd
                ? FloatingActionButton(
                    backgroundColor: _themeController.seedColor,
                    child: Icon(Icons.add, color: Colors.white),
                    onPressed: () => _showEntrySheet())
                : null,
      ),
    );
  }

  void _showEntrySheet(
      {String? entryId,
      String? title,
      String? amount,
      bool wasPayment = false,
      String? category,
      String? merchant,
      DateTime? receiptDate}) {
    if (entryId != null) {
      _title.text = title!;
      _amt.text = amount!;
      _merchant.text = merchant ?? '';
      _selectedCategory =
          _expenseCategories.contains(category) ? category! : 'অন্যান্য';
      _receiptDate = receiptDate;
    } else {
      _title.clear();
      _amt.clear();
      _merchant.clear();
      _selectedCategory = 'অন্যান্য';
      _receiptDate = null;
    }

    showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(25))),
        builder: (c) => Padding(
              padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).viewInsets.bottom,
                  left: 20,
                  right: 20,
                  top: 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * .82),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                          entryId == null
                              ? "নতুন এন্ট্রি যোগ করুন"
                              : "এন্ট্রি আপডেট করুন",
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.orange[900])),
                      SizedBox(height: 15),
                      TextField(
                        controller: _title,
                        decoration: InputDecoration(
                            labelText: 'বিবরণ',
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12))),
                      ),
                      SizedBox(height: 15),
                      TextField(
                          controller: _amt,
                          decoration: InputDecoration(
                              labelText: "টাকার পরিমাণ",
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              suffixIcon: IconButton(
                                  tooltip: 'ক্যালকুলেটর',
                                  icon: const Icon(Icons.calculate_outlined),
                                  onPressed: _showCalculator)),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true)),
                      SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () => _addOrUpdateEntry(
                                  entryId: entryId,
                                  oldType: wasPayment,
                                  oldAmount: double.tryParse(amount ?? "0"),
                                  isBill: false),
                              icon: Icon(Icons.add_circle),
                              label: Text("পণ্য কেনা"),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.green,
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12))),
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () => _addOrUpdateEntry(
                                  entryId: entryId,
                                  oldType: wasPayment,
                                  oldAmount: double.tryParse(amount ?? "0"),
                                  isBill: true),
                              icon: Icon(Icons.remove_circle),
                              label: Text("বিল দেওয়া"),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.red,
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12))),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 25),
                    ],
                  ),
                ),
              ),
            ));
  }

  void _showCalculator() {
    final expressionController = TextEditingController(text: _amt.text);
    showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('হিসাব করুন'),
              content: SizedBox(
                width: 340,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                    controller: expressionController,
                    readOnly: true,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w700),
                    decoration:
                        const InputDecoration(hintText: '0', prefixText: '৳ '),
                  ),
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 4,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 7,
                    crossAxisSpacing: 7,
                    childAspectRatio: 1.45,
                    children: [
                      '7',
                      '8',
                      '9',
                      '÷',
                      '4',
                      '5',
                      '6',
                      '×',
                      '1',
                      '2',
                      '3',
                      '−',
                      '(',
                      '0',
                      '.',
                      '+',
                      ')',
                      '⌫',
                      'C',
                      '='
                    ].map((key) {
                      final isOperator =
                          const {'÷', '×', '−', '+'}.contains(key);
                      return FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          backgroundColor: isOperator
                              ? const Color(0xFFFFE7D5)
                              : const Color(0xFFF5F5F4),
                          foregroundColor: isOperator
                              ? const Color(0xFFC2410C)
                              : const Color(0xFF292524),
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13)),
                        ),
                        onPressed: () {
                          final current = expressionController.text;
                          if (key == 'C') {
                            expressionController.clear();
                          } else if (key == '⌫') {
                            if (current.isNotEmpty)
                              expressionController.text =
                                  current.substring(0, current.length - 1);
                          } else if (key != '=') {
                            expressionController.text = '$current$key';
                          } else {
                            _evaluateCalculator(
                                expressionController, dialogContext);
                          }
                        },
                        child: Text(key,
                            style: TextStyle(
                                fontSize: isOperator ? 23 : 18,
                                fontWeight: FontWeight.w700)),
                      );
                    }).toList(),
                  ),
                ]),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('বাতিল')),
                FilledButton(
                    onPressed: () => _evaluateCalculator(
                        expressionController, dialogContext),
                    child: const Text('ফল বসান')),
              ],
            )).whenComplete(expressionController.dispose);
  }

  void _evaluateCalculator(
      TextEditingController controller, BuildContext dialogContext) {
    final input = controller.text
        .replaceAll(' ', '')
        .replaceAll('×', '*')
        .replaceAll('÷', '/')
        .replaceAll('−', '-');
    if (input.isEmpty || !RegExp(r'^[0-9+*/().-]+$').hasMatch(input)) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('হিসাবের জন্য সংখ্যা ও অপারেটর দিন')));
      return;
    }
    try {
      final parsed = Parser().parse(input);
      final value = parsed.evaluate(EvaluationType.REAL, ContextModel());
      if (!value.isFinite || value < 0) throw const FormatException();
      _amt.text = _roundCurrency(value)
          .toStringAsFixed(2)
          .replaceFirst(RegExp(r'\.00$'), '');
      Navigator.pop(dialogContext);
    } catch (_) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('হিসাবটি সঠিক নয়')));
    }
  }
}
