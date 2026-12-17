import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_info.dart';
import '../../core/secret_box.dart';
import '../../data/db/database.dart';
import '../../data/xtream/xtream_client.dart';
import '../../data/xtream/xtream_models.dart';
import '../../state/providers.dart';
import '../../ui/theme/raphlex_theme.dart';
import '../../ui/widgets/focusable.dart';
import '../../ui/widgets/tv_text_gate.dart';

/// Xtream-Login: neues Profil anlegen oder bestehendes bearbeiten.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.existing});

  final ProfileRow? existing;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _url = TextEditingController(text: widget.existing?.serverUrl ?? '');
  late final _user = TextEditingController(text: widget.existing?.username ?? '');
  late final _pass = TextEditingController(text: widget.existing?.plainPassword ?? '');
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final creds = XtreamCredentials(
        serverUrl: _url.text,
        username: _user.text.trim(),
        password: _pass.text,
      );
      final info = await XtreamClient(creds).authenticate();
      final db = ref.read(databaseProvider);
      final name = _name.text.trim().isEmpty ? Uri.parse(creds.baseUrl).host : _name.text.trim();
      final companion = ProfilesCompanion(
        name: Value(name),
        serverUrl: Value(creds.baseUrl),
        username: Value(creds.username),
        password: Value(SecretBox.instance.seal(creds.password)),
        status: Value(info.status),
        expiresAt: Value(info.expiresAt),
        maxConnections: Value(info.maxConnections),
        activeConnections: Value(info.activeConnections),
        serverOffsetMinutes: Value(info.serverUtcOffset.inMinutes),
      );
      final existing = widget.existing;
      if (existing != null) {
        final serverChanged = existing.serverUrl != creds.baseUrl ||
            existing.username != creds.username;
        await db.updateProfile(
          existing.id,
          serverChanged
              ? companion.copyWith(
                  lastSyncAt: const Value(null), lastEpgSyncAt: const Value(null))
              : companion,
        );
        await ref.read(activeProfileIdProvider.notifier).select(existing.id);
      } else {
        final id = await db.insertProfile(companion);
        await ref.read(activeProfileIdProvider.notifier).select(id);
      }
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } on XtreamException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool autofocus = false,
    bool obscure = false,
    Widget? suffix,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    TextInputAction action = TextInputAction.next,
    VoidCallback? onSubmitted,
  }) {
    // Hoch/Runter wechselt auf TV-Fernbedienungen das Feld statt den Cursor.
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowUp):
            DirectionalFocusIntent(TraversalDirection.up),
        SingleActivator(LogicalKeyboardKey.arrowDown):
            DirectionalFocusIntent(TraversalDirection.down),
      },
      child: TvTextGate(autofocus: autofocus, child: TextFormField(
        controller: controller,
        autofocus: autofocus,
        obscureText: obscure,
        keyboardType: keyboardType,
        textInputAction: action,
        autocorrect: false,
        enableSuggestions: false,
        validator: validator,
        onFieldSubmitted: (_) => onSubmitted != null
            ? onSubmitted()
            : FocusScope.of(context).nextFocus(),
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
          suffixIcon: suffix,
        ),
      )),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final canPop = Navigator.canPop(context);
    return Scaffold(
      body: BackKeyScope(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: FocusTraversalGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Image.asset(AppInfo.iconAsset, width: 56, height: 56),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  editing ? 'Profil bearbeiten' : 'Xtream-Login',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const Text(
                                  'Zugangsdaten deines Xtream-Codes-Anbieters',
                                  style: TextStyle(color: RaphlexColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      _field(
                        controller: _name,
                        label: 'Profilname (optional)',
                        icon: Icons.badge_outlined,
                        autofocus: true,
                      ),
                      const SizedBox(height: 14),
                      _field(
                        controller: _url,
                        label: 'Server-URL (z. B. http://server.tv:8080)',
                        icon: Icons.dns_outlined,
                        keyboardType: TextInputType.url,
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return 'Server-URL fehlt';
                          try {
                            XtreamCredentials.normalizeServerUrl(v);
                            return null;
                          } on FormatException {
                            return 'Ungültige URL';
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      _field(
                        controller: _user,
                        label: 'Benutzername',
                        icon: Icons.person_outline,
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Benutzername fehlt' : null,
                      ),
                      const SizedBox(height: 14),
                      _field(
                        controller: _pass,
                        label: 'Passwort',
                        icon: Icons.lock_outline,
                        obscure: _obscure,
                        action: TextInputAction.done,
                        onSubmitted: _submit,
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Passwort fehlt' : null,
                        suffix: IconButton(
                          icon: Icon(_obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: RaphlexColors.accent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline,
                                  color: RaphlexColors.accentSoft),
                              const SizedBox(width: 10),
                              Expanded(child: Text(_error!)),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: _busy ? null : _submit,
                        icon: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.login_rounded),
                        label: Text(_busy
                            ? 'Verbinde …'
                            : (editing ? 'Speichern' : 'Verbinden')),
                      ),
                      if (canPop) ...[
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: _busy ? null : () => Navigator.pop(context),
                          child: const Text('Abbrechen'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
