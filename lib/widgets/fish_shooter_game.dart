import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// በድምጽ ሩም ውስጥ (ከታች ግማሽ ስክሪን ሆኖ) የሚከፈት 3D Fish Shooter ጌም
/// አጠቃቀም በVoice Room ውስጥ:
/// FishShooterBottomSheet.show(context);
class FishShooterBottomSheet {
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black26, // የላይኛው የሩም መቀመጫዎች በግልጽ እንዲታዩ
      builder: (_) => const _HalfScreenFishShooterModal(),
    );
  }
}

class _HalfScreenFishShooterModal extends StatelessWidget {
  const _HalfScreenFishShooterModal();

  @override
  Widget build(BuildContext context) {
    final double sheetHeight = MediaQuery.of(context).size.height * 0.56;
    return Container(
      height: sheetHeight,
      decoration: const BoxDecoration(
        color: Color(0xFF042240),
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(
          top: BorderSide(color: Color(0xFFFACC15), width: 2.0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black87,
            blurRadius: 18,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: const FishShooterGamePage(isEmbeddedInRoom: true),
      ),
    );
  }
}

class FishShooterGamePage extends StatefulWidget {
  final bool isEmbeddedInRoom;
  const FishShooterGamePage({super.key, this.isEmbeddedInRoom = false});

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
  final bool hasBubbleShield;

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
    this.hasBubbleShield = false,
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

/// የJPG ምስሎችን ዳራ (Background) አጥፍቶ አሳውን ብቻ ነጥሎ የሚያወጣ Cache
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
        targetWidth: 200,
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

      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final int idx = (y * w + x) * 4;
          final int r = pixels[idx];
          final int g = pixels[idx + 1];
          final int b = pixels[idx + 2];

          final double distCorner = sqrt(
            pow(r - bgR, 2) + pow(g - bgG, 2) + pow(b - bgB, 2),
          );

          final double edgeFactor =
              (x < 8 || x > w - 9 || y < 8 || y > h - 9) ? 1.35 : 1.0;

          if (distCorner < 58 * edgeFactor) {
            pixels[idx + 3] = 0;
          } else if (distCorner < 82 * edgeFactor) {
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

  static const List<_FishSpecies> _speciesList = [
    // Tier 1 (A.jpg - G.jpg)
    _FishSpecies(id: 'A', name: 'Coral Reef Star', assetPath: 'assets/fish/A.jpg', maxHp: 2, multiplier: 2, size: 54, speed: 1.6, fallbackColor: Color(0xFF38BDF8), secondaryColor: Color(0xFF1D4ED8), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'B', name: 'Pearl Conch Shell', assetPath: 'assets/fish/B.jpg', maxHp: 3, multiplier: 3, size: 56, speed: 1.4, fallbackColor: Color(0xFFF472B6), secondaryColor: Color(0xFFBE185D), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'C', name: 'Baby Reef Guppy', assetPath: 'assets/fish/C.jpg', maxHp: 3, multiplier: 3, size: 60, speed: 2.3, fallbackColor: Color(0xFF38BDF8), secondaryColor: Color(0xFF0284C7), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'D', name: 'Azure Minnow', assetPath: 'assets/fish/D.jpg', maxHp: 4, multiplier: 4, size: 62, speed: 2.2, fallbackColor: Color(0xFF2563EB), secondaryColor: Color(0xFF93C5FD), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'E', name: 'Blue Tang', assetPath: 'assets/fish/E.jpg', maxHp: 4, multiplier: 4, size: 64, speed: 2.1, fallbackColor: Color(0xFF0284C7), secondaryColor: Color(0xFFFACC15), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'F', name: 'Crystal Jellyfish', assetPath: 'assets/fish/F.jpg', maxHp: 5, multiplier: 5, size: 66, speed: 1.6, fallbackColor: Color(0xFF60A5FA), secondaryColor: Color(0xFFDBEAFE), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'G', name: 'Sunburst Goldfish', assetPath: 'assets/fish/G.jpg', maxHp: 6, multiplier: 6, size: 70, speed: 1.9, fallbackColor: Color(0xFFEA580C), secondaryColor: Color(0xFFFDE047), shape: _CreatureShape.koi),

    // Tier 2 (H.jpg - O.jpg)
    _FishSpecies(id: 'H', name: 'Electric Cichlid', assetPath: 'assets/fish/H.jpg', maxHp: 7, multiplier: 7, size: 72, speed: 2.0, fallbackColor: Color(0xFF1E40AF), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'I', name: 'Silver Carp', assetPath: 'assets/fish/I.jpg', maxHp: 8, multiplier: 8, size: 74, speed: 1.8, fallbackColor: Color(0xFFE2E8F0), secondaryColor: Color(0xFF64748B), shape: _CreatureShape.koi),
    _FishSpecies(id: 'J', name: 'Crimson Crown Betta', assetPath: 'assets/fish/J.jpg', maxHp: 8, multiplier: 9, size: 76, speed: 1.7, fallbackColor: Color(0xFFDC2626), secondaryColor: Color(0xFFFCA5A5), shape: _CreatureShape.koi),
    _FishSpecies(id: 'K', name: 'Sakura Pink Betta', assetPath: 'assets/fish/K.jpg', maxHp: 9, multiplier: 10, size: 78, speed: 1.7, fallbackColor: Color(0xFFEC4899), secondaryColor: Color(0xFFFBCFE8), shape: _CreatureShape.koi),
    _FishSpecies(id: 'L', name: 'Violet Silk Betta', assetPath: 'assets/fish/L.jpg', maxHp: 9, multiplier: 10, size: 80, speed: 1.75, fallbackColor: Color(0xFF9333EA), secondaryColor: Color(0xFFD8B4FE), shape: _CreatureShape.koi),
    _FishSpecies(id: 'M', name: 'Rainbow Coral Fish', assetPath: 'assets/fish/M.jpg', maxHp: 10, multiplier: 12, size: 80, speed: 1.85, fallbackColor: Color(0xFFF59E0B), secondaryColor: Color(0xFFEC4899), shape: _CreatureShape.reefFish),
    _FishSpecies(id: 'N', name: 'Prism Fin Betta', assetPath: 'assets/fish/N.jpg', maxHp: 12, multiplier: 14, size: 84, speed: 1.65, fallbackColor: Color(0xFF10B981), secondaryColor: Color(0xFFA7F3D0), shape: _CreatureShape.koi),
    _FishSpecies(id: 'O', name: 'Galaxy Neon Betta', assetPath: 'assets/fish/O.jpg', maxHp: 14, multiplier: 16, size: 86, speed: 1.6, fallbackColor: Color(0xFF6366F1), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.koi),

    // Tier 3 (P.jpg - W.jpg)
    _FishSpecies(id: 'P', name: 'Twin Flame Betta', assetPath: 'assets/fish/P.jpg', maxHp: 15, multiplier: 18, size: 88, speed: 1.55, fallbackColor: Color(0xFFE11D48), secondaryColor: Color(0xFFFACC15), shape: _CreatureShape.koi),
    _FishSpecies(id: 'Q', name: 'Pearl Coral Betta', assetPath: 'assets/fish/Q.jpg', maxHp: 15, multiplier: 18, size: 88, speed: 1.5, fallbackColor: Color(0xFFF8FAFC), secondaryColor: Color(0xFFFB7185), shape: _CreatureShape.koi),
    _FishSpecies(id: 'S', name: 'Cyan Glow Jellyfish', assetPath: 'assets/fish/S.jpg', maxHp: 16, multiplier: 20, size: 90, speed: 1.4, fallbackColor: Color(0xFF06B6D4), secondaryColor: Color(0xFFCFFAFE), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'T', name: 'Aurora Jellyfish', assetPath: 'assets/fish/T.jpg', maxHp: 17, multiplier: 22, size: 92, speed: 1.35, fallbackColor: Color(0xFFA855F7), secondaryColor: Color(0xFFF472B6), shape: _CreatureShape.jellyfish),
    _FishSpecies(id: 'U', name: 'Imperial Golden Koi', assetPath: 'assets/fish/U.jpg', maxHp: 18, multiplier: 25, size: 98, speed: 1.5, fallbackColor: Color(0xFFF59E0B), secondaryColor: Color(0xFFFFFFFF), shape: _CreatureShape.koi, hasBubbleShield: true),
    _FishSpecies(id: 'V', name: 'Lotus Tricolor Koi', assetPath: 'assets/fish/V.jpg', maxHp: 20, multiplier: 28, size: 102, speed: 1.5, fallbackColor: Color(0xFFFAFAFA), secondaryColor: Color(0xFFFF3D00), shape: _CreatureShape.koi, hasBubbleShield: true),
    _FishSpecies(id: 'W', name: 'Ruby Reef Octopus', assetPath: 'assets/fish/W.jpg', maxHp: 21, multiplier: 30, size: 96, speed: 1.45, fallbackColor: Color(0xFFF43F5E), secondaryColor: Color(0xFFFDA4AF), shape: _CreatureShape.octopus),

    // Tier 4 (X.jpg - Ad.jpg)
    _FishSpecies(id: 'X', name: 'Amethyst Manta Ray', assetPath: 'assets/fish/X.jpg', maxHp: 22, multiplier: 32, size: 98, speed: 1.55, fallbackColor: Color(0xFF8B5CF6), secondaryColor: Color(0xFFDDD6FE), shape: _CreatureShape.ray),
    _FishSpecies(id: 'Y', name: 'Emerald Spot Stingray', assetPath: 'assets/fish/Y.jpg', maxHp: 24, multiplier: 35, size: 100, speed: 1.5, fallbackColor: Color(0xFF0D9488), secondaryColor: Color(0xFF5EEAD4), shape: _CreatureShape.ray),
    _FishSpecies(id: 'Z', name: 'Starlight Eagle Ray', assetPath: 'assets/fish/Z.jpg', maxHp: 25, multiplier: 38, size: 104, speed: 1.6, fallbackColor: Color(0xFF1D4ED8), secondaryColor: Color(0xFFBAE6FD), shape: _CreatureShape.ray),
    _FishSpecies(id: 'AB', name: 'Golden Sea Turtle', assetPath: 'assets/fish/AB.jpg', maxHp: 26, multiplier: 40, size: 104, speed: 1.3, fallbackColor: Color(0xFF16A34A), secondaryColor: Color(0xFF86EFAC), shape: _CreatureShape.turtle, hasBubbleShield: true),
    _FishSpecies(id: 'Ac', name: 'Sapphire Sea Turtle', assetPath: 'assets/fish/Ac.jpg', maxHp: 28, multiplier: 45, size: 106, speed: 1.3, fallbackColor: Color(0xFF0369A1), secondaryColor: Color(0xFF7DD3FC), shape: _CreatureShape.turtle),
    _FishSpecies(id: 'Ad', name: 'Azure Dolphin', assetPath: 'assets/fish/Ad.jpg', maxHp: 30, multiplier: 50, size: 112, speed: 1.9, fallbackColor: Color(0xFF2563EB), secondaryColor: Color(0xFFE0F2FE), shape: _CreatureShape.dolphin),

    // Tier 5 Mega Bosses (Ae.jpg - Am.jpg)
    _FishSpecies(id: 'Ae', name: 'Coral Tentacle Octopus', assetPath: 'assets/fish/Ae.jpg', maxHp: 34, multiplier: 60, size: 114, speed: 1.25, fallbackColor: Color(0xFFEA580C), secondaryColor: Color(0xFFFED7AA), shape: _CreatureShape.octopus, hasBubbleShield: true),
    _FishSpecies(id: 'Af', name: 'Abyssal Cosmic Octopus', assetPath: 'assets/fish/Af.jpg', maxHp: 38, multiplier: 70, size: 116, speed: 1.15, fallbackColor: Color(0xFF6D28D9), secondaryColor: Color(0xFF38BDF8), shape: _CreatureShape.octopus, hasBubbleShield: true),
    _FishSpecies(id: 'Ag', name: 'Colossal Golden Kraken', assetPath: 'assets/fish/Ag.jpg', maxHp: 42, multiplier: 80, size: 120, speed: 1.1, fallbackColor: Color(0xFFD97706), secondaryColor: Color(0xFFFEF08A), shape: _CreatureShape.octopus, hasBubbleShield: true),
    _FishSpecies(id: 'Ah', name: 'Great Blue Shark', assetPath: 'assets/fish/Ah.jpg', maxHp: 48, multiplier: 95, size: 126, speed: 1.35, fallbackColor: Color(0xFF1E3A8A), secondaryColor: Color(0xFFE2E8F0), shape: _CreatureShape.shark, hasBubbleShield: true),
    _FishSpecies(id: 'Am', name: 'Titan Whale Shark', assetPath: 'assets/fish/Am.jpg', maxHp: 55, multiplier: 120, size: 136, speed: 1.0, fallbackColor: Color(0xFF0F766E), secondaryColor: Color(0xFFCCFBF1), shape: _CreatureShape.shark, hasBubbleShield: true),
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
  String _playerName = "Player";
  bool _aimLock = false; // ዒላማ መቆለፊያ (Aim)
  bool _fastFire = false; // ፈጣን ተኩስ (Fast 2x)
  bool _autoFire = false; // ራስ-ሰር ተኩስ (Auto)
  String? _lockedFishUid;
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
        final name = data['name'] ?? data['username'] ?? _user?.displayName ?? 'Player';
        setState(() {
          _localCoins = (raw is num) ? raw.toInt() : 5000;
          _playerName = name.toString();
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
    if (_arenaSize == Size.zero || _fishes.length >= 20) return;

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

    final double minY = 52;
    final double maxY = max(110, _arenaSize.height - 96);
    double startX = 0;
    double startY = minY + _rng.nextDouble() * (maxY - minY);
    double vx = species.speed;
    double vy = 0;

    switch (pattern) {
      case _SwimPattern.leftToRight:
        startX = -species.size * 0.7;
        vx = species.speed * (0.9 + _rng.nextDouble() * 0.35);
        vy = (_rng.nextDouble() - 0.5) * 0.6;
        break;
      case _SwimPattern.rightToLeft:
        startX = _arenaSize.width + species.size * 0.7;
        vx = -species.speed * (0.9 + _rng.nextDouble() * 0.35);
        vy = (_rng.nextDouble() - 0.5) * 0.6;
        break;
      case _SwimPattern.topDiagonal:
        final goRight = _rng.nextBool();
        startX = goRight
            ? _rng.nextDouble() * (_arenaSize.width * 0.45)
            : _arenaSize.width * (0.55 + _rng.nextDouble() * 0.45);
        startY = 48;
        vx = (goRight ? 1 : -1) * species.speed * 0.85;
        vy = species.speed * (0.50 + _rng.nextDouble() * 0.40);
        break;
      case _SwimPattern.bottomDiagonal:
        final goRight = _rng.nextBool();
        startX = goRight
            ? _rng.nextDouble() * (_arenaSize.width * 0.45)
            : _arenaSize.width * (0.55 + _rng.nextDouble() * 0.45);
        startY = maxY;
        vx = (goRight ? 1 : -1) * species.speed * 0.85;
        vy = -species.speed * (0.50 + _rng.nextDouble() * 0.40);
        break;
      case _SwimPattern.zigzagChaos:
        final goRight = _rng.nextBool();
        startX =
            goRight ? -species.size * 0.6 : _arenaSize.width + species.size * 0.6;
        vx = (goRight ? 1 : -1) * species.speed * 1.05;
        vy = (_rng.nextBool() ? 1 : -1) * species.speed * 0.7;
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
        waveAmp: 0.5 + _rng.nextDouble() * 0.9,
      ),
    );
  }

  _ActiveFish? _getLockedOrHighestFish() {
    if (_fishes.isEmpty) return null;
    if (_lockedFishUid != null) {
      for (final f in _fishes) {
        if (f.uid == _lockedFishUid &&
            f.x > 15 &&
            f.x < _arenaSize.width - 15) {
          return f;
        }
      }
    }
    final visible = _fishes
        .where((f) => f.x > 20 && f.x < _arenaSize.width - 20)
        .toList();
    if (visible.isEmpty) return _fishes.first;
    final best = visible.reduce(
        (a, b) => a.species.multiplier > b.species.multiplier ? a : b);
    _lockedFishUid = best.uid;
    return best;
  }

  void _aimAndShoot(Offset target) {
    if (_arenaSize == Size.zero) return;
    _lastAimTarget = target;
    final cannonOrigin = Offset(_arenaSize.width / 2, _arenaSize.height - 34);
    final dx = target.dx - cannonOrigin.dx;
    final dy = target.dy - cannonOrigin.dy;
    double angle = atan2(dx, -dy);
    angle = angle.clamp(-1.35, 1.35);

    if (_localCoins < _currentBet) {
      setState(() {
        _autoFire = false;
        _aimLock = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Not enough Coins to fire!"),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    HapticFeedback.selectionClick();
    final double speed = _fastFire ? 22.0 : 16.0;
    final vx = sin(angle) * speed;
    final vy = -cos(angle) * speed;

    setState(() {
      _cannonAngle = angle;
      _localCoins -= _currentBet;
      _pendingCoinDelta -= _currentBet;
      _projectiles.add(
        _Projectile(
          x: cannonOrigin.dx + sin(angle) * 28,
          y: cannonOrigin.dy - cos(angle) * 28,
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

    if (_fishes.length < 12 && _tickCount % 6 == 0) {
      _spawnFish();
    }

    // የመተኮስ ፍጥነት (Fast ሲበራ በእጥፍ ፍጥነት ይተኩሳል)
    final int fireInterval = _fastFire ? 3 : 6;
    if ((_autoFire || _aimLock) && _tickCount % fireInterval == 0) {
      if (_aimLock) {
        final targetFish = _getLockedOrHighestFish();
        if (targetFish != null) {
          _aimAndShoot(Offset(targetFish.x, targetFish.y));
        }
      } else if (_autoFire) {
        final targetFish = _getLockedOrHighestFish();
        final target = targetFish != null
            ? Offset(targetFish.x, targetFish.y)
            : (_lastAimTarget ??
                Offset(_arenaSize.width / 2, _arenaSize.height * 0.35));
        _aimAndShoot(target);
      }
    }

    final double minY = 50;
    final double maxY = max(110, _arenaSize.height - 94);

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
              fish.x > 50 &&
              fish.x < _arenaSize.width - 50) {
            fish.vy = (_rng.nextDouble() - 0.5) * fish.species.speed * 1.6;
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
          "Sea Creatures (${_speciesList.length} Species)",
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SizedBox(
          width: double.maxFinite,
          height: 320,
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
    final _ActiveFish? lockedTarget =
        _aimLock ? _getLockedOrHighestFish() : null;

    return Scaffold(
      backgroundColor: const Color(0xFF042240),
      body: LayoutBuilder(
        builder: (context, constraints) {
          _arenaSize = Size(constraints.maxWidth, constraints.maxHeight);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) {
              // ተጠቃሚው አንድን አሳ በቀጥታ ከነካው እና Aim በርቶ ከሆነ ያንን አሳ ይቆልፋል
              if (_aimLock) {
                for (final f in _fishes) {
                  if ((Offset(f.x, f.y) - d.localPosition).distance <
                      f.species.size * 0.6) {
                    setState(() => _lockedFishUid = f.uid);
                    break;
                  }
                }
              }
              _aimAndShoot(d.localPosition);
            },
            onPanUpdate: (d) => _aimAndShoot(d.localPosition),
            child: Stack(
              children: [
                // 1. ወርቃማ የሚያብረቀርቅ የባህር ወለል ዳራ (Caustic Sunlit Seabed)
                Positioned.fill(
                  child: CustomPaint(
                    painter: _CausticSeabedPainter(_tickCount),
                  ),
                ),

                // 2. የሚንቀሳቀስ የባህር ውስጥ GIF ዳራ (assets/fish/ocean_bg.gif ካለ)
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.45,
                    child: Image.asset(
                      'assets/fish/ocean_bg.gif',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),

                // 3. ዳራቸው ተቆርጦ አሳው ብቻ ነጥሎ የሚዋኝባቸው 33 አሳዎች
                ..._fishes.map((fish) {
                  final hpRatio =
                      (fish.hp / fish.species.maxHp).clamp(0.0, 1.0);
                  final tiltAngle = (fish.vy / (fish.species.speed + 0.5))
                      .clamp(-0.35, 0.35);
                  final double swimPhase =
                      (_tickCount * 0.25) + fish.waveOffset;
                  final double swimWobble = sin(swimPhase) * 0.04;
                  final bool isLocked =
                      lockedTarget != null && lockedTarget.uid == fish.uid;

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
                            height: 3.5,
                            margin: const EdgeInsets.only(bottom: 2),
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
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            // ለልዩ Boss አሳዎች የሚያበራ የውሃ አረፋ (Glowing Bubble Shield)
                            if (fish.species.hasBubbleShield)
                              Container(
                                width: fish.species.size * 0.96,
                                height: fish.species.size * 0.96,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      Colors.transparent,
                                      const Color(0xFF38BDF8)
                                          .withOpacity(0.28),
                                      Colors.white.withOpacity(0.55),
                                    ],
                                    stops: const [0.65, 0.9, 1.0],
                                  ),
                                  border: Border.all(
                                    color: Colors.cyanAccent.withOpacity(0.65),
                                    width: 1.5,
                                  ),
                                ),
                              ),

                            // የአሳው ምስል
                            Transform.rotate(
                              angle:
                                  (fish.facingRight ? tiltAngle : -tiltAngle) +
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
                                  child: cutoutSprite != null
                                      ? RawImage(
                                          image: cutoutSprite,
                                          width: fish.species.size,
                                          height: fish.species.size * 0.85,
                                          fit: BoxFit.contain,
                                        )
                                      : SizedBox(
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
                                ),
                              ),
                            ),

                            // Aim ሲበራ የሚታይ ቀይ የዒላማ መቆለፊያ ምልክት (Target Reticle)
                            if (isLocked)
                              Container(
                                width: fish.species.size * 0.72,
                                height: fish.species.size * 0.72,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: const Color(0xFFFF1744),
                                      width: 2.2),
                                ),
                                child: const Center(
                                  child: Icon(Icons.gps_fixed,
                                      color: Color(0xFFFF1744), size: 22),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),

                // 4. የተተኮሱ ጥይቶች (Glowing Laser/Energy Orbs)
                ..._projectiles.map((p) {
                  return Positioned(
                    left: p.x - 7,
                    top: p.y - 7,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: [Colors.white, Color(0xFFE040FB)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFE040FB).withOpacity(0.95),
                            blurRadius: 10,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                    ),
                  );
                }),

                // 5. Coin Burst Popups
                ..._bursts.map((b) {
                  final progress = 1.0 - (b.life / 30.0);
                  return Positioned(
                    left: b.x - 50,
                    top: b.y - 22 - (progress * 32),
                    child: Opacity(
                      opacity: (1.0 - progress).clamp(0.0, 1.0),
                      child: Text(
                        "+${b.reward}",
                        style: const TextStyle(
                          color: Color(0xFFFACC15),
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          shadows: [
                            Shadow(color: Colors.black, blurRadius: 6),
                          ],
                        ),
                      ),
                    ),
                  );
                }),

                // 6. የላይኛው አነስተኛ ባር (Rules ?፣ መዝጊያ X)
                Positioned(
                  top: 8,
                  left: 10,
                  right: 10,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          _topMiniBtn(Icons.menu_rounded, _showRulesDialog),
                          const SizedBox(width: 6),
                          _topMiniBtn(
                              Icons.help_outline_rounded, _showRulesDialog),
                        ],
                      ),
                      // የሩም መጎተቻ መስመር (Drag Handle)
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white38,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      _topMiniBtn(
                          Icons.close_rounded, () => Navigator.pop(context)),
                    ],
                  ),
                ),

                // 7. የታችኛው ባር፦ [Player & Coins] | [- Cannon +] | [Aim | Fast | Auto]
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 6,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // በግራ በኩል የተጫዋቹ ስም እና የሳንቲም ባላንስ (ልክ እንደ ቪዲዮው)
                      Expanded(
                        flex: 3,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.62),
                            borderRadius: BorderRadius.circular(14),
                            border:
                                Border.all(color: Colors.white24, width: 1),
                          ),
                          child: Row(
                            children: [
                              const CircleAvatar(
                                radius: 13,
                                backgroundColor: Color(0xFF0284C7),
                                child: Icon(Icons.person,
                                    color: Colors.white, size: 16),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _playerName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        const Icon(Icons.monetization_on,
                                            color: Color(0xFFFACC15),
                                            size: 13),
                                        const SizedBox(width: 3),
                                        Flexible(
                                          child: Text(
                                            "$_localCoins",
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Color(0xFFFACC15),
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(width: 4),

                      // መሃል ላይ ያለው 3D ወርቃማ/ሐምራዊ መድፍ (- 10 +)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 74,
                            height: 62,
                            child: CustomPaint(
                              painter: _Royal3DCannonPainter(
                                angle: _cannonAngle,
                                level: _cannonDamage,
                              ),
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _miniStepBtn(Icons.remove, () {
                                setState(() {
                                  _cannonLevelIdx = (_cannonLevelIdx - 1)
                                      .clamp(0, _cannonLevels.length - 1);
                                });
                              }),
                              Container(
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: const Color(0xFFFACC15), width: 1),
                                ),
                                child: Text(
                                  "$_currentBet",
                                  style: const TextStyle(
                                    color: Color(0xFFFACC15),
                                    fontWeight: FontWeight.w900,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                              _miniStepBtn(Icons.add, () {
                                setState(() {
                                  _cannonLevelIdx = (_cannonLevelIdx + 1)
                                      .clamp(0, _cannonLevels.length - 1);
                                });
                              }),
                            ],
                          ),
                        ],
                      ),

                      const SizedBox(width: 4),

                      // በቀኝ በኩል ያሉት 3 ቁልፎች: Aim | Fast | Auto
                      Expanded(
                        flex: 3,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            _actionCircleToggle(
                              icon: Icons.gps_fixed_rounded,
                              label: "Aim",
                              active: _aimLock,
                              activeColor: const Color(0xFFFF1744),
                              onTap: () => setState(() => _aimLock = !_aimLock),
                            ),
                            const SizedBox(width: 5),
                            _actionCircleToggle(
                              icon: Icons.bolt_rounded,
                              label: "Fast",
                              active: _fastFire,
                              activeColor: const Color(0xFFFF9100),
                              onTap: () =>
                                  setState(() => _fastFire = !_fastFire),
                            ),
                            const SizedBox(width: 5),
                            _actionCircleToggle(
                              icon: Icons.autorenew_rounded,
                              label: "Auto",
                              active: _autoFire,
                              activeColor: const Color(0xFF00E676),
                              onTap: () =>
                                  setState(() => _autoFire = !_autoFire),
                            ),
                          ],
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
    );
  }

  Widget _topMiniBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Colors.black45,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white24),
        ),
        child: Icon(icon, color: Colors.white, size: 16),
      ),
    );
  }

  Widget _miniStepBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: const Color(0xFF1E3A8A),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFFFACC15), width: 1.2),
        ),
        child: Icon(icon, color: Colors.white, size: 14),
      ),
    );
  }

  Widget _actionCircleToggle({
    required IconData icon,
    required String label,
    required bool active,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? activeColor : Colors.black.withOpacity(0.65),
              border: Border.all(
                color: active ? Colors.white : Colors.white54,
                width: 1.5,
              ),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: activeColor.withOpacity(0.75),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            child: Icon(icon, color: Colors.white, size: 17),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: active ? activeColor : Colors.white,
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
              shadows: const [Shadow(color: Colors.black, blurRadius: 3)],
            ),
          ),
        ],
      ),
    );
  }
}

