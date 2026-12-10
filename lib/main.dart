import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'api/api_client.dart';
import 'app/app.dart';
import 'offline/offline_runtime.dart';
import 'providers/auth_provider.dart';
import 'repositories/auth_repository.dart';
import 'services/api_health_service.dart';
import 'services/auth_service.dart';
import 'services/storage_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = StorageService();
  final client = ApiClient(storageService: storage);
  final health = ApiHealthService(apiClient: client);
  final auth = AuthService(
    apiClient: client,
    storageService: storage,
    offlineProfiles: true,
  );

  runApp(
    MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: client),
        ChangeNotifierProvider(
          create: (_) => AuthProvider(
            authRepository: AuthRepository(
              authService: auth,
              apiHealthService: health,
            ),
          ),
        ),
      ],
      child: OfflineRuntime(
        authService: auth,
        healthService: health,
        child: const FeedTrackApp(),
      ),
    ),
  );
}
