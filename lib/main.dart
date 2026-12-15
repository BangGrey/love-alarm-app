import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_deep_link_handler.dart';
import 'update_service.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabasePublishableKey = String.fromEnvironment(
  'SUPABASE_PUBLISHABLE_KEY',
);
const authRedirectUrl = 'io.lovealarm.app://auth-callback';

const ink = Color(0xFF28243A);
const muted = Color(0xFF8B8797);
const pink = Color(0xFFEF6288);
const palePink = Color(0xFFFFEEF2);
const violet = Color(0xFF8D7AE8);
const canvas = Color(0xFFFFFAFB);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (supabaseUrl.isEmpty || supabasePublishableKey.isEmpty) {
    throw StateError(
      'Supabase config is missing. Build with --dart-define-from-file=config/supabase.json.',
    );
  }
  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
    authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
  );
  await AuthDeepLinkHandler(Supabase.instance.client).start();
  runApp(const LoveAlarmApp());
}

SupabaseClient get supabase => Supabase.instance.client;

class LoveAlarmApp extends StatefulWidget {
  const LoveAlarmApp({super.key});

  @override
  State<LoveAlarmApp> createState() => _LoveAlarmAppState();
}

class _LoveAlarmAppState extends State<LoveAlarmApp>
    with WidgetsBindingObserver {
  UpdateRelease? _availableUpdate;
  String? _dismissedVersion;
  Timer? _updateTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkForUpdate();
    _updateTimer = Timer.periodic(
      const Duration(hours: 6),
      (_) => _checkForUpdate(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkForUpdate();
  }

  Future<void> _checkForUpdate() async {
    final release = await findAppUpdate();
    if (!mounted || release == null || release.version == _dismissedVersion) {
      return;
    }
    setState(() => _availableUpdate = release);
  }

  void _dismissUpdate() {
    setState(() {
      _dismissedVersion = _availableUpdate?.version;
      _availableUpdate = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Love Alarm',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          scaffoldBackgroundColor: canvas,
          colorScheme: ColorScheme.fromSeed(seedColor: pink, surface: canvas),
          fontFamily: 'Arial',
        ),
        builder: (context, child) => Stack(
          children: [
            if (child != null) child,
            if (_availableUpdate != null)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 8,
                left: 12,
                right: 12,
                child: UpdateBanner(
                  release: _availableUpdate!,
                  onDismiss: _dismissUpdate,
                ),
              ),
          ],
        ),
        home: StreamBuilder<AuthState>(
          stream: supabase.auth.onAuthStateChange,
          builder: (context, snapshot) {
            final session =
                snapshot.data?.session ?? supabase.auth.currentSession;
            return session == null
                ? const AuthPage()
                : MainShell(userId: session.user.id);
          },
        ),
      );
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  StreamSubscription<String>? _authLinkSubscription;
  bool _createAccount = false;
  bool _loading = false;
  bool _resendingConfirmation = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _authLinkSubscription = authLinkMessages.stream.listen((message) {
      if (!mounted) return;
      setState(() {
        _error = message.startsWith('Verifikasi email gagal') ||
                message.startsWith('Tautan verifikasi')
            ? message
            : null;
        _message = _error == null ? message : null;
      });
    });
  }

  @override
  void dispose() {
    _authLinkSubscription?.cancel();
    _username.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      if (_createAccount) {
        final response = await supabase.auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          emailRedirectTo: authRedirectUrl,
          data: {'username': _username.text.trim()},
        );
        if (response.session == null && mounted) {
          setState(() {
            _createAccount = false;
            _message =
                'Akun dibuat. Periksa email untuk verifikasi, lalu masuk.';
          });
        }
      } else {
        await supabase.auth.signInWithPassword(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on PostgrestException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Tidak dapat terhubung: $error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resendConfirmation() async {
    setState(() {
      _resendingConfirmation = true;
      _error = null;
      _message = null;
    });
    try {
      await supabase.auth.resend(
        type: OtpType.signup,
        email: _email.text.trim(),
        emailRedirectTo: authRedirectUrl,
      );
      if (mounted) {
        setState(() {
          _message =
              'Email verifikasi baru sudah dikirim. Buka tautan terbaru.';
        });
      }
    } on AuthException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted)
        setState(() => _error = 'Tidak dapat mengirim email: $error');
    } finally {
      if (mounted) setState(() => _resendingConfirmation = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 18),
                      const Center(child: HeartMark(size: 82)),
                      const SizedBox(height: 24),
                      const Text(
                        'Love Alarm',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ink,
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1.2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Perasaan dimulai dengan pilihan.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: muted, fontSize: 16),
                      ),
                      const SizedBox(height: 34),
                      Text(
                        _createAccount
                            ? 'Buat akunmu'
                            : 'Selamat datang kembali',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (_createAccount)
                        InputField(
                          controller: _username,
                          label: 'Nama pengguna',
                          icon: Icons.person_outline,
                          validator: (value) {
                            final name = value?.trim() ?? '';
                            if (name.length < 3 || name.length > 24) {
                              return 'Gunakan 3–24 karakter.';
                            }
                            if (!RegExp(r'^[a-zA-Z0-9_.]+$').hasMatch(name)) {
                              return 'Gunakan huruf, angka, titik, atau garis bawah.';
                            }
                            return null;
                          },
                        ),
                      InputField(
                        controller: _email,
                        label: 'Email',
                        icon: Icons.mail_outline,
                        keyboardType: TextInputType.emailAddress,
                        validator: (value) => (value?.contains('@') ?? false)
                            ? null
                            : 'Masukkan email yang valid.',
                      ),
                      InputField(
                        controller: _password,
                        label: 'Kata sandi',
                        icon: Icons.lock_outline,
                        obscure: true,
                        validator: (value) => (value?.length ?? 0) >= 8
                            ? null
                            : 'Kata sandi minimal 8 karakter.',
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 4),
                        InlineNotice(text: _error!, error: true),
                        if (_error!
                            .toLowerCase()
                            .contains('email not confirmed'))
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _resendingConfirmation
                                  ? null
                                  : _resendConfirmation,
                              child: Text(
                                _resendingConfirmation
                                    ? 'Mengirim email…'
                                    : 'Kirim ulang email verifikasi',
                              ),
                            ),
                          ),
                      ],
                      if (_message != null) ...[
                        const SizedBox(height: 4),
                        InlineNotice(text: _message!),
                      ],
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _loading ? null : _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: pink,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(54),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(17),
                          ),
                        ),
                        child: _loading
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                _createAccount ? 'Daftar' : 'Masuk',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                      ),
                      TextButton(
                        onPressed: _loading
                            ? null
                            : () => setState(() {
                                  _createAccount = !_createAccount;
                                  _error = null;
                                  _message = null;
                                }),
                        child: Text(
                          _createAccount
                              ? 'Sudah punya akun? Masuk'
                              : 'Belum punya akun? Daftar',
                          style: const TextStyle(
                            color: violet,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      const NoticeCard(
                        icon: Icons.lock_outline,
                        text:
                            'Akun dikelola Supabase. Lokasi tidak diminta atau disimpan oleh versi ini.',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class MainShell extends StatefulWidget {
  const MainShell({super.key, required this.userId});
  final String userId;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  bool _loading = true;
  bool _shield = true;
  bool _discoverable = false;
  String _username = '';
  String _bio = '';
  String? _loadError;
  final Set<String> _sent = {};

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  Future<void> _loadAccount() async {
    try {
      final profile = await supabase
          .from('profiles')
          .select('username,bio,discoverable')
          .eq('id', widget.userId)
          .single();
      final settings = await supabase
          .from('user_settings')
          .select('shield_enabled')
          .eq('user_id', widget.userId)
          .single();
      if (!mounted) return;
      setState(() {
        _username = profile['username'] as String? ?? '';
        _bio = profile['bio'] as String? ?? '';
        _discoverable = profile['discoverable'] as bool? ?? false;
        _shield = settings['shield_enabled'] as bool? ?? true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.toString();
        _loading = false;
      });
    }
  }

  Future<String> _sendSignal(String receiverId) async =>
      await supabase.rpc<String>(
        'send_love_alarm_signal',
        params: {'p_receiver_id': receiverId},
      );

  Future<void> _saveShield(bool value) async {
    try {
      await supabase
          .from('user_settings')
          .update({'shield_enabled': value}).eq('user_id', widget.userId);
      if (mounted) setState(() => _shield = value);
    } catch (error) {
      _showMessage('Pengaturan Perisai gagal disimpan: $error');
    }
  }

  Future<void> _saveDiscoverability(bool value) async {
    try {
      await supabase
          .from('profiles')
          .update({'discoverable': value}).eq('id', widget.userId);
      if (mounted) setState(() => _discoverable = value);
    } catch (error) {
      _showMessage('Pengaturan profil gagal disimpan: $error');
    }
  }

  Future<void> _renameUsername() async {
    final controller = TextEditingController(text: _username);
    String? dialogError;
    final requestedUsername = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Ubah username'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 24,
            textCapitalization: TextCapitalization.none,
            decoration: InputDecoration(
              labelText: 'Username',
              prefixText: '@',
              errorText: dialogError,
              helperText: '3–24 karakter: huruf, angka, titik, garis bawah',
            ),
            onChanged: (value) => setDialogState(() {
              dialogError =
                  _usernameValidationError(value.trim().toLowerCase());
            }),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final username = controller.text.trim().toLowerCase();
                final validationError = _usernameValidationError(username);
                if (validationError != null) {
                  setDialogState(() => dialogError = validationError);
                  return;
                }
                Navigator.pop(dialogContext, username);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (requestedUsername == null || requestedUsername == _username) return;

    try {
      await supabase
          .from('profiles')
          .update({'username': requestedUsername}).eq('id', widget.userId);
      if (mounted) {
        setState(() => _username = requestedUsername);
        _showMessage('Username berhasil diperbarui.');
      }
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        _showMessage('Username sudah digunakan. Coba nama lain.');
      } else {
        _showMessage('Username gagal diperbarui: ${error.message}');
      }
    } catch (error) {
      _showMessage('Username gagal diperbarui: $error');
    }
  }

  String? _usernameValidationError(String value) {
    if (value.length < 3 || value.length > 24) {
      return 'Username harus terdiri dari 3–24 karakter.';
    }
    if (!RegExp(r'^[a-z0-9_.]+$').hasMatch(value)) {
      return 'Gunakan huruf, angka, titik, atau garis bawah.';
    }
    return null;
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_loadError != null) {
      return SetupRequiredPage(
        detail: _loadError!,
        onSignOut: () => supabase.auth.signOut(),
      );
    }

    final body = switch (_index) {
      0 => DiscoverPage(
          userId: widget.userId,
          sent: _sent,
          onSend: _sendSignal,
        ),
      1 => SignalsPage(userId: widget.userId),
      _ => ProfilePage(
          username: _username,
          bio: _bio,
          shield: _shield,
          discoverable: _discoverable,
          onShield: _saveShield,
          onDiscoverable: _saveDiscoverability,
          onRenameUsername: _renameUsername,
          onSignOut: () => supabase.auth.signOut(),
        ),
    };

    return Scaffold(
      body: SafeArea(child: body),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        backgroundColor: Colors.white,
        indicatorColor: palePink,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Temukan',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_border),
            selectedIcon: Icon(Icons.favorite),
            label: 'Sinyal',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Saya',
          ),
        ],
      ),
    );
  }
}

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    required this.userId,
    required this.sent,
    required this.onSend,
  });
  final String userId;
  final Set<String> sent;
  final Future<String> Function(String receiverId) onSend;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  late Future<List<Map<String, dynamic>>> _profiles;
  final Set<String> _sending = {};

  @override
  void initState() {
    super.initState();
    _profiles = _loadProfiles();
  }

  Future<List<Map<String, dynamic>>> _loadProfiles() async {
    final result = await supabase
        .from('profiles')
        .select('id,username,bio')
        .eq('discoverable', true)
        .neq('id', widget.userId)
        .order('username');
    return List<Map<String, dynamic>>.from(result);
  }

  Future<void> _send(Map<String, dynamic> profile) async {
    final id = profile['id'] as String;
    setState(() => _sending.add(id));
    try {
      final result = await widget.onSend(id);
      if (!mounted) return;
      if (result == 'sent') {
        widget.sent.add(id);
        _message('Sinyal anonim terkirim.');
      } else if (result == 'shielded') {
        _message('Perisai pengguna itu sedang aktif.');
      } else if (result == 'already_sent') {
        widget.sent.add(id);
        _message('Kamu sudah pernah mengirim sinyal ke pengguna ini.');
      } else {
        _message('Profil ini tidak tersedia untuk menerima sinyal.');
      }
      setState(() {});
    } catch (error) {
      if (mounted) _message('Sinyal gagal dikirim: $error');
    } finally {
      if (mounted) setState(() => _sending.remove(id));
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _refresh() async {
    final future = _loadProfiles();
    setState(() => _profiles = future);
    await future;
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text(
                      'Temukan koneksi',
                      style: TextStyle(
                        color: ink,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'Kirim sinyal hanya kepada profil yang memilih untuk ditemukan.',
                      style: TextStyle(color: muted, height: 1.4),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              sliver: SliverToBoxAdapter(
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFFE9EF), Color(0xFFF0ECFF)],
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    children: const [
                      Expanded(
                        child: Text(
                          'Sinyal tetap anonim. Identitas baru terbuka setelah kedua orang menyetujui koneksi.',
                          style: TextStyle(
                            color: Color(0xFF6F6A7E),
                            height: 1.45,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      HeartMark(size: 54),
                    ],
                  ),
                ),
              ),
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _profiles,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Profil belum dapat dimuat: ${snapshot.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: muted),
                        ),
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final profiles = snapshot.data!;
                if (profiles.isEmpty) {
                  return const SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.people_outline,
                      title: 'Belum ada profil di sini',
                      message:
                          'Profil hanya muncul setelah pemiliknya mengaktifkan opsi “Bisa ditemukan”.',
                    ),
                  );
                }
                return SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                  sliver: SliverList.builder(
                    itemCount: profiles.length,
                    itemBuilder: (context, index) {
                      final profile = profiles[index];
                      final id = profile['id'] as String;
                      final username =
                          profile['username'] as String? ?? 'Pengguna';
                      return PersonCard(
                        name: username,
                        bio: profile['bio'] as String? ?? '',
                        sent: widget.sent.contains(id),
                        sending: _sending.contains(id),
                        onSend: () => _send(profile),
                      );
                    },
                  ),
                );
              },
            ),
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 18),
              sliver: SliverToBoxAdapter(
                child: NoticeCard(
                  icon: Icons.location_disabled_outlined,
                  text:
                      'Daftar ini tidak memakai lokasi atau jarak. Fitur lokasi belum diaktifkan.',
                ),
              ),
            ),
          ],
        ),
      );
}

