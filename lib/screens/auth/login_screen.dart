import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import '../../config/theme/app_colors.dart';
import '../../config/theme/app_text_styles.dart';
import '../../providers/auth_provider.dart';
import '../../models/user_model.dart';
import '../../models/geo_point.dart';
import '../../services/location_service.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_input.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  UserRole? _selectedRole;
  late TabController _tabController;

  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _orgNameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();

  bool _obscure = true;
  bool _isLocating = false;
  bool _isRegistering = false;
  DonorType? _selectedDonorType;
  GeoPoint? _location;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this)
      ..addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabController.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _orgNameCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final auth = context.read<AuthProvider>();
    final ok = await auth.signIn(
      email: _emailCtrl.text.trim(),
      password: _passCtrl.text,
    );
    if (ok && mounted) {
      final user = auth.user;
      if (user != null) {
        bool roleMatches = false;
        roleMatches = user.role == _selectedRole;

        if (!roleMatches) {
          await auth.signOut();
          _error(
            'This account is not registered as a ${_selectedRole!.name.toUpperCase()}.',
          );
          return;
        }
      }
    } else if (!ok && mounted) {
      _error(auth.error ?? 'Login Failed');
    }
  }

  Future<void> _signUp() async {
    final role = _selectedRole;
    if (role == null) {
      _error('Choose an account type first.');
      return;
    }
    if (_nameCtrl.text.trim().isEmpty) {
      _error('Enter your full name.');
      return;
    }
    final email = _emailCtrl.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      _error('Enter a valid email address.');
      return;
    }
    if (_passCtrl.text.length < 8) {
      _error('Password must be at least 8 characters.');
      return;
    }
    if (_addressCtrl.text.trim().isEmpty) {
      _error('Enter your address, or use GPS.');
      return;
    }
    if (role == UserRole.donor && _selectedDonorType == null) {
      _error('Please select a donor category.');
      return;
    }
    if (role == UserRole.ngo && _orgNameCtrl.text.trim().isEmpty) {
      _error('Enter your association name.');
      return;
    }

    final auth = context.read<AuthProvider>();
    if (auth.isLoading || _isRegistering) return;
    setState(() => _isRegistering = true);
    try {
      // Donors can register with a typed address without waiting for network
      // geocoding. NGOs get a short best-effort geocode for request matching.
      var location = _location;
      if (location == null && role == UserRole.ngo) {
        try {
          location = await LocationService()
              .geocodeAddress(_addressCtrl.text.trim())
              .timeout(const Duration(seconds: 5));
        } catch (_) {
          // The account can still be created; location can be added later.
        }
      }
      final result = await auth.requestRegistrationOtp(
        name: _nameCtrl.text.trim(),
        email: email,
        password: _passCtrl.text,
        role: role,
        phone: _phoneCtrl.text.trim(),
        donorType: _selectedDonorType,
        address: _addressCtrl.text.trim(),
        organizationName: _orgNameCtrl.text.trim(),
        location: location,
      );
      if (result == null) {
        if (mounted) _error(auth.error ?? 'Could not start registration.');
        return;
      }
      if (mounted) {
        context.push(
          '/register/verify',
          extra: {
            'email': result['email'],
            'demoCode': result['demoCode'],
            'expiresInSeconds': result['expiresInSeconds'],
            'resendAfterSeconds': result['resendAfterSeconds'],
          },
        );
      }
    } finally {
      if (mounted) setState(() => _isRegistering = false);
    }
  }

  void _error(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.backgroundWarm,
                    AppColors.background,
                    AppColors.mint,
                  ],
                  stops: [0, 0.46, 1],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: _selectedRole == null
                        ? _buildRoleSelection()
                        : _buildAuthForm(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showLoginRoleChooser() async {
    final role = await showModalBottomSheet<UserRole>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Log in as', style: AppTextStyles.titleLarge),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.volunteer_activism_rounded),
                title: const Text('Donor'),
                onTap: () => Navigator.pop(sheetContext, UserRole.donor),
              ),
              ListTile(
                leading: const Icon(Icons.groups_rounded),
                title: const Text('NGO'),
                onTap: () => Navigator.pop(sheetContext, UserRole.ngo),
              ),
              ListTile(
                leading: const Icon(Icons.verified_user_rounded),
                title: const Text('Administrator'),
                onTap: () => Navigator.pop(sheetContext, UserRole.admin),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || role == null) return;
    setState(() {
      _selectedRole = role;
      _selectedDonorType = null;
      _tabController.index = 0;
    });
  }

  Widget _buildRoleSelection() {
    return Column(
      key: const ValueKey('role_selection'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Center(
          child: Container(
            width: 188,
            height: 202,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x160C2A25),
                  blurRadius: 22,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Image.asset(
                'assets/images/food_aid_logo_light.png',
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text(
          'How would you like to help?',
          textAlign: TextAlign.center,
          style: AppTextStyles.headingMedium.copyWith(
            fontSize: 25,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Choose your account type to get started.',
          textAlign: TextAlign.center,
          style: AppTextStyles.bodySmall.copyWith(fontSize: 15),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 198,
                child: _RoleCard(
                  icon: Icons.volunteer_activism_rounded,
                  label: 'Donor',
                  subtitle: 'Share surplus food with people in need.',
                  color: AppColors.primary,
                  backgroundColor: AppColors.cream,
                  iconBackground: AppColors.accent,
                  borderColor: AppColors.creamBorder,
                  onTap: () => setState(() {
                    _selectedRole = UserRole.donor;
                    _selectedDonorType = null;
                  }),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: SizedBox(
                height: 198,
                child: _RoleCard(
                  icon: Icons.groups_rounded,
                  label: 'NGO',
                  subtitle: 'Request food and support your community.',
                  color: AppColors.primary,
                  backgroundColor: AppColors.mint,
                  iconBackground: AppColors.primaryLight,
                  borderColor: AppColors.mintBorder,
                  onTap: () => setState(() => _selectedRole = UserRole.ngo),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 84,
          child: _RoleCard(
            icon: Icons.verified_user_rounded,
            label: 'Administrator',
            subtitle: 'Manage accounts and support the food network.',
            color: Colors.white,
            backgroundColor: AppColors.adminSurface,
            iconBackground: AppColors.primary,
            borderColor: AppColors.mintBorder,
            compact: true,
            onTap: () => setState(() => _selectedRole = UserRole.admin),
          ),
        ),
        const SizedBox(height: 22),
        Center(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Already have an account? ',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              TextButton(
                onPressed: _showLoginRoleChooser,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.accent,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 40),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Log in',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAuthForm() {
    final hasTabs = _selectedRole != UserRole.admin;
    final isRegister = hasTabs && _tabController.index == 1;
    final color = _roleColor(_selectedRole!);

    return Column(
      key: ValueKey(_selectedRole),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => setState(() {
                _selectedRole = null;
                _selectedDonorType = null;
                _tabController.index = 0;
              }),
            ),
            const SizedBox(width: 8),
            Text(
              _selectedRole!.name.toUpperCase(),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isRegister ? 'Create your account' : 'Welcome back',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                isRegister
                    ? 'A short verification keeps your account secure.'
                    : 'Sign in to continue as ${_selectedRole!.name}.',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: Column(
            children: [
              if (hasTabs)
                TabBar(
                  controller: _tabController,
                  tabs: const [
                    Tab(text: 'Sign In'),
                    Tab(text: 'Register'),
                  ],
                  indicatorColor: color,
                  labelColor: color,
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Sign In to Account',
                    style: TextStyle(color: color, fontWeight: FontWeight.w600),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  child: isRegister
                      ? _buildRegisterFields()
                      : _buildLoginFields(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLoginFields() {
    return Column(
      children: [
        AppInput(
          label: 'Email',
          controller: _emailCtrl,
          prefixIcon: Icons.email_outlined,
        ),
        const SizedBox(height: 16),
        AppInput(
          label: 'Password',
          controller: _passCtrl,
          prefixIcon: Icons.lock_outline,
          obscureText: _obscure,
          suffix: IconButton(
            icon: Icon(
              _obscure
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 20,
            ),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
        const SizedBox(height: 24),
        AppButton(
          label: 'Sign In',
          onPressed: _signIn,
          backgroundColor: _roleColor(_selectedRole!),
        ),
      ],
    );
  }

  Widget _buildRegisterFields() {
    final isSubmitting =
        _isRegistering || context.watch<AuthProvider>().isLoading;
    return Column(
      children: [
        AppInput(
          label: 'Full Name',
          controller: _nameCtrl,
          prefixIcon: Icons.person_outline,
        ),
        const SizedBox(height: 16),
        AppInput(
          label: 'Email',
          controller: _emailCtrl,
          prefixIcon: Icons.email_outlined,
        ),
        const SizedBox(height: 16),
        AppInput(
          label: 'Password',
          controller: _passCtrl,
          prefixIcon: Icons.lock_outline,
          obscureText: _obscure,
          suffix: IconButton(
            icon: Icon(
              _obscure
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 20,
            ),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
        const SizedBox(height: 16),
        if (_selectedRole == UserRole.donor) ...[
          const Text(
            'Donor Category',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: DonorType.values
                .map(
                  (t) => ChoiceChip(
                    label: Text(
                      t.name.toUpperCase(),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _selectedDonorType == t
                            ? Colors.white
                            : Colors.grey[700],
                      ),
                    ),
                    selected: _selectedDonorType == t,
                    selectedColor: AppColors.primary,
                    backgroundColor: AppColors.surfaceVariant,
                    showCheckmark: false,
                    onSelected: (selected) {
                      setState(() => _selectedDonorType = selected ? t : null);
                    },
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 16),
        ],
        if (_selectedRole == UserRole.ngo) ...[
          AppInput(
            label: 'Organization Name',
            controller: _orgNameCtrl,
            prefixIcon: Icons.business,
          ),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Expanded(
              child: AppButton(
                label: _isLocating ? 'Getting GPS...' : 'Use GPS',
                onPressed: (_isLocating || isSubmitting)
                    ? null
                    : _detectLocation,
                backgroundColor: AppColors.surfaceVariant,
                foregroundColor: AppColors.primaryDark,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppInput(label: 'Address', controller: _addressCtrl),
            ),
          ],
        ),
        const SizedBox(height: 24),
        AppButton(
          label: isSubmitting ? 'Creating account...' : 'Register',
          onPressed: isSubmitting ? null : _signUp,
          isLoading: isSubmitting,
          backgroundColor: _roleColor(_selectedRole!),
        ),
      ],
    );
  }

  Future<void> _detectLocation() async {
    if (_isLocating || _isRegistering || !mounted) return;
    setState(() => _isLocating = true);
    try {
      final loc = LocationService();
      final pos = await loc.getCurrentPosition().timeout(
        const Duration(seconds: 15),
      );
      if (pos == null) {
        if (mounted) {
          _error('GPS is unavailable. You can enter your address manually.');
        }
        return;
      }

      final point = GeoPoint(pos.latitude, pos.longitude);
      final addr = await loc
          .reverseGeocode(point)
          .timeout(const Duration(seconds: 6), onTimeout: () => null);
      if (mounted) {
        setState(() {
          _location = point;
          _addressCtrl.text = addr ?? '${pos.latitude}, ${pos.longitude}';
        });
      }
    } catch (_) {
      if (mounted) {
        _error('Could not get GPS. Enter your address manually and continue.');
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Color _roleColor(UserRole role) {
    switch (role) {
      case UserRole.admin:
        return AppColors.primaryDark;
      case UserRole.ngo:
        return AppColors.secondary;
      case UserRole.donor:
        return AppColors.primary;
    }
  }
}

class _RoleCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final Color backgroundColor;
  final Color iconBackground;
  final Color borderColor;
  final VoidCallback onTap;
  final bool compact;

  const _RoleCard({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.backgroundColor,
    required this.iconBackground,
    required this.borderColor,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(compact ? 30 : 28);
    return Material(
      color: backgroundColor,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 16 : 15,
            vertical: compact ? 13 : 16,
          ),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: borderColor, width: 1.5),
          ),
          child: compact
              ? Row(
                  children: [
                    _buildIconTile(54),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              color: color == Colors.white
                                  ? AppColors.textPrimary
                                  : color,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodySmall.copyWith(
                              fontSize: 13,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    _buildArrow(),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildIconTile(52),
                    const SizedBox(height: 10),
                    Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Expanded(
                      child: Text(
                        subtitle,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodySmall.copyWith(
                          fontSize: 14,
                          height: 1.3,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: _buildArrow(),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildIconTile(double size) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: iconBackground,
      borderRadius: BorderRadius.circular(compact ? 20 : 19),
    ),
    child: Icon(
      icon,
      color: color == Colors.white ? Colors.white : AppColors.primary,
      size: compact ? 29 : 30,
    ),
  );

  Widget _buildArrow() => Container(
    width: 38,
    height: 38,
    decoration: const BoxDecoration(
      color: AppColors.primary,
      shape: BoxShape.circle,
    ),
    child: const Icon(
      Icons.arrow_forward_rounded,
      color: Colors.white,
      size: 24,
    ),
  );
}
