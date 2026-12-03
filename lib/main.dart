import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

const String _defaultOrsApiKey =
    'eyJvcmciOiI1YjNjZTM1OTc4NTExMTAwMDFjZjYyNDgiLCJpZCI6ImUyMDU0YWIwZTg4ZDRkNTA4MTNmNjZjYjgyNmRlMmZlIiwiaCI6Im11cm11cjY0In0=';

const String _orsApiKey = String.fromEnvironment(
  'ORS_API_KEY',
  defaultValue: _defaultOrsApiKey,
);

const LatLng _unnCenter = LatLng(6.8638, 7.4090);
const Color _unnGreenDark = Color(0xFF1B5E20);
const Color _unnGreen = Color(0xFF2E7D32);
const Color _unnGreenSoft = Color(0xFFE8F5E9);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const UNNCampusNavigationApp());
}

class UNNCampusNavigationApp extends StatelessWidget {
  const UNNCampusNavigationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UNN Campus Navigation',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _unnGreen,
          primary: _unnGreen,
          secondary: _unnGreenDark,
          surface: const Color(0xFFFAFDF9),
        ),
        scaffoldBackgroundColor: const Color(0xFFF6FAF6),
        appBarTheme: const AppBarTheme(
          backgroundColor: _unnGreen,
          foregroundColor: Colors.white,
          elevation: 1,
        ),
      ),
      home: const _UNNSplashScreen(),
    );
  }
}

class _UNNSplashScreen extends StatefulWidget {
  const _UNNSplashScreen();

  @override
  State<_UNNSplashScreen> createState() => _UNNSplashScreenState();
}

