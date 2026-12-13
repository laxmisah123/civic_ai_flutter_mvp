import 'dart:convert';

import 'package:civic_ai/ai_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const brand = Color(0xFF176B55);

void main() => runApp(const CivicAiApp());

class CivicAiApp extends StatelessWidget {
  const CivicAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Civic AI Nepal',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brand),
        scaffoldBackgroundColor: const Color(0xFFF6F8F7),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: const CitizenAccessGate(),
    );
  }
}

class CitizenProfile {
  CitizenProfile({
    required this.username,
    required this.identityType,
    required this.identityNumber,
    required this.permanentAddress,
    required this.district,
    required this.municipality,
    required this.ward,
    required this.pinHash,
  });

  final String username;
  final String identityType;
  final String identityNumber;
  final String permanentAddress;
  final String district;
  final String municipality;
  final String ward;
  final String pinHash;

  Map<String, dynamic> toJson() => {
        'username': username,
        'identityType': identityType,
        'identityNumber': identityNumber,
        'permanentAddress': permanentAddress,
        'district': district,
        'municipality': municipality,
        'ward': ward,
        'pinHash': pinHash,
      };

  factory CitizenProfile.fromJson(Map<String, dynamic> json) =>
      CitizenProfile(
        username: json['username'] as String,
        identityType: json['identityType'] as String,
        identityNumber: json['identityNumber'] as String,
        permanentAddress: json['permanentAddress'] as String,
        district: json['district'] as String,
        municipality: json['municipality'] as String,
        ward: json['ward'] as String,
        pinHash: json['pinHash'] as String,
      );

  static String hashPin(String pin) =>
      sha256.convert(utf8.encode(pin)).toString();

  String get maskedIdentityNumber {
    if (identityNumber.length <= 4) return identityNumber;
    return '${'*' * (identityNumber.length - 4)}'
        '${identityNumber.substring(identityNumber.length - 4)}';
  }
}

class CitizenProfileStore {
  static const _key = 'civic_citizen_profile_v1';

  static Future<CitizenProfile?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return null;
    return CitizenProfile.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
  }

  static Future<void> save(CitizenProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(profile.toJson()));
  }

  static Future<bool> authenticate(String identityNumber, String pin) async {
    final profile = await load();
    return profile != null &&
        profile.identityNumber == identityNumber.trim() &&
        profile.pinHash == CitizenProfile.hashPin(pin);
  }

  static Future<void> delete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

class CitizenAccessGate extends StatefulWidget {
  const CitizenAccessGate({super.key});

  @override
  State<CitizenAccessGate> createState() => _CitizenAccessGateState();
}

class _CitizenAccessGateState extends State<CitizenAccessGate> {
  Future<CitizenProfile?>? profileFuture;
  CitizenProfile? activeProfile;
  bool authorized = false;

  @override
  void initState() {
    super.initState();
    profileFuture = CitizenProfileStore.load().timeout(
      const Duration(seconds: 5),
      onTimeout: () => null,
    );
  }

  void _onRegistered(CitizenProfile profile) {
    setState(() {
      activeProfile = profile;
      authorized = true;
    });
  }

  void _onAuthenticated(CitizenProfile profile) {
    setState(() {
      activeProfile = profile;
      authorized = true;
    });
  }

  void _logout() => setState(() => authorized = false);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<CitizenProfile?>(
      future: profileFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Text('Could not load citizen profile. ${snapshot.error}'),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final profile = snapshot.data;
        if (profile == null) {
          return CitizenRegistrationPage(onRegistered: _onRegistered);
        }
        if (authorized && activeProfile != null) {
          return MainShell(
            profile: activeProfile!,
            onLogout: _logout,
          );
        }
        return CitizenLoginPage(
          profile: profile,
          onAuthenticated: _onAuthenticated,
        );
      },
    );
  }
}

class CitizenRegistrationPage extends StatefulWidget {
  const CitizenRegistrationPage({super.key, required this.onRegistered});

  final ValueChanged<CitizenProfile> onRegistered;

  @override
  State<CitizenRegistrationPage> createState() =>
      _CitizenRegistrationPageState();
}

