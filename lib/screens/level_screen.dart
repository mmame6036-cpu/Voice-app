import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class LevelThresholdHelper {
  // Wealth Level cumulative coin thresholds: Lv.1 to Lv.99
  // Matches Hala progression (e.g., 2,287,851 -> Lv.18, next Lv.19 at 5,000,000)
  static const List<int> wealthThresholds = [
    0,             // Lv.1
    5000,          // Lv.2
    15000,         // Lv.3
    30000,         // Lv.4
    50000,         // Lv.5
    80000,         // Lv.6
    120000,        // Lv.7
    170000,        // Lv.8
    230000,        // Lv.9
    300000,        // Lv.10
    400000,        // Lv.11
    520000,        // Lv.12
    660000,        // Lv.13
    820000,        // Lv.14
    1000000,       // Lv.15
    1300000,       // Lv.16
    1650000,       // Lv.17
    2000000,       // Lv.18
    5000000,       // Lv.19
    8000000,       // Lv.20
    12000000,      // Lv.21
    17000000,      // Lv.22
    23000000,      // Lv.23
    30000000,      // Lv.24
    40000000,      // Lv.25
    52000000,      // Lv.26
    66000000,      // Lv.27
    82000000,      // Lv.28
    100000000,     // Lv.29
    125000000,     // Lv.30
    160000000,     // Lv.31
    200000000,     // Lv.32
    250000000,     // Lv.33
    310000000,     // Lv.34
    380000000,     // Lv.35
    460000000,     // Lv.36
    550000000,     // Lv.37
    650000000,     // Lv.38
    770000000,     // Lv.39
    900000000,     // Lv.40
    1050000000,    // Lv.41
    1250000000,    // Lv.42
    1500000000,    // Lv.43
    1800000000,    // Lv.44
    2150000000,    // Lv.45
    2550000000,    // Lv.46
    3000000000,    // Lv.47
    3600000000,    // Lv.48
    4300000000,    // Lv.49
    5000000000,    // Lv.50
    5800000000,    // Lv.51
    6700000000,    // Lv.52
    7700000000,    // Lv.53
    8800000000,    // Lv.54
    10000000000,   // Lv.55
    11300000000,   // Lv.56
    12700000000,   // Lv.57
    14200000000,   // Lv.58
    15800000000,   // Lv.59
    17500000000,   // Lv.60
    19400000000,   // Lv.61
    21500000000,   // Lv.62
    23800000000,   // Lv.63
    26300000000,   // Lv.64
    29000000000,   // Lv.65
    32000000000,   // Lv.66
    35300000000,   // Lv.67
    38900000000,   // Lv.68
    42800000000,   // Lv.69
    47000000000,   // Lv.70
    51600000000,   // Lv.71
    56600000000,   // Lv.72
    62000000000,   // Lv.73
    67800000000,   // Lv.74
    74000000000,   // Lv.75
    80700000000,   // Lv.76
    87900000000,   // Lv.77
    95600000000,   // Lv.78
    103800000000,  // Lv.79
    112500000000,  // Lv.80
    122000000000,  // Lv.81
    132500000000,  // Lv.82
    144000000000,  // Lv.83
    156500000000,  // Lv.84
    170000000000,  // Lv.85
    185000000000,  // Lv.86
    201500000000,  // Lv.87
    219500000000,  // Lv.88
    239000000000,  // Lv.89
    260000000000,  // Lv.90
    283000000000,  // Lv.91
    308000000000,  // Lv.92
    335000000000,  // Lv.93
    364000000000,  // Lv.94
    395000000000,  // Lv.95
    429000000000,  // Lv.96
    466000000000,  // Lv.97
    506000000000,  // Lv.98
    550000000000,  // Lv.99
  ];

  // Charm Level cumulative received points thresholds: Lv.1 to Lv.99
  // Matches Hala progression (e.g., 466,210 -> Lv.14, next Lv.15 at 1,000,000)
  static const List<int> charmThresholds = [
    0,             // Lv.1
    2000,          // Lv.2
    5000,          // Lv.3
    10000,         // Lv.4
    20000,         // Lv.5
    35000,         // Lv.6
    55000,         // Lv.7
    80000,         // Lv.8
    110000,        // Lv.9
    150000,        // Lv.10
    200000,        // Lv.11
    260000,        // Lv.12
    330000,        // Lv.13
    400000,        // Lv.14
    1000000,       // Lv.15
    1600000,       // Lv.16
    2300000,       // Lv.17
    3100000,       // Lv.18
    4000000,       // Lv.19
    5000000,       // Lv.20
    6500000,       // Lv.21
    8200000,       // Lv.22
    10000000,      // Lv.23
    12500000,      // Lv.24
    15500000,      // Lv.25
    19000000,      // Lv.26
    23000000,      // Lv.27
    28000000,      // Lv.28
    34000000,      // Lv.29
    40000000,      // Lv.30
    48000000,      // Lv.31
    58000000,      // Lv.32
    70000000,      // Lv.33
    85000000,      // Lv.34
    100000000,     // Lv.35
    120000000,     // Lv.36
    145000000,     // Lv.37
    175000000,     // Lv.38
    210000000,     // Lv.39
    250000000,     // Lv.40
    300000000,     // Lv.41
    360000000,     // Lv.42
    430000000,     // Lv.43
    510000000,     // Lv.44
    600000000,     // Lv.45
    700000000,     // Lv.46
    820000000,     // Lv.47
    950000000,     // Lv.48
    1100000000,    // Lv.49
    1300000000,    // Lv.50
    1550000000,    // Lv.51
    1850000000,    // Lv.52
    2200000000,    // Lv.53
    2600000000,    // Lv.54
    3050000000,    // Lv.55
    3550000000,    // Lv.56
    4100000000,    // Lv.57
    4700000000,    // Lv.58
    5350000000,    // Lv.59
    6050000000,    // Lv.60
    6850000000,    // Lv.61
    7750000000,    // Lv.62
    8750000000,    // Lv.63
    9850000000,    // Lv.64
    11050000000,   // Lv.65
    12350000000,   // Lv.66
    13750000000,   // Lv.67
    15250000000,   // Lv.68
    16850000000,   // Lv.69
    18550000000,   // Lv.70
    20400000000,   // Lv.71
    22400000000,   // Lv.72
    24550000000,   // Lv.73
    26850000000,   // Lv.74
    29300000000,   // Lv.75
    31900000000,   // Lv.76
    34650000000,   // Lv.77
    37550000000,   // Lv.78
    40600000000,   // Lv.79
    43800000000,   // Lv.80
    47300000000,   // Lv.81
    51100000000,   // Lv.82
    55200000000,   // Lv.83
    59600000000,   // Lv.84
    64300000000,   // Lv.85
    69400000000,   // Lv.86
    74900000000,   // Lv.87
    80800000000,   // Lv.88
    87100000000,   // Lv.89
    93800000000,   // Lv.90
    101000000000,  // Lv.91
    108700000000,  // Lv.92
    117000000000,  // Lv.93
    126000000000,  // Lv.94
    135700000000,  // Lv.95
    146200000000,  // Lv.96
    157500000000,  // Lv.97
    169700000000,  // Lv.98
    183000000000,  // Lv.99
  ];

  static Map<String, dynamic> calculateWealth(int wealthValue) {
    final int safeValue = wealthValue < 0 ? 0 : wealthValue;
    int level = 1;
    for (int i = 0; i < wealthThresholds.length; i++) {
      if (safeValue >= wealthThresholds[i]) {
        level = i + 1;
      } else {
        break;
      }
    }
    level = level.clamp(1, 99);
    final int currentMin = wealthThresholds[level - 1];
    final bool isMaxLevel = level >= 99;
    final int nextTarget =
        isMaxLevel ? wealthThresholds.last : wealthThresholds[level];
    final int remaining =
        isMaxLevel ? 0 : (nextTarget - safeValue).clamp(0, nextTarget);
    final double progress = isMaxLevel
        ? 1.0
        : (nextTarget > currentMin
            ? ((safeValue - currentMin) / (nextTarget - currentMin))
                .clamp(0.0, 1.0)
            : 1.0);

    return {
      'level': level,
      'value': safeValue,
      'remaining': remaining,
      'progress': progress,
      'isMaxLevel': isMaxLevel,
    };
  }

  static Map<String, dynamic> calculateCharm(int charmValue) {
    final int safeValue = charmValue < 0 ? 0 : charmValue;
    int level = 1;
    for (int i = 0; i < charmThresholds.length; i++) {
      if (safeValue >= charmThresholds[i]) {
        level = i + 1;
      } else {
        break;
      }
    }
    level = level.clamp(1, 99);
    final int currentMin = charmThresholds[level - 1];
    final bool isMaxLevel = level >= 99;
    final int nextTarget =
        isMaxLevel ? charmThresholds.last : charmThresholds[level];
    final int remaining =
        isMaxLevel ? 0 : (nextTarget - safeValue).clamp(0, nextTarget);
    final double progress = isMaxLevel
        ? 1.0
        : (nextTarget > currentMin
            ? ((safeValue - currentMin) / (nextTarget - currentMin))
                .clamp(0.0, 1.0)
            : 1.0);

    return {
      'level': level,
      'value': safeValue,
      'remaining': remaining,
      'progress': progress,
      'isMaxLevel': isMaxLevel,
    };
  }
}

