import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:audioplayers/audioplayers.dart';

// ======================================================
// 01 - APPLICATION START
// ======================================================

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  runApp(const NewZoneApp());
}

class NewZoneApp extends StatelessWidget {
  const NewZoneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: IntroScreen(),
    );
  }
}

// ======================================================
// 01.1 - AUTOMATIC INTRO VIDEO
// ======================================================

class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> {
  late final VideoPlayerController _controller;
  bool _openedTimer = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.asset('assets/intro.mp4');
    _initializeIntro();
  }

  Future<void> _initializeIntro() async {
    try {
      await _controller.initialize();
      await _controller.setLooping(false);
      await _controller.setVolume(1.0);
      _controller.addListener(_checkVideoEnd);

      if (!mounted) return;
      setState(() => _ready = true);
      await _controller.play();
    } catch (_) {
      _openTimer();
    }
  }

  void _checkVideoEnd() {
    if (!_controller.value.isInitialized || _openedTimer) return;

    final duration = _controller.value.duration;
    final position = _controller.value.position;

    if (duration > Duration.zero &&
        position >= duration &&
        !_controller.value.isPlaying) {
      _openTimer();
    }
  }

  void _openTimer() {
    if (_openedTimer || !mounted) return;
    _openedTimer = true;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 650),
        pageBuilder: (_, __, ___) => const ClockScreen(),
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_checkVideoEnd);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready || !_controller.value.isInitialized) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: SizedBox.expand(),
      );
    }

    final videoSize = _controller.value.size;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: videoSize.width,
            height: videoSize.height,
            child: VideoPlayer(_controller),
          ),
        ),
      ),
    );
  }
}

// ======================================================
// 02 - PRESET MODEL
// ======================================================

class Preset {
  final String id;
  String name;
  int work;
  int rest;
  int rounds;

  Preset({
    required this.id,
    required this.name,
    required this.work,
    required this.rest,
    required this.rounds,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'work': work,
    'rest': rest,
    'rounds': rounds,
  };

  factory Preset.fromMap(Map<String, dynamic> map) {
    return Preset(
      id: map['id'],
      name: map['name'],
      work: map['work'],
      rest: map['rest'],
      rounds: map['rounds'],
    );
  }
}

// ======================================================
// 03 - MAIN TIMER SCREEN
// ======================================================

class ClockScreen extends StatefulWidget {
  const ClockScreen({super.key});

  @override
  State<ClockScreen> createState() => _ClockScreenState();
}

class _ClockScreenState extends State<ClockScreen> {
  Timer? timer;
  DateTime now = DateTime.now();

  // AUDIO POOLS - PRELOADED SOUNDS
  AudioPool? _startPool;
  AudioPool? _finishPool;
  AudioPool? _countdownPool;

  bool _audioReady = false;
  Future<void>? _audioInitFuture;

  List<Preset> presets = [];
  String? selectedId;

  bool hasChosenPreset = false;

  int preparation = 10;
  int secondsLeft = 0;
  int currentRound = 0;
  int phaseDuration = 0;

  String phase = 'idle';
  String previousPhase = 'idle';

  // ====================================================
  // 03.1 - LOW LATENCY AUDIO SYSTEM
  // ====================================================

  Future<void> _initializeAudio() async {
    try {
      _startPool = await AudioPool.create(
        source: AssetSource('start_double_bell.wav'),
        maxPlayers: 2,
        minPlayers: 1,
      );

      _finishPool = await AudioPool.create(
        source: AssetSource('finish_bell.wav'),
        maxPlayers: 2,
        minPlayers: 1,
      );

      _countdownPool = await AudioPool.create(
        source: AssetSource('countdown_beep.wav'),
        maxPlayers: 2,
        minPlayers: 1,
        playerMode: PlayerMode.lowLatency,
      );

      _audioReady = true;
      debugPrint('NEW ZONE AUDIO READY');
    } catch (e) {
      debugPrint('Audio initialization error: $e');
    }
  }

  void _playStartBell() {
    if (!_audioReady || _startPool == null) return;
    unawaited(_startPool!.start(volume: 1.0));
  }

  Future<void> _playCountdownBeep() async {
    final pool = _countdownPool;
    if (!_audioReady || pool == null) return;

    try {
      final stop = await pool.start(volume: 1.0);
      await Future.delayed(const Duration(milliseconds: 250));
      await stop();
    } catch (e) {
      debugPrint('Countdown beep error: $e');
    }
  }

  void _playFinishBell() {
    if (!_audioReady || _finishPool == null) return;
    unawaited(_finishPool!.start(volume: 1.0));
  }

  // ====================================================
  // 03.2 - FILE STORAGE
  // ====================================================

  Future<File> _presetFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/new_zone_presets.json');
  }

