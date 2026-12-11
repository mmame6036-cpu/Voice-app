import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class FishShooterGamePage extends StatefulWidget {
  const FishShooterGamePage({super.key});

  @override
  State<FishShooterGamePage> createState() => _FishShooterGamePageState();
}

enum _CreatureShape {
  koi,
  shark,
  turtle,
  octopus,
  jellyfish,
  ray,
  dolphin,
  reefFish,
}

class _FishSpecies {
  final String id;
  final String name;
  final String assetPath;
  final int maxHp;
  final int multiplier;
  final double size;
  final double speed;
  final Color fallbackColor;
  final Color secondaryColor;
  final _CreatureShape shape;

  const _FishSpecies({
    required this.id,
    required this.name,
    required this.assetPath,
    required this.maxHp,
    required this.multiplier,
    required this.size,
    required this.speed,
    required this.fallbackColor,
    required this.secondaryColor,
    this.shape = _CreatureShape.reefFish,
  });
}

enum _SwimPattern {
  leftToRight,
  rightToLeft,
  topDiagonal,
  bottomDiagonal,
  zigzagChaos,
}

class _ActiveFish {
  final String uid;
  final _FishSpecies species;
  double x;
  double y;
  double vx;
  double vy;
  int hp;
  final _SwimPattern pattern;
  final double waveOffset;
  final double waveFreq;
  final double waveAmp;
  int hitFlashFrames = 0;
  int turnCooldown = 0;

  _ActiveFish({
    required this.uid,
    required this.species,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.pattern,
    required this.waveOffset,
    required this.waveFreq,
    required this.waveAmp,
  }) : hp = species.maxHp;

  bool get facingRight => vx >= 0;
}

class _Projectile {
  double x;
  double y;
  final double vx;
  final double vy;
  final int powerLevel;
  final int betCost;

  _Projectile({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.powerLevel,
    required this.betCost,
  });
}

class _BurstEffect {
  final double x;
  final double y;
  final int reward;
  final String fishName;
  int life;

  _BurstEffect({
    required this.x,
    required this.y,
    required this.reward,
    required this.fishName,
    this.life = 30,
  });
}

/// የJPG ምስሎችን ዳራ (Background) በራሱ አጥፍቶ አሳውን ብቻ ነጥሎ የሚያወጣ Cache እና Processor
class _TransparentSpriteCache {
  static final Map<String, ui.Image?> _cache = {};
  static final Set<String> _loading = {};

  static ui.Image? getSprite(String assetPath, VoidCallback onLoaded) {
    if (_cache.containsKey(assetPath)) {
      return _cache[assetPath];
    }
    if (!_loading.contains(assetPath)) {
      _loading.add(assetPath);
      _processAsset(assetPath, onLoaded);
    }
    return null;
  }

  static Future<void> _processAsset(
      String assetPath, VoidCallback onLoaded) async {
    try {
      final ByteData data = await rootBundle.load(assetPath);
      final ui.Codec codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(),
        targetWidth: 220, // ፈጣን እና ጥራት ያለው ፕሮሰሲንግ
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ui.Image srcImg = frame.image;
      final int w = srcImg.width;
      final int h = srcImg.height;

      final ByteData? rgbaData =
          await srcImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgbaData == null) {
        _cache[assetPath] = srcImg;
        onLoaded();
        return;
      }

      final Uint8List pixels = rgbaData.buffer.asUint8List();

      // የ4ቱን ማዕዘኖች ቀለም በመውሰድ የዳራውን (Background) ቀለም ማወቅ
      final List<List<int>> corners = [
        _getPixel(pixels, w, 2, 2),
        _getPixel(pixels, w, w - 3, 2),
        _getPixel(pixels, w, 2, h - 3),
        _getPixel(pixels, w, w - 3, h - 3),
      ];

      int bgR = 0, bgG = 0, bgB = 0;
      for (final c in corners) {
        bgR += c[0];
        bgG += c[1];
        bgB += c[2];
      }
      bgR ~/= 4;
      bgG ~/= 4;
      bgB ~/= 4;

      // ከዳራው ጋር የሚመሳሰሉ ፒክስሎችን (እና ነጭ/ጥቁር ዳራዎችን) ወደ Transparent መቀየር
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final int idx = (y * w + x) * 4;
          final int r = pixels[idx];
          final int g = pixels[idx + 1];
          final int b = pixels[idx + 2];

          final double distCorner = sqrt(
            pow(r - bgR, 2) + pow(g - bgG, 2) + pow(b - bgB, 2),
          );

          // ጠርዝ አካባቢ ላሉ ፒክስሎች የበለጠ ማጽጃ
          final double edgeFactor = (x < 8 || x > w - 9 || y < 8 || y > h - 9)
              ? 1.35
              : 1.0;

          if (distCorner < 58 * edgeFactor) {
            pixels[idx + 3] = 0; // ሙሉ በሙሉ አጥፋው (Transparent)
          } else if (distCorner < 82 * edgeFactor) {
            // ለስላሳ ጠርዝ (Anti-aliased soft edge)
            final double alphaRatio =
                ((distCorner - 58 * edgeFactor) / (24 * edgeFactor))
                    .clamp(0.0, 1.0);
            pixels[idx + 3] = (alphaRatio * 255).toInt();
          }
        }
      }

      final Completer<ui.Image> completer = Completer();
      ui.decodeImageFromPixels(
        pixels,
        w,
        h,
        ui.PixelFormat.rgba8888,
        (ui.Image result) => completer.complete(result),
      );
      final ui.Image processed = await completer.future;
      _cache[assetPath] = processed;
      onLoaded();
    } catch (_) {
      _cache[assetPath] = null;
    } finally {
      _loading.remove(assetPath);
    }
  }

  static List<int> _getPixel(Uint8List pixels, int width, int x, int y) {
    final int idx = (y * width + x) * 4;
    return [pixels[idx], pixels[idx + 1], pixels[idx + 2]];
  }
}