class _UNNSplashScreenState extends State<_UNNSplashScreen> {
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();
    _navTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      unawaited(
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const UNNHomeScreen()),
        ),
      );
    });
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _unnGreen,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 148,
                  height: 148,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black26,
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipOval(
                    child: Image.asset(
                      'assets/unn_logo.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.school,
                        size: 64,
                        color: _unnGreen,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  'UNN Campus Navigation',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'University of Nigeria, Nsukka',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Color(0xFFE8F5E9),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum LocationCategory {
  all('All'),
  landmark('Landmarks'),
  faculty('Faculties'),
  department('Departments'),
  hostel('Hostels'),
  restaurant('Eateries'),
  hospital('Medical');

  final String label;
  const LocationCategory(this.label);
}

enum TravelProfile {
  walking('foot-walking', 'Walking', Icons.directions_walk, 1.35),
  driving('driving-car', 'Driving', Icons.directions_car, 8.5);

  final String orsProfile;
  final String label;
  final IconData icon;
  final double fallbackMetersPerSec;
  const TravelProfile(
    this.orsProfile,
    this.label,
    this.icon,
    this.fallbackMetersPerSec,
  );
}

class CampusLocation {
  final String name;
  final String description;
  final LatLng position;
  final IconData icon;
  final LocationCategory category;
  final bool isDynamicMapResult;

  const CampusLocation({
    required this.name,
    required this.description,
    required this.position,
    required this.icon,
    required this.category,
    this.isDynamicMapResult = false,
  });
}

class RouteInfo {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final bool isOfflineFallback;

  const RouteInfo({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    this.isOfflineFallback = false,
  });

  String get formattedDistance {
    if (distanceMeters >= 1000) {
      return '${(distanceMeters / 1000).toStringAsFixed(2)} km';
    }
    return '${distanceMeters.round()} m';
  }

  String get formattedDuration {
    final totalMinutes = math.max(1, (durationSeconds / 60).round());
    if (totalMinutes >= 60) {
      final hours = totalMinutes ~/ 60;
      final mins = totalMinutes % 60;
      return '${hours}h ${mins}m';
    }
    return '$totalMinutes min';
  }
}

class VoiceGuidanceController {
  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  bool enabled = true;

  Future<bool> _ensureReady() async {
    if (_initialized) return true;
    try {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setLanguage('en-NG');
      await _tts.setSpeechRate(0.48);
      await _tts.setPitch(1.0);
      _initialized = true;
      return true;
    } catch (_) {
      try {
        await _tts.setLanguage('en-US');
        await _tts.setSpeechRate(0.48);
        await _tts.setPitch(1.0);
        _initialized = true;
        return true;
      } catch (e) {
        debugPrint('TTS initialization error: $e');
        return false;
      }
    }
  }

  Future<void> speak(String text, {bool force = true}) async {
    if (!enabled && !force) return;
    final clean = text.trim();
    if (clean.isEmpty) return;

    try {
      final ready = await _ensureReady();
      if (!ready) return;
      await _tts.stop();
      await _tts.speak(clean);
    } catch (e) {
      debugPrint('TTS speak error: $e');
    }
  }

  Future<void> stop() async {
    try {
      if (_initialized) {
        await _tts.stop();
      }
    } catch (e) {
      debugPrint('TTS stop error: $e');
    }
  }

  void dispose() {
    unawaited(stop());
  }
}

String describeOriginLabel(LatLng? currentUserPos) {
  final ref = currentUserPos ?? _unnCenter;
  const dist = Distance();
  CampusLocation nearest = campusLocations.first;
  double bestMeters = dist.as(LengthUnit.Meter, ref, nearest.position);

  for (final loc in campusLocations.skip(1)) {
    final d = dist.as(LengthUnit.Meter, ref, loc.position);
    if (d < bestMeters) {
      bestMeters = d;
      nearest = loc;
    }
  }

  if (bestMeters <= 35) {
    return 'at ${nearest.name}';
  }
  return 'near ${nearest.name}, about ${bestMeters.round()} meters away';
}

double calculateBearingDeg(LatLng from, LatLng to) {
  final lat1 = from.latitude * math.pi / 180.0;
  final lat2 = to.latitude * math.pi / 180.0;
  final dLon = (to.longitude - from.longitude) * math.pi / 180.0;

  final y = math.sin(dLon) * math.cos(lat2);
  final x = math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  return (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;
}

String describeCompassHeading(double bearingDeg) {
  if (bearingDeg >= 337.5 || bearingDeg < 22.5) return 'North';
  if (bearingDeg < 67.5) return 'Northeast';
  if (bearingDeg < 112.5) return 'East';
  if (bearingDeg < 157.5) return 'Southeast';
  if (bearingDeg < 202.5) return 'South';
  if (bearingDeg < 247.5) return 'Southwest';
  if (bearingDeg < 292.5) return 'West';
  return 'Northwest';
}

String describeTurnOrDirection({
  required LatLng prevPos,
  required LatLng currentPos,
  required LatLng targetPos,
  required double? previousTargetBearingDeg,
}) {
  final movedMeters =
      const Distance().as(LengthUnit.Meter, prevPos, currentPos);
  final newTargetBearing = calculateBearingDeg(currentPos, targetPos);

  if (movedMeters < 5 || previousTargetBearingDeg == null) {
    return 'Head ${describeCompassHeading(newTargetBearing)}';
  }

  double delta = newTargetBearing - previousTargetBearingDeg;
  if (delta > 180) delta -= 360;
  if (delta < -180) delta += 360;

  if (delta.abs() < 18) {
    return 'Continue straight';
  } else if (delta >= 18 && delta < 55) {
    return 'Bear slightly right';
  } else if (delta >= 55 && delta <= 135) {
    return 'Turn right';
  } else if (delta > 135) {
    return 'Turn around toward your right';
  } else if (delta <= -18 && delta > -55) {
    return 'Bear slightly left';
  } else if (delta <= -55 && delta >= -135) {
    return 'Turn left';
  } else {
    return 'Turn around toward your left';
  }
}

const List<CampusLocation> campusLocations = [
  CampusLocation(
    name: 'Nnamdi Azikiwe Library',
    description: 'Main university library & study hub (Nsukka Campus).',
    position: LatLng(6.86419, 7.40856),
    icon: Icons.local_library,
    category: LocationCategory.landmark,
  ),
  CampusLocation(
    name: 'UNN Main Gate',
    description: 'Main entrance gate on Nsukka Main Campus.',
    position: LatLng(6.8655, 7.4050),
    icon: Icons.location_on,
    category: LocationCategory.landmark,
  ),
  CampusLocation(
    name: 'Administrative Building',
    description: 'Central university administration & registry.',
    position: LatLng(6.8632, 7.4088),
    icon: Icons.account_balance,
    category: LocationCategory.landmark,
  ),
  CampusLocation(
    name: 'Student Union Building (SUB)',
    description: 'Central student activities & union hub.',
    position: LatLng(6.86206, 7.41193),
    icon: Icons.groups,
    category: LocationCategory.landmark,
  ),
  CampusLocation(
    name: 'Faculty of Agriculture',
    description: '2,251 students • Agriculture & farm sciences faculty.',
    position: LatLng(6.8635, 7.4076),
    icon: Icons.eco,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Agricultural Economics',
    description: 'Dept. of Agricultural Economics • Faculty of Agriculture.',
    position: LatLng(6.8636, 7.4075),
    icon: Icons.trending_up,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Agricultural Extension',
    description: 'Dept. of Agricultural Extension • Faculty of Agriculture.',
    position: LatLng(6.8637, 7.4077),
    icon: Icons.diversity_3,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Animal Science',
    description: 'Dept. of Animal Science • Faculty of Agriculture.',
    position: LatLng(6.8634, 7.4078),
    icon: Icons.pets,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Crop Science',
    description: 'Dept. of Crop Science • Faculty of Agriculture.',
    position: LatLng(6.8635, 7.4074),
    icon: Icons.grass,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Food Science and Technology',
    description: 'Dept. of Food Science and Technology • Faculty of Agriculture.',
    position: LatLng(6.8638, 7.4073),
    icon: Icons.restaurant_menu,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Home Science, Nutrition and Dietetics',
    description:
        'Dept. of Home Science, Nutrition and Dietetics • Faculty of Agriculture.',
    position: LatLng(6.8639, 7.4075),
    icon: Icons.health_and_safety,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Soil Science',
    description: 'Dept. of Soil Science • Faculty of Agriculture.',
    position: LatLng(6.8633, 7.4076),
    icon: Icons.terrain,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Faculty of Arts',
    description: '2,391 students • Humanities & arts faculty.',
    position: LatLng(6.8648, 7.4084),
    icon: Icons.menu_book,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Archeology and Tourism',
    description: 'Dept. of Archeology and Tourism • Faculty of Arts.',
    position: LatLng(6.8650, 7.4082),
    icon: Icons.museum,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'English and Literary Studies',
    description: 'Dept. of English and Literary Studies • Faculty of Arts.',
    position: LatLng(6.8647, 7.4085),
    icon: Icons.auto_stories,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Fine and Applied Arts',
    description: 'Dept. of Fine and Applied Arts • Faculty of Arts.',
    position: LatLng(6.8651, 7.4081),
    icon: Icons.palette,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Foreign Languages and Literature',
    description: 'Dept. of Foreign Languages and Literature • Faculty of Arts.',
    position: LatLng(6.8646, 7.4083),
    icon: Icons.translate,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'History and International Studies',
    description: 'Dept. of History and International Studies • Faculty of Arts.',
    position: LatLng(6.8649, 7.4086),
    icon: Icons.public,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Linguistics and Nigerian Languages',
    description: 'Dept. of Linguistics and Nigerian Languages • Faculty of Arts.',
    position: LatLng(6.8645, 7.4085),
    icon: Icons.record_voice_over,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Mass Communication',
    description: 'Dept. of Mass Communication • Faculty of Arts.',
    position: LatLng(6.8650, 7.4087),
    icon: Icons.podcasts,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Music',
    description: 'Dept. of Music • Faculty of Arts.',
    position: LatLng(6.8652, 7.4084),
    icon: Icons.music_note,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Theatre and Film Studies',
    description: 'Dept. of Theatre and Film Studies • Faculty of Arts.',
    position: LatLng(6.8644, 7.4082),
    icon: Icons.theaters,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Faculty of Biological Sciences',
    description: '2,315 students • Life & biological sciences faculty.',
    position: LatLng(6.8654, 7.4090),
    icon: Icons.biotech,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Biochemistry',
    description: 'Dept. of Biochemistry • Faculty of Biological Sciences.',
    position: LatLng(6.8655, 7.4089),
    icon: Icons.science,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Botany',
    description: 'Dept. of Botany • Faculty of Biological Sciences.',
    position: LatLng(6.8653, 7.4091),
    icon: Icons.park,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Microbiology',
    description: 'Dept. of Microbiology • Faculty of Biological Sciences.',
    position: LatLng(6.8656, 7.4092),
    icon: Icons.coronavirus,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Zoology',
    description: 'Dept. of Zoology • Faculty of Biological Sciences.',
    position: LatLng(6.8652, 7.4088),
    icon: Icons.pets,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Faculty of Education',
    description: '3,864 students • Teacher education & pedagogy faculty.',
    position: LatLng(6.8645, 7.4071),
    icon: Icons.school,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Adult Education and Extra-Mural Studies',
    description:
        'Dept. of Adult Education and Extra-Mural Studies • Faculty of Education.',
    position: LatLng(6.8646, 7.4070),
    icon: Icons.menu_book,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Arts Education',
    description: 'Dept. of Arts Education • Faculty of Education.',
    position: LatLng(6.8644, 7.4072),
    icon: Icons.palette,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Educational Foundations',
    description: 'Dept. of Educational Foundations • Faculty of Education.',
    position: LatLng(6.8647, 7.4073),
    icon: Icons.account_balance,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Health and Physical Education',
    description: 'Dept. of Health and Physical Education • Faculty of Education.',
    position: LatLng(6.8643, 7.4069),
    icon: Icons.sports_soccer,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Library and Information Science',
    description:
        'Dept. of Library and Information Science • Faculty of Education.',
    position: LatLng(6.8648, 7.4071),
    icon: Icons.local_library,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Science Education',
    description: 'Dept. of Science Education • Faculty of Education.',
    position: LatLng(6.8642, 7.4073),
    icon: Icons.science,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Social Sciences Education',
    description: 'Dept. of Social Sciences Education • Faculty of Education.',
    position: LatLng(6.8649, 7.4074),
    icon: Icons.groups,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Vocational Teacher Education',
    description: 'Dept. of Vocational Teacher Education • Faculty of Education.',
    position: LatLng(6.8638, 7.4074),
    icon: Icons.precision_manufacturing,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Faculty of Engineering',
    description: '2,579 students • Engineering complex & laboratories.',
    position: LatLng(6.8630, 7.4080),
    icon: Icons.engineering,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Agricultural and Bioresources Engineering',
    description:
        'Dept. of Agricultural and Bioresources Engineering • Faculty of Engineering.',
    position: LatLng(6.8631, 7.4079),
    icon: Icons.agriculture,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Civil Engineering',
    description: 'Dept. of Civil Engineering • Faculty of Engineering.',
    position: LatLng(6.8629, 7.4081),
    icon: Icons.foundation,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Electrical Engineering',
    description: 'Dept. of Electrical Engineering • Faculty of Engineering.',
    position: LatLng(6.8628, 7.4078),
    icon: Icons.bolt,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Electronic Engineering',
    description: 'Dept. of Electronic Engineering • Faculty of Engineering.',
    position: LatLng(6.8632, 7.4083),
    icon: Icons.memory,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Mechanical Engineering',
    description: 'Dept. of Mechanical Engineering • Faculty of Engineering.',
    position: LatLng(6.8631, 7.4077),
    icon: Icons.settings,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Metallurgical and Materials Engineering',
    description:
        'Dept. of Metallurgical and Materials Engineering • Faculty of Engineering.',
    position: LatLng(6.8633, 7.4082),
    icon: Icons.precision_manufacturing,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Faculty of Pharmaceutical Sciences',
    description: '1,241 students • Pharmacy building & faculty.',
    position: LatLng(6.86394, 7.40991),
    icon: Icons.medication,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Clinical Pharmacy and Pharmacy Management',
    description: 'Dept. of Clinical Pharmacy and Pharmacy Management.',
    position: LatLng(6.8640, 7.4098),
    icon: Icons.local_pharmacy,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Pharmaceutical Chemistry and Industrial Pharmacy',
    description: 'Dept. of Pharmaceutical Chemistry and Industrial Pharmacy.',
    position: LatLng(6.8638, 7.4100),
    icon: Icons.science,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Pharmaceutical Technology and Industrial Pharmacy',
    description: 'Dept. of Pharmaceutical Technology and Industrial Pharmacy.',
    position: LatLng(6.8641, 7.4101),
    icon: Icons.biotech,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Pharmaceutics',
    description: 'Dept. of Pharmaceutics • Faculty of Pharmaceutical Sciences.',
    position: LatLng(6.8637, 7.4097),
    icon: Icons.medication_liquid,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Pharmacognosy',
    description: 'Dept. of Pharmacognosy • Faculty of Pharmaceutical Sciences.',
    position: LatLng(6.8642, 7.4096),
    icon: Icons.eco,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Faculty of Physical Sciences',
    description: '3,991 students • Physical & mathematical sciences faculty.',
    position: LatLng(6.8646, 7.4089),
    icon: Icons.hub,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Computer Science',
    description: 'Dept. of Computer Science • Faculty of Physical Sciences.',
    position: LatLng(6.8647, 7.4088),
    icon: Icons.computer,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Geology',
    description: 'Dept. of Geology • Faculty of Physical Sciences.',
    position: LatLng(6.8645, 7.4090),
    icon: Icons.landscape,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Mathematics',
    description: 'Dept. of Mathematics • Faculty of Physical Sciences.',
    position: LatLng(6.8648, 7.4091),
    icon: Icons.calculate,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Physics and Astronomy',
    description: 'Dept. of Physics and Astronomy • Faculty of Physical Sciences.',
    position: LatLng(6.8644, 7.4087),
    icon: Icons.wb_sunny,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Pure and Industrial Chemistry',
    description:
        'Dept. of Pure and Industrial Chemistry • Faculty of Physical Sciences.',
    position: LatLng(6.8649, 7.4089),
    icon: Icons.science,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Statistics',
    description: 'Dept. of Statistics • Faculty of Physical Sciences.',
    position: LatLng(6.8643, 7.4092),
    icon: Icons.bar_chart,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Faculty of Social Sciences',
    description: '2,551 students • Social & behavioral sciences faculty.',
    position: LatLng(6.8628, 7.4082),
    icon: Icons.groups,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Economics',
    description: 'Dept. of Economics • Faculty of Social Sciences.',
    position: LatLng(6.8627, 7.4081),
    icon: Icons.show_chart,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Geography',
    description: 'Dept. of Geography • Faculty of Social Sciences.',
    position: LatLng(6.8626, 7.4083),
    icon: Icons.map,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Philosophy',
    description: 'Dept. of Philosophy • Faculty of Social Sciences.',
    position: LatLng(6.8629, 7.4084),
    icon: Icons.psychology_alt,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Political Science',
    description: 'Dept. of Political Science • Faculty of Social Sciences.',
    position: LatLng(6.8625, 7.4080),
    icon: Icons.account_balance,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Psychology',
    description: 'Dept. of Psychology • Faculty of Social Sciences.',
    position: LatLng(6.8630, 7.4079),
    icon: Icons.psychology,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Public Administration and Local Government',
    description: 'Dept. of Public Administration and Local Government.',
    position: LatLng(6.8624, 7.4085),
    icon: Icons.apartment,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Religion',
    description: 'Dept. of Religion • Faculty of Social Sciences.',
    position: LatLng(6.8631, 7.4083),
    icon: Icons.church,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Social Work',
    description: 'Dept. of Social Work • Faculty of Social Sciences.',
    position: LatLng(6.8623, 7.4081),
    icon: Icons.volunteer_activism,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Sociology/Anthropology',
    description: 'Dept. of Sociology/Anthropology • Faculty of Social Sciences.',
    position: LatLng(6.8632, 7.4080),
    icon: Icons.people,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Faculty of Veterinary Medicine',
    description: '268 students • Veterinary medicine & animal health faculty.',
    position: LatLng(6.8615, 7.4095),
    icon: Icons.pets,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Veterinary Physiology/Pharmacology',
    description: 'Dept. of Veterinary Physiology/Pharmacology.',
    position: LatLng(6.8616, 7.4094),
    icon: Icons.medication,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Veterinary Anatomy',
    description:
        'Dept. of Veterinary Anatomy • Faculty of Veterinary Medicine.',
    position: LatLng(6.8614, 7.4096),
    icon: Icons.biotech,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Animal Health and Production',
    description:
        'Dept. of Animal Health and Production • Faculty of Veterinary Medicine.',
    position: LatLng(6.8617, 7.4097),
    icon: Icons.pets,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Veterinary Parasitology and Entomology',
    description: 'Dept. of Veterinary Parasitology and Entomology.',
    position: LatLng(6.8613, 7.4093),
    icon: Icons.bug_report,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Veterinary Pathology and Microbiology',
    description: 'Dept. of Veterinary Pathology and Microbiology.',
    position: LatLng(6.8618, 7.4092),
    icon: Icons.science,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Veterinary Public Health and Preventive Medicine',
    description: 'Dept. of Veterinary Public Health and Preventive Medicine.',
    position: LatLng(6.8612, 7.4098),
    icon: Icons.health_and_safety,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Veterinary Surgery',
    description:
        'Dept. of Veterinary Surgery • Faculty of Veterinary Medicine.',
    position: LatLng(6.8619, 7.4096),
    icon: Icons.medical_services,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Veterinary Medicine',
    description:
        'Dept. of Veterinary Medicine • Faculty of Veterinary Medicine.',
    position: LatLng(6.8611, 7.4094),
    icon: Icons.local_hospital,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Veterinary Obstetrics and Reproductive Diseases',
    description: 'Dept. of Veterinary Obstetrics and Reproductive Diseases.',
    position: LatLng(6.8620, 7.4099),
    icon: Icons.healing,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Veterinary Teaching Hospital',
    description: 'Veterinary Teaching Hospital • Nsukka Campus.',
    position: LatLng(6.8610, 7.4100),
    icon: Icons.local_hospital,
    category: LocationCategory.hospital,
  ),
  CampusLocation(
    name: 'Faculty of Vocational and Technical Education',
    description: '825 students • VTE faculty (Nsukka Campus).',
    position: LatLng(6.8638, 7.4074),
    icon: Icons.precision_manufacturing,
    category: LocationCategory.faculty,
  ),
  CampusLocation(
    name: 'Computer and Robotics Education',
    description: 'Dept. of Computer & Robotics Education • 469 students, 42 staff.',
    position: LatLng(6.8639, 7.4075),
    icon: Icons.computer,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Business Education',
    description: 'Dept. of Business Education • 261 students, 29 staff.',
    position: LatLng(6.8637, 7.4073),
    icon: Icons.business_center,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Industrial and Technical Education',
    description:
        'Dept. of Industrial & Technical Education • 154 students, 24 staff.',
    position: LatLng(6.8636, 7.4076),
    icon: Icons.build,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Agriculture and Bio-resources Education',
    description:
        'Dept. of Agriculture & Bio-resources Education • 103 students, 36 staff.',
    position: LatLng(6.8640, 7.4072),
    icon: Icons.agriculture,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Home Economics and Hospitality Management Education',
    description:
        'Dept. of Home Economics & Hospitality Management • 155 students, 26 staff.',
    position: LatLng(6.8638, 7.4071),
    icon: Icons.room_service,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Vocational and Entrepreneurship Education',
    description: 'Vocational & Entrepreneurship Education • Faculty of VTE.',
    position: LatLng(6.8641, 7.4074),
    icon: Icons.lightbulb,
    category: LocationCategory.department,
  ),
  CampusLocation(
    name: 'Eyoita Hostel',
    description: 'Undergraduate hostel on Nsukka campus.',
    position: LatLng(6.86320, 7.40938),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Bello Hostel',
    description: 'Undergraduate hostel on Nsukka campus.',
    position: LatLng(6.86330, 7.41022),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Mary Slessor Hostel',
    description: 'Undergraduate hostel on Nsukka campus.',
    position: LatLng(6.86228, 7.40980),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Awolowo Hostel',
    description: 'Undergraduate hostel on Nsukka campus.',
    position: LatLng(6.86306, 7.41287),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Aja Nwachukwu Hostel',
    description: 'Undergraduate hostel on Nsukka campus.',
    position: LatLng(6.86293, 7.41227),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Okeke Hostel',
    description: 'Undergraduate hostel on Nsukka campus.',
    position: LatLng(6.86182, 7.41393),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Isa Kaita Hostel',
    description: 'Undergraduate hostel on Nsukka campus.',
    position: LatLng(6.86208, 7.41455),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Okpara Hostel',
    description: 'Undergraduate hostel on Nsukka campus.',
    position: LatLng(6.86000, 7.40914),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Alvan Ikoku Hall',
    description: 'Male undergraduate hostel on Nsukka campus.',
    position: LatLng(6.8650, 7.4060),
    icon: Icons.hotel,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Eni-Njoku Hall',
    description: 'Male undergraduate hostel on Nsukka campus.',
    position: LatLng(6.8652, 7.4063),
    icon: Icons.hotel,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Akintola Hostel',
    description: 'Female undergraduate hostel on Nsukka campus.',
    position: LatLng(6.8634, 7.4096),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Akpabio Hostel',
    description: 'Female undergraduate hostel on Nsukka campus.',
    position: LatLng(6.8635, 7.4099),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Balewa Hostel',
    description: 'Female undergraduate hostel on Nsukka campus.',
    position: LatLng(6.8625, 7.4095),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Kwame Nkrumah Hostel',
    description: 'Female undergraduate hostel on Nsukka campus.',
    position: LatLng(6.8627, 7.4092),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Presidential Hostel',
    description: 'Female undergraduate hostel on Nsukka campus.',
    position: LatLng(6.8636, 7.4104),
    icon: Icons.bed,
    category: LocationCategory.hostel,
  ),
  CampusLocation(
    name: 'Akenzua Refectory / Campus Eatery',
    description: 'Campus dining & refectory spot on Nsukka campus.',
    position: LatLng(6.8638, 7.4086),
    icon: Icons.restaurant,
    category: LocationCategory.restaurant,
  ),
  CampusLocation(
    name: 'Student Union Building (SUB) Eateries',
    description: 'Student hub food stalls & refreshments.',
    position: LatLng(6.86206, 7.41193),
    icon: Icons.fastfood,
    category: LocationCategory.restaurant,
  ),
  CampusLocation(
    name: 'UNN Medical Centre',
    description: 'University health centre • A/E: 07036885702, Ward: 07061393622.',
    position: LatLng(6.8604, 7.4131),
    icon: Icons.local_hospital,
    category: LocationCategory.hospital,
  ),
];

class UNNHomeScreen extends StatefulWidget {
  const UNNHomeScreen({super.key});

  @override
  State<UNNHomeScreen> createState() => _UNNHomeScreenState();
}

class _UNNHomeScreenState extends State<UNNHomeScreen> {
  final VoiceGuidanceController _voice = VoiceGuidanceController();
  bool _voiceEnabled = true;

  @override
  void dispose() {
    _voice.dispose();
    super.dispose();
  }

  void _openMap({
    CampusLocation? initialDestination,
    bool focusSearch = false,
    bool announceVoice = false,
    bool startMicListening = false,
  }) {
    if (announceVoice) {
      unawaited(
        _voice.speak(
          'Voice navigation active. Speak where you want to go.',
          force: true,
        ),
      );
    }
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CampusNavigationMapScreen(
            initialDestination: initialDestination,
            focusSearchOnOpen: focusSearch,
            voiceEnabled: _voiceEnabled,
            autoStartVoiceInput: startMicListening,
            onVoiceToggle: (val) {
              setState(() => _voiceEnabled = val);
              _voice.enabled = val;
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'UNN Campus Navigation',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: _voiceEnabled ? 'Voice guidance on' : 'Voice guidance off',
            icon: Icon(_voiceEnabled ? Icons.volume_up : Icons.volume_off),
            onPressed: () {
              final next = !_voiceEnabled;
              setState(() => _voiceEnabled = next);
              _voice.enabled = next;
              if (next) {
                unawaited(_voice.speak('Voice guidance enabled', force: true));
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Welcome to UNN!',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Find your way around the University of Nigeria, Nsukka.',
                style: TextStyle(
                  fontSize: 15,
                  color: Color(0xFF4B5563),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 22),
              _ModuleCard(
                icon: Icons.map_outlined,
                title: 'Campus Map',
                subtitle: 'Explore & tap any location or pin on the map',
                onTap: () => _openMap(),
              ),
              const SizedBox(height: 14),
              _ModuleCard(
                icon: Icons.near_me,
                title: 'Find a Destination',
                subtitle: 'See your current spot & plan your route',
                onTap: () => _openMap(focusSearch: true),
              ),
              const SizedBox(height: 14),
              _ModuleCard(
                icon: Icons.mic,
                trailingIcon: Icons.record_voice_over,
                title: 'Voice Navigation',
                subtitle: 'Speak your destination & get guided until arrival',
                onTap: () => _openMap(
                  announceVoice: true,
                  startMicListening: true,
                ),
              ),
              const SizedBox(height: 24),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _unnGreenSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFC8E6C9)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, color: _unnGreenDark),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${campusLocations.length} Nsukka locations • Announces where you are & where you are going • Turn cues as you move.',
                        style: const TextStyle(
                          fontSize: 13,
                          color: _unnGreenDark,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  final IconData icon;
  final IconData? trailingIcon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ModuleCard({
    required this.icon,
    this.trailingIcon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 1.5,
      shadowColor: Colors.black12,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 84),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: _unnGreenSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: _unnGreen, size: 26),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
              if (trailingIcon != null) ...[
                Icon(trailingIcon, color: _unnGreen, size: 20),
                const SizedBox(width: 6),
              ],
              const Icon(Icons.chevron_right, color: Color(0xFF6B7280)),
            ],
          ),
        ),
      ),
    );
  }
}

class CampusNavigationMapScreen extends StatefulWidget {
  final CampusLocation? initialDestination;
  final bool focusSearchOnOpen;
  final bool voiceEnabled;
  final bool autoStartVoiceInput;
  final ValueChanged<bool> onVoiceToggle;

  const CampusNavigationMapScreen({
    super.key,
    this.initialDestination,
    this.focusSearchOnOpen = false,
    required this.voiceEnabled,
    this.autoStartVoiceInput = false,
    required this.onVoiceToggle,
  });

  @override
  State<CampusNavigationMapScreen> createState() =>
      _CampusNavigationMapScreenState();
}

class _CampusNavigationMapScreenState extends State<CampusNavigationMapScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final VoiceGuidanceController _voice = VoiceGuidanceController();
  final SpeechToText _speech = SpeechToText();

  LocationCategory _selectedCategory = LocationCategory.all;
  TravelProfile _profile = TravelProfile.walking;
  CampusLocation? _selectedDestination;
  List<CampusLocation> _dynamicMapMatches = const [];
  RouteInfo? _activeRoute;
  LatLng? _currentUserPos;
  LatLng? _lastGuidedPos;
  double? _lastTargetBearingDeg;
  DateTime? _lastVoiceCueTime;

  StreamSubscription<Position>? _positionSub;
  Timer? _searchDebounce;

  bool _isLoadingLocation = false;
  bool _isLoadingRoute = false;
  bool _isSearchingMap = false;
  bool _isNavigating = false;
  bool _isListening = false;
  bool _speechAvailable = false;
  bool _showSearchDropdown = false;
  late bool _voiceEnabled;
  String? _statusBanner;
  String? _lastSpokenStatus;

  @override
  void initState() {
    super.initState();
    _voiceEnabled = widget.voiceEnabled;
    _voice.enabled = _voiceEnabled;

    _searchController.addListener(() {
      if (!mounted) return;
      final text = _searchController.text.trim();
      setState(() {
        _showSearchDropdown = text.isNotEmpty;
      });
      _scheduleDynamicMapSearch(text);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.focusSearchOnOpen) {
        _searchFocusNode.requestFocus();
      }
      unawaited(_bootstrapScreen());
    });
  }

  Future<void> _bootstrapScreen() async {
    await _initSpeech();
    await _initLocationTracking(centerMap: false);
    if (!mounted) return;

    if (widget.initialDestination != null) {
      await _selectDestination(widget.initialDestination!, autoRoute: true);
    } else if (widget.autoStartVoiceInput) {
      await _toggleMicrophoneListening();
    }
  }

  Future<void> _initSpeech() async {
    try {
      _speechAvailable = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == 'done' || status == 'notListening') {
            setState(() => _isListening = false);
          }
        },
        onError: (err) {
          if (!mounted) return;
          setState(() => _isListening = false);
          debugPrint('Speech error: ${err.errorMsg}');
        },
      );
    } catch (e) {
      _speechAvailable = false;
      debugPrint('Speech init failed: $e');
    }
  }

  Future<void> _toggleMicrophoneListening() async {
    if (_isListening) {
      try {
        await _speech.stop();
      } catch (_) {}
      if (mounted) {
        setState(() => _isListening = false);
      }
      return;
    }

    if (!_speechAvailable) {
      await _initSpeech();
    }

    if (!_speechAvailable) {
      const msg =
          'Microphone speech recognition is unavailable on this device. You can type or tap a location.';
      setState(() => _statusBanner = msg);
      unawaited(_voice.speak(msg, force: true));
      return;
    }

    await _voice.stop();
    setState(() {
      _isListening = true;
      _statusBanner = 'Listening... Speak your destination on UNN campus.';
    });
    unawaited(_voice.speak('Listening for your destination', force: true));

    try {
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(seconds: 8),
          pauseFor: const Duration(seconds: 3),
        ),
        onResult: (SpeechRecognitionResult result) {
          if (!mounted) return;
          final spoken = result.recognizedWords.trim();
          if (spoken.isEmpty) return;

          _searchController.text = spoken;
          _searchController.selection = TextSelection.fromPosition(
            TextPosition(offset: spoken.length),
          );

          if (result.finalResult) {
            setState(() => _isListening = false);
            unawaited(_handleSpokenDestination(spoken));
          }
        },
      );
    } catch (e) {
      debugPrint('Listen error: $e');
      if (mounted) {
        setState(() {
          _isListening = false;
          _statusBanner = 'Could not start microphone. Please try again.';
        });
      }
    }
  }

  Future<void> _handleSpokenDestination(String spokenText) async {
    final lower = spokenText.toLowerCase();

    CampusLocation? matched;
    for (final loc in campusLocations) {
      if (loc.name.toLowerCase() == lower ||
          loc.name.toLowerCase().contains(lower) ||
          lower.contains(loc.name.toLowerCase())) {
        matched = loc;
        break;
      }
    }

    if (matched != null) {
      await _selectDestination(
        matched,
        autoRoute: true,
        autoStartContinuousGuidance: true,
      );
      return;
    }

    await _searchOpenStreetMap(spokenText);
    if (!mounted) return;

    if (_dynamicMapMatches.isNotEmpty) {
      await _selectDestination(
        _dynamicMapMatches.first,
        autoRoute: true,
        autoStartContinuousGuidance: true,
      );
      return;
    }

    final fallbackPin = CampusLocation(
      name: spokenText,
      description: 'Spoken destination near Nsukka Campus.',
      position: _currentUserPos ?? _unnCenter,
      icon: Icons.mic,
      category: LocationCategory.landmark,
      isDynamicMapResult: true,
    );
    await _selectDestination(
      fallbackPin,
      autoRoute: true,
      autoStartContinuousGuidance: true,
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    unawaited(_positionSub?.cancel());
    try {
      unawaited(_speech.stop());
    } catch (_) {}
    _searchController.dispose();
    _searchFocusNode.dispose();
    _voice.dispose();
    super.dispose();
  }

  void _scheduleDynamicMapSearch(String rawQuery) {
    _searchDebounce?.cancel();
    final trimmed = rawQuery.trim();
    if (trimmed.length < 2) {
      if (_dynamicMapMatches.isNotEmpty || _isSearchingMap) {
        setState(() {
          _dynamicMapMatches = const [];
          _isSearchingMap = false;
        });
      }
      return;
    }

    setState(() => _isSearchingMap = true);
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_searchOpenStreetMap(trimmed));
    });
  }

  Future<void> _searchOpenStreetMap(String query) async {
    try {
      final uri = Uri.https(
        'nominatim.openstreetmap.org',
        '/search',
        <String, String>{
          'q': '$query, Nsukka',
          'format': 'json',
          'limit': '6',
          'viewbox': '7.36,6.90,7.46,6.83',
          'bounded': '0',
        },
      );

      final response = await http
          .get(
            uri,
            headers: const {
              'User-Agent': 'UNNCampusNavigation/1.0 (contact@unn.edu.ng)',
            },
          )
          .timeout(const Duration(seconds: 6));

      if (!mounted || _searchController.text.trim() != query) return;

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as List<dynamic>;
        final parsed = <CampusLocation>[];
        for (final item in decoded) {
          if (item is! Map<String, dynamic>) continue;
          final lat = double.tryParse(item['lat']?.toString() ?? '');
          final lon = double.tryParse(item['lon']?.toString() ?? '');
          if (lat == null || lon == null) continue;

          final fullLabel = (item['display_name']?.toString() ?? query).trim();
          final shortName = fullLabel.split(',').first.trim();

          final alreadyInPreset = campusLocations.any(
            (loc) =>
                loc.name.toLowerCase() == shortName.toLowerCase() ||
                const Distance().as(
                      LengthUnit.Meter,
                      loc.position,
                      LatLng(lat, lon),
                    ) <
                    20,
          );
          if (alreadyInPreset) continue;

          parsed.add(
            CampusLocation(
              name: shortName.isEmpty ? query : shortName,
              description: fullLabel,
              position: LatLng(lat, lon),
              icon: Icons.place,
              category: LocationCategory.landmark,
              isDynamicMapResult: true,
            ),
          );
        }

        if (!mounted) return;
        setState(() {
          _dynamicMapMatches = parsed;
          _isSearchingMap = false;
        });
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _isSearchingMap = false);
    }
  }

  List<CampusLocation> get _filteredPresetLocations {
    final query = _searchController.text.trim().toLowerCase();
    return campusLocations.where((loc) {
      final matchesCategory =
          _selectedCategory == LocationCategory.all ||
          loc.category == _selectedCategory;
      final matchesQuery = query.isEmpty ||
          loc.name.toLowerCase().contains(query) ||
          loc.description.toLowerCase().contains(query) ||
          loc.category.label.toLowerCase().contains(query);
      return matchesCategory && matchesQuery;
    }).toList();
  }

  List<CampusLocation> get _allVisibleMarkers {
    final list = <CampusLocation>[..._filteredPresetLocations];
    if (_selectedDestination != null &&
        _selectedDestination!.isDynamicMapResult &&
        !list.any((e) => e.name == _selectedDestination!.name)) {
      list.add(_selectedDestination!);
    }
    return list;
  }

  List<CampusLocation> get _searchDropdownItems {
    final preset = _filteredPresetLocations;
    final dynamicMatches = _selectedCategory == LocationCategory.all ||
            _selectedCategory == LocationCategory.landmark
        ? _dynamicMapMatches
        : const <CampusLocation>[];
    return <CampusLocation>[...preset, ...dynamicMatches].take(8).toList();
  }

  Future<void> _initLocationTracking({bool centerMap = false}) async {
    if (_isLoadingLocation) return;
    setState(() => _isLoadingLocation = true);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        setState(() {
          _statusBanner =
              'GPS is off. Using UNN Nsukka map center for routing.';
        });
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        setState(() {
          _statusBanner =
              'Location permission not granted. Using UNN Nsukka map center.';
        });
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );

      if (!mounted) return;
      final latLng = LatLng(pos.latitude, pos.longitude);
      setState(() {
        _currentUserPos = latLng;
        _lastGuidedPos ??= latLng;
        _statusBanner = null;
      });

      if (centerMap) {
        _mapController.move(latLng, 16.2);
      }

      await _positionSub?.cancel();
      _positionSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 8,
        ),
      ).listen(
        (updatedPos) {
          if (!mounted) return;
          final nextLatLng = LatLng(updatedPos.latitude, updatedPos.longitude);
          setState(() => _currentUserPos = nextLatLng);
          if (_isNavigating && _selectedDestination != null) {
            _handleMovementGuidance(nextLatLng, _selectedDestination!);
          }
        },
        onError: (Object e) {
          debugPrint('Position stream error: $e');
        },
      );
    } catch (e) {
      debugPrint('Location error: $e');
      if (!mounted) return;
      setState(() {
        _statusBanner =
            'Could not lock live GPS yet. Using UNN Nsukka map center.';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoadingLocation = false);
      }
    }
  }

  void _handleMovementGuidance(LatLng userPos, CampusLocation dest) {
    final distMeters =
        const Distance().as(LengthUnit.Meter, userPos, dest.position);
    if (distMeters <= 25) {
      setState(() {
        _isNavigating = false;
        _lastGuidedPos = userPos;
      });
      final msg = 'You have arrived at ${dest.name}.';
      setState(() => _lastSpokenStatus = msg);
      unawaited(_voice.speak(msg, force: true));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
      return;
    }

    final prevPos = _lastGuidedPos ?? userPos;
    final movedSinceLastCue =
        const Distance().as(LengthUnit.Meter, prevPos, userPos);
    if (movedSinceLastCue < 12) return;

    final now = DateTime.now();
    if (_lastVoiceCueTime != null &&
        now.difference(_lastVoiceCueTime!) < const Duration(seconds: 7)) {
      return;
    }

    final cue = describeTurnOrDirection(
      prevPos: prevPos,
      currentPos: userPos,
      targetPos: dest.position,
      previousTargetBearingDeg: _lastTargetBearingDeg,
    );
    final originText = describeOriginLabel(userPos);
    final roundedDist = distMeters >= 1000
        ? '${(distMeters / 1000).toStringAsFixed(1)} kilometers'
        : '${distMeters.round()} meters';
    final spoken =
        '$cue toward ${dest.name}. Currently $originText, $roundedDist left.';

    _lastGuidedPos = userPos;
    _lastTargetBearingDeg = calculateBearingDeg(userPos, dest.position);
    _lastVoiceCueTime = now;

    setState(() => _lastSpokenStatus = spoken);
    unawaited(_voice.speak(spoken, force: true));
  }

  Future<void> _selectDestination(
    CampusLocation location, {
    bool autoRoute = true,
    bool autoStartContinuousGuidance = false,
  }) async {
    if (_isListening) {
      try {
        await _speech.stop();
      } catch (_) {}
    }

    final start = _currentUserPos ?? _unnCenter;
    setState(() {
      _selectedDestination = location;
      _showSearchDropdown = false;
      _searchController.text = location.name;
      _isListening = false;
      _lastGuidedPos = start;
      _lastTargetBearingDeg = calculateBearingDeg(start, location.position);
      _lastVoiceCueTime = DateTime.now();
    });
    _searchFocusNode.unfocus();
    _mapController.move(location.position, 16.5);

    if (autoRoute) {
      await _calculateRoute(
        announceSelection: true,
        startContinuousGuidance: autoStartContinuousGuidance,
      );
    } else {
      final originText = describeOriginLabel(_currentUserPos);
      final msg = 'You are $originText and going to ${location.name}.';
      setState(() => _lastSpokenStatus = msg);
      unawaited(_voice.speak(msg, force: true));
    }
  }

  Future<void> _onMapTap(TapPosition tapPosition, LatLng point) async {
    if (!mounted) return;
    final typedLabel = _searchController.text.trim();
    final pinName =
        typedLabel.isNotEmpty ? typedLabel : 'Pinned Map Location';

    final pinnedLocation = CampusLocation(
      name: pinName,
      description:
          'Custom map pin (${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}).',
      position: point,
      icon: Icons.push_pin,
      category: LocationCategory.landmark,
      isDynamicMapResult: true,
    );

    await _selectDestination(pinnedLocation, autoRoute: true);
  }

  Future<void> _calculateRoute({
    bool announceSelection = true,
    bool startContinuousGuidance = false,
  }) async {
    final dest = _selectedDestination;
    if (dest == null) return;

    final start = _currentUserPos ?? _unnCenter;
    setState(() => _isLoadingRoute = true);

    try {
      final uri = Uri.parse(
        'https://api.openrouteservice.org/v2/directions/${_profile.orsProfile}/geojson',
      );
      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': _orsApiKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'coordinates': [
                [start.longitude, start.latitude],
                [dest.position.longitude, dest.position.latitude],
              ],
            }),
          )
          .timeout(const Duration(seconds: 7));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final features = decoded['features'] as List<dynamic>? ?? [];
        if (features.isNotEmpty) {
          final feature = features.first as Map<String, dynamic>;
          final geometry = feature['geometry'] as Map<String, dynamic>;
          final coords = geometry['coordinates'] as List<dynamic>;
          final points = coords.map((c) {
            final pair = c as List<dynamic>;
            return LatLng(
              (pair[1] as num).toDouble(),
              (pair[0] as num).toDouble(),
            );
          }).toList();

          final props =
              (feature['properties'] as Map<String, dynamic>?) ?? const {};
          final summary =
              (props['summary'] as Map<String, dynamic>?) ?? const {};
          final dist = (summary['distance'] as num?)?.toDouble() ??
              const Distance().as(LengthUnit.Meter, start, dest.position);
          final dur = (summary['duration'] as num?)?.toDouble() ??
              (dist / _profile.fallbackMetersPerSec);

          if (!mounted) return;
          final route = RouteInfo(
            points: points,
            distanceMeters: dist,
            durationSeconds: dur,
            isOfflineFallback: false,
          );
          setState(() {
            _activeRoute = route;
            _statusBanner = null;
          });
          _afterRouteCalculated(
            start: start,
            dest: dest,
            route: route,
            announceSelection: announceSelection,
            startContinuousGuidance: startContinuousGuidance,
          );
          return;
        }
      }
      _setOfflineFallbackRoute(
        start,
        dest,
        announceSelection: announceSelection,
        startContinuousGuidance: startContinuousGuidance,
      );
    } catch (_) {
      _setOfflineFallbackRoute(
        start,
        dest,
        announceSelection: announceSelection,
        startContinuousGuidance: startContinuousGuidance,
      );
    } finally {
      if (mounted) {
        setState(() => _isLoadingRoute = false);
      }
    }
  }

  void _setOfflineFallbackRoute(
    LatLng start,
    CampusLocation dest, {
    required bool announceSelection,
    required bool startContinuousGuidance,
  }) {
    if (!mounted) return;
    final directMeters =
        const Distance().as(LengthUnit.Meter, start, dest.position);
    final estSeconds = directMeters / _profile.fallbackMetersPerSec;
    final route = RouteInfo(
      points: [start, dest.position],
      distanceMeters: directMeters,
      durationSeconds: estSeconds,
      isOfflineFallback: true,
    );
    setState(() {
      _activeRoute = route;
      _statusBanner =
          'Using direct campus estimate (offline or network slow).';
    });
    _afterRouteCalculated(
      start: start,
      dest: dest,
      route: route,
      announceSelection: announceSelection,
      startContinuousGuidance: startContinuousGuidance,
    );
  }

  void _afterRouteCalculated({
    required LatLng start,
    required CampusLocation dest,
    required RouteInfo route,
    required bool announceSelection,
    required bool startContinuousGuidance,
  }) {
    final originText = describeOriginLabel(start);
    final compass =
        describeCompassHeading(calculateBearingDeg(start, dest.position));
    final summary =
        'You are $originText and going to ${dest.name}. Head $compass, ${route.formattedDistance}, about ${route.formattedDuration} by ${_profile.label.toLowerCase()}.';

    setState(() {
      _lastSpokenStatus = summary;
      _lastGuidedPos = start;
      _lastTargetBearingDeg = calculateBearingDeg(start, dest.position);
      _lastVoiceCueTime = DateTime.now();
    });

    if (announceSelection) {
      unawaited(_voice.speak(summary, force: true));
    }

    if (startContinuousGuidance) {
      setState(() => _isNavigating = true);
    }
  }

  void _toggleTurnByTurnGuidance() {
    final dest = _selectedDestination;
    if (dest == null) return;

    if (_isNavigating) {
      setState(() => _isNavigating = false);
      unawaited(_voice.stop());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Voice guidance paused.')),
      );
      return;
    }

    final start = _currentUserPos ?? _unnCenter;
    final originText = describeOriginLabel(_currentUserPos);
    final compass =
        describeCompassHeading(calculateBearingDeg(start, dest.position));
    final routeSummary = _activeRoute != null
        ? '${_activeRoute!.formattedDistance}, about ${_activeRoute!.formattedDuration} by ${_profile.label.toLowerCase()}.'
        : '';

    final spoken =
        'You are $originText and going to ${dest.name}. Head $compass. $routeSummary';
    setState(() {
      _isNavigating = true;
      _lastGuidedPos = start;
      _lastTargetBearingDeg = calculateBearingDeg(start, dest.position);
      _lastVoiceCueTime = DateTime.now();
      _lastSpokenStatus = spoken;
    });
    unawaited(_voice.speak(spoken, force: true));
  }

  void _clearRoute() {
    unawaited(_voice.stop());
    setState(() {
      _selectedDestination = null;
      _activeRoute = null;
      _isNavigating = false;
      _lastSpokenStatus = null;
      _lastGuidedPos = null;
      _lastTargetBearingDeg = null;
      _searchController.clear();
      _dynamicMapMatches = const [];
      _showSearchDropdown = false;
    });
  }

  void _openDirectorySheet() {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) {
          final items = _filteredPresetLocations;
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.65,
            minChildSize: 0.4,
            maxChildSize: 0.9,
            builder: (_, scrollController) {
              return Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.list_alt, color: _unnGreen),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'UNN Nsukka Locations (${items.length})',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.separated(
                      controller: scrollController,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, index) {
                        final loc = items[index];
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: _unnGreenSoft,
                            child: Icon(loc.icon, color: _unnGreen, size: 20),
                          ),
                          title: Text(
                            loc.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${loc.category.label} • ${loc.description}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            Navigator.pop(ctx);
                            unawaited(_selectDestination(loc, autoRoute: true));
                          },
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visibleMarkers = _allVisibleMarkers;
    final dropdownItems = _searchDropdownItems;
    final typedQuery = _searchController.text.trim();
    final originLabel = describeOriginLabel(_currentUserPos);

    return Scaffold(
      appBar: AppBar(
        title: const Text('UNN Campus Map'),
        actions: [
          IconButton(
            tooltip: _isListening ? 'Stop microphone' : 'Speak destination',
            icon: Icon(_isListening ? Icons.mic : Icons.mic_none),
            onPressed: () => unawaited(_toggleMicrophoneListening()),
          ),
          IconButton(
            tooltip:
                _voiceEnabled ? 'Mute voice guidance' : 'Unmute voice guidance',
            icon: Icon(_voiceEnabled ? Icons.volume_up : Icons.volume_off),
            onPressed: () {
              final next = !_voiceEnabled;
              setState(() => _voiceEnabled = next);
              _voice.enabled = next;
              widget.onVoiceToggle(next);
              if (next) {
                unawaited(_voice.speak('Voice guidance on', force: true));
              }
            },
          ),
          IconButton(
            tooltip: 'Browse all locations',
            icon: const Icon(Icons.format_list_bulleted),
            onPressed: _openDirectorySheet,
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _unnCenter,
              initialZoom: 16.0,
              minZoom: 13.5,
              maxZoom: 19.0,
              onTap: (tapPosition, point) =>
                  unawaited(_onMapTap(tapPosition, point)),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.unn_campus_navigation',
              ),
              if (_activeRoute != null && _activeRoute!.points.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _activeRoute!.points,
                      strokeWidth: 5.0,
                      color: _profile == TravelProfile.walking
                          ? _unnGreenDark
                          : const Color(0xFF1565C0),
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (_currentUserPos != null)
                    Marker(
                      point: _currentUserPos!,
                      width: 40,
                      height: 40,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.blue.withValues(alpha: 0.22),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Container(
                            width: 15,
                            height: 15,
                            decoration: BoxDecoration(
                              color: Colors.blue.shade700,
                              shape: BoxShape.circle,
                              border:
                                  Border.all(color: Colors.white, width: 2.5),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ...visibleMarkers.map((loc) {
                    final isSelected = _selectedDestination?.name == loc.name;
                    return Marker(
                      point: loc.position,
                      width: isSelected ? 38 : 28,
                      height: isSelected ? 38 : 28,
                      child: GestureDetector(
                        onTap: () =>
                            unawaited(_selectDestination(loc, autoRoute: true)),
                        child: Container(
                          decoration: BoxDecoration(
                            color: isSelected ? _unnGreenDark : Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isSelected ? Colors.white : _unnGreen,
                              width: 1.8,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black26,
                                blurRadius: 3,
                                offset: Offset(0, 1.5),
                              ),
                            ],
                          ),
                          child: Icon(
                            loc.icon,
                            size: isSelected ? 19 : 14,
                            color: isSelected ? Colors.white : _unnGreen,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ],
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  elevation: 3,
                  borderRadius: BorderRadius.circular(14),
                  color: Colors.white,
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    decoration: InputDecoration(
                      hintText: _isListening
                          ? 'Listening... speak destination'
                          : 'Search or tap any map spot...',
                      prefixIcon: const Icon(Icons.search, color: _unnGreen),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isSearchingMap)
                            const Padding(
                              padding: EdgeInsets.all(10),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          if (_searchController.text.isNotEmpty)
                            IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _dynamicMapMatches = const [];
                                  _showSearchDropdown = false;
                                });
                              },
                            ),
                          IconButton(
                            tooltip: 'Speak destination',
                            icon: Icon(
                              _isListening ? Icons.mic : Icons.mic_none,
                              color: _isListening
                                  ? Colors.red.shade700
                                  : _unnGreen,
                            ),
                            onPressed: () =>
                                unawaited(_toggleMicrophoneListening()),
                          ),
                        ],
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                    ),
                  ),
                ),
                if (_showSearchDropdown)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    constraints: const BoxConstraints(maxHeight: 280),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 8),
                      ],
                    ),
                    child: dropdownItems.isEmpty
                        ? ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.pin_drop,
                              color: _unnGreen,
                            ),
                            title: Text(
                              'Use map center for "$typedQuery"',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: const Text(
                              'Tap to drop a pin at current map view',
                              style: TextStyle(fontSize: 12),
                            ),
                            onTap: () {
                              final center = _mapController.camera.center;
                              unawaited(
                                _selectDestination(
                                  CampusLocation(
                                    name: typedQuery,
                                    description:
                                        'Custom map location near Nsukka Campus.',
                                    position: center,
                                    icon: Icons.place,
                                    category: LocationCategory.landmark,
                                    isDynamicMapResult: true,
                                  ),
                                  autoRoute: true,
                                ),
                              );
                            },
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: dropdownItems.length,
                            separatorBuilder: (_, _) => const Divider(height: 1),
                            itemBuilder: (_, idx) {
                              final item = dropdownItems[idx];
                              return ListTile(
                                dense: true,
                                leading: Icon(
                                  item.icon,
                                  color: _unnGreen,
                                ),
                                title: Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  item.isDynamicMapResult
                                      ? 'Map result • ${item.description}'
                                      : item.category.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onTap: () => unawaited(
                                  _selectDestination(item, autoRoute: true),
                                ),
                              );
                            },
                          ),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: LocationCategory.values.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final cat = LocationCategory.values[idx];
                      final selected = _selectedCategory == cat;
                      return ChoiceChip(
                        label: Text(cat.label),
                        selected: selected,
                        selectedColor: _unnGreen,
                        backgroundColor: Colors.white,
                        labelStyle: TextStyle(
                          color:
                              selected ? Colors.white : const Color(0xFF1F2937),
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                        onSelected: (_) {
                          setState(() => _selectedCategory = cat);
                        },
                      );
                    },
                  ),
                ),
                if (_statusBanner != null)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF8E1),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFFE082)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline,
                          size: 16,
                          color: Color(0xFF8D6E63),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _statusBanner!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF5D4037),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Positioned(
            right: 14,
            bottom: _selectedDestination != null ? 275 : 24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  heroTag: 'mic_btn',
                  backgroundColor:
                      _isListening ? Colors.red.shade700 : _unnGreen,
                  foregroundColor: Colors.white,
                  onPressed: () => unawaited(_toggleMicrophoneListening()),
                  child: Icon(_isListening ? Icons.mic : Icons.mic_none),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'gps_btn',
                  backgroundColor: Colors.white,
                  foregroundColor: _unnGreen,
                  onPressed: () =>
                      unawaited(_initLocationTracking(centerMap: true)),
                  child: _isLoadingLocation
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location),
                ),
              ],
            ),
          ),
          if (_selectedDestination != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Material(
                elevation: 5,
                borderRadius: BorderRadius.circular(18),
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _unnGreenSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'You are $originLabel  →  Going to ${_selectedDestination!.name}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _unnGreenDark,
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: _unnGreenSoft,
                            child: Icon(
                              _selectedDestination!.icon,
                              color: _unnGreen,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _selectedDestination!.name,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  _selectedDestination!.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF4B5563),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: _clearRoute,
                          ),
                        ],
                      ),
                      if (_lastSpokenStatus != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _lastSpokenStatus!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF374151),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          ...TravelProfile.values.map((mode) {
                            final isSelected = _profile == mode;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                avatar: Icon(
                                  mode.icon,
                                  size: 16,
                                  color: isSelected ? Colors.white : _unnGreen,
                                ),
                                label: Text(mode.label),
                                selected: isSelected,
                                selectedColor: _unnGreen,
                                labelStyle: TextStyle(
                                  color: isSelected
                                      ? Colors.white
                                      : const Color(0xFF1F2937),
                                  fontWeight: FontWeight.w600,
                                ),
                                onSelected: (_) {
                                  setState(() => _profile = mode);
                                  unawaited(_calculateRoute());
                                },
                              ),
                            );
                          }),
                          const Spacer(),
                          if (_isLoadingRoute)
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else if (_activeRoute != null)
                            Text(
                              '${_activeRoute!.formattedDistance} • ${_activeRoute!.formattedDuration}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: _unnGreenDark,
                                fontSize: 13.5,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: _isNavigating
                                    ? Colors.red.shade700
                                    : _unnGreen,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: _toggleTurnByTurnGuidance,
                              icon: Icon(
                                _isNavigating
                                    ? Icons.stop_circle_outlined
                                    : Icons.record_voice_over,
                              ),
                              label: Text(
                                _isNavigating
                                    ? 'Pause Guidance'
                                    : 'Start Voice Guidance',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _unnGreenDark,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () =>
                                unawaited(_toggleMicrophoneListening()),
                            icon: Icon(
                              _isListening ? Icons.mic : Icons.mic_none,
                            ),
                            label: Text(_isListening ? 'Listening' : 'Speak'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}