class _CitizenRegistrationPageState extends State<CitizenRegistrationPage> {
  final username = TextEditingController();
  final identityNumber = TextEditingController();
  final permanentAddress = TextEditingController();
  final district = TextEditingController();
  final municipality = TextEditingController();
  final ward = TextEditingController();
  final pin = TextEditingController();
  final confirmPin = TextEditingController();
  String identityType = 'Citizenship';
  bool saving = false;

  Future<void> _register() async {
    final values = [
      username.text,
      identityNumber.text,
      permanentAddress.text,
      district.text,
      municipality.text,
      ward.text,
      pin.text,
      confirmPin.text,
    ];
    if (values.any((value) => value.trim().isEmpty)) {
      _showMessage('Complete every citizen information field.');
      return;
    }
    if (!RegExp(r'^\d{4}$').hasMatch(pin.text)) {
      _showMessage('Your PIN must contain exactly 4 digits.');
      return;
    }
    if (pin.text != confirmPin.text) {
      _showMessage('PIN and confirmation PIN do not match.');
      return;
    }

    setState(() => saving = true);
    try {
      final profile = CitizenProfile(
        username: username.text.trim(),
        identityType: identityType,
        identityNumber: identityNumber.text.trim(),
        permanentAddress: permanentAddress.text.trim(),
        district: district.text.trim(),
        municipality: municipality.text.trim(),
        ward: ward.text.trim(),
        pinHash: CitizenProfile.hashPin(pin.text),
      );
      await CitizenProfileStore.save(profile);
      widget.onRegistered(profile);
    } catch (error) {
      _showMessage('Could not create citizen profile. $error');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  void dispose() {
    username.dispose();
    identityNumber.dispose();
    permanentAddress.dispose();
    district.dispose();
    municipality.dispose();
    ward.dispose();
    pin.dispose();
    confirmPin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(Icons.verified_user_outlined, color: brand, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'Citizen access',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Create your local citizen profile. This demo does not '
                  'verify documents with a government authority.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: username,
                  decoration: const InputDecoration(
                    labelText: 'Full name / username',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: identityType,
                  decoration: const InputDecoration(
                    labelText: 'Identity document',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'Citizenship',
                      child: Text('Citizenship'),
                    ),
                    DropdownMenuItem(
                      value: 'National ID',
                      child: Text('National ID'),
                    ),
                    DropdownMenuItem(
                      value: 'Passport',
                      child: Text('Passport'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => identityType = value);
                  },
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: identityNumber,
                  decoration: const InputDecoration(
                    labelText: 'Identity number',
                    prefixIcon: Icon(Icons.numbers),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: permanentAddress,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Permanent address',
                    prefixIcon: Icon(Icons.home_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: district,
                  decoration: const InputDecoration(
                    labelText: 'District',
                    prefixIcon: Icon(Icons.map_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: municipality,
                  decoration: const InputDecoration(
                    labelText: 'Municipality / rural municipality',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ward,
                  decoration: const InputDecoration(labelText: 'Ward'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: pin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Create 4-digit PIN',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: confirmPin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Confirm 4-digit PIN',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: saving ? null : _register,
                  icon: const Icon(Icons.how_to_reg_outlined),
                  label: Text(saving ? 'Creating profile...' : 'Create profile'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CitizenLoginPage extends StatefulWidget {
  const CitizenLoginPage({
    super.key,
    required this.profile,
    required this.onAuthenticated,
  });

  final CitizenProfile profile;
  final ValueChanged<CitizenProfile> onAuthenticated;

  @override
  State<CitizenLoginPage> createState() => _CitizenLoginPageState();
}

class _CitizenLoginPageState extends State<CitizenLoginPage> {
  final identityNumber = TextEditingController();
  final pin = TextEditingController();
  bool checking = false;

  Future<void> _login() async {
    if (identityNumber.text.trim().isEmpty || pin.text.isEmpty) {
      _showMessage('Enter your identity number and PIN.');
      return;
    }
    setState(() => checking = true);
    try {
      final authenticated = await CitizenProfileStore.authenticate(
        identityNumber.text,
        pin.text,
      );
      if (!authenticated) {
        _showMessage('Identity number or PIN is incorrect.');
        return;
      }
      widget.onAuthenticated(widget.profile);
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  void dispose() {
    identityNumber.dispose();
    pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(Icons.lock_outline, color: brand, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'Authorized citizen access',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Welcome, ${widget.profile.username}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: identityNumber,
                  decoration: InputDecoration(
                    labelText: '${widget.profile.identityType} number',
                    prefixIcon: const Icon(Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: pin,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '4-digit PIN',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: checking ? null : _login,
                  icon: const Icon(Icons.login),
                  label: Text(checking ? 'Checking...' : 'Open Civic AI'),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Local demo authentication. Real government identity '
                  'verification requires a secure backend.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CivicReport {
  CivicReport({
    required this.id,
    required this.category,
    required this.description,
    required this.createdAt,
    required this.username,
    required this.identityType,
    required this.identityNumber,
    required this.permanentAddress,
    required this.district,
    required this.municipality,
    required this.ward,
    this.location,
    this.locationLatitude,
    this.locationLongitude,
    this.locationAccuracy,
    this.locationCapturedAt,
    this.imageBase64,
  });

  final String id;
  final String category;
  final String description;
  final DateTime createdAt;
  final String username;
  final String identityType;
  final String identityNumber;
  final String permanentAddress;
  final String district;
  final String municipality;
  final String ward;
  final String? location;
  final double? locationLatitude;
  final double? locationLongitude;
  final double? locationAccuracy;
  final DateTime? locationCapturedAt;
  final String? imageBase64;

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'description': description,
        'createdAt': createdAt.toIso8601String(),
        'username': username,
        'identityType': identityType,
        'identityNumber': identityNumber,
        'permanentAddress': permanentAddress,
        'district': district,
        'municipality': municipality,
        'ward': ward,
        'location': location,
        'locationLatitude': locationLatitude,
        'locationLongitude': locationLongitude,
        'locationAccuracy': locationAccuracy,
        'locationCapturedAt': locationCapturedAt?.toIso8601String(),
        'imageBase64': imageBase64,
      };

  factory CivicReport.fromJson(Map<String, dynamic> json) => CivicReport(
        id: json['id'] as String,
        category: json['category'] as String,
        description: json['description'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        username: json['username'] as String? ?? 'Anonymous',
        identityType: json['identityType'] as String? ?? 'Unknown',
        identityNumber: json['identityNumber'] as String? ?? '',
        permanentAddress:
            json['permanentAddress'] as String? ?? 'Not provided',
        district: json['district'] as String? ?? 'Not provided',
        municipality: json['municipality'] as String? ?? 'Not provided',
        ward: json['ward'] as String? ?? 'Not provided',
        location: json['location'] as String?,
        locationLatitude: (json['locationLatitude'] as num?)?.toDouble(),
        locationLongitude: (json['locationLongitude'] as num?)?.toDouble(),
        locationAccuracy: (json['locationAccuracy'] as num?)?.toDouble(),
        locationCapturedAt: json['locationCapturedAt'] == null
            ? null
            : DateTime.parse(json['locationCapturedAt'] as String),
        imageBase64: json['imageBase64'] as String?,
      );
}

class ReportStore {
  static const _key = 'civic_reports_v1';
  static const databaseKey = _key;

  static Future<List<CivicReport>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => CivicReport.fromJson(e as Map<String, dynamic>))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  static Future<void> save(CivicReport report) async {
    final reports = await load();
    reports.insert(0, report);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(reports.map((e) => e.toJson()).toList()),
    );
  }

  static Future<void> delete(String id) async {
    final reports = await load();
    reports.removeWhere((report) => report.id == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode(reports.map((report) => report.toJson()).toList()),
    );
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

class MainShell extends StatefulWidget {
  const MainShell({
    super.key,
    required this.profile,
    required this.onLogout,
  });

  final CitizenProfile profile;
  final VoidCallback onLogout;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int index = 0;

  void selectPage(int value) => setState(() => index = value);

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(onNavigate: selectPage),
      ReportPage(profile: widget.profile),
      const AssistantPage(),
      const DirectoryPage(),
      ProfilePage(
        profile: widget.profile,
        onLogout: widget.onLogout,
      ),
    ];
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 700;
          final content = SafeArea(
            child: IndexedStack(index: index, children: pages),
          );
          if (compact) {
            return Column(
              children: [
                Expanded(child: content),
                NavigationBar(
                  selectedIndex: index,
                  onDestinationSelected: selectPage,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.add_a_photo_outlined),
                      label: 'Report',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.auto_awesome_outlined),
                      label: 'AI Help',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.account_balance_outlined),
                      label: 'Directory',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.person_outline),
                      label: 'Profile',
                    ),
                  ],
                ),
              ],
            );
          }
          return Row(
            children: [
              NavigationRail(
                selectedIndex: index,
                onDestinationSelected: selectPage,
                extended: constraints.maxWidth >= 1100,
                labelType: constraints.maxWidth >= 1100
                    ? NavigationRailLabelType.none
                    : NavigationRailLabelType.all,
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: Text('Home'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.add_a_photo_outlined),
                    label: Text('Report'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.auto_awesome_outlined),
                    label: Text('AI Help'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.account_balance_outlined),
                    label: Text('Directory'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.person_outline),
                    label: Text('Profile'),
                  ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: content),
            ],
          );
        },
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onNavigate});
  final ValueChanged<int> onNavigate;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Future<List<CivicReport>>? future;

  @override
  void initState() {
    super.initState();
    future = ReportStore.load();
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        final next = ReportStore.load();
        setState(() => future = next);
        await next;
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: brand.withValues(alpha: .1), borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.location_city, color: brand, size: 28),
            ),
            const SizedBox(width: 12),
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('CIVIC AI NEPAL', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2)),
              Text('Your community. Your voice.', style: TextStyle(color: Colors.black54)),
            ])),
            const Icon(Icons.notifications_none_rounded, size: 26),
          ]),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF145B49), Color(0xFF23866A)]),
              borderRadius: BorderRadius.circular(24),
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Make your community better.', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text('Report local issues, get civic guidance and find important public services.', style: TextStyle(color: Colors.white70, height: 1.4)),
              SizedBox(height: 16),
              Row(children: [
                Icon(Icons.verified_user_outlined, color: Colors.white70, size: 17),
                SizedBox(width: 7),
                Text('Simple • Helpful • Community-powered', style: TextStyle(color: Colors.white, fontSize: 12)),
              ]),
            ]),
          ),
          const SizedBox(height: 22),
          const Text('What would you like to do?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.55,
            children: [
              _ActionTile(
                icon: Icons.report_problem_outlined,
                title: 'Report an issue',
                subtitle: 'Roads, waste, water',
                onTap: () => widget.onNavigate(1),
              ),
              _ActionTile(
                icon: Icons.auto_awesome,
                title: 'Ask Civic AI',
                subtitle: 'Understand public services',
                onTap: () => widget.onNavigate(2),
              ),
              _ActionTile(
                icon: Icons.local_hospital_outlined,
                title: 'Emergency help',
                subtitle: 'Important phone numbers',
                onTap: () => widget.onNavigate(3),
              ),
              _ActionTile(
                icon: Icons.location_on_outlined,
                title: 'Find local services',
                subtitle: 'Ward and municipality',
                onTap: () => widget.onNavigate(3),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Your recent reports', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            TextButton(onPressed: () => setState(() => future = ReportStore.load()), child: const Text('Refresh')),
          ]),
          FutureBuilder<List<CivicReport>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _EmptyCard(
                  message:
                      'Saved reports could not be loaded. '
                      '${snapshot.error}',
                );
              }
              if (!snapshot.hasData) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                );
              }
              final reports = snapshot.data ?? [];
              if (reports.isEmpty) {
                return const _EmptyCard(message: 'No reports yet. Submit your first community issue.');
              }
              return Column(children: reports.take(4).map((r) => _ReportTile(report: r)).toList());
            },
          ),
          const SizedBox(height: 12),
          const Text('Demo note: reports are saved on this device only. They are not automatically sent to a government office.', style: TextStyle(color: Colors.black54, fontSize: 12)),
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: brand, size: 25),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(color: Colors.black54, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      );
}