class _FishShooterGamePageState extends State<FishShooterGamePage> {
  final User? _user = FirebaseAuth.instance.currentUser;
  final Random _rng = Random();

  // Exact filenames uploaded to assets/fish/ (A.jpg - Am.jpg)
  static const List<_FishSpecies> _speciesList = [
    // Tier 1: Smallest / Fast Reef Creatures (A.jpg - G.jpg)
    _FishSpecies(id: 'A', name: 'Coral Reef Star', assetPath: 'assets/fish/A.jpg', maxHp: 2, multiplier: 2, size: 64, speed: 1.6, fallbackColor: Color(0xFF38BDF8), secondaryColor: Color(0xFF1D4ED8), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'B', name: 'Pearl Conch Shell', assetPath: 'assets/fish/B.jpg', maxHp: 3, multiplier: 3, size: 66, speed: 1.4, fallbackColor: Color(0xFFF472B6), secondaryColor: Color(0xFFBE185D), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'C', name: 'Baby Reef Guppy', assetPath: 'assets/fish/C.jpg', maxHp: 3, multiplier: 3, size: 70, speed: 2.3, fallbackColor: Color(0xFF38BDF8), secondaryColor: Color(0xFF0284C7), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'D', name: 'Azure Minnow', assetPath: 'assets/fish/D.jpg', maxHp: 4, multiplier: 4, size: 72, speed: 2.2, fallbackColor: Color(0xFF2563EB), secondaryColor: Color(0xFF93C5FD), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'E', name: 'Blue Tang', assetPath: 'assets/fish/E.jpg', maxHp: 4, multiplier: 4, size: 74, speed: 2.1, fallbackColor: Color(0xFF0284C7), secondaryColor: Color(0xFFFACC15), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'F', name: 'Crystal Jellyfish', assetPath: 'assets/fish/F.jpg', maxHp: 5, multiplier: 5, size: 76, speed: 1.6, fallbackColor: Color(0xFF60A5FA), secondaryColor: Color(0xFFDBEAFE), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'G', name: 'Sunburst Goldfish', assetPath: 'assets/fish/G.jpg', maxHp: 6, multiplier: 6, size: 80, speed: 1.9, fallbackColor: Color(0xFFEA580C), secondaryColor: Color(0xFFFDE047), shape: _CreatureShape.koi),

    // Tier 2: Colorful & Betta Species (H.jpg - O.jpg)
    _FishSpecies(id: 'H', name: 'Electric Cichlid', assetPath: 'assets/fish/H.jpg', maxHp: 7, multiplier: 7, size: 84, speed: 2.0, fallbackColor: Color(0xFF1E40AF), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'I', name: 'Silver Carp', assetPath: 'assets/fish/I.jpg', maxHp: 8, multiplier: 8, size: 86, speed: 1.8, fallbackColor: Color(0xFFE2E8F0), secondaryColor: Color(0xFF64748B), shape: _CreatureShape.koi),
    _FishSpecies(id: 'J', name: 'Crimson Crown Betta', assetPath: 'assets/fish/J.jpg', maxHp: 8, multiplier: 9, size: 90, speed: 1.7, fallbackColor: Color(0xFFDC2626), secondaryColor: Color(0xFFFCA5A5), shape: _CreatureShape.koi),
    _FishSpecies(id: 'K', name: 'Sakura Pink Betta', assetPath: 'assets/fish/K.jpg', maxHp: 9, multiplier: 10, size: 92, speed: 1.7, fallbackColor: Color(0xFFEC4899), secondaryColor: Color(0xFFFBCFE8), shape: _CreatureShape.koi),
    _FishSpecies(id: 'L', name: 'Violet Silk Betta', assetPath: 'assets/fish/L.jpg', maxHp: 9, multiplier: 10, size: 94, speed: 1.75, fallbackColor: Color(0xFF9333EA), secondaryColor: Color(0xFFD8B4FE), shape: _CreatureShape.koi),
    _FishSpecies(id: 'M', name: 'Rainbow Coral Fish', assetPath: 'assets/fish/M.jpg', maxHp: 10, multiplier: 12, size: 94, speed: 1.85, fallbackColor: Color(0xFFF59E0B), secondaryColor: Color(0xFFEC4899), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'N', name: 'Prism Fin Betta', assetPath: 'assets/fish/N.jpg', maxHp: 12, multiplier: 14, size: 98, speed: 1.65, fallbackColor: Color(0xFF10B981), secondaryColor: Color(0xFFA7F3D0), shape: _CreatureShape.koi),
    _FishSpecies(id: 'O', name: 'Galaxy Neon Betta', assetPath: 'assets/fish/O.jpg', maxHp: 14, multiplier: 16, size: 102, speed: 1.6, fallbackColor: Color(0xFF6366F1), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.koi),

    // Tier 3: Exotic Glowing Bettas, Jellyfish & Koi (P.jpg - W.jpg)
    _FishSpecies(id: 'P', name: 'Twin Flame Betta', assetPath: 'assets/fish/P.jpg', maxHp: 15, multiplier: 18, size: 104, speed: 1.55, fallbackColor: Color(0xFFE11D48), secondaryColor: Color(0xFFFACC15), shape: _CreatureShape.koi),
    _FishSpecies(id: 'Q', name: 'Pearl Coral Betta', assetPath: 'assets/fish/Q.jpg', maxHp: 15, multiplier: 18, size: 104, speed: 1.5, fallbackColor: Color(0xFFF8FAFC), secondaryColor: Color(0xFFFB7185), shape: _CreatureShape.koi),
    _FishSpecies(id: 'S', name: 'Cyan Glow Jellyfish', assetPath: 'assets/fish/S.jpg', maxHp: 16, multiplier: 20, size: 106, speed: 1.4, fallbackColor: Color(0xFF06B6D4), secondaryColor: Color(0xFFCFFAFE), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'T', name: 'Aurora Jellyfish', assetPath: 'assets/fish/T.jpg', maxHp: 17, multiplier: 22, size: 108, speed: 1.35, fallbackColor: Color(0xFFA855F7), secondaryColor: Color(0xFFF472B6), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'U', name: 'Imperial Golden Koi', assetPath: 'assets/fish/U.jpg', maxHp: 18, multiplier: 25, size: 118, speed: 1.5, fallbackColor: Color(0xFFF59E0B), secondaryColor: Color(0xFFFFFFFF), shape: _CreatureShape.koi),
    _FishSpecies(id: 'V', name: 'Lotus Tricolor Koi', assetPath: 'assets/fish/V.jpg', maxHp: 20, multiplier: 28, size: 122, speed: 1.5, fallbackColor: Color(0xFFFAFAFA), secondaryColor: Color(0xFFFF3D00), shape: _CreatureShape.koi),
    _FishSpecies(id: 'W', name: 'Ruby Reef Octopus', assetPath: 'assets/fish/W.jpg', maxHp: 21, multiplier: 30, size: 116, speed: 1.45, fallbackColor: Color(0xFFF43F5E), secondaryColor: Color(0xFFFDA4AF), shape: _CreatureShape.octopus),

    // Tier 4: Rays, Turtles & Dolphins (X.jpg - Ad.jpg)
    _FishSpecies(id: 'X', name: 'Amethyst Smile Ray', assetPath: 'assets/fish/X.jpg', maxHp: 22, multiplier: 32, size: 118, speed: 1.55, fallbackColor: Color(0xFF8B5CF6), secondaryColor: Color(0xFFDDD6FE), shape: _CreatureShape.ray),
    _FishSpecies(id: 'Y', name: 'Emerald Spot Stingray', assetPath: 'assets/fish/Y.jpg', maxHp: 24, multiplier: 35, size: 120, speed: 1.5, fallbackColor: Color(0xFF0D9488), secondaryColor: Color(0xFF5EEAD4), shape: _CreatureShape.ray),
    _FishSpecies(id: 'Z', name: 'Starlight Eagle Ray', assetPath: 'assets/fish/Z.jpg', maxHp: 25, multiplier: 38, size: 124, speed: 1.6, fallbackColor: Color(0xFF1D4ED8), secondaryColor: Color(0xFFBAE6FD), shape: _CreatureShape.ray),
    _FishSpecies(id: 'AB', name: 'Emerald Sea Turtle', assetPath: 'assets/fish/AB.jpg', maxHp: 26, multiplier: 40, size: 126, speed: 1.3, fallbackColor: Color(0xFF16A34A), secondaryColor: Color(0xFF86EFAC), shape: _CreatureShape.turtle),
    _FishSpecies(id: 'Ac', name: 'Sapphire Sea Turtle', assetPath: 'assets/fish/Ac.jpg', maxHp: 28, multiplier: 45, size: 128, speed: 1.3, fallbackColor: Color(0xFF0369A1), secondaryColor: Color(0xFF7DD3FC), shape: _CreatureShape.turtle),
    _FishSpecies(id: 'Ad', name: 'Azure Dolphin', assetPath: 'assets/fish/Ad.jpg', maxHp: 30, multiplier: 50, size: 136, speed: 1.9, fallbackColor: Color(0xFF2563EB), secondaryColor: Color(0xFFE0F2FE), shape: _CreatureShape.dolphin),

    // Tier 5: Mega Bosses (Ae.jpg - Am.jpg)
    _FishSpecies(id: 'Ae', name: 'Coral Tentacle Octopus', assetPath: 'assets/fish/Ae.jpg', maxHp: 34, multiplier: 60, size: 138, speed: 1.25, fallbackColor: Color(0xFFEA580C), secondaryColor: Color(0xFFFED7AA), shape: _CreatureShape.octopus),
    _FishSpecies(id: 'Af', name: 'Abyssal Cosmic Octopus', assetPath: 'assets/fish/Af.jpg', maxHp: 38, multiplier: 70, size: 142, speed: 1.15, fallbackColor: Color(0xFF6D28D9), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.octopus),
    _FishSpecies(id: 'Ag', name: 'Colossal Golden Kraken', assetPath: 'assets/fish/Ag.jpg', maxHp: 42, multiplier: 80, size: 148, speed: 1.1, fallbackColor: Color(0xFFD97706), secondaryColor: Color(0xFFFEF08A), shape: _CreatureShape.octopus),
    _FishSpecies(id: 'Ah', name: 'Great Blue Shark', assetPath: 'assets/fish/Ah.jpg', maxHp: 48, multiplier: 95, size: 154, speed: 1.35, fallbackColor: Color(0xFF1E3A8A), secondaryColor: Color(0xFFE2E8F0), shape: _CreatureShape.shark),
    _FishSpecies(id: 'Am', name: 'Titan Whale Shark', assetPath: 'assets/fish/Am.jpg', maxHp: 55, multiplier: 120, size: 168, speed: 1.0, fallbackColor: Color(0xFF0F766E), secondaryColor: Color(0xFFCCFBF1), shape: _CreatureShape.shark),
  ];

