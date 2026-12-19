import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tv_focusable.dart';
import '../logic/auth_cubit.dart';
import '../logic/auth_state.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  int _selectedTab = 0; // 0: Xtream, 1: M3U, 2: Demo
  bool _obscurePassword = true;

  // Form Controllers
  final _serverUrlController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _m3uNameController = TextEditingController(text: 'My Playlist');
  final _m3uUrlController = TextEditingController();

  @override
  void dispose() {
    _serverUrlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _m3uNameController.dispose();
    _m3uUrlController.dispose();
    super.dispose();
  }

  void _submitXtream() {
    final server = _serverUrlController.text.trim();
    final user = _usernameController.text.trim();
    final pass = _passwordController.text.trim();

    if (server.isEmpty || user.isEmpty || pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please fill all Xtream credentials fields.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    context.read<AuthCubit>().loginXtream(
          serverUrl: server,
          username: user,
          password: pass,
        );
  }

  void _submitM3u() {
    final name = _m3uNameController.text.trim();
    final url = _m3uUrlController.text.trim();

    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid M3U playlist URL.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    context.read<AuthCubit>().ingestM3u(
          name: name.isEmpty ? 'My Playlist' : name,
          contentOrUrl: url,
          isUrl: true,
        );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: BlocConsumer<AuthCubit, AuthState>(
        listener: (context, state) {
          if (state is AuthSuccess) {
            context.go('/dashboard');
          } else if (state is AuthFailure) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(state.errorMessage),
                backgroundColor: AppColors.error,
              ),
            );
          }
        },
        builder: (context, state) {
          final isLoading = state is AuthLoading;
          final loadingMessage = state is AuthLoading ? state.statusMessage : '';

          final screenWidth = MediaQuery.sizeOf(context).width;
          final hPadding = screenWidth < 400 ? 16.0 : 32.0;
          final canPop = Navigator.of(context).canPop();

          return SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: hPadding, vertical: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (canPop) ...[
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: TvBackButton(),
                        ),
                        const SizedBox(height: 8),
                      ],
                      // App Logo & Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: AppColors.primary, width: 1.5),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14.5),
                              child: Image.asset(
                                'assets/icon/app_icon.png',
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          const Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'NovaStream',
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Cinema-Grade Multi-Platform Player',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: AppColors.textSecondary,
                                    ),
                                    maxLines: 1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 32),

                      // Tab Switcher Row
                      IgnorePointer(
                        ignoring: isLoading,
                        child: ExcludeFocus(
                          excluding: isLoading,
                          child: Opacity(
                            opacity: isLoading ? 0.5 : 1.0,
                            child: Row(
                              children: [
                                Expanded(
                                  child: _TabButton(
                                    title: 'Xtream Codes',
                                    icon: Icons.vpn_key,
                                    isSelected: _selectedTab == 0,
                                    autofocus: true,
                                    onTap: () => setState(() => _selectedTab = 0),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _TabButton(
                                    title: 'M3U URL',
                                    icon: Icons.playlist_play,
                                    isSelected: _selectedTab == 1,
                                    onTap: () => setState(() => _selectedTab = 1),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _TabButton(
                                    title: 'Free Demo',
                                    icon: Icons.bolt,
                                    isSelected: _selectedTab == 2,
                                    onTap: () => setState(() => _selectedTab = 2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Active Tab Content Card
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: isLoading
                            ? _LoadingView(message: loadingMessage)
                            : (_selectedTab == 0
                                ? _XtreamForm(
                                    serverController: _serverUrlController,
                                    userController: _usernameController,
                                    passController: _passwordController,
                                    obscurePassword: _obscurePassword,
                                    onTogglePassword: () => setState(() => _obscurePassword = !_obscurePassword),
                                    onSubmit: _submitXtream,
                                  )
                                : (_selectedTab == 1
                                    ? _M3uForm(
                                        nameController: _m3uNameController,
                                        urlController: _m3uUrlController,
                                        onSubmit: _submitM3u,
                                      )
                                    : _FreeDemoView(
                                        onStart: () => context.read<AuthCubit>().loadFreeDemo(),
                                      ))),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  final String title;
  final IconData icon;
  final bool isSelected;
  final bool autofocus;
  final VoidCallback onTap;

  const _TabButton({
    required this.title,
    required this.icon,
    required this.isSelected,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onPressed: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.surfaceHighlight : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: isSelected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                style: TextStyle(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? AppColors.textPrimary : AppColors.textSecondary,
                  fontSize: 13,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _XtreamForm extends StatelessWidget {
  final TextEditingController serverController;
  final TextEditingController userController;
  final TextEditingController passController;
  final bool obscurePassword;
  final VoidCallback onTogglePassword;
  final VoidCallback onSubmit;

  const _XtreamForm({
    required this.serverController,
    required this.userController,
    required this.passController,
    required this.obscurePassword,
    required this.onTogglePassword,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CustomTextField(
          controller: serverController,
          label: 'Server URL',
          hint: 'http://domain.com:8080',
          icon: Icons.dns,
          onSubmitted: () => FocusScope.of(context).focusInDirection(TraversalDirection.down),
        ),
        const SizedBox(height: 16),
        _CustomTextField(
          controller: userController,
          label: 'Username',
          hint: 'Enter your IPTV username',
          icon: Icons.person,
          onSubmitted: () => FocusScope.of(context).focusInDirection(TraversalDirection.down),
        ),
        const SizedBox(height: 16),
        _CustomTextField(
          controller: passController,
          label: 'Password',
          hint: 'Enter your IPTV password',
          icon: Icons.lock,
          obscureText: obscurePassword,
          suffixIcon: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Tooltip(
              message: obscurePassword ? 'Show password' : 'Hide password',
              child: TvFocusable(
                borderRadius: BorderRadius.circular(18),
                color: Colors.transparent,
                padding: const EdgeInsets.all(6),
                onPressed: onTogglePassword,
                child: Icon(
                  obscurePassword ? Icons.visibility_off : Icons.visibility,
                  color: AppColors.textSecondary,
                  size: 20,
                ),
              ),
            ),
          ),
          textInputAction: TextInputAction.done,
          onSubmitted: onSubmit,
        ),
        const SizedBox(height: 24),
        _PrimaryActionButton(
          icon: Icons.login,
          label: 'Connect to Server',
          onPressed: onSubmit,
        ),
      ],
    );
  }
}

class _M3uForm extends StatelessWidget {
  final TextEditingController nameController;
  final TextEditingController urlController;
  final VoidCallback onSubmit;

  const _M3uForm({
    required this.nameController,
    required this.urlController,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CustomTextField(
          controller: nameController,
          label: 'Playlist Name',
          hint: 'e.g. Sports & Cinema',
          icon: Icons.bookmark,
          onSubmitted: () => FocusScope.of(context).focusInDirection(TraversalDirection.down),
        ),
        const SizedBox(height: 16),
        _CustomTextField(
          controller: urlController,
          label: 'M3U / M3U8 URL',
          hint: 'https://example.com/playlist.m3u',
          icon: Icons.link,
          onSubmitted: onSubmit,
        ),
        const SizedBox(height: 24),
        _PrimaryActionButton(
          icon: Icons.download,
          label: 'Ingest Playlist',
          onPressed: onSubmit,
        ),
      ],
    );
  }
}

class _FreeDemoView extends StatelessWidget {
  final VoidCallback onStart;

  const _FreeDemoView({required this.onStart});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Icon(Icons.stars, size: 56, color: AppColors.primary),
        const SizedBox(height: 12),
        const Text(
          'Instant Free Legal Streaming',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Enjoy verified free-to-air international news (Al Jazeera, DW, France 24), sports (Red Bull TV), and 4K open-source cinema with zero setup.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 24),
        _PrimaryActionButton(
          icon: Icons.play_circle_fill,
          label: 'Launch Free Demo Mode',
          autofocus: true,
          onPressed: onStart,
        ),
      ],
    );
  }
}

class _PrimaryActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;

  const _PrimaryActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onPressed: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingView extends StatelessWidget {
  final String message;

  const _LoadingView({required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          const CircularProgressIndicator(color: AppColors.primary),
          const SizedBox(height: 20),
          Text(
            message.isNotEmpty ? message : 'Processing stream data...',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Offloading to background isolate to avoid UI stutter.',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final bool obscureText;
  final Widget? suffixIcon;
  final TextInputAction textInputAction;
  final VoidCallback? onSubmitted;

  const _CustomTextField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.obscureText = false,
    this.suffixIcon,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        TvTextField(
          controller: controller,
          obscureText: obscureText,
          textInputAction: textInputAction,
          hintText: hint,
          prefixIcon: Icon(icon, color: AppColors.textSecondary, size: 20),
          suffixIcon: suffixIcon,
          onSubmitted: onSubmitted,
        ),
      ],
    );
  }
}
