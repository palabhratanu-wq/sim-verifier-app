import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sim_data/sim_data.dart';

void main() {
  runApp(const SimVerifierApp());
}

// ─────────────────────────────────────────────────────────────────────────────
// App root
// ─────────────────────────────────────────────────────────────────────────────
class SimVerifierApp extends StatelessWidget {
  const SimVerifierApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SIM Verifier',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1565C0),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
      ),
      home: const SimVerifierPage(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Native channel – reads SIM phone numbers via TelephonyManager
// ─────────────────────────────────────────────────────────────────────────────
class _SimChannel {
  static const _ch =
      MethodChannel('com.simverifier.sim_verifier_app/phone_numbers');

  static Future<List<String>> getSimPhoneNumbers() async {
    final result =
        await _ch.invokeListMethod<String>('getSimPhoneNumbers') ?? [];
    return result;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Enums / models
// ─────────────────────────────────────────────────────────────────────────────
enum VerifyState { idle, loading, matched, notMatched, noSimNumber, error }

// ─────────────────────────────────────────────────────────────────────────────
// Main page
// ─────────────────────────────────────────────────────────────────────────────
class SimVerifierPage extends StatefulWidget {
  const SimVerifierPage({super.key});

  @override
  State<SimVerifierPage> createState() => _SimVerifierPageState();
}

class _SimVerifierPageState extends State<SimVerifierPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _phoneController = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  VerifyState _state = VerifyState.idle;
  String _statusMessage = '';
  String _errorDetail = '';
  List<SimCard> _simCards = [];
  List<String> _simPhoneNumbers = [];

  late AnimationController _animController;
  late Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _scaleAnim = CurvedAnimation(
        parent: _animController, curve: Curves.elasticOut);
    _requestPermissionsAndLoad();
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _animController.dispose();
    super.dispose();
  }

  // ── Permissions + load ────────────────────────────────────────────────────
  Future<void> _requestPermissionsAndLoad() async {
    setState(() {
      _state = VerifyState.loading;
      _statusMessage = 'Requesting permissions…';
    });

    // Request READ_PHONE_STATE (covers READ_PHONE_NUMBERS on Android 11-)
    final status = await Permission.phone.request();
    if (!status.isGranted) {
      setState(() {
        _state = VerifyState.error;
        _statusMessage = 'Permission denied';
        _errorDetail =
            'Phone permission is required to read SIM information.\n'
            'Please grant it in App Settings.';
      });
      return;
    }

    await _loadSimData();
  }

  Future<void> _loadSimData() async {
    setState(() {
      _state = VerifyState.loading;
      _statusMessage = 'Reading SIM cards…';
    });

    try {
      final simData = await SimDataPlugin.getSimData();
      final phoneNumbers = await _SimChannel.getSimPhoneNumbers();
      setState(() {
        _simCards = simData.cards;
        _simPhoneNumbers = phoneNumbers;
        _state = VerifyState.idle;
      });
    } on PlatformException catch (e) {
      setState(() {
        _state = VerifyState.error;
        _statusMessage = 'Failed to read SIM';
        _errorDetail = e.message ?? e.toString();
      });
    } catch (e) {
      setState(() {
        _state = VerifyState.error;
        _statusMessage = 'Unexpected error';
        _errorDetail = e.toString();
      });
    }
  }

  // ── Verification ──────────────────────────────────────────────────────────
  void _verify() {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    if (_simCards.isEmpty) {
      setState(() {
        _state = VerifyState.error;
        _statusMessage = 'No SIM card found';
        _errorDetail = 'Please insert a SIM and tap Refresh.';
      });
      return;
    }

    if (_simPhoneNumbers.isEmpty) {
      setState(() {
        _state = VerifyState.noSimNumber;
        _statusMessage = 'SIM number unavailable';
        _errorDetail =
            'Your carrier has not stored the phone number on this SIM. '
            'Direct SIM verification is not possible.';
      });
      _animController.forward(from: 0);
      return;
    }

    final entered = _normalize(_phoneController.text.trim());
    final matched =
        _simPhoneNumbers.any((n) => _normalize(n) == entered);

    setState(() {
      _state =
          matched ? VerifyState.matched : VerifyState.notMatched;
      _statusMessage = matched
          ? 'Number verified!'
          : 'Number does not match any SIM.';
    });
    _animController.forward(from: 0);
  }

  /// Strips formatting and keeps only the last 10 digits for carrier-agnostic comparison.
  String _normalize(String raw) {
    String s = raw.replaceAll(RegExp(r'[\s\-().+]'), '');
    if (s.length > 10) s = s.substring(s.length - 10);
    return s;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Build
  // ─────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        title: const Text('SIM Verifier'),
        centerTitle: true,
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _state == VerifyState.loading
                ? null
                : _requestPermissionsAndLoad,
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SimInfoCard(
                simCards: _simCards,
                phoneNumbers: _simPhoneNumbers,
                state: _state,
              ),
              const SizedBox(height: 28),
              _InputSection(
                formKey: _formKey,
                controller: _phoneController,
                onVerify: _state == VerifyState.loading ? null : _verify,
              ),
              const SizedBox(height: 24),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _buildResult(cs),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResult(ColorScheme cs) {
    switch (_state) {
      case VerifyState.loading:
        return Column(
          key: const ValueKey('loading'),
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(_statusMessage,
                style: const TextStyle(fontSize: 15)),
          ],
        );

      case VerifyState.matched:
        return _ResultCard(
          key: const ValueKey('matched'),
          icon: Icons.check_circle_rounded,
          color: Colors.green,
          title: 'Verified!',
          subtitle:
              'The entered number matches a SIM card in this device.',
          scaleAnim: _scaleAnim,
        );

      case VerifyState.notMatched:
        return _ResultCard(
          key: const ValueKey('notMatched'),
          icon: Icons.cancel_rounded,
          color: Colors.red,
          title: 'No Match',
          subtitle:
              'The entered number does not match any SIM card.',
          scaleAnim: _scaleAnim,
        );

      case VerifyState.noSimNumber:
        return _ResultCard(
          key: const ValueKey('noSim'),
          icon: Icons.sim_card_alert_rounded,
          color: Colors.orange,
          title: 'SIM Number Unavailable',
          subtitle: _errorDetail,
          scaleAnim: _scaleAnim,
        );

      case VerifyState.error:
        return _ResultCard(
          key: const ValueKey('error'),
          icon: Icons.error_rounded,
          color: cs.error,
          title: _statusMessage,
          subtitle: _errorDetail,
          scaleAnim: _scaleAnim,
          action: TextButton.icon(
            onPressed: _requestPermissionsAndLoad,
            icon: const Icon(Icons.settings),
            label: const Text('Open Settings'),
            style: TextButton.styleFrom(foregroundColor: cs.error),
          ),
        );

      case VerifyState.idle:
        return const SizedBox.shrink(key: ValueKey('idle'));
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SIM info card
// ─────────────────────────────────────────────────────────────────────────────
class _SimInfoCard extends StatelessWidget {
  final List<SimCard> simCards;
  final List<String> phoneNumbers;
  final VerifyState state;

  const _SimInfoCard({
    required this.simCards,
    required this.phoneNumbers,
    required this.state,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (state == VerifyState.loading && simCards.isEmpty) {
      return const Card(
          child: _LoadingTile(label: 'Detecting SIM cards…'));
    }

    if (simCards.isEmpty) {
      return Card(
        color: cs.errorContainer,
        child: ListTile(
          leading: Icon(Icons.sim_card_rounded, color: cs.error),
          title: const Text('No SIM cards detected'),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'Detected SIM${simCards.length > 1 ? 's' : ''}',
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        ...simCards.asMap().entries.map(
              (e) => _SimTile(
                simCard: e.value,
                phoneNumber:
                    phoneNumbers.length > e.key ? phoneNumbers[e.key] : null,
              ),
            ),
      ],
    );
  }
}

class _SimTile extends StatelessWidget {
  final SimCard simCard;
  final String? phoneNumber;

  const _SimTile({required this.simCard, this.phoneNumber});

  @override
  Widget build(BuildContext context) {
    final hasNumber =
        phoneNumber != null && phoneNumber!.trim().isNotEmpty;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.sim_card_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${simCard.displayName.isNotEmpty ? simCard.displayName : simCard.carrierName}'
                    '  —  Slot ${simCard.slotIndex + 1}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 15),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _InfoRow(
              label: 'Phone number',
              value: hasNumber ? phoneNumber! : 'Not available',
              valueColor: hasNumber ? null : Colors.orange,
            ),
            _InfoRow(
                label: 'Carrier',
                value: simCard.carrierName.isNotEmpty
                    ? simCard.carrierName
                    : '—'),
            _InfoRow(
                label: 'Country',
                value: simCard.countryCode.toUpperCase().isNotEmpty
                    ? simCard.countryCode.toUpperCase()
                    : '—'),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _InfoRow(
      {required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: TextStyle(
                  fontSize: 13, color: Theme.of(context).hintColor),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Input section
// ─────────────────────────────────────────────────────────────────────────────
class _InputSection extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController controller;
  final VoidCallback? onVerify;

  const _InputSection({
    required this.formKey,
    required this.controller,
    required this.onVerify,
  });

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: controller,
            keyboardType: TextInputType.phone,
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                  RegExp(r'[0-9+\-\s()]')),
            ],
            decoration: const InputDecoration(
              labelText: 'Enter phone number',
              hintText: '+91 98765 43210',
              prefixIcon: Icon(Icons.phone_rounded),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) {
                return 'Please enter a phone number';
              }
              final digits = v.replaceAll(RegExp(r'\D'), '');
              if (digits.length < 7) {
                return 'Enter a valid phone number';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onVerify,
            icon: const Icon(Icons.verified_user_rounded),
            label: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text('Verify Number',
                  style: TextStyle(fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Result card
// ─────────────────────────────────────────────────────────────────────────────
class _ResultCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Animation<double> scaleAnim;
  final Widget? action;

  const _ResultCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.scaleAnim,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: scaleAnim,
      child: Card(
        color: color.withAlpha(20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: color.withAlpha(80), width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Icon(icon, color: color, size: 56),
              const SizedBox(height: 12),
              Text(
                title,
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: color),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14, color: Colors.black87),
              ),
              if (action != null) ...[
                const SizedBox(height: 12),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Helper widgets
// ─────────────────────────────────────────────────────────────────────────────
class _LoadingTile extends StatelessWidget {
  final String label;
  const _LoadingTile({required this.label});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      title: Text(label),
    );
  }
}