  static const List<int> _cannonLevels = [10, 50, 100, 500];
  int _cannonLevelIdx = 0;

  final List<_ActiveFish> _fishes = [];
  final List<_Projectile> _projectiles = [];
  final List<_BurstEffect> _bursts = [];

  Timer? _loopTimer;
  Timer? _spawnTimer;
  double _cannonAngle = 0.0;
  Size _arenaSize = Size.zero;
  int _tickCount = 0;

  int _localCoins = 5000;
  int _sessionWon = 0;
  bool _autoFire = false;
  Offset? _lastAimTarget;
  int _pendingCoinDelta = 0;
  Timer? _syncTimer;

  int get _currentBet => _cannonLevels[_cannonLevelIdx];
  int get _cannonDamage => _cannonLevelIdx + 1;

  @override
  void initState() {
    super.initState();
    _loadInitialCoins();
    _loopTimer = Timer.periodic(const Duration(milliseconds: 28), (_) {
      _updateGameTick();
    });
    _spawnTimer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      _spawnFish();
    });
    _syncTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _flushCoinsToFirestore();
    });
  }

  @override
  void dispose() {
    _loopTimer?.cancel();
    _spawnTimer?.cancel();
    _syncTimer?.cancel();
    _flushCoinsToFirestore();
    super.dispose();
  }

  Future<void> _loadInitialCoins() async {
    final uid = _user?.uid;
    if (uid == null) return;
    try {
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = doc.data();
      if (data != null && mounted) {
        final raw = data['coins'] ?? data['balance'] ?? 5000;
        setState(() {
          _localCoins = (raw is num) ? raw.toInt() : 5000;
        });
      }
    } catch (_) {}
  }

  Future<void> _flushCoinsToFirestore() async {
    final uid = _user?.uid;
    if (uid == null || _pendingCoinDelta == 0) return;
    final delta = _pendingCoinDelta;
    _pendingCoinDelta = 0;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'coins': FieldValue.increment(delta),
      }, SetOptions(merge: true));
    } catch (_) {
      _pendingCoinDelta += delta;
    }
  }

  void _spawnFish() {
    if (_arenaSize == Size.zero || _fishes.length >= 22) return;

    final roll = _rng.nextInt(100);
    int idx;
    if (roll < 32) {
      idx = _rng.nextInt(7);
    } else if (roll < 62) {
      idx = 7 + _rng.nextInt(8);
    } else if (roll < 82) {
      idx = 15 + _rng.nextInt(7);
    } else if (roll < 94) {
      idx = 22 + _rng.nextInt(6);
    } else {
      idx = 28 + _rng.nextInt(5);
    }

    final species = _speciesList[idx];
    final patterns = _SwimPattern.values;
    final pattern = patterns[_rng.nextInt(patterns.length)];

    final double minY = 75;
    final double maxY = max(160, _arenaSize.height - 165);
    double startX = 0;
    double startY = minY + _rng.nextDouble() * (maxY - minY);
    double vx = species.speed;
    double vy = 0;

    switch (pattern) {
      case _SwimPattern.leftToRight:
        startX = -species.size * 0.7;
        vx = species.speed * (0.9 + _rng.nextDouble() * 0.35);
        vy = (_rng.nextDouble() - 0.5) * 0.7;
        break;
      case _SwimPattern.rightToLeft:
        startX = _arenaSize.width + species.size * 0.7;
        vx = -species.speed * (0.9 + _rng.nextDouble() * 0.35);
        vy = (_rng.nextDouble() - 0.5) * 0.7;
        break;
      case _SwimPattern.topDiagonal:
        final goRight = _rng.nextBool();
        startX = goRight
            ? _rng.nextDouble() * (_arenaSize.width * 0.45)
            : _arenaSize.width * (0.55 + _rng.nextDouble() * 0.45);
        startY = 65;
        vx = (goRight ? 1 : -1) * species.speed * 0.85;
        vy = species.speed * (0.55 + _rng.nextDouble() * 0.45);
        break;
      case _SwimPattern.bottomDiagonal:
        final goRight = _rng.nextBool();
        startX = goRight
            ? _rng.nextDouble() * (_arenaSize.width * 0.45)
            : _arenaSize.width * (0.55 + _rng.nextDouble() * 0.45);
        startY = maxY;
        vx = (goRight ? 1 : -1) * species.speed * 0.85;
        vy = -species.speed * (0.55 + _rng.nextDouble() * 0.45);
        break;
      case _SwimPattern.zigzagChaos:
        final goRight = _rng.nextBool();
        startX =
            goRight ? -species.size * 0.6 : _arenaSize.width + species.size * 0.6;
        vx = (goRight ? 1 : -1) * species.speed * 1.05;
        vy = (_rng.nextBool() ? 1 : -1) * species.speed * 0.75;
        break;
    }

    _fishes.add(
      _ActiveFish(
        uid: "${DateTime.now().microsecondsSinceEpoch}_${_rng.nextInt(9999)}",
        species: species,
        x: startX,
        y: startY,
        vx: vx,
        vy: vy,
        pattern: pattern,
        waveOffset: _rng.nextDouble() * pi * 2,
        waveFreq: 0.05 + _rng.nextDouble() * 0.05,
        waveAmp: 0.6 + _rng.nextDouble() * 1.1,
      ),
    );
  }

  void _aimAndShoot(Offset target) {
    if (_arenaSize == Size.zero) return;
    _lastAimTarget = target;
    final cannonOrigin = Offset(_arenaSize.width / 2, _arenaSize.height - 46);
    final dx = target.dx - cannonOrigin.dx;
    final dy = target.dy - cannonOrigin.dy;
    double angle = atan2(dx, -dy);
    angle = angle.clamp(-1.35, 1.35);

    if (_localCoins < _currentBet) {
      setState(() => _autoFire = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Not enough Coins to fire!"),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    HapticFeedback.selectionClick();
    const double speed = 16.0;
    final vx = sin(angle) * speed;
    final vy = -cos(angle) * speed;

    setState(() {
      _cannonAngle = angle;
      _localCoins -= _currentBet;
      _pendingCoinDelta -= _currentBet;
      _projectiles.add(
        _Projectile(
          x: cannonOrigin.dx + sin(angle) * 34,
          y: cannonOrigin.dy - cos(angle) * 34,
          vx: vx,
          vy: vy,
          powerLevel: _cannonDamage,
          betCost: _currentBet,
        ),
      );
    });
  }

  void _updateGameTick() {
    if (!mounted || _arenaSize == Size.zero) return;
    _tickCount++;

    if (_fishes.length < 13 && _tickCount % 6 == 0) {
      _spawnFish();
    }

    if (_autoFire && _tickCount % 6 == 0) {
      Offset target;
      if (_fishes.isNotEmpty) {
        final topFish = _fishes.reduce(
            (a, b) => a.species.multiplier > b.species.multiplier ? a : b);
        target = Offset(topFish.x, topFish.y);
      } else {
        target = _lastAimTarget ??
            Offset(_arenaSize.width / 2, _arenaSize.height * 0.35);
      }
      _aimAndShoot(target);
    }

    final double minY = 68;
    final double maxY = max(165, _arenaSize.height - 155);

    setState(() {
      for (final fish in _fishes) {
        fish.x += fish.vx;
        fish.y += fish.vy +
            sin((_tickCount * fish.waveFreq) + fish.waveOffset) * fish.waveAmp;

        if (fish.y < minY) {
          fish.y = minY;
          fish.vy = fish.vy.abs();
        } else if (fish.y > maxY) {
          fish.y = maxY;
          fish.vy = -fish.vy.abs();
        }

        if (fish.pattern == _SwimPattern.zigzagChaos) {
          if (fish.turnCooldown > 0) {
            fish.turnCooldown--;
          } else if (_rng.nextInt(100) < 2 &&
              fish.x > 60 &&
              fish.x < _arenaSize.width - 60) {
            fish.vy = (_rng.nextDouble() - 0.5) * fish.species.speed * 1.8;
            if (_rng.nextInt(100) < 35) {
              fish.vx = -fish.vx;
            }
            fish.turnCooldown = 45;
          }
        }

        if (fish.hitFlashFrames > 0) fish.hitFlashFrames--;
      }

      _fishes.removeWhere((f) =>
          (f.vx > 0 && f.x > _arenaSize.width + f.species.size + 30) ||
          (f.vx < 0 && f.x < -f.species.size - 30));

      final List<_Projectile> usedProjectiles = [];
      final List<_ActiveFish> explodedFish = [];

      for (final p in _projectiles) {
        p.x += p.vx;
        p.y += p.vy;

        if (p.x < -20 ||
            p.x > _arenaSize.width + 20 ||
            p.y < -20 ||
            p.y > _arenaSize.height + 20) {
          usedProjectiles.add(p);
          continue;
        }

        for (final fish in _fishes) {
          if (explodedFish.contains(fish)) continue;
          final hitRadius = fish.species.size * 0.42;
          final dist = Offset(p.x - fish.x, p.y - fish.y).distance;
          if (dist <= hitRadius) {
            usedProjectiles.add(p);
            fish.hp -= p.powerLevel;
            fish.hitFlashFrames = 4;

            if (fish.hp <= 0) {
              explodedFish.add(fish);
              final int reward = p.betCost * fish.species.multiplier;
              _localCoins += reward;
              _sessionWon += reward;
              _pendingCoinDelta += reward;
              HapticFeedback.mediumImpact();
              _bursts.add(
                _BurstEffect(
                  x: fish.x,
                  y: fish.y,
                  reward: reward,
                  fishName: fish.species.name,
                ),
              );
            }
            break;
          }
        }
      }

      _projectiles.removeWhere((p) => usedProjectiles.contains(p));
      _fishes.removeWhere((f) => explodedFish.contains(f));

      for (final b in _bursts) {
        b.life--;
      }
      _bursts.removeWhere((b) => b.life <= 0);
    });
  }

  void _showRulesDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1F3A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          "All ${_speciesList.length} Sea Creatures (HP & Multiplier)",
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SizedBox(
          width: double.maxFinite,
          height: 360,
          child: ListView.separated(
            itemCount: _speciesList.length,
            separatorBuilder: (_, __) =>
                const Divider(color: Colors.white12, height: 10),
            itemBuilder: (_, i) {
              final s = _speciesList[i];
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      "${i + 1}. ${s.name}",
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  Text(
                    "HP: ${s.maxHp}  |  ${s.multiplier}x",
                    style: const TextStyle(
                      color: Color(0xFFFACC15),
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              "Close",
              style: TextStyle(
                  color: Color(0xFF1ED7B5), fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF03152E),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            _arenaSize = Size(constraints.maxWidth, constraints.maxHeight);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _aimAndShoot(d.localPosition),
              onPanUpdate: (d) => _aimAndShoot(d.localPosition),
              child: Stack(
                children: [
                  // 1. ጥልቅ ሰማያዊ የባህር ዳራ (Gradient Fallback)
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xFF0EA5E9),
                          Color(0xFF0369A1),
                          Color(0xFF082F49),
                          Color(0xFF03152E),
                        ],
                        stops: [0.0, 0.32, 0.72, 1.0],
                      ),
                    ),
                  ),

                  // 2. የሚንቀሳቀስ የባህር ውስጥ GIF ዳራ (assets/fish/ocean_bg.gif ካለ በቀጥታ ያጫውታል)
                  Positioned.fill(
                    child: Opacity(
                      opacity: 0.78,
                      child: Image.asset(
                        'assets/fish/ocean_bg.gif',
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ),

                  // 3. የፀሐይ ጨረሮች እና አረፋዎች
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _OceanBackdropPainter(_tickCount),
                    ),
                  ),

                  // 4. ዳራቸው ተቆርጦ አሳው ብቻ ነጥሎ የሚዋኝባቸው 33 አሳዎች
                  ..._fishes.map((fish) {
                    final hpRatio =
                        (fish.hp / fish.species.maxHp).clamp(0.0, 1.0);
                    final tiltAngle = (fish.vy / (fish.species.speed + 0.5))
                        .clamp(-0.35, 0.35);
                    final double swimPhase =
                        (_tickCount * 0.25) + fish.waveOffset;
                    final double swimWobble = sin(swimPhase) * 0.04;

                    final ui.Image? cutoutSprite =
                        _TransparentSpriteCache.getSprite(
                      fish.species.assetPath,
                      () {
                        if (mounted) setState(() {});
                      },
                    );

                    return Positioned(
                      left: fish.x - fish.species.size / 2,
                      top: fish.y - fish.species.size / 2,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (fish.hp < fish.species.maxHp)
                            Container(
                              width: fish.species.size * 0.65,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 3),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: hpRatio,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF22C55E),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          Transform.rotate(
                            angle: (fish.facingRight ? tiltAngle : -tiltAngle) +
                                swimWobble,
                            child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..scale(
                                    fish.facingRight ? 1.0 : -1.0, 1.0, 1.0),
                              child: ColorFiltered(
                                colorFilter: fish.hitFlashFrames > 0
                                    ? const ColorFilter.mode(
                                        Color(0x88FF3B30),
                                        BlendMode.srcATop,
                                      )
                                    : const ColorFilter.mode(
                                        Colors.transparent,
                                        BlendMode.dst,
                                      ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    // ዳራው የጠፋ እውነተኛ አሳ (Cutout Sprite)
                                    if (cutoutSprite != null)
                                      RawImage(
                                        image: cutoutSprite,
                                        width: fish.species.size,
                                        height: fish.species.size * 0.85,
                                        fit: BoxFit.contain,
                                      )
                                    else
                                      SizedBox(
                                        width: fish.species.size,
                                        height: fish.species.size * 0.65,
                                        child: CustomPaint(
                                          painter: _RealisticCreaturePainter(
                                            species: fish.species,
                                            swimPhase: swimPhase,
                                            facingRight: fish.facingRight,
                                          ),
                                        ),
                                      ),

                                    // የአሳው ዋጋ (2x .. 120x)
                                    Positioned(
                                      bottom: 0,
                                      child: Transform(
                                        alignment: Alignment.center,
                                        transform: Matrix4.identity()
                                          ..scale(
                                              fish.facingRight ? 1.0 : -1.0,
                                              1.0,
                                              1.0),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: Colors.black54,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            "${fish.species.multiplier}x",
                                            style: const TextStyle(
                                              color: Color(0xFFFACC15),
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),

                  // Glowing Projectiles
                  ..._projectiles.map((p) {
                    return Positioned(
                      left: p.x - 8,
                      top: p.y - 8,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: [Colors.white, Color(0xFF38BDF8)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF38BDF8).withOpacity(0.9),
                              blurRadius: 10,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  // Coin Burst Popups
                  ..._bursts.map((b) {
                    final progress = 1.0 - (b.life / 30.0);
                    return Positioned(
                      left: b.x - 60,
                      top: b.y - 26 - (progress * 38),
                      child: Opacity(
                        opacity: (1.0 - progress).clamp(0.0, 1.0),
                        child: Column(
                          children: [
                            Text(
                              "+${b.reward}",
                              style: const TextStyle(
                                color: Color(0xFFFACC15),
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                shadows: [
                                  Shadow(color: Colors.black, blurRadius: 6),
                                ],
                              ),
                            ),
                            Text(
                              b.fishName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                shadows: [
                                  Shadow(color: Colors.black, blurRadius: 4),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  // Top HUD Bar
                  Positioned(
                    top: 10,
                    left: 12,
                    right: 12,
                    child: Row(
                      children: [
                        InkWell(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.black45,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Icon(Icons.arrow_back_ios_new,
                                color: Colors.white, size: 18),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: const Color(0xFFFACC15), width: 1.2),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.monetization_on_rounded,
                                  color: Color(0xFFFACC15), size: 18),
                              const SizedBox(width: 6),
                              Text(
                                "$_localCoins",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black45,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Text(
                            "Won: +$_sessionWon",
                            style: const TextStyle(
                              color: Color(0xFF4ADE80),
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        const Spacer(),
                        InkWell(
                          onTap: _showRulesDialog,
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.black45,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Icon(Icons.info_outline_rounded,
                                color: Colors.white, size: 20),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Bottom Turret Cannon & Bet Controls
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 10,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _circleControlBtn(
                          icon: Icons.remove_rounded,
                          onTap: () {
                            setState(() {
                              _cannonLevelIdx = (_cannonLevelIdx - 1)
                                  .clamp(0, _cannonLevels.length - 1);
                            });
                          },
                        ),
                        const SizedBox(width: 14),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 90,
                              height: 82,
                              child: CustomPaint(
                                painter: _TurretCannonPainter(
                                  angle: _cannonAngle,
                                  level: _cannonDamage,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                    color: const Color(0xFFFACC15), width: 1.3),
                              ),
                              child: Text(
                                "$_currentBet Coins (PWR ${_cannonDamage}x)",
                                style: const TextStyle(
                                  color: Color(0xFFFACC15),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 14),
                        _circleControlBtn(
                          icon: Icons.add_rounded,
                          onTap: () {
                            setState(() {
                              _cannonLevelIdx = (_cannonLevelIdx + 1)
                                  .clamp(0, _cannonLevels.length - 1);
                            });
                          },
                        ),
                        const SizedBox(width: 14),
                        InkWell(
                          onTap: () => setState(() => _autoFire = !_autoFire),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: _autoFire
                                  ? const Color(0xFF1ED7B5)
                                  : Colors.black54,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _autoFire
                                    ? Colors.white
                                    : const Color(0xFF1ED7B5),
                              ),
                            ),
                            child: Text(
                              _autoFire ? "AUTO ON" : "AUTO",
                              style: TextStyle(
                                color: _autoFire ? Colors.black : Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _circleControlBtn({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: const Color(0xFF0F294A),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFFACC15), width: 1.5),
        ),
        child: Icon(icon, color: Colors.white, size: 22),
      ),
    );
  }
}

class _RealisticCreaturePainter extends CustomPainter {
  final _FishSpecies species;
  final double swimPhase;
  final bool facingRight;

  _RealisticCreaturePainter({
    required this.species,
    required this.swimPhase,
    required this.facingRight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double cx = w / 2;
    final double cy = h / 2;
    final double tailWag = sin(swimPhase) * (h * 0.25);

    canvas.save();
    canvas.translate(cx, cy);

    if (species.shape == _CreatureShape.jellyfish ||
        species.shape == _CreatureShape.octopus) {
      _drawOctopusOrJelly(canvas, w, h, tailWag);
    } else if (species.shape == _CreatureShape.turtle) {
      _drawTurtle(canvas, w, h, tailWag);
    } else if (species.shape == _CreatureShape.ray) {
      _drawStingray(canvas, w, h, tailWag);
    } else {
      _drawKoiOrShark(canvas, w, h, tailWag);
    }

    canvas.restore();
  }

  void _drawKoiOrShark(Canvas canvas, double w, double h, double tailWag) {
    final bool isKoi = species.shape == _CreatureShape.koi;
    final finPaint = Paint()
      ..color = isKoi
          ? Colors.white.withOpacity(0.9)
          : species.secondaryColor.withOpacity(0.85);

    final tailPath = Path()
      ..moveTo(-w * 0.30, 0)
      ..quadraticBezierTo(
          -w * 0.48, -h * 0.48 + tailWag, -w * 0.54, -h * 0.36 + tailWag)
      ..quadraticBezierTo(
          -w * 0.44, tailWag * 0.6, -w * 0.54, h * 0.36 + tailWag)
      ..quadraticBezierTo(-w * 0.48, h * 0.48 + tailWag, -w * 0.30, 0)
      ..close();
    canvas.drawPath(tailPath, finPaint);

    final bodyPath = Path()
      ..moveTo(w * 0.46, 0)
      ..quadraticBezierTo(w * 0.18, -h * 0.44, -w * 0.34, 0)
      ..quadraticBezierTo(w * 0.18, h * 0.44, w * 0.46, 0)
      ..close();
    canvas.drawPath(bodyPath, Paint()..color = species.fallbackColor);

    canvas.drawCircle(
        Offset(w * 0.30, -h * 0.14), h * 0.09, Paint()..color = Colors.white);
    canvas.drawCircle(
        Offset(w * 0.31, -h * 0.14), h * 0.05, Paint()..color = Colors.black);
  }

  void _drawTurtle(Canvas canvas, double w, double h, double tailWag) {
    final flipperPaint = Paint()..color = species.secondaryColor;
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * 0.12, -h * 0.36 + tailWag * 0.2),
            width: w * 0.22,
            height: h * 0.35),
        flipperPaint);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * 0.12, h * 0.36 - tailWag * 0.2),
            width: w * 0.22,
            height: h * 0.35),
        flipperPaint);
    canvas.drawCircle(Offset(w * 0.38, 0), h * 0.16, flipperPaint);
    canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: w * 0.62, height: h * 0.68),
        Paint()..color = species.fallbackColor);
  }

  void _drawStingray(Canvas canvas, double w, double h, double tailWag) {
    canvas.drawLine(
      Offset(-w * 0.25, 0),
      Offset(-w * 0.55, tailWag),
      Paint()
        ..color = species.secondaryColor
        ..strokeWidth = 2.5,
    );
    final rayPath = Path()
      ..moveTo(w * 0.42, 0)
      ..quadraticBezierTo(0, -h * 0.56, -w * 0.32, 0)
      ..quadraticBezierTo(0, h * 0.56, w * 0.42, 0)
      ..close();
    canvas.drawPath(rayPath, Paint()..color = species.fallbackColor);
  }

  void _drawOctopusOrJelly(Canvas canvas, double w, double h, double tailWag) {
    final tentaclePaint = Paint()
      ..color = species.secondaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;

    for (int i = -2; i <= 2; i++) {
      final path = Path()
        ..moveTo(-w * 0.08, i * h * 0.12)
        ..quadraticBezierTo(-w * 0.30, i * h * 0.16 + tailWag * 0.6,
            -w * 0.48, i * h * 0.18 - tailWag * 0.5);
      canvas.drawPath(path, tentaclePaint);
    }

    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(w * 0.12, 0), width: w * 0.52, height: h * 0.65),
      Paint()..color = species.fallbackColor,
    );
  }

  @override
  bool shouldRepaint(covariant _RealisticCreaturePainter oldDelegate) => true;
}

class _TurretCannonPainter extends CustomPainter {
  final double angle;
  final int level;

  _TurretCannonPainter({required this.angle, required this.level});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 10);

    canvas.drawCircle(
      center,
      24,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFACC15), Color(0xFFB45309)],
        ).createShader(Rect.fromCircle(center: center, radius: 24)),
    );
    canvas.drawCircle(
      center,
      24,
      Paint()
        ..color = Colors.white70
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    final barrel = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-10, -52, 20, 44),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      barrel,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF38BDF8), Color(0xFF0284C7), Color(0xFF38BDF8)],
        ).createShader(barrel.outerRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-12, -56, 24, 7),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFFFACC15),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TurretCannonPainter oldDelegate) => true;
}

class _OceanBackdropPainter extends CustomPainter {
  final int tick;
  _OceanBackdropPainter(this.tick);

  @override
  void paint(Canvas canvas, Size size) {
    final rayPaint = Paint()
      ..color = Colors.white.withOpacity(0.06)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < 5; i++) {
      final sway = sin(tick * 0.02 + i) * 14;
      final startX = size.width * (0.08 + i * 0.21) + sway;
      final path = Path()
        ..moveTo(startX, 0)
        ..lineTo(startX + 42, 0)
        ..lineTo(startX + 135, size.height * 0.8)
        ..lineTo(startX - 45, size.height * 0.8)
        ..close();
      canvas.drawPath(path, rayPaint);
    }

    final bubblePaint = Paint()
      ..color = Colors.white.withOpacity(0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    for (int i = 0; i < 18; i++) {
      final wobble = sin(tick * 0.05 + i) * 8;
      final bx = (((i * 67) % max(1, size.width.toInt())) + wobble).toDouble();
      final by = size.height - (((tick * 1.5) + i * 58) % size.height);
      canvas.drawCircle(Offset(bx, by), (i % 4 + 2.5).toDouble(), bubblePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _OceanBackdropPainter oldDelegate) =>
      oldDelegate.tick != tick;
}
