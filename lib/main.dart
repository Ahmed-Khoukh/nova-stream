import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:media_kit/media_kit.dart';
import 'app/router.dart';
import 'core/di/service_locator.dart';
import 'core/theme/app_theme.dart';
import 'features/onboarding/logic/auth_cubit.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSize = 150;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 32 * 1024 * 1024;
  MediaKit.ensureInitialized();
  ServiceLocator.instance.init();

  runApp(const NovaStreamApp());
}

class NovaStreamApp extends StatelessWidget {
  const NovaStreamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthCubit>(
          create: (_) => AuthCubit(
            repository: ServiceLocator.instance.playlistRepository,
          )..checkSavedSession(),
        ),
      ],
      child: MaterialApp.router(
        title: 'NovaStream',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        scrollBehavior: const MaterialScrollBehavior().copyWith(
          scrollbars: false,
        ),
        routerConfig: appRouter,
        locale: const Locale('en', 'US'),
        supportedLocales: const [
          Locale('en', 'US'),
        ],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ),
    );
  }
}
