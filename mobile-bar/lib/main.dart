import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'app.dart';
import 'config.dart';
import 'data/backend.dart';
import 'data/prefs.dart';
import 'data/session.dart';
import 'data/settings.dart';
import 'data/supabase_backend.dart';
import 'ui/screens/not_connected_screen.dart';
import 'ui/widgets/common.dart' show Blur, Haptics;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.init();
  // The app only ever runs against the real server. Built without its address, it says
  // so plainly instead of pretending.
  if (!Config.cloud) {
    runApp(const NotConnectedApp());
    return;
  }
  await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseAnonKey);
  Backend.use(SupabaseBackend());
  await Session.instance.restore();
  // Haptics follow the switch on More, from the first frame on.
  void haptics() => Haptics.enabled = HapticsStore.instance.on;
  haptics();
  HapticsStore.instance.addListener(haptics);
  // Lighter glass (More) turns the shared blur off, from the first frame on.
  void glass() => Blur.setting.value = !GlassStore.instance.lighter;
  glass();
  GlassStore.instance.addListener(glass);

  // Phones stay upright; tablets (600dp+ on the short side) rotate — a bar or kitchen
  // screen runs landscape.
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  if (view.physicalSize.shortestSide / view.devicePixelRatio < 600) {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
  runApp(const BarApp());
  // The panel's fastest refresh rate (90/120 Hz), asked after the first frame is on its
  // way so the app never waits on the answer to appear.
  if (Platform.isAndroid) {
    FlutterDisplayMode.setHighRefreshRate().catchError((Object _) {});
  }
}
