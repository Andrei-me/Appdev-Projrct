import 'package:material_ui/material_ui.dart';

import 'api_config.dart';
import 'api_service.dart';
import 'projexia_brand.dart';
import 'projexia_theme.dart';
import 'projexia_widgets.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.api,
    required this.onAuthenticated,
    required this.onToggleTheme,
    required this.isDark,
  });

  final ApiService api;
  final VoidCallback onAuthenticated;
  final VoidCallback onToggleTheme;
  final bool isDark;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullname = TextEditingController();
  final _username = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _apiUrl = TextEditingController();
  bool _register = false;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    ApiConfig.getBaseUrl().then((value) {
      if (mounted) _apiUrl.text = value;
    });
  }

  @override
  void dispose() {
    _fullname.dispose();
    _username.dispose();
    _email.dispose();
    _password.dispose();
    _apiUrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ApiConfig.setBaseUrl(_apiUrl.text);
      if (_register) {
        await widget.api.register(
          fullname: _fullname.text.trim(),
          username: _username.text.trim(),
          email: _email.text.trim(),
          password: _password.text,
        );
      } else {
        await widget.api.login(
          login: _email.text.trim(),
          password: _password.text,
        );
      }
      if (mounted) widget.onAuthenticated();
    } on ApiException catch (error) {
      if (mounted) {
        final offlineSession = await widget.api.hasOfflineSession();
        final connectionFailed = error.message.contains(
          'Unable to connect to the API',
        );
        setState(
          () => _error = !offlineSession && connectionFailed
              ? 'Offline login is unavailable because this device has not completed an online login yet. ${error.message}'
              : error.message,
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _themeButton() => IconButton(
    tooltip: widget.isDark ? 'Switch to light mode' : 'Switch to dark mode',
    onPressed: widget.onToggleTheme,
    icon: Icon(
      widget.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
    ),
  );

  Widget _brandPanel(BuildContext context) => Container(
    margin: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(32),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF171D42),
          Color(0xFF37336F),
          ProjexiaTheme.purple,
          Color(0xFF25596C),
        ],
        stops: [0, .38, .78, 1],
      ),
      border: Border.all(color: Colors.white.withValues(alpha: .18)),
      boxShadow: [
        BoxShadow(
          color: ProjexiaTheme.purple.withValues(alpha: .18),
          blurRadius: 40,
          offset: const Offset(0, 20),
        ),
      ],
    ),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      children: [
        const Positioned(top: -110, right: -80, child: _AuthGlow(size: 330)),
        const Positioned(bottom: -150, left: -100, child: _AuthGlow(size: 350)),
        Positioned.fill(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const ProjexiaBrand(
                  logoSize: 44,
                  animated: true,
                  showTagline: true,
                  foregroundColor: Colors.white,
                ),
                const SizedBox(height: 34),
                const ProjexiaLogo(size: 96, animated: true),
                const SizedBox(height: 24),
                Text(
                  'Make good work\nfeel effortless.',
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    height: 1.08,
                    letterSpacing: -1.2,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Bring projects, people, and progress into one calm, clear workspace.',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Colors.white.withValues(alpha: .82),
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                const Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _AuthPill(label: 'Plan together'),
                    _AuthPill(label: 'Stay in sync'),
                    _AuthPill(label: 'Keep momentum'),
                  ],
                ),
                const SizedBox(height: 20),
                const Text(
                  'A little more focus. A lot more forward.',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _form(BuildContext context, {required bool desktop}) => Form(
    key: _formKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!desktop) ...[
          const Center(
            child: ProjexiaBrand(
              logoSize: 58,
              animated: true,
              showTagline: true,
            ),
          ),
          const SizedBox(height: 30),
        ],
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: Column(
            key: ValueKey(_register),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _register ? 'Create your account' : 'Welcome back',
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.7),
              ),
              const SizedBox(height: 7),
              Text(
                _register
                    ? 'Set up your Projexia workspace in a few steps.'
                    : 'Sign in to pick up where your team left off.',
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 25),
        if (_register) ...[
          TextFormField(
            controller: _fullname,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Full name'),
            validator: (value) => (value == null || value.trim().isEmpty)
                ? 'Enter your name'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _username,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Username'),
            validator: (value) => (value == null || value.trim().isEmpty)
                ? 'Choose a username'
                : null,
          ),
          const SizedBox(height: 12),
        ],
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.username, AutofillHints.email],
          decoration: InputDecoration(
            labelText: _register ? 'Email address' : 'Email or username',
            prefixIcon: const Icon(Icons.alternate_email_rounded),
          ),
          validator: (value) => (value == null || value.trim().isEmpty)
              ? 'Enter your email or username'
              : null,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _password,
          obscureText: true,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.password],
          onFieldSubmitted: _loading ? null : (_) => _submit(),
          decoration: const InputDecoration(
            labelText: 'Password',
            prefixIcon: Icon(Icons.lock_outline_rounded),
          ),
          validator: (value) =>
              (value == null || value.isEmpty) ? 'Enter your password' : null,
        ),
        const SizedBox(height: 12),
        ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 8),
          title: const Text('API connection'),
          leading: const Icon(Icons.link_rounded),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: TextFormField(
                controller: _apiUrl,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'API base URL',
                  hintText: 'http://192.168.1.50/projexia_backend/api/v1',
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          child: _error == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer
                          .withValues(alpha: .65),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: _loading ? null : _submit,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            child: _loading
                ? const SizedBox(
                    key: ValueKey('loading'),
                    height: 21,
                    width: 21,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    _register ? 'Create account' : 'Sign in',
                    key: const ValueKey('submit'),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _loading
              ? null
              : () => setState(() {
                  _register = !_register;
                  _error = null;
                }),
          child: Text(
            _register
                ? 'Already have an account? Sign in'
                : 'New to Projexia? Create an account',
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final desktop = constraints.maxWidth >= 900;
          return SizedBox(
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const Positioned.fill(child: ProjexiaAmbientBackground()),
                if (desktop)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 5, child: _brandPanel(context)),
                      Expanded(
                        flex: 5,
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(44),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: GlassCard(
                                padding: const EdgeInsets.all(34),
                                child: _form(context, desktop: true),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 72, 24, 28),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: GlassCard(
                          padding: const EdgeInsets.all(22),
                          child: _form(context, desktop: false),
                        ),
                      ),
                    ),
                  ),
                Positioned(top: 8, right: 12, child: _themeButton()),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _AuthGlow extends StatelessWidget {
  const _AuthGlow({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [Colors.white.withValues(alpha: .13), Colors.transparent],
      ),
    ),
  );
}

class _AuthPill extends StatelessWidget {
  const _AuthPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: Colors.white.withValues(alpha: .22)),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
    ),
  );
}
