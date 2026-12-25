import 'package:flutter/foundation.dart';
import 'package:locate_now/locate_now.dart';
import 'package:material_ui/material_ui.dart';

import 'pages/background_page.dart';
import 'pages/compass_page.dart';
import 'pages/nearby_page.dart';
import 'pages/track_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Send failures to your logger or crash reporter; they never hold coordinates.
  LocateNow.onError = (LocationException e) => debugPrint('$e');
  // Background events need a handler on every start (not available on web).
  if (!kIsWeb) {
    try {
      await LocateNow.registerBackgroundHandler(onBackgroundEvents);
    } on LocationException catch (e) {
      debugPrint('Background handler not registered: $e');
    }
  }
  runApp(const ExampleApp());
}

/// One page per kind of app that uses location.
class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key});

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  int _page = 0;

  static const List<Widget> _pages = <Widget>[
    NearbyPage(),
    TrackPage(),
    BackgroundPage(),
    CompassPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'locate_now',
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      home: Scaffold(
        appBar: AppBar(title: const Text('locate_now')),
        body: SafeArea(child: _pages[_page]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _page,
          onDestinationSelected: (int i) => setState(() => _page = i),
          destinations: const <NavigationDestination>[
            NavigationDestination(icon: Icon(Icons.place), label: 'Nearby'),
            NavigationDestination(icon: Icon(Icons.route), label: 'Track'),
            NavigationDestination(
              icon: Icon(Icons.work_history),
              label: 'Background',
            ),
            NavigationDestination(icon: Icon(Icons.explore), label: 'Compass'),
          ],
        ),
      ),
    );
  }
}
