import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../screens/splash/splash_screen.dart';
import 'routes.dart';
import 'theme.dart';

class FeedTrackApp extends StatelessWidget {
  const FeedTrackApp({super.key});

  @override
  Widget build(BuildContext context) {
    final router = GoRouter(
      initialLocation: AppRoutes.splash,

      routes: [
        GoRoute(
          path: AppRoutes.splash,
          builder: (context, state) {
            return const SplashScreen();
          },
        ),
      ],
    );

    return MaterialApp.router(
      title: 'FeedTrack',

      debugShowCheckedModeBanner: false,

      theme: AppTheme.lightTheme,

      routerConfig: router,
    );
  }
}