class ReportPage extends StatefulWidget {
  const ReportPage({super.key, required this.profile});

  final CitizenProfile profile;
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  final description = TextEditingController();
  final picker = ImagePicker();
  String category = 'Road damage';
  Uint8List? imageBytes;
  String? locationText;
  double? locationLatitude;
  double? locationLongitude;
  double? locationAccuracy;
  DateTime? locationCapturedAt;
  bool locating = false;
  bool saving = false;

  Future<void> chooseImage() async {
    try {
      final image = await picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 78,
        maxWidth: 1600,
      );
      if (image != null && mounted) {
        final bytes = await image.readAsBytes();
        if (bytes.isEmpty) {
          throw const FormatException('The selected photo is empty.');
        }
        setState(() => imageBytes = bytes);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not attach the photo. $error')),
        );
      }
    }
  }

  Future<void> getLocation() async {
    setState(() => locating = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        await Geolocator.openLocationSettings();
        throw Exception(
          'Turn on location services, then tap Attach current location again.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        if (!kIsWeb) await Geolocator.openAppSettings();
        throw Exception(
          kIsWeb
              ? 'Allow location in the browser address bar, then try again.'
              : 'Location permission is blocked. Enable it in app settings '
                  'and try again.',
        );
      }
      if (permission == LocationPermission.denied) {
        throw Exception(
          'Location permission was denied. Tap the button again and choose '
          'Allow.',
        );
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      setState(() {
        locationLatitude = p.latitude;
        locationLongitude = p.longitude;
        locationAccuracy = p.accuracy;
        locationCapturedAt = DateTime.now();
        locationText =
            '${p.latitude.toStringAsFixed(5)}, '
            '${p.longitude.toStringAsFixed(5)}';
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  Future<void> openInGoogleMaps() async {
    if (locationLatitude == null || locationLongitude == null) {
      await getLocation();
    }
    if (locationLatitude == null || locationLongitude == null) return;

    final query = Uri.encodeComponent(
      '$locationLatitude,$locationLongitude',
    );
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$query',
    );
    try {
      final opened = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        throw Exception('Google Maps could not be opened.');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open Google Maps. $error')),
        );
      }
    }
  }

  Future<void> submit() async {
    if (description.text.trim().length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please describe the issue in at least 8 characters.')));
      return;
    }
    setState(() => saving = true);
    try {
      final report = CivicReport(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        category: category,
        description: description.text.trim(),
        createdAt: DateTime.now(),
        username: widget.profile.username,
        identityType: widget.profile.identityType,
        identityNumber: widget.profile.identityNumber,
        permanentAddress: widget.profile.permanentAddress,
        district: widget.profile.district,
        municipality: widget.profile.municipality,
        ward: widget.profile.ward,
        location: locationText,
        locationLatitude: locationLatitude,
        locationLongitude: locationLongitude,
        locationAccuracy: locationAccuracy,
        locationCapturedAt: locationCapturedAt,
        imageBase64:
            imageBytes == null ? null : base64Encode(imageBytes!),
      );
      await ReportStore.save(report);
      if (!mounted) return;
      description.clear();
      setState(() {
        imageBytes = null;
        locationText = null;
        locationLatitude = null;
        locationLongitude = null;
        locationAccuracy = null;
        locationCapturedAt = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Report saved on this device.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save the report. $error')),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('Report a civic issue', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
    const SizedBox(height: 6),
    const Text('Share a problem in your neighbourhood so it can be documented.', style: TextStyle(color: Colors.black54)),
    const SizedBox(height: 22),
    Card(
      color: Colors.white,
      elevation: 0,
      child: ListTile(
        leading: const Icon(Icons.verified_user_outlined, color: brand),
        title: Text('Complaining as ${widget.profile.username}'),
        subtitle: Text(
          '${widget.profile.identityType}: '
          '${widget.profile.maskedIdentityNumber}\n'
          '${widget.profile.permanentAddress}, '
          '${widget.profile.municipality}, Ward ${widget.profile.ward}, '
          '${widget.profile.district}',
        ),
      ),
    ),
    const SizedBox(height: 18),
    const Text('Issue category', style: TextStyle(fontWeight: FontWeight.w600)),
    const SizedBox(height: 8),
    DropdownButtonFormField<String>(
      initialValue: category,
      decoration: const InputDecoration(prefixIcon: Icon(Icons.category_outlined)),
      items: ['Road damage', 'Garbage / waste', 'Water supply', 'Street light', 'Drainage / flooding', 'Public safety', 'Other']
          .map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
      onChanged: (v) => setState(() => category = v ?? category),
    ),
    const SizedBox(height: 18),
    const Text('Describe what happened', style: TextStyle(fontWeight: FontWeight.w600)),
    const SizedBox(height: 8),
    TextField(controller: description, maxLines: 5, decoration: const InputDecoration(hintText: 'Explain the issue, when you noticed it, and how it affects the community...')),
    const SizedBox(height: 16),
    OutlinedButton.icon(onPressed: chooseImage, icon: const Icon(Icons.photo_library_outlined), label: Text(imageBytes == null ? 'Attach a photo' : 'Photo attached')),
    if (imageBytes != null) Padding(padding: const EdgeInsets.only(top: 8), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(imageBytes!, height: 150, fit: BoxFit.cover))),
    const SizedBox(height: 8),
    OutlinedButton.icon(onPressed: locating ? null : getLocation, icon: const Icon(Icons.my_location), label: Text(locating ? 'Getting location...' : locationText ?? 'Attach current location')),
    if (locationText != null)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton.icon(
          onPressed: openInGoogleMaps,
          icon: const Icon(Icons.map_outlined),
          label: const Text('Open location in Google Maps'),
        ),
      ),
    if (locationText != null)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          'Location: $locationText'
          '${locationAccuracy == null ? '' : ' • Accuracy ±${locationAccuracy!.toStringAsFixed(1)} m'}'
          '${locationCapturedAt == null ? '' : ' • Captured ${locationCapturedAt!.toLocal()}'}',
          style: const TextStyle(color: Colors.black54, fontSize: 12),
        ),
      ),
    const SizedBox(height: 24),
    FilledButton.icon(onPressed: saving ? null : submit, icon: const Icon(Icons.send), label: Text(saving ? 'Saving...' : 'Save report')),
    const SizedBox(height: 12),
    const Text('Privacy: your report remains on this device in this starter version. Avoid including sensitive personal information.', style: TextStyle(fontSize: 12, color: Colors.black54)),
  ]);
}

