import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'providers/admin_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/connection_provider.dart';
import 'providers/donation_provider.dart';
import 'providers/emergency_provider.dart';
import 'services/api_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final apiService = ApiService();
  runApp(
    MultiProvider(
      providers: [
        Provider<ApiService>.value(value: apiService),
        ChangeNotifierProvider(create: (_) => ConnectionProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider(apiService)),
        ChangeNotifierProvider(create: (_) => DonationProvider(apiService)),
        ChangeNotifierProvider(create: (_) => EmergencyProvider(apiService)),
        ChangeNotifierProvider(create: (_) => AdminProvider(apiService)),
      ],
      child: const FoodAidApp(),
    ),
  );
}
