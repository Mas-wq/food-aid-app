import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../config/theme/app_colors.dart';
import '../../providers/auth_provider.dart';
import '../../models/user_model.dart';
import '../../widgets/common/app_button.dart';

class OtpVerificationScreen extends StatefulWidget {
  const OtpVerificationScreen({
    super.key,
    required this.email,
    required this.demoCode,
    this.expiresInSeconds = 300,
    this.resendAfterSeconds = 60,
  });

  final String email;
  final String demoCode;
  final int expiresInSeconds;
  final int resendAfterSeconds;

  @override
  State<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends State<OtpVerificationScreen> {
  final _codeController = TextEditingController();
  late String _demoCode;
  late DateTime _expiresAt;
  late DateTime _resendAt;
  late Timer _timer;
  int _secondsLeft = 0;
  int _resendSecondsLeft = 0;

  @override
  void initState() {
    super.initState();
    _demoCode = widget.demoCode;
    _expiresAt = DateTime.now().add(Duration(seconds: widget.expiresInSeconds));
    _resendAt = DateTime.now().add(
      Duration(seconds: widget.resendAfterSeconds),
    );
    _updateCountdown();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(_updateCountdown);
    });
  }

  void _updateCountdown() {
    _secondsLeft = _expiresAt
        .difference(DateTime.now())
        .inSeconds
        .clamp(0, 99999)
        .toInt();
    _resendSecondsLeft = _resendAt
        .difference(DateTime.now())
        .inSeconds
        .clamp(0, 99999)
        .toInt();
  }

  @override
  void dispose() {
    _timer.cancel();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = _codeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      _showMessage('Enter the 6-digit code shown above.');
      return;
    }
    final auth = context.read<AuthProvider>();
    final ok = await auth.verifyRegistrationOtp(
      email: widget.email,
      code: code,
    );
    if (!mounted) return;
    if (!ok) {
      _showMessage(auth.error ?? 'Could not verify this code.');
      return;
    }
    final user = auth.user;
    context.go(
      user?.role == UserRole.ngo && !(user?.isApproved ?? false)
          ? '/pending-verification'
          : '/donor',
    );
  }

  Future<void> _resend() async {
    if (_resendSecondsLeft > 0) return;
    final auth = context.read<AuthProvider>();
    final result = await auth.resendRegistrationOtp(widget.email);
    if (!mounted) return;
    if (result == null) {
      _showMessage(auth.error ?? 'Could not create a new code.');
      return;
    }
    _codeController.clear();
    setState(() {
      _demoCode = result['demoCode']?.toString() ?? '';
      _expiresAt = DateTime.now().add(
        Duration(seconds: _asInt(result['expiresInSeconds'], 300)),
      );
      _resendAt = DateTime.now().add(
        Duration(seconds: _asInt(result['resendAfterSeconds'], 60)),
      );
      _updateCountdown();
    });
    _showMessage('A new local demo code is ready.');
  }

  int _asInt(dynamic value, int fallback) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? fallback;

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: _demoCode));
    if (mounted) _showMessage('Code copied. Enter it in the box below.');
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = context.watch<AuthProvider>().isLoading;
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Verify your account'),
        backgroundColor: AppColors.background,
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Icon(
                          Icons.verified_user_outlined,
                          color: AppColors.primary,
                          size: 32,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'One last step',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Enter the six-digit code for ${widget.email} to finish creating your account.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            const Text(
                              'LOCAL DEMO CODE',
                              style: TextStyle(
                                color: AppColors.primaryDark,
                                fontSize: 11,
                                letterSpacing: 1.1,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SelectableText(
                                  _demoCode,
                                  style: const TextStyle(
                                    fontSize: 32,
                                    letterSpacing: 8,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Copy code',
                                  onPressed: _copyCode,
                                  icon: const Icon(Icons.copy_rounded),
                                  color: AppColors.primary,
                                ),
                              ],
                            ),
                            Text(
                              _secondsLeft > 0
                                  ? 'Expires in ${_secondsLeft ~/ 60}:${(_secondsLeft % 60).toString().padLeft(2, '0')}'
                                  : 'Code expired. Request a new one.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      TextField(
                        controller: _codeController,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        maxLength: 6,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 12,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Verification code',
                          hintText: '••••••',
                          counterText: '',
                          prefixIcon: Icon(Icons.password_rounded),
                        ),
                      ),
                      const SizedBox(height: 16),
                      AppButton(
                        label: 'Verify and create account',
                        icon: Icons.check_circle_outline_rounded,
                        isLoading: isLoading,
                        onPressed: _verify,
                      ),
                      const SizedBox(height: 14),
                      TextButton(
                        onPressed: isLoading || _resendSecondsLeft > 0
                            ? null
                            : _resend,
                        child: Text(
                          _resendSecondsLeft > 0
                              ? 'Resend code in ${_resendSecondsLeft}s'
                              : 'Request a new code',
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'This local demo does not send email or SMS. The code is displayed here and expires after 5 minutes; verification allows up to 5 attempts.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textHint,
                          height: 1.4,
                        ),
                      ),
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