  Future<File> _settingsFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/new_zone_settings.json');
  }

  Future<void> _loadSettings() async {
    try {
      final file = await _settingsFile();
      if (!await file.exists()) return;

      final data = jsonDecode(await file.readAsString());
      final value = data['preparation'];

      if (value is int && value >= 0 && value <= 600 && mounted) {
        setState(() => preparation = value);
      }
    } catch (_) {}
  }

  Future<void> _saveSettings() async {
    final file = await _settingsFile();
    await file.writeAsString(
      jsonEncode({'preparation': preparation}),
      flush: true,
    );
  }

  @override
  void initState() {
    super.initState();

    _audioInitFuture = _initializeAudio();
    _loadPresets();
    _loadSettings();

    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;

      setState(() {
        now = DateTime.now();

        if (phase != 'idle' && phase != 'paused' && phase != 'finished') {
          _tick();
        }
      });
    });
  }

  @override
  void dispose() {
    timer?.cancel();

    if (_startPool != null) {
      unawaited(_startPool!.dispose());
    }

    if (_finishPool != null) {
      unawaited(_finishPool!.dispose());
    }

    if (_countdownPool != null) {
      unawaited(_countdownPool!.dispose());
    }

    super.dispose();
  }

  // ====================================================
  // 04 - PRESET MANAGEMENT
  // ====================================================

  List<Preset> _defaultPresets() {
    return [
      Preset(id: 'tabata', name: 'Tabata', work: 20, rest: 10, rounds: 8),
      Preset(id: 'bjj', name: 'BJJ', work: 300, rest: 60, rounds: 5),
      Preset(id: 'mma', name: 'MMA', work: 300, rest: 60, rounds: 5),
      Preset(id: 'boxing', name: 'Boxing', work: 180, rest: 60, rounds: 3),
      Preset(id: 'hiit', name: 'HIIT', work: 40, rest: 20, rounds: 10),
    ];
  }

  Future<void> _loadPresets() async {
    try {
      final file = await _presetFile();
      final saved = await file.exists() ? await file.readAsString() : null;

      if (saved != null && saved.isNotEmpty) {
        final List data = jsonDecode(saved);
        presets = data
            .map((item) => Preset.fromMap(Map<String, dynamic>.from(item)))
            .toList();
      } else {
        presets = _defaultPresets();
        await _savePresets();
      }

      selectedId = null;
      hasChosenPreset = false;

      if (mounted) setState(() {});
    } catch (_) {
      presets = _defaultPresets();
      selectedId = null;
      hasChosenPreset = false;

      if (mounted) setState(() {});
      await _savePresets();
    }
  }

  Future<void> _savePresets() async {
    final file = await _presetFile();

    await file.writeAsString(
      jsonEncode(presets.map((p) => p.toMap()).toList()),
      flush: true,
    );
  }

  Preset? get selectedPreset {
    for (final p in presets) {
      if (p.id == selectedId) return p;
    }
    return null;
  }

  void _selectPreset(Preset preset) {
    setState(() {
      selectedId = preset.id;
      hasChosenPreset = true;
      phase = 'idle';
      secondsLeft = preset.work;
      phaseDuration = preset.work;
      currentRound = 0;
    });
  }

  // ====================================================
  // 05 - TIMER ENGINE
  // ====================================================

  Future<void> _start() async {
    await (_audioInitFuture ??= _initializeAudio());
    if (!_audioReady || _countdownPool == null) {
      _showMessage('Erreur audio : réessaie de démarrer.');
      return;
    }
    final preset = selectedPreset;

    if (preset == null || !hasChosenPreset) {
      _showMessage('Choisis d’abord un preset.');
      return;
    }

    setState(() {
      currentRound = 0;
      phase = 'preparation';
      secondsLeft = preparation;
      phaseDuration = preparation;
    });

    if (preparation == 0) {
      _beginWork();
    }
  }

  void _beginWork() {
    final preset = selectedPreset;
    if (preset == null) return;

    setState(() {
      phase = 'work';
      currentRound = currentRound == 0 ? 1 : currentRound;
      secondsLeft = preset.work;
      phaseDuration = preset.work;
    });

    // DOUBLE BELL AT EVERY WORK START
    _playStartBell();
  }

  void _beginRest() {
    final preset = selectedPreset;
    if (preset == null) return;

    setState(() {
      phase = 'rest';
      secondsLeft = preset.rest;
      phaseDuration = preset.rest;
    });
  }

  void _tick() {
    if (secondsLeft > 0) {
      secondsLeft--;

      // COUNTDOWN 3 - 2 - 1 IN EVERY PHASE
      if (secondsLeft >= 1 &&
          secondsLeft <= 3 &&
          (phase == 'preparation' || phase == 'work' || phase == 'rest')) {
        unawaited(_playCountdownBeep());
      }

      // IMMEDIATE PHASE TRANSITION AT ZERO
      if (secondsLeft == 0) {
        _advancePhase();
      }

      return;
    }

    _advancePhase();
  }

  void _advancePhase() {
    switch (phase) {
      case 'preparation':
        _beginWork();
        break;

      case 'work':
        final preset = selectedPreset;
        if (preset == null) return;

        // ONE FINISH BELL AT EVERY WORK END
        _playFinishBell();

        if (currentRound >= preset.rounds) {
          _finish();
        } else if (preset.rest > 0) {
          _beginRest();
        } else {
          currentRound++;
          _beginWork();
        }
        break;

      case 'rest':
        currentRound++;
        _beginWork();
        break;
    }
  }

  void _finish() {
    setState(() {
      phase = 'finished';
      secondsLeft = 0;
      phaseDuration = 0;
    });
  }

  void _pause() {
    if (phase == 'idle' || phase == 'finished' || phase == 'paused') return;

    setState(() {
      previousPhase = phase;
      phase = 'paused';
    });
  }

  void _resume() {
    if (phase != 'paused') return;

    setState(() {
      phase = previousPhase;
    });
  }

  void _reset() {
    setState(() {
      phase = 'idle';
      previousPhase = 'idle';
      selectedId = null;
      hasChosenPreset = false;
      secondsLeft = 0;
      currentRound = 0;
      phaseDuration = 0;
    });
  }

  // ====================================================
  // 06 - DISPLAY AND COLORS
  // ====================================================

  String _format(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;

    return '${m.toString().padLeft(2, '0')}:'
        '${s.toString().padLeft(2, '0')}';
  }

  String get hour {
    int h = now.hour % 12;
    if (h == 0) h = 12;

    return '${h.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')} '
        '${now.hour >= 12 ? 'PM' : 'AM'}';
  }

  String get smallHour {
    return '${hour.substring(0, 5)}:'
        '${now.second.toString().padLeft(2, '0')} '
        '${hour.substring(6)}';
  }

  String get displayTime {
    if (phase == 'finished') return 'FINISH';

    if (phase == 'idle') {
      if (!hasChosenPreset || selectedPreset == null) return '';
      return _format(selectedPreset!.work);
    }

    return _format(secondsLeft);
  }

  String get phaseLabel {
    switch (phase) {
      case 'preparation':
        return 'GET READY';
      case 'work':
        return 'WORK';
      case 'rest':
        return 'REST';
      case 'paused':
        return 'PAUSED';
      case 'finished':
        return '';
      default:
        return selectedPreset?.name ?? '';
    }
  }

  Color get phaseColor {
    switch (phase) {
      case 'preparation':
        return const Color(0xFFFFA726);
      case 'work':
        return const Color(0xFFFF3B30);
      case 'rest':
        return const Color(0xFF35E68A);
      case 'paused':
        return const Color(0xFFFFB74D);
      case 'finished':
        return const Color(0xFF35E8FF);
      default:
        return const Color(0xFF35BFFF);
    }
  }

  double get timerProgress {
    if (phaseDuration <= 0) return 1.0;

    return (secondsLeft / phaseDuration).clamp(0.0, 1.0).toDouble();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // ====================================================
  // 07 - PRESET EDIT DIALOG
  // ====================================================

  Future<Preset?> _editPresetDialog({Preset? existing}) async {
    String name = existing?.name ?? '';
    String workMin = ((existing?.work ?? 300) ~/ 60).toString();
    String workSec = ((existing?.work ?? 300) % 60).toString();
    String restMin = ((existing?.rest ?? 60) ~/ 60).toString();
    String restSec = ((existing?.rest ?? 60) % 60).toString();
    String rounds = (existing?.rounds ?? 5).toString();

    final result = await showDialog<Preset>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> editValue({
              required String label,
              required String initialValue,
              required TextInputType keyboardType,
              required void Function(String) update,
            }) async {
              final controller = TextEditingController(text: initialValue);

              final value = await showDialog<String>(
                context: dialogContext,
                builder: (editContext) => AlertDialog(
                  backgroundColor: const Color(0xFF172033),
                  title: Text(
                    label,
                    style: const TextStyle(color: Colors.white),
                  ),
                  content: SizedBox(
                    width: 300,
                    child: TextField(
                      controller: controller,
                      autofocus: true,
                      keyboardType: keyboardType,
                      textInputAction: TextInputAction.done,
                      style: const TextStyle(color: Colors.white),
                      onSubmitted: (value) {
                        Navigator.pop(editContext, value.trim());
                      },
                      decoration: const InputDecoration(
                        labelText: 'Enter value',
                        labelStyle: TextStyle(color: Colors.white70),
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: Colors.white54),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(editContext),
                      child: const Text('CANCEL'),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        Navigator.pop(editContext, controller.text.trim());
                      },
                      child: const Text('SAVE'),
                    ),
                  ],
                ),
              );

              controller.dispose();

              if (value != null) {
                setDialogState(() => update(value));
              }
            }

            Widget fieldButton(
              String label,
              String value, {
              bool autofocus = false,
              required TextInputType keyboardType,
              required void Function(String) update,
            }) {
              return SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  autofocus: autofocus,
                  onPressed: () {
                    editValue(
                      label: label,
                      initialValue: value,
                      keyboardType: keyboardType,
                      update: update,
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 16,
                    ),
                  ),
                  child: Row(
                    children: [
                      Text(label),
                      const Spacer(),
                      Text(
                        value.isEmpty ? 'SELECT' : value,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              );
            }

            return FocusTraversalGroup(
              policy: ReadingOrderTraversalPolicy(),
              child: AlertDialog(
                backgroundColor: const Color(0xFF172033),
                title: Text(
                  existing == null ? 'NEW PRESET' : 'EDIT PRESET',
                  style: const TextStyle(color: Colors.white),
                ),
                content: SingleChildScrollView(
                  child: SizedBox(
                    width: 430,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        fieldButton(
                          'PRESET NAME',
                          name,
                          autofocus: true,
                          keyboardType: TextInputType.text,
                          update: (v) => name = v,
                        ),
                        const SizedBox(height: 15),
                        const Text(
                          'WORK',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: fieldButton(
                                'Minutes',
                                workMin,
                                keyboardType: TextInputType.number,
                                update: (v) => workMin = v,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: fieldButton(
                                'Seconds',
                                workSec,
                                keyboardType: TextInputType.number,
                                update: (v) => workSec = v,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 15),
                        const Text(
                          'REST',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: fieldButton(
                                'Minutes',
                                restMin,
                                keyboardType: TextInputType.number,
                                update: (v) => restMin = v,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: fieldButton(
                                'Seconds',
                                restSec,
                                keyboardType: TextInputType.number,
                                update: (v) => restSec = v,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 15),
                        fieldButton(
                          'NUMBER OF ROUNDS',
                          rounds,
                          keyboardType: TextInputType.number,
                          update: (v) => rounds = v,
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('CANCEL'),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      final cleanName = name.trim();
                      final wm = int.tryParse(workMin) ?? 0;
                      final ws = int.tryParse(workSec) ?? 0;
                      final rm = int.tryParse(restMin) ?? 0;
                      final rs = int.tryParse(restSec) ?? 0;
                      final roundCount = int.tryParse(rounds) ?? 1;

                      if (cleanName.isEmpty ||
                          wm < 0 ||
                          ws < 0 ||
                          ws > 59 ||
                          rm < 0 ||
                          rs < 0 ||
                          rs > 59 ||
                          roundCount < 1 ||
                          roundCount > 999 ||
                          (wm * 60 + ws) < 1) {
                        return;
                      }

                      Navigator.pop(
                        dialogContext,
                        Preset(
                          id:
                              existing?.id ??
                              DateTime.now().microsecondsSinceEpoch.toString(),
                          name: cleanName,
                          work: wm * 60 + ws,
                          rest: rm * 60 + rs,
                          rounds: roundCount,
                        ),
                      );
                    },
                    child: const Text('SAVE'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    return result;
  }

  Future<void> _managePresets() async {
    final workingList = presets
        .map(
          (p) => Preset(
            id: p.id,
            name: p.name,
            work: p.work,
            rest: p.rest,
            rounds: p.rounds,
          ),
        )
        .toList();

    const cyan = Color(0xFF35E8FF);

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, refreshDialog) {
            return AlertDialog(
              backgroundColor: const Color(0xFF101B2D),
              titlePadding: const EdgeInsets.fromLTRB(28, 24, 28, 12),
              title: Row(
                children: [
                  Container(
                    width: 5,
                    height: 38,
                    decoration: const BoxDecoration(
                      color: cyan,
                      boxShadow: [
                        BoxShadow(color: cyan, blurRadius: 12, spreadRadius: 2),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  const Text(
                    'PRESETS',
                    style: TextStyle(
                      color: Colors.white,
                      fontFamily: 'monospace',
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 5,
                      shadows: [Shadow(color: cyan, blurRadius: 16)],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 650,
                height: 390,
                child: Column(
                  children: [
                    Expanded(
                      child: workingList.isEmpty
                          ? const Center(
                              child: Text(
                                'NO PRESETS AVAILABLE',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 18,
                                  letterSpacing: 2,
                                ),
                              ),
                            )
                          : FocusTraversalGroup(
                              policy: ReadingOrderTraversalPolicy(),
                              child: ListView.builder(
                                itemCount: workingList.length,
                                itemBuilder: (context, index) {
                                  final p = workingList[index];
                                  final isSelected = p.id == selectedId;

                                  return SizedBox(
                                    height: 78,
                                    child: Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: TextButton(
                                              autofocus: index == 0,
                                              onPressed: () async {
                                                presets = workingList;
                                                await _savePresets();

                                                if (mounted) {
                                                  _selectPreset(p);
                                                }

                                                if (dialogContext.mounted) {
                                                  Navigator.pop(dialogContext);
                                                }
                                              },
                                              style: ButtonStyle(
                                                alignment: Alignment.centerLeft,
                                                padding:
                                                    const WidgetStatePropertyAll(
                                                      EdgeInsets.symmetric(
                                                        horizontal: 18,
                                                        vertical: 10,
                                                      ),
                                                    ),
                                                backgroundColor:
                                                    WidgetStateProperty.resolveWith<
                                                      Color?
                                                    >((states) {
                                                      if (isSelected) {
                                                        return const Color(
                                                          0xFF075B91,
                                                        );
                                                      }
                                                      if (states.contains(
                                                        WidgetState.focused,
                                                      )) {
                                                        return const Color(
                                                          0xFF173B59,
                                                        );
                                                      }
                                                      return const Color(
                                                        0xFF17283E,
                                                      );
                                                    }),
                                                side:
                                                    WidgetStateProperty.resolveWith<
                                                      BorderSide?
                                                    >((states) {
                                                      if (states.contains(
                                                            WidgetState.focused,
                                                          ) ||
                                                          isSelected) {
                                                        return const BorderSide(
                                                          color: cyan,
                                                          width: 2,
                                                        );
                                                      }
                                                      return BorderSide.none;
                                                    }),
                                                shape:
                                                    const WidgetStatePropertyAll(
                                                      RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.all(
                                                              Radius.circular(
                                                                5,
                                                              ),
                                                            ),
                                                      ),
                                                    ),
                                              ),
                                              child: Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    p.name.toUpperCase(),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                      letterSpacing: 1.5,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    'WORK ${_format(p.work)}'
                                                    '  |  REST ${_format(p.rest)}'
                                                    '  |  ${p.rounds} ROUNDS',
                                                    style: const TextStyle(
                                                      color: Colors.white70,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      letterSpacing: 0.8,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          IconButton(
                                            tooltip: 'EDIT ${p.name}',
                                            focusColor: cyan.withOpacity(0.25),
                                            style: ButtonStyle(
                                              backgroundColor:
                                                  WidgetStateProperty.resolveWith<
                                                    Color?
                                                  >(
                                                    (states) =>
                                                        states.contains(
                                                          WidgetState.focused,
                                                        )
                                                        ? cyan.withOpacity(0.22)
                                                        : const Color(
                                                            0xFF17283E,
                                                          ),
                                                  ),
                                              side:
                                                  WidgetStateProperty.resolveWith<
                                                    BorderSide?
                                                  >(
                                                    (states) =>
                                                        states.contains(
                                                          WidgetState.focused,
                                                        )
                                                        ? const BorderSide(
                                                            color: cyan,
                                                            width: 2,
                                                          )
                                                        : BorderSide.none,
                                                  ),
                                            ),
                                            icon: const Icon(
                                              Icons.edit,
                                              color: Colors.white,
                                              size: 25,
                                            ),
                                            onPressed: () async {
                                              final edited =
                                                  await _editPresetDialog(
                                                    existing: p,
                                                  );

                                              if (edited != null) {
                                                refreshDialog(() {
                                                  workingList[index] = edited;
                                                });
                                              }
                                            },
                                          ),
                                          IconButton(
                                            tooltip: 'DELETE ${p.name}',
                                            focusColor: Colors.red.withOpacity(
                                              0.25,
                                            ),
                                            style: ButtonStyle(
                                              backgroundColor:
                                                  WidgetStateProperty.resolveWith<
                                                    Color?
                                                  >(
                                                    (states) =>
                                                        states.contains(
                                                          WidgetState.focused,
                                                        )
                                                        ? Colors.red
                                                              .withOpacity(0.25)
                                                        : const Color(
                                                            0xFF17283E,
                                                          ),
                                                  ),
                                              side:
                                                  WidgetStateProperty.resolveWith<
                                                    BorderSide?
                                                  >(
                                                    (states) =>
                                                        states.contains(
                                                          WidgetState.focused,
                                                        )
                                                        ? const BorderSide(
                                                            color: Colors.red,
                                                            width: 2,
                                                          )
                                                        : BorderSide.none,
                                                  ),
                                            ),
                                            icon: const Icon(
                                              Icons.delete_outline,
                                              color: Colors.redAccent,
                                              size: 25,
                                            ),
                                            onPressed: () {
                                              refreshDialog(() {
                                                workingList.removeAt(index);
                                              });
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        autofocus: workingList.isEmpty,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF087FC7),
                          foregroundColor: Colors.white,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.zero,
                          ),
                        ),
                        onPressed: () async {
                          final newPreset = await _editPresetDialog();

                          if (newPreset != null) {
                            refreshDialog(() {
                              workingList.add(newPreset);
                            });
                          }
                        },
                        icon: const Icon(Icons.add),
                        label: const Text(
                          'ADD PRESET',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('CANCEL'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    presets = workingList;

                    if (!presets.any((p) => p.id == selectedId)) {
                      selectedId = null;
                      hasChosenPreset = false;
                    }

                    await _savePresets();

                    if (mounted) setState(() {});
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  },
                  child: const Text('SAVE'),
                ),
              ],
            );
          },
        );
      },
    );

    if (mounted) setState(() {});
  }

  // 09 - TIMER SETTINGS
  // ====================================================

  Future<void> _settings() async {
    String inputValue = preparation.toString();

    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: AlertDialog(
          backgroundColor: const Color(0xFF172033),
          title: const Text(
            'TIMER SETTINGS',
            style: TextStyle(color: Colors.white),
          ),
          content: SizedBox(
            width: 300,
            child: TextFormField(
              initialValue: inputValue,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              style: const TextStyle(color: Colors.white),
              onChanged: (value) => inputValue = value,
              decoration: const InputDecoration(
                labelText: 'Preparation seconds',
                labelStyle: TextStyle(color: Colors.white70),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('CANCEL'),
            ),
            ElevatedButton(
              onPressed: () {
                final value = int.tryParse(inputValue.trim());
                if (value != null && value >= 0 && value <= 600) {
                  Navigator.pop(dialogContext, value);
                }
              },
              child: const Text('SAVE'),
            ),
          ],
        ),
      ),
    );

    if (!mounted) return;
    if (result != null) {
      setState(() => preparation = result);
      await _saveSettings();
    }
  }

  // 10 - CONTROL BUTTONS
  // ====================================================

  Widget _controlButton(
    IconData icon,
    String label,
    VoidCallback action, {
    Color color = const Color(0xFF25334D),
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ElevatedButton(
        autofocus: label == 'START',
        onPressed: action,
        style: ButtonStyle(
          backgroundColor: WidgetStatePropertyAll<Color>(color),
          foregroundColor: const WidgetStatePropertyAll<Color>(Colors.white),
          elevation: WidgetStateProperty.resolveWith<double>((states) {
            return states.contains(WidgetState.focused) ? 18 : 8;
          }),
          shadowColor: WidgetStatePropertyAll<Color>(color.withOpacity(0.65)),
          shape: const WidgetStatePropertyAll<OutlinedBorder>(CircleBorder()),
          padding: const WidgetStatePropertyAll<EdgeInsets>(EdgeInsets.all(16)),
          minimumSize: const WidgetStatePropertyAll<Size>(Size(58, 58)),
          side: WidgetStateProperty.resolveWith<BorderSide?>((states) {
            if (states.contains(WidgetState.focused)) {
              return const BorderSide(color: Color(0xFF35E8FF), width: 3);
            }
            return BorderSide.none;
          }),
        ),
        child: Icon(icon, size: 26),
      ),
    );
  }

  // ====================================================
  // 11 - MAIN SCREEN
  // ====================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080D19),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final isIdle = phase == 'idle';

          return SizedBox(
            width: w,
            height: h,
            child: Stack(
              children: [
                // BACKGROUND IMAGE
                Positioned.fill(
                  child: Image.asset(
                    'assets/bg.jpg',
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                  ),
                ),

                // DARK OVERLAY FOR READABILITY
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withOpacity(0.48),
                          Colors.black.withOpacity(0.30),
                          Colors.black.withOpacity(0.58),
                        ],
                      ),
                    ),
                  ),
                ),

                // LOGO
                Positioned(
                  top: h * 0.010,
                  left: w * 0.010,
                  child: Image.asset(
                    'assets/Logo.png',
                    width: h * 0.45,
                    height: h * 0.45,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      return const SizedBox.shrink();
                    },
                  ),
                ),

                // DIGITAL CLOCK
                Positioned(
                  top: h * 0.035,
                  right: w * 0.025,
                  child: Row(
                    children: [
                      Text(
                        smallHour,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: h * 0.075,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(width: w * 0.008),
                      const Icon(
                        Icons.access_time,
                        color: Color(0xFF35BFFF),
                        size: 35,
                      ),
                    ],
                  ),
                ),

                // MAIN TIMER PANEL
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // TITANIUM PHASE HUD
                      SizedBox(
                        width: w * 0.48,
                        height: h * 0.15,
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 650),
                            switchInCurve: Curves.easeOutBack,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) {
                              return FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: Tween<double>(
                                    begin: 0.72,
                                    end: 1.0,
                                  ).animate(animation),
                                  child: child,
                                ),
                              );
                            },
                            child: isIdle && !hasChosenPreset
                                ? const SizedBox(key: ValueKey('empty-title'))
                                : FittedBox(
                                    key: ValueKey(phaseLabel),
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      phaseLabel,
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontFamily: 'sans-serif-condensed',
                                        color: phaseColor,
                                        fontSize: h * 0.105,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 5,
                                        shadows: [
                                          Shadow(
                                            color: phaseColor,
                                            blurRadius: 12,
                                          ),
                                          Shadow(
                                            color: phaseColor.withOpacity(0.95),
                                            blurRadius: 30,
                                          ),
                                          Shadow(
                                            color: phaseColor.withOpacity(0.75),
                                            blurRadius: 55,
                                          ),
                                          Shadow(
                                            color: Colors.black,
                                            offset: Offset(0, 5),
                                            blurRadius: 8,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),

                      SizedBox(height: h * 0.018),

                      SizedBox(
                        width: h * 1.05,
                        height: h * 0.43,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            _ModernSquareTimer(
                              progress: timerProgress,
                              color: phaseColor,
                              active:
                                  phase != 'idle' &&
                                  phase != 'paused' &&
                                  phase != 'finished',
                            ),

                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 1000),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) {
                                final scale =
                                    Tween<double>(
                                      begin: 0.55,
                                      end: 1.0,
                                    ).animate(
                                      CurvedAnimation(
                                        parent: animation,
                                        curve: Curves.easeOutBack,
                                      ),
                                    );

                                final blur = Tween<double>(begin: 15, end: 0)
                                    .animate(
                                      CurvedAnimation(
                                        parent: animation,
                                        curve: Curves.easeOutCubic,
                                      ),
                                    );

                                return FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                    scale: scale,
                                    child: AnimatedBuilder(
                                      animation: blur,
                                      builder: (context, content) {
                                        return ImageFiltered(
                                          imageFilter: ui.ImageFilter.blur(
                                            sigmaX: blur.value,
                                            sigmaY: blur.value,
                                          ),
                                          child: content,
                                        );
                                      },
                                      child: child,
                                    ),
                                  ),
                                );
                              },
                              child: isIdle && !hasChosenPreset
                                  ? const _AnimatedIdlePhrases(
                                      key: ValueKey('phrases'),
                                    )
                                  : Padding(
                                      key: const ValueKey('timer'),
                                      padding: EdgeInsets.symmetric(
                                        horizontal: h * 0.10,
                                        vertical: h * 0.025,
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          displayTime,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: h * 0.24,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 2,
                                            shadows: [
                                              Shadow(
                                                color: phaseColor.withOpacity(
                                                  0.75,
                                                ),
                                                blurRadius: 30,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),

                      // PRESET INFO
                      if (phase == 'idle' &&
                          hasChosenPreset &&
                          selectedPreset != null) ...[
                        SizedBox(height: h * 0.008),
                        Text(
                          '${selectedPreset!.name}  •  '
                          '${selectedPreset!.rounds} ROUNDS',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: h * 0.03,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // TITANIUM ROUND HUD
                if (phase != 'idle' && phase != 'finished')
                  Positioned(
                    right: w * 0.025,
                    bottom: h * 0.12,
                    child: Container(
                      width: h * 0.19,
                      height: h * 0.16,
                      padding: EdgeInsets.symmetric(
                        horizontal: h * 0.018,
                        vertical: h * 0.012,
                      ),
                      decoration: ShapeDecoration(
                        shape: BeveledRectangleBorder(
                          borderRadius: BorderRadius.circular(3),
                          side: BorderSide(
                            color: const Color(0xFF35CFFF).withOpacity(0.9),
                            width: 1.8,
                          ),
                        ),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF26394D),
                            Color(0xFF0A1422),
                            Color(0xFF050A12),
                          ],
                        ),
                        shadows: [
                          BoxShadow(
                            color: const Color(0xFF00BFFF).withOpacity(0.48),
                            blurRadius: 32,
                            spreadRadius: 3,
                          ),
                          BoxShadow(
                            color: const Color(0xFF087FC7).withOpacity(0.30),
                            blurRadius: 55,
                            spreadRadius: 7,
                          ),
                          const BoxShadow(
                            color: Colors.black,
                            blurRadius: 18,
                            offset: Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'ROUND',
                                style: TextStyle(
                                  color: const Color(0xFF72DFFF),
                                  fontSize: h * 0.019,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 3,
                                ),
                              ),
                              Container(
                                width: h * 0.012,
                                height: h * 0.012,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF35DFFF),
                                  shape: BoxShape.rectangle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Color(0xFF00BFFF),
                                      blurRadius: 10,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              currentRound.toString().padLeft(2, '0'),
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: h * 0.075,
                                fontWeight: FontWeight.w900,
                                height: 0.95,
                                letterSpacing: 2,
                                shadows: [
                                  Shadow(
                                    color: const Color(0xFF35CFFF)
                                        .withOpacity(0.85),
                                    blurRadius: 24,
                                  ),
                                  const Shadow(
                                    color: Color(0xFF35BFFF),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Container(
                            height: 2,
                            width: double.infinity,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Colors.transparent,
                                  Color(0xFF35CFFF),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                          Text(
                            'OF ${(selectedPreset?.rounds ?? 0).toString().padLeft(2, '0')}',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: h * 0.019,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // BUTTONS
                Positioned(
                  bottom: h * 0.025,
                  left: w * 0.008,
                  child: FocusTraversalGroup(
                    policy: ReadingOrderTraversalPolicy(),
                    child: Row(
                      children: [
                        _controlButton(
                          Icons.play_arrow,
                          'START',
                          _start,
                          color: const Color(0xFFB9271B),
                        ),
                        _controlButton(Icons.pause, 'PAUSE', _pause),
                        _controlButton(Icons.play_circle, 'RESUME', _resume),
                        _controlButton(Icons.stop, 'RESET', _reset),
                        _controlButton(Icons.layers, 'PRESETS', _managePresets),
                        _controlButton(Icons.settings, 'SETTINGS', _settings),
                      ],
                    ),
                  ),
                ),

                // FOOTER
                Positioned(
                  bottom: h * 0.035,
                  right: w * 0.025,
                  width: w * 0.30,
                  child: IgnorePointer(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: const Text(
                        'MR ESCOLA DE JIUJITSU',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ======================================================
// 12 - FUTURISTIC GLITCH PHRASES
// ======================================================

class _AnimatedIdlePhrases extends StatefulWidget {
  const _AnimatedIdlePhrases({super.key});

  @override
  State<_AnimatedIdlePhrases> createState() => _AnimatedIdlePhrasesState();
}

class _AnimatedIdlePhrasesState extends State<_AnimatedIdlePhrases>
    with TickerProviderStateMixin {
  Timer? phraseTimer;

  int currentIndex = 0;
  int glitchSeed = 0;

  late final AnimationController burstController;
  late final AnimationController glitchController;

  final List<String> phrases = const [
    'NEW',
    'ZONE',
    'YOU',
    'WILL',
    'NEVER',
    'WALK',
    'ALONE',
    '224',
    'ONE',
    'FAMILY',
  ];

  @override
  void initState() {
    super.initState();

    burstController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    )..repeat();

    glitchController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..repeat();

    phraseTimer = Timer.periodic(const Duration(milliseconds: 2400), (_) {
      if (!mounted) return;

      setState(() {
        currentIndex = (currentIndex + 1) % phrases.length;
        glitchSeed++;
      });
    });
  }

  @override
  void dispose() {
    phraseTimer?.cancel();
    burstController.dispose();
    glitchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final fontSize = constraints.maxHeight * 0.29;

        return SizedBox(
          width: constraints.maxWidth,
          height: constraints.maxHeight,
          child: Stack(
            alignment: Alignment.center,
            children: [
              AnimatedBuilder(
                animation: burstController,
                builder: (context, child) {
                  return CustomPaint(
                    size: Size.infinite,
                    painter: _BurstPainter(progress: burstController.value),
                  );
                },
              ),

              AnimatedBuilder(
                animation: glitchController,
                builder: (context, child) {
                  return CustomPaint(
                    size: Size.infinite,
                    painter: _ScanLinePainter(progress: glitchController.value),
                  );
                },
              ),

              Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    return FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.88,
                          end: 1,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: _GlitchPhrase(
                    key: ValueKey(currentIndex),
                    phrase: phrases[currentIndex],
                    fontSize: fontSize,
                    seed: glitchSeed,
                    controller: glitchController,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ======================================================
// 13 - GLITCH TEXT EFFECT
// ======================================================

class _GlitchPhrase extends StatelessWidget {
  final String phrase;
  final double fontSize;
  final int seed;
  final Animation<double> controller;

  const _GlitchPhrase({
    super.key,
    required this.phrase,
    required this.fontSize,
    required this.seed,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final t = controller.value;

        final glitchActive =
            (t > 0.12 && t < 0.19) ||
            (t > 0.48 && t < 0.54) ||
            (t > 0.81 && t < 0.86);

        final random = math.sin((t * 1000) + seed * 17);

        final dx = glitchActive ? random * 5 : 0.0;
        final dy = glitchActive ? random * 2 : 0.0;

        final redOffset = glitchActive ? 5.0 : 2.0;
        final blueOffset = glitchActive ? -5.0 : -2.0;

        final textStyle = TextStyle(
          fontFamily: 'monospace',
          fontFamilyFallback: const ['sans-serif-condensed', 'Roboto'],
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: 3.5,
          height: 0.95,
        );

        return Transform.translate(
          offset: Offset(dx, dy),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.translate(
                offset: Offset(redOffset, 0),
                child: Text(
                  phrase,
                  textAlign: TextAlign.center,
                  style: textStyle.copyWith(
                    color: const Color(0xFFFF245C)
                        .withOpacity(glitchActive ? 0.9 : 0.42),
                    shadows: const [
                      Shadow(color: Color(0xFFFF1744), blurRadius: 18),
                    ],
                  ),
                ),
              ),

              Transform.translate(
                offset: Offset(blueOffset, 0),
                child: Text(
                  phrase,
                  textAlign: TextAlign.center,
                  style: textStyle.copyWith(
                    color: const Color(0xFF00E5FF)
                        .withOpacity(glitchActive ? 0.9 : 0.42),
                    shadows: const [
                      Shadow(color: Color(0xFF00E5FF), blurRadius: 18),
                    ],
                  ),
                ),
              ),

              Text(
                phrase,
                textAlign: TextAlign.center,
                style: textStyle.copyWith(
                  color: Colors.white,
                  letterSpacing: 4,
                  shadows: [
                    Shadow(
                      color: const Color(0xFF00D9FF).withOpacity(0.85),
                      blurRadius: 20,
                    ),
                    Shadow(
                      color: Colors.white.withOpacity(0.35),
                      blurRadius: 35,
                    ),
                  ],
                ),
              ),

              if (glitchActive)
                Positioned(
                  left: 0,
                  right: 0,
                  top: fontSize * (0.25 + (t * 3 % 1) * 0.5),
                  child: Container(
                    height: 2,
                    color: Colors.white.withOpacity(0.8),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ======================================================
// 14 - BURST LIGHT RAYS
// ======================================================

class _BurstPainter extends CustomPainter {
  final double progress;

  _BurstPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    final maxRadius = size.height * 0.48;
    final expansion = Curves.easeOutCubic.transform(progress);
    final fade = (1 - progress).clamp(0.0, 1.0);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 32; i++) {
      final angle = (math.pi * 2 * i / 32) + (progress * 0.18);

      final innerRadius = maxRadius * 0.12;
      final outerRadius = maxRadius * (0.25 + expansion * 0.72);
      final variation = 0.75 + 0.25 * math.sin(i * 2.4);

      final start = Offset(
        center.dx + math.cos(angle) * innerRadius,
        center.dy + math.sin(angle) * innerRadius,
      );

      final end = Offset(
        center.dx + math.cos(angle) * outerRadius * variation,
        center.dy + math.sin(angle) * outerRadius * variation,
      );

      paint
        ..color = const Color(0xFF35BFFF).withOpacity(fade * 0.42)
        ..strokeWidth = i % 3 == 0 ? 2.2 : 1.1
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);

      canvas.drawLine(start, end, paint);
    }

    final flashRadius = maxRadius * (0.12 + expansion * 0.28);

    final flashPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withOpacity(fade * 0.18),
          const Color(0xFF35BFFF).withOpacity(fade * 0.12),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: center, radius: flashRadius));

    canvas.drawCircle(center, flashRadius, flashPaint);
  }

  @override
  bool shouldRepaint(covariant _BurstPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

// ======================================================
// 15 - SCAN LINE EFFECT
// ======================================================

class _ScanLinePainter extends CustomPainter {
  final double progress;

  _ScanLinePainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF35DFFF).withOpacity(0.10)
      ..strokeWidth = 1;

    const spacing = 8.0;

    for (double y = 0; y < size.height; y += spacing) {
      canvas.drawLine(
        Offset(size.width * 0.08, y),
        Offset(size.width * 0.92, y),
        paint,
      );
    }

    final scanY = size.height * progress;

    final scanPaint = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.transparent,
          const Color(0xFF35DFFF).withOpacity(0.25),
          Colors.white.withOpacity(0.45),
          const Color(0xFF35DFFF).withOpacity(0.25),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, scanY - 4, size.width, 8));

    canvas.drawRect(Rect.fromLTWH(0, scanY - 4, size.width, 8), scanPaint);
  }

  @override
  bool shouldRepaint(covariant _ScanLinePainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

// ======================================================
// 16 - FUTURISTIC TIMER PANEL
// ======================================================

class _ModernSquareTimer extends StatefulWidget {
  final double progress;
  final Color color;
  final bool active;

  const _ModernSquareTimer({
    required this.progress,
    required this.color,
    required this.active,
  });

  @override
  State<_ModernSquareTimer> createState() => _ModernSquareTimerState();
}

class _ModernSquareTimerState extends State<_ModernSquareTimer>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller;

  @override
  void initState() {
    super.initState();

    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    if (widget.active) controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _ModernSquareTimer oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.active && !controller.isAnimating) {
      controller.repeat();
    } else if (!widget.active && controller.isAnimating) {
      controller.stop();
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        return CustomPaint(
          size: Size.infinite,
          painter: _ModernPanelPainter(
            progress: widget.progress,
            color: widget.color,
            animation: controller.value,
            active: widget.active,
          ),
        );
      },
    );
  }
}

// ======================================================
// 17 - PANEL GRAPHICS
// ======================================================

class _ModernPanelPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double animation;
  final bool active;

  _ModernPanelPainter({
    required this.progress,
    required this.color,
    required this.animation,
    required this.active,
  });

  Path _createPanelPath(Rect rect) {
    final cut = rect.height * 0.19;
    final smallCut = rect.height * 0.055;

    return Path()
      ..moveTo(rect.left + cut, rect.top)
      ..lineTo(rect.right - cut, rect.top)
      ..lineTo(rect.right - smallCut, rect.top + cut * 0.55)
      ..lineTo(rect.right, rect.top + cut)
      ..lineTo(rect.right, rect.bottom - cut)
      ..lineTo(rect.right - cut, rect.bottom)
      ..lineTo(rect.left + cut, rect.bottom)
      ..lineTo(rect.left, rect.bottom - cut)
      ..lineTo(rect.left, rect.top + cut)
      ..lineTo(rect.left + smallCut, rect.top + cut * 0.55)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final value = progress.clamp(0.0, 1.0).toDouble();

    final pulse = active
        ? 0.78 + 0.22 * math.sin(animation * math.pi * 2)
        : 0.65;

    final rect = Rect.fromLTWH(10, 10, size.width - 20, size.height - 20);

    final outerPath = _createPanelPath(rect);

    // OUTER SHADOW
    final shadowPaint = Paint()
      ..color = color.withOpacity(0.13 * pulse)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 28
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);

    canvas.drawPath(outerPath, shadowPaint);

    // BACKGROUND
    final backgroundPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF17243A), Color(0xFF090F1C), Color(0xFF111D30)],
      ).createShader(rect)
      ..style = PaintingStyle.fill;

    canvas.drawPath(outerPath, backgroundPaint);

    // INNER PANEL
    final innerRect = rect.deflate(9);
    final innerPath = _createPanelPath(innerRect);

    final innerPaint = Paint()
      ..color = const Color(0xFF050A13).withOpacity(0.62)
      ..style = PaintingStyle.fill;

    canvas.drawPath(innerPath, innerPaint);

    // INNER LIGHT
    final innerGlow = Paint()
      ..color = color.withOpacity(0.045 * pulse)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30);

    canvas.drawPath(innerPath, innerGlow);

    // FRAME
    final framePaint = Paint()
      ..color = const Color(0xFF52647D).withOpacity(0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;

    canvas.drawPath(outerPath, framePaint);

    // PROGRESS TRACK
    final trackPath = _createPanelPath(rect.deflate(8));

    final trackPaint = Paint()
      ..color = const Color(0xFF34465F).withOpacity(0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.0
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(trackPath, trackPaint);

    // PROGRESS GLOW
    final metrics = trackPath.computeMetrics().toList();

    if (metrics.isNotEmpty && value > 0) {
      final metric = metrics.first;
      final progressPath = metric.extractPath(0, metric.length * value);

      final glowPaint = Paint()
        ..color = color.withOpacity(0.55 * pulse)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 19
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11);

      canvas.drawPath(progressPath, glowPaint);

      // PROGRESS OUTLINE
      final progressPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            color.withOpacity(0.55),
            color,
            const Color(0xFF35E8FF),
            color,
          ],
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      canvas.drawPath(progressPath, progressPaint);

      // MOVING LIGHT
      final tangent = metric.getTangentForOffset(metric.length * value);

      if (tangent != null) {
        final endpointGlow = Paint()
          ..color = color.withOpacity(0.65)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13);

        canvas.drawCircle(tangent.position, 10, endpointGlow);

        canvas.drawCircle(tangent.position, 4, Paint()..color = Colors.white);
      }
    }

    // SIDE DETAILS
    final detailPaint = Paint()
      ..color = color.withOpacity(0.45 * pulse)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    final leftDetail = Path()
      ..moveTo(rect.left + 24, rect.center.dy - 17)
      ..lineTo(rect.left + 24, rect.center.dy + 17)
      ..moveTo(rect.left + 34, rect.center.dy - 9)
      ..lineTo(rect.left + 34, rect.center.dy + 9);

    final rightDetail = Path()
      ..moveTo(rect.right - 24, rect.center.dy - 17)
      ..lineTo(rect.right - 24, rect.center.dy + 17)
      ..moveTo(rect.right - 34, rect.center.dy - 9)
      ..lineTo(rect.right - 34, rect.center.dy + 9);

    canvas.drawPath(leftDetail, detailPaint);
    canvas.drawPath(rightDetail, detailPaint);
  }

  @override
  bool shouldRepaint(covariant _ModernPanelPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.animation != animation ||
        oldDelegate.active != active;
  }
}
