// A new ticket on the bar's or the kitchen's screen chimes, as well as buzzing — a tablet
// on the pass is heard before it's seen. The phone's own notification sound on Android,
// the system "new message" sound on iPhone; both stay quiet in silent mode. On by
// default, switched per station on this device (the chip on the station screen).
// MainActivity / AppDelegate answer it on the same small channel as keeping the screen on.
import 'package:flutter/services.dart';

import '../data/prefs.dart';

const _channel = MethodChannel('brewdiary/awake');

String _key(String venueId, String station) => 'chime.$venueId.$station';

/// Does this device chime for a new ticket at this station?
bool ticketChime(String venueId, String station) => Prefs.getString(_key(venueId, station)) != '0';

Future<void> setTicketChime(String venueId, String station, bool on) => Prefs.setString(_key(venueId, station), on ? '1' : '0');

/// How many times it chimed (tests).
int debugChimes = 0;

Future<void> chime() async {
  debugChimes++;
  try {
    await _channel.invokeMethod<void>('chime');
  } catch (_) {
    // A test, or a platform without the channel: the buzz still comes.
  }
}