class LevelScreen extends StatefulWidget {
  final int initialTab; // 0 = Wealth, 1 = Charm

  const LevelScreen({super.key, this.initialTab = 0});

  @override
  State<LevelScreen> createState() => _LevelScreenState();
}

class _LevelScreenState extends State<LevelScreen> {
  late int _selectedTab;
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  String _lastSyncedKey = "";

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
  }

  void _syncLevelsToFirestore(int wealthLvl, int charmLvl) {
    final user = _currentUser;
    if (user == null) return;
    final String key = "${wealthLvl}_$charmLvl";
    if (_lastSyncedKey == key) return;
    _lastSyncedKey = key;

    Future.microtask(() async {
      try {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'wealthLevel': wealthLvl.clamp(1, 99),
          'charmLevel': charmLvl.clamp(1, 99),
        }, SetOptions(merge: true));
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isWealth = _selectedTab == 0;
    final String uid = _currentUser?.uid ?? "";

    return StreamBuilder<DocumentSnapshot>(
      stream: uid.isNotEmpty
          ? FirebaseFirestore.instance.collection('users').doc(uid).snapshots()
          : null,
      builder: (context, snapshot) {
        final Map<String, dynamic> data =
            (snapshot.hasData && snapshot.data != null && snapshot.data!.exists)
                ? (snapshot.data!.data() as Map<String, dynamic>? ?? {})
                : {};

        final int wealthValue = (data['wealthExp'] as num?)?.toInt() ?? 0;
        int charmValue = (data['charmExp'] as num?)?.toInt() ?? 0;
        final int recGiftPts =
            (data['receivedGiftPoints'] as num?)?.toInt() ?? 0;
        if (recGiftPts > charmValue) charmValue = recGiftPts;

        final wealthInfo = LevelThresholdHelper.calculateWealth(wealthValue);
        final charmInfo = LevelThresholdHelper.calculateCharm(charmValue);

        final int wealthLvl = wealthInfo['level'] as int;
        final int charmLvl = charmInfo['level'] as int;

        _syncLevelsToFirestore(wealthLvl, charmLvl);

        final int activeLevel = isWealth ? wealthLvl : charmLvl;
        final int activeValue = isWealth ? wealthValue : charmValue;
        final int remaining = isWealth
            ? (wealthInfo['remaining'] as int)
            : (charmInfo['remaining'] as int);
        final double progress = isWealth
            ? (wealthInfo['progress'] as double)
            : (charmInfo['progress'] as double);
        final bool isMaxLevel = isWealth
            ? (wealthInfo['isMaxLevel'] as bool)
            : (charmInfo['isMaxLevel'] as bool);

        final List<Color> bgGradient = isWealth
            ? const [Color(0xFF1D6B63), Color(0xFF0E3B37), Color(0xFF0A2623)]
            : const [Color(0xFF6B2158), Color(0xFF3A1032), Color(0xFF22091E)];

        final Color accentColor =
            isWealth ? const Color(0xFF2DD4BF) : const Color(0xFFF472B6);
        final Color cardBg =
            isWealth ? const Color(0xFF154E48) : const Color(0xFF47153D);

        return Scaffold(
          backgroundColor: bgGradient.last,
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: bgGradient,
              ),
            ),
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Bar with Wealth / Charm Tabs
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new,
                              color: Colors.white, size: 20),
                          onPressed: () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              GestureDetector(
                                onTap: () => setState(() => _selectedTab = 0),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 8),
                                  child: Text(
                                    "Wealth",
                                    style: TextStyle(
                                      color: isWealth
                                          ? Colors.white
                                          : Colors.white54,
                                      fontSize: 18,
                                      fontWeight: isWealth
                                          ? FontWeight.w900
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () => setState(() => _selectedTab = 1),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 8),
                                  child: Text(
                                    "Charm",
                                    style: TextStyle(
                                      color: !isWealth
                                          ? Colors.white
                                          : Colors.white54,
                                      fontSize: 18,
                                      fontWeight: !isWealth
                                          ? FontWeight.w900
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                  ),

                  // Header Progress Banner Card
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: Colors.white.withOpacity(0.18), width: 1),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Lv.$activeLevel / 99",
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 6),
                              RichText(
                                text: TextSpan(
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 13),
                                  children: [
                                    TextSpan(
                                      text: isWealth
                                          ? "Current Wealth Value "
                                          : "Current Charm Value ",
                                    ),
                                    TextSpan(
                                      text: "$activeValue",
                                      style: TextStyle(
                                        color: accentColor,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 6,
                                  backgroundColor: Colors.white24,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                      accentColor),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                isMaxLevel
                                    ? "Maximum Level (Lv.99) Reached!"
                                    : (isWealth
                                        ? "Need to send $remaining coins for the upgrade"
                                        : "Need to receive $remaining points for the upgrade"),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: isWealth
                                  ? [
                                      const Color(0xFF99F6E4),
                                      const Color(0xFF0D9488)
                                    ]
                                  : [
                                      const Color(0xFF93C5FD),
                                      const Color(0xFF4F46E5)
                                    ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: accentColor.withOpacity(0.45),
                                blurRadius: 16,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: Icon(
                            isWealth
                                ? Icons.change_history_rounded
                                : Icons.diamond_rounded,
                            color: Colors.white,
                            size: 40,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                    child: Text(
                      "Level Privileges (Lv.1 – Lv.99)",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),

                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      children: isWealth
                          ? _buildWealthPrivileges(activeLevel, cardBg)
                          : _buildCharmPrivileges(activeLevel, cardBg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildWealthPrivileges(int currentLvl, Color cardBg) {
    return [
      _privilegeGroupHeader("Lv.5", currentLvl >= 5),
      _privilegeCard(
        cardBg: cardBg,
        title: "Room Red Packet",
        subtitle: "Can be sent after reaching Level 5",
        icon: Icons.redeem_rounded,
        iconColor: const Color(0xFFEF4444),
      ),
      _privilegeCard(
        cardBg: cardBg,
        title: "Visible in Audio Room",
        subtitle: "Show your Wealth Lv.5+ badge in the Audio room",
        icon: Icons.visibility_rounded,
        iconColor: const Color(0xFF38BDF8),
      ),
      _privilegeGroupHeader("Lv.10", currentLvl >= 10),
      _privilegeCard(
        cardBg: cardBg,
        title: "Emerald Entry Banner",
        subtitle: "Emerald Lv.10+ entry banner in the Audio room",
        icon: Icons.shield_rounded,
        iconColor: const Color(0xFF22C55E),
      ),
      _privilegeGroupHeader("Lv.20", currentLvl >= 20),
      _privilegeCard(
        cardBg: cardBg,
        title: "Diamond Entry Banner",
        subtitle: "Diamond Lv.20+ entry banner in the Audio room",
        icon: Icons.diamond_rounded,
        iconColor: const Color(0xFF06B6D4),
      ),
      _privilegeGroupHeader("Lv.30", currentLvl >= 30),
      _privilegeCard(
        cardBg: cardBg,
        title: "Supreme Wealth Aura",
        subtitle: "Exclusive room entrance animation at Level 30",
        icon: Icons.auto_awesome_rounded,
        iconColor: const Color(0xFFF59E0B),
      ),
      _privilegeGroupHeader("Lv.50", currentLvl >= 50),
      _privilegeCard(
        cardBg: cardBg,
        title: "Imperial Golden Frame",
        subtitle: "Prestigious Lv.50 golden profile & seat ring",
        icon: Icons.workspace_premium_rounded,
        iconColor: const Color(0xFFFBBF24),
      ),
      _privilegeGroupHeader("Lv.70", currentLvl >= 70),
      _privilegeCard(
        cardBg: cardBg,
        title: "Global Room Broadcast",
        subtitle: "Server-wide announcement upon entering any room",
        icon: Icons.campaign_rounded,
        iconColor: const Color(0xFFF43F5E),
      ),
      _privilegeGroupHeader("Lv.99", currentLvl >= 99),
      _privilegeCard(
        cardBg: cardBg,
        title: "Mythic Sovereign Title (Lv.99)",
        subtitle: "Highest Wealth honor badge & custom room entry",
        icon: Icons.military_tech_rounded,
        iconColor: const Color(0xFFFFD700),
      ),
    ];
  }

  List<Widget> _buildCharmPrivileges(int currentLvl, Color cardBg) {
    return [
      _privilegeGroupHeader("Lv.10", currentLvl >= 10),
      _privilegeCard(
        cardBg: cardBg,
        title: "More Room Admins",
        subtitle: "Can Set Up 1 Additional Room Admin",
        icon: Icons.person_add_alt_1_rounded,
        iconColor: const Color(0xFFFBBF24),
      ),
      _privilegeCard(
        cardBg: cardBg,
        title: "More Crown Slots",
        subtitle: "Room Crown Slot +2",
        icon: Icons.workspace_premium_rounded,
        iconColor: const Color(0xFFF59E0B),
      ),
      _privilegeGroupHeader("Lv.15", currentLvl >= 15),
      _privilegeCard(
        cardBg: cardBg,
        title: "More Crown Slots",
        subtitle: "Room Crown Slot +3",
        icon: Icons.workspace_premium_rounded,
        iconColor: const Color(0xFFF59E0B),
      ),
      _privilegeGroupHeader("Lv.20", currentLvl >= 20),
      _privilegeCard(
        cardBg: cardBg,
        title: "More Room Admins",
        subtitle: "Can Set Up 2 Additional Room Admins",
        icon: Icons.person_add_alt_1_rounded,
        iconColor: const Color(0xFFFBBF24),
      ),
      _privilegeCard(
        cardBg: cardBg,
        title: "More Crown Slots",
        subtitle: "Room Crown Slot +4",
        icon: Icons.workspace_premium_rounded,
        iconColor: const Color(0xFFF59E0B),
      ),
      _privilegeGroupHeader("Lv.50", currentLvl >= 50),
      _privilegeCard(
        cardBg: cardBg,
        title: "Star Host Spotlight",
        subtitle: "Priority room ranking & pink charm aura",
        icon: Icons.favorite_rounded,
        iconColor: const Color(0xFFEC4899),
      ),
      _privilegeGroupHeader("Lv.99", currentLvl >= 99),
      _privilegeCard(
        cardBg: cardBg,
        title: "Queen / King of Charm (Lv.99)",
        subtitle: "Maximum Charm rank badge & full crown privileges",
        icon: Icons.auto_awesome_rounded,
        iconColor: const Color(0xFFF472B6),
      ),
    ];
  }

  Widget _privilegeGroupHeader(String label, bool unlocked) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Row(
        children: [
          Icon(
            unlocked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
            color: unlocked ? const Color(0xFF4ADE80) : Colors.white70,
            size: 16,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _privilegeCard({
    required Color cardBg,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color iconColor,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: cardBg.withOpacity(0.75),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
        ],
      ),
    );
  }
}