class SignalsPage extends StatefulWidget {
  const SignalsPage({super.key, required this.userId});
  final String userId;

  @override
  State<SignalsPage> createState() => _SignalsPageState();
}

class _SignalsPageState extends State<SignalsPage> {
  late Future<_SignalLists> _signals;

  @override
  void initState() {
    super.initState();
    _signals = _loadSignals();
  }

  Future<_SignalLists> _loadSignals() async {
    final incoming = await supabase.rpc('get_my_incoming_love_alarm_signals');
    final sent = await supabase.rpc('get_my_sent_love_alarm_signals');
    return _SignalLists(
      incoming: List<Map<String, dynamic>>.from(incoming),
      sent: List<Map<String, dynamic>>.from(sent),
    );
  }

  Future<void> _respond(String id, String status) async {
    try {
      await supabase.from('signals').update({'status': status}).eq('id', id);
      if (!mounted) return;
      setState(() => _signals = _loadSignals());
      _message(status == 'accepted' ? 'Koneksi disetujui.' : 'Sinyal ditolak.');
    } catch (error) {
      if (mounted) _message('Tidak dapat memperbarui sinyal: $error');
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _refresh() async {
    final future = _loadSignals();
    setState(() => _signals = future);
    await future;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_SignalLists>(
        future: _signals,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Sinyal belum dapat dimuat: ${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: muted),
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 26),
              children: [
                const Text(
                  'Sinyal',
                  style: TextStyle(
                    color: ink,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Tinjau sinyal masuk dan status yang kamu kirim.',
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 20),
                const SectionTitle('Masuk'),
                if (data.incoming.isEmpty)
                  const EmptyCard('Belum ada sinyal masuk.')
                else
                  ...data.incoming.map(
                    (signal) => SignalCard(
                      status: signal['status'] as String,
                      incoming: true,
                      onAccept: () =>
                          _respond(signal['id'] as String, 'accepted'),
                      onReject: () =>
                          _respond(signal['id'] as String, 'rejected'),
                    ),
                  ),
                const SizedBox(height: 18),
                const SectionTitle('Terkirim'),
                if (data.sent.isEmpty)
                  const EmptyCard('Kamu belum mengirim sinyal.')
                else
                  ...data.sent.map(
                    (signal) => SignalCard(
                      status: signal['status'] as String,
                      incoming: false,
                    ),
                  ),
                const SizedBox(height: 16),
                const NoticeCard(
                  icon: Icons.visibility_off_outlined,
                  text:
                      'Identitas pengirim tidak ditampilkan pada daftar sinyal ini.',
                ),
              ],
            ),
          );
        },
      );
}