class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});
  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final controller = TextEditingController();
  final scroll = ScrollController();
  final ai = AiService();
  final messages = <({bool user, String text})>[
    (user: false, text: 'Namaste! I am Civic AI. Ask me about civic services, how to report a local issue, or where to find public information. I can make mistakes, so verify important information with official sources.'),
  ];
  AiProvider provider = AiProvider.gemini;
  bool loading = false;

  Future<void> send() async {
    final prompt = controller.text.trim();
    if (prompt.isEmpty || loading) return;
    setState(() {
      messages.add((user: true, text: prompt));
      loading = true;
    });
    controller.clear();
    scrollToBottom();
    try {
      final answer = await ai.ask(provider, prompt);
      if (mounted) {
        setState(() => messages.add((user: false, text: answer)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => messages.add((
          user: false,
          text:
              'I could not reach the AI service. '
              '${e.toString().replaceFirst('Exception: ', '')}',
        )));
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
        scrollToBottom();
      }
    }
  }

  void scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scroll.hasClients) return;
      scroll.animateTo(
        scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    });
  }

  void clearChat() {
    setState(() {
      messages
        ..clear()
        ..add((
          user: false,
          text:
              'Namaste! I am Civic AI. Ask me about civic services, how to '
              'report a local issue, or where to find public information.',
        ));
    });
  }

  @override
  void dispose() {
    controller.dispose();
    scroll.dispose();
    ai.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                child: Row(
                  children: [
                    const Icon(Icons.auto_awesome, color: brand, size: 28),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Civic AI Assistant',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Choose a provider and ask a civic question',
                            style: TextStyle(
                              color: Colors.black54,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Clear chat',
                      onPressed: clearChat,
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: AiProvider.values
                          .map(
                            (item) => ChoiceChip(
                              label: Text(item.label),
                              selected: provider == item,
                              onSelected: (_) =>
                                  setState(() => provider = item),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      provider.isConfigured
                          ? '${provider.label} • ${provider.model}'
                          : '${provider.label} needs configuration',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        'How do I report a road issue?',
                        'What should I do after flooding?',
                        'Where can I find emergency help?',
                      ].map((prompt) {
                        return ActionChip(
                          label: Text(prompt),
                          onPressed: () {
                            controller.text = prompt;
                            send();
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(
                  controller: scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: messages.length + (loading ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i == messages.length) {
                      return const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    final message = messages[i];
                    return Align(
                      alignment: message.user
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 620),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: message.user ? brand : Colors.white,
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Text(
                          message.text,
                          style: TextStyle(
                            color: message.user
                                ? Colors.white
                                : Colors.black87,
                            height: 1.4,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        minLines: 1,
                        maxLines: 4,
                        onSubmitted: (_) => send(),
                        decoration: const InputDecoration(
                          hintText: 'Ask a civic question...',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: loading ? null : send,
                      icon: const Icon(Icons.send),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class DirectoryPage extends StatelessWidget {
  const DirectoryPage({super.key});

  Future<void> callNumber(BuildContext context, String number) async {
    final uri = Uri(scheme: 'tel', path: number);
    try {
      if (!await canLaunchUrl(uri) ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('No phone app is available.');
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not start the call. $error')),
        );
      }
    }
  }

  Future<void> openPortal(BuildContext context) async {
    final uri = Uri.parse('https://nepal.gov.np/');
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('No browser is available.');
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open the portal. $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
    const Text('Public help directory', style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
    const SizedBox(height: 6),
    const Text('A small starter list. Confirm numbers and availability with official sources before relying on them.', style: TextStyle(color: Colors.black54)),
    const SizedBox(height: 20),
    _EmergencyTile(title: 'Nepal Police', number: '100', icon: Icons.local_police_outlined, onTap: () => callNumber(context, '100')),
    _EmergencyTile(title: 'Ambulance', number: '102', icon: Icons.medical_services_outlined, onTap: () => callNumber(context, '102')),
    _EmergencyTile(title: 'Fire service', number: '101', icon: Icons.fire_truck_outlined, onTap: () => callNumber(context, '101')),
    const SizedBox(height: 20),
    const Text('Find your local office', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    const _EmptyCard(message: 'Ward offices, municipalities, police stations and service contacts will appear here after a verified official directory is added. No local office details are fabricated in this demo.'),
    const SizedBox(height: 12),
    OutlinedButton.icon(onPressed: () => openPortal(context), icon: const Icon(Icons.open_in_new), label: const Text('Open Nepal Government portal')),
  ]);
}

class _EmergencyTile extends StatelessWidget {
  const _EmergencyTile({required this.title, required this.number, required this.icon, required this.onTap});
  final String title, number;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white, elevation: 0, child: ListTile(
      leading: CircleAvatar(backgroundColor: brand.withValues(alpha: .1), child: Icon(icon, color: brand)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: const Text('Tap to call'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(number, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)), const SizedBox(width: 8), const Icon(Icons.call, color: brand)]),
      onTap: onTap,
    ),
  );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.profile,
    required this.onLogout,
  });

  final CitizenProfile profile;
  final VoidCallback onLogout;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Future<List<CivicReport>>? future;

  @override
  void initState() {
    super.initState();
    future = ReportStore.load();
  }

  String get databaseLocation {
    if (kIsWeb) return 'Browser local storage';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android =>
        '/data/data/com.civicai.nepal/shared_prefs/'
            'FlutterSharedPreferences.xml',
      TargetPlatform.iOS ||
      TargetPlatform.macOS =>
        'App sandbox Library/Preferences',
      TargetPlatform.windows =>
        'Windows app local data folder',
      TargetPlatform.linux =>
        'Linux app data folder',
      TargetPlatform.fuchsia =>
        'Fuchsia app data folder',
    };
  }

  Future<void> _deleteReport(CivicReport report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete complaint?'),
        content: Text(
          'Delete the ${report.category} complaint saved by '
          '${report.username}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ReportStore.delete(report.id);
      if (mounted) {
        setState(() => future = ReportStore.load());
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Complaint deleted.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete complaint. $error')),
        );
      }
    }
  }

  Future<void> _clearDatabase() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear complaint database?'),
        content: const Text(
          'This permanently removes every complaint saved on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ReportStore.clear();
      if (mounted) {
        setState(() => future = ReportStore.load());
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Complaint database cleared.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not clear database. $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const CircleAvatar(
            radius: 38,
            backgroundColor: Color(0xFFE0F0EA),
            child: Icon(Icons.person_outline, color: brand, size: 42),
          ),
          const SizedBox(height: 12),
          const Center(
            child: Text(
              'Civic AI Nepal',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
          ),
          const Center(
            child: Text(
              'Authorized citizen • Community reporting',
              style: TextStyle(color: Colors.black54),
            ),
          ),
          const SizedBox(height: 24),
          Card(
            color: Colors.white,
            elevation: 0,
            child: Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.privacy_tip_outlined),
                  title: Text('Privacy'),
                  subtitle: Text(
                    'Reports are stored locally on this device.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: Text(widget.profile.username),
                  subtitle: Text(
                    '${widget.profile.identityType}: '
                    '${widget.profile.maskedIdentityNumber}\n'
                    '${widget.profile.permanentAddress}, '
                    '${widget.profile.municipality}, Ward '
                    '${widget.profile.ward}, ${widget.profile.district}',
                  ),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('About'),
                  subtitle: Text(
                    'Cross-platform civic reporting and AI guidance.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.storage_outlined),
                  title: const Text('Local complaint database'),
                  subtitle: Text(
                    'Key: ${ReportStore.databaseKey}\n'
                    'Location: $databaseLocation',
                  ),
                  trailing: IconButton(
                    tooltip: 'Refresh database count',
                    onPressed: () =>
                        setState(() => future = ReportStore.load()),
                    icon: const Icon(Icons.refresh),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Lock app'),
                  subtitle: const Text('Require your identity number and PIN'),
                  onTap: widget.onLogout,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          FutureBuilder<List<CivicReport>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _EmptyCard(
                  message: 'Database could not be loaded. ${snapshot.error}',
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final reports = snapshot.data!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _EmptyCard(
                    message:
                        '${reports.length} complaint'
                        '${reports.length == 1 ? '' : 's'} saved in '
                        'the local database.',
                  ),
                  const SizedBox(height: 12),
                  if (reports.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: _clearDatabase,
                      icon: const Icon(Icons.delete_sweep_outlined),
                      label: const Text('Clear complaint database'),
                    ),
                  const SizedBox(height: 12),
                  ...reports.map(
                    (report) => Card(
                      color: Colors.white,
                      elevation: 0,
                      child: ListTile(
                        leading: const Icon(
                          Icons.report_outlined,
                          color: brand,
                        ),
                        title: Text(report.category),
                        subtitle: Text(
                          '${report.username} • '
                          '${report.identityType} '
                          '${report.identityNumber.isEmpty ? '' : '••••'}'
                          '${report.identityNumber.length > 4 ? report.identityNumber.substring(report.identityNumber.length - 4) : report.identityNumber}\n'
                          '${report.location ?? 'Location not attached'}\n'
                          '${report.description}',
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: 'Delete complaint',
                          onPressed: () => _deleteReport(report),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          const Text(
            'For public launch, connect this local database to a secure '
            'backend with authentication, privacy controls and data deletion.',
            style: TextStyle(color: Colors.black54, height: 1.4),
          ),
        ],
      );
}

class _ReportTile extends StatelessWidget {
  const _ReportTile({required this.report});
  final CivicReport report;
  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white, elevation: 0, margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: const CircleAvatar(backgroundColor: Color(0xFFE6F2EE), child: Icon(Icons.report_outlined, color: brand)),
      title: Text(report.category, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${report.username} • '
            '${report.location ?? 'Location not attached'}',
            style: const TextStyle(fontSize: 12),
          ),
          if (report.locationAccuracy != null)
            Text(
              'Accuracy ±${report.locationAccuracy!.toStringAsFixed(1)} m',
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          Text(
            report.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
    ),
  );
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity, padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
    child: Text(message, style: const TextStyle(color: Colors.black54, height: 1.4)),
  );
}
