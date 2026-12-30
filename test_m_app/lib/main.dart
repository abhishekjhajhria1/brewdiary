import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'config.dart';
import 'data/auth.dart';
import 'data/base.dart';
import 'data/entries.dart';
import 'data/reminder.dart';
import 'data/settings.dart';
import 'data/wishlist.dart';
import 'ui/home_widget.dart';
import 'ui/screens/not_connected_screen.dart';
import 'ui/widgets/common.dart' show Blur, Haptics;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Prefs.init();
  // brewdiary only ever runs against its real server. Built without the address, it
  // says so plainly instead of pretending.
  if (!Config.cloud) {
    runApp(const NotConnectedApp());
    return;
  }
  await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseAnonKey);
  // Wire the stores once: auth first, then the diary + to-try list follow it.
  auth.init();
  entryStore.wire();
  wishlist.wire();
  ReminderStore.instance.restore();
  // Haptics follow the Settings switch, from the first frame on.
  void haptics() => Haptics.enabled = HapticsStore.instance.on;
  haptics();
  HapticsStore.instance.addListener(haptics);
  // Lighter glass (Settings) turns the shared blur off, from the first frame on.
  void glass() => Blur.setting.value = !GlassStore.instance.lighter;
  glass();
  GlassStore.instance.addListener(glass);
  HomeWidget.wire();

  // Phones stay upright; foldables and tablets (600dp+ on the short side) rotate freely.
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  if (view.physicalSize.shortestSide / view.devicePixelRatio < 600) {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }
  runApp(const BrewdiaryApp());
  // Ask Android for the panel's fastest refresh rate (90/120 Hz) — some phones keep
  // apps at 60 Hz unless asked. iPhones get ProMotion from Info.plist. Asked AFTER the
  // first frame is on its way, so the app never waits on the answer to appear.
  if (Platform.isAndroid) {
    FlutterDisplayMode.setHighRefreshRate().catchError((Object _) {});
  }
}