class _SignalLists {
  const _SignalLists({required this.incoming, required this.sent});
  final List<Map<String, dynamic>> incoming;
  final List<Map<String, dynamic>> sent;
}

class ProfilePage extends StatelessWidget {
  const ProfilePage({
    super.key,
    required this.username,
    required this.bio,
    required this.shield,
    required this.discoverable,
    required this.onShield,
    required this.onDiscoverable,
    required this.onRenameUsername,
    required this.onSignOut,
  });
  final String username;
  final String bio;
  final bool shield;
  final bool discoverable;
  final ValueChanged<bool> onShield;
  final ValueChanged<bool> onDiscoverable;
  final VoidCallback onRenameUsername;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 30),
        children: [
          const Text(
            'Profil & privasi',
            style: TextStyle(
                fontSize: 26, fontWeight: FontWeight.w800, color: ink),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFFE9EF), Color(0xFFF0ECFF)],
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Colors.white,
                  child: Text(
                    username.isEmpty ? '?' : username[0].toUpperCase(),
                    style: const TextStyle(
                      color: pink,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        username,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        bio.isEmpty ? 'Belum ada bio' : bio,
                        style: const TextStyle(color: muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Ubah username',
                  onPressed: onRenameUsername,
                  icon: const Icon(Icons.edit_outlined, color: violet),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SwitchTile(
            icon: Icons.visibility_outlined,
            title: 'Bisa ditemukan',
            subtitle: 'Tampilkan profil di daftar pengguna',
            value: discoverable,
            onChanged: onDiscoverable,
          ),
          const SizedBox(height: 12),
          SwitchTile(
            icon: Icons.shield_outlined,
            title: 'Perisai',
            subtitle:
                shield ? 'Sinyal masuk ditahan' : 'Sinyal masuk diizinkan',
            value: shield,
            onChanged: onShield,
          ),
          const SizedBox(height: 12),
          const FeatureTile(
            icon: Icons.flash_on_outlined,
            title: 'Pedang',
            subtitle:
                'Item demo. Tidak dapat melewati Perisai atau mengubah pilihan privasi pengguna lain.',
            tag: 'Demo',
          ),
          const SizedBox(height: 12),
          const FeatureTile(
            icon: Icons.radar_outlined,
            title: 'Radar Jarak',
            subtitle:
                'Belum aktif. Aplikasi ini tidak mengumpulkan atau membagikan koordinat lokasi.',
            tag: 'Belum aktif',
          ),
          const SizedBox(height: 18),
          const NoticeCard(
            icon: Icons.lock_outline,
            text:
                'Perisai dan pilihan agar profil tidak ditemukan selalu berlaku. Tidak ada alat yang dapat menembusnya.',
          ),
          const SizedBox(height: 22),
          OutlinedButton.icon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout),
            label: const Text('Keluar'),
            style: OutlinedButton.styleFrom(
              foregroundColor: ink,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
          ),
        ],
      );
}