/// በቪዲዮው ላይ ያለው አይነት የሚያብረቀርቅ ወርቃማ የባህር ወለል ዳራ (Sunlit Caustic Seabed)
class _CausticSeabedPainter extends CustomPainter {
  final int tick;
  _CausticSeabedPainter(this.tick);

  @override
  void paint(Canvas canvas, Size size) {
    // 1. ቱርኩይዝ እና ወርቃማ-አረንጓዴ የባህር ወለል ቀለም
    final bgPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -0.1),
        radius: 1.15,
        colors: [
          Color(0xFF0EA5E9),
          Color(0xFF0369A1),
          Color(0xFF0C4A6E),
          Color(0xFF06283D),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    // 2. በውሃው ወለል ላይ የሚያብረቀርቁ ወርቃማ የፀሐይ መረቦች (Golden Water Caustics)
    final causticPaint = Paint()
      ..color = const Color(0xFFFDE047).withOpacity(0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;

    for (int i = 0; i < 7; i++) {
      final double shiftX = sin(tick * 0.03 + i) * 18;
      final double shiftY = cos(tick * 0.025 + i) * 12;
      final Rect oval = Rect.fromCenter(
        center: Offset(
          size.width * (0.15 + (i % 3) * 0.35) + shiftX,
          size.height * (0.25 + (i ~/ 3) * 0.30) + shiftY,
        ),
        width: 110 + (i % 3) * 35,
        height: 65 + (i % 2) * 25,
      );
      canvas.drawOval(oval, causticPaint);
    }

    // 3. ዳር እና ዳር ላይ ያሉ የባህር ሳሮች እና ዓለቶች (Seaweed & Reef Rocks)
    final rockPaint = Paint()..color = const Color(0xFF041E30).withOpacity(0.75);
    canvas.drawCircle(Offset(12, size.height * 0.45), 32, rockPaint);
    canvas.drawCircle(Offset(size.width - 10, size.height * 0.42), 36, rockPaint);

    final kelpPaint = Paint()
      ..color = const Color(0xFF10B981).withOpacity(0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < 4; i++) {
      final sway = sin(tick * 0.06 + i) * 8;
      final baseX = (i < 2) ? 14.0 + i * 12 : size.width - 14.0 - (i - 2) * 12;
      final baseY = size.height * 0.55;
      final path = Path()
        ..moveTo(baseX, baseY)
        ..quadraticBezierTo(baseX + sway, baseY - 25, baseX - sway, baseY - 52);
      canvas.drawPath(path, kelpPaint);
    }

    // 4. የሚወጡ አረፋዎች
    final bubblePaint = Paint()
      ..color = Colors.white.withOpacity(0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (int i = 0; i < 14; i++) {
      final wobble = sin(tick * 0.05 + i) * 6;
      final bx = (((i * 67) % max(1, size.width.toInt())) + wobble).toDouble();
      final by = size.height - (((tick * 1.4) + i * 48) % size.height);
      canvas.drawCircle(Offset(bx, by), (i % 3 + 2.0).toDouble(), bubblePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CausticSeabedPainter oldDelegate) =>
      oldDelegate.tick != tick;
}

/// ባለ 3D ወርቃማ እና ሐምራዊ መድፍ (Royal 3D Turret Cannon)
class _Royal3DCannonPainter extends CustomPainter {
  final double angle;
  final int level;

  _Royal3DCannonPainter({required this.angle, required this.level});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 8);

    // ወርቃማ የመድፍ መቀመጫ (Golden Base)
    canvas.drawCircle(
      center,
      20,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFFDE047), Color(0xFFD97706), Color(0xFF78350F)],
        ).createShader(Rect.fromCircle(center: center, radius: 20)),
    );
    canvas.drawCircle(
      center,
      20,
      Paint()
        ..color = Colors.white70
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // የሚሽከረከር ሐምራዊ እና ወርቃማ አፈሙዝ
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    final barrel = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-9, -44, 18, 36),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      barrel,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFD946EF), Color(0xFF7E22CE), Color(0xFFD946EF)],
        ).createShader(barrel.outerRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-11, -48, 22, 6),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFFFACC15),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _Royal3DCannonPainter oldDelegate) => true;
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