class SetupRequiredPage extends StatelessWidget {
  const SetupRequiredPage({
    super.key,
    required this.detail,
    required this.onSignOut,
  });
  final String detail;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.storage_outlined, color: violet, size: 46),
                  const SizedBox(height: 16),
                  const Text(
                    'Database belum siap',
                    style: TextStyle(
                      color: ink,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Jalankan file migrasi SQL di Supabase SQL Editor, lalu masuk kembali.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    detail,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                      onPressed: onSignOut, child: const Text('Keluar')),
                ],
              ),
            ),
          ),
        ),
      );
}

class PersonCard extends StatelessWidget {
  const PersonCard({
    super.key,
    required this.name,
    required this.bio,
    required this.sent,
    required this.sending,
    required this.onSend,
  });
  final String name;
  final String bio;
  final bool sent;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(21),
          border: Border.all(color: const Color(0xFFF3EEF1)),
        ),
        child: Row(
          children: [
            Avatar(name: name, size: 54),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  if (bio.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      bio,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              onPressed: sent || sending ? null : onSend,
              style: IconButton.styleFrom(
                backgroundColor: sent ? const Color(0xFFF2F0F4) : palePink,
                foregroundColor: pink,
              ),
              icon: sending
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(sent ? Icons.check : Icons.favorite_border),
              tooltip: sent ? 'Terkirim' : 'Kirim sinyal anonim',
            ),
          ],
        ),
      );
}

class SignalCard extends StatelessWidget {
  const SignalCard({
    super.key,
    required this.status,
    required this.incoming,
    this.onAccept,
    this.onReject,
  });
  final String status;
  final bool incoming;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final pending = status == 'pending';
    final label = switch (status) {
      'accepted' => 'Disetujui',
      'rejected' => 'Ditolak',
      _ => 'Menunggu jawaban',
    };
    return Container(
      margin: const EdgeInsets.only(top: 9),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF3EEF1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.favorite_outline, color: pink),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  incoming ? 'Sinyal anonim masuk' : 'Sinyal anonim terkirim',
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(label, style: const TextStyle(color: muted, fontSize: 12)),
            ],
          ),
          if (incoming && pending) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onReject,
                    child: const Text('Tolak'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: onAccept,
                    style: FilledButton.styleFrom(backgroundColor: pink),
                    child: const Text('Setujui'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class InputField extends StatelessWidget {
  const InputField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.obscure = false,
    this.keyboardType,
    this.validator,
  });
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboardType,
          validator: validator,
          decoration: InputDecoration(
            prefixIcon: Icon(icon, color: muted),
            hintText: label,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 17),
          ),
        ),
      );
}

class HeartMark extends StatelessWidget {
  const HeartMark({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .72),
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.favorite_rounded, color: pink, size: size * .52),
      );
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, required this.size});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: size / 2,
        backgroundColor: const Color(0xFFD8C5E8),
        child: Text(
          name.isEmpty ? '?' : name[0].toUpperCase(),
          style: TextStyle(
            color: Colors.white,
            fontSize: size * .39,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          color: ink,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      );
}

class EmptyCard extends StatelessWidget {
  const EmptyCard(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 9),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(text, style: const TextStyle(color: muted)),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: violet, size: 42),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted, height: 1.4),
              ),
            ],
          ),
        ),
      );
}

class InlineNotice extends StatelessWidget {
  const InlineNotice({super.key, required this.text, this.error = false});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: error ? const Color(0xFFFFE9E9) : const Color(0xFFF5F2FA),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: error ? const Color(0xFF9D3F4B) : const Color(0xFF666174),
            fontSize: 12,
            height: 1.4,
          ),
        ),
      );
}

class NoticeCard extends StatelessWidget {
  const NoticeCard({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: const Color(0xFFF5F2FA),
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: violet, size: 18),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  color: Color(0xFF666174),
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
}

class FeatureTile extends StatelessWidget {
  const FeatureTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tag,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String tag;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(17),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFF3EEF1)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              backgroundColor: palePink,
              child: Icon(icon, color: pink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        tag,
                        style: const TextStyle(
                          color: violet,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: const TextStyle(
                        color: muted, fontSize: 13, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class SwitchTile extends StatelessWidget {
  const SwitchTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(15, 9, 9, 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: const Color(0xFFF3EEF1)),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: palePink,
              child: Icon(icon, color: pink, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                        color: ink, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Switch(value: value, activeThumbColor: pink, onChanged: onChanged),
          ],
        ),
      );
}
